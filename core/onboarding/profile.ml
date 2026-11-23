type t = { person : string; role : string; team : string }
type error = No_profile | Unreadable of string | Incomplete of string

let read ~config =
  let path = Filename.concat config "profile.json" in
  match Yojson.Safe.from_file path with
  | exception Sys_error _ when not (Sys.file_exists path) -> Error (`Profile No_profile)
  | exception (Sys_error report | Yojson.Json_error report) -> Error (`Profile (Unreadable report))
  | json -> (
      let text name = match Yojson.Safe.Util.member name json with `String value when String.trim value <> "" -> Ok (String.trim value) | _ -> Error (`Profile (Incomplete name)) in
      match json with
      | `Assoc _ -> Result.bind (text "person") (fun person -> Result.bind (text "role") (fun role -> Result.map (fun team -> { person; role; team }) (text "team")))
      | _ -> Error (`Profile (Unreadable "not an object")))
