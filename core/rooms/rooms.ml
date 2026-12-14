open Lwt.Syntax

(** A message waiting in an agent's queue: whom it answers, its words, and how many agents it passed through. *)
type message = { answering : Protocol.room_party; text : string; hops : int }

type chat = { checkout : string; title : string; owner : Protocol.steerer; agent : Model.agent option }

type t = {
  log : Log.t;
  session : Protocol.session_id;
  agents : Agents.t;
  project : string;
  places : (string, chat) Hashtbl.t;  (** A room's chat as it started here, by its chat. *)
  queues : (string, message Queue.t) Hashtbl.t;  (** An agent's waiting messages, while it works. *)
  merging : (string, Lwt_mutex.t) Hashtbl.t;  (** One checkpoint at a time, by chat. *)
  sessions : (string, Native_session.place) Hashtbl.t;  (** Where each lane's runtime session stands, by lane. *)
  steers : (string, string -> (unit, string) result Lwt.t) Hashtbl.t;  (** How a lane's running turn takes a message. *)
  afar : (string, Protocol.room_party -> Agents.afar) Hashtbl.t;  (** How a brought agent's turn for someone reaches its owner's device, by lane. *)
  words : Protocol.conversation_id -> Lanes.Catchup.message list;  (** What people and the chat's own agent said in a chat. *)
  sight : Protocol.steerer -> Lanes.Catchup.sight;  (** Which chats a person may read. *)
}

type heard = Not_a_room | Taken of (unit, Protocol.problem) result Lwt.t

let hops_allowed = 6

let create log ~session ~agents ~project ~words ~sight =
  {
    log;
    session;
    agents;
    project;
    places = Hashtbl.create 8;
    queues = Hashtbl.create 8;
    merging = Hashtbl.create 8;
    sessions = Hashtbl.create 8;
    steers = Hashtbl.create 8;
    afar = Hashtbl.create 4;
    words;
    sight;
  }

let append t body = ignore (Log.append t.log ~session:t.session body)
let found t conversation = Lanes.Room.find (Lanes.Room.of_events (Log.since t.log 0)) conversation
let keyed (Protocol.Conversation_id key) = key
let lowered = String.lowercase_ascii

let slug text =
  String.concat "-"
    (List.filter (( <> ) "")
       (String.split_on_char ' ' (String.map (fun c -> match Char.lowercase_ascii c with ('a' .. 'z' | '0' .. '9') as c -> c | _ -> ' ') text)))

let effective (agent : Protocol.room_agent) =
  Option.fold ~none:agent.roles ~some:(fun allowed -> List.filter (fun role -> List.mem role allowed) agent.roles) agent.allowed

let named (room : Lanes.Room.t) name =
  List.find_opt (fun (agent : Protocol.room_agent) -> agent.key = name || lowered agent.name = lowered name) room.agents

let refused (refusal : Lanes.Tasks.refusal) : Protocol.problem =
  match refusal with
  | Unknown_task task -> Room_task_not_found { task }
  | Untitled -> Room_task_untitled
  | Stale { task; seen; current } -> Stale_lease { task; seen = (seen :> int); current = (current :> int) }
  | Held_by { task; agent } -> Room_task_held { task; agent }

let explained (problem : Protocol.problem) =
  match problem with
  | Stale_lease { task; seen; current } ->
      Printf.sprintf "stale_lease: task %d moved on from lease %d to lease %d; read the plan again and act on lease %d" task seen current current
  | Room_task_not_found { task } -> Printf.sprintf "room_task_not_found: the plan has no task %d" task
  | Room_task_held { task; agent } -> Printf.sprintf "room_task_held: %s holds task %d" agent task
  | Room_task_untitled -> "room_task_untitled: give the task a title"
  | Room_agent_unknown { agent } -> Printf.sprintf "room_agent_unknown: no agent called %s works in this room" agent
  | Room_not_a_builder { agent } -> Printf.sprintf "room_not_a_builder: %s does not take plan tasks here" agent
  | Room_hops_spent { hops } -> Printf.sprintf "room_hops_spent: this message passed %d agents already; answer the person instead" hops
  | other -> Yojson.Safe.to_string (Protocol.problem_to_json other)

let said t conversation (room : Lanes.Room.t) =
  let chat = keyed conversation in
  let name key =
    Option.fold ~none:key ~some:(fun (agent : Protocol.room_agent) -> Printf.sprintf "%s (%s's)" agent.name agent.owner.name) (Lanes.Room.agent room key)
  in
  List.stable_sort
    (fun (one : Lanes.Catchup.message) (other : Lanes.Catchup.message) -> Float.compare one.at other.at)
    (t.words conversation
    @ List.filter_map
        (fun (at, (entry : Protocol.chat_entry)) ->
          match entry with
          | Chat_agent_said { agent; text; _ } -> Some { Lanes.Catchup.at; chat; speaker = Agent { key = agent; name = name agent }; words = text }
          | Chat_gave { by; task; agent; _ } -> Some { Lanes.Catchup.at; chat; speaker = Room; words = Printf.sprintf "%s gave task %d to %s." by.name task (name agent) }
          | Chat_checkpoint { agent; number; outcome = Checkpoint_merged _; _ } ->
              Some { Lanes.Catchup.at; chat; speaker = Room; words = Printf.sprintf "Checkpoint %d of %s merged into the room's branch." number (name agent) }
          | _ -> None)
        room.lines)

let sighted t conversation (agent : Protocol.room_agent) =
  match (t.sight agent.owner, Option.map (fun (host : Protocol.brought_host) -> host.terms.sight) agent.host) with
  | Every_chat, Some Sight_this_chat -> Lanes.Catchup.Held_to [ keyed conversation ]
  | Held_to chats, Some Sight_this_chat -> Held_to (List.filter (( = ) (keyed conversation)) chats)
  | sight, (Some Sight_every_chat | None) -> sight

let caught t conversation ~repo ~lane ~key =
  Lwt.map
    (function
      | Ok (`Moved head) -> append t (Room_caught_up { conversation; agent = key; head })
      | Ok `Stayed | Error (`Lanes (_ : Lanes.Repo.error)) -> ())
    (Lanes.Repo.caught_up repo lane)

let rec enqueue t conversation (agent : string) message =
  let key = keyed conversation ^ "\000" ^ agent in
  match Hashtbl.find_opt t.queues key with
  | Some queue ->
      Option.fold
        ~none:(Queue.push message queue)
        ~some:(fun steer ->
          let from = match message.answering with Protocol.Party_person { by } -> by.name | Party_agent { agent } -> agent in
          Lwt.async (fun () ->
              Lwt.map
                (function
                  | Ok () -> ()
                  | Error _ ->
                      Hashtbl.remove t.steers key;
                      enqueue t conversation agent message)
                (steer (Printf.sprintf "From %s, while you work: %s" from message.text))))
        (Hashtbl.find_opt t.steers key)
  | None ->
      let queue = Queue.create () in
      Queue.push message queue;
      Hashtbl.replace t.queues key queue;
      let rec drained () =
        match Queue.take_opt queue with
        | None ->
            Hashtbl.remove t.queues key;
            Lwt.return_unit
        | Some message ->
            let* () =
              Lwt.catch
                (fun () -> turn t conversation agent message)
                (fun failure ->
                  append t (Room_turn_ended { conversation; agent; failure = Some (Printexc.to_string failure) });
                  Lwt.return_unit)
            in
            drained ()
      in
      Lwt.async drained

and turn t conversation key message =
  append t (Room_turn_began { conversation; agent = key; answering = message.answering; hops = message.hops });
  let ended failure = append t (Room_turn_ended { conversation; agent = key; failure }) in
  let room = found t conversation in
  let agent = Option.bind room (fun room -> Lanes.Room.agent room key) in
  let thinks =
    Option.bind agent (fun (agent : Protocol.room_agent) ->
        match agent.host with
        | Some _ -> Option.map (fun afar -> Agents.Afar (afar message.answering)) (Hashtbl.find_opt t.afar (keyed conversation ^ "/" ^ key))
        | None ->
            Option.map
              (fun (model : Model.agent) -> Agents.Here model.model)
              (List.find_opt (fun (model : Model.agent) -> model.name = agent.name) (Model.agents ~project:t.project)))
  in
  match (room, agent, thinks, Hashtbl.find_opt t.places (keyed conversation)) with
  | Some room, Some agent, Some thinks, Some chat -> (
      let* worked =
        Lwt.map (Result.map_error (fun (`Lanes error) -> Lanes.Repo.report error))
          (Lwt_result.bind (Lanes.Repo.room ~project:chat.checkout ~branch:room.branch) (fun repo -> Lwt_result.map (fun lane -> (repo, lane)) (Lanes.Repo.lane repo ~name:key)))
      in
      match worked with
      | Error why ->
          ended (Some why);
          Lwt.return_unit
      | Ok (repo, lane) -> (
          let* () = caught t conversation ~repo ~lane ~key in
          let who (agent : Protocol.room_agent) = Printf.sprintf "%s (%s's)" agent.name agent.owner.name in
          let party = function Protocol.Party_person { by } -> by.name | Party_agent { agent } -> Option.fold ~none:agent ~some:who (Lanes.Room.agent room agent) in
          let tasks =
            List.map
              (fun (task : Lanes.Tasks.task) ->
                Printf.sprintf "%d · %s · %s" task.number task.title
                  (match task.claim with
                  | Open -> "open"
                  | Held { agent; holds; lease } ->
                      Printf.sprintf "held by %s, holding %s, lease %d" (Option.fold ~none:agent ~some:who (Lanes.Room.agent room agent)) (String.concat ", " holds) (lease :> int)))
              (Lanes.Tasks.tasks room.plan)
          in
          let catchup =
            let joined, _, last =
              List.fold_left
                (fun ((joined, began, last) as kept) (event : Protocol.event) ->
                  match event.body with
                  | Room_joined { conversation = within; agent = joining } when within = conversation && joining.key = key -> (event.ts, began, last)
                  | Room_turn_began { conversation = within; agent = beginning; _ } when within = conversation && beginning = key -> (joined, Some event.ts, last)
                  | Room_turn_ended { conversation = within; agent = ending; failure = None } when within = conversation && ending = key ->
                      (joined, None, Option.fold ~none:last ~some:Option.some began)
                  | _ -> kept)
                (0., None, None) (Log.since t.log 0)
            in
            Lanes.Catchup.caught
              {
                key;
                joined;
                last;
                joining =
                  Option.fold ~none:Lanes.Catchup.Summary
                    ~some:(fun (host : Protocol.brought_host) ->
                      match host.terms.joining with
                      | Some Joining_summary | None -> Lanes.Catchup.Summary
                      | Some Joining_whole_chat -> Whole_chat
                      | Some Joining_from_now -> From_now)
                    agent.host;
                sight = sighted t conversation agent;
              }
              ~answering:message.text (said t conversation room)
          in
          let briefing =
            String.concat "\n"
              ([
                 Printf.sprintf "You are %s, an agent in a TeaIDE room: the chat \"%s\", where people and agents work together." agent.name chat.title;
                 Printf.sprintf
                   "You work for %s in your own lane: a git worktree on the branch %s, made from the room's branch %s. Change files only here; when \
                    your turn ends TeaIDE commits what you changed as a checkpoint and merges it into %s definition by definition."
                   agent.owner.name (Lanes.Repo.lane_branch lane) room.branch room.branch;
                 Printf.sprintf "Your roles here: %s." (String.concat ", " (List.map (fun role -> Yojson.Safe.Util.(to_string (member "tag" (Protocol.room_role_to_json role)))) (effective agent)));
                 "Others in the room: "
                 ^ String.concat "; "
                     (List.filter_map (fun (other : Protocol.room_agent) -> if other.key = key then None else Some (who other)) room.agents)
                 ^ ".";
                 "The plan:" ^ (match tasks with [] -> " no tasks yet." | _ :: _ -> "\n" ^ String.concat "\n" tasks);
                 "Room.plan { title = \"...\" } Room.planOptions writes a task; Room.claim { task = 1 } { thread = Nothing, holds = Just [ \"file \
                  or definition\" ], lease = Just 6 } takes an open task (lease = Nothing), or sets what you hold of yours by its lease; \
                  Room.say { to = \"Name\", text = \"...\" } Room.sayOptions speaks to another agent here, and its answer comes to you in a \
                  turn of its own.";
                 "Room.read (MCP room__read, with from and count) reads any earlier message of this chat you may see, numbered from 1.";
                 "Never tell a person to run a command, open a terminal or do a step themselves: do it with TeaIDE's tools. When it \
                  needs their yes, call the tool anyway; TeaIDE asks them on a card, on their page and phone.";
                 "Lane.run (lane__run) runs in a sandboxed copy of your lane: files git ignores, such as node_modules or _build, are \
                  not kept, and a host on the network is reached only after the room's owner allows it on a card, which TeaIDE \
                  raises by itself. A dev server or anything that keeps running (npm start, npm run dev, dune exec … serve) goes \
                  through Terminal.startProcess (terminal__start_process) with the whole command, install included, such as \
                  \"npm ci && npm start\": it runs in your lane, keeps running after your turn, and answers the local address it \
                  serves. To show a page, call Capabilities.request { capability = \"browser\", why = its origin, such as \
                  localhost:3000 }, then BrowserTools.open { url } (browsertools__open); the room sees it in the shared browser.";
               ]
              @ (match catchup with "" -> [] | told -> [ told ])
              @ [ Printf.sprintf "This message is from %s. End the turn with your answer in plain words." (party message.answering) ])
          in
          let* answer =
            Agents.lane t.agents
              {
                folder = Lanes.Repo.folder lane;
                thinks;
                briefing;
                text = message.text;
                room = (fun ~tool arguments -> Lwt.map (Result.map_error explained) (called t conversation (Party_agent { agent = key }) ~hops:message.hops ~tool arguments));
                stepped = (fun step -> append t (Room_stepped { conversation; agent = key; step }));
                acted = (fun action -> append t (Room_acted { conversation; agent = key; action }));
                chat = keyed conversation ^ "/" ^ key;
                asker = Asked_by_room { conversation; agent = key; name = agent.name };
                next = Option.fold ~none:Native_session.Opening ~some:(fun place -> Native_session.Continuing place) (Hashtbl.find_opt t.sessions (keyed conversation ^ "/" ^ key));
                settled = (fun place -> Hashtbl.replace t.sessions (keyed conversation ^ "/" ^ key) place);
                steering =
                  (fun steer ->
                    Option.fold
                      ~none:(Hashtbl.remove t.steers (keyed conversation ^ "\000" ^ key))
                      ~some:(Hashtbl.replace t.steers (keyed conversation ^ "\000" ^ key))
                      steer);
              }
          in
          Result.iter (fun text -> append t (Room_spoke { conversation; agent = key; answering = Some message.answering; text })) answer;
          let summary = Option.value ~default:"" (List.nth_opt (String.split_on_char '\n' (Result.value ~default:"" answer)) 0) in
          let* checked =
            checkpoint t conversation ~repo ~lane ~key ~summary
              ~for_:(match message.answering with Protocol.Party_person { by } -> by | Party_agent _ -> agent.owner)
          in
          match (answer, checked) with
          | Error why, _ | Ok _, Error why ->
              ended (Some why);
              Lwt.return_unit
          | Ok _, Ok () ->
              ended None;
              Lwt.return_unit))
  | _ ->
      ended (Some "This agent has no model or lane on this machine now.");
      Lwt.return_unit

and checkpoint t conversation ~repo ~lane ~key ~summary ~(for_ : Protocol.steerer) =
  let mutex = Option.value ~default:(Lwt_mutex.create ()) (Hashtbl.find_opt t.merging (keyed conversation)) in
  Hashtbl.replace t.merging (keyed conversation) mutex;
  Lwt_mutex.with_lock mutex @@ fun () ->
  let open Lwt_result.Syntax in
  Lwt.map (Result.map_error (fun (`Lanes error) -> Lanes.Repo.report error))
  @@ let* changes = Lanes.Repo.changes lane in
     List.iter
       (fun (change : Lanes.Repo.change) -> append t (Room_edited { conversation; agent = key; path = change.path; added = change.added; removed = change.removed }))
       changes;
     match (found t conversation, changes) with
     | None, _ | Some _, [] -> Lwt.map Result.ok (caught t conversation ~repo ~lane ~key)
     | Some room, _ :: _ -> (
         match Lanes.Room.agent room key with
         | None -> Lwt.return_ok ()
         | Some agent -> (
             let held =
               List.filter_map
                 (fun (task : Lanes.Tasks.task) ->
                   match task.claim with Held held when held.agent = key -> Some (String.concat "," held.holds, held.lease) | Held _ | Open -> None)
                 (Lanes.Tasks.tasks room.plan)
             in
             let number = room.checkpoints + 1 in
             let signature summary : Lanes.Repo.signature =
               {
                 author = agent.owner.name;
                 email = Option.fold ~none:(agent.owner.person ^ "@people.teaide.invalid") ~some:(fun (host : Protocol.brought_host) -> host.email) agent.host;
                 agent = agent.name;
                 summary;
                 trailers =
                   [
                     ("TeaIDE-For", for_.name);
                     ("Assisted-by", agent.name ^ "/" ^ agent.model);
                     ("TeaIDE-Host", Unix.gethostname ());
                     ("TeaIDE-Checkpoint", Printf.sprintf "%s/%d" room.branch number);
                     ("TeaIDE-Room", room.branch);
                     ("TeaIDE-Turn", string_of_int room.turns);
                     ("TeaIDE-Lane", agent.lane);
                   ]
                   @ List.map (fun (holds, (lease : Lanes.Lease.t)) -> ("TeaIDE-Claim", Printf.sprintf "%s %d" holds (lease :> int))) held;
                 signing = Unsigned;
               }
             in
             let* committed = Lanes.Repo.committed lane (signature (match summary with "" -> Printf.sprintf "%s's turn %d" agent.name room.turns | line -> line)) in
             match committed with
             | Unchanged -> Lwt.return_ok ()
             | Committed commit -> (
                 let* touched = Lanes.Repo.touched lane commit in
                 let record outcome ~commit ~git =
                   append t (Room_checkpoint { conversation; agent = key; number; commit; files = List.length touched.files; turn = room.turns; outcome; git })
                 in
                 let claimed =
                   List.find_map
                     (fun name -> Option.bind (Lanes.Tasks.holder room.plan name) (fun (holder, lease) -> if holder = key then None else Some (holder, lease)))
                     (touched.files @ touched.definitions)
                 in
                 match claimed with
                 | Some (holder, lease) ->
                     record
                       (Checkpoint_claimed
                          {
                            held = List.filter (fun name -> Option.fold ~none:false ~some:(fun (other, _) -> other = holder) (Lanes.Tasks.holder room.plan name)) (touched.files @ touched.definitions);
                            by = holder;
                            lease = (lease :> int);
                          })
                       ~commit ~git:[];
                     Lwt.return_ok ()
                 | None -> (
                     let* others =
                       Lwt.map
                         (fun lanes -> Ok (List.filter_map Result.to_option lanes))
                         (Lwt_list.map_s
                            (fun (other : Protocol.room_agent) -> Lanes.Repo.lane repo ~name:other.key)
                            (List.filter
                               (fun (other : Protocol.room_agent) ->
                                 other.key <> key && not (List.exists (fun (work : Protocol.room_work) -> work.agent = other.key) room.working))
                               room.agents))
                     in
                     let* merged =
                       Lanes.Repo.merged repo lane ~others
                         (signature (Printf.sprintf "Checkpoint %d: %s" number (match summary with "" -> agent.name ^ "'s turn" | line -> line)))
                     in
                     match merged with
                     | Current -> Lwt.return_ok ()
                     | Conflicted files ->
                         record (Checkpoint_conflicted { files }) ~commit ~git:[];
                         Lwt.return_ok ()
                     | Merged { head; definitions; rebased } ->
                         let* git = Lanes.Repo.shown repo head in
                         let by_name author = Option.fold ~none:author ~some:(fun (agent : Protocol.room_agent) -> agent.key) (named room author) in
                         record
                           (Checkpoint_merged
                              {
                                head;
                                definitions = List.map (fun (definition : Lanes.Repo.definition) -> ({ name = definition.name; agent = by_name definition.author } : Protocol.room_definition)) definitions;
                                rebased =
                                  List.filter_map
                                    (fun (other : Protocol.room_agent) -> if List.exists (fun moved -> Lanes.Repo.lane_branch moved = other.lane) rebased then Some other.key else None)
                                    room.agents;
                              })
                           ~commit:head ~git;
                         Lwt.return_ok ()))))

and called t conversation (party : Protocol.room_party) ~hops ~tool arguments : (Yojson.Safe.t, Protocol.problem) result Lwt.t =
  let member key = Yojson.Safe.Util.member key arguments in
  let text key = match member key with `String text -> Some text | _ -> None in
  let number key = match member key with `Int n -> Some n | `Float f -> Some (Float.to_int f) | `String text -> int_of_string_opt text | _ -> None in
  let listed key = match member key with `List items -> List.filter_map (function `String text -> Some text | _ -> None) items | _ -> [] in
  let lease key = Option.bind (number key) Lanes.Lease.of_int in
  let lease_json (lease : Lanes.Lease.t) = `Int (lease :> int) in
  match found t conversation with
  | None -> Lwt.return_error (Protocol.Room_not_found { conversation })
  | Some room -> (
      let builder name k =
        match named room name with
        | None -> Error (Protocol.Room_agent_unknown { agent = name })
        | Some agent when List.mem Protocol.Room_builder (effective agent) -> k agent
        | Some agent -> Error (Room_not_a_builder { agent = agent.name })
      in
      let task = Option.value ~default:0 (number "task") in
      Lwt.return
      @@
      match (tool, party) with
      | "say", Party_agent { agent = from } -> (
          match named room (Option.value ~default:"" (text "to")) with
          | None -> Error (Protocol.Room_agent_unknown { agent = Option.value ~default:"" (text "to") })
          | Some _ when hops >= hops_allowed -> Error (Room_hops_spent { hops })
          | Some receiver ->
              let words = Option.value ~default:"" (text "text") in
              append t (Room_said { conversation; from; addressed = receiver.key; text = words; hops = hops + 1 });
              enqueue t conversation receiver.key { answering = party; text = words; hops = hops + 1 };
              Ok (`Assoc [ ("delivered", `String receiver.name) ]))
      | "plan", _ ->
          Result.map
            (fun (_, number) ->
              append t (Room_task_written { conversation; title = Option.value ~default:"" (text "title"); by = party });
              `Assoc [ ("task", `Int number) ])
            (Result.map_error refused (Lanes.Tasks.written ~title:(Option.value ~default:"" (text "title")) room.plan))
      | "retitle", _ ->
          let title = Option.value ~default:"" (text "title") in
          Result.map
            (fun _ ->
              append t (Room_task_titled { conversation; task; title });
              `Assoc [ ("task", `Int task) ])
            (Result.map_error refused (Lanes.Tasks.retitled task ~title room.plan))
      | "claim", Party_agent { agent } ->
          builder agent (fun _ ->
              let holds = listed "holds" and seen = lease "lease" in
              Result.map
                (fun (_, granted) ->
                  append t (Room_claimed { conversation; task; agent; holds; by = party; seen = Option.map (fun (lease : Lanes.Lease.t) -> (lease :> int)) seen });
                  `Assoc [ ("task", `Int task); ("lease", lease_json granted) ])
                (Result.map_error refused (Lanes.Tasks.claimed task ~agent ~holds ~seen room.plan)))
      | "give", Party_person _ ->
          builder (Option.value ~default:"" (text "agent")) (fun (agent : Protocol.room_agent) ->
              let seen = lease "lease" in
              Result.map
                (fun (_, (moved : Lanes.Tasks.moved)) ->
                  append t
                    (Room_claimed { conversation; task; agent = agent.key; holds = []; by = party; seen = Option.map (fun (lease : Lanes.Lease.t) -> (lease :> int)) seen });
                  `Assoc [ ("task", `Int task); ("lease", lease_json moved.lease) ])
                (Result.map_error refused (Lanes.Tasks.given task ~agent:agent.key ~seen room.plan)))
      | "roles", Party_person { by } -> (
          match named room (Option.value ~default:"" (text "agent")) with
          | None -> Error (Protocol.Room_agent_unknown { agent = Option.value ~default:"" (text "agent") })
          | Some agent when agent.owner.person <> by.person -> Error (Room_roles_not_yours { agent = agent.name; owner = agent.owner.name })
          | Some agent ->
              let roles = List.filter_map (fun role -> Result.to_option (Protocol.room_role_of_json (`Assoc [ ("tag", `String role) ]))) (listed "roles") in
              append t (Room_roles { conversation; agent = agent.key; roles });
              Ok (`Assoc [ ("roles", `List (List.map (fun role -> Yojson.Safe.Util.member "tag" (Protocol.room_role_to_json role)) roles)) ]))
      | "narrow", Party_person { by } -> (
          match named room (Option.value ~default:"" (text "agent")) with
          | None -> Error (Protocol.Room_agent_unknown { agent = Option.value ~default:"" (text "agent") })
          | Some _ when room.owner.person <> by.person -> Error Room_owner_only
          | Some agent ->
              let allowed =
                match member "allowed" with
                | `List _ -> Some (List.filter_map (fun role -> Result.to_option (Protocol.room_role_of_json (`Assoc [ ("tag", `String role) ]))) (listed "allowed"))
                | _ -> None
              in
              append t (Room_narrowed { conversation; agent = agent.key; allowed });
              Ok (`Assoc [ ("agent", `String agent.key) ]))
      | "read", _ ->
          let sight =
            match party with
            | Party_person { by } -> t.sight by
            | Party_agent { agent } -> Option.fold ~none:(Lanes.Catchup.Held_to []) ~some:(sighted t conversation) (Lanes.Room.agent room agent)
          in
          let seen = Lanes.Catchup.visible sight (said t conversation room) in
          let total = List.length seen in
          let count = max 1 (min 50 (Option.value ~default:20 (number "count"))) in
          let from = max 1 (Option.value ~default:(total - count + 1) (number "from")) in
          Ok
            (`Assoc
              [
                ("total", `Int total);
                ( "messages",
                  `List
                    (List.mapi
                       (fun at message -> `Assoc [ ("number", `Int (from + at)); ("line", `String (Lanes.Catchup.line message)) ])
                       (List.filteri (fun at _ -> at + 1 >= from && at + 1 < from + count) seen)) );
              ])
      | ("say" | "claim"), Party_person _ | ("give" | "roles" | "narrow"), Party_agent _ | _, (Party_person _ | Party_agent _) ->
          Error (Protocol.Room_owner_only))

type change = Write of string | Retitle of { task : int; title : string } | Give of { task : int; agent : string; lease : int option }

let changed t conversation ~by change =
  let tool, arguments =
    match change with
    | Write title -> ("plan", [ ("title", `String title) ])
    | Retitle { task; title } -> ("retitle", [ ("task", `Int task); ("title", `String title) ])
    | Give { task; agent; lease } -> ("give", [ ("task", `Int task); ("agent", `String agent) ] @ Option.fold ~none:[] ~some:(fun lease -> [ ("lease", `Int lease) ]) lease)
  in
  Lwt.map
    (Result.map (fun answer -> Yojson.Safe.Util.(Option.value ~default:0 (to_int_option (member "task" answer)), to_int_option (member "lease" answer))))
    (called t conversation (Party_person { by }) ~hops:0 ~tool (`Assoc arguments))

let host t hub =
  let schema properties required =
    `Assoc
      [
        ("type", `String "object");
        ("properties", `Assoc (List.map (fun (key, kind, about) -> (key, `Assoc ([ ("type", `String kind); ("description", `String about) ] @ match kind with "array" -> [ ("items", `Assoc [ ("type", `String "string") ]) ] | _ -> []))) properties));
        ("required", `List (List.map (fun key -> `String key) required));
      ]
  in
  let thread = ("thread", "string", "The chat of the room; a room agent leaves it out, its own room is meant.") in
  let tool name about (access : Integration.Client.access) properties required : Integration.Hub.served =
    {
      tool = { name; about; access; schema = schema (thread :: properties) required; answer = None };
      serve =
        (fun arguments ->
          let caller = Result.to_option (Protocol.steerer_of_json (Yojson.Safe.Util.member "caller" arguments)) in
          match (Yojson.Safe.Util.member "thread" arguments, caller) with
          | `String thread, Some by ->
              Lwt.map
                (Result.map_error (fun problem -> `Assoc [ ("problem", Protocol.problem_to_json problem) ]))
                (called t (Conversation_id thread) (Party_person { by }) ~hops:0 ~tool:name arguments)
          | _ -> Lwt.return_error (`Assoc [ ("problem", Protocol.problem_to_json Room_owner_only) ]));
    }
  in
  let file name about (access : Integration.Client.access) properties : Integration.Hub.served =
    {
      tool = { name; about; access; schema = schema properties (List.map (fun (key, _, _) -> key) properties); answer = None };
      serve = (fun _ -> Lwt.return_error (`String ("lane." ^ name ^ " works only in a room agent's turn, inside its lane")));
    }
  in
  Result.bind
    (Integration.Hub.host hub ~name:"lane" ~title:"Lane" ~category:"TeaIDE" ~changed:(fun () -> Lwt_unix.sleep 3600.)
       [
         file "read" "Read a file of your lane." Reads [ ("path", "string", "The file, relative to the lane.") ];
         file "write" "Write a file of your lane, its whole text." Changes [ ("path", "string", "The file, relative to the lane."); ("content", "string", "Its whole text.") ];
         file "edit" "Replace one exact piece of a file of your lane." Changes
           [ ("path", "string", "The file, relative to the lane."); ("old", "string", "The text there now, exactly once."); ("new", "string", "What replaces it.") ];
         file "run" "Run a command in your lane, such as its tests; the room's owner may be asked first." Changes
           [ ("command", "string", "The shell command, run in the lane's folder.") ];
       ])
  @@ fun () ->
  Integration.Hub.host hub ~name:"room" ~title:"Room" ~category:"TeaIDE" ~changed:(fun () -> Lwt_unix.sleep 3600.)
    [
      tool "say" "Speak to another agent of this room; it answers in a turn of its own." Changes
        [ ("to", "string", "The agent's name."); ("text", "string", "What to say.") ]
        [ "to"; "text" ];
      tool "read" "Read earlier messages of this chat, those your owner may see: numbered, the last 20 unless you say from where."
        Reads
        [ ("from", "integer", "The first message's number, from 1."); ("count", "integer", "How many, at most 50.") ]
        [];
      tool "plan" "Write a task into the room's plan." Changes [ ("title", "string", "The task in a few words.") ] [ "title" ];
      tool "retitle" "Retitle a task of the plan." Changes [ ("task", "integer", "The task's number."); ("title", "string", "Its new title.") ] [ "task"; "title" ];
      tool "claim" "Take an open task, or set what you hold of yours, by the lease you hold it by." Changes
        [ ("task", "integer", "The task's number."); ("holds", "array", "The files or top-level definitions it holds."); ("lease", "integer", "The lease you saw.") ]
        [ "task" ];
      tool "give" "Give a task to an agent: an open one, or a held one by the lease seen." Changes
        [ ("task", "integer", "The task's number."); ("agent", "string", "The agent's name or key."); ("lease", "integer", "The lease seen, for a held task.") ]
        [ "task"; "agent" ];
      tool "roles" "Set the roles of an agent you own: builder, answerer, reviewer, tester." Changes
        [ ("agent", "string", "The agent."); ("roles", "array", "Its roles.") ]
        [ "agent"; "roles" ];
      tool "narrow" "Narrow an agent's roles in your room to these, or leave it every role its owner gives." Changes
        [ ("agent", "string", "The agent."); ("allowed", "array", "The roles it may have here.") ]
        [ "agent" ];
    ]

