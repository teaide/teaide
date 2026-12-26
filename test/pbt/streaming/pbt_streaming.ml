open QCheck2

(** A reply to put on the wire: the pieces of thinking and of text as they stream, the tokens the provider reports, and
    events of kinds no parser knows, each with where in the stream it goes. *)
type reply = { thinking : string list; text : string list; usage : Llm.usage; unknown : (int * Yojson.Safe.t) list }

(** How the Messages API ends its lines. *)
type ending = Lf | Crlf

let cut bytes cuts =
  let at = List.sort_uniq compare (List.map (fun cut -> cut mod (String.length bytes + 1)) cuts) in
  let bounds = (0 :: at) @ [ String.length bytes ] in
  List.filter_map
    (fun (from, upto) -> match upto > from with true -> Some (String.sub bytes from (upto - from)) | false -> None)
    (List.combine (List.filteri (fun index _ -> index < List.length bounds - 1) bounds) (List.tl bounds))

let parsed parse chunks =
  let lines, rest =
    List.fold_left
      (fun (lines, pending) chunk ->
        let whole, pending = Streaming.Lines.fed pending chunk in
        (lines @ whole, pending))
      ([], Streaming.Lines.empty) chunks
  in
  List.concat_map parse (lines @ Option.to_list (Streaming.Lines.rest rest))

let joined pick events = String.concat "" (List.filter_map pick events)
let thought = function Streaming.Event.Thinking piece -> Some piece | _ -> None
let written = function Streaming.Event.Text piece -> Some piece | _ -> None
let assembled events = List.fold_left Streaming.Reply.heard Streaming.Reply.empty events

let usage_json (usage : Llm.usage) =
  `Assoc
    [
      ("input_tokens", `Int usage.input);
      ("cache_creation_input_tokens", `Int usage.written);
      ("cache_read_input_tokens", `Int usage.cached);
      ("output_tokens", `Int usage.output);
    ]

let api_events reply =
  let delta kind key piece index = `Assoc [ ("type", `String "content_block_delta"); ("index", `Int index); ("delta", `Assoc [ ("type", `String kind); (key, `String piece) ]) ] in
  let block index kind = `Assoc [ ("type", `String "content_block_start"); ("index", `Int index); ("content_block", `Assoc [ ("type", `String kind); (kind, `String "") ]) ] in
  let stop index = `Assoc [ ("type", `String "content_block_stop"); ("index", `Int index) ] in
  let known =
    [ `Assoc [ ("type", `String "message_start"); ("message", `Assoc [ ("id", `String "msg_1"); ("usage", usage_json { reply.usage with output = 1 }) ]) ]; block 0 "thinking" ]
    @ List.map (fun piece -> delta "thinking_delta" "thinking" piece 0) reply.thinking
    @ [ delta "signature_delta" "signature" "c2lnbmVk" 0; stop 0; block 1 "text" ]
    @ List.map (fun piece -> delta "text_delta" "text" piece 1) reply.text
    @ [
        stop 1;
        `Assoc [ ("type", `String "message_delta"); ("delta", `Assoc [ ("stop_reason", `String "end_turn") ]); ("usage", usage_json reply.usage) ];
        `Assoc [ ("type", `String "message_stop") ];
      ]
  in
  List.fold_left
    (fun events (at, json) ->
      let at = at mod (List.length events + 1) in
      List.filteri (fun index _ -> index < at) events @ [ `Assoc [ ("type", `String "unknown_event"); ("value", json) ] ] @ List.filteri (fun index _ -> index >= at) events)
    known reply.unknown

