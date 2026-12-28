type t = { mutable lines : string list; finished : unit Lwt.t }

let heard ~name channel =
  let finished, finish = Lwt.wait () in
  let t = { lines = []; finished } in
  let rec read () =
    Lwt.bind (Lwt_io.read_line_opt channel) (function
      | None -> Lwt.return_unit
      | Some line ->
          prerr_endline (name ^ ": " ^ line);
          t.lines <- List.take 8 (List.filter (fun line -> String.length (String.trim line) > 0) [ Utf8.of_raw (Utf8.first (Utf8.Size.bytes 400) line) ] @ t.lines);
          read ())
  in
  Lwt.async (fun () -> Lwt.map (Lwt.wakeup_later finish) (Lwt.catch read (fun _ -> Lwt.return_unit)));
  t

let said t =
  Lwt.map (fun () -> List.rev t.lines) (Duration.timeout (Duration.of_seconds 1.) ~late:() (Lwt.protected t.finished))
