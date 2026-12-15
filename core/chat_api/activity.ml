open Jsonkit.Primitives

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

type fed_turn = { number : int; chat : string; phase : string; words : string option; [@option] [@drop_default] } [@@deriving to_json]

type feed = {
  chat : string option option; [@option] [@drop_default]
  minutes : int option; [@option] [@drop_default]
  turn : fed_turn option; [@option] [@drop_default]
}
[@@deriving to_json]

let fed reading listening (activity : t) =
  let heard listen = List.mem listen listening in
  let chat, minutes =
    if heard Chat_active then (Some (Option.map key activity.chat), Some activity.minutes) else (None, None)
  in
  let turn =
    Option.bind activity.turn (fun (turn : turn) ->
        match (turn.phase, heard Turn_started, heard Turn_finished) with
        | Started, true, _ | Finished, _, true ->
            Some
              {
                number = turn.number; chat = key turn.chat;
                phase = (match turn.phase with Started -> "started" | Finished -> "finished");
                words = (match reading with Words -> Some turn.words | Blind -> None);
              }
        | Started, false, _ | Finished, _, false -> None)
  in
  (feed_to_json { chat; minutes; turn } :> Yojson.Safe.t)
