open QCheck2

let tape name = Runtimes.Wire.taped (Runtimes.Wire.tape_of_file (Filename.concat "tapes" name))
let thread = "01a27065-b3f8-72e1-9f57-3e36f15650e8"
let first_turn = "01a27065-b45d-7b31-b3f0-4f20f64cdb01"
let fork_thread = "01a27065-bd0d-7e62-af2a-b16537dbb627"
let settings = { Runtimes.Codex_server.cwd = "/work"; model = Some "gpt-fake"; effort = "low"; tools = Some ("teaide-mcp", [ "chat"; "/tmp/teaide.sock" ]) }
let once name check = Test.make ~name ~count:1 Gen.unit (fun () -> check ())
let said text = [ { Llm.role = User; parts = [ Text text ] } ]
let field key = function `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null
let methods wire = List.filter_map (fun line -> match field "method" line with `String name -> Some (name, field "params" line) | _ -> None) (Runtimes.Wire.sent wire)

let steering () =
  let steered = ref [] in
  ( steered,
    function
    | None -> ()
    | Some steer ->
        Lwt.async (fun () ->
            Lwt.map (fun outcome -> steered := outcome :: !steered) (steer "steered in")) )

let codex_start () =
  let wire = tape "codex-start.jsonl" in
  Lwt_main.run
    (Lwt.bind (Runtimes.Codex_server.opened wire) (function
      | Error report -> Lwt.return (Test.fail_reportf "initialize: %s" (Runtimes.Problem.words report))
      | Ok server ->
          let turn thread_is text = Runtimes.Codex_server.turn server settings ~thread:thread_is ~operation:(Prompt { text; images = [] }) ~heard:ignore ~control:ignore in
          Lwt.bind (turn (Fresh Kept) "hello one") (fun one ->
              Lwt.map
                (fun two ->
                  match (one, two) with
                  | Ok (one : Runtimes.Codex_server.turned), Ok (two : Runtimes.Codex_server.turned) ->
                      let started = List.assoc_opt "thread/start" (methods wire) in
                      (Streaming.Reply.text one.reply = "Fake codex reply 1." || Test.fail_reportf "first reply %S" (Streaming.Reply.text one.reply))
                      && (one.thread = thread && one.turn = first_turn || Test.fail_report "the first turn's thread or turn id")
                      && (Streaming.Reply.text two.reply = "Fake codex reply 2." && two.thread = thread || Test.fail_report "the second turn left the thread")
                      && (not (List.mem_assoc "thread/resume" (methods wire)) || Test.fail_report "a loaded thread was resumed again")
                      && (Option.fold ~none:false ~some:(fun params -> field "ephemeral" params = `Null) started || Test.fail_report "a chat's thread was started ephemeral")
                      && (Option.fold ~none:false ~some:(fun params -> field "mcp_servers" (field "config" params) <> `Null) started || Test.fail_report "TeaIDE's MCP server is not the thread's")
                      && (List.assoc_opt "config/read" (methods wire) = Some (`Assoc [ ("cwd", `String "/work") ]) || Test.fail_report "Codex's configuration was not read for the thread's folder")
                      && (Option.fold ~none:false ~some:(fun params -> field "personal" (field "mcp_servers" (field "config" params)) = `Assoc [ ("enabled", `Bool false) ]) started
                         || Test.fail_report "the person's own MCP server was not turned off")
                      && (List.length (List.filter (fun (method_, _) -> method_ = "config/read") (methods wire)) = 1 || Test.fail_report "a loaded thread read the configuration again")
                      && List.for_all
                           (fun (turned : Runtimes.Codex_server.turned) ->
                             Streaming.Reply.usage turned.reply = { Llm.input = 15; cached = 5; output = 7; written = 0 } || Test.fail_report "a turn's usage is not its own")
                           [ one; two ]
                  | Error report, _ | _, Error report -> Test.fail_reportf "a turn failed: %s" (Runtimes.Problem.words report))
                (turn (Resumed thread) "hello two"))))

let codex_resume () =
  let wire = tape "codex-resume.jsonl" in
  let steered, control = steering () in
  Lwt_main.run
    (Lwt.bind (Runtimes.Codex_server.opened wire) (function
      | Error report -> Lwt.return (Test.fail_reportf "initialize: %s" (Runtimes.Problem.words report))
      | Ok server ->
          Lwt.bind
            (Runtimes.Codex_server.turn server settings ~thread:(Resumed thread) ~operation:(Prompt { text = "slow resumed"; images = [] }) ~heard:ignore ~control)
            (fun resumed ->
              Lwt.map
                (fun forked ->
                  match (resumed, forked) with
                  | Ok (resumed : Runtimes.Codex_server.turned), Ok (forked : Runtimes.Codex_server.turned) ->
                      (Streaming.Reply.text resumed.reply = "Fake codex reply 4." && resumed.thread = thread || Test.fail_report "the resumed turn")
                      && (!steered = [ Ok () ] || Test.fail_report "the steer was not confirmed")
                      && (List.mem_assoc "thread/resume" (methods wire) || Test.fail_report "a new server did not resume the thread")
                      && (forked.thread = fork_thread && forked.thread <> thread || Test.fail_report "the fork shares its parent's thread")
                      && (Option.fold ~none:false ~some:(fun params -> field "lastTurnId" params = `String first_turn) (List.assoc_opt "thread/fork" (methods wire))
                         || Test.fail_report "the fork is not through the chosen turn")
                      && (Streaming.Reply.text forked.reply = "Fake codex reply 5." || Test.fail_report "the forked turn")
                      && List.for_all
                           (fun (method_, params) ->
                             let config = field "config" params in
                             (field "shell_tool" (field "features" config) = `Bool false
                             && field "default_tools_approval_mode" (field "teaide" (field "mcp_servers" config)) = `String "approve"
                             && field "enabled" (field "personal" (field "mcp_servers" config)) = `Bool false)
                             || Test.fail_reportf "%s gives Codex its own shell or MCP servers, or gates TeaIDE's tools" method_)
                           (List.filter (fun (method_, _) -> List.mem method_ [ "thread/resume"; "thread/fork" ]) (methods wire))
                  | Error report, _ | _, Error report -> Test.fail_reportf "a turn failed: %s" (Runtimes.Problem.words report))
                (Runtimes.Codex_server.turn server settings ~thread:(Forked { parent = thread; through = first_turn }) ~operation:(Prompt { text = "after fork"; images = [] })
                   ~heard:ignore ~control:ignore))))

