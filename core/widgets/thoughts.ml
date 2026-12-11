(** One turn in progress: its agent, the pieces of thinking and text so far (newest first), and when it began. *)
type live = { agent : string; thinking : string list; said : string list; since : float }

type t = { mutable live : live list; mutable version : int; mutable shown : int; mutable last : float; moved : unit Lwt_condition.t }

let create () = { live = []; version = 0; shown = 0; last = 0.; moved = Lwt_condition.create () }

let heard t (Protocol.Agent_id agent) (heard : Servers.Meter.heard) =
  let others = List.filter (fun (live : live) -> live.agent <> agent) t.live in
  let grown change = List.map (fun (live : live) -> if live.agent = agent then change live else live) t.live in
  let live =
    match heard with
    | Began -> Some (others @ [ { agent; thinking = []; said = []; since = Unix.gettimeofday () } ])
    | Streamed (Thinking piece) -> Some (grown (fun live -> { live with thinking = piece :: live.thinking }))
    | Streamed (Text piece) -> Some (grown (fun live -> { live with said = piece :: live.said }))
    | Streamed (Message message) -> Some (grown (fun live -> { live with said = [ message ] }))
    | Streamed (Tool _ | Usage _ | Stopped _ | Refused _ | Result _ | Failed _ | Other _ | Unreadable _) -> None
    | Over -> Some others
  in
  Option.iter
    (fun live ->
      t.live <- live;
      t.version <- t.version + 1;
      Lwt_condition.broadcast t.moved ())
    live

let to_json t =
  let kept pieces =
    let text = String.concat "" (List.rev pieces) and most = 6000 in
    match String.length text > most with
    | false -> text
    | true ->
        let rec start at = match at < String.length text && Char.code text.[at] land 0xC0 = 0x80 with true -> start (at + 1) | false -> at in
        let from = start (String.length text - most) in
        "…" ^ String.sub text from (String.length text - from)
  in
  `List
    (List.map
       (fun (live : live) ->
         `Assoc [ ("agent", `String live.agent); ("thinking", `String (kept live.thinking)); ("said", `String (kept live.said)); ("since", `Float live.since) ])
       t.live)

let changed t =
  let rec moved () =
    match t.version <> t.shown with
    | true ->
        t.shown <- t.version;
        let now = Unix.gettimeofday () in
        let wait = max 0. (t.last +. 0.08 -. now) in
        t.last <- now +. wait;
        Lwt_unix.sleep wait
    | false -> Lwt.bind (Lwt_condition.wait t.moved) moved
  in
  moved ()
