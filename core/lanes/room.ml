type t = {
  conversation : Protocol.conversation_id;
  branch : string;
  head : string;
  owner : Protocol.steerer;
  agents : Protocol.room_agent list;
  left : Protocol.room_agent list;
  plan : Tasks.t;
  working : Protocol.room_work list;
  behind : string list;
  turns : int;
  checkpoints : int;
  lines : (float * Protocol.chat_entry) list;
}

type rooms = t list

let empty = []
let find rooms conversation = List.find_opt (fun room -> room.conversation = conversation) rooms
let agent room key = List.find_opt (fun (agent : Protocol.room_agent) -> agent.key = key) room.agents

let step rooms (event : Protocol.event) =
  let changed conversation change = List.map (fun room -> if room.conversation = conversation then change room else room) rooms in
  let line room entry = { room with lines = room.lines @ [ (event.ts, entry) ] } in
  let answering room agent = Option.map (fun (work : Protocol.room_work) -> work.answering) (List.find_opt (fun (work : Protocol.room_work) -> work.agent = agent) room.working) in
  let agents room key change = { room with agents = List.map (fun (agent : Protocol.room_agent) -> if agent.key = key then change agent else agent) room.agents } in
  match event.body with
  | Room_opened { conversation; branch; head; owner } -> (
      match find rooms conversation with
      | Some _ -> rooms
      | None ->
          rooms
          @ [ { conversation; branch; head; owner; agents = []; left = []; plan = Tasks.empty; working = []; behind = []; turns = 0; checkpoints = 0; lines = [] } ])
  | Room_joined { conversation; agent } ->
      changed conversation (fun room -> 
          let others = List.filter (fun (known : Protocol.room_agent) -> known.key <> agent.key) in
          { room with agents = others room.agents @ [ agent ]; left = others room.left })
  | Room_roles { conversation; agent; roles } -> changed conversation (fun room -> agents room agent (fun agent -> { agent with roles }))
  | Room_narrowed { conversation; agent; allowed } -> changed conversation (fun room -> agents room agent (fun agent -> { agent with allowed }))
  | Room_agent_paused { conversation; agent; state; by = _ } ->
      changed conversation (fun room ->
          agents room agent (fun agent -> { agent with host = Option.map (fun (host : Protocol.brought_host) -> { host with state }) agent.host }))
  | Room_agent_left { conversation; agent; by = _ } ->
      changed conversation (fun room -> 
          let gone, agents = List.partition (fun (known : Protocol.room_agent) -> known.key = agent) room.agents in
          { room with agents; left = gone @ room.left })
  | Room_task_written { conversation; title; by = _ } ->
      changed conversation (fun room ->
          Result.fold ~error:(fun _ -> room)
            ~ok:(fun (plan, _) ->
              let grown = { room with plan } in
              match Tasks.tasks room.plan with [] -> line grown Chat_planned | _ :: _ -> grown)
            (Tasks.written ~title room.plan))
  | Room_task_titled { conversation; task; title } ->
      changed conversation (fun room -> Result.fold ~error:(fun _ -> room) ~ok:(fun plan -> { room with plan }) (Tasks.retitled task ~title room.plan))
  | Room_claimed { conversation; task; agent; holds; by; seen } ->
      let seen = Option.bind seen Lease.of_int in
      changed conversation (fun room ->
          match by with
          | Party_agent _ ->
              Result.fold ~error:(fun _ -> room) ~ok:(fun (plan, _) -> { room with plan }) (Tasks.claimed task ~agent ~holds ~seen room.plan)
          | Party_person { by } ->
              Result.fold ~error:(fun _ -> room)
                ~ok:(fun (plan, (moved : Tasks.moved)) ->
                  line { room with plan }
                    (Chat_gave { by; task; agent; before = Option.map (fun (lease : Lease.t) -> (lease :> int)) moved.before; lease = (moved.lease :> int) }))
                (Tasks.given task ~agent ~seen room.plan))
  | Room_said { conversation; from; addressed; text; hops = _ } ->
      changed conversation (fun room -> line room (Chat_agent_said { agent = from; answering = Some (Party_agent { agent = addressed }); text }))
  | Room_turn_began { conversation; agent; answering; hops = _ } ->
      changed conversation (fun room ->
          { room with turns = room.turns + 1; working = List.filter (fun (work : Protocol.room_work) -> work.agent <> agent) room.working @ [ { agent; step = ""; answering } ] })
  | Room_stepped { conversation; agent; step } ->
      changed conversation (fun room ->
          { room with working = List.map (fun (work : Protocol.room_work) -> if work.agent = agent then { work with step } else work) room.working })
  | Room_acted { conversation; agent; action } -> changed conversation (fun room -> line room (Chat_agent_acted { agent; answering = answering room agent; action }))
  | Room_edited { conversation; agent; path; added; removed } -> changed conversation (fun room -> line room (Chat_agent_edited { agent; answering = answering room agent; path; added; removed }))
  | Room_spoke { conversation; agent; answering; text } -> changed conversation (fun room -> line room (Chat_agent_said { agent; answering; text }))
  | Room_turn_ended { conversation; agent; failure } ->
      changed conversation (fun room ->
          let room = { room with working = List.filter (fun (work : Protocol.room_work) -> work.agent <> agent) room.working } in
          Option.fold ~none:room ~some:(fun reason -> line room (Chat_failed_reply { reason; report = None })) failure)
  | Room_caught_up { conversation; agent; head } ->
      changed conversation (fun room -> if room.head = head then { room with behind = List.filter (( <> ) agent) room.behind } else room)
  | Room_checkpoint { conversation; agent; number; commit; files; turn; outcome; git } ->
      changed conversation (fun room ->
          let room = line { room with checkpoints = max number room.checkpoints } (Chat_checkpoint { agent; number; commit; files; turn; outcome; git }) in
          match outcome with
          | Checkpoint_merged { head; rebased; definitions = _ } ->
              {
                room with
                head;
                behind = List.filter_map (fun (known : Protocol.room_agent) -> if List.mem known.key (agent :: rebased) then None else Some known.key) room.agents;
              }
          | Checkpoint_conflicted _ | Checkpoint_claimed _ -> room)
  | _ -> rooms