let codex_tools () =
  let wire = tape "codex-tools.jsonl" in
  let activity = ref [] in
  let heard = function Streaming.Event.Native_activity state -> activity := state :: !activity | _ -> () in
  Lwt_main.run
    (Lwt.bind (Runtimes.Codex_server.opened wire) (function
      | Error report -> Lwt.return (Test.fail_reportf "initialize: %s" (Runtimes.Problem.words report))
      | Ok server ->
          Lwt.map
            (function
              | Ok (turned : Runtimes.Codex_server.turned) ->
                  (Streaming.Reply.text turned.reply = "done" || Test.fail_reportf "the reply %S" (Streaming.Reply.text turned.reply))
                  && (!activity = [ []; [ Calling_integration (Some "lane__run") ] ] || Test.fail_report "the MCP call did not start and finish by name")
              | Error report -> Test.fail_reportf "the turn failed: %s" (Runtimes.Problem.words report))
            (Runtimes.Codex_server.turn server settings ~thread:(Fresh Kept) ~operation:(Prompt { text = "go"; images = [] }) ~heard ~control:ignore)))

let claude_start () =
  let wire = tape "claude-start.jsonl" in
  let process = Runtimes.Claude_live.opened wire in
  let tools = ref [] and composing = ref [] and messages = ref [] in
  let heard = function
    | Streaming.Event.Tool { name; _ } -> tools := name :: !tools
    | Composing name -> composing := name :: !composing
    | Message { text; _ } -> messages := text :: !messages
    | _ -> ()
  in
  Lwt_main.run
    (Lwt.bind (Runtimes.Claude_live.turn process (said "please use tool") ~heard ~control:ignore) (fun one ->
         Lwt.map
           (fun two ->
             match (one, two) with
             | Ok (one : Runtimes.Claude_live.turned), Ok (two : Runtimes.Claude_live.turned) ->
                 (Streaming.Reply.text one.reply = "Fake reply 2." || Test.fail_reportf "first reply %S" (Streaming.Reply.text one.reply))
                 && (one.session = "aaaaaaaa-2222-4333-8444-555555555555" || Test.fail_report "the session")
                 && (one.mark = "19179bd2-a995-42e9-8b56-bc450953ec06" || Test.fail_reportf "the mark %s" one.mark)
                 && (List.mem "mcp__teaide__node__find_project" !tools || Test.fail_report "the MCP call was not heard")
                 && (List.mem "node__find_project" !composing || Test.fail_report "the call was not heard while Claude Code wrote it")
                 && (List.mem "Fake reply 2." !messages || Test.fail_report "Claude Code's message was not heard")
                 && (Streaming.Reply.usage one.reply = { Llm.input = 42; output = 14; cached = 3; written = 4 } || Test.fail_report "the first turn's usage")
                 && (Option.fold ~none:false ~some:(fun cost -> Float.abs (cost -. 0.0004686) < 1e-9) one.cost || Test.fail_report "the first turn's cost")
                 && (Option.fold ~none:false ~some:(fun cost -> Float.abs (cost -. 0.0001686) < 1e-9) two.cost || Test.fail_report "the second turn's cost is not its own")
                 && (Streaming.Reply.text two.reply = "Fake reply 3." && two.mark = "65b75cc2-c26e-4373-9264-da0bcbc7dbc9" || Test.fail_report "the second turn")
             | Error report, _ | _, Error report -> Test.fail_reportf "a turn failed: %s" (Runtimes.Problem.words report))
           (Runtimes.Claude_live.turn process (said "and then?") ~heard ~control:ignore)))

let claude_resume () =
  let process = Runtimes.Claude_live.opened (tape "claude-resume.jsonl") in
  let steered, control = steering () in
  match Lwt_main.run (Runtimes.Claude_live.turn process (said "slow resumed") ~heard:ignore ~control) with
  | Ok turned ->
      (!steered = [ Ok () ] || Test.fail_report "the queued message was not written")
      && (Streaming.Reply.text turned.reply = "Fake reply 4.\n\nFake reply 5." || Test.fail_reportf "the reply %S" (Streaming.Reply.text turned.reply))
      && (turned.mark = "e01c3b1c-c09a-4bb4-a38d-7193384ed61a" || Test.fail_report "the mark is not the queued message's answer")
      && (Streaming.Reply.usage turned.reply = { Llm.input = 24; output = 10; cached = 6; written = 8 } || Test.fail_report "the usage of both answers")
  | Error report -> Test.fail_reportf "the turn failed: %s" (Runtimes.Problem.words report)