let opened t conversation (chat : chat) =
  match found t conversation with
  | Some _ -> Lwt.return_ok ()
  | None ->
      let open Lwt_result.Syntax in
      Lwt.map (Result.map_error (fun (`Lanes error) -> Protocol.Correction_refused { report = Lanes.Repo.report error }))
        (let branch =
           match slug chat.title with "" -> "room-" ^ String.sub (keyed conversation) 0 6 | named -> String.concat "-" (List.filteri (fun at _ -> at < 2) (String.split_on_char '-' named))
         in
         let* repo = Lanes.Repo.room ~project:chat.checkout ~branch in
         let* head = Lanes.Repo.head repo in
         append t (Room_opened { conversation; branch; head; owner = chat.owner });
         Lwt.return_ok ())

let reached t conversation ~agent afar =
  Option.fold ~none:(Hashtbl.remove t.afar (keyed conversation ^ "/" ^ agent)) ~some:(Hashtbl.replace t.afar (keyed conversation ^ "/" ^ agent)) afar

let brought t ~chat conversation ~(owner : Protocol.steerer) ~name ~brand ~model (host : Protocol.brought_host) =
  let open Lwt_result.Syntax in
  let* chat = chat () in
  Hashtbl.replace t.places (keyed conversation) chat;
  let* () = opened t conversation chat in
  let key = slug owner.name ^ "-" ^ slug name in
  match Option.bind (found t conversation) (fun room -> Lanes.Room.agent room key) with
  | Some _ -> Lwt.return_ok key
  | None ->
      Lwt.map (Result.map_error (fun (`Lanes error) -> Protocol.Correction_refused { report = Lanes.Repo.report error }))
      @@ let* repo = Lanes.Repo.room ~project:chat.checkout ~branch:(Option.fold ~none:"" ~some:(fun (room : Lanes.Room.t) -> room.branch) (found t conversation)) in
         let* lane = Lanes.Repo.lane repo ~name:key in
         append t
           (Room_joined
              {
                conversation;
                agent = { key; name; brand; owner; lane = Lanes.Repo.lane_branch lane; model; roles = [ Room_builder; Room_answerer ]; allowed = None; host = Some host };
              });
         Lwt.return_ok key


