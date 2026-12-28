open Jsonkit.Primitives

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

(** A provider that may sign in with the person's Claude or ChatGPT plan, or a program TeaIDE cannot see into. *)
type plan =
  | Command of { command : string; args : string list; speaks : speech }  (** A program that reads the prompt on stdin and prints the answer. *)
  | Claude of Claude.t  (** [claude -p]: a chat's live process keeps the person's CLAUDE.md and skills, not their hooks or MCP. *)
  | Codex of { model : string option; effort : string; off : string list }
      (** Codex's app server, on the person's own Codex login; [off] names the skills it starts with disabled. *)

(** A provider that never uses a plan login: an API key, an endpoint, recorded replies, or none. *)
type key =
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

type provider = Plan of plan | Key of key

(** A provider, and the replay script every reply is also written into when [TEAIDE_RECORD] names one. *)
type t = { provider : provider; tape : string option; cwd : string option }

(** A prompt the replay got, as [received] keeps it. *)

type pictured = { media : string; bytes : int } [@@deriving to_json]

type received = {
  cue : string;
  model : string option;
  system : string;
  prompt : string;
  last : string;
  images : pictured list;
  estimated : Recording.estimate;
}
[@@deriving to_json]

type tools = { command : string; args : string list }

type chat = {
  live : Runtimes.Live.t;
  conversation : string;
  next : Native_session.next;
  tools : unit -> (tools * (unit -> unit Lwt.t), string) result Lwt.t;
  settled : Native_session.place -> unit;
  servers : Runtimes.Own_server.reach;
  own : Runtimes.Own_tools.reach;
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
  let source = Option.fold ~none:(fun () -> Model_file.read (Yojson.Safe.from_file file)) ~some:(fun choice () -> Some (Model_file.of_choice choice)) chosen in
  let standing = Option.fold ~none:(Trust.standing ~project) ~some:(fun _ -> Trust.Trusted) chosen in
  Result.map (fun provider -> { provider; tape = Option.bind (Sys.getenv_opt "TEAIDE_RECORD") (function "" -> None | path -> Some path); cwd = Some project })
  @@
  match source () with
  | exception Sys_error _ -> Error (`Model (Protocol.Setup_missing { path = file }))
  | exception Yojson.Json_error report -> Error (`Model (Protocol.Setup_unreadable { report }))
  | None -> Error (`Model (Protocol.Setup_unreadable { report = "Expected an object in .teaide/model.json." }))
  | Some written -> (
      Option.fold ~none:(Error (`Model (Protocol.Setup_missing { path = file })))
        ~some:(fun said ->
          match (Model_file.said said, said.brand, standing) with
          | Some (Known (Command | Codex | Claude)), _, Untrusted _ | Some (Known Openai), None, Untrusted _ -> Error (`Model Protocol.Setup_untrusted)
          | Some (Known Codex), _, Trusted ->
              let effort = Option.value ~default:"xhigh" said.effort in
              Ok (Plan (Codex { model = said.model; effort; off = [] }))
          | Some (Known Claude), _, Trusted ->
              Ok (Plan (Claude (Claude.of_args ~program:"claude" ("-p" :: Option.fold ~none:[] ~some:(fun model -> [ "--model"; model ]) said.model))))
          | Some (Known Command), _, Trusted ->
              Option.to_result ~none:(`Model Protocol.Command_missing)
                (Option.map
                   (fun command ->
                     let args = Option.value ~default:[] said.args in
                     Plan
                       (match (Filename.basename command, said.output) with
                       | "claude", _ -> Claude (Claude.of_args ~program:command args)
                       | _, Some "stream-json" -> Command { command; args; speaks = Streamed }
                       | _, (Some _ | None) -> Command { command; args; speaks = Plain }))
                   said.command)
          | Some (Known Openai), Some brand, (Trusted | Untrusted _) ->
              Result.bind
                (Option.to_result ~none:(`Model (Protocol.Setup_unreadable { report = "A provider with a key needs model in .teaide/model.json." })) said.model)
                (fun model ->
                  Option.to_result ~none:(`Model (Protocol.Key_missing { variable = Model_brand.variable brand }))
                    (Option.map
                       (fun key -> Key (Openai { base_url = Model_brand.base_url brand; model; key = Some key }))
                       (Model_profile.brand_key ~project brand)))
          | Some (Known Openai), None, Trusted ->
              Option.to_result ~none:(`Model (Protocol.Setup_unreadable { report = "An OpenAI-compatible model needs base_url and model in .teaide/model.json." }))
                (Option.bind said.base_url (fun base_url ->
                     Option.map (fun model -> Key (Openai { base_url; model; key = Model_profile.openai_key ~project })) said.model))
          | Some (Known Anthropic), _, (Trusted | Untrusted _) ->
              Option.to_result ~none:(`Model (Protocol.Key_missing { variable = "ANTHROPIC_API_KEY" }))
                (Option.map
                   (fun key -> Key (Anthropic { model = Option.value ~default:Model_file.anthropic_model said.model; key; project }))
                   (Model_profile.anthropic_key ~project))
          | Some (Known Replay), _, (Trusted | Untrusted _) -> (
              let script =
                Option.fold ~none:file
                  ~some:(fun path -> if Filename.is_relative path then Filename.concat project path else path)
                  said.script
              in
              let each from listed = List.map from (Option.value ~default:[] listed) in
              let worded = Option.value ~default:"" in
              let turns =
                each (fun (turn : Recording.turn) ->
                    let count = Option.value ~default:0 in
                    {
                      reply = worded turn.reply;
                      thinking = worded turn.thinking;
                      usage = { Llm.input = count turn.input; output = count turn.output; cached = count turn.cached; written = count turn.written };
                      counted = Option.fold ~none:Reported ~some:(fun Recording.Estimated -> Estimated) turn.counted;
                      pace = (match turn.wait with Some Never -> Never | Some (Seconds seconds) when seconds > 0. -> After seconds | Some (Seconds _) | None -> At_once);
                    })
              in
              match Yojson.Safe.from_file script with
              | exception Sys_error _ -> Error (`Model (Protocol.Setup_missing { path = script }))
              | exception Yojson.Json_error report -> Error (`Model (Protocol.Setup_unreadable { report }))
              | recorded ->
                  let recorded = Result.value ~default:Recording.empty (Derived.read Recording.of_json recorded) in
                  Ok
                    (Key
                    (Replay
                       {
                         script;
                         goals =
                           each
                             (fun (goal : Recording.goal) ->
                               {
                                 goal = worded goal.goal;
                                 planner = turns goal.planner;
                                 parts = each (fun (part : Recording.part) -> { part = worded part.part; turns = turns part.turns; again = turns part.again }) goal.parts;
                               })
                             recorded.goals;
                         questions = each (fun (asked : Recording.question) -> { question = worded asked.question; replies = turns asked.turns }) recorded.questions;
                         widgets = each (fun (made : Recording.made) -> { wish = worded made.widget; attempts = turns made.turns }) recorded.widgets;
                         arrangements = each (fun (said : Recording.arranged) -> { words = worded said.words; replies = turns said.turns }) recorded.arrangements;
                         resolutions = each (fun (said : Recording.arranged) -> { words = worded said.words; replies = turns said.turns }) recorded.resolutions;
                         critiques = each (fun (judged : Recording.critiqued) -> { subject = worded judged.subject; answers = turns judged.turns }) recorded.critiques;
                         received = List.fold_left Filename.concat project [ ".teaide"; "replay"; "received.jsonl" ];
                         stepped = None;
                       })))
          | Some (Unknown provider), _, (Trusted | Untrusted _) -> Error (`Model (Protocol.Provider_unknown { provider }))
          | None, _, (Trusted | Untrusted _) -> Error (`Model Protocol.Provider_missing))
        (Model_file.in_build Build.current written))

