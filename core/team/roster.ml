open Jsonkit.Primitives

type entry = Active of Member.t | Departed of Member.t
type problem = { index : int; reason : string }
type refusal = Unknown_person of Handle.t | Departed_person of Handle.t
type error = Unwritable of { path : string; report : string }
type t = { entries : entry list; problems : problem list }

let empty = { entries = []; problems = [] }
let held = function Active member | Departed member -> member
let handle_of entry = (held entry).profile.handle

module Stored = struct
  type entry = {
    handle : string;
    name : string;
    email : string;
    team : string;
    title : string;
    seat : string;
    role : string;
    layer : string option; [@option] [@drop_default]
    github : string option; [@option] [@drop_default]
    active : bool option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type t = { members : entry list } [@@deriving to_json]

  module Read = struct
    open Derived.Lenient
    type entry = {
      handle : string option; [@option]
      name : string option; [@option]
      email : string option; [@option]
      team : string option; [@option]
      title : string option; [@option]
      role : string option; [@option]
      seat : string option; [@option]
      layer : string option; [@option]
      github : string option; [@option]
      active : bool option; [@option]
    }
    [@@deriving of_json]
    type t = { members : Derived.Foreign.t list option [@option] } [@@deriving of_json]
  end
end

let of_json json =
  let read index json =
    let read fields =
      let open Result.Syntax in
      let reason = Result.map_error in
      let* handle =
        reason (fun (`Handle (Handle.Malformed found)) -> "not a handle: " ^ found)
          (Handle.of_string (Option.value ~default:"" fields.Stored.Read.handle))
      in
      let* role =
        Option.fold ~none:(Ok Role.Member) ~some:(fun found -> reason (fun (`Role (Role.Unknown found)) -> "not a role: " ^ found) (Role.of_string found)) fields.role
      in
      let* seat =
        Option.fold ~none:(Ok (Seat.for_role role)) ~some:(fun found -> reason (fun (`Seat (Seat.Unknown found)) -> "not a seat: " ^ found) (Seat.of_string found)) fields.seat
      in
      let profile : Member.profile =
        {
          handle;
          name = Option.value ~default:(Handle.to_string handle) fields.name;
          email = Option.value ~default:"" fields.email;
          team = Option.value ~default:"" fields.team;
          title = Option.value ~default:"" fields.title;
          layer = fields.layer;
          github = fields.github;
        }
      in
      let* member =
        reason
          (fun (`Member (Member.Seat_too_low { seat; role })) -> Printf.sprintf "a %s seat does not hold the %s role" (Seat.to_string seat) (Role.to_string role))
          (Member.make profile ~seat ~role)
      in
      match fields.active with Some false -> Ok (Departed member) | Some true | None -> Ok (Active member)
    in
    match Derived.Foreign.read Stored.Read.entry_of_json json with
    | Ok fields -> Result.map_error (fun reason -> { index; reason }) (read fields)
    | Error _ -> Error { index; reason = "not an object" }
  in
  let listed = match Derived.read Stored.Read.of_json json with Ok { members } -> Option.value ~default:[] members | Error _ -> [] in
  List.fold_left
    (fun (t, index) json ->
      ( (match read index json with
        | Ok entry when List.exists (fun known -> Handle.compare (handle_of known) (handle_of entry) = 0) t.entries ->
            { t with problems = t.problems @ [ { index; reason = "the handle is listed twice: " ^ Handle.to_string (handle_of entry) } ] }
        | Ok entry -> { t with entries = t.entries @ [ entry ] }
        | Error problem -> { t with problems = t.problems @ [ problem ] }),
        index + 1 ))
    (empty, 0) listed
  |> fst

let to_json t =
  let entry entry : Stored.entry =
    let (member : Member.t) = held entry in
    {
      handle = Handle.to_string member.profile.handle;
      name = member.profile.name;
      email = member.profile.email;
      team = member.profile.team;
      title = member.profile.title;
      seat = Seat.to_string member.seat;
      role = Role.to_string member.role;
      layer = member.profile.layer;
      github = member.profile.github;
      active = (match entry with Active _ -> None | Departed _ -> Some false);
    }
  in
  (Stored.to_json { members = List.map entry t.entries } :> Yojson.Safe.t)

let path folder = Filename.concat folder "people.json"
let read ~folder = match Yojson.Safe.from_file (path folder) with json -> of_json json | exception (Sys_error _ | Yojson.Json_error _) -> empty

let write ~folder t =
  let target = path folder in
  let temporary = target ^ ".tmp" in
  try
    (try Sys.mkdir folder 0o755 with Sys_error _ -> ());
    Out_channel.with_open_bin temporary (fun channel -> Out_channel.output_string channel (Yojson.Safe.pretty_to_string (to_json t) ^ "\n"));
    Sys.rename temporary target;
    Ok ()
  with Sys_error report -> Error (`Roster (Unwritable { path = target; report }))

let entries t = t.entries
let problems t = t.problems
let find t handle = List.find_opt (fun entry -> Handle.compare (handle_of entry) handle = 0) t.entries

let by_email t email =
  let email = String.lowercase_ascii (String.trim email) in
  List.find_opt (fun entry -> email <> "" && String.lowercase_ascii (held entry).profile.email = email) t.entries

let by_login t login =
  List.find_map
    (function
      | Active (member : Member.t) when Option.fold ~none:false ~some:(fun known -> String.lowercase_ascii known = String.lowercase_ascii login) member.profile.github -> Some member
      | Active _ | Departed _ -> None)
    t.entries

let admit t handle =
  match find t handle with
  | Some (Active member) -> Ok member
  | Some (Departed _) -> Error (`Roster (Departed_person handle))
  | None -> Error (`Roster (Unknown_person handle))

let enrol t (member : Member.t) =
  match find t member.profile.handle with
  | Some _ -> { t with entries = List.map (fun entry -> if Handle.compare (handle_of entry) member.profile.handle = 0 then Active member else entry) t.entries }
  | None -> { t with entries = t.entries @ [ Active member ] }

let depart t handle =
  match find t handle with
  | Some _ -> Ok { t with entries = List.map (fun entry -> if Handle.compare (handle_of entry) handle = 0 then Departed (held entry) else entry) t.entries }
  | None -> Error (`Roster (Unknown_person handle))