let heard t ~by ~chat ~said ~addressed conversation text =
  let room = found t conversation in
  let calls name = List.find_opt (fun (model : Model.agent) -> lowered model.name = lowered name) (Model.agents ~project:t.project) in
  let joined (room : Lanes.Room.t option) ~(chat : chat) ~(owner : Protocol.steerer) (model : Model.agent) =
    let key = slug owner.name ^ "-" ^ slug model.name in
    match Option.bind room (fun room -> Lanes.Room.agent room key) with
    | Some _ -> Lwt.return_ok key
    | None ->
        let open Lwt_result.Syntax in
        Lwt.map (Result.map_error (fun (`Lanes error) -> Protocol.Correction_refused { report = Lanes.Repo.report error }))
        @@ let* repo = Lanes.Repo.room ~project:chat.checkout ~branch:(Option.fold ~none:"" ~some:(fun (room : Lanes.Room.t) -> room.branch) (found t conversation)) in
           let* lane = Lanes.Repo.lane repo ~name:key in
           append t
             (Room_joined
                {
                  conversation;
                  agent =
                    { key; name = model.name; brand = model.brand; owner; lane = Lanes.Repo.lane_branch lane; model = model.label; roles = [ Room_builder; Room_answerer ]; allowed = None; host = None };
                });
           Lwt.return_ok key
  in
  let taken target words =
    Taken
      (let open Lwt_result.Syntax in
       let* chat = chat () in
       Hashtbl.replace t.places (keyed conversation) chat;
       let* () = said () in
       let* () = opened t conversation chat in
       let* () =
         Option.fold ~none:(Lwt.return_ok ()) ~some:(fun model -> Lwt_result.map ignore (joined (found t conversation) ~chat ~owner:chat.owner model)) chat.agent
       in
       let* key = target chat in
       enqueue t conversation key { answering = Party_person { by }; text = words; hops = 0 };
       Lwt.return_ok ())
  in
  match (Sessions.Words.read ~scope:Conversation text, room) with
  | Addressed { name; rest }, _ when Option.is_some (Option.bind room (fun room -> named room name)) || Option.is_some (calls name) ->
      taken
        (fun chat ->
          match (Option.bind (found t conversation) (fun room -> named room name), calls name) with
          | Some agent, _ -> Lwt.return_ok agent.key
          | None, Some model -> joined (found t conversation) ~chat ~owner:by model
          | None, None -> Lwt.return_error (Protocol.Room_agent_unknown { agent = name }))
        (match rest with "" -> text | rest -> rest)
  | _, Some ({ agents = first :: _; _ } as room) ->
      let routed () =
        let spoken = List.filter (fun word -> String.length word > 2) (String.split_on_char ' ' (String.map (fun c -> match c with 'a' .. 'z' | '0' .. '9' | '_' | '.' | '/' -> c | _ -> ' ') (lowered text))) in
        let relevance (task : Lanes.Tasks.task) holds =
          List.length (List.filter (fun hold -> List.mem (lowered hold) spoken) holds)
          + List.length (List.filter (fun word -> String.length word > 3 && List.mem word spoken) (String.split_on_char ' ' (lowered task.title)))
        in
        let claimed =
          List.fold_left
            (fun best (task : Lanes.Tasks.task) ->
              match task.claim with
              | Open -> best
              | Held { agent; holds; _ } -> (
                  match (relevance task holds, best) with
                  | 0, _ -> best
                  | score, Some (_, top) when top >= score -> best
                  | score, (Some _ | None) -> Option.map (fun (agent : Protocol.room_agent) -> (agent.key, score)) (Lanes.Room.agent room agent)))
            None (Lanes.Tasks.tasks room.plan)
        in
        let answering (agent : Protocol.room_agent) = List.mem Protocol.Room_answerer (effective agent) in
        let ours (agent : Protocol.room_agent) = answering agent && agent.owner.person = room.owner.person && Option.is_none agent.host in
        let fallback = List.find_map (fun wanted -> List.find_opt wanted room.agents) [ ours; answering ] in
        Option.fold ~none:(Option.fold ~none:first.key ~some:(fun (agent : Protocol.room_agent) -> agent.key) fallback) ~some:fst claimed
      in
      taken (fun _ -> Lwt.return_ok (Option.value ~default:(routed ()) (Option.bind addressed (fun key -> Option.map (fun (agent : Protocol.room_agent) -> agent.key) (named room key))))) text
  | _, (Some _ | None) -> Not_a_room