let read_for ~project session = chosen_model ~project (Option.bind session (Model_profile.choice ~project))
let read ~project = read_for ~project None

type agent = { name : string; brand : string; label : string; model : t }

let agent_of ~project (choice : Protocol.configured_model) =
      let named name brand label = Option.map (fun model -> { name; brand; label; model }) (Result.to_option (chosen_model ~project (Some choice))) in
      match choice with
      | Codex_model { model; _ } -> named "Codex" "openai" model
      | Claude_model { model } | Anthropic_model { model } -> named "Claude" "claude" model
      | Brand_model { brand; model } -> named model (Protocol.model_brand_name brand) model
      | Openai_model { model; _ } ->
          let maker =
            List.find_opt (fun brand -> String.starts_with ~prefix:(Protocol.model_brand_name brand) (String.lowercase_ascii model)) Protocol.all_of_model_brand
          in
          named model (Protocol.model_brand_name (Option.value ~default:Protocol.Brand_openai maker)) model
      | Command_model { command; _ } -> named (Filename.basename command) "command" (Filename.basename command)
      | Replay_model { script } ->
          let path = if Filename.is_relative script then Filename.concat project script else script in
          let said = Option.bind (Option.bind (Model_profile.read path) (fun script -> Result.to_option (Derived.read Recording.of_json script))) (fun script -> script.agent) in
          let text field = Option.bind said field in
          named
            (Option.value ~default:"Replay" (text (fun agent -> agent.name)))
            (Option.value ~default:"replay" (text (fun agent -> agent.brand)))
            (Option.value ~default:"Replay" (text (fun agent -> agent.model)))

let agents ~project = List.filter_map (agent_of ~project) (Model_profile.settings ~project).profiles

let connections ~project =
  List.filter_map (fun choice -> Option.map (fun agent -> (choice, agent)) (agent_of ~project choice)) (Model_profile.settings ~project).profiles

let connected ~project choice = List.assoc_opt choice (connections ~project)

let current ~project session =
  Option.fold ~none:(Model_profile.settings ~project).default_choice ~some:Option.some (Model_profile.choice ~project session)

let chat_agent ~project session = Option.bind (current ~project session) (agent_of ~project)

let carry ~from ~into session =
  let anchored : Protocol.configured_model -> Protocol.configured_model = function
    | Replay_model { script } when Filename.is_relative script -> Replay_model { script = Filename.concat from script }
    | (Replay_model _ | Codex_model _ | Claude_model _ | Anthropic_model _ | Brand_model _ | Openai_model _ | Command_model _) as model -> model
  in
  Option.fold ~none:(Ok ())
    ~some:(fun (standing : Model_profile.standing) ->
      Model_profile.record ~project:into session
        (Some (match standing with Picked model -> Picked (anchored model) | Followed model -> Followed (anchored model))))
    (Option.fold
       ~none:(Option.map (fun model -> Model_profile.Followed model) (Model_profile.settings ~project:from).default_choice)
       ~some:Option.some
       (Model_profile.standing ~project:from session))

let key_state ~project =
  match Model_profile.anthropic_key ~project with Some _ -> Protocol.Key_available | None -> Protocol.Key_required

let offered ~project = Offers.refreshed ~anthropic_key:(Model_profile.anthropic_key ~project)

let pick ~project session model = Model_profile.choose ~project session (Some model)

