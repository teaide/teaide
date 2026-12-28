[@@@tla.opaque: Duration.t]

(** Where [Daemon.dial] is. *)
type dial = Idle | Connecting | Joined  (** The channel is listened to, [Opened] is not said yet. *)

type channel = Open | Gone
type t = { link : (string, string) Node.Link.t; timers : int; dial : dial; channel : channel }

let step s event =
  let link, actions = Node.Link.step s.link event in
  List.fold_left
    (fun s (action : (string, string) Node.Link.action) ->
      match action with Dial _ -> { s with timers = s.timers + 1 } | Transmit _ | Deliver _ -> s)
    { s with link } actions
[@@tla.ignore]

let init =
  let link, _ = Node.Link.create ~session:"s" in
  { link; timers = 1; dial = Idle; channel = Gone }

let timer_fires s =
  if s.timers = 0 || s.dial = Joined then s
  else
    let s = { s with timers = s.timers - 1 } in
    match Node.Link.state s.link with Down _ -> { (step s Dialed) with dial = Connecting } | Dialing _ | Up | Closed _ -> s

let few s = match Node.Link.state s.link with Down { attempt } | Dialing { attempt } -> attempt < 3 | Up | Closed _ -> true
[@@tla.ignore]

let dial_fails s = match s.dial with Connecting when few s -> { (step s Dropped) with dial = Idle } | Connecting | Idle | Joined -> s
let channel_starts s = match s.dial with Connecting -> { s with dial = Joined; channel = Open } | Idle | Joined -> s
let channel_ends s = match s.channel with Open when few s -> step { s with channel = Gone } Dropped | Open | Gone -> s
let dial_finishes s = match s.dial with Joined -> { (step s Opened) with dial = Idle } | Idle | Connecting -> s

let[@tla.invariant] up_has_a_channel s = match Node.Link.state s.link with Up -> s.channel = Open | Down _ | Dialing _ | Closed _ -> true
let[@tla.invariant] down_will_dial s = match Node.Link.state s.link with Down _ -> s.timers > 0 | Dialing _ | Up | Closed _ -> true
