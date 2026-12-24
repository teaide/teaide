let failures = ref 0

let check name outcome =
  match outcome with
  | Ok () -> Printf.printf "ok    %s\n" name
  | Error reason ->
      incr failures;
      Printf.printf "FAIL  %s: %s\n" name reason

let within text piece =
  let n = String.length piece in
  let rec at i = i + n <= String.length text && (String.sub text i n = piece || at (i + 1)) in
  at 0

let holds name text pieces =
  check name
    (Option.fold ~none:(Ok ()) ~some:(fun missing -> Error ("missing " ^ missing)) (List.find_opt (fun piece -> not (within text piece)) pieces))

let tool name access properties required : Integration.Client.tool =
  {
    name;
    about = name;
    access;
    schema =
      `Assoc
        [
          ("type", `String "object");
          ("properties", `Assoc (List.map (fun (key, kind) -> (key, `Assoc [ ("type", `String kind) ])) properties));
          ("required", `List (List.map (fun key -> `String key) required));
        ];
    answer = None;
  }

let git ~cwd arguments =
  match Unix.system (Filename.quote_command "git" ("-C" :: cwd :: arguments) ^ " >/dev/null 2>&1") with
  | Unix.WEXITED 0 -> ()
  | _ -> failwith ("git " ^ String.concat " " arguments)

let write path text = Out_channel.with_open_bin path (fun channel -> output_string channel text)

let () =
  (match
     Integration.Bridge.api ~module_name:"Slack" ~integration:"slack"
       [
         tool "slack_search_channels" Reads [ ("query", "string") ] [ "query" ];
         tool "slack_send_message" Changes [ ("channel_id", "string"); ("message", "string") ] [ "channel_id"; "message" ];
         tool "slack_read_channel" Reads [ ("channel_id", "string"); ("limit", "integer") ] [ "channel_id" ];
       ]
   with
  | Error reason -> check "an MCP server becomes an API module" (Error reason)
  | Ok api ->
      holds "an MCP server becomes an API module with typed calls" (Api.source api)
        [
          "slackSendMessage : { channelId : String, message : String } -> Task ApiErr String";
          "slackReadChannel : { channelId : String } -> { limit : Maybe Int } -> Task ApiErr String";
          "slackSearchChannels : { query : String } -> Task ApiErr String";
        ];
      check "a changing tool is a POST, a reading one a GET"
        (match
           ( Option.map (fun (operation : Api.operation) -> operation.meth) (Api.operation api "slackSendMessage"),
             Option.map (fun (operation : Api.operation) -> operation.meth) (Api.operation api "slackSearchChannels") )
         with
        | Some Post, Some Get -> Ok ()
        | _ -> Error "methods");
      check "a call's arguments go back to the tool's JSON keys"
        (Option.fold ~none:(Error "no operation")
           ~some:(fun operation ->
             match
               Integration.Bridge.arguments api operation
                 (Value.V_record
                    [
                      ( "options",
                        V_record
                          [ ("limit", V_constr { constructor = { module_name = "Maybe"; name = "Just" }; arguments = [ V_number 5. ] }) ] );
                      ("required", V_record [ ("channelId", V_string "C01") ]);
                    ])
             with
             | `Assoc [ ("channel_id", `String "C01"); ("limit", `Int 5) ] -> Ok ()
             | other -> Error (Yojson.Safe.to_string other))
           (Api.operation api "slackReadChannel")));
  let project = Filename.temp_dir "teaide-agents" "" in
  Unix.mkdir (Filename.concat project ".teaide") 0o755;
  write (Filename.concat project "script.json")
    {|{ "goals": [ { "goal": "posts API", "planner": [ { "reply": ["first", "turn"], "input": 10, "output": 2 } ],
       "parts": [ { "part": "route.ts", "turns": [ { "reply": "edit", "output": 7 } ], "again": [ { "reply": "again" } ] } ] } ] }|};
  write (List.fold_left Filename.concat project [ ".teaide"; "model.json" ]) {|{ "provider": "replay", "script": "script.json" }|};
  (match Model.read ~project with
  | Error _ -> check "the replay provider reads its script" (Error "not read")
  | Ok model ->
      let turn cue history = Lwt_main.run (Model.turn model ~cue ~limit:Model.longest ~system:"" history) in
      let user = { Llm.role = User; parts = [ Text "task" ] } and assistant = { Llm.role = Assistant; parts = [ Text "reply" ] } in
      check "a replayed turn answers with the recorded text and usage"
        (match turn (Planning { goal = "Fix the posts API crash" }) [ user ] with
        | Ok { reply = { text = "first\nturn"; usage = { input = 10; output = 2; _ } }; _ } -> Ok ()
        | _ -> Error "wrong turn");
      check "a session past its recorded turns is exhausted"
        (match turn (Planning { goal = "posts api" }) [ user; assistant; user ] with
        | Error (`Model (Protocol.Replay_exhausted { turn = 2; _ })) -> Ok ()
        | _ -> Error "not exhausted");
      check "a reworked part answers from again"
        (match turn (Doing { goal = "the posts API"; part = "fix app/api/posts/route.ts"; round = 1 }) [ user ] with
        | Ok { reply = { text = "again"; _ }; _ } -> Ok ()
        | _ -> Error "not again");
      check "an unrecorded goal is unmatched"
        (match turn (Planning { goal = "something else" }) [ user ] with
        | Error (`Model (Protocol.Replay_unmatched _)) -> Ok ()
        | _ -> Error "matched");
      check "a widget the script does not record is unmatched"
        (match turn (Widget { wish = "a clock" }) [ user ] with Error (`Model (Protocol.Replay_unmatched _)) -> Ok () | _ -> Error "replayed"));
  write (Filename.concat project "script.json") {|{ "goals": [ { "goal": "lost call", "planner": [ { "reply": "never", "wait": "never" } ] } ] }|};
  (match Model.read ~project with
  | Error _ -> check "a replay script with a lost call reads" (Error "not read")
  | Ok model ->
      check "a recorded turn that waits forever never answers"
        (match
           Lwt_main.run
             (Lwt.pick
                [
                  Lwt.map (fun _ -> `Answered) (Model.turn model ~cue:(Planning { goal = "a lost call" }) ~limit:Model.longest ~system:"" [ { Llm.role = User; parts = [ Text "task" ] } ]);
                  Lwt.map (fun () -> `Waiting) (Lwt_unix.sleep 0.3);
                ])
         with
        | `Waiting -> Ok ()
        | `Answered -> Error "answered"));
  Sys.set_signal Sys.sigpipe Sys.Signal_ignore;
  write (List.fold_left Filename.concat project [ ".teaide"; "model.json" ]) {|{ "provider": "command", "command": "/bin/sh", "args": ["-c", "echo no such model >&2; exit 3"] }|};
  Unix.putenv "TEAIDE_CONFIG" (Filename.temp_dir "teaide-agents-config" "");
  check "an untrusted folder's command model is refused"
    (match Model.read ~project with Error (`Model Protocol.Setup_untrusted) -> Ok () | Ok _ | Error _ -> Error "read");
  Result.iter_error (fun _ -> prerr_endline "the folder's trust is not saved") (Trust.grant ~project);
  (match Model.read ~project with
  | Error _ -> check "the command provider reads its setup" (Error "not read")
  | Ok model ->
      check "a model command that exits before it reads a long prompt is a fault of the turn, not a lost call"
        (match Lwt_main.run (Model.turn model ~cue:(Planning { goal = "g" }) ~limit:Model.longest ~system:(String.make 400_000 'x') [ { Llm.role = User; parts = [ Text "task" ] } ]) with
        | Error (`Model (Protocol.Command_exited { code = 3; said = Some "no such model"; _ })) -> Ok ()
        | Error (`Model fault) -> Error (Yojson.Basic.to_string (Protocol.model_fault_to_json fault))
        | Ok _ -> Error "answered"
        | exception problem -> Error ("raised " ^ Printexc.to_string problem)));
  let repo = Filename.temp_dir "teaide-worktree" "" in
  git ~cwd:repo [ "init"; "-q"; "-b"; "main" ];
  write (Filename.concat repo "notes.txt") "one\ntwo\nthree\n";
  git ~cwd:repo [ "add"; "-A" ];
  git ~cwd:repo [ "-c"; "user.name=T"; "-c"; "user.email=t@e"; "commit"; "-qm"; "start" ];
  let run promise = Lwt_main.run promise in
  (match run (Worktree.opened ~project:repo ~base:Head ~name:"g1") with
  | Error (`Worktree error) -> check "a goal gets a worktree" (Error (Worktree.report error))
  | Ok goal -> (
      check "a goal gets a worktree on its branch" (if Worktree.branch goal = "teaide/g1" then Ok () else Error (Worktree.branch goal));
      match (run (Worktree.branched goal ~name:"g1-a1"), run (Worktree.branched goal ~name:"g1-a2")) with
      | Ok first, Ok second -> (
          write (Filename.concat (Worktree.directory first) "notes.txt") "one\nTWO\nthree\n";
          write (Filename.concat (Worktree.directory second) "notes.txt") "one\n2\nthree\n";
          ignore (run (Worktree.committed first ~message:"first"));
          ignore (run (Worktree.committed second ~message:"second"));
          check "the first agent's branch merges into the goal branch"
            (match run (Worktree.merged ~into:goal first) with Ok (Merged _) -> Ok () | _ -> Error "not merged");
          check "the second one conflicts on the same line"
            (match run (Worktree.merged ~into:goal second) with
            | Ok (Conflicted [ "notes.txt" ]) -> Ok ()
            | _ -> Error "no conflict");
          check "taking the agent's side resolves it"
            (match run (Worktree.resolved ~into:goal second Theirs) with
            | Ok _ when In_channel.with_open_bin (Filename.concat (Worktree.directory goal) "notes.txt") In_channel.input_all = "one\n2\nthree\n" -> Ok ()
            | _ -> Error "not resolved");
          check "the person's checkout is untouched"
            (if In_channel.with_open_bin (Filename.concat repo "notes.txt") In_channel.input_all = "one\ntwo\nthree\n" then Ok () else Error "changed");
          check "removing a goal's tree keeps its branch while it holds commits the checkout lacks"
            (match run (Worktree.removed goal) with
            | Error _ when not (Sys.file_exists (Worktree.directory goal)) -> (
                match Unix.system (Filename.quote_command "git" [ "-C"; repo; "rev-parse"; "--verify"; "-q"; "teaide/g1" ] ^ " >/dev/null") with
                | WEXITED 0 -> Ok ()
                | _ -> Error "the branch is gone")
            | Error _ -> Error "the tree stayed"
            | Ok () -> Error "the branch with commits was deleted"))
      | _ -> check "agents get worktrees" (Error "no branch")));
  check "a goal that changed nothing leaves no tree and no branch"
    (match run (Worktree.opened ~project:repo ~base:Head ~name:"g2") with
    | Error (`Worktree error) -> Error (Worktree.report error)
    | Ok tree -> (
        match run (Worktree.removed tree) with
        | Error (`Worktree error) -> Error (Worktree.report error)
        | Ok () -> (
            match (Sys.file_exists (Worktree.directory tree), Unix.system (Filename.quote_command "git" [ "-C"; repo; "rev-parse"; "--verify"; "-q"; "teaide/g2" ] ^ " >/dev/null")) with
            | false, WEXITED 1 -> Ok ()
            | _ -> Error "left behind")));
  check "outside a repository there is no worktree"
    (match run (Worktree.opened ~project:(Filename.temp_dir "teaide-plain" "") ~base:Head ~name:"g1") with
    | Error (`Worktree (Worktree.Not_a_repository _)) -> Ok ()
    | _ -> Error "a worktree");
  let built = Filename.temp_dir "teaide-ignored" "" in
  Unix.mkdir (Filename.concat built "src") 0o755;
  write (Filename.concat built ".gitignore") "*.o\nbuild/\n";
  write (List.fold_left Filename.concat built [ "src"; "app.ml" ]) "let x = 1\n";
  git ~cwd:built [ "init"; "-q"; "-b"; "main" ];
  git ~cwd:built [ "add"; "-A" ];
  git ~cwd:built [ "-c"; "user.name=T"; "-c"; "user.email=t@e"; "commit"; "-qm"; "start" ];
  check "a build's output that .gitignore covers never reaches an agent's diff, its output stays the command's own, and a note says it was not kept"
    (match run (Worktree.opened ~project:built ~base:Head ~name:"g3") with
    | Error (`Worktree error) -> Error (Worktree.report error)
    | Ok tree -> (
        match Os.moved (Worktree.directory tree) (Servers.granted ~project:built ~apis:[] ~untrusted:[]) with
        | Error report -> Error report
        | Ok os -> (
            let ran, changes, notes =
              run (Tools.contained (Os.workspace os) [] "mkdir -p build && printf x > build/app.exe && printf o > src/app.o && printf 'let x = 2\\n' > src/app.ml")
            in
            match (List.map (fun (change : Tools.change) -> (change.path :> string)) changes, Tools.noted notes) with
            | [ "src/app.ml" ], [ "Not kept, because git ignores them: build/app.exe, src/app.o" ] when not (within ran.out "not kept") -> Ok ()
            | paths, said -> Error (Printf.sprintf "staged [%s], out %S, notes %s" (String.concat ", " paths) ran.out (String.concat "; " said)))));
  let dir = Filename.temp_dir "teaide-consent" "" in
  (match Log.open_ ~dir with
  | Error _ -> check "consent log" (Error "no log")
  | Ok log ->
      let session = Protocol.Session_id "s" and agent = Protocol.Agent_id "a1" in
      ignore (Log.append log ~session (Goal_created { goal = Goal_id "g1"; text = "goal" }));
      ignore (Log.append log ~session (Agent_spawned { agent; goal = Goal_id "g1"; parent = None; task = "t"; title = None; role = None }));
      ignore (Log.append log ~session (Agent_spawned { agent = Agent_id "a2"; goal = Goal_id "g1"; parent = None; task = "t"; title = None; role = None }));
      let call = Protocol.Integration_call { integration = "slack"; tool = "slack_send_message"; arguments = `Assoc [] } in
      let asked = Consent.ask log ~session (For_agent agent) (Plain call) in
      check "a call without a grant asks the person" (match Lwt.state asked with Sleep -> Ok () | _ -> Error "answered");
      let consent =
        List.find_map (fun (event : Protocol.event) -> match event.body with Consent_asked { consent; _ } -> Some consent | _ -> None) (Log.since log 0)
      in
      Option.iter (fun consent -> ignore (Log.append log ~session (Consent_answered { consent; grant = Always; by = None }))) consent;
      check "Always lets the call through" (match run asked with Device.Agrees -> Ok () | Declines -> Error "declined");
      check "Always holds for another agent of the goal"
        (match Lwt.state (Consent.ask log ~session (For_agent (Agent_id "a2")) (Plain call)) with Return Agrees -> Ok () | _ -> Error "asked again");
      check "Always does not hold for another tool"
        (match
           Lwt.state
             (Consent.ask log ~session (For_agent agent)
                (Plain (Integration_call { integration = "slack"; tool = "slack_delete"; arguments = `Assoc [] })))
         with
        | Sleep -> Ok ()
        | _ -> Error "granted"));
  let recorded =
    let lines = List.map Yojson.Safe.from_string (In_channel.with_open_bin "sqlgg-g71.jsonl" In_channel.input_lines) in
    let read = List.map (Older.read Protocol.event_parsed ~convert:Older.event) lines in
    check "every line of sqlgg's g71, written before variants had today's form, reads, and goes back to what it was"
      (match List.find_opt (fun (line, read) -> Result.is_error read || not (Yojson.Safe.equal (Older.event_before (Older.event line)) line)) (List.combine lines read) with
      | None -> Ok ()
      | Some (line, _) -> Error (Yojson.Safe.to_string line));
    List.filter_map (fun read -> Option.map Older.found (Result.to_option read)) read
  in
  let course = Agents.Course.of_events (Goal_id "g71") recorded in
  check "sqlgg's g71, which its budget stopped, goes on with its three agents from where they stopped"
    (match course with
    | Spent { spent = 418_054; budget = 400_000; plan = Planned { planner = Agent_id "a74"; parts }; _ } -> (
        match parts with
        | [ Resumable first; Resumable second; Resumable third ]
          when (first.agent, second.agent, third.agent) = (Agent_id "a83", Agent_id "a84", Agent_id "a85")
               && String.starts_with ~prefix:"Data source:" first.task
               && third.steps = [ "I need the JSON contract from the first part, which another agent writes in its own copy. Next I'll read the goal and its agents to find it." ] ->
            Ok ()
        | _ -> Error "other parts")
    | _ -> Error "not a spent goal");
  check "g71 goes on only above the 418054 tokens it spent"
    (match (Agents.Course.raised course ~budget:418_054, Agents.Course.raised course ~budget:600_000) with
    | Error (Below_spent { spent = 418_054; asked = 418_054 }), Ok raised when raised.budget = 600_000 -> Ok ()
    | _ -> Error "raised otherwise");
  if !failures > 0 then exit 1
