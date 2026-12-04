type t = {
  project : string;
  config : string;
  packs : string list;
  present : Self.Catalogue.presence list ref;
  focus : Self.Ref.t option ref;
  changed : (float * string list) ref;  (** When the working tree was last read, and the files it had changed. *)
}

let create ~project ~config ~packs = { project; config; packs; present = ref []; focus = ref None; changed = ref (neg_infinity, []) }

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

let read t ~host ~hub ~machines ~layouts =
  let now = Unix.gettimeofday () in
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
        ~some:(fun (desktop : Layers.Desktop.t) -> List.map (fun (command : Layers.Desktop.command) -> { Self.Catalogue.id = command.id; title = command.title }) desktop.commands)
        desktop;
    layouts = Option.fold ~none:[] ~some:(fun (desktop : Layers.Desktop.t) -> List.map fst desktop.layouts) desktop @ layouts;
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
    focus = !(t.focus);
    custom =
      Result.fold ~error:(fun _ -> Self.Catalogue.no_custom)
        ~ok:(fun settings ->
          Option.fold ~none:Self.Catalogue.no_custom
            ~some:(fun json -> Result.value ~default:Self.Catalogue.no_custom (Self.Catalogue.custom_of_json json))
            (Layers.Settings.resolve ~locks:Layers.Settings.empty settings "self"))
        (Layers.Settings.read (List.fold_left Filename.concat t.config [ "workspace"; "settings.json" ]));
  }
