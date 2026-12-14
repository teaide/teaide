(** How long a recorded turn takes: at once, some seconds as a slow model would, or forever as a lost call does. *)
type pace = At_once | After of float | Never

type counted = Reported | Estimated

(** A recorded turn: its reply, the thinking shown before it, its tokens and how they were counted, and its pace. *)
type turn = { reply : string; thinking : string; usage : Llm.usage; counted : counted; pace : pace }

type answer = { reply : Llm.reply; counted : counted; thinking : string; cost : float option }

(** What a command prints: the answer as plain text, or [claude -p]'s stream of JSON events. *)
type speech = Plain | Streamed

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
  | Command of { command : string; args : string list; speaks : speech }  (** A program that reads the prompt on stdin and prints the answer. *)
  | Claude of Claude.t  (** [claude -p]: a chat's live process keeps the person's CLAUDE.md and skills, not their hooks or MCP. *)
  | Codex of { model : string; effort : string; off : string list }
      (** Codex's app server, on the person's own Codex login; [off] names the skills it starts with disabled. *)
  | Anthropic of { model : string; key : string; project : string }
      (** The Claude Messages API; a shot the newest message names by its marker is sent as an image of the project's. *)
  | Openai of { base_url : string; model : string; key : string option }
      (** An OpenAI-compatible chat completions endpoint, such as Qwen served by Ollama, vLLM or OpenRouter; a local one
          needs no key. *)
  | Replay of {
      script : string;
      goals : goal list;
      questions : question list;
      widgets : made list;
      arrangements : arranged list;
      resolutions : arranged list;
      critiques : critiqued list;
      received : string;
      stepped : string option;
    }
      (** Recorded replies; no tokens are spent. Each prompt it gets is kept in [received], one JSON line per turn, with
          [stepped], the model a step named that a live run would use. *)
  | Absent  (** None is set up: a goal that takes no turn, such as a summon by name, still runs; every turn fails. *)

(** A provider, and the replay script every reply is also written into when [TEAIDE_RECORD] names one. *)
type t = { provider : provider; tape : string option; cwd : string option }

(** A step from a replay script's top down to the list a recorded turn goes in. *)
type step = Entry of { collection : string; field : string; name : string } | Turns of { list : string; index : int }

type tools = { command : string; args : string list }

type chat = {
  live : Runtimes.Live.t;
  conversation : string;
  next : Native_session.next;
  tools : unit -> (tools * (unit -> unit Lwt.t), string) result Lwt.t;
  settled : Native_session.place -> unit;
}

type cue =
  | Widget of { wish : string }
  | Planning of { goal : string }
  | Doing of { goal : string; part : string; round : int }
  | Asking of { question : string }
  | Arranging of { words : string }
  | Resolving of { words : string }
  | Critiquing of { subject : string }

let chosen_model ~project chosen =
  let file = Model_profile.project_file project in
  let source = Option.fold ~none:(fun () -> Yojson.Safe.from_file file) ~some:(fun choice () -> `Assoc (Model_profile.fields choice)) chosen in
  let standing = Option.fold ~none:(Trust.standing ~project) ~some:(fun _ -> Trust.Trusted) chosen in
  Result.map (fun provider -> { provider; tape = Option.bind (Sys.getenv_opt "TEAIDE_RECORD") (function "" -> None | path -> Some path); cwd = Some project })
  @@
  match source () with
  | exception Sys_error _ -> Error (`Model (Protocol.Setup_missing { path = file }))
  | exception Yojson.Json_error report -> Error (`Model (Protocol.Setup_unreadable { report }))
  | (`Assoc _ as json) -> (
      let open Yojson.Safe.Util in
      let text key = to_string_option (member key json) in
      match (text "provider", standing) with
      | Some ("command" | "codex" | "claude" | "openai"), Untrusted _ -> Error (`Model Protocol.Setup_untrusted)
      | Some "codex", Trusted ->
          let model = Option.value ~default:"gpt-6.2-astra" (text "model") in
          let effort = Option.value ~default:"xhigh" (text "effort") in
          Ok (Codex { model; effort; off = [] })
      | Some "claude", Trusted ->
          let model = Option.value ~default:"claude-opus-5-5" (text "model") in
          Ok (Claude (Claude.of_args ~program:"claude" [ "-p"; "--model"; model ]))
      | Some "command", Trusted ->
          Option.to_result ~none:(`Model Protocol.Command_missing)
            (Option.map
               (fun command ->
                 let args = List.filter_map to_string_option (Option.value ~default:[] (to_option to_list (member "args" json))) in
                 match (Filename.basename command, text "output") with
                 | "claude", _ -> Claude (Claude.of_args ~program:command args)
                 | _, Some "stream-json" -> Command { command; args; speaks = Streamed }
                 | _, (Some _ | None) -> Command { command; args; speaks = Plain })
               (text "command"))
      | Some "openai", Trusted ->
          Option.to_result ~none:(`Model (Protocol.Setup_unreadable { report = "An OpenAI-compatible model needs base_url and model in .teaide/model.json." }))
            (Option.bind (text "base_url") (fun base_url ->
                 Option.map (fun model -> Openai { base_url; model; key = Model_profile.openai_key ~project }) (text "model")))
      | Some "anthropic", (Trusted | Untrusted _) ->
          Option.to_result ~none:(`Model (Protocol.Key_missing { variable = "ANTHROPIC_API_KEY" }))
            (Option.map
               (fun key -> Anthropic { model = Option.value ~default:"claude-opus-5-5" (text "model"); key; project })
               (Model_profile.anthropic_key ~project))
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
                let lines key =
                  match member key turn with
                  | `List lines -> String.concat "\n" (List.filter_map to_string_option lines)
                  | other -> Option.value ~default:"" (to_string_option other)
                in
                {
                  reply = lines "reply";
                  thinking = lines "thinking";
                  usage = { Llm.input = count "input"; output = count "output"; cached = count "cached"; written = count "written" };
                  counted = (match member "counted" turn with `String "estimated" -> Estimated | _ -> Reported);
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
                     resolutions =
                       List.map
                         (fun arranged -> { words = Option.value ~default:"" (to_string_option (member "words" arranged)); replies = turns (member "turns" arranged) })
                         (Option.value ~default:[] (to_option to_list (member "resolutions" recorded)));
                     critiques =
                       List.map
                         (fun critiqued -> { subject = Option.value ~default:"" (to_string_option (member "subject" critiqued)); answers = turns (member "turns" critiqued) })
                         (Option.value ~default:[] (to_option to_list (member "critiques" recorded)));
                     received = List.fold_left Filename.concat project [ ".teaide"; "replay"; "received.jsonl" ];
                     stepped = None;
                   }))
      | Some provider, (Trusted | Untrusted _) -> Error (`Model (Protocol.Provider_unknown { provider }))
      | None, (Trusted | Untrusted _) -> Error (`Model Protocol.Provider_missing))
  | _ -> Error (`Model (Protocol.Setup_unreadable { report = "Expected an object in .teaide/model.json." }))

let read_for ~project session = chosen_model ~project (Option.bind session (Model_profile.choice ~project))
let read ~project = read_for ~project None

type agent = { name : string; brand : string; label : string; model : t }

let agent_of ~project (choice : Protocol.configured_model) =
      let named name brand label = Option.map (fun model -> { name; brand; label; model }) (Result.to_option (chosen_model ~project (Some choice))) in
      match choice with
      | Codex_model { model; _ } -> named "Codex" "openai" model
      | Claude_model { model } | Anthropic_model { model } -> named "Claude" "claude" model
      | Openai_model { model; _ } -> named model "openai" model
      | Replay_model { script } ->
          let path = if Filename.is_relative script then Filename.concat project script else script in
          let said = Option.bind (Model_profile.read path) (function `Assoc _ as script -> (match Yojson.Safe.Util.member "agent" script with `Assoc _ as agent -> Some agent | _ -> None) | _ -> None) in
          let text key = Option.bind said (fun said -> Yojson.Safe.Util.to_string_option (Yojson.Safe.Util.member key said)) in
          named (Option.value ~default:"Replay" (text "name")) (Option.value ~default:"replay" (text "brand")) (Option.value ~default:"Replay" (text "model"))

let agents ~project = List.filter_map (agent_of ~project) (Model_profile.settings ~project).profiles

let chat_agent ~project session =
  Option.bind
    (Option.fold ~none:(Model_profile.settings ~project).default_choice ~some:Option.some (Model_profile.choice ~project session))
    (agent_of ~project)

let carry ~from ~into session =
  Option.fold ~none:(Ok ())
    ~some:(fun (carried : Protocol.configured_model) ->
      Model_profile.record ~project:into session
        (Some
           (match carried with
           | Replay_model { script } when Filename.is_relative script -> Replay_model { script = Filename.concat from script }
           | Replay_model _ | Codex_model _ | Claude_model _ | Anthropic_model _ | Openai_model _ -> carried)))
    (Option.fold ~none:(Model_profile.settings ~project:from).default_choice ~some:Option.some (Model_profile.choice ~project:from session))

let key_state ~project =
  match Model_profile.anthropic_key ~project with Some _ -> Protocol.Key_available | None -> Protocol.Key_required

let endpoint_key_state ~project =
  match Model_profile.openai_key ~project with Some _ -> Protocol.Key_available | None -> Protocol.Key_required

let turn_selection ~project session =
  match Model_profile.choice ~project session with
  | Some _ -> Option.map (fun model -> `Chat model) (Result.to_option (read_for ~project (Some session)))
  | None -> Option.bind (Model_profile.managed ~project) (fun _ -> Option.map (fun model -> `Project model) (Result.to_option (read ~project)))

let actions model =
  match model.provider with
  | Codex _ -> [ Protocol.Review_working_tree ]
  | Command _ | Claude _ | Anthropic _ | Openai _ | Replay _ | Absent -> []

let settings_command ~project (command : Protocol.command) =
  let refused reason = Protocol.Model_settings_refused { reason } in
  let offered () = Result.fold ~ok:actions ~error:(fun _ -> []) (read ~project) in
  let settings session =
    Protocol.Model_settings_read
      {
        settings = Model_profile.settings ~project;
        session;
        choice = Option.bind session (Model_profile.choice ~project);
        actions = Some (offered ());
        agents = List.map (fun (agent : agent) : Protocol.callable_agent -> { name = agent.name; brand = agent.brand; label = agent.label }) (agents ~project);
      }
  in
  match command with
  | Model_settings { session } -> Some (settings session)
  | Model_configure { choice; key } ->
      Some (Result.fold ~ok:(fun settings -> Protocol.Model_configured { settings; actions = Some (offered ()) }) ~error:refused (Model_profile.configure ~project choice key))
  | Dictation_configure { base_url; model; key } ->
      Some
        (Result.fold ~ok:(fun () -> Protocol.Model_configured { settings = Model_profile.settings ~project; actions = Some (offered ()) }) ~error:refused
           (Dictation.configure ~base_url ~model ~key))
  | Chat_model { session; choice } ->
      Some
        (Result.fold ~ok:(fun () -> Protocol.Chat_model_changed { session; choice = Model_profile.choice ~project session }) ~error:refused
           (Model_profile.choose ~project session choice))
  | _ -> None

let name t =
  match t.provider with
  | Command { command; args; _ } -> Trust.shown (command :: args)
  | Claude claude -> Trust.shown (Claude.shown claude)
  | Codex { model; effort; off = _ } -> Trust.shown [ "codex"; "app-server"; "--model"; model; "--effort"; effort ]
  | Anthropic { model; _ } -> model
  | Openai { base_url; model; _ } -> model ^ " at " ^ base_url
  | Replay { script; _ } -> "replay " ^ Filename.basename script
  | Absent -> "none"

let chosen t =
  match t.provider with
  | Codex { model; _ } -> model
  | Command { command; _ } -> Filename.basename command
  | Claude claude -> Option.value ~default:(Filename.basename (Claude.program claude)) (Claude.model claude)
  | Anthropic { model; _ } | Openai { model; _ } -> model
  | Replay { stepped; script; _ } -> Option.value ~default:("replay " ^ Filename.basename script) stepped
  | Absent -> "none"

let absent = { provider = Absent; tape = None; cwd = None }
let working_in t ~folder = { t with cwd = Some folder }
let without_skills t names =
  match t.provider with
  | Codex codex -> { t with provider = Codex { codex with off = names } }
  | Claude claude -> { t with provider = Claude (Claude.without_skills claude names) }
  | Command _ | Anthropic _ | Openai _ | Replay _ | Absent -> t

type chat_transport = Native | Hosted

let runtime model =
  match model.provider with
  | Codex _ -> Some Native_session.Codex
  | Claude _ -> Some Native_session.Claude_code
  | Command _ | Anthropic _ | Openai _ | Replay _ | Absent -> None

let chat_transport model = Option.fold ~none:Hosted ~some:(fun _ -> Native) (runtime model)

let named t chosen =
  match t.provider with
  | Anthropic anthropic -> { t with provider = Anthropic { anthropic with model = chosen } }
  | Openai _ when String.starts_with ~prefix:"claude-" chosen -> t
  | Openai openai -> { t with provider = Openai { openai with model = chosen } }
  | Codex _ when String.starts_with ~prefix:"claude-" chosen -> t
  | Codex codex -> { t with provider = Codex { codex with model = chosen } }
  | Command { command; args; speaks } ->
      let rec swapped = function "--model" :: _ :: rest -> Some ("--model" :: chosen :: rest) | arg :: rest -> Option.map (List.cons arg) (swapped rest) | [] -> None in
      { t with provider = Command { command; args = Option.value ~default:args (swapped args); speaks } }
  | Claude claude -> { t with provider = Claude (Claude.named claude chosen) }
  | Replay replay -> { t with provider = Replay { replay with stepped = Some chosen } }
  | Absent -> t

let words (message : Llm.message) = String.concat "" (List.map (function Llm.Text text -> text | Image _ -> "") message.parts)

let content ~project (message : Llm.message) =
  let image ~media data =
    `Assoc [ ("type", `String "image"); ("source", `Assoc [ ("type", `String "base64"); ("media_type", `String media); ("data", `String data) ]) ]
  in
  let blocks =
    List.concat_map
      (function
        | Llm.Image { media; data } -> [ `Image (image ~media data) ]
        | Text text ->
            List.map
              (function
                | Design.Shot.Words text -> `Words text
                | Shown id -> (
                    match In_channel.with_open_bin (Design.Shot.path ~project id) In_channel.input_all with
                    | exception Sys_error _ -> `Gone ("(the shot " ^ Design.Shot.Id.to_string id ^ " is no longer kept)")
                    | png -> `Image (image ~media:"image/png" (Base64.encode_string png))))
              (Design.Shot.pieces text))
      message.parts
  in
  match (message.role, List.exists (function `Image _ | `Gone _ -> true | `Words _ -> false) blocks) with
  | Assistant, _ | User, false -> `String (words message)
  | User, true ->
      `List
        (List.filter_map
           (function
             | `Words "" -> None
             | `Words text | `Gone text -> Some (`Assoc [ ("type", `String "text"); ("text", `String text) ])
             | `Image block -> Some block)
           blocks)

type conversation = { system : Yojson.Safe.t; messages : Yojson.Safe.t }

let conversation ~project ?stable ~varying history =
  let block ~kept text =
    `Assoc ([ ("type", `String "text"); ("text", `String text) ] @ match kept with `Cached -> [ ("cache_control", `Assoc [ ("type", `String "ephemeral") ]) ] | `Passing -> [])
  in
  let last = List.length history - 1 in
  let blocks = function `List blocks -> blocks | `String "" -> [] | text -> [ `Assoc [ ("type", `String "text"); ("text", text) ] ] in
  {
    system =
      `List
        (List.filter_map
           (fun (text, kept) -> match text with "" -> None | text -> Some (block ~kept text))
           (Option.fold ~none:[ (varying, `Cached) ] ~some:(fun stable -> [ (stable, `Cached) ]) stable));
    messages =
      `List
        (List.mapi
           (fun index (message : Llm.message) ->
             `Assoc
               [
                 ("role", `String (match message.role with User -> "user" | Assistant -> "assistant"));
                 ( "content",
                   match ((match (index = last, index) with true, _ -> `Last | false, 0 -> `First | false, _ when index = last - 1 -> `Stable | false, _ -> `Between), words message) with
                   | `Last, _ ->
                       Option.fold ~none:(content ~project message)
                         ~some:(fun _ -> `List (List.filter_map (fun text -> match text with "" -> None | text -> Some (block ~kept:`Passing text)) [ varying ] @ blocks (content ~project message)))
                         stable
                   | _, "" -> `String ""
                   | (`First | `Stable), text -> `List [ block ~kept:`Cached text ]
                   | `Between, text -> `List [ block ~kept:`Passing text ] );
               ])
           history);
  }

let longest = 16000

let cache_life t = match t.provider with Anthropic _ | Openai _ | Claude _ | Codex _ | Command _ | Replay _ | Absent -> 300.

let turn t ~cue ?stable ?(heard = ignore) ?control ?action ?tools ?chat ~limit ~system history =
  let varying = system in
  let system = Option.fold ~none:varying ~some:(fun stable -> stable ^ "\n\n" ^ varying) stable in
  let estimated text = (String.length text + 3) / 4 in
  let told = List.length (List.filter (fun (message : Llm.message) -> message.role = Assistant) history) in
  let prompted = estimated system + List.fold_left (fun sum (message : Llm.message) -> sum + estimated (words message)) 0 history in
  let label =
    match cue with
    | Widget { wish } -> "widget: " ^ wish
    | Planning { goal } -> "planner: " ^ goal
    | Doing { part; _ } -> "part: " ^ part
    | Asking { question } -> "question: " ^ question
    | Arranging { words } -> "arrangement: " ^ words
    | Resolving { words } -> "resolution: " ^ words
    | Critiquing { subject } -> "critic: " ^ subject
  in
  let lined text = `List (List.map (fun line -> `String line) (String.split_on_char '\n' text)) in
  let taped tape (answer : answer) =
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
      | Resolving { words } -> [ Entry { collection = "resolutions"; field = "words"; name = words }; Turns { list = "turns"; index = told } ]
      | Critiquing { subject } -> [ Entry { collection = "critiques"; field = "subject"; name = subject }; Turns { list = "turns"; index = told } ]
    in
    let recorded =
      `Assoc
        ([ ("reply", lined answer.reply.text) ]
        @ (match answer.thinking with "" -> [] | thinking -> [ ("thinking", lined thinking) ])
        @ [
            ("input", `Int answer.reply.usage.input);
            ("output", `Int answer.reply.usage.output);
            ("cached", `Int answer.reply.usage.cached);
            ("written", `Int answer.reply.usage.written);
          ]
        @ (match answer.counted with Reported -> [] | Estimated -> [ ("counted", `String "estimated") ])
        @ [ ("estimated", `Assoc [ ("input", `Int prompted); ("output", `Int (estimated answer.reply.text)) ]); ("model", `String (name t)) ])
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
  let streamed reply =
    match (Streaming.Reply.ending reply, Streaming.Reply.counted reply) with
    | Answered, `Reported -> Ok { reply = { Llm.text = Streaming.Reply.text reply; usage = Streaming.Reply.usage reply }; counted = Reported; thinking = Streaming.Reply.thinking reply; cost = None }
    | Answered, `Unreported ->
        Ok
          {
            reply = { Llm.text = Streaming.Reply.text reply; usage = { Llm.unused with input = prompted; output = estimated (Streaming.Reply.text reply) } };
            counted = Estimated;
            thinking = Streaming.Reply.thinking reply;
            cost = None;
          }
    | Refused category, _ -> Error (`Model (Protocol.Api_refused { code = "refusal"; message = category }))
    | Failed { code; message }, _ -> Error (`Model (Protocol.Api_refused { code; message }))
    | Coming, _ -> Error (`Model (Protocol.Answer_garbled { report = "the reply ended before the model finished" }))
  in
  let spoken ~command ~argv ~environment ~prompt speaks =
    Lwt.catch
      (fun () ->
        let process = Lwt_process.open_process ?cwd:t.cwd ~env:environment (command, Array.of_list argv) in
      let listened parse reply line =
          List.fold_left
            (fun reply event ->
              heard event;
              Streaming.Reply.heard reply event)
          reply (parse line)
        in
        let rec read parse lines reply =
          Lwt.bind (Lwt_io.read ~count:65536 process#stdout) (function
            | "" -> Lwt.return (List.fold_left (listened parse) reply (Option.to_list (Streaming.Lines.rest lines)))
            | chunk ->
                let whole, lines = Streaming.Lines.fed lines chunk in
                read parse lines (List.fold_left (listened parse) reply whole))
        in
        let printed =
          match speaks with
          | Plain ->
              Lwt.map
                (fun output ->
                  (match output with "" -> () | said -> heard (Streaming.Event.Text said));
                  `Plain output)
                (Lwt_io.read process#stdout)
          | Streamed -> Lwt.map (fun reply -> `Streamed reply) (read Streaming.Claude_code.parsed Streaming.Lines.empty Streaming.Reply.empty)
        in
        let answered =
          Lwt.bind
            (Lwt.both
               (Lwt.finalize
                  (fun () -> Lwt.catch (fun () -> Lwt.bind (Lwt_io.write process#stdin prompt) (fun () -> Lwt_io.flush process#stdin)) (function Unix.Unix_error ((EPIPE | EBADF), _, _) | Lwt_io.Channel_closed _ -> Lwt.return_unit | other -> Lwt.reraise other))
                  (fun () -> Lwt.catch (fun () -> Lwt_io.close process#stdin) (fun _ -> Lwt.return_unit)))
               printed)
            (fun ((), printed) ->
              Lwt.map
                (fun status ->
                  match (status, printed) with
                  | Unix.WEXITED 0, `Plain output ->
                      Ok { reply = { Llm.text = output; usage = { Llm.unused with input = estimated prompt; output = estimated output } }; counted = Estimated; thinking = ""; cost = None }
                  | Unix.WEXITED 0, `Streamed reply -> (
                      match streamed reply with
                      | Error (`Model (Protocol.Api_refused { code; message })) when code <> "refusal" ->
                          Error (`Model (Protocol.Request_failed { report = String.concat " " [ command; code; message ] }))
                      | Error (`Model (Protocol.Answer_garbled _)) -> Error (`Model (Protocol.Answer_garbled { report = command ^ " ended its stream without a result" }))
                      | other -> other)
                  | Unix.WEXITED code, _ -> Error (`Model (Protocol.Command_exited { command; code }))
                  | (Unix.WSIGNALED signal | Unix.WSTOPPED signal), _ -> Error (`Model (Protocol.Command_killed { command; signal })))
                process#close)
        in
        Lwt.on_cancel answered (fun () -> process#terminate);
        answered)
      (function
        | Lwt.Canceled -> Lwt.fail Lwt.Canceled
        | problem -> Lwt.return_error (`Model (Protocol.Request_failed { report = command ^ ": " ^ Printexc.to_string problem })))
  in
  let posted ~url ~headers ~parsed body =
    let stopped = Atomic.make false in
    let request = Yojson.Safe.to_string body in
    let worked =
      Lwt_preemptive.detach
        (fun () ->
          let raw = Buffer.create 2048 in
          let lines = ref Streaming.Lines.empty and reply = ref Streaming.Reply.empty in
          let listened line =
            List.iter
              (fun event ->
                reply := Streaming.Reply.heard !reply event;
                Lwt_preemptive.run_in_main (fun () ->
                    heard event;
                    Lwt.return_unit))
              (parsed line)
          in
          let curl = Curl.init () in
          Fun.protect
            ~finally:(fun () -> Curl.cleanup curl)
            (fun () ->
              Curl.set_url curl url;
              Curl.set_post curl true;
              Curl.set_timeout curl 1800;
              Curl.set_httpheader curl headers;
              Curl.set_postfields curl request;
              Curl.set_writefunction curl (fun chunk ->
                  match Atomic.get stopped with
                  | true -> 0
                  | false ->
                      Buffer.add_string raw (String.sub chunk 0 (min (String.length chunk) (max 0 (2000 - Buffer.length raw))));
                      let whole, rest = Streaming.Lines.fed !lines chunk in
                      lines := rest;
                      List.iter listened whole;
                      String.length chunk);
              match Curl.perform curl with
              | exception Curl.CurlException (_, _, report) -> Error (`Model (Protocol.Request_failed { report }))
              | () -> (
                  Option.iter listened (Streaming.Lines.rest !lines);
                  match streamed !reply with
                  | Error (`Model (Protocol.Answer_garbled _)) ->
                      Error (`Model (Protocol.Answer_garbled { report = Printf.sprintf "HTTP %d: %s" (Curl.get_responsecode curl) (Buffer.contents raw) }))
                  | other -> other)))
        ()
    in
    let waiter, wakener = Lwt.task () in
    Lwt.on_cancel waiter (fun () -> Atomic.set stopped true);
    Lwt.on_any worked
      (fun result -> match Lwt.state waiter with Sleep -> Lwt.wakeup_later wakener result | Return _ | Fail _ -> ())
      (fun problem -> match Lwt.state waiter with Sleep -> Lwt.wakeup_later_exn wakener problem | Return _ | Fail _ -> ());
    waiter
  in
  Telemetry.Span.lwt Nested "model.turn"
    [ ("teaide.model", `String (name t)); ("teaide.turn", `Int (List.length history)) ]
  @@ fun span ->
  Lwt.map
    (fun result ->
      Result.iter
        (fun (answer : answer) ->
          Telemetry.Span.set span [ ("teaide.tokens.input", `Int answer.reply.usage.input); ("teaide.tokens.output", `Int answer.reply.usage.output) ];
          Option.iter (fun tape -> taped tape answer) t.tape)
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
  | Replay { goals; questions; widgets; arrangements; resolutions; critiques; received; stepped; _ } -> (
      let within text piece =
        let text = Sessions.Words.lowered text and piece = Sessions.Words.lowered piece in
        let n = String.length piece in
        let rec at i = i + n <= String.length text && (String.sub text i n = piece || at (i + 1)) in
        n > 0 && at 0
      in
      let picked key text recorded =
        Option.fold
          ~none:(List.find_opt (fun item -> within text (key item)) recorded)
          ~some:Option.some
          (List.find_opt (fun item -> Sessions.Words.unordered (key item) = Sessions.Words.unordered text) recorded)
      in
      let found turns =
        Option.fold
          ~none:(Error (`Model (Protocol.Replay_unmatched { cue = label })))
          ~some:(fun turns -> Option.to_result ~none:(`Model (Protocol.Replay_exhausted { cue = label; turn = told + 1 })) (List.nth_opt turns told))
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
                Option.to_result ~none:(`Model (Protocol.Replay_exhausted { cue = label; turn = asked })) (List.nth_opt made.attempts (asked - 1)))
              (picked (fun (made : made) -> made.wish) wish widgets)
        | Asking { question } ->
            let working reply = { reply; thinking = ""; usage = Llm.unused; counted = Estimated; pace = At_once } in
            found
              (Option.fold
                 ~none:
                   (Option.map
                      (fun work ->
                        [
                          working
                            (String.concat "\n"
                               [
                                 "```elm";
                                 "module Main exposing (main)";
                                 "";
                                 "import Agent exposing (..)";
                                 "import Node";
                                 "";
                                 "";
                                 "main : Task String String";
                                 "main =";
                                 "    Node.startWork { work = Just Node." ^ work ^ " } |> mapErr (\\_ -> \"the work did not start\") |> map (\\_ -> \"started\")";
                                 "```";
                               ]);
                          working "On it.";
                        ])
                      (Option.fold
                         ~none:(Option.map (fun _ -> "Same") (picked (fun (made : made) -> made.wish) question widgets))
                         ~some:(fun _ -> Some "New") (recorded question)))
                 ~some:(fun (recorded : question) -> Some recorded.replies)
                 (picked (fun (recorded : question) -> recorded.question) question questions))
        | Arranging { words } ->
            found (Option.map (fun (recorded : arranged) -> recorded.replies) (picked (fun (recorded : arranged) -> recorded.words) words arrangements))
        | Resolving { words } ->
            found (Option.map (fun (recorded : arranged) -> recorded.replies) (picked (fun (recorded : arranged) -> recorded.words) words resolutions))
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
                           (Option.fold ~none:"" ~some:words
                              (List.find_opt (fun (message : Llm.message) -> message.role = User) history)) );
                       ( "last",
                         `String
                           (Option.fold ~none:"" ~some:words
                              (List.find_opt (fun (message : Llm.message) -> message.role = User) (List.rev history))) );
                       ( "images",
                         `List
                           (List.concat_map
                              (fun (message : Llm.message) ->
                                List.filter_map
                                  (function
                                    | Llm.Image { media; data } -> Some (`Assoc [ ("media", `String media); ("bytes", `Int (String.length data * 3 / 4)) ])
                                    | Text _ -> None)
                                  message.parts)
                              history) );
                       ( "estimated",
                         `Assoc [ ("input", `Int prompted); ("output", `Int (Result.fold ~ok:(fun (turn : turn) -> estimated turn.reply) ~error:(fun _ -> 0) answered)) ] );
                     ])
               ^ "\n"))
       with Sys_error _ -> ());
      match answered with
      | Error fault -> Lwt.return_error fault
      | Ok (recorded : turn) -> (
          let answer =
            {
              reply = { Llm.text = recorded.reply; usage = { recorded.usage with output = min recorded.usage.output limit } };
              counted = recorded.counted;
              thinking = recorded.thinking;
              cost = None;
            }
          in
          let pieces text =
            let words = String.split_on_char ' ' text in
            let spaced = List.mapi (fun index word -> if index < List.length words - 1 then word ^ " " else word) words in
            let size = max 1 ((List.length spaced + 23) / 24) in
            List.filter
              (fun piece -> piece <> "")
              (List.rev
                 (fst
                    (List.fold_left
                       (fun (grouped, count) word ->
                         match grouped with current :: earlier when count < size -> ((current ^ word) :: earlier, count + 1) | _ -> (word :: grouped, 1))
                       ([], 0) spaced)))
          in
          let events =
            List.map (fun piece -> Streaming.Event.Thinking piece) (pieces recorded.thinking) @ List.map (fun piece -> Streaming.Event.Text piece) (pieces recorded.reply)
          in
          match recorded.pace with
          | At_once ->
              List.iter heard events;
              Lwt.return_ok answer
          | After seconds ->
              let step = seconds /. float_of_int (List.length events + 1) in
              Lwt.bind (Lwt_list.iter_s (fun event -> Lwt.map (fun () -> heard event) (Lwt_unix.sleep step)) events) (fun () ->
                  Lwt.map (fun () -> Ok answer) (Lwt_unix.sleep step))
          | Never -> fst (Lwt.task ())))
  | Absent -> Lwt.return_error (`Model (Protocol.Request_failed { report = "No model is set up for this project." }))
  | Codex { model; effort; off } -> (
      let cwd = Option.value ~default:(Sys.getcwd ()) t.cwd in
          let next = Option.fold ~none:Native_session.Opening ~some:(fun (chat : chat) -> Native_session.towards Codex chat.next) chat in
          let images =
            List.concat_map
              (fun (message : Llm.message) ->
                List.filter_map
                  (function
                    | Llm.Image { media; data } -> (
                        match Base64.decode data with
                        | Error (`Msg _) -> None
                        | Ok bytes -> (
                            let folder = Filename.concat (Filename.get_temp_dir_name ()) "teaide-images" in
                            let path = Filename.concat folder (Digest.to_hex (Digest.string bytes) ^ match String.split_on_char '/' media with [ _; kind ] -> "." ^ kind | _ -> "") in
                            try
                              (match Sys.mkdir folder 0o700 with () -> () | exception Sys_error _ -> ());
                              Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o600 path (fun channel -> Out_channel.output_string channel bytes);
                              Some path
                            with Sys_error _ -> None))
                    | Text _ -> None)
                  message.parts)
              history
          in
          let operation =
            match action with
            | Some Protocol.Review_working_tree -> Runtimes.Codex_server.Review_working_tree
            | None ->
                let lead = match (next, chat) with Native_session.Opening, _ | _, None -> system | (Continuing _ | Branching _), Some _ -> varying in
                Prompt { text = String.concat "\n\n" (List.filter (( <> ) "") [ lead; Claude.transcript history ]); images }
          in
          let thread =
            match (next, chat) with
            | Opening, Some _ -> Runtimes.Codex_server.Fresh Kept
            | Opening, None -> Fresh Ephemeral
            | Continuing place, _ -> Resumed (Native_session.Id.to_string place.session)
            | Branching place, _ -> Forked { parent = Native_session.Id.to_string place.session; through = place.mark }
          in
          let settings relay = { Runtimes.Codex_server.cwd; model; effort; tools = Option.map (fun { command; args } -> (command, args)) relay } in
          let disabled =
            match off with
            | [] -> []
            | names ->
                let quoted name = String.concat "" (List.map (function '"' -> "\\\"" | '\\' -> "\\\\" | c -> String.make 1 c) (List.of_seq (String.to_seq name))) in
                [ "-c"; "skills.config=[" ^ String.concat "," (List.map (fun name -> "{name=\"" ^ quoted name ^ "\",enabled=false}") names) ^ "]" ]
          in
          let opened () = Runtimes.Codex_server.opened (Runtimes.Wire.spawned ~cwd ~name:"codex" "codex" ("app-server" :: disabled)) in
          let ran =
            match chat with
            | None ->
                Lwt.bind (opened ()) (function
                  | Error report -> Lwt.return_error report
                  | Ok server ->
                      Lwt.finalize
                        (fun () ->
                          Lwt.map
                            (Result.map (fun (turned : Runtimes.Codex_server.turned) -> turned.reply))
                            (Runtimes.Codex_server.turn server (settings tools) ~thread ~operation ~heard ~control:(Option.value ~default:ignore control)))
                        (fun () -> Runtimes.Codex_server.closed server))
            | Some chat ->
                let relay = ref tools in
                Runtimes.Live.using chat.live ~chat:chat.conversation
                  {
                    runtime = Codex;
                    started_with = String.concat " " ([ "codex"; model; effort; cwd ] @ off);
                    session = (match next with Continuing place -> Some place.session | Opening | Branching _ -> None);
                  }
                  ~start:(fun () ->
                    Lwt.bind (chat.tools ()) (function
                      | Error report -> Lwt.return_error report
                      | Ok (tools, closing) ->
                          relay := Some tools;
                          Lwt.bind (opened ()) (function
                            | Error report -> Lwt.map (fun () -> Error report) (closing ())
                            | Ok server -> Lwt.return_ok (Runtimes.Live.Codex server, closing))))
                  (function
                    | Claude _ -> Lwt.return_error "The chat's live process is Claude Code's, not Codex's."
                    | Codex server ->
                        Lwt.map
                          (fun turned ->
                            Result.bind turned (fun (turned : Runtimes.Codex_server.turned) ->
                                Result.map
                                  (fun session ->
                                    chat.settled { runtime = Codex; session; mark = turned.turn };
                                    (turned.reply, session))
                                  (Option.to_result ~none:"Codex named no thread." (Native_session.Id.of_string turned.thread))))
                          (Runtimes.Codex_server.turn server (settings !relay) ~thread ~operation ~heard ~control:(Option.value ~default:ignore control)))
          in
          Lwt.catch
            (fun () -> Lwt.map (function Ok reply -> streamed reply | Error report -> Error (`Model (Protocol.Request_failed { report = "Codex: " ^ report }))) ran)
            (function
              | Lwt.Canceled -> Lwt.fail Lwt.Canceled
              | problem -> Lwt.return_error (`Model (Protocol.Request_failed { report = "Codex: " ^ Printexc.to_string problem }))))
  | Command { command; args; speaks } ->
      spoken ~command ~argv:(command :: args) ~environment:(Unix.environment ()) ~prompt:(system ^ "\n\n" ^ Claude.transcript history) speaks
  | Claude claude -> (
      let folder = Filename.concat (Filename.get_temp_dir_name ()) "teaide-prompts" in
      let written (prefix : Claude.prefix) =
        match Sys.file_exists prefix.file with
        | true -> ()
        | false -> (
            try
              (match Sys.mkdir folder 0o700 with () -> () | exception Sys_error _ -> ());
              let fresh = Printf.sprintf "%s.%d.part" prefix.file (Unix.getpid ()) in
              Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o600 fresh (fun channel -> Out_channel.output_string channel prefix.text);
              Sys.rename fresh prefix.file
            with Sys_error _ -> ())
      in
      match chat with
      | None ->
          let run = Claude.run claude ~folder ~environment:(Unix.environment ()) ?stable ~system:varying history in
          written run.prefix;
          let rec unmarked text =
            let found needle from =
              let last = String.length text - String.length needle in
              let rec at index = match index > last with true -> None | false -> (match String.sub text index (String.length needle) = needle with true -> Some index | false -> at (index + 1)) in
              at from
            in
            Option.fold (found "<invoke" 0) ~none:text ~some:(fun start ->
                Option.fold (found "</invoke>" start) ~none:text ~some:(fun stop ->
                    let after = stop + String.length "</invoke>" in
                    unmarked (String.sub text 0 start ^ String.sub text after (String.length text - after))))
          in
          Lwt.map
            (Result.map (fun (said : answer) -> { said with reply = { said.reply with text = unmarked said.reply.text } }))
            (spoken ~command:(Claude.program claude) ~argv:run.argv ~environment:run.environment ~prompt:run.input Streamed)
      | Some chat ->
          let next = Native_session.towards Claude_code chat.next in
          let prompt, lead = match stable with Some stable -> (stable, varying) | None -> (varying, "") in
          let cost = ref None in
          let ran =
            Runtimes.Live.using chat.live ~chat:chat.conversation
              {
                runtime = Claude_code;
                started_with = String.concat " " (Claude.shown claude @ [ Option.value ~default:"" t.cwd ] @ Claude.off claude);
                session = (match next with Continuing place -> Some place.session | Opening | Branching _ -> None);
              }
              ~start:(fun () ->
                Lwt.bind (chat.tools ()) (function
                  | Error report -> Lwt.return_error report
                  | Ok (tools, closing) ->
                      let session =
                        match next with
                        | Opening -> Claude.Opening (Native_session.Id.fresh ())
                        | Continuing place -> Resuming place.session
                        | Branching place -> Forking { parent = place.session; at = place.mark; session = Native_session.fresh_fork ~parent:place }
                      in
                      let live = Claude.live claude ~folder ~environment:(Unix.environment ()) ~system:prompt ~tools:(tools.command, tools.args) session in
                      written live.prefix;
                      let wire = Runtimes.Wire.spawned ?cwd:t.cwd ~environment:live.environment ~name:"claude" (Claude.program claude) (List.tl live.argv) in
                      Lwt.return_ok (Runtimes.Live.Claude (Runtimes.Claude_live.opened wire), closing)))
              (function
                | Codex _ -> Lwt.return_error "The chat's live process is Codex's, not Claude Code's."
                | Claude process ->
                    Lwt.map
                      (fun turned ->
                        Result.bind turned (fun (turned : Runtimes.Claude_live.turned) ->
                            cost := turned.cost;
                            Result.map
                              (fun session ->
                                (match turned.mark with "" -> () | mark -> chat.settled { runtime = Claude_code; session; mark });
                                (turned.reply, session))
                              (Option.to_result ~none:"Claude Code named no session." (Native_session.Id.of_string turned.session))))
                      (Runtimes.Claude_live.turn process
                         (List.filter (fun (message : Llm.message) -> message.parts <> [ Text "" ]) ({ Llm.role = User; parts = [ Text lead ] } :: history))
                         ~heard ~control:(Option.value ~default:ignore control)))
          in
          Lwt.catch
            (fun () ->
              Lwt.map
                (function
                  | Ok reply -> Result.map (fun (said : answer) -> { said with cost = !cost }) (streamed reply)
                  | Error report -> Error (`Model (Protocol.Request_failed { report = "Claude Code: " ^ report })))
                ran)
            (function
              | Lwt.Canceled -> Lwt.fail Lwt.Canceled
              | problem -> Lwt.return_error (`Model (Protocol.Request_failed { report = "Claude Code: " ^ Printexc.to_string problem }))))
  | Anthropic { model; key; project } ->
      let cached = ("cache_control", `Assoc [ ("type", `String "ephemeral") ]) in
      let conversation = conversation ~project ?stable ~varying history in
      posted ~url:"https://api.anthropic.com/v1/messages"
        ~headers:[ "content-type: application/json"; "anthropic-version: 2023-06-01"; "anthropic-beta: server-side-fallback-2026-07-01"; "x-api-key: " ^ key ]
        ~parsed:Streaming.Messages.parsed
        (`Assoc
          ([
             ("model", `String model);
             ("max_tokens", `Int (max 1 (min longest limit)));
             ("stream", `Bool true);
             ("thinking", `Assoc [ ("type", `String "adaptive"); ("display", `String "summarized") ]);
             ( "output_config",
               `Assoc [ ("effort", `String (match cue with Widget _ -> "medium" | Critiquing _ | Resolving _ -> "low" | Planning _ | Doing _ | Asking _ | Arranging _ -> "high")) ] );
           ]
          @ (match String.starts_with ~prefix:"claude-haiku" model with true -> [] | false -> [ ("fallbacks", `String "default") ])
          @ [ cached; ("system", conversation.system); ("messages", conversation.messages) ]))
  | Openai { base_url; model; key } ->
      let message (message : Llm.message) =
        let images = List.filter_map (function Llm.Image { media; data } -> Some ("data:" ^ media ^ ";base64," ^ data) | Text _ -> None) message.parts in
        `Assoc
          [
            ("role", `String (match message.role with User -> "user" | Assistant -> "assistant"));
            ( "content",
              match images with
              | [] -> `String (words message)
              | _ :: _ ->
                  `List
                    (`Assoc [ ("type", `String "text"); ("text", `String (words message)) ]
                    :: List.map (fun url -> `Assoc [ ("type", `String "image_url"); ("image_url", `Assoc [ ("url", `String url) ]) ]) images) );
          ]
      in
      posted
        ~url:((match String.ends_with ~suffix:"/" base_url with true -> String.sub base_url 0 (String.length base_url - 1) | false -> base_url) ^ "/chat/completions")
        ~headers:("content-type: application/json" :: Option.fold ~none:[] ~some:(fun key -> [ "authorization: Bearer " ^ key ]) key)
        ~parsed:Streaming.Chat_completions.parsed
        (`Assoc
          [
            ("model", `String model);
            ("max_tokens", `Int (max 1 (min longest limit)));
            ("stream", `Bool true);
            ("stream_options", `Assoc [ ("include_usage", `Bool true) ]);
            ("messages", `List (`Assoc [ ("role", `String "system"); ("content", `String system) ] :: List.map message history));
          ])

let adopted ~from ~into =
  let target = Model_profile.project_file into in
  match (Sys.file_exists target, Model_profile.read (Model_profile.project_file from)) with
  | true, _ | false, None -> Ok ()
  | false, Some json ->
      let fields = match json with `Assoc fields -> fields | _ -> [] in
      let anchored =
        List.map
          (function
            | "script", `String script when Filename.is_relative script -> ("script", `String (Filename.concat from script))
            | field -> field)
          fields
      in
      let key = Model_profile.local_file ~project:from "anthropic-key" in
      let carried_key =
        match (Sys.file_exists key, Sys.file_exists (Model_profile.local_file ~project:into "anthropic-key")) with
        | true, false -> Model_profile.write (Model_profile.local_file ~project:into "anthropic-key") (In_channel.with_open_bin key In_channel.input_all)
        | true, true | false, (true | false) -> Ok ()
      in
      Result.bind carried_key (fun () -> Model_profile.write target (Yojson.Safe.pretty_to_string (`Assoc anchored) ^ "\n"))
