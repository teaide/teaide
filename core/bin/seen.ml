type t = {
  project : string;
  config : string;
  packs : string list;
  present : Self.Catalogue.presence list ref;
  focus : Self.Ref.t option ref;
  changed : (float * string list) ref;  (** When the working tree was last read, and the files it had changed. *)
  terminals : Self.Catalogue.terminal list ref;  (** The terminal sessions as [pty_list] last answered. *)
}

let create ~project ~config ~packs = { project; config; packs; present = ref []; focus = ref None; changed = ref (neg_infinity, []); terminals = ref [] }

let watch t hub =
  let rec asked () =
    let open Lwt.Syntax in
    let* answer = Integration.Hub.call hub ~integration:"terminal" ~tool:"pty_list" (`Assoc []) in
    (match answer with
    | Ok (`Assoc fields) ->
        t.terminals :=
          List.filter_map
            (function
              | `Assoc session -> (
                  let text key = match List.assoc_opt key session with Some (`String text) -> Some text | _ -> None in
                  match (text "id", text "title") with
                  | Some id, Some title ->
                      Some
                        {
                          Self.Catalogue.id;
                          title;
                          command = text "command";
                          cwd = Option.value ~default:"" (text "cwd");
                          run =
                            (match text "state" with
                            | Some "exited" -> Ended (match List.assoc_opt "exitCode" session with Some (`Int code) -> Some code | _ -> None)
                            | Some _ | None -> Runs);
                        }
                  | _ -> None)
              | _ -> None)
            (match List.assoc_opt "sessions" fields with Some (`List sessions) -> sessions | _ -> [])
    | Ok _ | Error _ -> ());
    let* () = Lwt_unix.sleep 2. in
    asked ()
  in
  Lwt.bind (Integration.Hub.connected hub) asked

let presence t people =
  t.present :=
    List.map
      (fun (presence : Collab.Room.presence) ->
        let said key = match presence.here with `Assoc fields -> (match List.assoc_opt key fields with Some (`String text) when text <> "" -> Some text | _ -> None) | _ -> None in
        let (Protocol.Person_id person) = presence.person.id in
        { Self.Catalogue.person; name = Collab.Person.Name.to_string presence.person.name; file = said "file"; item = said "item" })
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
  let files =
    match now -. fst !(t.changed) < 2. with
    | true -> snd !(t.changed)
    | false ->
        let read =
          match Unix.open_process_args_in "git" [| "git"; "-C"; t.project; "status"; "--porcelain"; "--untracked-files=normal" |] with
          | exception Unix.Unix_error _ -> []
          | channel ->
              let lines = In_channel.input_lines channel in
              ignore (Unix.close_process_in channel);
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
                lines
        in
        t.changed := (now, read);
        read
  in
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
      (match List.assoc_opt "integrations" (Integration.Hub.read hub [ "integrations" ]) with
      | Some (`List entries) ->
          List.filter_map
            (fun entry ->
              match entry with
              | `Assoc fields -> (
                  match (List.assoc_opt "name" fields, List.assoc_opt "title" fields) with
                  | Some (`String name), Some (`String title) -> Some { Self.Catalogue.name; title }
                  | Some (`String name), _ -> Some { Self.Catalogue.name; title = name }
                  | _ -> None)
              | _ -> None)
            entries
      | Some _ | None -> []);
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
           (fun (place : Machines.Known.t) ->
             match List.exists (fun (machine : Machines.Registry.machine) -> machine.alias = place.alias) reached with
             | true -> None
             | false -> Some { Self.Catalogue.alias = place.alias; reach = Known place.host })
           (Machines.Registry.known machines));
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
