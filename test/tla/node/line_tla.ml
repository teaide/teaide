[@@@tla.opaque: Duration.t]

type reply = Reply of int | Refused
type sent = { over : int; id : int }
type delivery = { answered : int; reply : reply }

type t = {
  line : (int, reply) Node.Line.t;
  timers : int;
  dialing : int list;
  live : int list;
  opened : int;  (** The last channel said to be ready. *)
  sent : sent list;
  delivered : delivery list;
  asked : int;
  dialed : int;
}

let run s (line, actions) =
  List.fold_left
    (fun s (action : (int, reply) Node.Line.action) ->
      match action with
      | Dial { channel } -> { s with dialing = s.dialing @ [ channel ]; dialed = channel }
      | Dial_after _ -> { s with timers = s.timers + 1 }
      | Transmit { channel; id; request = _ } -> { s with sent = s.sent @ [ { over = channel; id } ] }
      | Deliver { id; response } -> { s with delivered = s.delivered @ [ { answered = id; reply = response } ] }
      | Close { channel } -> { s with live = List.filter (fun one -> one <> channel) s.live })
    { s with line } actions
[@@tla.ignore]

let init = let line, _ = Node.Line.create ~session:"s" in
  { line; timers = 1; dialing = []; live = []; opened = 0; sent = []; delivered = []; asked = 0; dialed = 0 }

let due s = if s.timers = 0 || s.dialed >= 3 then s else run { s with timers = s.timers - 1 } (Node.Line.step s.line Due)
let failed s = match s.dialing with channel :: dialing -> run { s with dialing } (Node.Line.step s.line (Failed { channel })) | [] -> s
let ready s = match s.dialing with channel :: _ when s.opened < channel -> run { s with opened = channel; live = s.live @ [ channel ] } (Node.Line.step s.line (Ready { channel })) | _ -> s
let finished s = match s.dialing with channel :: dialing when s.opened = channel -> run { s with dialing } (Node.Line.step s.line (Finished { channel })) | _ -> s
let forget channel s = { s with sent = List.filter (fun one -> one.over <> channel) s.sent } [@@tla.ignore]
let lost s = match s.live with channel :: live -> run (forget channel { s with live }) (Node.Line.step s.line (Lost { channel })) | [] -> s
let ask s = if s.asked >= 2 then s else run { s with asked = s.asked + 1 } (Node.Line.step s.line (Asked 7))
let answered s id =
  match List.find_opt (fun one -> one.id = id) s.sent with
  | Some { over; _ } -> run s (Node.Line.step s.line (Answered { channel = over; id; response = Reply id }))
  | None -> s
[@@tla.domain ("id", [ 1; 2 ])]
let give_up s = run s (Node.Line.step s.line (Abandoned Refused))

let[@tla.invariant] once_and_own s =
  List.for_all (fun one -> (match one.reply with Reply id -> id = one.answered | Refused -> true)
    && List.length (List.filter (fun other -> other.answered = one.answered) s.delivered) = 1) s.delivered
let[@tla.invariant] up_sent_everything s =
  match Node.Line.state s.line with
  | Up { channel } -> not (List.mem channel s.live) || List.for_all (fun id -> id > s.asked || List.exists (fun d -> d.answered = id) s.delivered || List.mem { over = channel; id } s.sent) [ 1; 2 ]
  | Down _ | Dialing _ | Closed _ -> true
let[@tla.invariant] closed_answered_everything s =
  match Node.Line.state s.line with Closed _ -> List.length s.delivered = s.asked && s.live = [] | Down _ | Dialing _ | Up _ -> true
let[@tla.invariant] up_is_live s = match Node.Line.state s.line with Up { channel } -> List.mem channel s.live | Down _ | Dialing _ | Closed _ -> true
let[@tla.invariant] down_will_dial s = match Node.Line.state s.line with Down _ -> s.timers = 1 | Dialing _ | Up _ | Closed _ -> true
let[@tla.invariant] dialing_goes_on s = match Node.Line.state s.line with Dialing _ -> s.dialing <> [] | Down _ | Up _ | Closed _ -> true
