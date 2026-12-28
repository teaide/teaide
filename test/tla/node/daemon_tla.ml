[@@@tla.opaque: Duration.t]

type reply = Reply | Refused

(** Where the daemon's own dial is. *)
type dial = Idle | Connecting of int  (** Its channel is not open yet. *) | Joining of int  (** Its channel is open, [Finished] is not said yet. *)

type t = {
  line : (int, reply) Node.Line.t;
  timers : int;
  dial : dial;
  live : int list;  (** The channels whose process runs. *)
  ended : int list;  (** Those whose process ended, which [Lost] is not said of yet. *)
  dialed : int;
}

let run s (line, actions) =
  List.fold_left
    (fun s (action : (int, reply) Node.Line.action) ->
      match action with
      | Dial { channel } -> { s with dial = Connecting channel; dialed = channel }
      | Dial_after _ -> { s with timers = s.timers + 1 }
      | Transmit _ | Deliver _ -> s
      | Close { channel } ->
          { s with live = List.filter (fun one -> one <> channel) s.live; ended = (if List.mem channel s.live then s.ended @ [ channel ] else s.ended) })
    { s with line } actions
[@@tla.ignore]

let init =
  let line, _ = Node.Line.create ~session:"s" in
  { line; timers = 1; dial = Idle; live = []; ended = []; dialed = 0 }

let timer_fires s = if s.timers = 0 || s.dialed >= 3 || s.dial <> Idle then s else run { s with timers = s.timers - 1 } (Node.Line.step s.line Due)

let dial_fails s =
  match s.dial with
  | Connecting channel -> run { s with dial = Idle } (Node.Line.step s.line (Failed { channel }))
  | Joining channel -> run { s with dial = Idle } (Node.Line.step s.line (Failed { channel }))
  | Idle -> s

let channel_opens s =
  match s.dial with
  | Connecting channel -> run { s with dial = Joining channel; live = s.live @ [ channel ] } (Node.Line.step s.line (Ready { channel }))
  | Idle | Joining _ -> s

let dial_finishes s = match s.dial with Joining channel -> run { s with dial = Idle } (Node.Line.step s.line (Finished { channel })) | Idle | Connecting _ -> s
let process_ends s = match s.live with channel :: live -> { s with live; ended = s.ended @ [ channel ] } | [] -> s
let end_is_heard s = match s.ended with channel :: ended -> run { s with ended } (Node.Line.step s.line (Lost { channel })) | [] -> s
let asked s = if Node.Line.asked s.line >= 2 then s else run s (Node.Line.step s.line (Asked 7))

let answered s =
  match s.live with channel :: _ -> run s (Node.Line.step s.line (Answered { channel; id = 1; response = Reply })) | [] -> s

let given_up s = run s (Node.Line.step s.line (Abandoned Refused))

let[@tla.invariant] up_has_its_channel s =
  match Node.Line.state s.line with Up { channel } -> List.mem channel s.live || List.mem channel s.ended | Down _ | Dialing _ | Closed _ -> true

let[@tla.invariant] down_has_one_dial s = match Node.Line.state s.line with Down _ -> s.timers = 1 | Dialing _ | Up _ | Closed _ -> true
let[@tla.invariant] none_live_once_given_up s = match Node.Line.state s.line with Closed _ -> s.live = [] | Down _ | Dialing _ | Up _ -> true

let ignored line event =
  let after, actions = Node.Line.step line event in
  after = line && List.is_empty actions
[@@tla.ignore]

let[@tla.invariant] an_old_channel_changes_nothing s =
  match Node.Line.state s.line with
  | Up { channel } ->
      List.for_all
        (fun old ->
          old = channel
          || ignored s.line (Lost { channel = old })
             && ignored s.line (Failed { channel = old })
             && ignored s.line (Finished { channel = old })
             && ignored s.line (Answered { channel = old; id = 1; response = Reply }))
        [ 1; 2; 3 ]
  | Down _ | Dialing _ | Closed _ -> true
