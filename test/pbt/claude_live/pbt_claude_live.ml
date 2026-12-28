(* A chat's turn on a live Claude Code, whatever it does: says things, runs commands, asks what TeaIDE knows and what it
   does not, writes what is no JSON, dies, or is stopped by the person at any moment. The turn always ends as it should,
   every question is answered once, what is shown as running is what runs, in the order it began, and a stopped process is gone. *)
open QCheck2

(** What the person answers to a question, when they do. *)
type person = Allows | Declines | Breaks [@@deriving show { with_path = false }]

(** What Claude Code asks: a call of a server of the person's, a tool the chat has not, a kind TeaIDE does not know. *)
type question = Their_server of person | Other_tool | Unknown_kind [@@deriving show { with_path = false }]

(** Several commands run at once, and end in the order of these numbers. *)
type step = Says | Runs of int list | Asks of question | Writes_garbage | Tells_news [@@deriving show { with_path = false }]

(** How the turn ends; a stop comes some milliseconds after its start. *)
type ending = Finishes | Dies | Stopped of int [@@deriving show { with_path = false }]

(** What Claude Code asks while no turn runs. *)
type between = Quiet | Asks_idle of question [@@deriving show { with_path = false }]

(** What the person sends: a long message fills the pipe before Claude Code, busy at first, reads it. *)
type message = Short | Long [@@deriving show { with_path = false }]

type turn = { message : message; steps : step list; ending : ending; between : between } [@@deriving show { with_path = false }]

let () =
  let question = Gen.(oneof [ map (fun person -> Their_server person) (oneof_list [ Allows; Declines; Breaks ]); pure Other_tool; pure Unknown_kind ]) in
  let step = Gen.(oneof [ pure Says; map (fun ends -> Runs ends) (list_size (int_range 1 4) nat_small); map (fun question -> Asks question) question; pure Writes_garbage; pure Tells_news ]) in
  let turn =
    Gen.map4
      (fun message steps ending between -> { message; steps; ending; between })
      (Gen.oneof_weighted [ (3, Gen.pure Short); (1, Gen.pure Long) ])
      Gen.(list_size (int_range 0 8) step)
      Gen.(oneof_weighted [ (4, pure Finishes); (1, pure Dies); (2, map (fun after -> Stopped after) (int_range 0 120)) ])
      Gen.(oneof_weighted [ (2, pure Quiet); (1, map (fun question -> Asks_idle question) question) ])
  in
  let script log turns =
    let count = ref 0 and shown = ref [] in
    let next () =
      incr count;
      !count
    in
    let line = Printf.sprintf "say '%s'\n" in
    let person = function Allows -> "allow" | Declines -> "decline" | Breaks -> "break" in
    let ask question =
      let id = next () in
      let request =
        match question with
        | Their_server answer -> Printf.sprintf {|{"subtype":"can_use_tool","tool_name":"mcp__notes__%s","tool_use_id":"q%d","input":{"a":1}}|} (person answer) id
        | Other_tool -> Printf.sprintf {|{"subtype":"can_use_tool","tool_name":"Teleport","tool_use_id":"q%d","input":{}}|} id
        | Unknown_kind -> {|{"subtype":"a_kind_of_tomorrow","choices":[1]}|}
      in
      line (Printf.sprintf {|{"type":"control_request","request_id":"ask-%d","request":%s}|} id request) ^ Printf.sprintf "answered ask-%d\n" id
    in
    let act = function
      | Says -> line (Printf.sprintf {|{"type":"assistant","uuid":"m%d","session_id":"s","message":{"model":"m","content":[{"type":"text","text":"So."}]}}|} (next ()))
      | Runs ends ->
          let show running = shown := List.map (Printf.sprintf "t%d") running :: !shown in
          let begun, running =
            List.fold_left
              (fun (said, running) rank ->
                let id = next () in
                show (List.map fst running @ [ id ]);
                ( said
                  ^ line (Printf.sprintf {|{"type":"assistant","uuid":"m%d","session_id":"s","message":{"model":"m","content":[{"type":"tool_use","id":"t%d","name":"Bash","input":{"command":"make"}}]}}|} id id),
                  running @ [ (id, rank) ] ))
              ("", []) ends
          in
          let ended, _ =
            List.fold_left
              (fun (said, running) (id, _) ->
                let running = List.filter (fun other -> other <> id) running in
                show running;
                (said ^ line (Printf.sprintf {|{"type":"user","session_id":"s","message":{"content":[{"type":"tool_result","tool_use_id":"t%d","content":"ok"}]},"tool_use_result":{"stdout":"ok"}}|} id), running))
              ("", List.map fst running)
              (List.stable_sort (fun (_, one) (_, other) -> Int.compare one other) running)
          in
          begun ^ ended
      | Asks question -> ask question
      | Writes_garbage -> "say 'Warning: {not json'\nsay '[1,2'\nsay ''\nsay 'null'\n"
      | Tells_news -> line {|{"type":"news_of_tomorrow","session_id":"s","request_id":7}|}
    in
    let one { message; steps; ending; between } =
      (match message with Short -> "" | Long -> "sleep 0.15\n") ^ "asked\n" ^ line {|{"type":"user","isReplay":true,"session_id":"s","uuid":"u"}|}
      ^ String.concat "" (List.map act steps)
      ^ (match ending with
        | Finishes -> line {|{"type":"result","subtype":"success","is_error":false,"session_id":"s","total_cost_usd":0,"result":"Done.","usage":{"input_tokens":1,"output_tokens":1}}|}
        | Dies -> "exit 3\n"
        | Stopped _ -> "while next; do :; done\nexit 0\n")
      ^ match between with Quiet -> "" | Asks_idle question -> ask question
    in
    let acted = String.concat "" (List.map one turns) in
    ( Printf.sprintf
      {|said=0
say() { printf '%%s\n' "$1"; }
next() {
  IFS= read -r given || exit 0
  case "$given" in
  *mcp_status*) id=${given#*\"request_id\":\"}; say '{"type":"control_response","response":{"subtype":"success","request_id":"'"${id%%%%\"*}"'","response":{"mcpServers":[]}}}' ;;
  *control_response*) printf '%%s\n' "$given" >> '%s' ;;
  *) said=$((said + 1)) ;;
  esac
}
asked() { while [ "$said" -eq 0 ]; do next; done; said=$((said - 1)); }
answered() { while ! grep -q "\"$1\"" '%s' 2>/dev/null; do next; done; }
echo $$ > '%s.pid'
%s|}
      log log log
      (acted ^ "while next; do :; done\n"),
      List.rev !shown )
  in
  Pbt.run
    [
      Test.make ~name:"a turn always ends, every question is answered once, and a stop leaves nothing behind" ~count:(Pbt.count 60) ~print:Print.(list show_turn)
        Gen.(list_size (int_range 1 3) turn)
        (fun turns ->
          let log = Filename.concat (Filename.temp_dir "teaide-pbt-claude-" "") "answers" in
          let script, shown = script log turns in
          let wire = Runtimes.Wire.spawned ~name:"claude" "/bin/sh" [ "-c"; script ] in
          let claude = Runtimes.Claude_live.opened wire in
          let activity = ref [] in
          let heard = function Streaming.Event.Native_activity now -> activity := now :: !activity | _ -> () in
          let asked (call : Runtimes.Own_server.t) =
            match call.tool with "allow" -> Lwt.return Runtimes.Own_server.Allowed | "decline" -> Lwt.return Runtimes.Own_server.Declined | _ -> Lwt.fail_with "the page went away"
          in
          let took { message; ending; _ } =
            let text = match message with Short -> "go" | Long -> String.make 100_000 'a' in
            let work =
              Runtimes.Claude_live.turn ~servers:(Theirs { folder = Trusted; asked }) claude [ { Llm.role = User; parts = [ Text text ] } ] ~heard ~control:ignore
            in
            let stopping = match ending with Stopped after -> Lwt.bind (Duration.sleep (Duration.of_ms after)) (fun () -> Lwt.cancel work; Lwt.return_unit) | Finishes | Dies -> Lwt.return_unit in
            let settled = Lwt.catch (fun () -> Lwt.map (Result.fold ~ok:(fun _ -> `Finished) ~error:(fun _ -> `Failed)) work) (function Lwt.Canceled -> Lwt.return `Stopped | problem -> Lwt.fail problem) in
            Lwt.bind (Duration.timeout (Duration.of_seconds 8.) ~late:`Hangs settled) (fun outcome -> Lwt.map (fun () -> outcome) (Lwt.protected stopping))
          in
          let expected = function Finishes -> `Finished | Dies -> `Failed | Stopped _ -> `Stopped in
          let rec through = function
            | [] -> Lwt.return `Alive
            | turn :: rest ->
                Lwt.bind (took turn) (fun outcome ->
                    if outcome <> expected turn.ending then Test.fail_reportf "a turn that %s" (match outcome with `Hangs -> "never ended" | `Finished -> "finished" | `Failed -> "failed" | `Stopped -> "stopped")
                    else match turn.ending with Finishes -> through rest | Dies | Stopped _ -> Lwt.return `Over)
          in
          let rec gone tries =
            match Unix.kill (int_of_string (String.trim (In_channel.with_open_bin (log ^ ".pid") In_channel.input_all))) 0 with
            | exception (Unix.Unix_error _ | Sys_error _) -> Lwt.return_true
            | () -> if tries = 0 then Lwt.return_false else Lwt.bind (Duration.sleep (Duration.of_ms 50)) (fun () -> gone (tries - 1))
          in
          let left, state =
            Lwt_main.run
              (Lwt.bind (through turns) (fun state ->
                   Lwt.bind (match state with `Over -> gone 60 | `Alive -> Lwt.return_true) (fun left -> Lwt.map (fun () -> (left, state)) (Runtimes.Claude_live.closed claude))))
          in
          let answers = match In_channel.with_open_bin log In_channel.input_lines with lines -> lines | exception Sys_error _ -> [] in
          let heard = List.rev_map (List.filter_map (function Streaming.Event.Running_command { key; _ } -> Some key | Calling_integration _ | Searching_web -> None)) !activity in
          let right = match state with `Alive -> heard = shown | `Over -> List.equal (List.equal String.equal) heard (List.take (List.length heard) shown) in
          (left || Test.fail_report "the process outlives its stop")
          && (right || Test.fail_reportf "shown as running %s, ran %s" (Print.(list (list string)) heard) (Print.(list (list string)) shown))
          && (List.length (List.sort_uniq String.compare answers) = List.length answers || Test.fail_report "a question was answered twice"));
    ]