let pickable ~project session =
  let ({ profiles; offered; _ } : Protocol.project_models) = Model_profile.settings ~project in
  let offered = Option.value ~default:{ Protocol.claude = []; codex = []; anthropic = [] } offered in
  let current = current ~project session in
  let own, others =
    List.partition
      (fun profile -> List.exists (fun current -> Model_file.equal_source (Model_file.source current) (Model_file.source profile)) (Option.to_list current))
      profiles
  in
  let candidates (profile : Protocol.configured_model) =
    let each models pick = List.map (fun ({ model; name; _ } : Protocol.offered_model) -> { Model_name.code = model; name; pick = pick model }) models in
    let itself code = [ { Model_name.code; name = code; pick = profile } ] in
    match profile with
    | Claude_model { model } -> each offered.claude (fun model -> Protocol.Claude_model { model }) @ itself model
    | Codex_model { model; effort } -> each offered.codex (fun model -> Protocol.Codex_model { model; effort }) @ itself model
    | Anthropic_model { model } ->
        each (match offered.anthropic with [] -> offered.claude | listed -> listed) (fun model -> Protocol.Anthropic_model { model }) @ itself model
    | Brand_model { model; _ } | Openai_model { model; _ } -> itself model
    | Command_model { command; _ } -> itself (Filename.basename command)
    | Replay_model { script } -> itself (Filename.remove_extension (Filename.basename script))
  in
  List.concat_map candidates (Option.to_list current @ own @ others)

let brand_key_state ~project brand =
  match Model_profile.brand_key ~project brand with Some _ -> Protocol.Key_available | None -> Protocol.Key_required

let endpoint_key_state ~project =
  match Model_profile.openai_key ~project with Some _ -> Protocol.Key_available | None -> Protocol.Key_required

let turn_selection ~project session =
  match Model_profile.choice ~project session with
  | Some _ -> Option.map (fun model -> `Chat model) (Result.to_option (read_for ~project (Some session)))
  | None -> Option.bind (Model_profile.managed ~project) (fun _ -> Option.map (fun model -> `Project model) (Result.to_option (read ~project)))

let actions model =
  match model.provider with
  | Plan (Codex _) -> [ Protocol.Review_working_tree ]
  | Plan (Command _ | Claude _) | Key (Anthropic _ | Openai _ | Replay _ | Absent) -> []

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
        agents =
          List.map
            (fun (agent : agent) : Protocol.callable_agent ->
              {
                name = agent.name;
                brand = agent.brand;
                label = agent.label;
                runs =
                  (match agent.model.provider with
                  | Plan (Claude _) -> Runs_as_you { program = "Claude Code" }
                  | Plan (Codex _) -> Runs_as_you { program = "Codex" }
                  | Plan (Command { command; _ }) -> Runs_as_you { program = Filename.basename command }
                  | Key (Anthropic _ | Openai _ | Replay _ | Absent) -> Runs_with_key);
              })
            (agents ~project);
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

let stepped cue effort =
  match cue with
  | Asking _ -> effort
  | Planning _ | Doing _ | Widget _ -> Derived.Word.said Request.Messages.effort_to_json Medium
  | Critiquing _ | Resolving _ | Arranging _ -> Derived.Word.said Request.Messages.effort_to_json Low

let name ?cue t =
  match t.provider with
  | Plan (Command { command; args; _ }) -> Trust.shown (command :: args)
  | Plan (Claude claude) -> Trust.shown (Claude.shown claude)
  | Plan (Codex { model; effort; off = _ }) ->
      Trust.shown
        (("codex" :: "app-server" :: Option.fold ~none:[] ~some:(fun model -> [ "--model"; model ]) model)
        @ [ "--effort"; Option.fold ~none:effort ~some:(fun cue -> stepped cue effort) cue ])
  | Key (Anthropic { model; _ }) -> model
  | Key (Openai { base_url; model; _ }) -> model ^ " at " ^ base_url
  | Key (Replay { script; _ }) -> "replay " ^ Filename.basename script
  | Key Absent -> "none"

let chosen t =
  match t.provider with
  | Plan (Codex { model; _ }) -> Option.value ~default:"codex" model
  | Plan (Command { command; _ }) -> Filename.basename command
  | Plan (Claude claude) -> Option.value ~default:(Filename.basename (Claude.program claude)) (Claude.model claude)
  | Key (Anthropic { model; _ } | Openai { model; _ }) -> model
  | Key (Replay { stepped; script; _ }) -> Option.value ~default:("replay " ^ Filename.basename script) stepped
  | Key Absent -> "none"

let absent = { provider = Key Absent; tape = None; cwd = None }
let working_in t ~folder = { t with cwd = Some folder }
let without_skills t names =
  match t.provider with
  | Plan (Codex codex) -> { t with provider = Plan (Codex { codex with off = names }) }
  | Plan (Claude claude) -> { t with provider = Plan (Claude (Claude.without_skills claude names)) }
  | Plan (Command _) | Key (Anthropic _ | Openai _ | Replay _ | Absent) -> t

type chat_transport = Native | Hosted

let runtime model =
  match model.provider with
  | Plan (Codex _) -> Some Native_session.Codex
  | Plan (Claude _) -> Some Native_session.Claude_code
  | Plan (Command _) | Key (Anthropic _ | Openai _ | Replay _ | Absent) -> None

