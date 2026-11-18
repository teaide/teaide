let failures = ref 0

let check name outcome =
  match outcome with
  | Ok () -> Printf.printf "ok    %s\n" name
  | Error reason ->
      incr failures;
      Printf.printf "FAIL  %s: %s\n" name reason

let expect name expected actual =
  check name (if expected = actual then Ok () else Error "values differ")

let fresh_dir () = Filename.temp_dir "teaide-test" ""

let session = Protocol.Session_id "s_test"
let agent = Protocol.Agent_id "a1"
let goal = Protocol.Goal_id "g1"

let bodies =
  [
    Protocol.Goal_created { goal; text = "Сделай кнопку «принять» — с юникодом" };
    Agent_spawned { agent; goal; parent = None; task = "план" };
    Agent_spawned { agent = Agent_id "a2"; goal; parent = Some agent; task = "код" };
    Agent_step { agent; step = 3; description = "читает main.ml" };
    Agent_finished { agent; summary = "готово" };
    Agent_failed { agent = Agent_id "a2"; reason = "тесты упали" };
    Budget_tick { agent; input_tokens = 1200; output_tokens = 340 };
  ]

let opened dir =
  Result.map_error
    (function
      | `Log (Log.Unreadable reason) -> "unreadable: " ^ reason
      | `Log (Log.Corrupt { line; reason }) -> Printf.sprintf "corrupt line %d: %s" line reason)
    (Log.open_ ~dir)

let () =
  List.iteri
    (fun at body ->
      let event = { Protocol.seq = at + 1; ts = 1.5; session; body } in
      let json = Yojson.Safe.to_string (Protocol.event_to_json event) in
      expect
        (Printf.sprintf "event %d survives JSON" (at + 1))
        (Ok event)
        (Result.map_error (fun (`Protocol reason) -> reason)
           (Protocol.event_of_json (Yojson.Safe.from_string json))))
    bodies;
  List.iter
    (fun command ->
      expect "command survives JSON" (Ok command)
        (Result.map_error (fun (`Protocol reason) -> reason)
           (Protocol.command_of_json (Protocol.command_to_json command))))
    [ Protocol.Input_submit { text = "сделай X" }; Log_since { seq = 42 } ];
  expect "unknown kind is refused"
    (Error "unknown or malformed agent.danced")
    (Result.map_error (fun (`Protocol reason) -> reason)
       (Protocol.event_of_json
          (`Assoc
            [
              ("seq", `Int 1);
              ("ts", `Float 0.);
              ("session", `String "s");
              ("kind", `String "agent.danced");
              ("payload", `Assoc []);
            ])));
  let dir = fresh_dir () in
  check "log opens empty and appends in order"
    (Result.bind (opened dir) (fun log ->
         let seqs = List.map (fun body -> (Log.append log ~session body).seq) bodies in
         if seqs = List.init (List.length bodies) (fun at -> at + 1) then Ok () else Error "seq not 1..n"));
  check "log reopens with the same events"
    (Result.bind (opened dir) (fun log ->
         let bodies' = List.map (fun (event : Protocol.event) -> event.body) (Log.since log 0) in
         if bodies' = bodies then Ok () else Error "bodies differ"));
  check "since returns only the tail"
    (Result.bind (opened dir) (fun log ->
         match Log.since log 5 with
         | [ { seq = 6; _ }; { seq = 7; _ } ] -> Ok ()
         | events -> Error (Printf.sprintf "%d events" (List.length events))));
  let path = List.fold_left Filename.concat dir [ ".teaide"; "log"; "events.jsonl" ] in
  Out_channel.with_open_gen [ Open_append; Open_binary ] 0o600 path (fun channel ->
      output_string channel "{\"seq\":8,\"ts\":1.0,\"sess");
  check "a torn last line is dropped and the log goes on"
    (Result.bind (opened dir) (fun log ->
         let next = Log.append log ~session (Agent_step { agent; step = 4; description = "x" }) in
         if Log.last log = 8 && next.seq = 8 then Ok () else Error "wrong seq after torn line"));
  check "the log still reopens after the repair"
    (Result.map (fun _ -> ()) (opened dir));
  let broken = fresh_dir () in
  let broken_path = List.fold_left Filename.concat broken [ ".teaide"; "log"; "events.jsonl" ] in
  ignore (opened broken);
  Out_channel.with_open_bin broken_path (fun channel -> output_string channel "not json\n{}\n");
  check "a corrupt complete line stops the open"
    (match Log.open_ ~dir:broken with
    | Error (`Log (Log.Corrupt { line = 1; _ })) -> Ok ()
    | Error _ -> Error "other error"
    | Ok _ -> Error "opened");
  check "after waits for the next append"
    (Result.bind (opened (fresh_dir ())) (fun log ->
         let waiting = Log.after log 0 in
         ignore (Log.append log ~session (List.hd bodies));
         match Lwt.state waiting with
         | Lwt.Return [ { seq = 1; _ } ] -> Ok ()
         | _ -> Error "not resolved"));
  let root = fresh_dir () in
  Sys.mkdir (Filename.concat root "src") 0o700;
  Out_channel.with_open_bin (Filename.concat root "src/a.ml") (fun channel -> output_string channel "let x = 1\n");
  let outside = fresh_dir () in
  Out_channel.with_open_bin (Filename.concat outside "secret") (fun channel -> output_string channel "s");
  Unix.symlink (Filename.concat outside "secret") (Filename.concat root "link");
  let project = Workspace.at root in
  let refused text expected =
    match Workspace.Path.parse project text with
    | Error (`Path refusal) when refusal = expected -> Ok ()
    | Error _ -> Error "other refusal"
    | Ok _ -> Error "accepted"
  in
  check "a project file parses" (Result.map (fun _ -> ()) (Result.map_error (fun (`Path _) -> "refused") (Workspace.Path.parse project "src/a.ml")));
  check "../ is refused" (refused "../etc/passwd" Workspace.Path.Outside);
  check "an absolute path is refused" (refused "/etc/passwd" Workspace.Path.Outside);
  check "a symlink out of the project is refused" (refused "link" Workspace.Path.Outside);
  check "a directory is not a file" (refused "src" Workspace.Path.Missing);
  check "file search matches a subsequence"
    (if Workspace.list project ~query:"sa" = [ "src/a.ml" ] then Ok () else Error "wrong list");
  if !failures > 0 then exit 1
