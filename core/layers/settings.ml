module Keys = Map.Make (String)

type 'v entry = Set of 'v | Cleared
type 'v t = 'v entry Keys.t
type error = Not_an_object of string | Unreadable of { path : string; report : string }

let empty = Keys.empty
let of_list entries = List.fold_left (fun known (key, entry) -> Keys.add key entry known) Keys.empty entries
let bindings = Keys.bindings
let over ~top below = Keys.union (fun _ above _ -> Some above) top below

let resolve ~locks settings key =
  match Option.value (Keys.find_opt key locks) ~default:(Option.value (Keys.find_opt key settings) ~default:Cleared) with
  | Set value -> Some value
  | Cleared -> None

let resolved ~locks settings =
  List.filter_map
    (fun (key, _) -> Option.map (fun value -> (key, value)) (resolve ~locks settings key))
    (Keys.bindings (over ~top:locks settings))

let of_json json =
  match Derived.Object.fields json with
  | Some fields -> Ok (of_list (List.map (fun (key, value) -> (key, match value with `Null -> Cleared | value -> Set value)) fields))
  | None -> Error (`Settings (Not_an_object (Yojson.Safe.to_string json)))

let read path =
  match In_channel.with_open_bin path In_channel.input_all with
  | exception Sys_error _ when not (Sys.file_exists path) -> Ok empty
  | exception Sys_error report -> Error (`Settings (Unreadable { path; report }))
  | text -> (
      match Yojson.Safe.from_string text with
      | exception Yojson.Json_error report -> Error (`Settings (Unreadable { path; report }))
      | json -> of_json json)