let own_tools model =
  Option.fold ~none:Lwt.return_none
    ~some:(fun (runtime, program) ->
      Option.fold ~none:Lwt.return_none
        ~some:(fun installed -> 
          Lwt.bind (Runtimes.Installed.version installed) (fun version ->
              Option.fold ~none:Lwt.return_none ~some:(Runtimes.Own_tools.fit installed) (Option.bind version (fun version -> Runtimes.Own_tools.recent runtime ~version))))
        (Runtimes.Installed.of_program program))
    (match model.provider with
    | Plan (Codex _) -> Some (Native_session.Codex, "codex")
    | Plan (Claude claude) -> Some (Claude_code, Claude.program claude)
    | Plan (Command _) | Key (Anthropic _ | Openai _ | Replay _ | Absent) -> None)

let backing model =
  match model.provider with
  | Plan (Claude _) -> Backing.claude ()
  | Plan (Codex _) -> Backing.codex ()
  | Plan (Command _) -> Backing.Plan Program
  | Key (Anthropic _ | Openai _ | Replay _ | Absent) -> Backing.api

let chat_transport model = Option.fold ~none:Hosted ~some:(fun _ -> Native) (runtime model)

let named t chosen =
  match t.provider with
  | Key (Anthropic anthropic) -> { t with provider = Key (Anthropic { anthropic with model = chosen }) }
  | Key (Openai _) when String.starts_with ~prefix:"claude-" chosen -> t
  | Key (Openai openai) -> { t with provider = Key (Openai { openai with model = chosen }) }
  | Plan (Codex _) when String.starts_with ~prefix:"claude-" chosen -> t
  | Plan (Codex codex) -> { t with provider = Plan (Codex { codex with model = Some chosen }) }
  | Plan (Command { command; args; speaks }) ->
      let rec swapped = function "--model" :: _ :: rest -> Some ("--model" :: chosen :: rest) | arg :: rest -> Option.map (List.cons arg) (swapped rest) | [] -> None in
      { t with provider = Plan (Command { command; args = Option.value ~default:args (swapped args); speaks }) }
  | Plan (Claude claude) -> { t with provider = Plan (Claude (Claude.named claude chosen)) }
  | Key (Replay replay) -> { t with provider = Key (Replay { replay with stepped = Some chosen }) }
  | Key Absent -> t

let words (message : Llm.message) = String.concat "" (List.map (function Llm.Text text -> text | Image _ -> "") message.parts)

