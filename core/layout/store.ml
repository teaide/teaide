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
    `Assoc
      [
        ("seq", `Int held.seq);
        ( "forms",
          `List
            (List.map
               (fun ((Protocol.Person_id person, form), sheets) ->
                 `Assoc [ ("person", `String person); ("form", Protocol.device_form_to_json form); ("sheets", Arrangement.sheets_json sheets) ])
               (Forms.bindings held.forms)) );
        ( "devices",
          `List
            (List.map
               (fun ((Protocol.Person_id person, device), documents) ->
                 `Assoc [ ("person", `String person); ("device", `String device); ("documents", Arrangement.documents_json documents) ])
               (Devices.bindings held.devices)) );
      ]
  in
  let rec made dir = if not (Sys.file_exists dir) then (made (Filename.dirname dir); Sys.mkdir dir 0o700) in
  match
    made (Filename.dirname t.path);
    let temporary = t.path ^ ".tmp" in
    Out_channel.with_open_bin temporary (fun channel -> Out_channel.output_string channel (Yojson.Safe.to_string json));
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
    let read json =
      let open Yojson.Safe.Util in
      match (member "seq" json, member "forms" json, member "devices" json) with
      | `Int seq, `List forms, `List devices when seq <= Log.last log ->
          Result.bind
            (List.fold_left
               (fun found item ->
                 Result.bind found (fun map ->
                     match (member "person" item, Protocol.device_form_of_json (member "form" item)) with
                     | `String person, Ok form -> Result.map (fun sheets -> Forms.add (Protocol.Person_id person, form) sheets map) (Arrangement.sheets_of_json (member "sheets" item))
                     | _ -> Error (`Protocol (Protocol.Mismatch { expected = "a form's sheets"; got = Yojson.Safe.to_string item }))))
               (Ok Forms.empty) forms)
            (fun forms ->
              Result.map
                (fun devices -> { seq; forms; devices })
                (List.fold_left
                   (fun found item ->
                     Result.bind found (fun map ->
                         match (member "person" item, member "device" item) with
                         | `String person, `String device ->
                             Result.map (fun documents -> Devices.add (Protocol.Person_id person, device) documents map) (Arrangement.documents_of_json (member "documents" item))
                         | _ -> Error (`Protocol (Protocol.Mismatch { expected = "a device's documents"; got = Yojson.Safe.to_string item }))))
                   (Ok Devices.empty) devices))
      | _ -> Error (`Protocol (Protocol.Mismatch { expected = "a snapshot no newer than the log"; got = "" }))
    in
    match In_channel.with_open_bin path In_channel.input_all with
    | exception Sys_error _ -> fresh
    | text -> (
        match Yojson.Safe.from_string text with
        | exception Yojson.Json_error _ -> fresh
        | json -> Result.value ~default:fresh (read json))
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
  let text key arguments = Yojson.Safe.Util.(to_string_option (member key arguments)) in
  let failed code fields = `Assoc (("code", `String code) :: fields) in
  let viewer arguments found =
    match (text "device" arguments, Protocol.device_form_of_json (Yojson.Safe.Util.member "form" arguments)) with
    | Some device, Ok form -> found { person = owner; device; form }
    | None, _ -> Lwt.return_error (failed "missing_argument" [ ("argument", `String "device") ])
    | Some _, Error (`Protocol _) -> Lwt.return_error (failed "malformed_form" [ ("form", Yojson.Safe.Util.member "form" arguments) ])
  in
  let tool name about access properties required serve : Integration.Hub.served =
    {
      tool =
        {
          name;
          about;
          access;
          schema =
            `Assoc
              [
                ("type", `String "object");
                ("properties", `Assoc (List.map (fun (key, (kind, about)) -> (key, `Assoc [ ("type", `String kind); ("description", `String about) ])) properties));
                ("required", `List (List.map (fun key -> `String key) required));
              ];
          answer = None;
        };
      serve;
    }
  in
  let device = ("string", "The device's id: the viewer id the shell keeps per browser, or a paired device's id.") in
  let form = ("object", "The form of the device: {tag: desktop | tablet | phone}.") in
  Integration.Hub.host hub ~name:"layout" ~title:"Layout" ~category:"TeaIDE"
    ~changed:(fun () -> Lwt_condition.wait t.changed)
    [
      tool "arrangement"
        "The owner's arrangement of the workspace pack on one device: per layout, sizes, shown docks and panes, picked views, placed views, the maximized pane, files marked viewed; and the device's open documents."
        Integration.Client.Reads
        [ ("device", device); ("form", form) ]
        [ "device"; "form" ]
        (fun arguments ->
          viewer arguments (fun viewer ->
              Lwt.return_ok (Yojson.Safe.Util.(member "payload" (member "reply" (Protocol.inbound_to_json (Protocol.Replied (arrangement t viewer))))))));
      tool "commit" "Records one finished gesture's changes to the owner's arrangement of a named layout, as the shell commits them."
        Integration.Client.Changes
        [
          ("device", device);
          ("form", form);
          ("layout", ("string", "The named layout the changes belong to; documents belong to every layout."));
          ( "changes",
            ( "array",
              "Each with its tag: resized {split, sizes: [{pane, size}]}, folded {pane, fold}, picked {host, item}, arranged {groups: [{tabs, active}], focused}, marked {review, file, mark}, placed {view, place: stacked {stack, index} | floating {x, y, width, height}}, unplaced {view}, maximized {pane: left|right|bottom|editors}, restored, reset." ) );
        ]
        [ "device"; "form"; "layout"; "changes" ]
        (fun arguments ->
          viewer arguments (fun viewer ->
              match (text "layout" arguments, Yojson.Safe.Util.member "changes" arguments) with
              | Some layout, `List items -> (
                  match
                    List.fold_right
                      (fun item rest -> Result.bind rest (fun rest -> Result.map (fun change -> change :: rest) (Protocol.layout_change_of_json item)))
                      items (Ok [])
                  with
                  | Ok changes ->
                      commit t viewer ~by:0 ~layout changes;
                      Lwt.return_ok (`Assoc [ ("layout", `String layout); ("changes", `Int (List.length changes)) ])
                  | Error (`Protocol _) -> Lwt.return_error (failed "malformed_change" [ ("changes", `List items) ]))
              | _ -> Lwt.return_error (failed "missing_argument" [ ("argument", `String "layout, changes") ])));
    ]
