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
    Protocol.Goal_created { goal; text = "Make an «accept» button — with unicode" };
    Agent_spawned { agent; goal; parent = None; task = "plan"; title = None; role = None };
    Agent_spawned { agent = Agent_id "a2"; goal; parent = Some agent; task = "code"; title = None; role = None };
    Agent_step { agent; step = 3; description = "reads main.ml" };
    Agent_finished { agent; summary = "done" };
    Agent_failed { agent = Agent_id "a2"; reason = "tests failed"; report = None };
    Budget_tick { agent; input_tokens = 1200; output_tokens = 340; counted = None; cached_tokens = None; written_tokens = None; model = None; step = None; over = None };
  ]

let live_bodies : Protocol.body list =
  [
    Goal_launched { goal; budget = 400_000; branch = "teaide/g1"; model = "replay taxonomy.json" };
    Goal_ended { goal; ending = Over_budget { spent = 5_200; budget = 5_000; over = None } };
    Agent_touched { agent; read = [ "app/api/posts/route.ts" ]; changed = [] };
    Agent_stopped { agent; cause = Person_stopped };
    Agent_faulted { agent; fault = Model_unreachable { fault = Replay_exhausted { cue = "planner: x"; turn = 3 } } };
    Consent_asked
      {
        consent = Consent_id "c9";
        asker = For_agent agent;
        call = Integration_call { integration = "slack"; tool = "slack_send_message"; arguments = `Assoc [ ("channel_id", `String "C01") ] };
        steered = None;
        reach = None;
        said = None;
        control = None;
        binds = None;
        question = None;
      };
    Consent_answered { consent = Consent_id "c9"; grant = Always; by = None };
    Diff_merged { diff = Diff_id "d4"; goal; commit = "a2e7454" };
    Merge_conflicted { diff = Diff_id "d4"; goal; files = [ "app/api/posts/route.ts" ] };
    Merge_resolved { diff = Diff_id "d4"; side = Theirs };
  ]

let opened dir =
  Result.map_error
    (function
      | `Log (Log.Unreadable reason) -> "unreadable: " ^ reason
      | `Log (Log.Out_of_order { line; _ }) -> Printf.sprintf "corrupt line %d" line)
    (Log.open_ ~dir)

