(** The files the working tree had changed when it was last read, and when it is due to be read again. *)
type changed = { files : string list; next : next }

and next = Being_read | Due of float

type t = {
  project : string;
  config : string;
  packs : string list;
  present : Self.Catalogue.presence list ref;
  focus : Self.Ref.t option ref;
  changed : changed ref;
  terminals : Self.Catalogue.terminal list ref;  (** The terminal sessions as [pty_list] last answered. *)
}

module Wire = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type location = { file : string option; [@option] item : string option [@option] } [@@deriving of_json]

  type terminal = {
    id : string option; [@option]
    title : string option; [@option]
    command : string option; [@option]
    cwd : string option; [@option]
    state : string option; [@option]
    exit_code : int option; [@key "exitCode"] [@option]
  }
  [@@deriving of_json]

  type sessions = { sessions : terminal list option [@option] } [@@deriving of_json]
end

let create ~project ~config ~packs = { project; config; packs; present = ref []; focus = ref None; changed = ref { files = []; next = Due neg_infinity }; terminals = ref [] }

let watch t hub =
  let rec asked () =
    let open Lwt.Syntax in
    let arguments = (Derived.Empty.to_json Derived.Empty.Empty :> Yojson.Safe.t) in
    let* answer = Integration.Hub.call hub ~integration:"terminal" ~tool:"pty_list" arguments in
    (match answer with
    | Ok json -> (
        match Derived.read Wire.sessions_of_json json with
        | Ok { sessions } ->
            t.terminals :=
              List.filter_map
                (fun (session : Wire.terminal) ->
                  match (session.id, session.title) with
                  | Some id, Some title ->
                      Some
                        {
                          Self.Catalogue.id;
                          title;
                          command = session.command;
                          cwd = Option.value ~default:"" session.cwd;
                          run = (match session.state with Some "exited" -> Ended session.exit_code | Some _ | None -> Runs);
                        }
                  | _ -> None)
                (Option.value ~default:[] sessions)
        | Error _ -> ())
    | Error _ -> ());
    let* () = Lwt_unix.sleep 2. in
    asked ()
  in
  Lwt.bind (Integration.Hub.connected hub) asked

let presence t people =
  t.present :=
    List.map
      (fun (presence : Collab.Room.presence) ->
        let said = function Some "" -> None | value -> value in
        let here = Result.value ~default:{ Wire.file = None; item = None } (Derived.read Wire.location_of_json presence.here) in
        let (Protocol.Person_id person) = presence.person.id in
        { Self.Catalogue.person; name = Collab.Person.Name.to_string presence.person.name; file = said here.file; item = said here.item })
      people

let focused_file t path =
  t.focus :=
    Option.fold
      ~none:(Option.bind !(t.focus) (fun (ref : Self.Ref.t) -> match ref.kind with File -> None | _ -> Some ref))
      ~some:(Self.Ref.make File)
      path

let focused_ref t uri = t.focus := Option.bind uri (fun uri -> Result.to_option (Self.Ref.of_uri uri))

