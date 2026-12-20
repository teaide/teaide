open Jsonkit.Primitives

type viewer = { person : Protocol.person_id; device : string; form : Protocol.device_form }
type error = Unwritable of { path : string; report : string }

module Forms = Map.Make (struct
  type t = Protocol.person_id * Protocol.device_form

  let compare = compare
end)

module Devices = Map.Make (struct
  type t = Protocol.person_id * string

  let compare = compare
end)

(** The snapshot as its file keeps it. *)
module Snapshot = struct
  type form = { person : Protocol.person_id; form : Protocol.device_form; sheets : Protocol.layout_sheet list } [@@deriving json]
  type device = { person : Protocol.person_id; device : string; documents : Protocol.tab_documents } [@@deriving json]
  type t = { seq : int; forms : form list; devices : device list } [@@deriving json]
end

(** What the tool [arrangement] takes. *)
type viewed = {
  device : string; [@description "The device's id: the viewer id the shell keeps per browser, or a paired device's id."]
  form : Protocol.device_form; [@description "The form of the device."]
}
[@@deriving json, jsonschema]

(** What the tool [commit] takes. *)
type given = {
  device : string; [@description "The device's id: the viewer id the shell keeps per browser, or a paired device's id."]
  form : Protocol.device_form; [@description "The form of the device."]
  layout : string; [@description "The named layout the changes belong to; documents belong to every layout."]
  changes : Protocol.layout_change list; [@description "The gesture's changes, in order."]
}
[@@deriving json, jsonschema]

type committed = { layout : string; changes : int } [@@deriving to_json]

(** The fold of the log up to [seq]. *)
type held = { seq : int; forms : Arrangement.sheets Forms.t; devices : Arrangement.documents Devices.t }