let () =
  List.iteri
    (fun at body ->
      let event = { Protocol.seq = at + 1; ts = 1.5; session; body } in
      let json = Yojson.Safe.to_string (Protocol.event_to_json event) in
      expect
        (Printf.sprintf "event %d survives JSON" (at + 1))
        (Ok event)
        (Protocol.event_parsed (Yojson.Safe.from_string json)))
    (bodies @ live_bodies);
  let failed =
    {
      Protocol.seq = 1;
      ts = 2.5;
      session;
      body = Widget_failed { widget = Widget_id "Board"; failure = Undeclared { module_name = "Board"; name = "view" } };
    }
  in
  expect "a widget failure survives JSON" (Ok failed) (Protocol.event_parsed (Protocol.event_to_json failed));
  List.iter
    (fun command ->
      expect "command survives JSON" (Ok command) (Protocol.command_parsed (Protocol.command_to_json command)))
    [ Protocol.Input_submit { text = "do X" }; Log_since { seq = 42 } ];
  List.iter
    (fun reply ->
      expect "reply survives JSON" (Ok reply)
        (match Protocol.inbound_to_json (Replied reply) with
        | `Assoc [ ("reply", json) ] -> Protocol.reply_parsed json
        | json -> Error (`Protocol (Protocol.Misshapen { report = Yojson.Safe.to_string json }))))
    [
      Protocol.Problem { problem = File_too_large { path = "big.bin"; size = 3_000_000 } };
      Problem { problem = Command_unreadable { fault = Unknown_kind { kind = "agent.danced" } } };
      Problem { problem = Widget_build_failed { widget = Widget_id "Board"; attempts = 3; failure = Compile_failed { report = "TYPE MISMATCH" } } };
      Problem { problem = Model_not_configured { setup = Key_missing { variable = "ANTHROPIC_API_KEY" } } };
      Problem { problem = Router_not_connected };
      Info { info = Widget_created { widget = Widget_id "Board" } };
      Tool_refused { call = "c1"; problem = Integration_unavailable { integration = "jira" } };
    ];
  check "a payload of the wrong shape is refused in words that name the message"
    (match Protocol.command_parsed (`Assoc [ ("kind", `String "log.since"); ("payload", `Assoc [ ("seq", `String "x") ]) ]) with
    | Error (`Protocol (Misshapen { report = "log.since: expected int but got string: \"x\"" })) -> Ok ()
    | Error (`Protocol (Misshapen { report })) -> Error report
    | Error (`Protocol (Unknown_kind _)) | Ok _ -> Error "taken otherwise");
  expect "unknown kind is refused"
    (Error (`Protocol (Protocol.Unknown_kind { kind = "agent.danced" })))
    (Protocol.event_parsed
          (`Assoc
            [
              ("seq", `Int 1);
              ("ts", `Float 0.);
              ("session", `String "s");
              ("kind", `String "agent.danced");
              ("payload", `Assoc []);
            ]));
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
  check "a corrupt complete line is set aside and the log opens"
    (match Log.open_ ~dir:broken with
    | Ok log -> (
        match Log.since log 0 with
        | [ { seq = 1; body = Log_set_aside { reason = Set_aside_not_json _; _ }; _ }; { seq = 2; body = Log_set_aside { reason = Set_aside_not_event _; _ }; _ } ] -> Ok ()
        | _ -> Error "not set aside")
    | Error _ -> Error "not opened");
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
  Result.iter
    (fun log ->
      let kernel = Commands.create log project ~toolchain:(Toolchain.inherited ()) ~session in
      let unrouted ~reply:_ = Lwt.return_unit in
      let elsewhere =
        {
          Commands.widget_event = (fun ~by:_ ~runs:_ ~widget:_ ~version:_ ~path:_ ~text:_ -> unrouted);
          widget_pointer = (fun ~by:_ ~runs:_ ~widget:_ ~version:_ ~path:_ ~pointer:_ -> unrouted);
          tool_call = (fun ~call:_ ~integration:_ ~tool:_ ~arguments:_ -> unrouted);
          input_submit = (fun ~by:_ ~text:_ -> unrouted);
          browser = (fun ~by:_ _ -> unrouted);
          chat_say = (fun ~by:_ ~text:_ ~attachments:_ ~session:_ ~delivery:_ ~addressed:_ ~groom_with:_ -> unrouted);
          groom_step = (fun ~by:_ ~conversation:_ ~groom:_ _ -> unrouted);
          chat_start = (fun ~by:_ ~conversation:_ ~text:_ -> unrouted);
          chat_action = (fun ~action:_ -> unrouted);
          chat_new = (fun ~by:_ ~text:_ ~place:_ ~attachments:_ ~waiting:_ ~groom_with:_ -> unrouted);
          chat_place = (fun ~session:_ ~change:_ -> unrouted);
          chat_delete = (fun ~conversation:_ -> unrouted);
          chat_edits = (fun ~session:_ ~choice:_ -> unrouted);
          review_remark = (fun ~session:_ ~remark:_ ~path:_ ~line:_ ~text:_ -> unrouted);
          review_drop = (fun ~session:_ ~remark:_ -> unrouted);
          review_send = (fun ~session:_ ~answer:_ ~words:_ -> unrouted);
          worktree_retire = (fun ~path:_ ~work:_ -> unrouted);
          widget_create = (fun ~name:_ ~integration:_ ~tool:_ ~arguments:_ -> unrouted);
          widget_create_from_bus = (fun ~name:_ ~source:_ -> unrouted);
          auto_view = (fun ~call:_ ~value:_ -> unrouted);
          goal_stop = (fun ~goal:_ -> unrouted);
          question_stop = (fun ~question:_ ~keep:_ -> unrouted);
          question_look = (fun ~question:_ -> unrouted);
          question_skip = (fun ~question:_ ~command:_ -> unrouted);
          goal_continue = (fun ~goal:_ ~budget:_ -> unrouted);
          agent_stop = (fun ~agent:_ -> unrouted);
          agent_retry = (fun ~agent:_ -> unrouted);
          editor_focused = (fun ~path:_ -> Lwt.return_unit);
          ref_focused = (fun ~ref:_ -> Lwt.return_unit);
          evidence_export = (fun ~scope:_ ~reply:_ -> Lwt.return_unit);
          widget_undo = (fun ~question:_ ~widget:_ -> unrouted);
          widget_drop = (fun ~widget:_ -> Lwt.return_unit);
          widget_restore = (fun ~widget:_ -> unrouted);
          person_active = (fun () -> Lwt.return_unit);
          chat_present = (fun ~session:_ -> Lwt.return_unit);
          chat_open = (fun ~widget:_ ~subject:_ -> Lwt.return_unit);
          room_rule = (fun ~by:_ ~conversation:_ _ -> unrouted);
          room_pause = (fun ~by:_ ~conversation:_ ~agent:_ _ -> unrouted);
          room_remove = (fun ~by:_ ~conversation:_ ~agent:_ -> unrouted);
          room_bring = (fun ~by:_ ~conversation:_ _ _ -> unrouted);
          room_offers = (fun ~by:_ ~conversation:_ -> unrouted);
          room_owner_answer = (fun ~by:_ ~conversation:_ ~agent:_ ~ask:_ _ -> unrouted);
          queue = (fun ~by:_ ~session:_ _ -> unrouted);
          plan = (fun ~by:_ ~conversation:_ _ -> unrouted);
        }
      in
      let answered command =
        let replies = ref [] in
        Lwt_main.run
          (Commands.handle kernel elsewhere ~by:{ person = "tester"; name = "Tester" } ~runs:(fun _ -> Lwt.return_error Protocol.Owner_only)
             ~reply:(fun reply ->
               replies := reply :: !replies;
               Lwt.return_unit)
             command);
        List.rev !replies
      in
      let edited = "let x = 2\n" in
      let version = Workspace.version "let x = 1\n" in
      expect "a missing file is a typed problem"
        [ Protocol.Problem { problem = File_missing { path = "src/b.ml" } } ]
        (answered (File_open { path = "src/b.ml" }));
      expect "a path out of the project is a typed problem"
        [ Protocol.Problem { problem = Path_outside { path = "../etc/passwd" } } ]
        (answered (File_open { path = "../etc/passwd" }));
      expect "an unknown diff is a typed problem"
        [ Protocol.Problem { problem = Diff_not_found { diff = Diff_id "d9" } } ]
        (answered (Diff_accept { diff = Diff_id "d9" }));
      expect "saving the same text is no change"
        [ Protocol.Problem { problem = No_changes { path = "src/a.ml" } } ]
        (answered (File_save { path = "src/a.ml"; base = version; text = "let x = 1\n" }));
      expect "saving over a changed file is refused"
        [ Protocol.Problem { problem = File_changed { path = "src/a.ml" } } ]
        (answered (File_save { path = "src/a.ml"; base = "stale"; text = edited }));
      let staged = answered (File_save { path = "src/a.ml"; base = version; text = edited }) in
      check "a manual edit is staged as a diff"
        (match staged with
        | [ Protocol.Info { info = Edit_staged { diff; path = "src/a.ml" } } ] -> (
            match answered (Diff_accept { diff }) @ answered (Diff_accept { diff }) with
            | [ Protocol.Problem { problem = Diff_settled { diff = settled } } ] when settled = diff -> Ok ()
            | _ -> Error "accepting twice did not settle")
        | _ -> Error "no edit_staged info"))
    (opened root);
  if !failures > 0 then exit 1
