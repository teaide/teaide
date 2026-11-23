type member = { handle : string; name : string; email : string; team : string; title : string }
type side = Demo | Live
type capability = { capability : string; title : string; approvers : string list; side : side }
type grant = { person : string; capability : string; by : string; access : string }
type t = { folder : string; members : member list; capabilities : capability list; grants : grant list }
type approver = { handle : string; capability : string }
type error = Unwritable of { path : string; report : string }

let policy_path folder = Filename.concat folder "policy.json"

let policy folder = match Yojson.Safe.from_file (policy_path folder) with json -> json | exception (Sys_error _ | Yojson.Json_error _) -> `Assoc []

let read ~folder =
  let open Yojson.Safe.Util in
  let text name json = match member name json with `String value -> value | _ -> "" in
  let list = function `List items -> items | _ -> [] in
  let people = match Yojson.Safe.from_file (Filename.concat folder "people.json") with json -> json | exception (Sys_error _ | Yojson.Json_error _) -> `Assoc [] in
  let policy = policy folder in
  {
    folder;
    members =
      List.filter_map
        (fun json ->
          match text "handle" json with
          | "" -> None
          | handle -> Some { handle; name = (match text "name" json with "" -> handle | name -> name); email = text "email" json; team = text "team" json; title = text "title" json })
        (list (member "members" people));
    capabilities =
      (match member "access" policy with
      | `Assoc entries ->
          List.map
            (fun (capability, json) ->
              {
                capability;
                title = (match text "title" json with "" -> capability | title -> title);
                approvers = List.filter_map (function `String handle -> Some handle | _ -> None) (list (member "approvers" json));
                side = (match text "side" json with "live" -> Live | _ -> Demo);
              })
            entries
      | _ -> []);
    grants =
      List.filter_map
        (fun json ->
          match (text "person" json, text "capability" json) with
          | "", _ | _, "" -> None
          | person, capability -> Some { person; capability; by = text "by" json; access = text "access" json })
        (list (member "grants" policy));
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
  let entry = `Assoc [ ("person", `String person); ("capability", `String approver.capability); ("by", `String approver.handle); ("access", `String access) ] in
  let fields = match policy t.folder with `Assoc fields -> fields | _ -> [] in
  let grants = match List.assoc_opt "grants" fields with Some (`List grants) -> grants | _ -> [] in
  let written = `Assoc (List.remove_assoc "grants" fields @ [ ("grants", `List (grants @ [ entry ])) ]) in
  match Out_channel.with_open_bin path (fun channel -> Out_channel.output_string channel (Yojson.Safe.pretty_to_string written ^ "\n")) with
  | () -> Ok { t with grants = t.grants @ [ added ] }
  | exception Sys_error report -> Error (`Org (Unwritable { path; report }))