let read t ~host ~hub ~machines ~store ~sheets =
  let now = Unix.gettimeofday () in
  let shown = Option.bind (Layout.Arranging.current sheets) (function "" -> None | name -> Some name) in
  let listed out =
    List.filter_map
      (fun line ->
        match String.length line > 3 with
        | false -> None
        | true ->
            let path = String.sub line 3 (String.length line - 3) in
            Some
              (Option.fold ~none:path
                 ~some:(fun arrow -> String.sub path (arrow + 4) (String.length path - arrow - 4))
                 (List.find_opt (fun at -> at + 4 <= String.length path && String.sub path at 4 = " -> ") (List.init (String.length path) Fun.id))))
      (String.split_on_char '\n' out)
  in
  let looked () =
    Lwt.map
      (fun ran ->
        let ended = Unix.gettimeofday () in
        t.changed :=
          {
            files = (match ran with Ok { Git_program.status = Unix.WEXITED 0; out; _ } -> listed out | Ok _ | Error (`Git_program Git_program.Not_installed) -> !(t.changed).files);
            next = Due (ended +. Float.max 2. (9. *. (ended -. now)));
          })
      (Lwt.catch
         (fun () -> Git_program.run ~env:[ ("GIT_OPTIONAL_LOCKS", "0") ] [ "-C"; t.project; "status"; "--porcelain"; "--untracked-files=normal" ])
         (fun _ -> Lwt.return_error (`Git_program Git_program.Not_installed)))
  in
  (match !(t.changed).next with
  | Due at when at <= now ->
      t.changed := { !(t.changed) with next = Being_read };
      Lwt.async looked
  | Due _ | Being_read -> ());
  let files = !(t.changed).files in
  let desktop = Widgets.Host.desktop host in
  {
    Self.Catalogue.views =
      Option.fold ~none:[]
        ~some:(fun (desktop : Layers.Desktop.t) ->
          List.map
            (fun (view : Layers.Desktop.view) ->
              { Self.Catalogue.id = view.id; title = view.title; drawn_by = (match view.shows with Widget_named name -> Some name | Drawn | System _ | Opens _ -> None) })
            desktop.views)
        desktop;
    commands =
      Option.fold ~none:[]
        ~some:(fun (desktop : Layers.Desktop.t) ->
          List.map
            (fun (command : Layers.Desktop.command) ->
              {
                Self.Catalogue.id = command.id;
                title = command.title;
                takes =
                  (match command.run with
                  | Show view | Hide view | Toggle view -> (
                      match String.starts_with ~prefix:"widget:" view with
                      | true -> Self.Ref.make Widget (String.sub view 7 (String.length view - 7))
                      | false -> Self.Ref.make View view)
                  | Switch layout -> Self.Ref.make Layout layout
                  | Open _ | Palette _ | Choose _ | Lead | Arrange _ | Tell -> None);
              })
            desktop.commands)
        desktop;
    layouts = Option.fold ~none:[] ~some:(fun (desktop : Layers.Desktop.t) -> List.map fst desktop.layouts) desktop @ List.map fst (Layout.Arranging.named sheets);
    packs = t.packs;
    programs = Widgets.Host.programs host;
    integrations =
      List.map (fun (summary : Integration.Hub.Summary.t) -> { Self.Catalogue.name = summary.name; title = summary.title }) (Integration.Hub.summaries hub);
    files;
    present = !(t.present);
    machines =
      (let reached = Machines.Registry.machines machines in
       { Self.Catalogue.alias = Unix.gethostname (); reach = Here }
       :: List.map
            (fun (machine : Machines.Registry.machine) ->
              {
                Self.Catalogue.alias = machine.alias;
                reach =
                  Reached
                    (String.concat " · "
                       (match machine.state with
                       | Connecting -> [ "connecting"; machine.path ]
                       | Connected { mount } -> [ "connected"; machine.path ^ " mounted as " ^ mount ]
                       | Offline { mount; why } -> [ "offline: " ^ why; machine.path ^ " mounted as " ^ mount ]
                       | Failed failure -> [ "not connected: " ^ Machines.Failure.explained failure ]));
              })
            reached
       @ List.filter_map
           (fun (place : Machines.Known.said) ->
             match List.exists (fun (machine : Machines.Registry.machine) -> machine.alias = place.alias) reached with
             | true -> None
             | false -> Some { Self.Catalogue.alias = place.alias; reach = Known })
           (Machines.Known.told (Machines.Registry.known machines)));
    terminals = !(t.terminals);
    store_apps =
      List.map
        (fun (entry : Store.Index.entry) ->
          let latest = (Store.Index.latest entry).version in
          {
            Self.Catalogue.name = Apps.App.Name.to_string entry.name;
            title = entry.title;
            summary = entry.summary;
            holding =
              Option.fold ~none:Self.Catalogue.Listed
                ~some:(fun (installed : Store.Installed.t) ->
                  let ordered (version : Apps.App.Version.t) = (version.major, version.minor, version.patch) in
                  Installed
                    {
                      version = Apps.App.Version.to_string installed.app.version;
                      newer = (match compare (ordered latest) (ordered installed.app.version) > 0 with true -> Some (Apps.App.Version.to_string latest) | false -> None);
                    })
                (Store.Installed.find ~config:t.config entry.name);
          })
        (Store.Service.cached store);
    focus = !(t.focus);
    arranged =
      {
        layout = shown;
        placed =
          Option.fold ~none:[]
            ~some:(fun layout ->
              let changes = Layout.Arrangement.rebuilt sheets ~layout in
              let shut = List.filter_map (function Protocol.Layout_folded { pane; fold = Pane_shut } -> Some pane | _ -> None) changes in
              List.filter_map
                (fun (host, view) ->
                  match (List.mem host [ "left"; "right"; "bottom" ], List.mem host shut) with
                  | true, false -> Some (view, "the " ^ host ^ " dock of " ^ layout)
                  | true, true | false, _ -> None)
                (Layout.Arrangement.picks sheets ~layout))
            shown;
      };
    today =
      (let tm = Unix.localtime now in
       fst (Unix.mktime { tm with tm_sec = 0; tm_min = 0; tm_hour = 0 }));
    custom =
      Result.fold ~error:(fun _ -> Self.Catalogue.no_custom)
        ~ok:(fun settings ->
          Option.fold ~none:Self.Catalogue.no_custom
            ~some:(fun json -> Result.value ~default:Self.Catalogue.no_custom (Self.Catalogue.custom_of_json json))
            (Layers.Settings.resolve ~locks:Layers.Settings.empty settings "self"))
        (Layers.Settings.read (List.fold_left Filename.concat t.config [ "workspace"; "settings.json" ]));
  }
