(** One key's readings: whose turn it is, and the reading that has not begun yet. *)
type 'a line = { turn : Lwt_mutex.t; mutable ahead : 'a Lwt.t option }

type 'a t = (string, 'a line) Hashtbl.t

let create () = Hashtbl.create 4

let read t key reading =
  let line = Option.value ~default:{ turn = Lwt_mutex.create (); ahead = None } (Hashtbl.find_opt t key) in
  Hashtbl.replace t key line;
  let queued () =
    let found =
      Lwt.bind (Lwt.pause ()) (fun () ->
          Lwt_mutex.with_lock line.turn (fun () ->
              line.ahead <- None;
              reading ()))
    in
    line.ahead <- Some found;
    found
  in
  Lwt.protected (Option.fold ~none:queued ~some:Fun.const line.ahead ())
