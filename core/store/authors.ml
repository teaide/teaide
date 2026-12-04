module Bound = Map.Make (String)

type t = Key.Public.t list Bound.t
type error = Unreadable of { path : string; report : string }

let empty = Bound.empty
let keys t handle = Option.value ~default:[] (Bound.find_opt handle t)

let bound t ~handle key =
  match List.exists (Key.Public.equal key) (keys t handle) with
  | true -> t
  | false -> Bound.add handle (keys t handle @ [ key ]) t

let union a b = Bound.fold (fun handle keys t -> List.fold_left (fun t key -> bound t ~handle key) t keys) b a
let path ~config = List.fold_left Filename.concat config [ "apps"; "authors.json" ]

let read ~config =
  let path = path ~config in
  match Sys.file_exists path with
  | false -> Ok empty
  | true -> (
      match Yojson.Safe.from_file path with
      | `Assoc fields ->
          Ok
            (List.fold_left
               (fun t (handle, keys) ->
                 match keys with
                 | `List keys ->
                     List.fold_left (fun t key -> match key with `String text -> Option.fold ~none:t ~some:(bound t ~handle) (Key.Public.of_string text) | _ -> t) t keys
                 | _ -> t)
               empty fields)
      | _ -> Error (`Authors (Unreadable { path; report = "not an object of handles" }))
      | exception (Yojson.Json_error report | Sys_error report) -> Error (`Authors (Unreadable { path; report })))

let write ~config t =
  let path = path ~config in
  match
    Disk.replaced path
      (Yojson.Safe.pretty_to_string
         (`Assoc (Bound.bindings (Bound.map (fun keys -> `List (List.map (fun key -> `String (Key.Public.to_string key)) keys)) t))))
  with
  | () -> Ok ()
  | exception (Sys_error report | Unix.Unix_error (_, _, report)) -> Error (`Authors (Unreadable { path; report }))

let explained (Unreadable { path; report }) = "Could not read the authors' keys in " ^ path ^ ": " ^ report
