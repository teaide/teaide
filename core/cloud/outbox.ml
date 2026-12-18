type push = Queued | Full

let per_stream = 64

type t = {
  mutable own : Cloud_wire.Link.Up.t list;  (** The link's own messages, newest first. *)
  streams : (string, Cloud_wire.Link.Up.t Queue.t) Hashtbl.t;  (** Each stream with something waiting, oldest first. *)
  turns : string Queue.t;  (** The streams in [streams], in the order they send next. *)
}

let create () = { own = []; streams = Hashtbl.create 8; turns = Queue.create () }

let push t (message : Cloud_wire.Link.Up.t) =
  let onto stream limit =
    let key = Cloud_wire.Stream.Id.to_string stream in
    match (Hashtbl.find_opt t.streams key, limit) with
    | Some waiting, `Frames when Queue.length waiting >= per_stream -> Full
    | Some waiting, (`Frames | `Last) ->
        Queue.push message waiting;
        Queued
    | None, (`Frames | `Last) ->
        let waiting = Queue.create () in
        Queue.push message waiting;
        Hashtbl.replace t.streams key waiting;
        Queue.push key t.turns;
        Queued
  in
  match message with
  | Serve _ | Open _ ->
      t.own <- message :: t.own;
      Queued
  | Frame { stream; _ } -> onto stream `Frames
  | Close { stream } -> onto stream `Last

let take t ~bytes =
  let size : Cloud_wire.Link.Up.t -> int = function Frame { data; _ } -> String.length data | Serve _ | Open _ | Close _ -> 64 in
  let own = List.rev t.own in
  t.own <- [];
  let rec turn taken used =
    match (used < bytes, Queue.peek_opt t.turns) with
    | false, _ | true, None -> List.rev taken
    | true, Some key ->
        ignore (Queue.pop t.turns);
        Option.fold
          ~none:(fun () -> turn taken used)
          ~some:(fun waiting () ->
            let message = Queue.pop waiting in
            (match Queue.length waiting with 0 -> Hashtbl.remove t.streams key | _ -> Queue.push key t.turns);
            turn (message :: taken) (used + size message))
          (Hashtbl.find_opt t.streams key) ()
  in
  own @ turn [] (List.fold_left (fun sum message -> sum + size message) 0 own)

let clear t =
  t.own <- [];
  Hashtbl.reset t.streams;
  Queue.clear t.turns