let key room ~(owner : Protocol.steerer) ~name =
  let known = room.agents @ room.left in
  let same (agent : Protocol.room_agent) = agent.owner.person = owner.person && String.equal (String.lowercase_ascii agent.name) (String.lowercase_ascii name) in
  Option.fold
    ~none:
      (Free_name.free
         ~taken:(List.map (fun (agent : Protocol.room_agent) -> agent.key) known)
         (String.concat "-" (Option.value ~default:"agent" (Free_name.slug owner.name) :: Option.to_list (Free_name.slug name))))
    ~some:(fun (agent : Protocol.room_agent) -> agent.key)
    (List.find_opt same known)

let called room ~(by : Protocol.steerer) name =
  let alike (agent : Protocol.room_agent) = String.equal (String.lowercase_ascii agent.name) (String.lowercase_ascii name) in
  List.find_map
    (fun wanted -> List.find_opt wanted room.agents)
    [ (fun (agent : Protocol.room_agent) -> alike agent && String.equal agent.owner.person by.person); (fun agent -> String.equal agent.key name); alike ]

let of_events events = List.fold_left step empty events

let cut_off ~words events =
  let ended room agent why = Protocol.Room_turn_ended { conversation = room.conversation; agent; failure = Some why } in
  let unheard room =
    let turned =
      List.fold_left
        (fun turned (event : Protocol.event) ->
          match event.body with
          | (Room_opened { conversation; _ } | Room_turn_began { conversation; _ } | Room_turn_ended { conversation; _ }) when conversation = room.conversation -> Float.max turned event.ts
          | _ -> turned)
        Float.neg_infinity events
    in
    match List.rev (words room.conversation) with
    | { Catchup.speaker = Person _; at; _ } :: _ when at > turned ->
        [ ended room (Option.fold ~none:"" ~some:(fun (agent : Protocol.room_agent) -> agent.key) (List.nth_opt room.agents 0)) "No agent had taken the last message when TeaIDE closed. Write it again." ]
    | _ -> []
  in
  List.concat_map
    (fun room ->
      match room.working with
      | [] -> unheard room
      | working -> List.map (fun (work : Protocol.room_work) -> ended room work.agent "TeaIDE closed while this agent worked. Write to it to go on.") working)
    (of_events events)

let shown room : Protocol.room =
  {
    branch = room.branch;
    head = room.head;
    owner = room.owner;
    agents = room.agents;
    working = room.working;
    plan =
      List.map
        (fun (task : Tasks.task) : Protocol.room_task ->
          {
            number = task.number;
            title = task.title;
            claim = (match task.claim with Open -> Claim_open | Held { agent; holds; lease } -> Claim_held { agent; holds; lease = (lease :> int) });
          })
        (Tasks.tasks room.plan);
    behind = room.behind;
    next_lease = (Option.fold ~none:Lease.first ~some:Lease.next (Tasks.last room.plan) :> int);
  }
