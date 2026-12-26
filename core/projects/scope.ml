type t = Person of { home : string } | Scratch of { roots : string list }
type place = string

let read ~home ~roots =
  Option.fold
    ~none:(Person { home = Option.value ~default:"/" (Option.bind home (function "" -> None | home -> Some home)) })
    ~some:(fun roots -> Scratch { roots = List.filter (fun root -> root <> "" && not (Filename.is_relative root)) (String.split_on_char ':' roots) })
    roots

let of_environment () = read ~home:(Sys.getenv_opt "HOME") ~roots:(Sys.getenv_opt "TEAIDE_PROJECT_SEARCH_ROOTS")

let place t words =
  let rec real path =
    match Unix.realpath path with
    | resolved -> Some resolved
    | exception Unix.Unix_error _ -> (
        let parent = Filename.dirname path in
        match (Filename.basename path, parent = path) with
        | _, true | "..", false -> None
        | ".", false -> real parent
        | name, false -> Option.map (fun above -> Filename.concat above name) (real parent))
  in
  let home = match t with Person { home } -> Some home | Scratch { roots } -> List.nth_opt roots 0 in
  let expanded =
    match words with
    | "~" -> home
    | words when String.starts_with ~prefix:"~/" words -> Option.map (fun home -> Filename.concat home (String.sub words 2 (String.length words - 2))) home
    | words when Filename.is_relative words -> None
    | words -> Some words
  in
  Option.bind (Option.bind expanded real) (fun found ->
      match t with
      | Person _ -> Some found
      | Scratch { roots } ->
          List.find_map
            (fun root -> Option.bind (real root) (fun root -> if found = root || String.starts_with ~prefix:(root ^ "/") found then Some found else None))
            roots)

let path place = place
let starts t = match t with Person { home } -> Option.to_list (place t home) | Scratch { roots } -> List.filter_map (place t) roots

let approved = ref []

let grants () = !approved

let inside ~parent folder = if folder = parent || parent = "/" || String.starts_with ~prefix:(parent ^ "/") folder then Some folder else None
let permitted ~known folder = List.find_map (fun parent -> inside ~parent folder) (known @ !approved)

let approvable () =
  match of_environment () with
  | Person _ -> []
  | Scratch _ -> starts (read ~home:None ~roots:(Some (Option.value ~default:"" (Sys.getenv_opt "TEAIDE_PROJECT_APPROVABLE_ROOTS"))))

let discovery () =
  match of_environment () with
  | Person _ as scope -> scope
  | Scratch { roots } -> Scratch { roots = roots @ List.filter (fun folder -> List.mem folder (approvable ())) !approved }

let approve folder = approved := folder :: List.filter (( <> ) folder) !approved
