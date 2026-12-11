let named ~roots name =
  let wanted = Sessions.Words.lowered name in
  let same candidate = Sessions.Words.lowered candidate = wanted in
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
            if same (Filename.basename path) && project path then path :: found else found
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
  if name = "" || Filename.basename name <> name || name = "." || name = ".." then []
  else search 4000 12000 []
