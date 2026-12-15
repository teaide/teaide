type t = { person : string; role : string; team : string }
type error = No_profile | Unreadable of string | Incomplete of string

module Wire = struct
  open Derived.Lenient

  type t = { person : Derived.Words.t option; [@option] role : Derived.Words.t option; [@option] team : Derived.Words.t option [@option] }
  [@@deriving of_json]
end

let read ~config =
  let path = Filename.concat config "profile.json" in
  match Yojson.Safe.from_file path with
  | exception Sys_error _ when not (Sys.file_exists path) -> Error (`Profile No_profile)
  | exception (Sys_error report | Yojson.Json_error report) -> Error (`Profile (Unreadable report))
  | json -> (
      match Derived.read Wire.of_json json with
      | Ok { person = Some person; role = Some role; team = Some team } ->
          Ok { person = Derived.Words.said person; role = Derived.Words.said role; team = Derived.Words.said team }
      | Ok { person = None; _ } -> Error (`Profile (Incomplete "person"))
      | Ok { role = None; _ } -> Error (`Profile (Incomplete "role"))
      | Ok { team = None; _ } -> Error (`Profile (Incomplete "team"))
      | Error _ -> Error (`Profile (Unreadable "not an object")))
