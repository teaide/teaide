module Wire = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type location = { item : string option [@option] } [@@deriving of_json]
  type presence = { here : Derived.Foreign.t } [@@deriving to_json]
  type attachment = { kind : string; file : string; name : string; media : string; item : Protocol.waiting_item option [@option] } [@@deriving to_json]
  type goal = { kind : string; goal : string } [@@deriving to_json]
  type project = { url : string } [@@deriving of_json]
  type opened = { project : project } [@@deriving of_json]
end

let owner_name () =
  Option.value ~default:"owner"
    (List.find_map
       (fun variable -> Option.bind (Sys.getenv_opt variable) (fun text -> Result.to_option (Result.map Collab.Person.Name.to_string (Collab.Person.Name.of_string text))))
       [ "TEAIDE_NAME"; "USER"; "LOGNAME" ])

let owner_handle profile name =
  Option.fold ~none:(Team.Handle.of_name name)
    ~some:(fun (profile : Onboarding.Profile.t) -> Result.value ~default:(Team.Handle.of_name name) (Team.Handle.of_string profile.person))
    profile

let () =
  match Node.Cli.parse (List.tl (Array.to_list Sys.argv)) with
  | Error failure ->
      prerr_endline Node.Cli.usage;
      prerr_endline
        ("teaide: "
        ^ Yojson.Safe.to_string (match failure with `Cli error -> Node.Cli.json_of_error error | `Target error -> Node.Target.json_of_error error));
      exit (Verbs.code Usage)
  | Ok (Core { project; shell; packs; mode; page }) -> (
      Lwt_main.run (Login_path.adopted ());
      let shown address =
        match page with
        | Node.Cli.Printed -> ()
        | In_window ->
            (match Node.Window.open_ address with
            | Ok (App_window _ | Default_browser _) -> ()
            | Error (`Window error) -> prerr_endline ("teaide: the page is not opened, " ^ Node.Window.explained error ^ "; open the address above in a browser"))
      in
      let room, project =
        Option.fold
          ~none:(Node.Served.Launcher { started_in = Sys.getcwd () }, Node.Home.launcher (Node.Home.resolve ()))
          ~some:(fun folder -> (Node.Served.Project, folder))
          project
      in
      let beside part built =
        Option.value (Node.Bundle.folder ~executable:Sys.executable_name part)
          ~default:(List.fold_left Filename.concat (Filename.dirname Sys.executable_name) (Filename.parent_dir_name :: Filename.parent_dir_name :: built))
      in
      let root = Option.value shell ~default:(beside Shell [ "shell"; "www" ]) in
      let packs = Option.value packs ~default:(beside Packs [ "packs" ]) in
      (match Telemetry.start ~project ~service:Telemetry.Core with
      | Ok () | Error (`Telemetry Telemetry.Started) -> ()
      | Error (`Telemetry (Telemetry.Unwritable { path; problem })) ->
          Printf.eprintf "teaide: telemetry is off, %s: %s\n%!" path (Unix.error_message problem));
      let lock =
        match Node.Lock.take ~project ~home:(Node.Home.resolve ()).root with
        | Ok (Held lock) -> lock
        | Error (`Lock (Node.Lock.Unwritable report)) ->
            prerr_endline ("teaide: cannot lock the project for this core: " ^ report);
            exit 1
        | Ok (Running holder) ->
            let rec attached (holder : Node.Lock.holder) =
              match (holder.at, Node.Lock.current ~project) with
              | Starting, Live later when later.pid = holder.pid ->
                  Unix.sleepf 0.2;
                  attached later
              | Serving _, Live later when later.pid = holder.pid && later.at = holder.at ->
                  Unix.sleepf 1.;
                  attached holder
              | (Starting | Serving _), (Live _ | Stale) ->
                  prerr_endline "teaide: the core this one attached to is gone; start TeaIDE again";
                  exit 1
            in
            let rec served (holder : Node.Lock.holder) =
              match (holder.at, Node.Lock.current ~project) with
              | Serving address, _ ->
                  Printf.eprintf "teaide: a core already runs on %s (pid %d, since %s); this one attaches to it at its address and writes nothing\n%!"
                    project holder.pid
                    (let at = Unix.localtime holder.since in
                     Printf.sprintf "%04d-%02d-%02d %02d:%02d" (at.tm_year + 1900) (at.tm_mon + 1) at.tm_mday at.tm_hour at.tm_min);
                  Printf.printf "TeaIDE: %s\n%!" address;
                  shown address;
                  attached holder
              | Starting, Live later when later.pid = holder.pid ->
                  Unix.sleepf 0.2;
                  served later
              | Starting, (Live _ | Stale) ->
                  prerr_endline "teaide: the core that was starting on this project is gone; start TeaIDE again";
                  exit 1
            in
            served holder
      in
      at_exit (fun () -> Node.Lock.release lock);
      match Log.open_ ~dir:project with
      | Error (`Log (Log.Unreadable report)) ->
          prerr_endline ("teaide: cannot open the log: " ^ report);
          exit 1
      | Error (`Log (Log.Out_of_order { line; seq })) ->
          Printf.eprintf "teaide: log line %d is corrupt: seq %d is out of order\n" line seq;
          exit 1
      | Ok log ->
          Sys.set_signal Sys.sigpipe (Sys.Signal_handle ignore);
          Option.iter (fun owner -> Lwt.async (fun () -> Lwt.map (fun () -> exit 0) (Lwt.bind (Node.Lifetime.ended owner) Runtimes.Wire.end_all))) (Node.Lifetime.given ());
          Result.iter_error
            (fun (`Local_state report) -> prerr_endline ("teaide: .teaide/.gitignore is not written: " ^ report))
            (Node.Local_state.keep_out_of_git ~project);
          let root_dir = project in
          let session = Protocol.Session_id (Printf.sprintf "s_%x" (int_of_float (Unix.time ()))) in
          Option.iter
            (fun (mend : Log.mend) ->
              Printf.eprintf "teaide: the log held %d stray %s from another core; they are dropped, and the file as it was is kept at %s\n%!"
                (List.length mend.lines) (match mend.lines with [ _ ] -> "line" | _ -> "lines") mend.backup;
              ignore (Log.append log ~session (Log_repaired { backup = mend.backup; lines = mend.lines })))
            (Log.mended log);
          Result.iter_error (fun (`Trust (Trust.Unwritable { path; report })) -> Printf.eprintf "teaide: the trust is not saved, %s: %s\n%!" path report)
            (Option.fold ~none:(Trust.preset ~project) ~some:(fun general -> Trust.grant ~project:general) (Node.Home.readied (Node.Home.resolve ()) project));
          let adopted () =
            match Toolchain.adopt project with
            | Toolchain.Adopted found -> found
            | Toolchain.Fallen_back { inherited; error } ->
                prerr_endline ("teaide: the project's toolchain is not used: " ^ Toolchain.said error);
                inherited
          in
          let standing () = match room with Node.Served.Launcher _ -> Trust.Trusted | Project -> Trust.standing ~project in
          let toolchain =
            match standing () with
            | Trusted -> adopted ()
            | Untrusted _ ->
                prerr_endline "teaide: this folder is not trusted yet; nothing from it runs until its owner trusts it in the shell";
                Toolchain.inherited ()
          in
          let kernel = Commands.create log (Workspace.at project) ~toolchain ~session in
          let hub = Integration.Hub.start ~project:root_dir ~path:(Integration.Hub.near Sys.executable_name) in
          let display = Display.create () in
          let config = Layers.Stack.config () in
          let skills =
            Skills.Catalog.roots ~config ~project:root_dir
              ~built_in:(match Sys.getenv_opt "TEAIDE_SKILLS" with Some folder when folder <> "" -> folder | Some _ | None -> beside Skills [ "skills" ])
          in
          let shell_address, located = Lwt.wait () in
          let core = Servers.Core.started ~widest:(Agents.widest ~project:root_dir hub) in
          Servers.Core.served core ~project:root_dir;
          let studio =
            Studio.create log ~session ~project:root_dir ~core ~data:(List.fold_left Filename.concat skills.built_in [ "ui-ux-pro-max"; "data" ]) ~shell:shell_address
          in
          let door =
            let profile = Result.to_option (Onboarding.Profile.read ~config) in
            let org_folder = Filename.concat config "org" in
            let owner_name = owner_name () in
            Team.Door.create log ~session ~project:root_dir
              ~org:
                (match profile with
                | Some _ when Sys.file_exists org_folder -> org_folder
                | Some _ | None -> List.fold_left Filename.concat root_dir [ ".teaide"; "team" ])
              ~owner:
                {
                  handle = owner_handle profile owner_name;
                  name = owner_name;
                  email = "";
                  team = Option.fold ~none:"" ~some:(fun (profile : Onboarding.Profile.t) -> profile.team) profile;
                  title = "";
                  layer = Option.map (fun (profile : Onboarding.Profile.t) -> profile.role) profile;
                  github = None;
                }
          in
          let veil = Team.Veil.create ~folder:root_dir in
          Lwt.async (fun () ->
              Lwt.bind (Lwt.map (Team.Veil.own veil) (Integration.Hub.secrets hub)) (fun () -> Team.Veil.warmed veil (Log.since log 0)));
          let starters = [ "home" ] in
          let members () =
            let owner = Team.Door.owner door in
            List.map
              (fun (member : Team.Member.t) : Widgets.Host.member ->
                {
                  handle = Team.Handle.to_string member.profile.handle;
                  name = member.profile.name;
                  role = Team.Role.to_protocol member.role;
                  rights = List.map Team.Right.to_string (Team.Right.held member.role);
                })
              (owner
              :: List.filter_map
                   (function
                     | Team.Roster.Active (member : Team.Member.t) when Team.Handle.compare member.profile.handle owner.profile.handle <> 0 -> Some member
                     | Active _ | Departed _ -> None)
                   (Team.Roster.entries (Team.Door.roster door)))
          in
          let pairing = Devices.Pairing.create ~log ~session ~dir:(Node.Home.resolve ()).root ~project:root_dir in
          let wifi =
            Devices.Wifi.create ~home:(Node.Home.resolve ()).root
              ~pinned:
                (Option.map
                   (fun text ->
                     match Devices.Lan.parse text with
                     | Ok lan -> lan
                     | Error (`Lan refusal) ->
                         prerr_endline
                           ("teaide: TEAIDE_LAN must be a private IPv4 address of this machine, optionally with a port, not " ^ text
                           ^ (match refusal with
                             | Devices.Lan.Not_ipv4 -> " (not an IPv4 address)"
                             | Devices.Lan.Not_private -> " (not a private address)"
                             | Devices.Lan.Bad_port -> " (the port is not 1 to 65535)"));
                         exit 1)
                   (Sys.getenv_opt "TEAIDE_LAN"))
          in
          let invites () =
            let now = Unix.gettimeofday () in
            List.filter_map
              (fun (invite : Team.Invite.t) ->
                match invite.state with
                | Live when invite.expires > now ->
                    Some
                      {
                        Widgets.Host.invite = invite.id;
                        name = invite.name;
                        role = Team.Role.to_protocol invite.role;
                        expires = int_of_float invite.expires;
                        scope = Team.Invite.Scope.to_protocol invite.scope;
                        company = (match invite.audience with Anyone -> None | Company { name; _ } -> Some (Cloud_wire.Name.to_string name));
                        by = Team.Handle.to_string invite.by;
                      }
                | Live | Revoked _ -> None)
              (Team.Door.invites door)
          in
          let paired () =
            List.map
              (fun (device : Devices.Device.t) -> { Widgets.Host.device = device.id; name = Collab.Person.Name.to_string device.name })
              (Devices.Pairing.devices pairing)
          in
          let poke = ref (fun () -> ()) in
          let reached = ref (fun () -> (Protocol.Local, "")) in
          let crew = ref (fun (_ : Team.Room.t) -> []) in
          let account =
            Cloud.Account.create ~config
              ~server:(Cloud_wire.Origin.of_string (Option.value (Sys.getenv_opt "TEAIDE_CLOUD") ~default:Release.cloud_origin))
              ~device:(Cloud_verbs.this_computer ()) ~browse:Cloud_verbs.browse ~every:2.
              ~changed:(fun () -> !poke ())
          in
          let kept () =
            match
              Team.Door.keep door
              (match Cloud.Account.company account with
              | Some (Inside { company = { rule = Only_company; domain; _ }; _ }) -> Some domain
              | Some (Inside { company = { rule = Unless_chosen; _ }; _ } | Outside | Proving _) | None -> None)
            with
            | `Same -> ()
            | `Turned -> Lwt.async (fun () -> Cloud.Account.announce account)
          in
          let signed () =
            match (Cloud.Account.standing account, Cloud.Account.attempt account) with
            | Unconfigured, _ -> Widgets.Host.No_cloud
            | Signed_out _, Pending { way; started; until } ->
                Signing_in
                  {
                    code = Cloud_wire.User_code.to_string started.code;
                    way = (match way with With provider -> Cloud_wire.Provider.to_string provider | At_work _ -> "sso");
                    until;
                  }
            | Signed_out _, (Idle | Ended _ as attempt) ->
                let offer =
                  Option.fold ~none:Widgets.Host.Unread
                    ~some:(fun (offer : Cloud_wire.Pending.offer) ->
                      Widgets.Host.Offered
                        {
                          providers = List.map Cloud_wire.Provider.to_string offer.providers;
                          sso = (match offer.at_work with Sso_offered -> Sso_offered | No_sso -> No_sso);
                          local = (match offer.local with Local_offered -> Local_offered | No_local -> No_local);
                        })
                    (Cloud.Account.offer account)
                in
                Signed_out { offer; ended = (match attempt with Ended Expired -> Expired | Ended (Failed report) -> Failed report | Idle | Pending _ -> Not_ended) }
            | Signed_in credentials, _ ->
                Signed_in
                  {
                    name = Cloud_wire.Name.to_string credentials.account.name;
                    device = Cloud_wire.Name.to_string credentials.device.name;
                    via = Cloud_wire.Via.to_string credentials.via;
                  }
          in
          let shown_owner () =
            match Cloud.Account.standing account with
            | Signed_in credentials -> Cloud_wire.Name.to_string credentials.account.name
            | Unconfigured | Signed_out _ -> String.capitalize_ascii (Team.Door.owner door).profile.name
          in
          let backed (by : Protocol.steerer option) session =
            Backing.answering
              (Result.fold ~ok:Model.backing ~error:(fun _ -> Model.backing Model.absent) (Model.read_for ~project:root_dir session))
              ~asker:
                (Option.fold ~none:`Owner
                   ~some:(fun (by : Protocol.steerer) ->
                     match String.equal by.person (Team.Handle.to_string (Team.Door.owner door).profile.handle) with true -> `Owner | false -> `Someone_else)
                   by)
          in
          let answering by session =
            Result.map_error (fun plan -> Protocol.Plan_owner_only { report = Backing.owner_only plan ~owner:(shown_owner ()) }) (backed by session)
          in
          let platform = Node.Platform.local () in
          let enrolled () =
            match Cloud.Account.standing account with
            | Unconfigured | Signed_out _ -> []
            | Signed_in credentials ->
                let listed = Cloud.Account.devices account in
                let here (device : Cloud_wire.Device.t) : Widgets.Host.here =
                  match Cloud_wire.Device.Id.equal device.id credentials.device.id with true -> This_device | false -> Elsewhere
                in
                List.map
                  (fun (device : Cloud_wire.Device.t) : Widgets.Host.enrolled ->
                    {
                      device = Cloud_wire.Device.Id.to_string device.id;
                      name = Cloud_wire.Name.to_string device.name;
                      here = here device;
                      form =
                        (match (device.kind, here device, platform) with
                        | Some Phone, _, _ -> Phone
                        | Some Computer, This_device, Ok { os = Darwin; _ } -> Mac
                        | Some Computer, (This_device | Elsewhere), _ -> Computer
                        | None, _, _ -> Unrecorded);
                    })
                  (Option.fold ~none:[ credentials.device ] ~some:(fun _ -> []) (List.find_opt (fun device -> here device = This_device) listed) @ listed)
          in
          let host =
            Widgets.Host.create log ~hub ~core ~project:root_dir ~session
              ~packs:[ packs; List.fold_left Filename.concat config [ "org"; "packs" ] ]
              ~display
              ~workspace:
                {
                  starters;
                  config;
                  compiled = Filename.concat (Node.Home.resolve ()).root "compiled";
                  mode;
                  viewers = Organization.viewers ~door;
                  members;
                  invites;
                  secrets =
                    (let memo = Hashtbl.create 2 and looking = ref Lwt.return_unit in
                     fun scope ->
                       let stamp = (Log.last log, int_of_float (Unix.gettimeofday () /. 30.)) in
                       match Hashtbl.find_opt memo scope with
                       | Some (`Settled (made, found)) when made = stamp -> found
                       | Some (`Looking found) -> found
                       | (Some (`Settled _) | None) as known ->
                           let found = Option.fold ~none:[] ~some:(function `Settled (_, found) | `Looking found -> found) known in
                           let events = Log.since log 0 in
                           Hashtbl.replace memo scope (`Looking found);
                           looking :=
                             (let open Lwt.Syntax in
                              let* () = !looking in
                              let* () = Team.Veil.warmed veil events in
                              let+ () = Lwt.pause () in
                              let found = Team.Veil.check veil events scope in
                              Hashtbl.replace memo scope (`Settled (stamp, found));
                              !poke ());
                           found);
                  paired;
                  asks =
                    (fun () ->
                      List.map (fun (ask : Devices.Pairing.asked) -> { Protocol.pairing = ask.pairing; name = ask.name; code = ask.code; expires = ask.expires }) (Devices.Pairing.asks pairing));
                  account = signed;
                  enrolled;
                  company = (fun () -> Cloud.Account.company account);
                  owner = shown_owner;
                  agents = (fun room -> !crew room);
                  reach = (fun () -> !reached ());
                  wifi =
                    (fun () ->
                      match Devices.Wifi.standing wifi with
                      | Opened { lan; port } -> Widgets.Host.Wifi_on (Devices.Wifi.origin ~lan ~port)
                      | Closed { lan; port } -> Wifi_off (Devices.Wifi.origin ~lan ~port)
                      | Unavailable report -> Wifi_unavailable report);
                }
          in
          kept ();
          poke :=
            (fun () ->
              kept ();
              Widgets.Host.poke host);
          let seen = Seen.create ~project:root_dir ~config ~packs:starters in
          let arranged, arranging = Lwt.wait () in
          let machines =
            Machines.Registry.create log ~session ~project:root_dir
              ~socket:
                (match room with
                | Node.Served.Project -> Option.bind (Sys.getenv_opt "TEAIDE_DAEMON_SOCKET") (function "" -> None | path -> Some path)
                | Launcher _ -> Some (Node.Home.socket (Node.Home.resolve ())))
              (Servers.Core.mounts core)
          in
          let agents = Agents.create ~widget_host:host log ~session ~project:root_dir ~toolchain ~hub ~skills ~studio ~core ~sight:(Widgets.Host.sighted host ~patience:15.) ~outlines:(fun () -> Widgets.Host.outlines host) ~thoughts:(Widgets.Host.thoughts host) ~person:config ~arranged ~machines in
          let converse =
            let machine = Node.Home.resolve () in
            let registered () = List.map (fun (entry : Node.Registry.entry) -> entry.folder.real) (Node.Registry.entries (Node.Registry.saved (Node.Home.registry machine))) in
            match
              Converse.create log ~session ~project:root_dir ~machine:{ data = machine.root; config; general = Node.Home.general machine; registered } ~agents ~hub
            with
            | Ok converse -> converse
            | Error (`Store (Chat.Store.Unreadable { path; report } | Unwritable { path; report }) | `Home (Chat.Home.Unreadable { path; report } | Unwritable { path; report })) ->
                Printf.eprintf "teaide: cannot open the conversations, %s: %s\n" path report;
                exit 1
          in

          let rooms =
            Rooms.create log ~session ~agents ~project:root_dir ~words:(Converse.spoken converse) ~sight:(fun (by : Protocol.steerer) ->
                match by.person = Team.Handle.to_string (Team.Door.owner door).profile.handle with
                | true -> Lanes.Catchup.Every_chat
                | false -> (
                    let theirs = List.filter (fun (invite : Team.Invite.t) -> Team.Handle.to_string invite.handle = by.person) (Team.Door.invites door) in
                    let live = List.filter_map (fun (invite : Team.Invite.t) -> match invite.state with Live -> Some invite.scope | Revoked _ -> None) theirs in
                    match (theirs, List.exists (function Team.Invite.Scope.Project -> true | Chat _ -> false) live) with
                    | [], _ | _ :: _, true -> Every_chat
                    | _ :: _, false ->
                        Held_to
                          (List.filter_map
                             (function
                               | Team.Invite.Scope.Project -> None
                               | Chat room -> (
                                   match Team.Room.session room with Thread_session { conversation = Conversation_id key } -> Some key | Goal_session _ -> None))
                             live)))
          in
          let room_chat conversation () =
            Lwt_result.map
              (fun (place : Converse.room_place) ->
                ({
                   checkout = place.checkout;
                   title = place.title;
                   owner = { person = Team.Handle.to_string (Team.Door.owner door).profile.handle; name = shown_owner () };
                   agent = Model.chat_agent ~project:root_dir (Thread_session { conversation });
                 }
                  : Rooms.chat))
              (Converse.room_place converse conversation)
          in
          let bringing = Bringing.Host.create log ~session ~rooms ~agents ~door ~veil ~chat:room_chat in
          crew := (fun room -> Team.Crew.in_chat room ~mark:(Converse.mark converse (Team.Room.session room)) (Log.since log 0));
          let author (person : Collab.Person.t) =
            Converse.person converse person.id ~name:(Collab.Person.Name.to_string person.name) ~colour:(Collab.Colour.to_string person.colour)
          in
          let collab =
            Collab.Relay.create ~log ~session ~dir:root_dir
              ~present:(fun people ->
                Seen.presence seen people;
                Widgets.Host.present host
                  (`List
                    (List.map
                       (fun (presence : Collab.Room.presence) ->
                         Derived.merged ~own:[ "here" ]
                           (Wire.presence_to_json { here = Derived.Foreign.taken presence.here })
                           (Collab.Person.to_json presence.person))
                       (List.rev
                          (List.fold_left
                             (fun kept (presence : Collab.Room.presence) ->
                               match kept with
                               | (last : Collab.Room.presence) :: _ when last.person.id = presence.person.id -> kept
                               | _ -> presence :: kept)
                             []
                             (List.stable_sort
                                (fun (a : Collab.Room.presence) (b : Collab.Room.presence) ->
                                  let placed (presence : Collab.Room.presence) =
                                    match Derived.read Wire.location_of_json presence.here with
                                    | Ok { item = Some _ } -> 0
                                    | Ok _ | Error _ -> 1
                                  in
                                  compare (a.person.id, placed a) (b.person.id, placed b))
                                people))))))
              ~conversations:
                { command = (fun person command -> Converse.command converse ~role:person.role ~author:(author person) command); recorded = Converse.recorded converse }
              {
                owner =
                  Option.value
                    (List.find_map
                       (fun (variable, written) ->
                         Option.bind (Sys.getenv_opt variable) (fun text ->
                             Result.to_option (Collab.Person.Name.of_string (written text))))
                       [ ("TEAIDE_NAME", Fun.id); ("USER", String.capitalize_ascii); ("LOGNAME", String.capitalize_ascii) ])
                    ~default:(Result.get_ok (Collab.Person.Name.of_string "owner"));
                remote =
                  Option.map
                    (fun text ->
                      match Collab.Origin.parse text with
                      | Ok remote -> remote
                      | Error (`Origin _) ->
                          prerr_endline ("teaide: TEAIDE_ORIGIN must be a bare https:// origin, not " ^ text);
                          exit 1)
                    (Sys.getenv_opt "TEAIDE_ORIGIN");
              }
          in
          let owner = author (Collab.Relay.owner collab) in
          let layouts = Layout.Store.open_ log ~session ~owner:(Collab.Relay.owner collab).id ~dir:root_dir in
          let store = Store.Service.create log ~session ~config ~changed:(fun () -> Widgets.Host.poke host) in
          Lwt.wakeup_later arranging
            {
              Agents.layouts;
              person = (Collab.Relay.owner collab).id;
              first = (match room with Node.Served.Launcher _ -> "Chat only" | Project -> "Agents");
              seen =
                (fun () ->
                  Seen.read seen ~host ~hub ~machines ~store ~sheets:(Layout.Store.sheets layouts { person = (Collab.Relay.owner collab).id; device = "agents"; form = Desktop_form }));
            };
          Result.iter_error
            (fun problem -> prerr_endline ("teaide: the turns the last run left open were not closed: " ^ Yojson.Basic.to_string (Protocol.problem_to_json problem)))
            (Converse.cut_off converse);
          Result.iter_error
            (fun problem -> prerr_endline ("teaide: the Ask questions were not migrated: " ^ Yojson.Basic.to_string (Protocol.problem_to_json problem)))
            (Converse.migrate converse ~asker:owner);
          Result.iter_error
            (fun (`Hub problem) ->
              prerr_endline ("teaide: the agents integration did not start: " ^ Integration.Hub.said (`Hub problem)))
            (Roster.host log ~session ~project:root_dir ~skills agents converse ~owner ~members ~answers:answering hub);
          Result.iter_error
            (fun (`Hub problem) ->
              prerr_endline ("teaide: the design integration did not start: " ^ Integration.Hub.said (`Hub problem)))
            (Studio.host studio hub);
          Result.iter_error
            (fun (`Hub problem) ->
              prerr_endline ("teaide: the code integration did not start: " ^ Integration.Hub.said (`Hub problem)))
            (Agents.host agents);
          Result.iter_error
            (fun (`Hub problem) -> prerr_endline ("teaide: the room integration did not start: " ^ Integration.Hub.said (`Hub problem)))
            (Rooms.host rooms hub);
          Result.iter_error
            (fun (`Hub problem) ->
              prerr_endline ("teaide: the node integration did not start: " ^ Integration.Hub.said (`Hub problem)))
            (Node.Served.host hub ~project:root_dir ~room
               ~allow_projects:(fun folder ->
                 Consent.granted log ~session For_teaide
                   ~said:("Allow TeaIDE to find and open projects under " ^ folder ^ " for this session?")
                   (Teagent_question { question = "Find and open projects under " ^ folder })));
          Result.iter_error
            (fun (`Hub problem) ->
              prerr_endline ("teaide: the web integration did not start: " ^ Integration.Hub.said (`Hub problem)))
            (Web.host hub (Web.backend ()));
          let browser =
            Browse.Page.create
              ~profile:(List.fold_left Filename.concat config [ "projects"; Layers.Stack.project_id root_dir; "browser"; "profile" ])
              ~console:(List.fold_left Filename.concat root_dir [ ".teaide"; "browser"; "console.log" ])
              ~journal:(fun body -> ignore (Log.append log ~session body))
              ~past:(List.map (fun (event : Protocol.event) -> event.body) (Log.since log 0))
          in
          Result.iter_error
            (fun (`Hub problem) ->
              prerr_endline ("teaide: the browser integration did not start: " ^ Integration.Hub.said (`Hub problem)))
            (Browse.Tools.host hub browser);
          Result.iter_error
            (fun (`Hub problem) ->
              prerr_endline ("teaide: the machines integrations did not start: " ^ Integration.Hub.said (`Hub problem)))
            (Machines.Registry.host machines hub);
          Result.iter_error
            (fun (`Hub problem) ->
              prerr_endline ("teaide: the layout integration did not start: " ^ Integration.Hub.said (`Hub problem)))
            (Layout.Store.host layouts ~owner:(Collab.Relay.owner collab).id hub);
          Result.iter_error
            (fun (`Hub problem) -> prerr_endline ("teaide: the os integration did not start: " ^ Integration.Hub.said (`Hub problem)))
            (Widgets.Proposals.host host log ~session hub);
          Result.iter_error
            (fun (`Hub problem) -> prerr_endline ("teaide: the apps integration did not start: " ^ Integration.Hub.said (`Hub problem)))
            (Widgets.Scaffold.host hub ~within:(Filename.concat config "widgets") ~author:(Team.Handle.to_string (Team.Door.owner door).profile.handle)
               ~checked:(fun folder -> Widgets.Host.checked host ~folder));
          Result.iter_error
            (fun (`Hub problem) -> prerr_endline ("teaide: the store integration did not start: " ^ Integration.Hub.said (`Hub problem)))
            (Store.Service.host store hub);
          let onboarding =
            match Onboarding.Host.start log ~session ~config ~owner hub with
            | Ok onboarding -> Some onboarding
            | Error (`Profile Onboarding.Profile.No_profile) -> None
            | Error (`Profile (Onboarding.Profile.Unreadable report | Onboarding.Profile.Incomplete report)) ->
                prerr_endline ("teaide: the profile is not read, so onboarding is off: " ^ report);
                None
            | Error (`Hub problem) ->
                prerr_endline ("teaide: the work and onboarding integrations did not start: " ^ Integration.Hub.said (`Hub problem));
                None
          in
          let answer ~by access verdict ~note =
            Option.fold ~none:(Error (Protocol.Access_not_found { access })) ~some:(fun onboarding -> Onboarding.Host.answer onboarding ~by ~access verdict ~note) onboarding
          in
          let pulls = Inbox.Pulls.create log ~session hub in
          Result.iter_error
            (fun (`Hub problem) -> prerr_endline ("teaide: the queue integration did not start: " ^ Integration.Hub.said (`Hub problem)))
            (Inbox.Pulls.host pulls);
          let waiting = Waiting.Service.create ~hub ~project:root_dir in
          Result.iter_error
            (fun (`Hub problem) -> prerr_endline ("teaide: the waiting integration did not start: " ^ Integration.Hub.said (`Hub problem)))
            (Waiting.Service.host waiting);
          let settle proposal verdict =
            let settled = match verdict with `Accept -> Layers.Proposal.accept log ~session ~within:[ config; List.fold_left Filename.concat root_dir [ ".teaide"; "workspace" ] ] proposal | `Decline -> Layers.Proposal.decline log ~session proposal in
            match settled with
            | Ok _ ->
                Widgets.Host.poke host;
                Ok ()
            | Error (`Proposal (Layers.Proposal.Unknown proposal)) -> Error (Protocol.Proposal_not_found { proposal })
            | Error (`Proposal (Layers.Proposal.Settled proposal)) -> Error (Protocol.Proposal_settled { proposal })
            | Error (`Proposal (Layers.Proposal.Unwritten { path; report })) -> Error (Protocol.Layer_unwritten { path; report })
          in
          let exported scope =
            Result.fold
              ~ok:(fun (written : Evidence.Export.written) ->
                Protocol.Info
                  {
                    info =
                      Evidence_exported
                        {
                          html = written.html;
                          json = written.json;
                          changes = written.pack.summary.changes;
                          independent = written.pack.summary.independent;
                          exceptions = List.length written.pack.summary.exceptions;
                        };
                  })
              ~error:(fun (`Export error) -> Protocol.Problem { problem = Evidence_unexported { report = Evidence.Export.explained error } })
              (Result.bind scope (fun scope -> Evidence.Export.beside ~project:root_dir ~now:(Unix.gettimeofday ()) scope { authors = Any_author; standing = Any_standing }))
          in
          let input_submit ~context ~by ~text ~reply =
            Lwt.bind (Store.Service.listed store) (fun listed ->
            let opened view said = reply (Protocol.Info { info = Store_opened { view; said } }) in
            match Option.map (fun asked -> (asked, Store.Asked.view asked)) (Store.Asked.read ~listed text) with
            | Some ((Open_store | Search _ | Show _), view) -> opened view "The Store is open."
            | Some (Install name, view) ->
                Lwt.bind (Store.Service.install store name) (function
                  | Ok said -> opened view said
                  | Error report -> reply (Protocol.Problem { problem = Store_failed { report } }))
            | Some (Update_all, view) -> Lwt.bind (Store.Service.update_all store) (opened view)
            | None ->
            match (Self.New_app.read text, Widgets.Blueprint.asked text, Evidence.Asked.read ~now:(Unix.gettimeofday ()) text) with
            | None, None, Some period -> reply (exported (Ok (Evidence.Pack.Period period)))
            | Some { name; starter }, _, _ ->
                let widget = Protocol.Widget_id (Apps.App.Name.module_name name) in
                reply
                  (Result.fold
                     ~ok:(fun _ -> Protocol.Info { info = Widget_created { widget } })
                     ~error:(function
                       | `Scaffold (Widgets.Scaffold.Exists _) -> Protocol.Problem { problem = Widget_exists { widget } }
                       | `Scaffold (Widgets.Scaffold.Unwritable _ | Unmade _) -> Protocol.Problem { problem = Widget_unwritable { widget } })
                     (Widgets.Scaffold.write
                        { name; starter; author = Team.Handle.to_string (Team.Door.owner door).profile.handle }
                        ~within:(Filename.concat config "widgets")))
            | None, Some order, _ -> Widgets.Host.make host order ~reply
            | None, None, None ->
                reply
                  (Result.fold
                     ~ok:(fun goal -> Protocol.Info { info = Goal_started { goal } })
                     ~error:(fun problem -> Protocol.Problem { problem })
                     (Agents.start agents ~where:Core_folder ~context ~by:(Some by) text)))
          in
          let opened_chat ~reply posted =
            Lwt.bind posted (function
              | Error problem -> reply (Protocol.Problem { problem })
              | Ok (posted : Converse.posted) ->
                  Lwt.async (fun () -> Lwt.map ignore posted.answer);
                  reply (Protocol.Chat_opened { session = Thread_session { conversation = posted.conversation } }))
          in
          let writer_of (by : Protocol.steerer) =
            if String.equal by.person (Team.Handle.to_string (Team.Door.owner door).profile.handle) then owner
            else Result.fold ~ok:(fun name -> author (Collab.Relay.welcome collab name)) ~error:(fun _ -> owner) (Collab.Person.Name.of_string by.name)
          in
          let grooming (by : Protocol.steerer) conversation partner =
            let session = Protocol.Thread_session { conversation } in
            let second =
              Option.fold ~none:(Ok ())
                ~some:(fun (agent : Model.agent) ->
                  Result.map ignore
                    (Result.map_error (fun plan -> Protocol.Plan_owner_only { report = Backing.owner_only plan ~owner:(shown_owner ()) })
                       (Backing.answering (Model.backing agent.model)
                          ~asker:(match String.equal by.person (Team.Handle.to_string (Team.Door.owner door).profile.handle) with true -> `Owner | false -> `Someone_else))))
                (Model.connected ~project:root_dir partner)
            in
            match (Result.bind (answering (Some by) (Some session)) (fun (_ : Backing.answering) -> second), Rooms.found rooms conversation, Converse.chat_state converse session) with
            | (Error _ as refused), _, _ -> refused
            | Ok (), Some _, _ -> Error (Protocol.Correction_refused { report = "In a room, ask one of its agents instead: a task is thought through in a chat with one agent." })
            | Ok (), None, Some (Chat_working _ | Chat_needs_you _ | Chat_needs_run _ | Chat_needs_capability _ | Chat_needs_consent _) ->
                Error (Correction_refused { report = "This chat is still working. Think the task through once it is done." })
            | Ok (), None, (Some (Chat_done | Chat_failed | Chat_idle) | None) -> Ok ()
          in
          let groomed ~by ~attachments ~reply conversation partner text =
            match grooming by conversation partner with
            | Error problem -> reply (Protocol.Problem { problem })
            | Ok () ->
                Lwt.bind (Converse.groomed converse ~author:(writer_of by) ~attachments conversation partner text) (function
                  | Ok () -> reply (Protocol.Chat_opened { session = Thread_session { conversation } })
                  | Error problem -> reply (Protocol.Problem { problem }))
          in
          let send_chat ~(by : Protocol.steerer) ~text ~attachments ~session ~delivery ~addressed ~reply =
            let opened session = reply (Protocol.Chat_opened { session }) in
            let writer = writer_of by in
            let items =
              List.map
                (fun (attachment : Protocol.chat_attachment) ->
                  (Wire.attachment_to_json { kind = "attachment"; file = attachment.file; name = attachment.name; media = attachment.media; item = attachment.item } :> Yojson.Safe.t))
                attachments
            in
            let context = `List items in
            Lwt.bind
              (Result.fold ~error:(fun _ -> Lwt.return [])
                 ~ok:(fun parsed -> Lwt.map (Result.value ~default:[]) (Assist.Context.resolve ~project:root_dir ~hub ~recall:(Converse.recall converse) log parsed))
                 (Assist.Context.parse context))
            @@ fun resolved ->
            let refused problem = reply (Protocol.Problem { problem }) in
            let answered posted = opened_chat ~reply posted in
            let owned go = Result.fold ~ok:(fun (_ : Backing.answering) -> go ()) ~error:refused (answering (Some by) session) in
            let scope : Sessions.Words.scope =
              match (session : Protocol.session_ref option) with Some (Thread_session _) -> Conversation | None | Some (Goal_session _) -> Standalone
            in
            match (session, Sessions.Words.read ~scope text) with
            | None, Question _ -> owned (fun () -> answered (Converse.ask converse ~author:writer ~context text))
            | None, (Setting _ | Addressed _ | Follow _) ->
                owned (fun () ->
                    input_submit ~context:resolved ~by ~text ~reply:(function Protocol.Info { info = Goal_started { goal } } -> opened (Goal_session { goal }) | other -> reply other))
            | Some (Thread_session { conversation } as session), _ -> (
                match Rooms.heard rooms ~by ~chat:(room_chat conversation) ~said:(fun () -> Converse.said converse ~author:writer conversation text) ~addressed conversation text with
                | Taken taken -> Lwt.bind taken (function Ok () -> opened session | Error problem -> refused problem)
                | Not_a_room ->
                let owner = shown_owner () in
                let heard report =
                  Lwt.bind (Converse.said converse ~author:writer conversation text) (function
                    | Ok () -> Lwt.bind (opened session) (fun () -> refused (Protocol.Heard_unanswered { report }))
                    | Error problem -> refused problem)
                in
                let asker = match String.equal by.person (Team.Handle.to_string (Team.Door.owner door).profile.handle) with true -> `Owner | false -> `Someone_else in
                match (backed (Some by) (Some session), asker, Model.read_for ~project:root_dir (Some session)) with
                | Error plan, _, _ -> heard (Backing.heard_only plan ~owner)
                | Ok _, `Someone_else, Error (`Model Protocol.Setup_untrusted) ->
                    heard (Printf.sprintf "%s hasn’t let agents run in this project yet. %s sees your message." owner owner)
                | Ok _, `Someone_else, Error (`Model _) -> heard (Printf.sprintf "%s hasn’t set up a model here yet. %s sees your message." owner owner)
                | Ok (_ : Backing.answering), (`Owner | `Someone_else), (Ok _ | Error _) ->
                let steering () =
                  match delivery with
                  | None | Some Protocol.Send_now -> Converse.steer converse ~author:writer conversation text
                  | Some (After_turn | Send_queued _ | Raise_queued _ | Remove_queued _) -> None
                in
                match Converse.destination converse conversation with
                | Steer goal -> (
                    match Agents.send agents ~by:by.name ~author:(Some by) ~context:resolved ~to_:(Goal goal) ~mixed:Keep_here text with
                    | Error problem -> refused problem
                    | Ok (Started _ | Followed _ | Interjected _ | Changed _ | Asked _ | Elsewhere _) -> opened session)
                | Answer -> (
                  match Converse.groom_answered converse ~author:writer conversation text with
                  | Some taken -> Lwt.bind taken (function Ok () -> opened session | Error problem -> refused problem)
                  | None ->
                  match (steering (), delivery, Converse.chat_state converse session) with
                  | Some sent, _, _ -> Lwt.bind sent (function Ok () -> opened session | Error problem -> refused problem)
                  | None, None, Some (Chat_working _ | Chat_needs_you _ | Chat_needs_run _ | Chat_needs_capability _ | Chat_needs_consent _) ->
                      Converse.waits converse session { by; message = { text; attachments } };
                      opened session
                  | None, _, _ -> answered (Converse.reply converse ~author:writer ~context conversation text)))
            | Some (Goal_session { goal } as session), _ ->
                owned @@ fun () -> (
                match Agents.send agents ~by:by.name ~author:(Some by) ~context:resolved ~to_:(Goal goal) ~mixed:Keep_here text with
                | Error problem -> refused problem
                | Ok (Started { goal }) -> opened (Goal_session { goal })
                | Ok (Followed _ | Interjected _ | Changed _ | Asked _ | Elsewhere _) -> opened session)
          in
          let delivery_log body = ignore (Log.append log ~session body) in
          let queued () = Chats.Delivery.of_events (Log.since log 0) in
          let queue_finished number failure = delivery_log (Chat_queue_finished { number; failure; withdrawn = None }) in
          let dispatch (item : Chats.Delivery.message) ~delivery ~reply =
            delivery_log (Chat_queue_started { number = item.number });
            let answered = ref (Protocol.Problem { problem = Correction_refused { report = "The core could not send this queued message." } }) in
            let send () =
              send_chat ~by:item.by ~text:item.text ~attachments:item.attachments ~session:(Some item.chat) ~delivery ~addressed:None
                ~reply:(fun response -> answered := response; Lwt.return_unit)
            in
            Lwt.bind (Lwt.catch send (fun _ -> Lwt.return_unit)) (fun () ->
                queue_finished item.number
                  (match !answered with
                  | Protocol.Chat_opened _ | Problem { problem = Heard_unanswered _ } -> None
                  | Problem { problem = Model_not_configured { setup = Helpers_need_key } } -> Some Model.helpers_need_key
                  | Problem { problem = Model_not_configured _ } -> Some "Choose a model before sending this message."
                  | Problem { problem = Correction_refused { report } } -> Some report
                  | _ -> Some "The core could not send this queued message.");
                reply !answered)
          in
          let run_delivery () =
            List.iter
              (fun (item : Chats.Delivery.message) ->
                match item.phase with
                | Dispatching -> queue_finished item.number (Some "The core restarted while sending this queued message.")
                | Pending | Failed _ -> ())
              (queued ());
            let rec drain () =
              let seen = Log.last log in
              let pending = List.filter (fun (item : Chats.Delivery.message) -> item.phase = Pending) (queued ()) in
              let ready =
                List.find_map (fun (item : Chats.Delivery.message) ->
                    match Converse.chat_state converse item.chat with
                    | Some (Chat_working _ | Chat_needs_you _ | Chat_needs_run _ | Chat_needs_capability _ | Chat_needs_consent _) -> None
                    | Some (Chat_done | Chat_failed | Chat_idle) -> Some (`Send item)
                    | None -> Some (`Gone item.number)) pending
              in
              match ready with
              | None ->
                  let wake = function
                    | Protocol.Chat_queued _ -> Some ()
                    | (Goal_ended _ | Decision_answered _ | Question_answered _ | Question_failed _ | Groom_changed _ | Room_turn_ended _) when pending <> [] -> Some ()
                    | _ -> None
                  in
                  Lwt.bind (Log.awaited log ~from:seen wake) (fun () -> Lwt.bind (Lwt.pause ()) drain)
              | Some (`Gone number) ->
                  queue_finished number (Some "This chat is no longer available.");
                  drain ()
              | Some (`Send item) ->
                  Lwt.bind (dispatch item ~delivery:(Some Protocol.After_turn) ~reply:(fun _ -> Lwt.return_unit))
                    (fun () -> Lwt.bind (Lwt.pause ()) drain)
            in
            drain ()
          in
          let uploaded uploads =
            let folder = Attachments.folder ~project:root_dir in
            List.fold_left
              (fun kept (upload : Protocol.chat_upload) ->
                Result.bind kept (fun kept ->
                    Result.map (fun attachment -> kept @ [ attachment ])
                      (Result.map_error (fun (`Attachment error) -> Protocol.Attachment_refused { name = upload.name; report = Attachments.explained error }) (Attachments.kept ~folder upload))))
              (Ok []) uploads
          in
          let chat_say ~by ~text ~attachments:uploads ~session ~delivery ~addressed ~groom_with ~reply =
            match uploaded uploads with
            | Error problem -> reply (Protocol.Problem { problem })
            | Ok attachments ->
            match (groom_with, session) with
            | Some partner, Some (Protocol.Thread_session { conversation }) -> groomed ~by ~attachments ~reply conversation partner text
            | Some _, (Some (Goal_session _) | None) -> reply (Protocol.Problem { problem = Correction_refused { report = "Start a new chat to think a task through." } })
            | None, _ ->
            let forwarding =
              match delivery with
              | None | Some (Protocol.Send_now | After_turn) -> session
              | Some (Send_queued _ | Raise_queued _ | Remove_queued _) -> None
            in
            match Option.bind forwarding (fun chat -> Option.map (fun sent -> (chat, sent)) (Converse.forwarded converse chat { by; message = { text; attachments } })) with
            | Some (chat, Ok ()) -> reply (Protocol.Chat_opened { session = chat })
            | Some (_, Error problem) -> reply (Protocol.Problem { problem })
            | None ->
            let delivery =
              match (delivery, session) with
              | Some Protocol.After_turn, Some (Protocol.Thread_session { conversation }) ->
                  Option.fold ~none:delivery ~some:(fun _ -> Some Protocol.Send_now) (Rooms.found rooms conversation)
              | _ -> delivery
            in
            let waiting chat = List.filter (fun (item : Chats.Delivery.message) -> item.chat = chat) (queued ()) in
            let requeued chat changed =
              match changed with
              | None -> reply (Protocol.Problem { problem = Correction_refused { report = "This message is no longer in the queue." } })
              | Some bodies ->
                  List.iter delivery_log bodies;
                  reply (Protocol.Chat_opened { session = chat })
            in
            match (delivery, session) with
            | Some (Protocol.Send_queued { number }), Some chat ->
                (match
                   List.find_opt
                     (fun (item : Chats.Delivery.message) ->
                       item.chat = chat && item.phase = Pending
                       && Option.fold ~none:(item.by = by) ~some:(fun number -> item.number = number) number)
                     (queued ())
                 with
                | Some item -> dispatch item ~delivery:(Some Protocol.Send_now) ~reply
                | None -> reply (Protocol.Chat_opened { session = chat }))
            | Some (Protocol.Raise_queued { number }), Some chat -> requeued chat (Chats.Delivery.raising ~by number (waiting chat))
            | Some (Protocol.Remove_queued { number }), Some chat -> requeued chat (Chats.Delivery.removing ~by number (waiting chat))
            | Some (Protocol.Send_queued _ | Raise_queued _ | Remove_queued _), None -> reply (Protocol.Problem { problem = Turn_empty })
            | Some Protocol.After_turn, Some chat ->
                let text = String.trim text in
                (match (text, Converse.chat_state converse chat) with
                | "", _ -> reply (Protocol.Problem { problem = Turn_empty })
                | text, _ when String.length text > 16_384 -> reply (Protocol.Problem { problem = Turn_too_long { length = String.length text } })
                | _, None ->
                    reply
                      (Protocol.Problem
                         {
                           problem =
                             (match chat with Goal_session { goal } -> Goal_not_found { goal } | Thread_session { conversation } -> Conversation_not_found { conversation });
                         })
                | _, Some _ ->
                    delivery_log (Chat_queued { chat; by; text; attachments = (match attachments with [] -> None | _ :: _ -> Some attachments); before = None });
                    reply (Protocol.Chat_opened { session = chat }))
            | (None | Some Send_now), _ | Some After_turn, None -> send_chat ~by ~text ~attachments ~session ~delivery ~addressed ~reply
          in
          let released ~by ~reply session (held : Projects.Places.held) =
            let answered = function
              | Protocol.Problem { problem } as refused ->
                  Lwt.bind
                    (Converse.unstarted converse session held
                       (Converse.plainly problem))
                    (fun () -> reply refused)
              | answered -> reply answered
            in
            match (session, held.groom_with) with
            | Protocol.Thread_session { conversation }, Some partner -> groomed ~by ~attachments:held.message.attachments ~reply:answered conversation partner held.message.text
            | (Thread_session _ | Goal_session _), (Some _ | None) ->
            match (session, Option.bind held.said (fun said -> Result.to_option (Chat.Ulid.of_string said))) with
            | Protocol.Thread_session { conversation }, Some said -> opened_chat ~reply:answered (Converse.resumed converse ~author:owner conversation held said)
            | (Thread_session _ | Goal_session _), _ ->
                send_chat ~by ~text:held.message.text ~session:(Some session) ~delivery:None ~addressed:None ~attachments:held.message.attachments ~reply:answered
          in
          let elsewhere =
            {
              Commands.widget_event = Widgets.Host.event host;
              widget_undo =
                (fun ~question ~widget ~reply ->
                  Lwt.bind (Agents.undo_widget agents ~question ~widget) (function
                    | Ok () -> Lwt.return_unit
                    | Error problem -> reply (Protocol.Problem { problem })));
              widget_pointer = Widgets.Host.pointer host;
              tool_call =
                (fun ~call ~integration ~tool ~arguments ~reply ->
                  Lwt.bind (Integration.Hub.call hub ~integration ~tool arguments) (function
                    | Ok result -> reply (Protocol.Tool_answered { call; result })
                    | Error error -> reply (Protocol.Tool_refused { call; problem = Integration.Hub.problem ~integration ~tool error })));
              input_submit =
                (fun ~by ~text ~reply ->
                  Result.fold
                    ~ok:(fun (_ : Backing.answering) -> input_submit ~context:[] ~by ~text ~reply)
                    ~error:(fun problem -> reply (Protocol.Problem { problem }))
                    (answering (Some by) None));
              browser =
                (fun ~by command ~reply ->
                  let answered answer = Lwt.bind answer (function Ok answer -> reply answer | Error problem -> reply (Protocol.Problem { problem })) in
                  let quiet answer = Lwt.bind answer (function Ok () -> Lwt.return_unit | Error problem -> reply (Protocol.Problem { problem })) in
                  match command with
                  | Browser_look { after } -> answered (Browse.Page.look browser ~by ~after)
                  | Browser_fit { width; height } -> quiet (Browse.Page.fit browser ~width ~height)
                  | Browser_open { url } -> quiet (Browse.Page.opened browser ~by url)
                  | Browser_input { input } -> quiet (Browse.Page.input browser ~by input)
                  | Browser_go { go } -> quiet (Browse.Page.went browser ~by go)
                  | Browser_copy { take } -> answered (Browse.Page.copied browser ~by take)
                  | Browser_hand_back -> Lwt.return (Browse.Page.hand_back browser ~by)
                  | Browser_hover { x; y; aim } -> answered (Browse.Page.hover browser ~by ~x ~y aim)
                  | Browser_pick { at } -> answered (Browse.Page.pick browser ~by at)
                  | Browser_pins -> answered (Lwt.return_ok (Browse.Page.pinned browser))
                  | Browser_logs -> answered (Browse.Page.logs browser)
                  | Browser_forget { origin } -> quiet (Browse.Page.forget browser origin)
                  | Browser_resolve { pin } -> quiet (Lwt.return (Result.map_error (Browse.Page.failed "resolve") (Browse.Page.resolve browser ~by:(Resolved_by_person { by }) pin)))
                  | Browser_pin { words; parts; session; addressed } -> (
                      let keep upload =
                        Result.map_error (fun (`Attachment error) -> Attachments.explained error) (Attachments.kept ~folder:(Attachments.folder ~project:root_dir) upload)
                      in
                      match Browse.Page.pin browser ~by ~words ~parts ~session ~keep with
                      | Error problem -> reply (Protocol.Problem { problem })
                      | Ok (pin, uploads) ->
                          chat_say ~by
                            ~text:(match String.trim words with "" -> Printf.sprintf "Pin %d" pin.pin | words -> words)
                            ~attachments:uploads ~session:(Some session) ~delivery:None ~addressed ~groom_with:None ~reply)
                  | _ -> Lwt.return_unit);
              chat_say;
              chat_start =
                (fun ~by ~conversation ~text ~reply ->
                  let session = Protocol.Thread_session { conversation } in
                  match (Build.code_edits, Result.map Model.chat_transport (Model.read_for ~project:root_dir (Some session))) with
                  | In_session, Ok Native ->
                      chat_say ~by ~text:(Printf.sprintf "Do it: %s" text) ~attachments:[] ~session:(Some session) ~delivery:None ~addressed:None ~groom_with:None ~reply
                  | In_session, (Ok Hosted | Error _) | Through_work, _ ->
                  Result.fold ~error:(fun problem -> reply (Protocol.Problem { problem })) ~ok:(fun (_ : Backing.answering) ->
                  Lwt.bind (Converse.started converse ~by ~attachments:[] conversation text) (function
                    | Ok _ -> reply (Protocol.Chat_opened { session = Thread_session { conversation } })
                    | Error problem -> reply (Protocol.Problem { problem })))
                  (answering (Some by) (Some (Thread_session { conversation }))));
              groom_step =
                (fun ~by ~conversation ~groom step ~reply ->
                  let allowed =
                    match step with
                    | Groom_stop | Groom_change -> Ok ()
                    | Groom_begin | Groom_decline | Groom_answer _ | Groom_decide | Groom_start ->
                        Result.bind (Converse.groom_partner converse conversation groom) (grooming by conversation)
                  in
                  match allowed with
                  | Error problem -> reply (Protocol.Problem { problem })
                  | Ok () ->
                      Lwt.bind (Converse.groom_stepped converse ~author:(writer_of by) conversation groom step) (function
                        | Ok None -> reply (Protocol.Chat_opened { session = Thread_session { conversation } })
                        | Ok (Some posted) -> opened_chat ~reply (Lwt.return_ok posted)
                        | Error problem -> reply (Protocol.Problem { problem })));
              chat_action = (fun ~action ~reply -> opened_chat ~reply (Converse.action converse ~author:owner action));
              chat_new =
                (fun ~by ~text ~place ~attachments:uploads ~waiting:key ~groom_with ~reply ->
                  let begin_ place text uploads =
                    match uploaded uploads with
                    | Error problem -> reply (Protocol.Problem { problem })
                    | Ok attachments ->
                        Lwt.bind (Converse.begun converse ~author:owner ~attachments ~groom_with place text) (function
                          | Error problem -> reply (Protocol.Problem { problem })
                          | Ok (conversation, There _) -> reply (Protocol.Chat_opened { session = Thread_session { conversation } })
                          | Ok (_, Here) -> Converse.release converse (released ~by ~reply))
                  in
                  Result.fold ~error:(fun problem -> reply (Protocol.Problem { problem })) ~ok:(fun (_ : Backing.answering) ->
                  match key with
                  | None -> begin_ place text uploads
                  | Some key ->
                      Lwt.bind (Waiting.Service.attached waiting key) (function
                        | Error report -> reply (Protocol.Problem { problem = Protocol.Attachment_refused { name = key; report } })
                        | Ok (upload, words) ->
                            begin_ (Protocol.New_in_project { folder = root_dir }) (match String.trim text with "" -> words | said -> said) (uploads @ [ upload ])))
                  (answering (Some by) None));
              chat_delete =
                (fun ~conversation ~reply ->
                  Lwt.bind (Converse.deleted converse ~role:Owner ~author:owner conversation) (function
                    | Ok () -> Lwt.return_unit
                    | Error problem -> reply (Protocol.Problem { problem })));
              chat_edits =
                (fun ~session ~choice ~reply ->
                  Result.fold ~ok:Lwt.return ~error:(fun problem -> reply (Protocol.Problem { problem })) (Converse.edits_chosen converse session choice));
              chat_place =
                (fun ~session ~change ~reply ->
                  Lwt.bind (Converse.placed converse session change) (function
                    | Ok () -> reply (Protocol.Chat_opened { session })
                    | Error problem -> reply (Protocol.Problem { problem })));
              worktree_retire =
                (fun ~path ~work ~reply ->
                  Lwt.bind (Converse.retired converse path work) (function Ok () -> Lwt.return_unit | Error problem -> reply (Protocol.Problem { problem })));
              widget_create =
                (fun ~name ~integration ~tool ~arguments ->
                  Widgets.Host.make host (Widgets.Blueprint.tool ~name ~integration ~tool arguments));
              widget_create_from_bus = (fun ~name ~source -> Widgets.Host.make host (Widgets.Blueprint.bus ~name ~source));
              auto_view = Widgets.Host.view host;
              goal_stop =
                (fun ~goal ~reply ->
                  Result.fold ~ok:Lwt.return ~error:(fun problem -> reply (Protocol.Problem { problem })) (Agents.stop_goal agents goal));
              question_stop =
                (fun ~question ~keep ~reply ->
                  let stopped =
                    Option.fold ~none:(fun () -> Lwt.return (Converse.stopped converse question))
                      ~some:(fun revision () -> Agents.keep_preview agents ~question revision) keep
                  in
                  Lwt.bind (stopped ()) (Result.fold ~ok:Lwt.return ~error:(fun problem -> reply (Protocol.Problem { problem }))));
              question_look = (fun ~question ~reply -> Lwt.bind (Agents.look agents question) (fun command -> reply (Protocol.Question_looked { question; command })));
              question_skip =
                (fun ~question ~command ~reply ->
                  Lwt.bind (Agents.skip agents question ~command)
                    (Result.fold ~ok:Lwt.return ~error:(fun problem -> reply (Protocol.Problem { problem }))));
              goal_continue =
                (fun ~goal ~budget ~reply ->
                  Result.fold ~ok:Lwt.return
                    ~error:(fun problem -> reply (Protocol.Problem { problem }))
                    (Agents.continue_goal agents ~by:(Collab.Person.Name.to_string (Collab.Relay.owner collab).name) goal ~budget));
              agent_stop =
                (fun ~agent ~reply ->
                  Result.fold ~ok:Lwt.return ~error:(fun problem -> reply (Protocol.Problem { problem })) (Agents.stop_agent agents agent));
              agent_retry =
                (fun ~agent ~reply ->
                  Result.fold ~ok:Lwt.return ~error:(fun problem -> reply (Protocol.Problem { problem })) (Agents.retry_agent agents agent));
              editor_focused =
                (fun ~path ->
                  Seen.focused_file seen path;
                  Widgets.Host.focus host ~path);
              ref_focused =
                (fun ~ref ->
                  Seen.focused_ref seen ref;
                  Lwt.return_unit);
              person_active = (fun () -> Widgets.Host.active host);
              chat_present = (fun ~session -> Widgets.Host.entered host ~session);
          chat_open = (fun ~widget ~subject -> Widgets.Host.handed host ~widget ~subject);
              evidence_export = (fun ~scope ~reply -> reply (exported (Evidence.Export.scope ~now:(Unix.gettimeofday ()) scope)));
              widget_drop =
                (fun ~widget ->
                  Widgets.Host.drop host ~widget;
                  Lwt.return_unit);
              widget_restore = (fun ~widget ~reply -> Widgets.Host.restore host ~widget ~reply);
              room_rule =
                (fun ~by ~conversation agents ~reply ->
                  Result.fold ~ok:(fun () -> Lwt.return_unit) ~error:(fun problem -> reply (Protocol.Problem { problem })) (Bringing.Host.rule bringing ~by conversation agents));
              room_pause =
                (fun ~by ~conversation ~agent state ~reply ->
                  Lwt.bind (Bringing.Host.pause bringing ~by conversation ~agent state)
                    (Result.fold ~ok:(fun () -> Lwt.return_unit) ~error:(fun problem -> reply (Protocol.Problem { problem }))));
              room_remove =
                (fun ~by ~conversation ~agent ~reply ->
                  Lwt.bind (Bringing.Host.remove bringing ~by conversation ~agent)
                    (Result.fold ~ok:(fun () -> Lwt.return_unit) ~error:(fun problem -> reply (Protocol.Problem { problem }))));
              room_bring =
                (fun ~by ~conversation runtime terms ~reply ->
                  Lwt.bind (Bringing.Host.bring bringing ~by conversation runtime terms)
                    (Result.fold ~ok:(fun () -> Lwt.return_unit) ~error:(fun problem -> reply (Protocol.Problem { problem }))));
              room_offers = (fun ~by ~conversation ~reply -> reply (Bringing.Host.offers bringing ~by conversation));
              room_owner_answer =
                (fun ~by ~conversation ~agent ~ask answer ~reply ->
                  Result.fold ~ok:(fun () -> Lwt.return_unit) ~error:(fun problem -> reply (Protocol.Problem { problem })) (Bringing.Host.answered bringing ~by conversation ~agent ~ask answer));
              queue =
                (fun ~by ~session act ~reply ->
                  let waiting () =
                    List.filter_map
                      (fun (item : Chats.Delivery.message) ->
                        match item.phase with
                        | Pending when item.chat = session -> Some { Protocol.number = item.number; text = item.text; by = item.by }
                        | Pending | Dispatching | Failed _ -> None)
                      (queued ())
                  in
                  let listed () = reply (Protocol.Queue_listed { session; queued = waiting () }) in
                  let moved number delivery =
                    match List.exists (fun (queued : Protocol.queued_chat_message) -> queued.number = number) (waiting ()) with
                    | false -> reply (Protocol.Problem { problem = Correction_refused { report = "This message is no longer in the queue." } })
                    | true ->
                        chat_say ~by ~text:"" ~attachments:[] ~session:(Some session) ~delivery:(Some delivery) ~addressed:None ~groom_with:None ~reply:(function
                          | Protocol.Problem _ as refused -> reply refused
                          | _ -> listed ())
                  in
                  match (act : Commands.queue_act) with
                  | Listed -> listed ()
                  | Raised number -> moved number (Raise_queued { number })
                  | Sent number -> moved number (Send_queued { number = Some number })
                  | Removed number -> moved number (Remove_queued { number }));
              plan =
                (fun ~by ~conversation act ~reply ->
                  let changed change =
                    Lwt.bind (Rooms.changed rooms conversation ~by change)
                      (Result.fold
                         ~ok:(fun (task, lease) -> reply (Protocol.Plan_changed { conversation; task; lease }))
                         ~error:(fun problem -> reply (Protocol.Problem { problem })))
                  in
                  match (act : Commands.plan_act) with
                  | Read ->
                      Option.fold (Rooms.found rooms conversation)
                        ~none:(reply (Protocol.Problem { problem = Room_not_found { conversation } }))
                        ~some:(fun room ->
                          let shown = Lanes.Room.shown room in
                          reply (Protocol.Plan_listed { conversation; tasks = shown.plan; next_lease = shown.next_lease }))
                  | Written title -> changed (Rooms.Write title)
                  | Retitled { task; title } -> changed (Rooms.Retitle { task; title })
                  | Given { task; agent; lease } -> changed (Rooms.Give { task; agent; lease }));
            }
          in
          let team =
            Organization.team log ~session ~project:root_dir ~config ~door ~veil hub ~pulls
              {
                diff =
                  (fun command ->
                    let refused = ref None in
                    Lwt.map
                      (fun () -> Option.fold ~none:(Ok ()) ~some:Result.error !refused)
                      (Commands.handle kernel elsewhere command ~runs:(fun _ -> Lwt.return_error Protocol.Owner_only)
                         ~by:{ person = Team.Handle.to_string (Team.Door.owner door).profile.handle; name = (Team.Door.owner door).profile.name }
                         ~reply:(function
                        | Protocol.Problem { problem } ->
                            refused := Some problem;
                            Lwt.return_unit
                        | _ -> Lwt.return_unit)));
                layer = settle;
                access = answer;
              }
          in
          let keys =
            let file = List.fold_left Filename.concat root_dir [ ".teaide"; "push"; "vapid.key" ] in
            Push.Keys.lazily
              (match (Sys.getenv_opt "TEAIDE_VAPID_STORE", Sys.file_exists "/usr/bin/security") with
              | Some "file", _ | (None | Some _), false -> Push.Keys.File file
              | (None | Some _), true -> Push.Keys.Keychain { otherwise = file })
          in
          let outbox =
            Outbox.create ~log ~session ~dir:root_dir ~keys
              ~subject:
                (Option.value (Sys.getenv_opt "TEAIDE_PUSH_CONTACT")
                   ~default:(Option.fold ~none:"mailto:teaide@localhost" ~some:Collab.Origin.to_string (Collab.Relay.remote collab)))
              ~also:(Sys.getenv_opt "TEAIDE_PUSH_SERVICE")
          in
          let ending signal =
            ignore
              (Lwt_unix.on_signal signal (fun _ ->
                   Lwt.async (fun () -> Lwt.map (fun () -> exit (Exit_status.code (Exit_status.of_unix (WSIGNALED signal)))) (Runtimes.Wire.end_all ()))))
          in
          List.iter ending [ Sys.sigterm; Sys.sigint; Sys.sighup ];
          Lwt.async Children.collected;
          Lwt_main.run
            (let notifier =
                {
                  Listener.key =
                    (fun () ->
                      Lwt.map
                        (function
                          | Ok (key, (Push.Keys.In_keychain | In_file _)) -> Ok { Listener.key; note = None }
                          | Ok (key, Instead_of_keychain { path; reason }) ->
                              Ok { Listener.key; note = Some (Printf.sprintf "The push key is kept in %s (only you can read it), because %s." path reason) }
                          | Error (`Keys (Push.Keys.Unreadable reason | Unwritable reason)) -> Error ("The push key: " ^ reason)
                          | Error (`Keychain error) -> Error ("The Keychain: " ^ Yojson.Basic.to_string (Integration.Keychain.error_to_json error)))
                        (Outbox.key outbox));
                  subscribe =
                    (fun ~device json ->
                      Result.map_error
                        (fun (`Subscription refusal) ->
                          Protocol.Push_subscription_refused
                            {
                              refusal =
                                (match refusal with
                                | Push.Subscription.Not_json -> Protocol.Not_json
                                | Push.Subscription.Not_https endpoint -> Protocol.Not_https { endpoint }
                                | Push.Subscription.Unknown_service host -> Protocol.Unknown_service { host }
                                | Push.Subscription.Bad_key -> Protocol.Bad_key
                                | Push.Subscription.Bad_secret -> Protocol.Bad_secret);
                            })
                        (Outbox.subscribe outbox ~device json));
                  unsubscribe = Outbox.unsubscribe outbox;
                  test =
                    (fun ~device ->
                      Lwt.map
                        (Result.map_error (function
                          | `Outbox Outbox.Unsubscribed -> Protocol.Push_failed { device; report = "this device has no push subscription" }
                          | `Outbox (Outbox.Undelivered report) -> Protocol.Push_failed { device; report }))
                        (Outbox.test outbox ~device));
                }
             in
             Lwt.bind
               (Listener.start ~callback:(Integration.Hub.callback hub) ~root ~kept:(Filename.concat (Node.Home.resolve ()).root "gzipped") ~log ~collab ~pty:(Pty.route hub)
                  ~linked:(fun socket ->
                    Bringing.Host.linked bringing
                      {
                        send = (fun text -> Collab.Socket.send socket (Text text));
                        receive = (fun () -> Lwt.map (Option.map (function Collab.Socket.Text text | Binary text -> text)) (Collab.Socket.receive socket));
                        close = (fun () -> Collab.Socket.close socket Done);
                      })
                  ~pairing ~wifi:{ switch = wifi; moved = (fun () -> Widgets.Host.poke host) } ~notifier ~cloud:(Cloud_verbs.served account) ~shots:(Studio.png studio)
                  ~attachments:(fun file ->
                    List.find_map
                      (fun project ->
                        Option.bind (Attachments.found ~folder:(Attachments.folder ~project) file) (fun (found : Attachments.found) ->
                            match In_channel.with_open_bin found.path In_channel.input_all with
                            | bytes -> Some (found.media, bytes)
                            | exception Sys_error _ -> None))
                      (Converse.folders converse))
                  ~clips:{ capture = Widgets.Host.captured host; play = Clips.Shelf.served ~config:(Layers.Stack.config ()); remote = Clips.Remote.opened }
                  ~models:{ offered = (fun () -> Model.offered ~project:root_dir); handle = (fun command ->
                    let changed = Model.settings_command ~project:root_dir command in
                    (match changed with
                    | Some (Protocol.Chat_model_changed { session = Thread_session { conversation } as session; _ }) when Rooms.found rooms conversation = None ->
                        let person = (Team.Door.owner door).profile in
                        Option.iter
                          (fun held ->
                            Lwt.async (fun () ->
                                released ~by:{ Protocol.person = Team.Handle.to_string person.handle; name = person.name } ~reply:(fun _ -> Lwt.return_unit) session held))
                          (Converse.stalled converse conversation)
                    | Some _ | None -> ());
                    changed) }
                  ?seat:(Resting.Seat.taken ()) ~needed:(Needed.standing ~log ~hub ~account ~wifi)
                  {
                    handle = Commands.handle kernel elsewhere;
                    owned =
                      (fun ~call ~integration ~tool ~arguments ~reply ->
                        Lwt.bind
                          (Integration.Hub.owners_own (fun () -> Integration.Hub.call hub ~integration ~tool arguments))
                          (function
                            | Ok result -> reply (Protocol.Tool_answered { call; result })
                            | Error error -> reply (Protocol.Tool_refused { call; problem = Integration.Hub.problem ~integration ~tool error })));
                    watch = Widgets.Host.watch host;
                    reaches = Widgets.Host.reaches host;
                    relay = Relay.opened ~reach:(Converse.reach converse) ~ready:(Converse.readied converse) ~connect:Relay.wire;
                    display;
                    layouts;
                    team;
                    standing;
                    folder = root_dir;
                    host = shown_owner;
                    trusted =
                      (fun () ->
                        match Trust.grant ~project with
                        | Error (`Trust (Trust.Unwritable { path; report })) -> Lwt.return_error (Protocol.Trust_unsaved { path; report })
                        | Ok () ->
                            ignore (adopted ());
                            Lwt.map Result.ok (Integration.Hub.reload hub));
                    pages = [ ("/llms.txt", Widgets.Llms.page) ];
                    mcp =
                      {
                        tools =
                          (fun () ->
                            Integration.Hub.surface hub ~skipped:(List.map (fun (double : Integration.Hub.unconnected) -> double.name) (Integration.Hub.unconnected hub)));
                        placed =
                          (fun call ->
                            Option.map
                              (fun (bound : Integration.Hub.bound) -> { Listener.integration = bound.integration; tool = bound.tool; access = bound.access })
                              (Integration.Hub.bound hub ~name:call (Value.V_json `Null)));
                        asked =
                          (fun ~said call ->
                            Lwt.map (function Device.Agrees -> Listener.Allowed | Declines -> Declined) (Consent.ask_worded log ~session For_teaide ~said (Plain call)));
                        resources =
                          { Mcp_server.uri = "teaide://api/reference"; name = "TeaIDE's API"; about = "Every tool, event and type, generated from the protocol's schema."; mime = "text/markdown"; text = Mcp_api.Reference.page }
                          :: Widgets.Llms.resources
                      };
                    secret =
                      (fun ~integration ~variable value ->
                        Lwt.map
                          (Result.map_error (fun error ->
                               Protocol.Secret_refused { integration; variable; report = Integration.Hub.said error }))
                          (Integration.Hub.keep_secret hub ~integration ~variable value));
                    use =
                      (fun ~integration side ->
                        Lwt.map
                          (Result.map_error (fun error ->
                               Protocol.Integration_unchanged { integration; report = Integration.Hub.said error }))
                          (Integration.Hub.choose hub ~integration side));
                  })
               (fun started ->
                 let address = started.url ^ match room with Node.Served.Launcher _ -> "&launcher=1" | Project -> "" in
                 Node.Lock.serving lock address;
                 Printf.printf "TeaIDE: %s\nlog: %d events\n%!" address (Log.last log);
                 shown address;
                 Integration.Hub.serving hub ~origin:started.origin;
                 Cloud_verbs.serve account ~config:(Layers.Stack.config ()) ~origin:started.origin ~phones:(Cloud_verbs.phones account pairing started) ~started;
                 Lwt.async (fun () ->
                     let rec follow next =
                       Lwt.bind next (fun () ->
                           let after = Team.Door.changed door in
                           Lwt.bind (Cloud.Account.announce account) (fun () -> follow after))
                     in
                     follow (Team.Door.changed door));
                 reached := started.reach;
                 Lwt.async (fun () -> Devices.Pairing.watch pairing);
                 Lwt.async (fun () -> Cloud.Account.watch account ~every:20.);
                 Lwt.wakeup_later located started.url;
                 Lwt.async (fun () -> Widgets.Host.run host);
                 Lwt.async run_delivery;
                 Lwt.async (fun () -> Inbox.Pulls.run pulls);
                 Lwt.async (fun () ->
                     Waiting.Service.run waiting
                       ~arrived:
                         (Lwt_list.iter_s (fun (item : Protocol.waiting_item) ->
                              Outbox.announce outbox ~title:item.title
                                ~body:(String.concat " · " (List.filter (fun part -> part <> "") [ Waiting.Readers.title item.source; item.scope; item.meta ]))
                                ~tag:("teaide-waiting-" ^ item.key))));
                 Lwt.async (fun () ->
                     let person = Team.Door.owner door in
                     let by = { Protocol.person = Team.Handle.to_string person.profile.handle; name = person.profile.name } in
                     Agents.wire agents ~move:(Converse.handed converse) ~branch:(Converse.branched converse) ~unbranch:(Converse.unbranched converse) ~groom:(Converse.groom_called converse ~owner) ~work:(fun working ->
                         Lwt.map
                           (Result.map_error Converse.plainly)
                           (Converse.worked converse ~by working));
                     Converse.watch converse ~owner ~arrived:(released ~by ~reply:(fun _ -> Lwt.return_unit)));
                 Lwt.async (fun () -> Seen.watch seen hub);
                 Option.iter (fun onboarding -> Lwt.async (fun () -> Onboarding.Host.run onboarding)) onboarding;
                 Lwt.async (fun () -> Outbox.run outbox);
                 (match standing () with
                 | Trusted -> Lwt.async (fun () -> Switches.Offer.run log ~session ~project:root_dir hub toolchain)
                 | Untrusted _ -> ());
                 started.stopped)))
  | Ok (New_app { name; starter; within }) -> (
      let config = Layers.Stack.config () in
      let author = Team.Handle.to_string (owner_handle (Result.to_option (Onboarding.Profile.read ~config)) (owner_name ())) in
      match Widgets.Scaffold.write { name; starter; author } ~within:(Option.value within ~default:(Filename.concat config "widgets")) with
      | Ok { app; folder } ->
          Printf.printf "%s: %s, a %s app; TeaIDE loads it live from there, and asks you once for its rights:\n%s\n" folder app.title
            (Apps.Starter.to_string starter)
            (String.concat "\n" (List.map (fun line -> "  " ^ line) (Apps.App.lines app)));
          exit 0
      | Error (`Scaffold refusal) ->
          prerr_endline ("teaide: " ^ Widgets.Scaffold.explained refusal);
          exit 1)
  | Ok (App verb) ->
      let config = Layers.Stack.config () in
      let author = Team.Handle.to_string (owner_handle (Result.to_option (Onboarding.Profile.read ~config)) (owner_name ())) in
      exit (Verbs.code (Lwt_main.run (App_verbs.run ~config ~author verb)))
  | Ok (Cloud verb) -> exit (Verbs.code (Lwt_main.run (Cloud_verbs.run ~config:(Layers.Stack.config ()) verb)))
  | Ok (Mcp { core; token; transport }) -> (
      let home = Node.Home.resolve () in
      let folder = Option.map (fun folder -> match Filename.is_relative folder with true -> Filename.concat (Sys.getcwd ()) folder | false -> folder) in
      let addressed =
        match core with
        | At url -> Lwt.return_ok url
        | Of_project project ->
            Lwt.bind (Node.Daemon.start home ~executable:Sys.executable_name) (function
              | Error failure -> Lwt.return_error (Yojson.Safe.to_string failure)
              | Ok _ ->
                  Lwt.map
                    (Result.fold
                       ~ok:(fun json ->
                         match Derived.read Wire.opened_of_json json with
                         | Ok { project = { url } } -> Ok url
                         | Error _ -> Error "The daemon returned no project URL")
                       ~error:(fun failure -> Error (Yojson.Safe.to_string failure)))
                    (Node.Client.request ~socket:(Node.Home.socket home) (Open { folder = Option.value ~default:(Sys.getcwd ()) (folder project) })))
      in
      match Result.bind (Lwt_main.run addressed) (fun address -> Result.map_error Mcp_verb.explained (Mcp_verb.of_address address ~token)) with
      | Error report ->
          prerr_endline ("teaide: " ^ report);
          exit 1
      | Ok endpoint -> (
          match transport with
          | Http ->
              print_endline (Yojson.Safe.pretty_to_string (Mcp_verb.shown endpoint ~project:(match core with Of_project project -> folder project | At _ -> None)));
              exit 0
          | Stdio ->
              Lwt_main.run (Mcp_verb.bridged endpoint);
              exit 0))
  | Ok (Bring { link; project; name; email }) -> (
      let name = Option.value ~default:(owner_name ()) name in
      let author = { Bringing.Guest.name; email = Option.value ~default:(Team.Handle.to_string (Team.Handle.of_name name) ^ "@people.teaide.invalid") email } in
      let answers (about : Brought.Wire.about) =
        let question =
          match about with
          | Running { command } -> "The room asks: may your agent run `" ^ command ^ "` in its lane? [yes/no/always] "
          | Request { from; text = _ } -> from ^ " asks your agent for a turn. Accept? [yes/no/always] "
        in
        print_string question;
        flush stdout;
        Lwt.map
          (function Some ("y" | "yes") -> Brought.Wire.Yes | Some ("a" | "always") -> Always | Some _ | None -> No)
          (Lwt.map (Option.map (fun line -> String.lowercase_ascii (String.trim line))) (Lwt_io.read_line_opt Lwt_io.stdin))
      in
      match
        Lwt_main.run
          (Bringing.Guest.run ~project:(Option.value ~default:(Sys.getcwd ()) project) ~author ~answers ~say:print_endline
             ~relayed:(fun relayed -> Printf.printf "relayed %s in %.1f ms\n%!" relayed.meth relayed.millis)
             link)
      with
      | Ok () -> exit 0
      | Error (`Guest error) ->
          prerr_endline ("teaide: " ^ Bringing.Guest.describe error);
          exit 1)
  | Ok command -> exit (Verbs.code (Lwt_main.run (Verbs.run command)))
