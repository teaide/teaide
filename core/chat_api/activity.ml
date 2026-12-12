type listen = Chat_active | Turn_started | Turn_finished
type reading = Blind | Words
type phase = Started | Finished
type turn = { number : int; chat : Protocol.session_ref; phase : phase; words : string }
type t = { chat : Protocol.session_ref option; minutes : int; turn : turn option }

let listens = [ Chat_active; Turn_started; Turn_finished ]
let listen_to_string = function Chat_active -> "chat.active" | Turn_started -> "turn.started" | Turn_finished -> "turn.finished"
let listen_of_string text = List.find_opt (fun listen -> listen_to_string listen = text) listens

let key : Protocol.session_ref -> string = function
  | Goal_session { goal = Goal_id goal } -> "goal:" ^ goal
  | Thread_session { conversation = Conversation_id thread } -> "thread:" ^ thread

let newest events =
  let threads =
    List.filter_map
      (fun (event : Protocol.event) ->
        match event.body with
        | Question_asked { question; conversation = Some conversation; _ } -> Some (question, Protocol.Thread_session { conversation })
        | _ -> None)
      events
  in
  List.fold_left
    (fun newest (event : Protocol.event) ->
      let turn chat phase words = Some { number = event.seq; chat; phase; words } in
      let asked question phase words = Option.fold ~none:newest ~some:(fun chat -> turn chat phase words) (List.assoc_opt question threads) in
      match event.body with
      | Goal_created { goal; text } -> turn (Goal_session { goal }) Started text
      | Goal_followed { goal; text; _ } -> turn (Goal_session { goal }) Started text
      | Goal_ended { goal; _ } -> turn (Goal_session { goal }) Finished ""
      | Question_asked { question; text; _ } -> asked question Started text
      | Question_answered { question; answer; _ } -> asked question Finished answer
      | Question_failed { question; _ } -> asked question Finished ""
      | _ -> newest)
    None events

let fed reading listening activity =
  let heard listen = List.mem listen listening in
  `Assoc
    ((match heard Chat_active with
     | true -> [ ("chat", Option.fold ~none:`Null ~some:(fun chat -> `String (key chat)) activity.chat); ("minutes", `Int activity.minutes) ]
     | false -> [])
    @ Option.fold ~none:[]
        ~some:(fun turn ->
          match (turn.phase, heard Turn_started, heard Turn_finished) with
          | Started, true, _ | Finished, _, true ->
              [
                ( "turn",
                  `Assoc
                    ([
                       ("number", `Int turn.number);
                       ("chat", `String (key turn.chat));
                       ("phase", `String (match turn.phase with Started -> "started" | Finished -> "finished"));
                     ]
                    @ match reading with Words -> [ ("words", `String turn.words) ] | Blind -> []) );
              ]
          | Started, false, _ | Finished, _, false -> [])
        activity.turn)