let claude_fork () =
  let process = Runtimes.Claude_live.opened (tape "claude-fork.jsonl") in
  match Lwt_main.run (Runtimes.Claude_live.turn process (said "after fork") ~heard:ignore ~control:ignore) with
  | Ok turned -> (turned.session = "bbbbbbbb-2222-4333-8444-555555555555" || Test.fail_report "the fork's session") && Streaming.Reply.text turned.reply = "Fake reply 6."
  | Error report -> Test.fail_reportf "the turn failed: %s" (Runtimes.Problem.words report)

let recorded_argv name =
  List.find_map
    (fun line -> match Yojson.Safe.from_string line with `Assoc [ ("argv", `List argv) ] -> Some (List.filter_map Yojson.Safe.Util.to_string_option argv) | _ -> None)
    (In_channel.with_open_text (Filename.concat "tapes" name) In_channel.input_lines)

let pairs argv =
  let rec paired = function flag :: value :: rest when String.starts_with ~prefix:"--" flag -> (flag, value) :: paired (value :: rest) | _ :: rest -> paired rest | [] -> [] in
  paired argv

let claude = Claude.of_args ~program:"claude" [ "--model"; "claude-opus-5-5" ]
let live ?(claude = claude) ?(servers = Claude.Ours_only) ?(hands = Claude.Skills_only) ?(settings = Claude.Folders_too) session = Claude.live claude ~settings ~servers ~hands ~folder:"/tmp/prompts" ~environment:[| "PATH=/bin"; "CLAUDE_CODE_DISABLE_CLAUDE_MDS=1" |] ~system:"You answer TeaIDE." ~tools:("teaide-mcp", [ "chat"; "/tmp/s" ]) session
let opening = Claude.Opening (Option.get (Native_session.Id.of_string "cccccccc-2222-4333-8444-555555555555"))

let flags_as_recorded () =
  let id text = Option.get (Native_session.Id.of_string text) in
  let setup = Option.value ~default:[] (recorded_argv "claude-own-setup.jsonl") in
  List.for_all
    (fun (tape, session) ->
      let recorded = Option.value ~default:[] (recorded_argv tape) in
      let ours = (live session).argv in
      List.for_all
        (fun flag ->
          (not (String.starts_with ~prefix:"--" flag)) || flag = "--system-prompt-file" || List.mem flag recorded || List.mem flag setup
          || Test.fail_reportf "%s was not in a run the CLI accepted (%s)" flag tape)
        ours
      && List.for_all
           (fun flag -> List.assoc_opt flag (pairs ours) = List.assoc_opt flag (pairs recorded) || Test.fail_reportf "%s differs from the run the CLI accepted" flag)
           [ "--session-id"; "--resume"; "--resume-session-at"; "--allowedTools"; "--input-format"; "--output-format" ]
      && List.for_all
           (fun flag -> List.assoc_opt flag (pairs ours) = List.assoc_opt flag (pairs setup) || Test.fail_reportf "%s differs from the run that loaded the person's setup" flag)
           [ "--setting-sources"; "--settings"; "--tools"; "--allowedTools" ])
    [
      ("claude-start.jsonl", Claude.Opening (id "aaaaaaaa-2222-4333-8444-555555555555"));
      ("claude-resume.jsonl", Resuming (id "aaaaaaaa-2222-4333-8444-555555555555"));
      ( "claude-fork.jsonl",
        Forking { parent = id "aaaaaaaa-2222-4333-8444-555555555555"; at = "19179bd2-a995-42e9-8b56-bc450953ec06"; session = id "bbbbbbbb-2222-4333-8444-555555555555" } );
      ("claude-own-setup.jsonl", opening);
    ]

let claude_own_setup () =
  let tools = ref [] in
  let heard = function Streaming.Event.Tool { name; _ } -> tools := name :: !tools | _ -> () in
  let init =
    List.find_map
      (function Runtimes.Wire.From (Foreign json) when field "subtype" json = `String "init" -> Some json | From _ | To _ -> None)
      (Runtimes.Wire.tape_of_file (Filename.concat "tapes" "claude-own-setup.jsonl"))
  in
  let names key = Option.fold ~none:[] ~some:(fun init -> List.filter_map Yojson.Basic.Util.to_string_option (Yojson.Basic.Util.to_list (field key init))) init in
  let servers = Option.fold ~none:[] ~some:(fun init -> List.map (fun server -> field "name" server) (Yojson.Basic.Util.to_list (field "mcp_servers" init))) init in
  let ours = live opening in
  let settings = Option.fold ~none:`Null ~some:Yojson.Basic.from_string (List.assoc_opt "--settings" (pairs ours.argv)) in
  let off = Option.fold ~none:`Null ~some:Yojson.Basic.from_string (List.assoc_opt "--settings" (pairs (live ~claude:(Claude.without_skills claude [ "sql-review"; "probe" ]) opening).argv)) in
  let switched = Array.to_list ours.environment in
  (match Lwt_main.run (Runtimes.Claude_live.turn (Runtimes.Claude_live.opened (tape "claude-own-setup.jsonl")) (said "use your skill") ~heard ~control:ignore) with
  | Ok turned -> Streaming.Reply.text turned.reply = "done" && List.mem "Skill" !tools || Test.fail_reportf "the turn %S, tools %s" (Streaming.Reply.text turned.reply) (String.concat ", " !tools)
  | Error report -> Test.fail_reportf "the turn failed: %s" (Runtimes.Problem.words report))
  && (List.for_all (fun skill -> List.mem skill (names "skills")) [ "probe-claude-skill"; "probe-user-claude-skill" ] || Test.fail_report "the project's and the person's skills were not loaded")
  && (servers = [ `String "teaide" ] || Test.fail_report "an MCP server of the person's started")
  && (names "tools" = [ "Skill"; "mcp__teaide__lane__run" ] || Test.fail_report "Claude Code kept a built-in tool besides Skill")
  && (field "disableAllHooks" settings = `Bool true && field "disableSkillShellExecution" settings = `Bool true || Test.fail_report "hooks or skills' shell lines may run")
  && (field "skillOverrides" settings = `Null || Test.fail_report "a skill is off with no term asking")
  && (field "skillOverrides" off = `Assoc [ ("sql-review", `String "off"); ("probe", `String "off") ] || Test.fail_report "her skills are not off when her term turns them off")
  && (List.for_all (fun flag -> not (List.mem flag ours.argv)) [ "--safe-mode"; "--disable-slash-commands"; "--bare" ] || Test.fail_report "the live process still drops the person's setup")
  && (List.mem "--strict-mcp-config" ours.argv || Test.fail_report "the person's MCP servers are not kept out")
  && (not (List.mem "CLAUDE_CODE_DISABLE_CLAUDE_MDS=1" switched) || Test.fail_report "CLAUDE.md is switched off")
  && (List.for_all (fun switch -> List.mem switch switched) [ "CLAUDE_CODE_DISABLE_AUTO_MEMORY=1"; "CLAUDE_CODE_DISABLE_BUNDLED_SKILLS=1" ] || Test.fail_report "auto memory or the bundled skills are on")
  && List.for_all
       (fun flag -> List.mem flag (Claude.run claude ~development:(Pbt.development ()) ~folder:"/tmp/prompts" ~environment:[||] ~system:"s" (said "x")).argv || Test.fail_reportf "a one-shot run lost %s" flag)
       [ "--safe-mode"; "--disable-slash-commands" ]

