[@@@tla.opaque: Duration.t]

type reply = Reply of int | Gave_up
type delivery = { id : int; reply : reply }

type t = {
  link : (int, reply) Node.Link.t;
  asked : int;
  sent : int list;  (** Transmitted on this connection. *)
  back : int list;  (** Answers on their way. *)
  delivered : delivery list;
  dials : int;  (** Timers that will dial. *)
}

let run s (link, actions) =
  List.fold_left
    (fun s (action : (int, reply) Node.Link.action) ->
      match action with
      | Transmit { id; request = _ } -> { s with sent = s.sent @ [ id ] }
      | Deliver { id; response } -> { s with delivered = s.delivered @ [ { id; reply = response } ] }
      | Dial _ -> { s with dials = s.dials + 1 })
    { s with link } actions
[@@tla.ignore]

let init =
  let link, _ = Node.Link.create ~session:"s" in
  { link; asked = 0; sent = []; back = []; delivered = []; dials = 1 }

let ask s =
  if s.asked >= 3 then s
  else
    let link, _, actions = Node.Link.ask s.link (s.asked + 1) in
    run { s with asked = s.asked + 1 } (link, actions)

let dial s =
  match Node.Link.state s.link with
  | Down _ when s.dials > 0 -> run { s with dials = s.dials - 1 } (Node.Link.step s.link Dialed)
  | Up | Closed _ | Dialing _ when s.dials > 0 -> { s with dials = s.dials - 1 }
  | Down _ | Up | Closed _ | Dialing _ -> s

let opened s =
  match Node.Link.state s.link with
  | Dialing _ -> run s (Node.Link.step s.link Opened)
  | Down _ | Up | Closed _ -> s

let drop s =
  let cut s = run { s with sent = []; back = [] } (Node.Link.step s.link Dropped) in
  match Node.Link.state s.link with
  | Dialing { attempt } -> if attempt < 2 then cut s else s
  | Up -> cut s
  | Down _ | Closed _ -> s

let serve s = match s.sent with id :: _ when List.length s.back < 2 && not (List.mem id s.back) -> { s with back = s.back @ [ id ] } | _ -> s

let answer s =
  match s.back with
  | id :: back -> run { s with back; sent = List.filter (fun sent -> sent <> id) s.sent } (Node.Link.step s.link (Answered { id; response = Reply id }))
  | [] -> s

let repeat s =
  match List.rev s.delivered with
  | { id; reply } :: _ -> run s (Node.Link.step s.link (Answered { id; response = reply }))
  | [] -> s

let give_up s = run { s with sent = []; back = [] } (Node.Link.step s.link (Abandoned Gave_up))

let[@tla.invariant] answered_once s =
  List.for_all (fun one -> List.length (List.filter (fun other -> other.id = one.id) s.delivered) = 1) s.delivered

let[@tla.invariant] own_answer s =
  List.for_all (fun { id; reply } -> match reply with Reply answered -> answered = id | Gave_up -> true) s.delivered

let[@tla.invariant] nothing_lost s =
  List.for_all
    (fun id -> id > s.asked || List.mem id (Node.Link.pending s.link) || List.exists (fun one -> one.id = id) s.delivered)
    [ 1; 2; 3 ]

let[@tla.invariant] pending_is_sent s =
  match Node.Link.state s.link with
  | Up -> List.for_all (fun id -> List.mem id s.sent || List.mem id s.back) (Node.Link.pending s.link)
  | Down _ | Dialing _ | Closed _ -> true

let[@tla.invariant] closed_is_settled s =
  match Node.Link.state s.link with Closed _ -> List.length s.delivered = s.asked | Down _ | Dialing _ | Up -> true

let[@tla.invariant] down_will_dial s = match Node.Link.state s.link with Down _ -> s.dials = 1 | Dialing _ | Up | Closed _ -> true
