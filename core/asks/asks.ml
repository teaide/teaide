type kind = Decision | Run | Capability
type standing = Unasked | Waits | Over

type asker =
  | Agent of Protocol.agent_id
  | Question of Protocol.question_id
  | Room of { conversation : Protocol.conversation_id; agent : string }

let standing events kind wanted =
  let goals = Hashtbl.create 16 in
  let ends left = function Waits, Some asker when left asker -> (Over, None) | held -> held in
  let asks asked ask asker held = if asked = kind && ask = wanted then (Waits, Some asker) else held in
  let answers answered ask held = if answered = kind && ask = wanted then (Over, None) else held in
  let of_goal goal = function Agent agent -> Hashtbl.find_opt goals agent = Some goal | Question _ | Room _ -> false in
  fst
    (List.fold_left
       (fun held (event : Protocol.event) ->
         match event.body with
         | Agent_spawned { agent; goal; _ } ->
             Hashtbl.replace goals agent goal;
             held
         | Decision_asked { decision; agent; _ } -> asks Decision decision (Agent agent) held
         | Run_asked { ask; agent; _ } -> asks Run ask (Agent agent) held
         | Capability_asked { ask; asker; _ } ->
             asks Capability ask
               (match asker with
               | Asked_by_agent { agent } -> Agent agent
               | Asked_by_question { question } -> Question question
               | Asked_by_room { conversation; agent; _ } -> Room { conversation; agent })
               held
         | Decision_answered { decision; _ } -> answers Decision decision held
         | Run_answered { ask; _ } -> answers Run ask held
         | Capability_answered { ask; _ } -> answers Capability ask held
         | Agent_stopped { agent; _ } | Agent_failed { agent; _ } | Agent_faulted { agent; _ } -> ends (( = ) (Agent agent)) held
         | Goal_ended { goal; _ } | Goal_rewound { goal; _ } -> ends (of_goal goal) held
         | Question_answered { question; _ } | Question_failed { question; _ } -> ends (( = ) (Question question)) held
         | Room_turn_ended { conversation; agent; _ } -> ends (( = ) (Room { conversation; agent })) held
         | _ -> held)
       (Unasked, None) events)
