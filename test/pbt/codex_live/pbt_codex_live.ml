(* A chat's turns on a live Codex app server, whatever it does: runs commands, asks what TeaIDE knows and what it does
   not, in a turn or between turns, writes what is no JSON, dies, or is stopped by the person at any moment. The turn
   always ends as it should, every question is answered once, and no stopped turn works on unseen. *)
open QCheck2

(** What the person answers to a question, when they do. *)
type person = Allows | Declines | Breaks [@@deriving show { with_path = false }]

(** What Codex asks: a call of a server of the person's, a command it wants out of its sandbox, a kind TeaIDE does not know. *)
type question = Their_server of person | Command | Unknown_kind [@@deriving show { with_path = false }]

type step = Runs | Asks of question | Writes_garbage | Tells_news [@@deriving show { with_path = false }]

(** How the turn ends; a stop comes some milliseconds after its start, maybe before Codex named the turn. *)
type ending = Completes | Dies | Stopped of int [@@deriving show { with_path = false }]

(** What Codex asks while no turn runs. *)
type between = Quiet | Asks_idle of question [@@deriving show { with_path = false }]

type turn = { steps : step list; ending : ending; between : between } [@@deriving show { with_path = false }]

let () =
  let question = Gen.(oneof [ map (fun person -> Their_server person) (oneof_list [ Allows; Declines; Breaks ]); pure Command; pure Unknown_kind ]) in
  let step = Gen.(oneof [ pure Runs; map (fun question -> Asks question) question; pure Writes_garbage; pure Tells_news ]) in
  let turn =
    Gen.map3
      (fun steps ending between -> { steps; ending; between })
      Gen.(list_size (int_range 0 8) step)
      Gen.(oneof_weighted [ (4, pure Completes); (1, pure Dies); (2, map (fun after -> Stopped after) (int_range 0 120)) ])
      Gen.(oneof_weighted [ (2, pure Quiet); (1, map (fun question -> Asks_idle question) question) ])
  in
  let script folder turns =
    let count = ref 100 in
    let next () =
      incr count;
      !count
    in
    let line = Printf.sprintf "say '%s'\n" in
    let ask at question =
      let id = next () in
      let method_, params =
        match question with
        | Their_server person ->
            ( "mcpServer/elicitation/request",
              Printf.sprintf {|{"threadId":"T","turnId":"U%d","serverName":"notes","mode":"form","_meta":{"codex_approval_kind":"mcp_tool_call","tool_name":"%s","tool_params":{}},"message":"?","requestedSchema":{}}|} at
                (match person with Allows -> "allow" | Declines -> "decline" | Breaks -> "break") )
        | Command -> ("item/commandExecution/requestApproval", Printf.sprintf {|{"threadId":"T","turnId":"U%d","itemId":"i","command":"make","reason":"why"}|} at)
        | Unknown_kind -> ("a/kind/of/tomorrow", "{}")
      in
      line (Printf.sprintf {|{"method":"%s","id":%d,"params":%s}|} method_ id params) ^ Printf.sprintf "answered %d\n" id
    in
    let act at = function
      | Runs ->
          let id = next () in
          let item rest = Printf.sprintf {|{"threadId":"T","turnId":"U%d","item":{"type":"commandExecution","id":"i%d","command":"make"%s}}|} at id rest in
          line (Printf.sprintf {|{"method":"item/started","params":%s}|} (item "")) ^ line (Printf.sprintf {|{"method":"item/completed","params":%s}|} (item {|,"exitCode":0,"durationMs":3,"aggregatedOutput":"ok"|}))
      | Asks question -> ask at question
      | Writes_garbage -> "say 'Warning: {not json'\nsay '[1,2'\nsay ''\nsay 'null'\n"
      | Tells_news -> line {|{"method":"news/of/tomorrow","params":{"threadId":"T"}}|}
    in
    let one at { steps; ending; between } =
      Printf.sprintf "asked %d %s\n" at (match ending with Stopped _ -> "0.06" | Completes | Dies -> "0")
      ^ String.concat "" (List.map (act at) steps)
      ^ (match ending with
        | Completes -> line (Printf.sprintf {|{"method":"turn/completed","params":{"threadId":"T","turn":{"id":"U%d","status":"completed"}}}|} at)
        | Dies -> "exit 3\n"
        | Stopped _ -> "while next; do :; done\n")
      ^ match between with Quiet -> "" | Asks_idle question -> ask at question
    in
    Printf.sprintf
      {|cd '%s'
begun=0
say() { printf '%%s\n' "$1"; }
reply() { id=${given#*\"id\":}; id=${id%%%%[,\}]*}; say '{"id":'"$id"',"result":'"$1"'}'; }
next() {
  IFS= read -r given || exit 0
  case "$given" in
  *'"method":"initialized"'*) ;;
  *'"method":"thread/start"'*) reply '{"thread":{"id":"T"}}' ;;
  *'"method":"turn/start"'*) begun=$((begun + 1)); turn=$given; echo begun >> begun ;;
  *'"method":"turn/interrupt"'*) echo stopped >> stopped; reply '{}' ;;
  *'"method":'*) reply '{}' ;;
  *) printf '%%s\n' "$given" >> answers ;;
  esac
}
asked() { while [ "$begun" -eq 0 ]; do next; done; begun=$((begun - 1)); sleep "$2"; given=$turn; reply '{"turn":{"id":"U'"$1"'"}}'; say '{"method":"turn/started","params":{"threadId":"T","turn":{"id":"U'"$1"'"}}}'; }
answered() { while ! grep -q "\"id\":$1[,}]" answers 2>/dev/null; do next; done; }
%swhile next; do :; done
|}
      folder
      (String.concat "" (List.mapi one turns))
  in
  Pbt.run
    [
      Test.make ~name:"a turn always ends, every question is answered once, and a stop reaches Codex" ~count:(Pbt.count 60) ~print:Print.(list show_turn)
        Gen.(list_size (int_range 1 3) turn)
        (fun turns ->
          let folder = Filename.temp_dir "teaide-pbt-codex-" "" in
          let lines name = match In_channel.with_open_bin (Filename.concat folder name) In_channel.input_lines with lines -> lines | exception Sys_error _ -> [] in
          let wire = Runtimes.Wire.spawned ~name:"codex" "/bin/sh" [ "-c"; script folder turns ] in
          let activity = ref None in
          let heard = function Streaming.Event.Native_activity now -> activity := now | _ -> () in
          let asked (call : Runtimes.Own_server.t) =
            match call.tool with "allow" -> Lwt.return Runtimes.Own_server.Allowed | "decline" -> Lwt.return Runtimes.Own_server.Declined | _ -> Lwt.fail_with "the page went away"
          in
          let settings = { Runtimes.Codex_server.cwd = folder; model = None; effort = "low"; tools = None } in
          let took codex thread { ending; _ } =
            let work = Runtimes.Codex_server.turn ~servers:(Theirs { folder = Trusted; asked }) codex settings ~thread ~operation:(Prompt { text = "go"; images = [] }) ~heard ~control:ignore in
            let stopping = match ending with Stopped after -> Lwt.bind (Duration.sleep (Duration.of_ms after)) (fun () -> Lwt.cancel work; Lwt.return_unit) | Completes | Dies -> Lwt.return_unit in
            let settled = Lwt.catch (fun () -> Lwt.map (Result.fold ~ok:(fun _ -> `Finished) ~error:(fun _ -> `Failed)) work) (function Lwt.Canceled -> Lwt.return `Stopped | problem -> Lwt.fail problem) in
            Lwt.bind (Duration.timeout (Duration.of_seconds 8.) ~late:`Hangs settled) (fun outcome -> Lwt.map (fun () -> outcome) (Lwt.protected stopping))
          in
          let expected = function Completes -> `Finished | Dies -> `Failed | Stopped _ -> `Stopped in
          let rec unseen completed tries =
            if List.length (lines "begun") - completed = List.length (lines "stopped") then Lwt.return_unit
            else if tries = 0 then Test.fail_report "a stopped turn works on unseen"
            else Lwt.bind (Duration.sleep (Duration.of_ms 50)) (fun () -> unseen completed (tries - 1))
          in
          let rec through codex completed thread = function
            | [] -> Lwt.return_unit
            | turn :: rest ->
                Lwt.bind (took codex thread turn) (fun outcome ->
                    if outcome <> expected turn.ending then Test.fail_reportf "a turn that %s" (match outcome with `Hangs -> "never ended" | `Finished -> "finished" | `Failed -> "failed" | `Stopped -> "stopped")
                    else
                      match turn.ending with
                      | Completes -> if !activity <> None then Test.fail_report "a command stays shown as running" else through codex (completed + 1) (Runtimes.Codex_server.Resumed "T") rest
                      | Dies -> Lwt.return_unit
                      | Stopped _ -> Lwt.bind (Duration.sleep (Duration.of_ms 100)) (fun () -> unseen completed 60))
          in
          Lwt_main.run
            (Lwt.bind (Runtimes.Codex_server.opened wire) (function
              | Error problem -> Test.fail_reportf "it did not open: %s" (Runtimes.Problem.words problem)
              | Ok codex -> Lwt.bind (through codex 0 (Fresh Kept) turns) (fun () -> Runtimes.Codex_server.closed codex)));
          let answers = lines "answers" in
          List.length (List.sort_uniq String.compare answers) = List.length answers || Test.fail_report "a question was answered twice");
    ]
