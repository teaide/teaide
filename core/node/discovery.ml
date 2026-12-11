type origin = In_origin | Elsewhere

let remote path =
  let rec scan section = function
    | [] -> None
    | line :: rest when String.starts_with ~prefix:"[" line -> scan (match line with "[remote \"origin\"]" -> In_origin | _ -> Elsewhere) rest
    | line :: rest -> (
        match (section, String.index_opt line '=') with
        | In_origin, Some at when String.trim (String.sub line 0 at) = "url" -> Some (String.trim (String.sub line (at + 1) (String.length line - at - 1)))
        | (In_origin | Elsewhere), _ -> scan section rest)
  in
  match In_channel.with_open_text (List.fold_left Filename.concat path [ ".git"; "config" ]) In_channel.input_all with
  | text -> scan Elsewhere (List.map String.trim (String.split_on_char '\n' text))
  | exception Sys_error _ -> None

let named ~roots name =
  let pattern =
    let lowered = Sessions.Words.lowered name in
    Re.compile (match Re.Glob.glob ~anchored:true lowered with glob -> glob | exception Re.Glob.Parse_error -> Re.whole_string (Re.str lowered))
  in
  let same candidate = Re.execp pattern (Sessions.Words.lowered candidate) in
  let called path =
    same (Filename.basename path) || Option.fold ~none:false ~some:(fun url -> same (Filename.basename (Projects.Filing.clone_folder ~projects:"/" url))) (remote path)
  in
  let folder path =
    match Unix.lstat path with
    | { st_kind = Unix.S_DIR; _ } -> Some path
    | _ -> None
    | exception Unix.Unix_error _ -> None
  in
  let canonical path =
    match Unix.realpath path with
    | real -> folder real
    | exception Unix.Unix_error _ -> None
  in
  let project path = Sys.file_exists (Filename.concat path ".git") || Sys.file_exists (Filename.concat path ".teaide") in
  let visible name =
    not (String.starts_with ~prefix:"." name)
    && not (List.mem name [ "Library"; "Applications"; "node_modules"; "_build"; "vendor" ])
  in
  let children path =
    match Sys.readdir path with
    | entries -> Array.to_list entries |> List.filter visible |> List.sort String.compare
    | exception Sys_error _ -> []
  in
  let queue = Queue.create () and visited = Hashtbl.create 64 in
  List.iter (fun (path, depth) -> Option.iter (fun path -> Queue.add (path, depth) queue) (canonical path)) roots;
  let rec search fuel will_visit found =
    match (Queue.take_opt queue, fuel) with
    | _, 0 | None, _ -> List.sort_uniq String.compare found
    | Some (path, depth), fuel ->
        let ahead = Option.value ~default:(-1) (Hashtbl.find_opt visited path) in
        if ahead >= depth then search fuel will_visit found
        else (
          Hashtbl.replace visited path depth;
          let found =
            if project path && called path then path :: found else found
          in
          let will_visit =
            if depth = 0 || will_visit = 0 then will_visit
            else
              List.fold_left
                (fun capacity name ->
                  if capacity = 0 then 0
                  else
                    let path = Filename.concat path name in
                    let next = depth - 1 in
                    Option.iter (fun path -> Queue.add (path, next) queue) (folder path);
                    capacity - 1)
                will_visit (children path)
          in
          search (fuel - 1) will_visit found)
  in
  if name = "" || String.contains name '/' || name = "." || name = ".." then []
  else search 4000 12000 []