(** What a turn told of the calls of the person's own servers, and what it asked them, oldest first. *)
let own_servers turn =
  let asked = ref [] and ended = ref [] in
  let heard = function
    | Streaming.Event.Own_server { server; tool; outcome } -> ended := (server, tool, Result.fold ~ok:(fun said -> `Ran said) ~error:(fun _ -> `Kept_back) outcome) :: !ended
    | _ -> ()
  in
  let servers answer =
    Runtimes.Own_server.Theirs
      {
        folder = Trusted;
        asked =
          (fun call ->
            asked := (call.server, call.tool, Option.value ~default:"" (Runtimes.Own_server.given call)) :: !asked;
            Lwt.map (fun () -> answer) (Lwt.pause ()));
      }
  in
  Lwt_main.run
    (Lwt.bind (turn (servers Declined) ~heard "look at note one") (fun one ->
         Lwt.bind (turn (servers Declined) ~heard "send it to Anna") (fun two ->
             Lwt.map (fun three -> List.iter (Result.iter_error (fun problem -> Test.fail_reportf "a turn failed: %s" (Runtimes.Problem.words problem))) [ one; two; three ])
               (turn (servers Allowed) ~heard "send it to Boris"))));
  (List.rev !asked = [ ("notes", "send", {|{"to":"Anna"}|}); ("notes", "send", {|{"to":"Boris"}|}) ]
  || Test.fail_reportf "asked about %s" (String.concat ", " (List.rev_map (fun (_, tool, given) -> tool ^ given) !asked)))
  && (List.rev !ended = [ ("notes", "look", `Ran "Done: look"); ("notes", "send", `Kept_back); ("notes", "send", `Ran "Done: send") ] || Test.fail_report "the calls' outcomes")

let claude_servers () =
  let process = Runtimes.Claude_live.opened (tape "claude-servers.jsonl") in
  own_servers (fun servers ~heard text -> Lwt.map (Result.map ignore) (Runtimes.Claude_live.turn ~servers process (said text) ~heard ~control:ignore))

let codex_servers () =
  let server = Lwt_main.run (Runtimes.Codex_server.opened (tape "codex-servers.jsonl")) in
  let thread = ref Runtimes.Codex_server.(Fresh Kept) in
  own_servers (fun servers ~heard text ->
      match server with
      | Error problem -> Lwt.return_error problem
      | Ok server ->
          Lwt.map
            (Result.map (fun (turned : Runtimes.Codex_server.turned) -> thread := Resumed turned.thread))
            (Runtimes.Codex_server.turn ~servers server settings ~thread:!thread ~operation:(Prompt { text; images = [] }) ~heard ~control:ignore))

let own_tools =
  let version = Gen.(triple (int_range 0 3) (int_range 0 200) (int_range 0 200)) in
  [
    Test.make ~name:"a runtime has its own tools from the version that closes the paths TeaIDE names, and not before" ~count:300
      ~print:(fun (one, two, three) -> Printf.sprintf "%d.%d.%d" one two three)
      version
      (fun ((one, two, three) as version) ->
        let fits runtime oldest = Option.is_some (Runtimes.Own_tools.recent runtime ~version:(Printf.sprintf "%d.%d.%d" one two three)) = (compare version oldest >= 0) in
        fits Claude_code (2, 1, 113) && fits Codex (0, 158, 0));
    Test.make ~name:"a shell's command line reads as the script it was given" ~count:300 ~print:Print.string
      Gen.(string_size ~gen:(oneof_list [ 'a'; ' '; '"'; '$'; '\\'; '\n'; '>' ]) (int_range 1 20))
      (fun script ->
        let quoted = "\"" ^ String.concat "" (List.map (function ('"' | '\\' | '$') as c -> Printf.sprintf "\\%c" c | c -> String.make 1 c) (List.of_seq (String.to_seq script))) ^ "\"" in
        Runtimes.Own_tools.script ("/bin/zsh -lc '" ^ script ^ "'") = script
        && Runtimes.Own_tools.script ("/bin/bash -lc " ^ quoted) = script
        && Runtimes.Own_tools.script "/bin/zsh -lc ls" = "ls"
        && Runtimes.Own_tools.script ("git " ^ script) = "git " ^ script);
    Test.make ~name:"a finished command of Claude Code's tells its exit code and output, and one that never ran tells nothing" ~count:300
      Gen.(pair (int_range 1 255) (string_size ~gen:printable (int_range 0 30)))
      (fun (code, output) ->
        let foreign json = Derived.Foreign.Foreign json in
        let call = Option.get (Runtimes.Own_tools.called "Bash" (Some (foreign (`Assoc [ ("command", `String "make") ])))) in
        let ended said detail =
          List.filter_map (function Streaming.Event.Own_tool step -> Some step | _ -> None) (Runtimes.Own_tools.ended ~key:"r" call ~seconds:1. ~said ~detail)
        in
        let ran code = [ Streaming.Event.Command_ran { key = "r"; line = "make"; why = None; code; seconds = 1.; output } ] in
        ended (Printf.sprintf "Exit code %d\n%s" code output) (Some (foreign (`String "Error"))) = ran code
        && ended output (Some (foreign (`Assoc [ ("stdout", `String output) ]))) = ran 0
        && ended "The person did not allow this" (Some (foreign (`String "Error: no"))) = []);
  ]

let own_tools_flags () =
  let hands = Claude.Its_own { secret = [ "/home/a/.ssh" ]; fixed = [ "/work/.vscode" ] } in
  let given = pairs (live ~hands opening).argv in
  let settings = Yojson.Basic.from_string (List.assoc "--settings" given) in
  let filesystem = field "filesystem" (field "sandbox" settings) in
  (field "denyRead" filesystem = `List [ `String "/home/a/.ssh" ] && field "denyWrite" filesystem = `List [ `String "/work/.vscode" ] || Test.fail_report "the closed paths are not closed")
  && (field "ask" (field "permissions" settings) = `List [ `String "Read(//home/a/.ssh)"; `String "Read(//home/a/.ssh/**)" ] || Test.fail_report "a read of a closed path is not asked about")
  && (List.mem "--permission-prompt-tool" (live ~hands opening).argv || Test.fail_report "nobody answers its questions")
  && (List.assoc "--tools" (pairs (live opening).argv) = "Skill" || Test.fail_report "a chat without them has more tools than Skill")

let folder_servers () =
  let argv servers = (live ~servers opening).argv in
  let settings servers = Option.fold ~none:`Null ~some:Yojson.Basic.from_string (List.assoc_opt "--settings" (pairs (argv servers))) in
  (field "disabledMcpjsonServers" (settings (Theirs_barring [ "db" ])) = `List [ `String "db" ] || Test.fail_report "an untrusted folder's server may start")
  && (field "ask" (field "permissions" (settings (Theirs_barring []))) = `List [ `String "mcp__*" ] || Test.fail_report "an untrusted folder's settings may allow a call")
  && (field "permissions" (settings Theirs) = `Assoc [ ("ask", `List []); ("defaultMode", `String "default") ] || Test.fail_report "the person's own rules do not hold, or their settings may let every call through")
  && ((not (List.mem "--strict-mcp-config" (argv Theirs))) && List.mem "--permission-prompt-tool" (argv Theirs) || Test.fail_report "their servers are off, or nobody answers for them")
  && (not (List.mem "--permission-prompt-tool" (argv Ours_only)) || Test.fail_report "a process with TeaIDE's server alone asks")

let idle_server_stops () =
  let started = ref 0 in
  let live = Runtimes.Live.create ~idle:0.2 in
  let wanted session = { Runtimes.Live.runtime = Claude_code; started_with = "claude"; session } in
  let start () =
    incr started;
    Lwt.return_ok (Runtimes.Live.Claude (Runtimes.Claude_live.opened (tape "claude-start.jsonl")), fun () -> Lwt.return_unit)
  in
  let turn text = function
    | Runtimes.Live.Codex _ -> Lwt.return_error (Runtimes.Problem.Told "not Claude")
    | Claude process ->
        Lwt.map
          (Result.map (fun (turned : Runtimes.Claude_live.turned) -> (turned, Option.get (Native_session.Id.of_string turned.session))))
          (Runtimes.Claude_live.turn process (said text) ~heard:ignore ~control:ignore)
  in
  let session = Native_session.Id.of_string "aaaaaaaa-2222-4333-8444-555555555555" in
  Lwt_main.run
    (Lwt.bind (Runtimes.Live.using live ~chat:"c1" (wanted None) ~start (turn "please use tool")) (fun first ->
         Lwt.bind (Runtimes.Live.using live ~chat:"c1" (wanted session) ~start (turn "and then?")) (fun second ->
             let between = Runtimes.Live.running live in
             Lwt.map
               (fun () ->
                 (Result.is_ok first && Result.is_ok second || Test.fail_report "a turn failed")
                 && (!started = 1 || Test.fail_reportf "the live process was started %d times for one chat" !started)
                 && (between = [ "c1" ] || Test.fail_report "the process was not live between turns")
                 && (Runtimes.Live.running live = [] || Test.fail_report "an idle process kept running"))
               (Lwt_unix.sleep 0.6))))

(** What happens to a chat's process in the idle property: a turn begins or ends, or time passes and the clock is read. *)
type moment = Begin | End | Wait of float

let idle_policy =
  Test.make ~name:"a chat's process stops exactly when it has been idle long enough, and never while a turn runs" ~count:(Pbt.count 500)
    Gen.(pair (float_range 0.5 5.) (list_size (int_range 0 40) (oneof_weighted [ (2, pure Begin); (2, pure End); (3, map (fun dt -> Wait dt) (float_range 0. 4.)) ])))
    (fun (idle, moments) ->
      let rec walk state ~now ~running ~since = function
        | [] -> true
        | Begin :: rest -> (
            match Runtimes.Live.Idle.step ~idle state Began with
            | state, Keep -> walk state ~now ~running:(running + 1) ~since:None rest
            | _, Stop -> Test.fail_report "stopped as a turn began")
        | End :: rest when running = 0 -> walk state ~now ~running ~since rest
        | End :: rest -> (
            match Runtimes.Live.Idle.step ~idle state (Ended now) with
            | state, Keep -> walk state ~now ~running:(running - 1) ~since:(match running with 1 -> Some now | _ -> since) rest
            | _, Stop -> Test.fail_report "stopped as a turn ended")
        | Wait dt :: rest -> (
            let now = now +. dt in
            let due = Option.fold ~none:`Busy ~some:(fun at -> match now -. at >= idle with true -> `Due | false -> `Early) since in
            match (Runtimes.Live.Idle.step ~idle state (Checked now), due) with
            | (_, Stop), `Due -> true
            | (state, Keep), (`Busy | `Early) -> walk state ~now ~running ~since rest
            | (_, Stop), `Busy -> Test.fail_reportf "stopped with %d turns running" running
            | (_, Stop), `Early -> Test.fail_report "stopped before it was idle long enough"
            | (_, Keep), `Due -> Test.fail_report "kept a process idle past its time")
      in
      walk (Runtimes.Live.Idle.started 0.) ~now:0. ~running:0 ~since:(Some 0.) moments)

let old_claude () =
  let known =
    [
      "-p"; "--setting-sources"; "--settings"; "--strict-mcp-config"; "--tools"; "--mcp-config"; "--allowedTools"; "--model"; "--fallback-model"; "--effort"; "--system-prompt-file";
      "--input-format"; "--replay-user-messages"; "--output-format"; "--include-partial-messages"; "--verbose"; "--session-id"; "--resume"; "--fork-session"; "--resume-session-at";
    ]
  in
  let id text = Option.get (Native_session.Id.of_string text) in
  List.for_all
    (fun session ->
      List.for_all
        (fun word -> (not (String.starts_with ~prefix:"--" word)) || List.mem word known || Test.fail_reportf "Claude Code 2.1.59 does not know %s and exits" word)
        (live session).argv)
    [
      opening;
      Resuming (id "aaaaaaaa-2222-4333-8444-555555555555");
      Forking { parent = id "aaaaaaaa-2222-4333-8444-555555555555"; at = "m"; session = id "bbbbbbbb-2222-4333-8444-555555555555" };
    ]

let last_words =
  Test.make ~name:"a runtime that ends before it answers is told by its exit code and the last lines it wrote on stderr" ~count:(Pbt.count 25)
    Gen.(triple (int_range 0 120) (list_size (int_range 0 14) (map (String.concat "") (list_size (int_range 1 30) (oneof_weighted [ (12, oneof_list [ "a"; "é"; "ж"; "語"; "👩‍💻"; "nothing to see " ]); (1, oneof_list [ "\xff"; "\xd0" ]); (1, pure (String.concat "" (List.init 130 (fun _ -> "ошибка")))) ])))) (oneof_list [ Native_session.Claude_code; Codex ]))
    (fun (code, lines, runtime) ->
      let wire =
        Runtimes.Wire.spawned ~name:"stub" "/bin/sh" ("-c" :: "code=$1; shift; for line in \"$@\"; do printf '%s\\n' \"$line\" >&2; done; exit $code" :: "stub" :: string_of_int code :: lines)
      in
      let ended =
        Lwt_main.run
          (match runtime with
          | Claude_code -> Lwt.map (Result.map ignore) (Runtimes.Claude_live.turn (Runtimes.Claude_live.opened wire) (said "hello") ~heard:ignore ~control:ignore)
          | Codex -> Lwt.map (Result.map ignore) (Runtimes.Codex_server.opened wire))
      in
      match ended with
      | Error (Ended { status = WEXITED exited; said }) ->
          (exited = code || Test.fail_reportf "exit code %d was told as %d" code exited)
          && (List.for_all String.is_valid_utf_8 said || Test.fail_report "what it said is not text")
          && (List.equal (fun told line -> String.length told <= 1200 && String.starts_with ~prefix:(String.sub told 0 (min 390 (String.length told))) (Utf8.of_raw line)) said (List.drop (max 0 (List.length lines - 8)) lines) || Test.fail_reportf "it was told to have said %S" (String.concat "\n" said))
      | Error problem -> Test.fail_reportf "told as %S" (Runtimes.Problem.words problem)
      | Ok () -> Test.fail_report "it answered")

let author = Chat.Author.person ~key:"01JD000000000000000000000A:p1" ~name:"Ada" ~colour:"purple"

(** One step of a chat in the bookkeeping property. *)
type step = Asked | Answered_natively of Native_session.runtime | Answered_hosted | Fork_at of int

let bookkeeping =
  Test.make ~name:"a chat's runtime session survives a restart of the core, and a fork never takes its parent's session" ~count:(Pbt.count 200)
    Gen.(
      list_size (int_range 1 25)
        (oneof_weighted
           [ (3, pure Asked); (3, map (fun runtime -> Answered_natively runtime) (oneof_list [ Native_session.Claude_code; Codex ])); (1, pure Answered_hosted); (1, map (fun n -> Fork_at n) (int_range 0 30)) ]))
    (fun steps ->
      let home = Pbt.temp_dir "teaide-pbt-native" in
      let opened () = match Chat.Store.open_ ~home with Ok store -> store | Error _ -> Test.fail_report "the store did not open" in
      let store = opened () in
      let counter = ref 0 in
      let mint () =
        incr counter;
        (Chat.Ulid.make ~time:(1_700_000_000_000 + !counter) ~entropy:(Printf.sprintf "%010d" !counter), Chat.Stamp.next (Chat.Store.stamp store) ~now:(1_700_000_000_000 + !counter))
      in
      let chat = fst (mint ()) in
      let event change =
        let id, stamp = mint () in
        ({ id; conversation = chat; stamp; author; change } : Chat.Event.t)
      in
      let record events = match Chat.Store.record store events with Ok () -> () | Error _ -> Test.fail_report "the store did not write" in
      let found id = Chat.Ledger.conversation (Chat.Store.ledger store) id in
      let forks =
        List.fold_left
          (fun forks step ->
            match step with
            | Asked ->
                record [ event (Turn { turn = Said { text = "q"; context = [] }; quoted = None }) ];
                forks
            | Answered_hosted ->
                record [ event (Turn { turn = Answered { reply_to = chat; text = "a"; sources = []; tokens = 1 }; quoted = None }) ];
                forks
            | Answered_natively runtime ->
                let reply = event (Turn { turn = Answered { reply_to = chat; text = "a"; sources = []; tokens = 1 }; quoted = None }) in
                let session =
                  Option.value ~default:(Native_session.Id.fresh ())
                    (Option.bind (found chat) (fun (conversation : Chat.Conversation.t) ->
                         match Native_session.towards runtime conversation.native with Continuing place -> Some place.session | Opening | Branching _ -> None))
                in
                record [ reply; event (Bound (Answered_in { place = { runtime; session; mark = string_of_int !counter }; reply = reply.id })) ];
                forks
            | Fork_at n -> (
                match found chat with
                | Some ({ turns = _ :: _ as turns; _ } as source) -> (
                    match Chat.Fork.events ~source ~through:(List.nth turns (n mod List.length turns)).id ~author mint with
                    | Ok (id, events) ->
                        record events;
                        (id, source) :: forks
                    | Error _ -> Test.fail_report "a fork at a turn of the chat was refused")
                | Some _ | None -> forks))
          [] (Asked :: steps)
      in
      let before = List.map (fun id -> (id, Option.map (fun (c : Chat.Conversation.t) -> c.native) (found id))) (chat :: List.map fst forks) in
      let reopened = opened () in
      let after id = Option.map (fun (c : Chat.Conversation.t) -> c.native) (Chat.Ledger.conversation (Chat.Store.ledger reopened) id) in
      List.for_all (fun (id, native) -> after id = native || Test.fail_report "a chat's session changed across the restart") before
      && List.for_all
           (fun (id, (source : Chat.Conversation.t)) ->
             match after id with
             | Some (Branching parent) ->
                 (List.exists (fun (_, place) -> place = parent) source.answered_in || Test.fail_report "a fork forks a session its source never had")
                 && (not (Native_session.Id.equal (Native_session.fresh_fork ~parent) parent.session) || Test.fail_report "a fork's new id is its parent's")
                 && (Result.is_error (Native_session.forked ~parent parent.session) || Test.fail_report "a fork may take its parent's id")
             | Some (Continuing _) -> Test.fail_report "a fork resumes its parent's session"
             | Some Opening -> true
             | None -> Test.fail_report "a fork is gone after the restart")
           forks)

let foreign text = Derived.Foreign.of_json (Yojson.Basic.from_string text)

let claude_offers () =
  let wire =
    Runtimes.Wire.taped
      [
        To (foreign {|{"type":"control_request","request":{"subtype":"initialize"}}|});
        From (foreign {|{"type":"system","subtype":"hook_started"}|});
        From
          (foreign
             {|{"type":"control_response","response":{"subtype":"success","request_id":"models","response":{"commands":[],"models":[
                {"value":"default","resolvedModel":"claude-opus-9-1","displayName":"Default (recommended)","description":"d","supportsEffort":true},
                {"value":"sonnet","resolvedModel":"claude-sonnet-9","displayName":"Sonnet 9"},
                {"value":"opus","resolvedModel":"claude-opus-9-1","displayName":"Opus 9.1"},
                {"value":"haiku","displayName":"Haiku"},
                {"value":"claude-opus-8","resolvedModel":"claude-opus-8","displayName":"Opus 8","overflow":true}]}}}|});
      ]
  in
  Lwt_main.run (Runtimes.Offered.claude wire)
  = Ok
      Runtimes.Offered.
        [
          { model = "claude-opus-9-1"; name = "Opus 9.1"; age = Current };
          { model = "claude-sonnet-9"; name = "Sonnet 9"; age = Current };
          { model = "haiku"; name = "Haiku"; age = Current };
          { model = "claude-opus-8"; name = "Opus 8"; age = Older };
        ]

let claude_waits () =
  let wire =
    Runtimes.Wire.taped
      [
        To (foreign {|{"type":"user"}|});
        From (foreign {|{"type":"user","isReplay":true,"session_id":"s1","uuid":"u1"}|});
        From (foreign {|{"type":"control_request","request_id":"new-1","request":{"subtype":"a_kind_of_tomorrow","choices":[1]}}|});
        To (foreign {|{"type":"control_response","response":{"subtype":"error","request_id":"new-1"}}|});
        From (foreign {|{"type":"assistant","uuid":"m1","session_id":"s1","message":{"model":"m","content":[{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"gh pr view 7","description":"Read the request"}}]}}|});
        From (foreign {|{"type":"user","session_id":"s1","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"open"}]},"tool_use_result":{"stdout":"open"}}|});
        From (foreign {|{"type":"assistant","uuid":"m2","session_id":"s1","message":{"model":"m","content":[{"type":"text","text":"It is open."}]}}|});
        From (foreign {|{"type":"result","subtype":"success","is_error":false,"session_id":"s1","total_cost_usd":0,"result":"It is open.","usage":{"input_tokens":1,"output_tokens":1}}|});
      ]
  in
  let activity = ref [] in
  let heard = function Streaming.Event.Native_activity state -> activity := state :: !activity | _ -> () in
  match Lwt_main.run (Lwt_unix.with_timeout 5. (fun () -> Runtimes.Claude_live.turn (Runtimes.Claude_live.opened wire) (said "go") ~heard ~control:ignore)) with
  | exception Lwt_unix.Timeout -> Test.fail_report "Claude Code still waits for an answer"
  | Error report -> Test.fail_reportf "the turn failed: %s" (Runtimes.Problem.words report)
  | Ok turned ->
      (Streaming.Reply.text turned.reply = "It is open." || Test.fail_reportf "the reply %S" (Streaming.Reply.text turned.reply))
      && (List.rev !activity = [ [ Running_command { key = "t1"; line = "gh pr view 7"; why = Some "Read the request"; runtime = None } ]; [] ] || Test.fail_report "the command was not heard while it ran")

let codex_offers () =
  let wire =
    Runtimes.Wire.taped
      [
        To (foreign {|{"method":"initialize","id":1}|});
        From (foreign {|{"id":1,"result":{}}|});
        To (foreign {|{"method":"initialized"}|});
        To (foreign {|{"method":"model/list","id":2}|});
        From
          (foreign
             {|{"id":2,"result":{"data":[{"id":"a","model":"gpt-9-sol","displayName":"GPT-9 Sol","hidden":false,"isDefault":false},
                {"id":"h","model":"gpt-secret","displayName":"Secret","hidden":true}],"nextCursor":"more"}}|});
        To (foreign {|{"method":"model/list","id":3,"params":{"cursor":"more"}}|});
        From (foreign {|{"id":3,"result":{"data":[{"id":"b","model":"gpt-9-astra","isDefault":true}],"nextCursor":null}}|});
      ]
  in
  Lwt_main.run
    (Lwt.bind (Runtimes.Codex_server.opened wire) (function
      | Error problem -> Lwt.return_error problem
      | Ok server -> Runtimes.Codex_server.models server))
  = Ok Runtimes.Offered.[ { model = "gpt-9-astra"; name = "gpt-9-astra"; age = Current }; { model = "gpt-9-sol"; name = "GPT-9 Sol"; age = Current } ]

let each_model_once =
  let offer =
    Gen.map3
      (fun model name age -> { Runtimes.Offered.model; name; age })
      (Gen.oneof_list [ "a"; "b"; "c"; "d" ])
      (Gen.string_size ~gen:Gen.printable (Gen.int_range 1 4))
      (Gen.oneof_list Runtimes.Offered.[ Current; Older ])
  in
  Test.make ~name:"a program's models: each once, in the order they first came, none lost, by the last name given" ~count:(Pbt.count 300) (Gen.list offer)
    (fun listed ->
      let models = List.map (fun (offer : Runtimes.Offered.t) -> offer.model) in
      let kept = Runtimes.Offered.distinct listed in
      models kept = List.rev (List.fold_left (fun seen model -> if List.mem model seen then seen else model :: seen) [] (models listed))
      && List.for_all
           (fun (offer : Runtimes.Offered.t) ->
             Some offer.name
             = List.find_map (fun (one : Runtimes.Offered.t) -> if one.model = offer.model then Some one.name else None) (List.rev listed))
           kept)

let () =
  Pbt.run
   ([
      once "Claude Code is asked for its models without a message to any: its default first, each by its name" claude_offers;
      once "Claude Code gets an answer to a request TeaIDE does not know, and a command is heard while it runs" claude_waits;
      once "Codex is asked for its models page by page: its default first, hidden ones left out" codex_offers;
      each_model_once;
      once "Codex tape: start a kept thread with the person's MCP servers off, a second turn on it without resuming, each turn's own usage" codex_start;
      once "Codex tape: resume on a new server, steer the running turn, fork through the first turn" codex_resume;
      once "Codex tape: its own shell, images, apps and plugins off, TeaIDE's MCP tool runs under approval policy never" codex_tools;
      once "Claude Code tape: a new session, an MCP call, a second turn in the same process, cost per turn" claude_start;
      once "Claude Code tape: resume, a queued message to stdin answered within the same TeaIDE turn" claude_resume;
      once "Claude Code tape: a fork at a message is a new session" claude_fork;
      once "Claude Code's live flags are the ones the installed CLI accepted on tape" flags_as_recorded;
      once "Claude Code tape: the live process loads the person's CLAUDE.md and skills, a skill loads by Skill, no hook or MCP server of theirs" claude_own_setup;
      once "Claude Code tape: a call of the person's own server that only reads runs unasked, any other waits for their answer, and each is told" claude_servers;
      once "Codex tape: the same, asked by Codex itself" codex_servers;
      once "Claude Code starts a folder's own servers and heeds its rules only once the folder is trusted" folder_servers;
      once "a chat's live process is reused between turns and stops once idle" idle_server_stops;
      once "Claude Code's live process starts with nothing Claude Code 2.1.59 does not know" old_claude;
      once "a chat with Claude Code's own tools closes the paths TeaIDE names to its shell, and asks before it reads them" own_tools_flags;
      last_words;
      idle_policy;
      bookkeeping;
    ]
    @ own_tools)
