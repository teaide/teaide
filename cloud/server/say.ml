(** Lines waiting for stderr, and how many the bound turned away since the last one written. *)
type backlog = { pending : string Queue.t; mutable dropped : int; waiting : unit Lwt_condition.t }

let reporter out ~bound =
  let backlog = { pending = Queue.create (); dropped = 0; waiting = Lwt_condition.create () } in
  let rec written bytes offset =
    match offset < Bytes.length bytes with
    | false -> Lwt.return_unit
    | true -> Lwt.bind (Lwt_unix.write out bytes offset (Bytes.length bytes - offset)) (fun wrote -> written bytes (offset + wrote))
  in
  let rec drain () =
    Lwt.bind
      (match Queue.take_opt backlog.pending with
      | None -> Lwt_condition.wait backlog.waiting
      | Some text ->
          let lost = backlog.dropped in
          backlog.dropped <- 0;
          written
            (Bytes.of_string
               (match lost with 0 -> text ^ "\n" | lost -> Printf.sprintf "(%d log lines dropped: nobody read this server's output)\n%s\n" lost text))
            0)
      drain
  in
  Lwt.async (fun () -> Lwt.catch drain (fun _ -> Lwt.return_unit));
  {
    Logs.report =
      (fun src level ~over k message ->
        message (fun ?header:_ ?tags:_ format ->
            Format.kasprintf
              (fun text ->
                (match Queue.length backlog.pending < bound with
                | true ->
                    Queue.push (Printf.sprintf "%.3f %-7s %s %s" (Unix.gettimeofday ()) (Logs.level_to_string (Some level)) (Logs.Src.name src) text) backlog.pending;
                    Lwt_condition.signal backlog.waiting ()
                | false -> backlog.dropped <- backlog.dropped + 1);
                over ();
                k ())
              format));
  }