let content ~project (message : Llm.message) =
  let blocks =
    List.concat_map
      (function
        | Llm.Image { media; data } -> [ `Image (Streaming.Block.image ~media data) ]
        | Text text ->
            List.map
              (function
                | Design.Shot.Words text -> `Words text
                | Shown id -> (
                    match In_channel.with_open_bin (Design.Shot.path ~project id) In_channel.input_all with
                    | exception Sys_error _ -> `Gone ("(the shot " ^ Design.Shot.Id.to_string id ^ " is no longer kept)")
                    | png -> `Image (Streaming.Block.image ~media:"image/png" (Base64.encode_string png))))
              (Design.Shot.pieces text))
      message.parts
  in
  match (message.role, List.exists (function `Image _ | `Gone _ -> true | `Words _ -> false) blocks) with
  | Assistant, _ | User, false -> Streaming.Block.Words (words message)
  | User, true ->
      Blocks (List.filter_map (function `Words "" -> None | `Words text | `Gone text -> Some (Streaming.Block.text text) | `Image block -> Some block) blocks)

type conversation = { system : Streaming.Block.t list; messages : Streaming.Block.message list }

let conversation ~project ?stable ~varying history =
  let cached text = Streaming.Block.text ~cached:Streaming.Block.ephemeral text in
  let spoken text = match text with "" -> None | text -> Some text in
  let last = List.length history - 1 in
  let blocks = function Streaming.Block.Blocks blocks -> blocks | Words "" -> [] | Words text -> [ Streaming.Block.text text ] in
  {
    system = List.map cached (Option.to_list (spoken (Option.value ~default:varying stable)));
    messages =
      List.mapi
        (fun index (message : Llm.message) ->
          {
            Streaming.Block.role = Streaming.Block.role message.role;
            content =
              (match ((match (index = last, index) with true, _ -> `Last | false, 0 -> `First | false, _ when index = last - 1 -> `Stable | false, _ -> `Between), words message) with
              | `Last, _ ->
                  Option.fold ~none:(content ~project message)
                    ~some:(fun _ -> Streaming.Block.Blocks (Option.to_list (Option.map Streaming.Block.text (spoken varying)) @ blocks (content ~project message)))
                    stable
              | _, "" -> Words ""
              | (`First | `Stable), text -> Blocks [ cached text ]
              | `Between, text -> Blocks [ Streaming.Block.text text ]);
          })
        history;
  }

let longest = 16000

let cache_life t = match t.provider with Key (Anthropic _ | Openai _ | Replay _ | Absent) | Plan (Claude _ | Codex _ | Command _) -> 300.

(** How a helper's turns reach its model: on a key, or on a plan login with a development build's evidence. *)
type runs = Keyed of key | Planned of { plan : plan; development : Build.development }

type helper = { model : t; runs : runs }

let helper build t =
  match (t.provider, build) with
  | Key key, (Build.Release | Development _) -> Ok { model = t; runs = Keyed key }
  | Plan plan, Development development -> Ok { model = t; runs = Planned { plan; development } }
  | Plan (Command _ | Claude _ | Codex _), Release -> Error (`Model Protocol.Helpers_need_key)

let helping helper = helper.model

type worker = Own of { model : t; runtime : Native_session.runtime } | Helped of helper

let worker build t = Option.fold ~none:(Result.map (fun helper -> Helped helper) (helper build t)) ~some:(fun runtime -> Ok (Own { model = t; runtime })) (runtime t)
let working = function Own { model; _ } -> model | Helped helper -> helping helper

let helpers_need_key =
  "TeaIDE's own helpers, like the widget maker, need an API key or another model provider. With Claude Max, Ultra or Team, a key is already paid for: Claude Console → API Keys."

let failed : Streaming.Failure.t -> Protocol.model_fault =
  let runtime_of : Streaming.Failure.runtime -> Protocol.brought_runtime = function Claude_code -> Runtime_claude_code | Codex -> Runtime_codex in
  function
  | Usage_limit { runtime; resets } -> Usage_limit { runtime = runtime_of runtime; resets = Option.map Streaming.Failure.Reset.said resets }
  | Signed_out runtime -> Signed_out { runtime = runtime_of runtime }
  | Outdated { runtime; version; needed } -> Runtime_outdated { runtime = runtime_of runtime; version; needed }
  | Overloaded -> Overloaded
  | Unknown message -> Provider_failed { message }

let in_their_language =
  "Write everything the person reads in the language of their latest message, whatever language earlier messages, \
   these instructions or any standing preference use."

let turn t ~cue ?stable ?(heard = ignore) ?control ?action ?tools ?chat ~limit ~system history =
  let varying = match String.length system with 0 -> in_their_language | _ -> system ^ "\n\n" ^ in_their_language in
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
  let taped tape (answer : answer) =
    let recorded =
      {
        Recording.reply = Some answer.reply.text;
        thinking = (match answer.thinking with "" -> None | thinking -> Some thinking);
        input = Some answer.reply.usage.input;
        output = Some answer.reply.usage.output;
        cached = Some answer.reply.usage.cached;
        written = Some answer.reply.usage.written;
        counted = (match answer.counted with Reported -> None | Estimated -> Some Estimated);
        wait = None;
        estimated = Some { input = prompted; output = estimated answer.reply.text };
        model = Some (name t);
      }
    in
    let put index turns =
      let turns = Option.value ~default:[] turns in
      Some (match index < List.length turns with true -> List.mapi (fun at turn -> if at = index then recorded else turn) turns | false -> turns @ [ recorded ])
    in
    let entered named ~fresh update entries =
      let entries = Option.value ~default:[] entries in
      Some
        (match List.exists named entries with
        | true -> List.map (fun entry -> if named entry then update entry else entry) entries
        | false -> entries @ [ update fresh ])
    in
    let arranged words = entered (fun (entry : Recording.arranged) -> entry.words = Some words) ~fresh:{ words = Some words; turns = None } (fun entry -> { entry with turns = put told entry.turns }) in
    let goal_entered goal = entered (fun (entry : Recording.goal) -> entry.goal = Some goal) ~fresh:{ goal = Some goal; planner = None; parts = None } in
    let placed (script : Recording.t) =
      match cue with
      | Planning { goal } -> { script with goals = goal_entered goal (fun entry -> { entry with planner = put told entry.planner }) script.goals }
      | Doing { goal; part; round } ->
          let done_ (entry : Recording.part) = match round with 0 -> { entry with turns = put told entry.turns } | _ -> { entry with again = put told entry.again } in
          let parted = entered (fun (entry : Recording.part) -> entry.part = Some part) ~fresh:{ part = Some part; turns = None; again = None } done_ in
          { script with goals = goal_entered goal (fun entry -> { entry with parts = parted entry.parts }) script.goals }
      | Widget { wish } ->
          let asked = List.length (List.filter (fun (message : Llm.message) -> message.role = User) history) - 1 in
          {
            script with
            widgets =
              entered (fun (entry : Recording.made) -> entry.widget = Some wish) ~fresh:{ widget = Some wish; turns = None } (fun entry -> { entry with turns = put asked entry.turns }) script.widgets;
          }
      | Asking { question } ->
          {
            script with
            questions =
              entered
                (fun (entry : Recording.question) -> entry.question = Some question)
                ~fresh:{ question = Some question; turns = None }
                (fun entry -> { entry with turns = put told entry.turns })
                script.questions;
          }
      | Arranging { words } -> { script with arrangements = arranged words script.arrangements }
      | Resolving { words } -> { script with resolutions = arranged words script.resolutions }
      | Critiquing { subject } ->
          {
            script with
            critiques =
              entered
                (fun (entry : Recording.critiqued) -> entry.subject = Some subject)
                ~fresh:{ subject = Some subject; turns = None }
                (fun entry -> { entry with turns = put told entry.turns })
                script.critiques;
          }
    in
    let script = match Yojson.Safe.from_file tape with json -> Some json | exception (Sys_error _ | Yojson.Json_error _) -> None in
    let heard = Option.bind script (fun script -> Result.to_option (Derived.read Recording.of_json script)) in
    let ours = Recording.to_json (placed (Option.value ~default:Recording.empty heard)) in
    let fresh = tape ^ ".part" in
    try
      Out_channel.with_open_bin fresh (fun channel ->
          Out_channel.output_string channel
            (Yojson.Safe.pretty_to_string (Option.fold ~none:(ours :> Yojson.Safe.t) ~some:(Derived.merged ~own:Recording.own ours) script) ^ "\n"));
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
    | Refused category, _ -> Error (`Model (Protocol.Declined { category }))
    | Failed failure, _ -> Error (`Model (failed failure))
    | Coming, _ -> Error (`Model (Protocol.Answer_garbled { report = "the reply ended before the model finished" }))
  in
  let spoken ~command ~argv ~environment ~prompt speaks =
    Lwt.catch
      (fun () ->
        let process = Lwt_process.open_process_full ?cwd:t.cwd ~env:environment (command, Array.of_list argv) in
        let stderr = Runtimes.Last_words.heard ~name:command process#stderr in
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
              Lwt.bind (Lwt.both process#status (Runtimes.Last_words.said stderr)) (fun (status, said) ->
              Lwt.map
                (fun (_ : Unix.process_status) ->
                  match (status, printed) with
                  | Unix.WEXITED 0, `Plain output ->
                      Ok { reply = { Llm.text = output; usage = { Llm.unused with input = estimated prompt; output = estimated output } }; counted = Estimated; thinking = ""; cost = None }
                  | Unix.WEXITED 0, `Streamed reply -> (
                      match streamed reply with
                      | Error (`Model (Protocol.Answer_garbled _)) -> Error (`Model (Protocol.Answer_garbled { report = command ^ " ended its stream without a result" }))
                      | other -> other)
                  | Unix.WEXITED code, _ -> Error (`Model (Protocol.Command_exited { command; code; said = (match said with [] -> None | said -> Some (String.concat "\n" said)) }))
                  | (Unix.WSIGNALED signal | Unix.WSTOPPED signal), _ -> Error (`Model (Protocol.Command_killed { command; signal })))
                process#close))
        in
        Lwt.on_cancel answered (fun () -> process#terminate);
        answered)
      (function
        | Lwt.Canceled -> Lwt.fail Lwt.Canceled
        | problem -> Lwt.return_error (`Model (Protocol.Request_failed { report = command ^ ": " ^ Printexc.to_string problem })))
  in
  let posted ~url ~headers ~parsed body =
    let stopped = Atomic.make false in
    let request = Yojson.Basic.to_string body in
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
          | `Model (fault : Protocol.model_fault) -> Yojson.Basic.to_string (Protocol.model_fault_to_json fault)
          | _ -> "")
        result)
  @@
  let broken (runtime : Protocol.brought_runtime) ~named ~program problem =
    let fault fault = Lwt.return_error (`Model fault) in
    match problem with
    | Runtimes.Problem.Told report -> fault (Protocol.Request_failed { report = named ^ ": " ^ report })
    | Ended { status; said } -> (
        match Runtimes.Installed.of_program program with
        | None -> fault (Protocol.Runtime_missing { runtime })
        | Some installed ->
            Lwt.bind (Runtimes.Installed.version installed)
              (fun version ->
                Printf.eprintf "teaide: %s %s at %s ended before it answered: %s\n%!" named (Option.value ~default:"(version unknown)" version) (Runtimes.Installed.path installed)
                  (Runtimes.Problem.words problem);
                fault
                  (Protocol.Runtime_closed
                     { runtime; version; code = (match status with WEXITED code -> Some code | WSIGNALED _ | WSTOPPED _ -> None); said })))
  in
  let unstarted runtime ~named = function
    | Lwt.Canceled -> Lwt.fail Lwt.Canceled
    | Unix.Unix_error (EAGAIN, _, _) ->
        broken runtime ~named ~program:""
          (Runtimes.Problem.Told "it did not start: the machine this chat runs on allows no more processes. Close projects you do not use there, or raise its limit, then send again.")
    | problem -> broken runtime ~named ~program:"" (Told (Printexc.to_string problem))
  in
  let served (chat : chat) =
    (match chat.servers with
    | Kept_off -> "ours only"
    | Theirs { folder = Trusted; _ } -> "their servers"
    | Theirs { folder = Untrusted; _ } -> "their servers, not the folder's"
    | Theirs { folder = Strangers; _ } -> "their servers, nothing of the folder's")
    ^ match chat.own with Shut -> "" | Open _ -> ", its own tools"
  in
  let codex ~model ~effort ~off way =
      let cwd = Option.value ~default:(Sys.getcwd ()) t.cwd in
          let next = match way with `Chat (chat : chat) -> Native_session.towards Codex chat.next | `Helper _ -> Native_session.Opening in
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
                let lead = match (next, way) with Native_session.Opening, _ | _, `Helper _ -> system | (Continuing _ | Branching _), `Chat _ -> varying in
                Prompt { text = String.concat "\n\n" (List.filter (( <> ) "") [ lead; Claude.transcript history ]); images }
          in
          let thread =
            match (next, way) with
            | Opening, `Chat _ -> Runtimes.Codex_server.Fresh Kept
            | Opening, `Helper development -> Fresh (Ephemeral development)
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
          let distrusted =
            match way with
            | `Chat { servers = Theirs { folder = Strangers; _ }; _ } -> [ "-c"; Printf.sprintf "projects={%s={trust_level=\"untrusted\"}}" (Yojson.Basic.to_string (string_to_json cwd)) ]
            | `Chat _ | `Helper _ -> []
          in
          let opened () = Runtimes.Codex_server.opened (Runtimes.Wire.spawned ~cwd ~name:"codex" "codex" ("app-server" :: disabled @ distrusted)) in
          let ran =
            match way with
            | `Helper _ ->
                Lwt.bind (opened ()) (function
                  | Error report -> Lwt.return_error report
                  | Ok server ->
                      Lwt.finalize
                        (fun () ->
                          Lwt.map
                            (Result.map (fun (turned : Runtimes.Codex_server.turned) -> turned.reply))
                            (Runtimes.Codex_server.turn server (settings tools) ~thread ~operation ~heard ~control:(Option.value ~default:ignore control)))
                        (fun () -> Runtimes.Codex_server.closed server))
            | `Chat chat ->
                let relay = ref tools in
                Runtimes.Live.using chat.live ~chat:chat.conversation
                  {
                    runtime = Codex;
                    started_with = String.concat " " ([ "codex"; Option.value ~default:"" model; effort; cwd; served chat ] @ off);
                    session = (match next with Continuing place -> Some place.session | Opening | Branching _ -> None);
                  }
                  ~start:(fun () ->
                    Lwt.bind (chat.tools ()) (function
                      | Error report -> Lwt.return_error (Runtimes.Problem.Told report)
                      | Ok (tools, closing) ->
                          relay := Some tools;
                          Lwt.bind (opened ()) (function
                            | Error report -> Lwt.map (fun () -> Error report) (closing ())
                            | Ok server -> Lwt.return_ok (Runtimes.Live.Codex server, closing))))
                  (function
                    | Claude _ -> Lwt.return_error (Runtimes.Problem.Told "The chat's live process is Claude Code's, not Codex's.")
                    | Codex server ->
                        Lwt.map
                          (fun turned ->
                            Result.bind turned (fun (turned : Runtimes.Codex_server.turned) ->
                                Result.map
                                  (fun session ->
                                    chat.settled { runtime = Codex; session; mark = turned.turn };
                                    (turned.reply, session))
                                  (Option.to_result ~none:(Runtimes.Problem.Told "Codex named no thread.") (Native_session.Id.of_string turned.thread))))
                          (Runtimes.Codex_server.turn ~servers:chat.servers ~own:chat.own server (settings !relay) ~thread ~operation ~heard ~control:(Option.value ~default:ignore control)))
          in
          Lwt.catch
            (fun () -> Lwt.bind ran (function Ok reply -> Lwt.return (streamed reply) | Error problem -> broken Runtime_codex ~named:"Codex" ~program:"codex" problem))
            (unstarted Runtime_codex ~named:"Codex")
  in
  let claude_turn claude way =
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
      match way with
      | `Helper development ->
          let run = Claude.run claude ~development ~folder ~environment:(Unix.environment ()) ?stable ~system:varying history in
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
      | `Chat (chat : chat) ->
          let next = Native_session.towards Claude_code chat.next in
          let prompt, lead = match stable with Some stable -> (stable, varying) | None -> (varying, "") in
          let cost = ref None in
          let ran =
            Runtimes.Live.using chat.live ~chat:chat.conversation
              {
                runtime = Claude_code;
                started_with = String.concat " " (Claude.shown claude @ [ Option.value ~default:"" t.cwd; served chat ] @ Claude.off claude);
                session = (match next with Continuing place -> Some place.session | Opening | Branching _ -> None);
              }
              ~start:(fun () ->
                Lwt.bind (chat.tools ()) (function
                  | Error report -> Lwt.return_error (Runtimes.Problem.Told report)
                  | Ok (tools, closing) ->
                      let session =
                        match next with
                        | Opening -> Claude.Opening (Native_session.Id.fresh ())
                        | Continuing place -> Resuming place.session
                        | Branching place -> Forking { parent = place.session; at = place.mark; session = Native_session.fresh_fork ~parent:place }
                      in
                      let servers =
                        match chat.servers with
                        | Kept_off -> Claude.Ours_only
                        | Theirs { folder = Trusted; _ } -> Theirs
                        | Theirs { folder = Untrusted | Strangers; _ } -> Theirs_barring (List.map fst (Claude.Repository.servers (Option.value ~default:(Sys.getcwd ()) t.cwd)))
                      in
                      let live = Claude.live claude ~folder ~settings:(match chat.servers with Theirs { folder = Strangers; _ } -> Persons_own | Kept_off | Theirs { folder = Trusted | Untrusted; _ } -> Folders_too) ~environment:(Unix.environment ()) ~system:prompt ~servers ~hands:(match chat.own with Shut -> Skills_only | Open { secret; fixed; _ } -> Its_own { secret; fixed }) ~tools:(tools.command, tools.args) session in
                      written live.prefix;
                      let wire = Runtimes.Wire.spawned ?cwd:t.cwd ~environment:live.environment ~name:"claude" (Claude.program claude) (List.tl live.argv) in
                      Lwt.return_ok (Runtimes.Live.Claude (Runtimes.Claude_live.opened wire), closing)))
              (function
                | Codex _ -> Lwt.return_error (Runtimes.Problem.Told "The chat's live process is Codex's, not Claude Code's.")
                | Claude process ->
                    Lwt.map
                      (fun turned ->
                        Result.bind turned (fun (turned : Runtimes.Claude_live.turned) ->
                            cost := turned.cost;
                            Result.map
                              (fun session ->
                                (match turned.mark with "" -> () | mark -> chat.settled { runtime = Claude_code; session; mark });
                                (turned.reply, session))
                              (Option.to_result ~none:(Runtimes.Problem.Told "Claude Code named no session.") (Native_session.Id.of_string turned.session))))
                      (Runtimes.Claude_live.turn ~servers:chat.servers ~own:chat.own process
                         (List.filter (fun (message : Llm.message) -> message.parts <> [ Text "" ]) ({ Llm.role = User; parts = [ Text lead ] } :: history))
                         ~heard ~control:(Option.value ~default:ignore control)))
          in
          Lwt.catch
            (fun () ->
              Lwt.bind ran (function
                | Ok reply -> Lwt.return (Result.map (fun (said : answer) -> { said with cost = !cost }) (streamed reply))
                | Error problem -> broken Runtime_claude_code ~named:"Claude Code" ~program:(Claude.program claude) problem))
            (unstarted Runtime_claude_code ~named:"Claude Code")
  in
  match (chat, t.provider) with
  | Some chat, Plan (Claude claude) -> claude_turn claude (`Chat chat)
  | Some chat, Plan (Codex { model; effort; off }) -> codex ~model ~effort:(stepped cue effort) ~off (`Chat chat)
  | Some _, Plan (Command { command; args; speaks }) ->
      spoken ~command ~argv:(command :: args) ~environment:(Unix.environment ()) ~prompt:(system ^ "\n\n" ^ Claude.transcript history) speaks
  | None, (Plan _ | Key _) | Some _, Key _ -> (
      match helper Build.current t with
      | Error (`Model (_ : Protocol.model_setup)) -> Lwt.return_error (`Model Protocol.Helper_on_plan)
      | Ok { runs = Planned { plan = Claude claude; development }; _ } -> claude_turn claude (`Helper development)
      | Ok { runs = Planned { plan = Codex { model; effort; off }; development }; _ } -> codex ~model ~effort:(stepped cue effort) ~off (`Helper development)
      | Ok { runs = Planned { plan = Command { command; args; speaks }; development = _ }; _ } ->
          spoken ~command ~argv:(command :: args) ~environment:(Unix.environment ()) ~prompt:(system ^ "\n\n" ^ Claude.transcript history) speaks
      | Ok { runs = Keyed (Replay { goals; questions; widgets; arrangements; resolutions; critiques; received; stepped; _ }); _ } -> (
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
                   (let said = List.filter (fun (message : Llm.message) -> message.role = User) history in
                    let first messages = Option.fold ~none:"" ~some:words (List.nth_opt messages 0) in
                    Yojson.Basic.to_string
                      (received_to_json
                         {
                           cue = label;
                           model = stepped;
                           system;
                           prompt = first said;
                           last = first (List.rev said);
                           images =
                             List.concat_map
                               (fun (message : Llm.message) ->
                                 List.filter_map (function Llm.Image { media; data } -> Some { media; bytes = String.length data * 3 / 4 } | Text _ -> None) message.parts)
                               history;
                           estimated = { input = prompted; output = Result.fold ~ok:(fun (turn : turn) -> estimated turn.reply) ~error:(fun _ -> 0) answered };
                         })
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
      | Ok { runs = Keyed Absent; _ } -> Lwt.return_error (`Model (Protocol.Request_failed { report = "No model is set up for this project." }))
      | Ok { runs = Keyed (Anthropic { model; key; project }); _ } ->
          let { system; messages } = conversation ~project ?stable ~varying history in
          posted ~url:"https://api.anthropic.com/v1/messages"
            ~headers:[ "content-type: application/json"; "anthropic-version: 2023-06-01"; "anthropic-beta: server-side-fallback-2026-07-01"; "x-api-key: " ^ key ]
            ~parsed:Streaming.Messages.parsed
            (Request.Messages.to_json
               {
                 model;
                 max_tokens = max 1 (min longest limit);
                 stream = true;
                 thinking = { type_ = Adaptive; display = Summarized };
                 output_config = { effort = (match cue with Widget _ -> Medium | Critiquing _ | Resolving _ -> Low | Planning _ | Doing _ | Asking _ | Arranging _ -> High) };
                 fallbacks = (match String.starts_with ~prefix:"claude-haiku" model with true -> None | false -> Some Default);
                 cache_control = Streaming.Block.ephemeral;
                 system;
                 messages;
               })
      | Ok { runs = Keyed (Openai { base_url; model; key }); _ } ->
          let message (message : Llm.message) =
            let images = List.filter_map (function Llm.Image { media; data } -> Some ("data:" ^ media ^ ";base64," ^ data) | Text _ -> None) message.parts in
            {
              Request.Completions.role = (match message.role with User -> User | Assistant -> Assistant);
              content =
                (match images with
                | [] -> Words (words message)
                | _ :: _ ->
                    Parts
                      (Said { type_ = Text; text = words message }
                      :: List.map (fun url -> Request.Completions.Shown { type_ = Image_url; image_url = { url } }) images));
            }
          in
          posted
            ~url:((match String.ends_with ~suffix:"/" base_url with true -> String.sub base_url 0 (String.length base_url - 1) | false -> base_url) ^ "/chat/completions")
            ~headers:("content-type: application/json" :: Option.fold ~none:[] ~some:(fun key -> [ "authorization: Bearer " ^ key ]) key)
            ~parsed:Streaming.Chat_completions.parsed
            (Request.Completions.to_json
               {
                 model;
                 max_tokens = max 1 (min longest limit);
                 stream = true;
                 stream_options = { include_usage = true };
                 messages = { role = System; content = Words system } :: List.map message history;
               }))

let adopted ~from ~into =
  let target = Model_profile.project_file into in
  match (Sys.file_exists target, Option.bind (Model_profile.read (Model_profile.project_file from)) (fun json -> Option.map (fun file -> (file, json)) (Model_file.read json))) with
  | true, _ | false, None -> Ok ()
  | false, Some ((file : Model_file.t), json) ->
      let anchored =
        Option.fold ~none:json
          ~some:(fun script -> Derived.merged ~own:[] (Model_file.to_json { Model_file.empty with script = Some (Filename.concat from script) }) json)
          (Option.bind file.script (fun script -> if Filename.is_relative script then Some script else None))
      in
      let key = Model_profile.local_file ~project:from "anthropic-key" in
      let carried_key =
        match (Sys.file_exists key, Sys.file_exists (Model_profile.local_file ~project:into "anthropic-key")) with
        | true, false -> Model_profile.write (Model_profile.local_file ~project:into "anthropic-key") (In_channel.with_open_bin key In_channel.input_all)
        | true, true | false, (true | false) -> Ok ()
      in
      Result.bind carried_key (fun () -> Model_profile.write target (Yojson.Safe.pretty_to_string anchored ^ "\n"))
