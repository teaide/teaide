open Jsonkit.Primitives

type branch = On of string | Detached of string | Unborn of string | No_repository
type activity = Never | Last of float
type t = { path : string; name : string; branch : branch; activity : activity }

let make ~path ~branch ~activity = { path; name = Filename.basename path; branch; activity }

let read path =
  let first_line file = match In_channel.with_open_bin file In_channel.input_line with exception Sys_error _ -> None | line -> Option.map String.trim line in
  let git = Filename.concat path ".git" in
  let gitdir =
    match Sys.is_directory git with
    | exception Sys_error _ -> None
    | true -> Some git
    | false ->
        Option.bind (first_line git) (fun line ->
            Option.map
              (fun dir -> if Filename.is_relative dir then Filename.concat path dir else dir)
              (if String.starts_with ~prefix:"gitdir: " line then Some (String.sub line 8 (String.length line - 8)) else None))
  in
  let branch =
    Option.fold ~none:No_repository
      ~some:(fun gitdir ->
        let common =
          Option.fold ~none:gitdir
            ~some:(fun dir -> if Filename.is_relative dir then Filename.concat gitdir dir else dir)
            (first_line (Filename.concat gitdir "commondir"))
        in
        let born name =
          Sys.file_exists (List.fold_left Filename.concat common [ "refs"; "heads"; name ])
          || (match In_channel.with_open_bin (Filename.concat common "packed-refs") In_channel.input_all with
             | exception Sys_error _ -> false
             | packed -> List.exists (fun line -> String.ends_with ~suffix:(" refs/heads/" ^ name) line) (String.split_on_char '\n' packed))
        in
        match first_line (Filename.concat gitdir "HEAD") with
        | Some head when String.starts_with ~prefix:"ref: refs/heads/" head ->
            let name = String.sub head 16 (String.length head - 16) in
            if born name then On name else Unborn name
        | Some head when String.length head >= 7 && String.for_all (function '0' .. '9' | 'a' .. 'f' -> true | _ -> false) head -> Detached (String.sub head 0 7)
        | Some _ | None -> No_repository)
      gitdir
  in
  let activity =
    match Unix.stat (List.fold_left Filename.concat path [ ".teaide"; "log"; "events.jsonl" ]) with
    | { Unix.st_mtime; _ } -> Last st_mtime
    | exception Unix.Unix_error _ -> Never
  in
  make ~path ~branch ~activity

let order entries =
  let rank = function Last time -> (0, -.time) | Never -> (1, 0.) in
  List.sort (fun left right -> compare (rank left.activity, left.path, left.branch) (rank right.activity, right.path, right.branch)) entries

(** A branch as an answer tells it: one key that names how HEAD stands. *)
type shown = {
  on : string option; [@option] [@drop_default]
  detached : string option; [@option] [@drop_default]
  unborn : string option; [@option] [@drop_default]
}
[@@deriving to_json]

let branch_to_json branch =
  let none = { on = None; detached = None; unborn = None } in
  option_to_json shown_to_json
    (match branch with
    | On name -> Some { none with on = Some name }
    | Detached commit -> Some { none with detached = Some commit }
    | Unborn name -> Some { none with unborn = Some name }
    | No_repository -> None)
