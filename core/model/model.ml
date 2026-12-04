(** How long a recorded turn takes: at once, some seconds as a slow model would, or forever as a lost call does. *)
type pace = At_once | After of float | Never

type turn = { reply : string; usage : Llm.usage; pace : pace }

(** One part of a recorded goal: its first replies, and those after the person returned its diff. *)
type part = { part : string; turns : turn list; again : turn list }

(** A recorded goal: found by a piece of its text. *)
type goal = { goal : string; planner : turn list; parts : part list }

(** A recorded question: found by a piece of its text. *)
type question = { question : string; replies : turn list }

(** A recorded widget the maker wrote: found by a piece of the person's words. *)
type made = { wish : string; attempts : turn list }

(** A recorded change of the arrangement: found by a piece of the person's words. *)
type arranged = { words : string; replies : turn list }

(** A recorded critique: found by a piece of its subject. *)
type critiqued = { subject : string; answers : turn list }

type provider =
  | Command of { command : string; args : string list }  (** A program that reads the prompt on stdin and prints the answer. *)
  | Anthropic of { model : string; key : string; project : string }
      (** The Claude Messages API; a shot the newest message names by its marker is sent as an image of the project's. *)
  | Replay of {
      script : string;
      goals : goal list;
      questions : question list;
      widgets : made list;
      arrangements : arranged list;
      critiques : critiqued list;
      received : string;
      stepped : string option;
    }
      (** Recorded replies; no tokens are spent. Each prompt it gets is kept in [received], one JSON line per turn, with
          [stepped], the model a step named that a live run would use. *)
  | Absent  (** None is set up: a goal that takes no turn, such as a summon by name, still runs; every turn fails. *)

(** A provider, and the replay script every reply is also written into when [TEAIDE_RECORD] names one. *)
type t = { provider : provider; tape : string option }

(** A step from a replay script's top down to the list a recorded turn goes in. *)
type step = Entry of { collection : string; field : string; name : string } | Turns of { list : string; index : int }

type cue =
  | Widget of { wish : string }
  | Planning of { goal : string }
  | Doing of { goal : string; part : string; round : int }
  | Asking of { question : string }
  | Arranging of { words : string }
  | Critiquing of { subject : string }

let read ~project =
  let file = List.fold_left Filename.concat project [ ".teaide"; "model.json" ] in
  Result.map (fun provider -> { provider; tape = Option.bind (Sys.getenv_opt "TEAIDE_RECORD") (function "" -> None | path -> Some path) })
  @@
  match Yojson.Safe.from_file file with
  | exception Sys_error _ -> Error (`Model (Protocol.Setup_missing { path = file }))
  | exception Yojson.Json_error report -> Error (`Model (Protocol.Setup_unreadable { report }))
  | json -> (
      let open Yojson.Safe.Util in
      let text key = to_string_option (member key json) in
      match (text "provider", Trust.standing ~project) with
      | Some "command", Untrusted _ -> Error (`Model Protocol.Setup_untrusted)
      | Some "command", Trusted ->
          Option.to_result ~none:(`Model Protocol.Command_missing)
            (Option.map
               (fun command -> Command { command; args = List.filter_map to_string_option (Option.value ~default:[] (to_option to_list (member "args" json))) })
               (text "command"))
      | Some "anthropic", (Trusted | Untrusted _) ->
          Option.to_result ~none:(`Model (Protocol.Key_missing { variable = "ANTHROPIC_API_KEY" }))
            (Option.map
               (fun key -> Anthropic { model = Option.value ~default:"claude-opus-5-5" (text "model"); key; project })
               (Option.bind (Sys.getenv_opt "ANTHROPIC_API_KEY") (fun key -> if key = "" then None else Some key)))
      | Some "replay", (Trusted | Untrusted _) -> (
          let script =
            Option.fold ~none:file
              ~some:(fun path -> if Filename.is_relative path then Filename.concat project path else path)
              (text "script")
          in
          let turns json =
            List.map
              (fun turn ->
                let count key = Option.value ~default:0 (to_int_option (member key turn)) in
                {
                  reply =
                    (match member "reply" turn with
                    | `List lines -> String.concat "\n" (List.filter_map to_string_option lines)
                    | other -> Option.value ~default:"" (to_string_option other));
                  usage = { Llm.input = count "input"; output = count "output"; cached = count "cached"; written = count "written" };
                  pace =
                    (match member "wait" turn with
                    | `String "never" -> Never
                    | wait -> Option.fold ~none:At_once ~some:(fun seconds -> if seconds > 0. then After seconds else At_once) (to_number_option wait));
                })
              (Option.value ~default:[] (to_option to_list json))
          in
          match Yojson.Safe.from_file script with
          | exception Sys_error _ -> Error (`Model (Protocol.Setup_missing { path = script }))
          | exception Yojson.Json_error report -> Error (`Model (Protocol.Setup_unreadable { report }))
          | recorded ->
              Ok
                (Replay
                   {
                     script;
                     goals =
                       List.map
                         (fun goal ->
                           {
                             goal = Option.value ~default:"" (to_string_option (member "goal" goal));
                             planner = turns (member "planner" goal);
                             parts =
                               List.map
                                 (fun part ->
                                   {
                                     part = Option.value ~default:"" (to_string_option (member "part" part));
                                     turns = turns (member "turns" part);
                                     again = turns (member "again" part);
                                   })
                                 (Option.value ~default:[] (to_option to_list (member "parts" goal)));
                           })
                         (Option.value ~default:[] (to_option to_list (member "goals" recorded)));
                     questions =
                       List.map
                         (fun question ->
                           { question = Option.value ~default:"" (to_string_option (member "question" question)); replies = turns (member "turns" question) })
                         (Option.value ~default:[] (to_option to_list (member "questions" recorded)));
                     widgets =
                       List.map
                         (fun made -> { wish = Option.value ~default:"" (to_string_option (member "widget" made)); attempts = turns (member "turns" made) })
                         (Option.value ~default:[] (to_option to_list (member "widgets" recorded)));
                     arrangements =
                       List.map
                         (fun arranged -> { words = Option.value ~default:"" (to_string_option (member "words" arranged)); replies = turns (member "turns" arranged) })
                         (Option.value ~default:[] (to_option to_list (member "arrangements" recorded)));
                     critiques =
                       List.map
                         (fun critiqued -> { subject = Option.value ~default:"" (to_string_option (member "subject" critiqued)); answers = turns (member "turns" critiqued) })
                         (Option.value ~default:[] (to_option to_list (member "critiques" recorded)));
                     received = List.fold_left Filename.concat project [ ".teaide"; "replay"; "received.jsonl" ];
                     stepped = None;
                   }))
      | Some provider, (Trusted | Untrusted _) -> Error (`Model (Protocol.Provider_unknown { provider }))
      | None, (Trusted | Untrusted _) -> Error (`Model Protocol.Provider_missing))

let name t =
  match t.provider with
  | Command { command; args } -> String.concat " " (command :: args)
  | Anthropic { model; _ } -> model
  | Replay { script; _ } -> "replay " ^ Filename.basename script
  | Absent -> "none"

let absent = { provider = Absent; tape = None }

let named t chosen =
  match t.provider with
  | Anthropic anthropic -> { t with provider = Anthropic { anthropic with model = chosen } }
  | Command { command; args } ->
      let rec swapped = function "--model" :: _ :: rest -> Some ("--model" :: chosen :: rest) | arg :: rest -> Option.map (List.cons arg) (swapped rest) | [] -> None in
      let args =
        Option.value
          ~default:(match Filename.basename command with "claude" -> args @ [ "--model"; chosen ] | _ -> args)
          (swapped args)
      in
      { t with provider = Command { command; args } }
  | Replay replay -> { t with provider = Replay { replay with stepped = Some chosen } }
  | Absent -> t

let content ~project (message : Llm.message) =
  let pieces = Design.Shot.pieces message.text in
  match (message.role, List.exists (function Design.Shot.Shown _ -> true | Words _ -> false) pieces) with
  | Assistant, _ | User, false -> `String message.text
  | User, true ->
      `List
        (List.filter_map
           (function
             | Design.Shot.Words "" -> None
             | Words text -> Some (`Assoc [ ("type", `String "text"); ("text", `String text) ])
             | Shown id -> (
                 match In_channel.with_open_bin (Design.Shot.path ~project id) In_channel.input_all with
                 | exception Sys_error _ ->
                     Some (`Assoc [ ("type", `String "text"); ("text", `String ("(the shot " ^ Design.Shot.Id.to_string id ^ " is no longer kept)")) ])
                 | png ->
                     Some
                       (`Assoc
                         [
                           ("type", `String "image");
                           ("source", `Assoc [ ("type", `String "base64"); ("media_type", `String "image/png"); ("data", `String (Base64.encode_string png)) ]);
                         ])))
           pieces)

let longest = 16000

let turn t ~cue ?stable ~limit ~system history =
  let varying = system in
  let system = Option.fold ~none:varying ~some:(fun stable -> stable ^ "\n\n" ^ varying) stable in
  let estimated text = (String.length text + 3) / 4 in
  let told = List.length (List.filter (fun (message : Llm.message) -> message.role = Assistant) history) in
  let prompted = estimated system + List.fold_left (fun sum (message : Llm.message) -> sum + estimated message.text) 0 history in
  let label =
    match cue with
    | Widget { wish } -> "widget: " ^ wish
    | Planning { goal } -> "planner: " ^ goal
    | Doing { part; _ } -> "part: " ^ part
    | Asking { question } -> "question: " ^ question
    | Arranging { words } -> "arrangement: " ^ words
    | Critiquing { subject } -> "critic: " ^ subject
  in
  let taped tape (reply : Llm.reply) =
    let steps =
      match cue with
      | Planning { goal } -> [ Entry { collection = "goals"; field = "goal"; name = goal }; Turns { list = "planner"; index = told } ]
      | Doing { goal; part; round } ->
          [
            Entry { collection = "goals"; field = "goal"; name = goal };
            Entry { collection = "parts"; field = "part"; name = part };
            Turns { list = (match round with 0 -> "turns" | _ -> "again"); index = told };
          ]
      | Widget { wish } ->
          [
            Entry { collection = "widgets"; field = "widget"; name = wish };
            Turns { list = "turns"; index = List.length (List.filter (fun (message : Llm.message) -> message.role = User) history) - 1 };
          ]
      | Asking { question } -> [ Entry { collection = "questions"; field = "question"; name = question }; Turns { list = "turns"; index = told } ]
      | Arranging { words } -> [ Entry { collection = "arrangements"; field = "words"; name = words }; Turns { list = "turns"; index = told } ]
      | Critiquing { subject } -> [ Entry { collection = "critiques"; field = "subject"; name = subject }; Turns { list = "turns"; index = told } ]
    in
    let recorded =
      `Assoc
        [
          ("reply", `List (List.map (fun line -> `String line) (String.split_on_char '\n' reply.text)));
          ("input", `Int reply.usage.input);
          ("output", `Int reply.usage.output);
          ("cached", `Int reply.usage.cached);
          ("written", `Int reply.usage.written);
          ("estimated", `Assoc [ ("input", `Int prompted); ("output", `Int (estimated reply.text)) ]);
          ("model", `String (name t));
        ]
    in
    let field key json = match json with `Assoc fields -> List.assoc_opt key fields | _ -> None in
    let assigned key value json =
      match json with
      | `Assoc fields when List.mem_assoc key fields -> `Assoc (List.map (fun (known, old) -> (known, if known = key then value else old)) fields)
      | `Assoc fields -> `Assoc (fields @ [ (key, value) ])
      | _ -> `Assoc [ (key, value) ]
    in
    let items key json = match field key json with Some (`List items) -> items | Some _ | None -> [] in
    let rec placed steps json =
      match steps with
      | [] -> json
      | Turns { list; index } :: _ ->
          let turns = items list json in
          assigned list
            (`List
               (match index < List.length turns with
               | true -> List.mapi (fun at turn -> if at = index then recorded else turn) turns
               | false -> turns @ [ recorded ]))
            json
      | Entry { collection; field = key; name } :: rest ->
          let entries = items collection json in
          let mine entry = field key entry = Some (`String name) in
          assigned collection
            (`List
               (match List.exists mine entries with
               | true -> List.map (fun entry -> if mine entry then placed rest entry else entry) entries
               | false -> entries @ [ placed rest (`Assoc [ (key, `String name) ]) ]))
            json
    in
    let script = match Yojson.Safe.from_file tape with json -> json | exception (Sys_error _ | Yojson.Json_error _) -> `Assoc [] in
    let fresh = tape ^ ".part" in
    try
      Out_channel.with_open_bin fresh (fun channel -> Out_channel.output_string channel (Yojson.Safe.pretty_to_string (placed steps script) ^ "\n"));
      Sys.rename fresh tape
    with Sys_error problem -> prerr_endline ("teaide: the turn is not recorded, " ^ problem)
  in
  Telemetry.Span.lwt Nested "model.turn"
    [ ("teaide.model", `String (name t)); ("teaide.turn", `Int (List.length history)) ]
  @@ fun span ->
  Lwt.map
    (fun result ->
      Result.iter
        (fun (reply : Llm.reply) ->
          Telemetry.Span.set span [ ("teaide.tokens.input", `Int reply.usage.input); ("teaide.tokens.output", `Int reply.usage.output) ];
          Option.iter (fun tape -> taped tape reply) t.tape)
        result;
      Telemetry.Span.outcome span
        (function
          | `Model (fault : Protocol.model_fault) -> (
              match fault with
              | Command_exited { command; code } -> Printf.sprintf "command_exited %s %d" command code
              | Command_killed { command; signal } -> Printf.sprintf "command_killed %s %d" command signal
              | Request_failed { report } -> "request_failed " ^ report
              | Answer_garbled { report } -> "answer_garbled " ^ report
              | Api_refused { code; message } -> "api_refused " ^ code ^ " " ^ message
              | Replay_unmatched { cue } -> "replay_unmatched " ^ cue
              | Replay_exhausted { cue; turn } -> Printf.sprintf "replay_exhausted %s %d" cue turn
              | Replay_for_agents_only -> "replay_for_agents_only")
          | _ -> "")
        result)
  @@
  match t.provider with
  | Replay { goals; questions; widgets; arrangements; critiques; received; stepped; _ } ->
      let lowered = String.lowercase_ascii in
      let within text piece =
        let text = lowered text and piece = lowered piece in
        let n = String.length piece in
        let rec at i = i + n <= String.length text && (String.sub text i n = piece || at (i + 1)) in
        n > 0 && at 0
      in
      let picked key text recorded =
        Option.fold
          ~none:(List.find_opt (fun item -> within text (key item)) recorded)
          ~some:Option.some
          (List.find_opt (fun item -> lowered (key item) = lowered text) recorded)
      in
      let found turns =
        Option.fold
          ~none:(Error (`Model (Protocol.Replay_unmatched { cue = label })))
          ~some:(fun turns ->
            Option.to_result
              ~none:(`Model (Protocol.Replay_exhausted { cue = label; turn = told + 1 }))
              (Option.map (fun turn -> ({ Llm.text = turn.reply; usage = turn.usage }, turn.pace)) (List.nth_opt turns told)))
          turns
      in
      let recorded text = picked (fun (goal : goal) -> goal.goal) text goals in
      let answered =
        match cue with
        | Widget { wish } ->
            let asked = List.length (List.filter (fun (message : Llm.message) -> message.role = User) history) in
            Option.fold
              ~none:(Error (`Model (Protocol.Replay_unmatched { cue = label })))
              ~some:(fun (made : made) ->
                Option.to_result
                  ~none:(`Model (Protocol.Replay_exhausted { cue = label; turn = asked }))
                  (Option.map (fun turn -> ({ Llm.text = turn.reply; usage = turn.usage }, turn.pace)) (List.nth_opt made.attempts (asked - 1))))
              (picked (fun (made : made) -> made.wish) wish widgets)
        | Asking { question } ->
            found (Option.map (fun (recorded : question) -> recorded.replies) (picked (fun (recorded : question) -> recorded.question) question questions))
        | Arranging { words } ->
            found (Option.map (fun (recorded : arranged) -> recorded.replies) (picked (fun (recorded : arranged) -> recorded.words) words arrangements))
        | Critiquing { subject } ->
            found (Option.map (fun (recorded : critiqued) -> recorded.answers) (picked (fun (recorded : critiqued) -> recorded.subject) subject critiques))
        | Planning { goal } -> found (Option.map (fun (recorded : goal) -> recorded.planner) (recorded goal))
        | Doing { goal; part; round } ->
            found
              (Option.bind (recorded goal) (fun recorded ->
                   Option.map
                     (fun (found : part) -> if round = 0 then found.turns else found.again)
                     (picked (fun (recorded : part) -> recorded.part) part recorded.parts)))
      in
      (match Sys.is_directory (Filename.dirname received) with
      | exception Sys_error _ -> ( try Sys.mkdir (Filename.dirname received) 0o755 with Sys_error _ -> ())
      | true | false -> ());
      (try
         Out_channel.with_open_gen [ Open_append; Open_creat; Open_text ] 0o644 received (fun channel ->
             Out_channel.output_string channel
               (Yojson.Safe.to_string
                  (`Assoc
                     [
                       ("cue", `String label);
                       ("model", Option.fold ~none:`Null ~some:(fun model -> `String model) stepped);
                       ("system", `String system);
                       ( "prompt",
                         `String
                           (Option.fold ~none:"" ~some:(fun (message : Llm.message) -> message.text)
                              (List.find_opt (fun (message : Llm.message) -> message.role = User) history)) );
                       ( "last",
                         `String
                           (Option.fold ~none:"" ~some:(fun (message : Llm.message) -> message.text)
                              (List.find_opt (fun (message : Llm.message) -> message.role = User) (List.rev history))) );
                       ( "estimated",
                         `Assoc
                           [
                             ("input", `Int prompted);
                             ("output", `Int (Result.fold ~ok:(fun ((reply : Llm.reply), _) -> estimated reply.text) ~error:(fun _ -> 0) answered));
                           ] );
                     ])
               ^ "\n"))
       with Sys_error _ -> ());
      (match Result.map (fun ((reply : Llm.reply), pace) -> ({ reply with usage = { reply.usage with output = min reply.usage.output limit } }, pace)) answered with
      | Ok (reply, At_once) -> Lwt.return_ok reply
      | Ok (reply, After seconds) -> Lwt.map (fun () -> Ok reply) (Lwt_unix.sleep seconds)
      | Ok (_, Never) -> fst (Lwt.task ())
      | Error fault -> Lwt.return_error fault)
  | Absent -> Lwt.return_error (`Model (Protocol.Request_failed { report = "No model is set up for this project." }))
  | Command { command; args } ->
      let prompt =
        match history with
        | [ { Llm.role = User; text } ] -> system ^ "\n\n" ^ text
        | _ ->
            String.concat "\n\n"
              (system
              :: List.map
                   (fun (message : Llm.message) ->
                     (match message.role with User -> "## The harness\n\n" | Assistant -> "## You\n\n") ^ message.text)
                   history
              @ [ "## You" ])
      in
      Lwt.catch
        (fun () ->
          let process = Lwt_process.open_process (command, Array.of_list (command :: args)) in
          let answered =
            Lwt.bind
              (Lwt.both
                 (Lwt.finalize
                    (fun () -> Lwt.catch (fun () -> Lwt_io.write process#stdin prompt) (function Unix.Unix_error (EPIPE, _, _) -> Lwt.return_unit | other -> Lwt.reraise other))
                    (fun () -> Lwt.catch (fun () -> Lwt_io.close process#stdin) (fun _ -> Lwt.return_unit)))
                 (Lwt_io.read process#stdout))
              (fun ((), output) ->
                Lwt.map
                  (function
                    | Unix.WEXITED 0 ->
                        Ok { Llm.text = output; usage = { Llm.unused with input = estimated prompt; output = estimated output } }
                    | Unix.WEXITED code -> Error (`Model (Protocol.Command_exited { command; code }))
                    | Unix.WSIGNALED signal | Unix.WSTOPPED signal -> Error (`Model (Protocol.Command_killed { command; signal })))
                  process#close)
          in
          Lwt.on_cancel answered (fun () -> process#terminate);
          answered)
        (function
          | Lwt.Canceled -> Lwt.fail Lwt.Canceled
          | problem -> Lwt.return_error (`Model (Protocol.Request_failed { report = command ^ ": " ^ Printexc.to_string problem })))
  | Anthropic { model; key; project } ->
      Lwt_preemptive.detach
        (fun () ->
          let body = Buffer.create 16384 in
          let curl = Curl.init () in
          Fun.protect
            ~finally:(fun () -> Curl.cleanup curl)
            (fun () ->
              Curl.set_url curl "https://api.anthropic.com/v1/messages";
              Curl.set_post curl true;
              Curl.set_timeout curl 600;
              Curl.set_httpheader curl
                [
                  "content-type: application/json";
                  "anthropic-version: 2023-06-01";
                  "anthropic-beta: server-side-fallback-2026-07-01";
                  "x-api-key: " ^ key;
                ];
              Curl.set_postfields curl
                (Yojson.Safe.to_string
                   (`Assoc
                      ([
                         ("model", `String model);
                         ("max_tokens", `Int (max 1 (min longest limit)));
                         ("thinking", `Assoc [ ("type", `String "adaptive") ]);
                         ( "output_config",
                           `Assoc [ ("effort", `String (match cue with Widget _ -> "medium" | Critiquing _ -> "low" | Planning _ | Doing _ | Asking _ | Arranging _ -> "high")) ] );
                       ]
                      @ (match String.starts_with ~prefix:"claude-haiku" model with true -> [] | false -> [ ("fallbacks", `String "default") ])
                      @ Option.fold ~none:[] ~some:(fun _ -> [ ("cache_control", `Assoc [ ("type", `String "ephemeral") ]) ]) stable
                      @ [
                        ( "system",
                          Option.fold ~none:(`String system)
                            ~some:(fun stable ->
                              `List
                                [
                                  `Assoc [ ("type", `String "text"); ("text", `String stable); ("cache_control", `Assoc [ ("type", `String "ephemeral") ]) ];
                                  `Assoc [ ("type", `String "text"); ("text", `String varying) ];
                                ])
                            stable );
                        ( "messages",
                          `List
                            (List.mapi
                               (fun index (message : Llm.message) ->
                                 `Assoc
                                   [
                                     ("role", `String (match message.role with User -> "user" | Assistant -> "assistant"));
                                     ( "content",
                                       match index = List.length history - 1 with
                                       | true -> content ~project message
                                       | false -> `String message.text );
                                   ])
                               history) );
                      ])));
              Curl.set_writefunction curl (fun chunk -> Buffer.add_string body chunk; String.length chunk);
              match Curl.perform curl with
              | exception Curl.CurlException (_, _, report) -> Error (`Model (Protocol.Request_failed { report }))
              | () -> (
                  let open Yojson.Safe.Util in
                  match Yojson.Safe.from_string (Buffer.contents body) with
                  | exception Yojson.Json_error report -> Error (`Model (Protocol.Answer_garbled { report }))
                  | json -> (
                      let count key = Option.value ~default:0 (to_int_option (member key (member "usage" json))) in
                      match (member "error" json, member "stop_reason" json) with
                      | `Null, `String "refusal" ->
                          let category = Option.value ~default:"" (to_string_option (member "category" (member "stop_details" json))) in
                          Error (`Model (Protocol.Api_refused { code = "refusal"; message = category }))
                      | `Null, _ ->
                          Ok
                            {
                              Llm.text =
                                String.concat ""
                                  (List.filter_map
                                     (fun block -> if member "type" block = `String "text" then to_string_option (member "text" block) else None)
                                     (Option.value ~default:[] (to_option to_list (member "content" json))));
                              usage =
                                {
                                  input = count "input_tokens";
                                  output = count "output_tokens";
                                  cached = count "cache_read_input_tokens";
                                  written = count "cache_creation_input_tokens";
                                };
                            }
                      | error, _ ->
                          let text key = Option.value ~default:"" (to_string_option (member key error)) in
                          Error (`Model (Protocol.Api_refused { code = text "type"; message = text "message" }))))))
        ()