type t = {
  log : Log.t;
  session : Protocol.session_id;
  owner : Protocol.person_id;
  path : string;
  mutable held : held;
  mutable since : int;  (** Commits since the snapshot was written. *)
  mutable commits : (int * (Protocol.person_id * int)) list;  (** The latest commits, newest first: each one's stamp, person and committer. *)
  mutable stamp : int;
  changed : unit Lwt_condition.t;
}

let folded ~owner held (event : Protocol.event) =
  let applied held (viewer : viewer) ~layout changes =
    List.fold_left
      (fun held change ->
        match Arrangement.route ~layout change with
        | Arrangement.Sheets change ->
            {
              held with
              forms =
                Forms.update (viewer.person, viewer.form) (fun sheets -> Some (change (Option.value ~default:Arrangement.no_sheets sheets))) held.forms;
            }
        | Arrangement.Documents documents -> { held with devices = Devices.add (viewer.person, viewer.device) documents held.devices })
      held changes
  in
  let held = { held with seq = event.seq } in
  match event.body with
  | Arrangement_committed { person; device; form; layout; changes } -> applied held { person; device; form } ~layout changes
  | Layout_committed { viewer; layout; change } -> applied held { person = owner; device = viewer; form = Desktop_form } ~layout [ change ]
  | _ -> held

let compact t =
  let held = t.held in
  let json =
    Snapshot.to_json
      {
        seq = held.seq;
        forms = List.map (fun ((person, form), sheets) : Snapshot.form -> { person; form; sheets = Arrangement.sheets_to_protocol sheets }) (Forms.bindings held.forms);
        devices =
          List.map
            (fun ((person, device), documents) : Snapshot.device -> { person; device; documents = Arrangement.documents_to_protocol documents })
            (Devices.bindings held.devices);
      }
  in
  let rec made dir = if not (Sys.file_exists dir) then (made (Filename.dirname dir); Sys.mkdir dir 0o700) in
  match
    made (Filename.dirname t.path);
    let temporary = t.path ^ ".tmp" in
    Out_channel.with_open_bin temporary (fun channel -> Out_channel.output_string channel (Yojson.Basic.to_string json));
    Sys.rename temporary t.path
  with
  | () ->
      t.since <- 0;
      Ok ()
  | exception Sys_error report -> Error (`Store (Unwritable { path = t.path; report }))

let open_ log ~session ~owner ~dir =
  let path = List.fold_left Filename.concat dir [ ".teaide"; "layout"; "arrangements.json" ] in
  let fresh = { seq = 0; forms = Forms.empty; devices = Devices.empty } in
  let snapshot =
    match In_channel.with_open_bin path In_channel.input_all with
    | exception Sys_error _ -> fresh
    | text -> (
        match Yojson.Safe.from_string text with
        | exception Yojson.Json_error _ -> fresh
        | json -> (
            match Result.map (Older.document ~printed:`On_a_line ~path ~was:text) (Older.read (Derived.read Snapshot.of_json) ~convert:(Older.value Older.arrangements) json) with
            | Ok { seq; forms; devices } when seq <= Log.last log ->
                {
                  seq;
                  forms =
                    List.fold_left
                      (fun map ({ person; form; sheets } : Snapshot.form) -> Forms.add (person, form) (Arrangement.sheets_of_protocol sheets) map)
                      Forms.empty forms;
                  devices =
                    List.fold_left
                      (fun map ({ person; device; documents } : Snapshot.device) -> Devices.add (person, device) (Arrangement.documents_of_protocol documents) map)
                      Devices.empty devices;
                }
            | Ok _ | Error (`Derived _) -> fresh))
  in
  let tail = Log.since log snapshot.seq in
  let t =
    { log; session; owner; path; held = List.fold_left (folded ~owner) snapshot tail; since = List.length tail; commits = []; stamp = 0; changed = Lwt_condition.create () }
  in
  if tail <> [] then ignore (compact t);
  t

let commit t viewer ~by ~layout changes =
  let event =
    Log.append t.log ~session:t.session
      (Arrangement_committed { person = viewer.person; device = viewer.device; form = viewer.form; layout; changes })
  in
  t.held <- folded ~owner:t.owner t.held event;
  t.since <- t.since + 1;
  if t.since >= 64 then ignore (compact t);
  t.stamp <- t.stamp + 1;
  t.commits <- (t.stamp, (viewer.person, by)) :: List.filteri (fun index _ -> index < 255) t.commits;
  Lwt_condition.broadcast t.changed ()

let arrangement t viewer =
  Arrangement.loaded
    (Option.value ~default:Arrangement.no_sheets (Forms.find_opt (viewer.person, viewer.form) t.held.forms))
    (Devices.find_opt (viewer.person, viewer.device) t.held.devices)

let sheets t viewer = Option.value ~default:Arrangement.no_sheets (Forms.find_opt (viewer.person, viewer.form) t.held.forms)

let stamp t = t.stamp

let rec changed t ~since =
  match List.filter (fun (stamp, _) -> stamp > since) t.commits with
  | [] -> Lwt.bind (Lwt_condition.wait t.changed) (fun () -> changed t ~since)
  | newer -> Lwt.return (t.stamp, List.rev_map snd newer)

let host t ~owner hub =
  Integration.Hub.host hub ~name:"layout" ~title:"Layout" ~category:"TeaIDE"
    ~changed:(fun () -> Lwt_condition.wait t.changed)
    [
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"arrangement"
        ~about:
          "The owner's arrangement of the workspace pack on one device: per layout, sizes, shown docks and panes, picked views, placed views, the \
           maximized pane, files marked viewed; and the device's open documents."
        Reads
        { schema = viewed_jsonschema; of_json = viewed_of_json }
        (fun { device; form } ~given:_ ->
          Lwt.return_ok (Protocol.reply_payload (arrangement t { person = owner; device; form })));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"commit"
        ~about:"Records one finished gesture's changes to the owner's arrangement of a named layout, as the shell commits them." Changes
        { schema = given_jsonschema; of_json = given_of_json }
        (fun { device; form; layout; changes } ~given:_ ->
          commit t { person = owner; device; form } ~by:0 ~layout changes;
          Lwt.return_ok (committed_to_json { layout; changes = List.length changes } :> Yojson.Safe.t));
    ]