let claude_p reply =
  let line json = Yojson.Safe.to_string json ^ "\n" in
  String.concat ""
    (line (`Assoc [ ("type", `String "system"); ("subtype", `String "init"); ("session_id", `String "s") ])
     :: List.map
          (fun event ->
            match event with
            | `Assoc (("type", `String "unknown_event") :: _) -> line event
            | event -> line (`Assoc [ ("type", `String "stream_event"); ("event", event); ("session_id", `String "s"); ("parent_tool_use_id", `Null) ]))
          (api_events reply)
    @ [
        line
          (`Assoc
            [
              ("type", `String "result");
              ("subtype", `String "success");
              ("is_error", `Bool false);
              ("result", `String (String.concat "" reply.text));
              ("usage", usage_json reply.usage);
            ]);
      ])

let server_sent ending reply =
  let eol = match ending with Lf -> "\n" | Crlf -> "\r\n" in
  String.concat ""
    (List.map
       (fun event ->
         let kind = Yojson.Safe.Util.(to_string (member "type" event)) in
         "event: " ^ kind ^ eol ^ "data: " ^ Yojson.Safe.to_string event ^ eol ^ eol)
       (api_events reply))

let reply =
  let open Gen in
  map
    (fun (((thinking, text), (input, output, cached, written)), unknown) -> { thinking; text; usage = { Llm.input; output; cached; written }; unknown })
    (pair
       (pair
          (pair (list_size (int_range 0 12) Pbt.utf8) (list_size (int_range 1 12) Pbt.utf8))
          (quad (int_range 0 90_000) (int_range 1 30_000) (int_range 0 200_000) (int_range 0 40_000)))
       (list_size (int_range 0 4) (pair nat Pbt.json)))

let cuts = Gen.(list_size (int_range 0 40) nat)
let print_reply reply = Printf.sprintf "thinking %S, text %S" (String.concat "|" reply.thinking) (String.concat "|" reply.text)

let unknown_kept reply events =
  List.for_all
    (fun (_, json) ->
      List.exists
        (function Streaming.Event.Other (Foreign (`Assoc (("type", `String "unknown_event") :: ("value", kept) :: _))) -> Yojson.Safe.equal (kept :> Yojson.Safe.t) json | _ -> false)
        events)
    reply.unknown

let project ~command ~args ~output =
  let folder = Pbt.temp_dir "teaide-pbt-streaming" in
  Sys.mkdir (Filename.concat folder ".teaide") 0o755;
  Yojson.Safe.to_file
    (List.fold_left Filename.concat folder [ ".teaide"; "model.json" ])
    (`Assoc
      ([ ("provider", `String "command"); ("command", `String command); ("args", `List (List.map (fun arg -> `String arg) args)) ]
      @ Option.fold ~none:[] ~some:(fun output -> [ ("output", `String output) ]) output));
  (match Trust.grant ~project:folder with Ok () -> () | Error (`Trust (Trust.Unwritable { report; _ })) -> failwith report);
  folder

let metered folder =
  let model = match Model.read ~project:folder with Ok model -> model | Error _ -> failwith "the command model did not load" in
  let quota = 10_000_000 in
  let job =
    Job.root ~clock:Lwt_unix.sleep ~journal:Job.Journal.unkept (Os.only [ Os.Model ] (Os.granted folder ~net:[]))
      (Result.get_ok (Job.Quota.of_limits ~steps:max_int ~tokens:quota ~seconds:max_int ~shells:max_int))
  in
  let spent = ref [] and heard = ref [] in
  let meter = Servers.Meter.metered model job ~charged:(fun spending -> spent := spending :: !spent) ~heard:(fun event -> heard := event :: !heard) in
  let replied = Lwt_main.run (Servers.Meter.turn meter ~cue:(Critiquing { subject = "a widget" }) ~system:"You judge." [ { Llm.role = User; parts = [ Text "Look." ] } ]) in
  (replied, List.rev !spent, List.rev !heard, quota - Job.left job Tokens)

(** Claude Code's last line when the API refused the turn: [is_error] true, its [subtype] whatever it says. *)
let failed_result ~subtype words =
  Yojson.Safe.to_string
    (`Assoc
      [
        ("type", `String "result");
        ("subtype", `String subtype);
        ("is_error", `Bool true);
        ("duration_ms", `Int 412);
        ("duration_api_ms", `Int 0);
        ("num_turns", `Int 1);
        ("result", `String words);
        ("stop_reason", `String "stop_sequence");
        ("session_id", `String "aaaaaaaa-2222-4333-8444-555555555555");
        ("total_cost_usd", `Int 0);
        ("usage", usage_json Llm.unused);
      ])

let within text piece =
  let last = String.length text - String.length piece in
  Seq.exists (fun index -> String.sub text index (String.length piece) = piece) (Seq.init (max 0 (last + 1)) Fun.id)

let worded fault = (Widgets.Fault.of_fault (Model_unreachable { fault })).said

let () =
  Unix.putenv "TEAIDE_CONFIG" (Pbt.temp_dir "teaide-pbt-streaming-config");
  let total (usage : Llm.usage) = usage.input + usage.written + usage.output + ((usage.cached + 9) / 10) in
  Pbt.run
    [
      Test.make ~name:"chat completions: any chunking of an OpenAI-compatible stream gives its text, reasoning and tokens, and ends answered"
        ~count:(Pbt.count 300) ~print:(fun (reply, _) -> print_reply reply)
        Gen.(pair reply cuts)
        (fun (reply, cuts) ->
          let chunk fields = "data: " ^ Yojson.Safe.to_string (`Assoc (("id", `String "c") :: fields)) ^ "\n\n" in
          let delta key piece = chunk [ ("choices", `List [ `Assoc [ ("index", `Int 0); ("delta", `Assoc [ (key, `String piece) ]); ("finish_reason", `Null) ] ]) ] in
          let wire =
            String.concat ""
              (List.map (delta "reasoning_content") reply.thinking
              @ List.map (delta "content") reply.text
              @ [
                  chunk [ ("choices", `List [ `Assoc [ ("index", `Int 0); ("delta", `Assoc []); ("finish_reason", `String "stop") ] ]) ];
                  chunk
                    [
                      ("choices", `List []);
                      ( "usage",
                        `Assoc
                          [
                            ("prompt_tokens", `Int (reply.usage.input + reply.usage.cached));
                            ("completion_tokens", `Int reply.usage.output);
                            ("prompt_tokens_details", `Assoc [ ("cached_tokens", `Int reply.usage.cached) ]);
                          ] );
                    ];
                  "data: [DONE]\n\n";
                ])
          in
          let events = parsed Streaming.Chat_completions.parsed (cut wire cuts) in
          let whole = assembled events in
          joined written events = String.concat "" reply.text
          && joined thought events = String.concat "" reply.thinking
          && Streaming.Reply.ending whole = Answered
          && Streaming.Reply.usage whole = { reply.usage with written = 0 }
          || Test.fail_reportf "events: %d, text %S" (List.length events) (Streaming.Reply.text whole));
      Test.make ~name:"chat completions: an error body, streamed or not, fails the reply with the endpoint's words" ~count:(Pbt.count 100)
        Gen.(pair Pbt.utf8 bool)
        (fun (message, streamed) ->
          let body = Yojson.Safe.to_string (`Assoc [ ("error", `Assoc [ ("message", `String message); ("type", `String "invalid_request_error") ]) ]) in
          match Streaming.Reply.ending (assembled (Streaming.Chat_completions.parsed (if streamed then "data: " ^ body else body))) with
          | Failed (Unknown said) -> said = Derived.Words.spoken (Some message)
          | Coming | Answered | Refused _ | Failed _ -> false);
      Test.make ~name:"claude -p: on any chunking the text deltas add up to the result, the thinking is whole, the usage is the result's"
        ~count:(Pbt.count 300) ~print:(fun (reply, _) -> print_reply reply) (Gen.pair reply cuts) (fun (reply, cuts) ->
          let events = parsed Streaming.Claude_code.parsed (cut (claude_p reply) cuts) in
          let whole = assembled events in
          (joined written events = String.concat "" reply.text || Test.fail_reportf "the deltas say %S" (joined written events))
          && joined thought events = String.concat "" reply.thinking
          && Streaming.Reply.text whole = String.concat "" reply.text
          && Streaming.Reply.thinking whole = String.concat "" reply.thinking
          && Streaming.Reply.usage whole = reply.usage
          && Streaming.Reply.ending whole = Answered
          && (unknown_kept reply events || Test.fail_report "an unknown event was not kept whole"));
      Test.make ~name:"Messages API: on any chunking and line ending the deltas add up to the reply, the usage is the last count"
        ~count:(Pbt.count 300) ~print:(fun (reply, _, _) -> print_reply reply)
        (Gen.triple reply cuts (Gen.oneof_list [ Lf; Crlf ]))
        (fun (reply, cuts, ending) ->
          let events = parsed Streaming.Messages.parsed (cut (server_sent ending reply) cuts) in
          let whole = assembled events in
          joined written events = String.concat "" reply.text
          && Streaming.Reply.text whole = String.concat "" reply.text
          && Streaming.Reply.thinking whole = String.concat "" reply.thinking
          && Streaming.Reply.usage whole = reply.usage
          && Streaming.Reply.ending whole = Answered
          && unknown_kept reply events);
      Test.make ~name:"the recorded streams parse whole on any chunking" ~count:(Pbt.count 200) cuts (fun cuts ->
          let read name =
            In_channel.with_open_bin
              (List.fold_left Filename.concat (Filename.dirname Sys.executable_name) [ ".."; ".."; "fixtures"; "streaming"; name ])
              In_channel.input_all
          in
          let claude = assembled (parsed Streaming.Claude_code.parsed (cut (read "claude-p.jsonl") cuts)) in
          let api = parsed Streaming.Messages.parsed (cut (read "messages.sse") cuts) in
          Streaming.Reply.text claude = "```elm\nmain =\n    read \"lib/dialect.ml\"\n```"
          && Streaming.Reply.thinking claude = "The person wants a test for `Dialect.of_string`. I should read\nlib/dialect.ml first — the « unknown » case matters."
          && Streaming.Reply.usage claude = { Llm.input = 6; output = 187; cached = 18452; written = 2310 }
          && joined written api = "I will keep the column and drop only `legacy`.\n"
          && Streaming.Reply.thinking (assembled api) = "Two returned diffs say the migration is wrong: keep the ✓ column, drop \"legacy\"."
          && Streaming.Reply.usage (assembled api) = { Llm.input = 412; output = 96; cached = 20114; written = 0 });
      Test.make ~name:"a streaming command's turn is charged the usage it reports, a cached token a tenth rounded up, keeps the raw counts apart, and what streamed is the reply" ~count:(Pbt.count 25)
        ~print:print_reply reply (fun reply ->
          let file = Filename.temp_file "teaide-stream" ".jsonl" in
          Out_channel.with_open_bin file (fun channel -> Out_channel.output_string channel (claude_p reply));
          let folder = project ~command:"/bin/sh" ~args:[ "-c"; "cat > /dev/null; cat \"$0\""; file ] ~output:(Some "stream-json") in
          match metered folder with
          | Ok text, [ (spent : Servers.Meter.spent) ], heard, charged ->
              let streamed pick = String.concat "" (List.filter_map (function Servers.Meter.Streamed event -> pick event | Began | Over -> None) heard) in
              (text.text = String.concat "" reply.text || Test.fail_reportf "the reply is %S" text.text)
              && (spent.usage = reply.usage || Test.fail_report "the spent usage is not the reported one")
              && (charged = total reply.usage || Test.fail_reportf "the job was charged %d for %d reported" charged (total reply.usage))
              && spent.counted = Reported
              && spent.thinking = String.concat "" reply.thinking
              && streamed written = text.text
              && streamed thought = spent.thinking
              && (match heard with Began :: _ -> true | _ -> false)
              && List.nth heard (List.length heard - 1) = Over
          | Ok _, spent, _, _ -> Test.fail_reportf "%d charges for one turn" (List.length spent)
          | Error _, _, _, _ -> Test.fail_report "the turn failed");
      Test.make ~name:"Claude Code's 5-hour limit, as it ends a turn, reads as the usage limit and its reset, never as its subtype" ~count:1 Gen.unit (fun () ->
          let file = Filename.temp_file "teaide-limit" ".jsonl" in
          Out_channel.with_open_bin file (fun channel ->
              Out_channel.output_string channel
                (failed_result ~subtype:"success" "You've hit your 5-hour limit \u{00B7} resets 1:30pm (Europe/Istanbul)" ^ "\n"));
          let folder = project ~command:"/bin/sh" ~args:[ "-c"; "cat > /dev/null; cat \"$0\""; file ] ~output:(Some "stream-json") in
          match metered folder with
          | Error (`Model (Protocol.Usage_limit { runtime = Runtime_claude_code; resets = Some "1:30 PM" } as fault)), _, _, _ ->
              let said = worded fault in
              (said = "Claude Code's usage limit is reached. It resets at 1:30 PM." || Test.fail_reportf "it says %S" said)
              && (not (within said "success") || Test.fail_reportf "the subtype leaks: %S" said)
          | Error (`Model fault), _, _, _ -> Test.fail_reportf "the turn failed as %s" (Yojson.Basic.to_string (Protocol.model_fault_to_json fault))
          | Error _, _, _, _ -> Test.fail_report "the turn failed otherwise"
          | Ok _, _, _, _ -> Test.fail_report "the turn answered");
      Test.make ~name:"no failed Claude Code result says its subtype, whatever its words" ~count:(Pbt.count 300)
        ~print:(fun (subtype, words) -> subtype ^ " / " ^ words)
        Gen.(
          pair
            (map (fun letters -> "sub_" ^ letters) (string_size ~gen:(char_range 'a' 'z') (int_range 4 10)))
            (oneof
               [
                 Pbt.utf8;
                 map
                   (fun ((which, hour, minute), (half, zone)) ->
                     Printf.sprintf "You've hit your %s limit \u{00B7} resets %d%s%s (%s)" which hour (match minute with 0 -> "" | minute -> Printf.sprintf ":%02d" minute) half zone)
                   (pair (triple (oneof_list [ "5-hour"; "weekly"; "session"; "Opus" ]) (int_range 1 12) (int_range 0 59)) (pair (oneof_list [ "am"; "pm" ]) (oneof_list [ "Europe/Istanbul"; "UTC" ])));
                 oneof_list [ "Invalid API key \u{00B7} Please run /login"; "API Error: Repeated 529 Overloaded errors"; ""; "Claude Code broke." ];
               ]))
        (fun (subtype, words) ->
          assume (not (within words subtype));
          match Streaming.Reply.ending (assembled (Streaming.Claude_code.parsed (failed_result ~subtype words))) with
          | Failed failure ->
              let fault = Model.failed failure in
              let said = worded fault in
              (not (within said subtype) || Test.fail_reportf "%S says the subtype" said)
              && (not (within (Yojson.Basic.to_string (Protocol.model_fault_to_json fault)) subtype) || Test.fail_report "the fault keeps the subtype")
              && ((not (String.starts_with ~prefix:"You've hit your" words)) || (match fault with Usage_limit { resets = Some _; _ } -> true | _ -> false) || Test.fail_reportf "%S is not read as a limit with its reset" words)
          | Coming | Answered | Refused _ -> Test.fail_report "the reply did not fail");
      Test.make ~name:"a Claude Code too old for its model says both versions, whichever way it prints the refusal, and only once" ~count:(Pbt.count 100)
        Gen.(pair bool (pair (triple (int_range 0 9) (int_range 0 9) (int_range 0 400)) (triple (int_range 0 9) (int_range 0 9) (int_range 0 400))))
        (fun (whole, (mine, needed)) ->
          let number (major, minor, patch) = Printf.sprintf "%d.%d.%d" major minor patch in
          let refusal = Printf.sprintf "Claude Code %s does not support this model; version %s or newer is required" (number mine) (number needed) in
          let words =
            "API Error: 400 " ^ match whole with false -> refusal | true -> Printf.sprintf {|{"type":"error","error":{"type":"invalid_request_error","message":"%s"}}|} refusal
          in
          let repeated = Printf.sprintf {|{"type":"assistant","uuid":"a","message":{"model":"<synthetic>","content":[{"type":"text","text":"%s"}]}}|} (String.escaped words) in
          let reply = assembled (List.concat_map Streaming.Claude_code.parsed [ repeated; failed_result ~subtype:"success" words ]) in
          (Streaming.Reply.text reply = "" || Test.fail_report "the refusal is also the reply")
          && Streaming.Reply.ending reply = Failed (Outdated { runtime = Claude_code; version = number mine; needed = number needed }));
      Test.make ~name:"an API error Claude Code prints as JSON is told in its message alone" ~count:1 Gen.unit (fun () ->
          Streaming.Failure.of_claude_code {|API Error: 400 {"type":"error","error":{"type":"invalid_request_error","message":"The prompt is too long"}}|}
          = Unknown (Some "The prompt is too long"));
      Test.make ~name:"the Messages API's overloaded error reads as overloaded" ~count:1 Gen.unit (fun () ->
          let line = "data: " ^ Yojson.Safe.to_string (`Assoc [ ("type", `String "error"); ("error", `Assoc [ ("type", `String "overloaded_error"); ("message", `String "Overloaded") ]) ]) in
          match Streaming.Reply.ending (assembled (Streaming.Messages.parsed line)) with Failed Overloaded -> true | _ -> Test.fail_report "not read as overloaded");
      Test.make ~name:"a command that prints plain text is charged an estimate, and says so" ~count:(Pbt.count 10) Pbt.utf8 (fun said ->
          let file = Filename.temp_file "teaide-plain" ".txt" in
          Out_channel.with_open_bin file (fun channel -> Out_channel.output_string channel said);
          let folder = project ~command:"/bin/sh" ~args:[ "-c"; "cat > /dev/null; cat \"$0\""; file ] ~output:None in
          match metered folder with
          | Ok text, spent, _, charged ->
              text.text = said
              && List.for_all (fun (spent : Servers.Meter.spent) -> spent.counted = Estimated && total spent.usage = charged) spent
          | Error _, _, _, _ -> Test.fail_report "the turn failed");
    ]
