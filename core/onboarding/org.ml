type member = { handle : string; name : string; email : string; team : string; title : string }
type side = Demo | Live
type capability = { capability : string; title : string; approvers : string list; side : side }
type grant = { person : string; capability : string; by : string; access : string }
type t = { folder : string; members : member list; capabilities : capability list; grants : grant list }
type approver = { handle : string; capability : string }
type error = Unwritable of { path : string; report : string }

module Wire = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type person = {
    handle : string option; [@option]
    name : string option; [@option]
    email : string option; [@option]
    team : string option; [@option]
    title : string option; [@option]
  }
  [@@deriving of_json]

  type people = { members : person list option [@option] } [@@deriving of_json]
  type capability = { title : string option; [@option] approvers : string list option; [@option] side : string option [@option] } [@@deriving of_json]

  type approval = {
    person : string option; [@option]
    capability : string option; [@option]
    by : string option; [@option]
    access : string option; [@option]
  }
  [@@deriving of_json]

  type policy = {
    access : Derived.Foreign.t Derived.Keyed.t option; [@option]
    grants : Derived.Foreign.t list option; [@option]
  }
  [@@deriving of_json]

  type grant = { person : string; capability : string; by : string; access : string } [@@deriving to_json]
end

let policy_path folder = Filename.concat folder "policy.json"

let read_file path =
  match Yojson.Safe.from_file path with
  | json -> json
  | exception (Sys_error _ | Yojson.Json_error _) -> (Derived.Empty.to_json Derived.Empty.Empty :> Yojson.Safe.t)

let read ~folder =
  let text value = Option.value ~default:"" value in
  let items values = Option.value ~default:[] values in
  let people =
    Result.value ~default:{ Wire.members = None } (Derived.read Wire.people_of_json (read_file (Filename.concat folder "people.json")))
  in
  let policy = Result.value ~default:{ Wire.access = None; grants = None } (Derived.read Wire.policy_of_json (read_file (policy_path folder))) in
  {
    folder;
    members =
      List.filter_map
        (fun (person : Wire.person) ->
          match text person.handle with
          | "" -> None
          | handle ->
              Some
                { handle; name = (match text person.name with "" -> handle | name -> name); email = text person.email; team = text person.team; title = text person.title })
        (items people.members);
    capabilities =
      Option.fold ~none:[]
        ~some:(fun (Derived.Keyed.Keyed entries) ->
          List.map
            (fun (capability, json) ->
              let (entry : Wire.capability) =
                Result.value ~default:{ title = None; approvers = None; side = None } (Derived.Foreign.read Wire.capability_of_json json)
              in
              {
                capability;
                title = (match text entry.title with "" -> capability | title -> title);
                approvers = items entry.approvers;
                side = (match entry.side with Some "live" -> Live | _ -> Demo);
              })
            entries)
        policy.access;
    grants =
      List.filter_map
        (fun json ->
          match Derived.Foreign.read Wire.approval_of_json json with
          | Ok { person = Some person; capability = Some capability; by; access } when person <> "" && capability <> "" ->
              Some { person; capability; by = text by; access = text access }
          | Ok _ | Error _ -> None)
        (items policy.grants);
  }

let member t handle = List.find_opt (fun (found : member) -> found.handle = handle) t.members
let name t handle = Option.fold ~none:handle ~some:(fun (found : member) -> found.name) (member t handle)
let capability t name = List.find_opt (fun (found : capability) -> found.capability = name) t.capabilities

let approver t ~person ~capability:name =
  Option.bind (capability t name) (fun (found : capability) -> if List.mem person found.approvers then Some { handle = person; capability = name } else None)

let approving (approver : approver) = approver.handle

let granted t ~person ~capability =
  List.find_opt (fun (grant : grant) -> grant.person = person && grant.capability = capability) t.grants

let grant t (approver : approver) ~person ~access =
  let path = policy_path t.folder in
  let added = { person; capability = approver.capability; by = approver.handle; access } in
  let entry = Wire.grant_to_json { person; capability = approver.capability; by = approver.handle; access } in
  let existing = read_file path in
  let Derived.Keyed.Keyed fields =
    Result.value ~default:(Derived.Keyed.Keyed []) (Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) existing)
  in
  let grants =
    match Derived.read Wire.policy_of_json existing with
    | Ok { grants = Some grants; _ } -> grants
    | Ok _ | Error _ -> []
  in
  let grants = Derived.Foreign.of_json (Jsonkit.Primitives.list_to_json Derived.Foreign.to_json (grants @ [ Derived.Foreign.of_json entry ])) in
  let written = Derived.Keyed.to_json Derived.Foreign.to_json (Keyed (List.remove_assoc "grants" fields @ [ ("grants", grants) ])) in
  match Out_channel.with_open_bin path (fun channel -> Out_channel.output_string channel (Yojson.Basic.pretty_to_string written ^ "\n")) with
  | () -> Ok { t with grants = t.grants @ [ added ] }
  | exception Sys_error report -> Error (`Org (Unwritable { path; report }))
