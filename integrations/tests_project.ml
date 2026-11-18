(** The project as test discovery sees it: its root and the directories worth looking in, each with its file names. *)
type t = { root : string; dirs : (string * string list) list }

let scan root =
  let listed dir = match Sys.readdir (Filename.concat root dir) with exception Sys_error _ -> [||] | names -> names in
  let directory dir name = match Sys.is_directory (Filename.concat root (Tests_case.joined dir name)) with exception Sys_error _ -> false | found -> found in
  let rules dir =
    let stanzas =
      match In_channel.with_open_bin (Filename.concat (Filename.concat root dir) "dune") In_channel.input_all with
      | exception Sys_error _ -> []
      | text -> Tests_text.Sexp.parse text
    in
    let named key = List.concat_map (fun stanza -> Option.fold ~none:[] ~some:Tests_text.Sexp.atoms (Tests_text.Sexp.field key stanza)) stanzas in
    match named "dirs" with
    | ":standard" :: "\\" :: names -> (names @ named "vendored_dirs", None)
    | ":standard" :: _ | [] -> (named "vendored_dirs", None)
    | names -> (named "vendored_dirs", Some names)
  in
  let rec walk queue found count =
    match queue with
    | [] -> List.rev found
    | _ when count > 20000 -> List.rev found
    | dir :: rest ->
        let names = List.sort compare (Array.to_list (listed dir)) in
        let skipped, only = rules dir in
        let subdirs, files = List.partition (directory dir) names in
        let entered =
          List.filter
            (fun name ->
              name <> ""
              && (not (List.mem name.[0] [ '.'; '_' ]))
              && (not (List.mem name [ "node_modules"; "venv"; "site-packages"; "target"; "build"; "dist"; "coverage" ]))
              && (not (List.mem name skipped))
              && Option.fold ~none:true ~some:(List.mem name) only)
            subdirs
        in
        walk (rest @ List.map (Tests_case.joined dir) entered) ((dir, files) :: found) (count + 1)
  in
  { root; dirs = walk [ "." ] [] 0 }

let absolute t path = if path = "." then t.root else if Filename.is_relative path then Filename.concat t.root path else path
let read t path = match In_channel.with_open_bin (absolute t path) In_channel.input_all with exception Sys_error _ -> None | text -> Some text
let files t dir = Option.value ~default:[] (List.assoc_opt dir t.dirs)

let under dir path = dir = "." || path = dir || String.starts_with ~prefix:(dir ^ "/") path

let relative ~dir path =
  if dir = "." then path else if String.starts_with ~prefix:(dir ^ "/") path then String.sub path (String.length dir + 1) (String.length path - String.length dir - 1) else path

let of_absolute t path =
  Option.fold ~none:path ~some:Fun.id (Tests_text.after ~prefix:(t.root ^ "/") path)
