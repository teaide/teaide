type work = { ending : unit Lwt.u; running : unit Lwt.t }
type t = (int, work) Hashtbl.t
type in_turn = Lwt_mutex.t -> (unit -> unit Lwt.t) -> unit Lwt.t

let create () = Hashtbl.create 4

let kept t ~failed key work =
  let over, ending = Lwt.wait () in
  let in_turn queue work = Lwt_mutex.with_lock queue (fun () -> match Lwt.state over with Sleep -> work () | Return () | Fail _ -> Lwt.return_unit) in
  let running = Lwt.pick [ over; Lwt.catch (fun () -> work in_turn) (function Lwt.Canceled -> Lwt.return_unit | problem -> failed problem) ] in
  match Lwt.state running with
  | Return () | Fail _ -> ()
  | Sleep ->
      Hashtbl.replace t key { ending; running };
      Lwt.on_termination running (fun () -> Hashtbl.remove t key)

let over t key =
  Option.iter
    (fun { ending; _ } ->
      Hashtbl.remove t key;
      Lwt.wakeup_later ending ())
    (Hashtbl.find_opt t key)

let ended t =
  let running = List.of_seq (Seq.map (fun { running; _ } -> running) (Hashtbl.to_seq_values t)) in
  List.iter (over t) (List.of_seq (Hashtbl.to_seq_keys t));
  Lwt.join running
