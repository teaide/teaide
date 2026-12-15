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
      | json ->
          Result.fold
            ~ok:(fun (Derived.Keyed.Keyed handles) ->
              Ok
                (List.fold_left
                   (fun t (handle, keys) ->
                     List.fold_left
                       (fun t key -> Option.fold ~none:t ~some:(bound t ~handle) (Key.Public.of_string key))
                       t
                       (Result.value ~default:[] (Derived.Foreign.read (Derived.Lenient.list_of_json Jsonkit.Primitives.string_of_json) keys)))
                   empty handles))
            ~error:(fun _ -> Error (`Authors (Unreadable { path; report = "not an object of handles" })))
            (Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) json)
      | exception (Yojson.Json_error report | Sys_error report) -> Error (`Authors (Unreadable { path; report })))

let write ~config t =
  let path = path ~config in
  match
    Disk.replaced path
      (Yojson.Basic.pretty_to_string
         (Derived.Keyed.to_json
            (Jsonkit.Primitives.list_to_json Jsonkit.Primitives.string_to_json)
            (Keyed (Bound.bindings (Bound.map (List.map Key.Public.to_string) t)))))
  with
  | () -> Ok ()
  | exception (Sys_error report | Unix.Unix_error (_, _, report)) -> Error (`Authors (Unreadable { path; report }))

let explained (Unreadable { path; report }) = "Could not read the authors' keys in " ^ path ^ ": " ^ report
