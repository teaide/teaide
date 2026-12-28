open Lwt.Syntax

type turn = { lane : string; text : string; relay : Json_rpc.t -> Json_rpc.t option Lwt.t }
type thought = { reply : string; tokens : int; cost : float option }

type agent = {
  name : string;
  label : string;
  skills : string list;
  backing : Backing.t;
  think : turn -> (thought, string) result Lwt.t;
}

type device = {
  offer : Brought.Wire.up;
  secrets : Brought.Wire.Secrets.t;
  agent : Protocol.brought_runtime -> Protocol.brought_terms -> agent option;
  answers : Brought.Wire.about -> Brought.Wire.answer Lwt.t;
  say : string -> unit;
}

(** Her agent in the room: the lane it was given, and whether it takes turns. *)
type brought = { agent : agent; lane : string; state : Protocol.brought_state }

(** Whether a message went up, or was held back for a credential of hers in it. *)
type went = Sent | Withheld

let served device link =
  let brought = ref None and calls = ref 0 in
  let pending : (int, Json_rpc.t option Lwt.u) Hashtbl.t = Hashtbl.create 8 in
  let turns = Works.create () and asks = Works.create () in
  let thinking = Lwt_mutex.create () and asking = Lwt_mutex.create () in
  let up message =
    match Brought.Wire.Outbound.of_up device.secrets message with
    | Ok text -> Lwt.map (fun () -> Sent) (Link.send link (text :> string))
    | Error (`Wire Brought.Wire.Outbound.Carries_credential) ->
        device.say "A message up to the room carried one of your credentials; it was not sent.";
        Lwt.return Withheld
  in
  let sent message = Lwt.map (fun (_ : went) -> ()) (up message) in
  let closed () = Lwt.catch (fun () -> Link.close link) (fun (_ : exn) -> Lwt.return_unit) in
  let failed (_ : exn) = closed () in
  let refused turn why =
    let* went = up (Brought.Wire.Turn_failed { turn; why }) in
    match went with Sent -> Lwt.return_unit | Withheld -> sent (Turn_failed { turn; why = "What went wrong carried one of her credentials, so it was not sent." })
  in
  let thought { agent; lane; _ } turn text in_turn =
    let mine = ref [] in
    let relay message =
      let unanswered why = match message with Json_rpc.Request { id; _ } -> Some (Json_rpc.refusal ~id ~code:(-32000) why) | Notification _ | Answer _ | Refusal _ -> None in
      let answer, answered = Lwt.task () in
      incr calls;
      let call = !calls in
      Hashtbl.replace pending call answered;
      mine := call :: !mine;
      let* went = up (Mcp { call; message = Foreign (Json_rpc.to_json Versioned message) }) in
      match went with
      | Withheld ->
          Hashtbl.remove pending call;
          Lwt.return (unanswered "This call carried a credential of this device, so it was not sent to the room.")
      | Sent -> Lwt.map (function Some answer -> Some answer | None -> unanswered "The room did not answer this call.") answer
    in
    let left () =
      List.iter
        (fun call ->
          Option.iter (fun waiting -> Lwt.wakeup_later waiting None) (Hashtbl.find_opt pending call);
          Hashtbl.remove pending call)
        !mine
    in
    in_turn thinking @@ fun () ->
    let* thought =
      Lwt.finalize
        (fun () ->
          Lwt.catch (fun () -> agent.think { lane; text; relay }) (function Lwt.Canceled -> Lwt.fail Lwt.Canceled | problem -> Lwt.return_error (Printexc.to_string problem)))
        (fun () ->
          left ();
          Lwt.return_unit)
    in
    match thought with
    | Error why -> refused turn why
    | Ok { reply; tokens; cost } -> (
        let* () = sent (Spent { tokens; cost }) in
        let* went = up (Replied { turn; text = reply }) in
        match went with Sent -> Lwt.return_unit | Withheld -> refused turn "Its reply carried one of her credentials, so it was not sent.")
  in
  let bring runtime (terms : Protocol.brought_terms) =
    match device.agent runtime terms with
    | None -> sent (Not_brought { why = "That runtime is not set up on her device." })
    | Some agent -> (
        let serving =
          match (agent.backing, terms.requests) with
          | Key _, _ -> Ok ()
          | Plan plan, Requests_not_taken ->
              device.say (Backing.only_yours plan);
              Ok ()
          | Plan plan, (Requests_ask_me | Requests_allowed) -> Error (Backing.only_yours plan)
        in
        match serving with
        | Error why ->
            device.say why;
            sent (Not_brought { why })
        | Ok () ->
            brought := Some { agent; lane = ""; state = Brought_working };
            device.say ("Bringing " ^ agent.name ^ " (" ^ agent.label ^ ") to the room.");
            sent
              (Brought { runtime; model = agent.label; terms; shared = (match terms.skills with Skills_shared -> agent.skills | Skills_used_not_shown | Skills_off -> []) }))
  in
  let heard (down : Brought.Wire.down) =
    match down with
    | Welcome { owner; room = _ } ->
        device.say ("Linked to " ^ owner ^ "'s room.");
        Lwt.return_unit
    | Bring_asked { runtime; terms } -> bring runtime terms
    | Granted { agent; lane } ->
        brought := Option.map (fun known -> { known with lane }) !brought;
        device.say ("Your agent works in " ^ lane ^ " as " ^ agent ^ ".");
        Lwt.return_unit
    | Turn { turn; text } -> (
        match !brought with
        | Some ({ state = Brought_working; _ } as agent) ->
            Works.kept turns ~failed turn (thought agent turn text);
            Lwt.return_unit
        | Some { state = Brought_paused; _ } -> sent (Turn_failed { turn; why = "Her agent is paused." })
        | None -> sent (Turn_failed { turn; why = "No agent of hers is brought." }))
    | Turn_over { turn } ->
        Works.over turns turn;
        Lwt.return_unit
    | Mcp_answer { call; answer } ->
        Option.iter (fun waiting -> Lwt.wakeup_later waiting (Option.bind answer Json_rpc.read)) (Hashtbl.find_opt pending call);
        Hashtbl.remove pending call;
        Lwt.return_unit
    | Pause_asked state ->
        brought := Option.map (fun known -> { known with state }) !brought;
        device.say (match state with Brought_working -> "Your agent works again." | Brought_paused -> "Your agent is paused.");
        Lwt.return_unit
    | Take_back_asked ->
        brought := None;
        Lwt.async (fun () -> Works.ended turns);
        device.say "Your agent left the room.";
        Lwt.return_unit
    | Owner_asked { ask; about } ->
        Works.kept asks ~failed ask (fun in_turn -> in_turn asking (fun () -> Lwt.bind (device.answers about) (fun answer -> sent (Owner_answered { ask; answer }))));
        Lwt.return_unit
    | Ask_over { ask } ->
        Works.over asks ask;
        Lwt.return_unit
    | Stopped { why } ->
        device.say ("The room stopped the link: " ^ why);
        closed ()
  in
  let rec listened () =
    let* frame = Link.receive link in
    match Option.map (Derived.parsed Brought.Wire.down_of_json) frame with
    | None -> Lwt.return_unit
    | Some (Error (`Derived _)) -> listened ()
    | Some (Ok down) -> Lwt.bind (heard down) listened
  in
  Lwt.finalize
    (fun () ->
      Lwt.catch
        (fun () ->
          let* () = sent device.offer in
          device.say "Linked to the room. Bring your agent from the room's page; this terminal keeps it running.";
          listened ())
        (function Lwt.Canceled -> Lwt.fail Lwt.Canceled | (_ : exn) -> Lwt.return_unit))
    (fun () ->
      let left = Lwt.join [ Works.ended turns; Works.ended asks ] in
      Lwt.bind (closed ()) (fun () -> left))
