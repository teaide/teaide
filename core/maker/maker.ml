open Lwt.Syntax

module Tree = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type card = {
    kind : string option; [@option]
    title : string option; [@option]
    subtitle : string option; [@option]
    label : string option; [@option]
    text : string option; [@option]
    body : Derived.Foreign.t option; [@option]
  }
  [@@deriving of_json]

  type binding = { key : string option [@option] } [@@deriving of_json]

  type control = {
    body : Derived.Foreign.t option; [@option]
    keys : Derived.Foreign.t list option; [@option]
  }
  [@@deriving of_json]

  let members json =
    match Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) json with
    | Ok (Derived.Keyed.Keyed children) -> children
    | Error _ -> []
end

module Trial = struct
  type t =
    | Fine
    | Rendered
    | Awaits_person
    | Unfed
    | Garbled of string
    | Failing of string
    | Empty of string
    | Silent of string list
    | Unseen
    | Overdue of int

  type hands = Controls | No_controls

  let judged ~(sources : (string * Widgets.Host.answer) list) ~hands tree =
    let rec seen (json : Yojson.Safe.t) =
      let joined values = String.concat ": " (List.filter_map (fun value -> Option.bind value (function "" -> None | text -> Some text)) values) in
      match json with
      | `List [ `String ("Notification" | "Callout" | "EmptyState" as tag); node ] -> (
          match (tag, Derived.read Tree.card_of_json node) with
          | "Notification", Ok { kind = Some "Error"; title; subtitle; _ } -> [ `Error (joined [ title; subtitle ]) ]
          | "Callout", Ok { kind = Some "Error"; label; body; _ } ->
              `Error (Option.value ~default:"" label) :: Option.fold ~none:[] ~some:(fun value -> seen (Derived.Foreign.given value)) body
          | "EmptyState", Ok { title; text; _ } -> [ `Empty (joined [ title; text ]) ]
          | _ -> seen node)
      | `List items -> List.concat_map seen items
      | value -> List.concat_map (fun (_, child) -> seen (Derived.Foreign.given child)) (Tree.members value)
    in
    let found = seen tree in
    let errors = List.filter_map (function `Error text -> Some text | `Empty _ -> None) found in
    let contains piece whole =
      let n = String.length piece in
      let rec at i = i + n <= String.length whole && (String.sub whole i n = piece || at (i + 1)) in
      at 0
    in
    let silent = List.filter_map (function source, Widgets.Host.Unanswered -> Some source | _, (Gave_items | Gave_none | Gave_state) -> None) sources in
    let given =
      match List.map snd sources with
      | [] -> `No_sources
      | answers when List.mem Widgets.Host.Gave_items answers -> `Data
      | answers when List.mem Widgets.Host.Gave_none answers -> `Nothing
      | answers when List.mem Widgets.Host.Gave_state answers -> `Data
      | _ :: _ -> `Nothing
    in
    match (List.find_opt (contains "did not fit") errors, errors, List.find_map (function `Empty text -> Some text | `Error _ -> None) found, given, silent, hands) with
    | Some garbled, _, _, _, _, _ -> Garbled garbled
    | None, first :: _, _, _, _, _ -> Failing first
    | None, [], Some empty, `Data, _, _ -> Empty empty
    | None, [], _, `Nothing, _, Controls -> Awaits_person
    | None, [], _, (`Data | `Nothing), _ :: _, _ -> Silent silent
    | None, [], _, `Nothing, [], No_controls -> Unfed
    | None, [], _, `No_sources, _, _ -> Rendered
    | None, [], None, `Data, [], _ -> Fine

  let retry = function
    | Fine | Rendered | Awaits_person | Unfed | Silent _ | Unseen | Overdue _ -> None
    | Garbled line ->
        Some
          ("The widget ran against the live integrations and its data did not fit: " ^ line
         ^ ". Decode a typed answer only with its typed calls (nameLive, nameOnce) and the types they give, never with a decoder of your own; decode an untyped one only by the fields its doc's example answer or the pattern \"A figure from an untyped answer\" shows.")
    | Failing shown ->
        Some ("The widget ran against the live integrations and shows an error on its first data: " ^ shown ^ ". Check the arguments of its calls against the integration's tools.")
    | Empty shown ->
        Some
          ("The widget ran against the live integrations and shows its empty state although data came: " ^ shown
         ^ ". Check the arguments (paths, patterns, filters) and that the view reads the part of the answer that holds the items.")

  let describe = function
    | Fine -> "it ran against the live integrations and drew their data"
    | Rendered -> "the widget rendered"
    | Awaits_person -> "it is live and waits for the person's first action"
    | Unfed -> "it is live and has no data yet"
    | Unseen -> "what it shows could not be seen"
    | Overdue seconds -> Printf.sprintf "its first screen did not come within %d seconds" seconds
    | Garbled line -> "on live data, the data did not fit: " ^ line
    | Failing shown -> "on live data, it shows an error: " ^ shown
    | Empty shown -> "on live data, it shows its empty state: " ^ shown
    | Silent sources -> "these sources had not answered yet: " ^ String.concat ", " sources
end

module Check = struct
  type 'seen t = Checking of { waited : float } | Seen of 'seen | Overdue of { limit : float }
  type 'seen signal = Saw of 'seen | Waited of float

  let begun = Checking { waited = 0. }

  let next ~limit check signal =
    match (check, signal) with
    | (Seen _ | Overdue _), _ -> check
    | Checking _, Saw seen -> Seen seen
    | Checking { waited }, Waited more when waited +. more >= limit -> Overdue { limit }
    | Checking { waited }, Waited more -> Checking { waited = waited +. Float.max 0. more }
end

module Kernel = struct
  type t = { module_name : string; instead : string }

  let missing (failure : Protocol.widget_failure) =
    let contains piece whole =
      let n = String.length piece in
      let rec at i = i + n <= String.length whole && (String.sub whole i n = piece || at (i + 1)) in
      at 0
    in
    match failure with
    | Compile_failed { report } | Misshaped { report } ->
        List.find_map
          (fun (module_name, instead) ->
            match
              List.exists
                (fun piece -> contains piece report)
                (if module_name = "Task" then [ "Elm.Kernel.Task." ]
                 else [ module_name ^ ".elm"; "Elm.Kernel." ^ module_name ^ "."; "import " ^ module_name; "`" ^ module_name ^ "`"; "`" ^ module_name ^ "." ])
            with
            | true -> Some { module_name; instead }
            | false -> None)
          [
            ( "Time",
              "Its clock is `Widget.every ms msg body` (a message every ms milliseconds, at least 33) or `Widget.onFrame msg body` (a message each frame the screen draws); count the ticks in the model for the time that passed." );
            ( "Browser",
              "Its program is `Live.program`; each frame is `Widget.onFrame msg body`, keys are `Widget.keys`, and the pointer on a canvas is `Canvas.onPointer`." );
            ("Process", "A delay is `Widget.every ms msg body`: act on the tick and stop counting.");
            ("Random", "Keep a seed in the model and step it on each use, such as `modBy 2147483648 (seed * 1103515245 + 12345)`.");
            ( "Debug",
              "Remove every use of Debug. Show a value with a function of its own type (`String.fromInt`, `String.fromFloat`, a `case` on its constructors); key a list by text or a number the item already gives, or by its position (`List.indexedMap`)." );
            ("Task", "Remove `import Task`, even if it is unused. Send the original fallible integration task directly with `Live.attempt Received task`, then handle its Result in update.");
          ]
    | _ -> None

  let plain kernel =
    match kernel.module_name with
    | "Task" -> "the widget uses unsupported Elm Task helpers"
    | name -> "it uses " ^ name ^ ", which widgets do not have"

  let hint kernel = String.capitalize_ascii (plain kernel) ^ ". " ^ kernel.instead
end

type checked = Clean | Left of Design.Critique.finding list | Unchecked of string
type build = Runs | Breaks of Protocol.widget_failure
type watch = { built : unit -> build Lwt.t; failure : unit -> Protocol.widget_failure option }

module Running = struct
  type t = Ran of Widgets.Layer.Name.t

  let confirmed name build (watch : watch) =
    match build with Breaks failure -> Error failure | Runs -> Option.fold ~none:(Ok (Ran name)) ~some:Result.error (watch.failure ())

  let widget (Ran name) = name
end

module Purpose = struct
  open Jsonkit.Primitives

  type serves = Served
  type t = Serves of serves | Falls_short of { lacks : string; needs : string } | Unjudged of string
  type motion = Still | Stirs

  type verdict =
    | Does [@name "does"]
    | Short of {
        lacks : string; [@description "What the person cannot do with the widget that their words ask for, in one sentence in their language."]
        needs : string;
            [@description "What would make it possible, in one sentence in their language: what to build in the widget, or what TeaIDE must reach first."]
      } [@name "falls_short"]
  [@@deriving json, jsonschema] [@@compact_variants]

  let motion ~(sources : (string * Widgets.Host.answer) list) tree =
    let rec seen json =
      let first motion next = match motion with Stirs -> Stirs | Still -> next () in
      let handler field = Option.bind (Scanf.sscanf_opt field "on%c" Fun.id) (fun letter -> match Char.lowercase_ascii letter <> letter with true -> Some () | false -> None) in
      Result.fold
        ~ok:(List.fold_left (fun motion item -> first motion (fun () -> seen (Derived.Foreign.given item))) Still)
        ~error:(fun _ ->
          List.fold_left
            (fun motion (field, child) -> first motion (fun () -> Option.fold ~none:(seen (Derived.Foreign.given child)) ~some:(fun () -> Stirs) (handler field)))
            Still (Tree.members json))
        (Derived.read (Derived.Lenient.list_of_json Derived.Foreign.of_json) json)
    in
    match sources with _ :: _ -> Stirs | [] -> seen tree

  let judged motion asked =
    match motion with
    | None -> Lwt.return (Unjudged "its first screen could not be seen")
    | Some Still ->
        Lwt.return
          (Falls_short
             {
               lacks = "nothing in it ever changes what it shows: it listens to no source and has no control, key or clock";
               needs = "controls whose messages carry out what the words ask, with the integration or command that gives the result";
             })
    | Some Stirs ->
        Lwt.map
          (function Ok Does -> Serves Served | Ok (Short { lacks; needs }) -> Falls_short { lacks; needs } | Error why -> Unjudged why)
          (asked ())
end

type declared = Declared of Project_command.t | Refused of undeclared
and undeclared = Denied | Unwritten of string

type made =
  | Made of { running : Running.t; trial : Trial.t; checked : checked; purpose : Purpose.t }
  | Needs of string
  | Undeclared of { title : string; reason : undeclared }

type progress =
  | Asked of { attempt : int }
  | Instructed
  | Answered of { attempt : int }
  | Wrote of { attempt : int; widget : Protocol.widget_id }
  | Broke of { attempt : int; widget : Protocol.widget_id; failure : Protocol.widget_failure }
  | Trying of { attempt : int; widget : Protocol.widget_id }
  | Tried of { attempt : int; widget : Protocol.widget_id; trial : Trial.t }
  | Shooting of { round : int; widget : Protocol.widget_id }
  | Reviewed of { round : int; widget : Protocol.widget_id; findings : Design.Critique.finding list }
  | Criticising of { round : int; widget : Protocol.widget_id }
  | Criticised of { round : int; widget : Protocol.widget_id; seen : Design.Critique.finding list }
  | Fixing of { round : int; widget : Protocol.widget_id }
  | Kept of { round : int; widget : Protocol.widget_id }
  | Seen_running of { running : Running.t }
  | Stopped_running of { round : int; widget : Protocol.widget_id; failure : Protocol.widget_failure }
  | Fell_short of { attempt : int; widget : Protocol.widget_id; lacks : string }

type basis = New_widget | Changing of { widget : Protocol.widget_id; source : string }

type bench = {
  watched : Protocol.widget_id -> watch;
  sight : Protocol.widget_id -> Widgets.Host.sighting option Lwt.t;
  outlines : unit -> string list;
  shoot :
    Design.Target.t -> label:string -> Design.Shot.Viewport.t list -> (Studio.shot list, [ `Browser of Design.Browser.error ]) result Lwt.t;
  criticise :
    Servers.Meter.t ->
    subject:string ->
    Design.Target.t ->
    Design.Shot.Viewport.t ->
    shots:Design.Shot.Id.t list ->
    Design.Critique.finding list ->
    (Studio.criticism, [ `Model of Protocol.model_fault | `Killed of string | `Critic of string | `Browser of Design.Browser.error ]) result Lwt.t;
  preferred :
    Servers.Meter.t -> subject:string -> first:Design.Shot.Id.t list -> second:Design.Shot.Id.t list -> Design.Rounds.preference Lwt.t;
  again : unit -> unit Lwt.t;
  look : string -> string;
  declare : Project_command.proposal -> declared Lwt.t;
}

type session = { on : progress -> unit Lwt.t; journal : Session.event -> unit Lwt.t; cancelled : unit Lwt.t; instructions : unit -> string list }
type ended = Ended of (made, Protocol.problem) result | Stopped | Cut of string

(** How a written module fared: built, never answered, or not taken by the layer. *)
type fared = Built of build | Silent | Unwritten of string

(** Whether the session's last program wrote its module into the layer. *)
type written = Committed | Refused of string

(** What the maker asks of its session next: write a module and go on from how that went, or nothing more. *)
type 'a step = Finished of 'a | Writing of { name : Widgets.Layer.Name.t; source : string; next : written -> 'a step Lwt.t }

(** Where the session's author stands: not begun, waiting on the program it sent, or done. *)
type course = Unbegun | Awaiting of (written -> (made, Protocol.problem) result step Lwt.t) | Done of (made, Protocol.problem) result

(** Whether an empty state on first data already went back to the model once; the second time it is the project's own. *)
type emptiness = Unasked | Asked_once

(** What the model has been told so far: whether an empty state on first data went back once, the tools its brief
    showed, how many times it asked to see more, and the last module it has, which blocks of changes apply to. *)
type told = { emptiness : emptiness; shown : Brief.Choice.t; looked : int; peeked : int; draft : string option }

(** A made widget driven the way the person's words ask, with no model: nothing to drive, it responds, or what it
    does not do, in a line for the model and the person. *)
type drive = Undriven | Responds | Missing of string

(** A version the self-review shot: its round, its source and what the critique found in it. *)
type version = { round : int; source : string; findings : Design.Critique.finding list; shots : Design.Shot.Id.t list }

(** The versions the self-review saw run, in round order, or what stopped the latest when none did. *)
type standing = Some_run of (version * Design.Rounds.tally) * (version * Design.Rounds.tally) list | None_runs of Protocol.problem

(** The version on disk as the self-review left it: one the host ran, with its word since, or one it did not run. *)
type disk = Ran_on of { source : string; watch : watch } | Unran

let explained : Protocol.widget_failure -> string = function
  | Compile_failed { report } | Misshaped { report } -> report
  | Name_taken -> "This module name is reserved by the core."
  | Budget_exhausted -> "The widget ran out of its step budget and was stopped."
  | Crashed { report } -> "The widget crashed: " ^ report
  | Interpreter_stuck { report } -> "The interpreter failed: " ^ report
  | Too_large { report } -> "The widget grew past the memory it is given and was stopped: " ^ report
  | Undeclared { module_name; name } -> "There is no declaration of " ^ module_name ^ "." ^ name
  | Task_failed -> "A task of the widget ended in an error."
  | Calls_exhausted -> "The widget ran out of its call budget."
  | Call_blocked -> "The policy blocked a call of the widget."
  | Hole_reached -> "The widget reached a hole in the program."
  | Endless_commands -> "The widget keeps producing commands without end."
  | Restless_subscriptions -> "The widget's subscriptions never settle."
  | App_unreadable { report } -> report
  | Right_missing { module_name; right } -> "It imports " ^ module_name ^ ", which app.json does not grant: add " ^ right ^ "."
  | Integration_off { module_name; integration } -> "It imports " ^ module_name ^ ", and the " ^ integration ^ " integration is off: turn it on in Integrations."
  | Integration_held { module_name; integration } -> "It imports " ^ module_name ^ ", and " ^ integration ^ " waits until the person lets TeaIDE run code from this folder."
  | Integration_failed { module_name; integration; report } -> "It imports " ^ module_name ^ ", and the " ^ integration ^ " integration did not connect: " ^ report

let broken failure =
  Option.fold (Kernel.missing failure) ~some:Kernel.plain
    ~none:
      (let report = explained failure in
       let said = Option.value ~default:(List.hd (String.split_on_char '\n' report)) (Scanf.sscanf_opt report " -- %_[^\n]\n\n%[^:\n]" Fun.id) in
       Option.fold ~none:said
         ~some:(fun at -> Printf.sprintf "line %d: %s" at said)
         (List.find_map (fun line -> Scanf.sscanf_opt line " %d|" Fun.id) (String.split_on_char '\n' report)))

let skeleton =
  {elm|module Counter exposing (main)

import Live
import Widget


type Msg
    = Added


main : Live.Program Int Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( 0, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


update : Msg -> Int -> ( Int, Cmd Msg )
update msg count =
    case msg of
        Added ->
            ( count + 1, Cmd.none )


view : Int -> Widget.Widget Msg
view count =
    Widget.column [ Widget.text (String.fromInt count ++ " added"), Widget.button "Add" Added ]
|elm}

let made ?previous ~skills ~layer ~session ~basis ~bench ~(tuning : Tuning.t) model wish =
  let live work = match Lwt.state session.cancelled with Sleep -> work () | Return () | Fail _ -> Lwt.fail Lwt.Canceled in
  let on progress = live (fun () -> session.on progress) in
  let rec ( let** ) : 'a 'b. 'a step Lwt.t -> ('a -> 'b step Lwt.t) -> 'b step Lwt.t =
   fun step continued ->
    Lwt.bind step (function
      | Finished value -> continued value
      | Writing { name; source; next } -> Lwt.return (Writing { name; source; next = (fun written -> ( let** ) (next written) continued) }))
  in
  let rec anew work =
    Lwt.bind
      (Lwt.pick [ Lwt.map (fun result -> `Done result) (live work); Lwt.map (fun () -> `Again) (bench.again ()) ])
      (function `Done result -> Lwt.return result | `Again -> anew work)
  in
  let critic_patience = 90. in
  let critic = match tuning.steps.critic with Maker_model -> Some model | Critic_named name -> Some (Servers.Meter.named model name) | No_critic -> None in
  let shots name ~label =
    anew @@ fun () ->
    Option.fold
      ~none:(Lwt.return_error (`Browser (Design.Browser.Refused ("not a widget name: " ^ name))))
      ~some:(fun target -> bench.shoot target ~label (List.filter_map (fun (width, height) -> Design.Shot.Viewport.make ~width ~height) [ (288, 720); (960, 720) ]))
      (Design.Target.widget name)
  in
  let patience = 30 in
  let attempts = tuning.effort.attempts and fixes = tuning.effort.fixes in
  let catalogue =
    Brief.Catalogue.make
      ~primitives:[ Widgets.Library.widget; Widgets.Library.action; Widgets.Library.feed; Widgets.Library.auto; Agent.canvas ]
      ~modules:(Widgets.Library.bus :: bench.outlines ())
  in
  let referenced text =
    let tokens = ref [] and token = Buffer.create 16 in
    let flush () =
      (match String.index_opt (Buffer.contents token) '.' with
      | Some at when at > 0 && Buffer.nth token 0 >= 'A' && Buffer.nth token 0 <= 'Z' && at + 1 < Buffer.length token -> tokens := Buffer.contents token :: !tokens
      | Some _ | None -> ());
      Buffer.clear token
    in
    String.iter (fun c -> match c with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '.' -> Buffer.add_char token c | _ -> flush ()) text;
    flush ();
    List.rev !tokens
  in
  let chosen =
    let asked = Brief.Choice.asked catalogue wish in
    match basis with New_widget -> asked | Changing { source; _ } -> Brief.Choice.widened catalogue (referenced source) asked
  in
  let brief = Brief.made catalogue chosen in
  let taken = List.map fst (Widgets.Layer.held layer) in
  let found = Skills.Catalog.discover skills in
  let stable =
    String.concat "\n"
      [
        "You write widgets for TeaIDE in Dartea, the subset of Elm that the core interprets.";
        "Answer with exactly one ```elm block holding the whole module, and nothing else.";
        "Use a short English module identifier with Latin letters, starting with a capital, and avoid reserved or existing module names (Bus, Widget, Feed, Auto, Live, Main, Agent, Teaide and the integration modules). Preserve the identifier of a widget you edit.";
        "After the module declaration and before imports, include an Elm doc comment of the form `{-| Display title: <title> -}`. Write the human-facing title and widget copy in the language of the request. Use the original script for the title and preserve an explicit title from the person.";
        "Draw only with the constructors of the Widget module. Take data from Bus and the integration modules; invent nothing.";
        "For an interactive widget, implement the basic action people expect to complete and show its result. Check the complete interaction from input to result before returning the source.";
        "A widget that says its function is unavailable, or draws a placeholder where the result belongs, is not done: a judge apart from you compares it with the person's words and sends it back. Build the function, or write no module and answer `Needs:`.";
        "A game, an animation or a free drawing can use `Widget.drawing` with a `Canvas`; data uses the Carbon constructors of `Widget`.";
        "There is no Debug module: widgets run optimised, as `elm make --optimize` builds them, so never call Debug.toString, Debug.log or Debug.todo.";
        "Every widget exposes `main`, built with `Live.program`. The Live module is all of this; there is no `Live.element`, `Live.sandbox` or `Browser`:";
        "```elm\nmodule Live exposing (Program, program, attempt, perform, listen)\n\nprogram :\n    { init : ( model, Cmd msg ), update : msg -> model -> ( model, Cmd msg ), view : model -> view, subscriptions : model -> Sub msg }\n    -> Program model msg view\n\nattempt : (Result e a -> msg) -> Task e a -> Cmd msg\n\nperform : (a -> msg) -> Task Never a -> Cmd msg\n\nlisten : String -> (Json.Decode.Value -> msg) -> Sub msg\n```";
        "For an integration call returning `Task String Decode.Value`, declare a message such as `Received (Result String Decode.Value)` and use `Live.attempt Received (SomeIntegration.someCall args)`. Construct JSON arguments with `Json.Encode.object` and `Json.Encode.string`. Handle both outcomes in update. Do not import Task, wrap tasks in Result, or use Live.perform on a fallible task.";
        "Sound is the Audio module, never Terminal, sox, ffmpeg or a command-line recorder: `import Audio`, `Audio.recorder GotRecorder` and `Audio.clips GotClips` in subscriptions, `Live.attempt Asked Audio.record` from a button (the system sheet asks the person, names the widget and lets them pick a microphone; each recording asks again), `Live.attempt Stopped Audio.stop`, `Audio.player clip` to play one back with play and pause, `Audio.delete (Audio.id clip)`. The recorder is `Idle | Asking | Recording duration | Stopped clip | Denied | Unavailable report`; `Audio.clock duration` reads `0:07`. Clips stay in the widget's own folder on this computer.";
        "HttpTools.httpRequest only reaches loopback HTTP servers. Public HTTPS via Fetch requires an app with the destination in its declared network rights. For a single-module widget, use a configured integration that explicitly supports the destination. If none does, return Needs and explain the missing public API access. Do not route around the restriction through the terminal.";
        "A whole widget at its smallest:";
        "```elm\n" ^ skeleton ^ "```";
        "Data on this machine is in reach through a command-line tool: a program the project builds, or one installed on this machine. Prefer a command the project declares: each is a typed call of the Commands module, `Commands.<name>Once (Encode.object [ ... ]) ToMsg`, whose arguments are fixed choices and words and whose input goes on stdin; it runs sealed and answers stdout, stderr, exitCode and durationMs, and its consent card says it in words. When a tool is needed and Commands has none for it, propose one and write no module. First look at the project, read only: answer with lines `Look: <path>`, where `.` is its root, a folder lists what it holds and a file shows its text; you see the answers next turn. Find the program that does what the person asks and how it is called, from the project's own build files, docs and sources. Then answer with one ```json block and nothing else that fits this JSON schema: " ^ Yojson.Basic.to_string Project_command.declaration_jsonschema ^ " A program the project builds is named by the path its build gives it; what the person picks is a choice or a word, and the text the person types goes on stdin as the input. The person reads it in words and decides; TeaIDE writes it to .teaide/commands.json, never you, and then asks you for the widget again with the command in Commands. Only when neither works, for a one-off read no command fits, fall back to Terminal's runCommand with one plain command; never build a shell script out of here-documents, temp files and redirects. The integrations under \"What this ask needs\" and in the index are yours to use. Never ask for an integration for what a command or an integration here already reaches.";
        "Only when nothing here reaches the data, neither an integration nor a command on this machine nor one the project could declare, write no module: answer with one line `Needs: <the integration and what it must read>`.";
        "Integration answers are typed: a tool with a typed answer has `nameLive arguments ToMsg` (a Sub, for a tool that only reads) and `nameOnce arguments ToMsg` (a Cmd), and both hand your update a `Feed T` of the record type T its module declares. Use them, keep the Feed in your model and draw each of its states; never write a decoder for an integration's answer. A tool without a typed answer (most vendors' MCP servers, Grafana's among them) hands you a `Decode.Value`: draw it whole with `Auto.view` or `Auto.tool`, or decode only the fields you draw with `Feed.decode`, as its doc's example answer or the pattern \"A figure from an untyped answer\" shows them, and draw each state of that Feed.";
        "Make it look like TeaIDE, not like a generic dashboard: follow the carbon-design and project-widgets skills below (Carbon components before anything drawn by hand, each part one Carbon pattern by \"Carbon's rules for widgets\", density, the colour budget, every state with its copy, readable in a 17 rem dock, a live tile face).";
        "After it builds, the core runs it once against the live integrations and then shoots it at a dock's and a tab's size and measures the shots, Carbon's layout rules among the measures (nothing overlapping, past the widget's edge or squeezed instead of stacked, text on the pane's inset): what goes wrong comes back to you to fix.";
        Edits.asked;
        "";
        Skills.Catalog.inlined ~cap:tuning.caps.skills (List.filter_map (Skills.Catalog.find found) [ "carbon-design"; "project-widgets" ]);
        "";
        brief.stable;
      ]
  in
  let system =
    String.concat "\n\n"
      (List.filter (( <> ) "")
         [
           brief.asked;
           (match (chosen :> Brief.Tool.t list) with
           | [] -> ""
           | _ :: _ ->
               Option.fold ~none:""
                 ~some:(fun skill -> Result.fold ~ok:(fun text -> "## Patterns for data widgets\n\n" ^ String.trim text) ~error:(fun _ -> "") (Skills.Skill.file skill "reference/patterns.md"))
                 (Skills.Catalog.find found "project-widgets"));
           (match (basis, taken) with
           | New_widget, [] -> ""
           | New_widget, (_ :: _ as kept) ->
               "The person keeps widgets named "
               ^ String.concat ", " (List.filteri (fun index _ -> index < 40) (List.map Widgets.Layer.Name.to_string kept))
               ^ ". This one is new: name it for what the person asks, apart from all of them; it never replaces one."
           | Changing { widget = Widget_id name; _ }, _ ->
               "This time you change a widget that exists, " ^ name ^ ": keep its module name, keep what the person did not ask to change, and send the whole module back.");
         ])
  in
  let code answer =
    let lines = String.split_on_char '\n' answer in
    let rec inside acc = function
      | [] -> List.rev acc
      | line :: _ when String.starts_with ~prefix:"```" (String.trim line) -> List.rev acc
      | line :: rest -> inside (line :: acc) rest
    in
    let rec opening = function
      | [] -> None
      | line :: rest when String.starts_with ~prefix:"```" (String.trim line) -> Some (String.concat "\n" (inside [] rest))
      | _ :: rest -> opening rest
    in
    Option.value ~default:answer (opening lines)
  in
  let written ~draft answer : (string, [ `Edits of Edits.error ]) result =
    match (Edits.parse answer, draft) with
    | Some edits, Some draft -> Edits.apply edits draft
    | Some _, None | None, _ -> Ok (code answer)
  in
  let unapplied (`Edits (error : Edits.error)) =
    let piece = match error with Missing piece | Repeated piece -> piece in
    Printf.sprintf "A block of your changes did not apply: its search text was found %s in the module:\n%s\n\nSend the whole module."
      (match error with Missing _ -> "nowhere" | Repeated _ -> "more than once")
      (match String.length piece > 400 with true -> String.sub piece 0 400 ^ "…" | false -> piece)
  in
  let named source =
    Option.bind (Result.to_option (Elm_source.Header.read source)) (fun (header : Elm_source.Header.t) ->
        Widgets.Layer.Name.parsed (Elm_source.Module_name.to_string header.name))
  in
  let fresh source =
    match (basis, named source) with
    | New_widget, Some name when List.mem name taken ->
        Result.fold ~ok:Fun.id ~error:(fun (`Header _) -> source)
          (Elm_source.Header.renamed (Elm_source.Module_name.known (Widgets.Layer.Name.to_string (Widgets.Layer.Name.derived wish ~taken))) source)
    | New_widget, (Some _ | None) | Changing _, _ -> source
  in
  let needed answer =
    List.find_map
      (fun line ->
        let line = String.trim line in
        match String.starts_with ~prefix:"Needs:" line with
        | true -> Some (String.trim (String.sub line 6 (String.length line - 6)))
        | false -> None)
      (String.split_on_char '\n' answer)
  in
  let built name source =
    let watch = bench.watched (Widgets.Layer.Name.widget name) in
    Lwt.return
      (Writing
         {
           name;
           source;
           next =
             (function
             | Refused reason -> Lwt.return (Finished (watch, Unwritten reason))
             | Committed ->
                 Lwt.map
                   (fun fared -> Finished (watch, fared))
                   (live (fun () ->
                        Lwt.pick [ Lwt.map (fun build -> Built build) (watch.built ()); Lwt.map (fun () -> Silent) (Lwt_unix.sleep (Float.of_int patience)) ])));
         })
  in
  let instructions = ref [] in
  let instructed () =
    let added = session.instructions () in
    instructions := !instructions @ added;
    added
  in
  let turned number history =
    let rec turn () =
      let direction =
        match !instructions with
        | [] -> []
        | added -> [ Servers.Turn.person ("Follow these instructions from the person, in order. Later instructions take precedence.\n\n" ^ String.concat "\n" added) ]
      in
      let* answer = anew (fun () -> Servers.Turn.asked model ~cue:(Widget { wish }) ~stable ~system (history @ direction)) in
      match (answer, instructed ()) with
      | Error (`Killed _), _ -> Lwt.fail Lwt.Canceled
      | _, _ :: _ ->
          let* () = on Instructed in
          turn ()
      | Error (`Model fault), [] -> Lwt.return_error fault
      | Ok text, [] -> Lwt.map (fun () -> Ok text) (on (Answered { attempt = number }))
    in
    let* () = match instructed () with [] -> Lwt.return_unit | _ :: _ -> on Instructed in
    turn ()
  in
  let driven (sighting : Widgets.Host.sighting) =
    let words = String.lowercase_ascii wish in
    let played =
      List.find_map
        (fun (piece, play) ->
          let n = String.length piece in
          let rec at i = match i + n <= String.length words with false -> None | true when String.sub words i n = piece -> Some play | true -> at (i + 1) in
          at 0)
        (List.map (fun piece -> (piece, `Arrows)) [ "2048"; "snake"; "tetris"; "sokoban"; "pacman"; "pac-man"; "maze"; "breakout"; "pong"; "arrow" ]
        @ List.map (fun piece -> (piece, `Controls)) [ "game"; "puzzle"; "sudoku"; "minesweeper"; "chess"; "tic-tac-toe"; "tic tac toe"; "игр" ])
    in
    let arrows = [ "ArrowLeft"; "ArrowRight"; "ArrowUp"; "ArrowDown" ] in
    let rec controls path (json : Yojson.Safe.t) =
      let inside body =
        Option.fold ~none:[] ~some:(fun value -> controls (path @ [ `Int 1; `String "body" ]) (Derived.Foreign.given value)) body
      in
      match json with
      | `List [ `String ("Keys" | "Button" | "ClickableTile" as tag); node ] -> (
          match (tag, Derived.read Tree.control_of_json node) with
          | "Keys", Ok { keys; body } ->
              List.concat
                (List.mapi
                   (fun index binding ->
                     match Derived.Foreign.read Tree.binding_of_json binding with
                     | Ok { key = Some key } -> [ (`Key key, `List (path @ [ `Int 1; `String "keys"; `Int index; `String "onKey" ])) ]
                     | Ok _ | Error _ -> [])
                   (Option.value ~default:[] keys))
              @ inside body
          | ("Button" | "ClickableTile"), Ok { body; _ } ->
              (`Button, `List (path @ [ `Int 1; `String "onPress" ])) :: inside body
          | _ -> controls (path @ [ `Int 1 ]) node)
      | `List items -> List.concat (List.mapi (fun index item -> controls (path @ [ `Int index ]) item) items)
      | value ->
          List.concat_map (fun (name, child) -> controls (path @ [ `String name ]) (Derived.Foreign.given child)) (Tree.members value)
    in
    let responds presses missing =
      let rec pressing (now : Widgets.Host.sighting) = function
        | [] -> Missing missing
        | (_, path) :: rest -> (
            match now.pressed path None with
            | Some next when not (Yojson.Safe.equal next.tree sighting.tree) -> Responds
            | Some next -> pressing next rest
            | None -> pressing now rest)
      in
      pressing sighting presses
    in
    let found = controls [] sighting.tree in
    let keys = List.filter_map (function `Key key, _ -> Some key | `Button, _ -> None) found in
    ( (match found with [] -> Trial.No_controls | _ :: _ -> Trial.Controls),
    match (played, List.filter (fun arrow -> not (List.mem arrow keys)) arrows, found) with
    | None, _, _ -> Undriven
    | Some `Arrows, (_ :: _ as unbound), _ -> Missing ("it is played with the arrow keys, and it binds no " ^ String.concat ", " unbound ^ " (Widget.keys)")
    | Some `Arrows, [], _ ->
        responds (List.filter (function `Key key, _ -> List.mem key arrows | `Button, _ -> false) found) "pressing the arrow keys changes nothing it shows"
    | Some `Controls, _, [] -> Missing "it has no controls: no keys (Widget.keys) and no buttons"
    | Some `Controls, _, _ :: _ ->
        List.fold_left
          (fun drive control -> match drive with Responds -> Responds | Missing _ | Undriven -> responds [ control ] "none of its keys or buttons changes what it shows")
          Undriven found )
  in
  let tried widget (watch : watch) =
    let limit = 20. in
    let rec checking check =
      match check with
      | Check.Seen seen -> Lwt.return seen
      | Overdue { limit } -> Lwt.return (Trial.Overdue (Float.to_int limit), Undriven, None)
      | Checking { waited } ->
          Lwt.bind
            (Lwt.pick
               [
                 Lwt.map
                   (fun sighting ->
                     Check.Saw
                       (Option.fold
                          ~none:(Option.fold ~none:Trial.Unseen ~some:(fun failure -> Trial.Failing (explained failure)) (watch.failure ()), Undriven, None)
                          ~some:(fun (sighting : Widgets.Host.sighting) ->
                            let hands, drive = driven sighting in
                            (Trial.judged ~sources:sighting.sources ~hands sighting.tree, drive, Some sighting))
                          sighting))
                   (bench.sight widget);
                 Lwt.map (fun () -> Check.Waited (limit -. waited)) (Lwt_unix.sleep (limit -. waited));
               ])
            (fun signal -> checking (Check.next ~limit check signal))
    in
    anew (fun () -> checking Check.begun)
  in
  let reviewed name ~attempt ~trial ~purpose ~watch ~source ~history =
    let widget = Widgets.Layer.Name.widget name and (Protocol.Widget_id shown) = Widgets.Layer.Name.widget name in
    let fix_note findings shots =
      String.concat "\n"
        ([ "The widget runs. Its self-review shot it at a dock's and a tab's size; the critique measured these, a critic apart from you kept them, and \"verify\" ones the critic saw without a measurement:" ]
        @ List.map
            (fun (finding : Design.Critique.finding) ->
              Printf.sprintf "- [%s] %s: %s%s" (Design.Critique.severity_name finding.severity) (Design.Critique.check_name finding.check) finding.summary
                (match finding.places with [] -> "" | places -> " (" ^ String.concat ", " places ^ ")"))
            findings
        @ [ String.concat "\n" (List.map (fun (shot : Studio.shot) -> Design.Shot.marker shot.id) shots); "Fix these and keep everything else as it is: send the blocks of changes, or the whole module." ])
    in
    let mended way failure =
      (match way with `Stopped -> "The widget built, then stopped running in the host:\n" | `Unbuilt -> "The core answered:\n")
      ^ explained failure
      ^ Option.fold ~none:"" ~some:(fun kernel -> "\n\n" ^ Kernel.hint kernel) (Kernel.missing failure)
      ^ "\n\nFix it: send the blocks of changes, or the whole module."
    in
    let failed answers failure = Protocol.Widget_build_failed { widget; attempts = answers; failure } in
    let weighty (finding : Design.Critique.finding) = match finding.severity with Must_fix | Should_fix -> true | Consider | Verify -> false in
    let rec finished ~on_disk first rest =
      let order ((_, tally) : version * Design.Rounds.tally) = (tally.must_fix, tally.should_fix, tally.consider) in
      let least = List.fold_left (fun least version -> min least (order version)) (order first) rest in
      let* preference =
        match (List.filter (fun version -> order version = least) (first :: rest), critic) with
        | (earliest, _) :: (_ :: _ as later), Some critic ->
            let latest, _ = List.nth later (List.length later - 1) in
            Lwt.map
              (fun preference -> Some (earliest.round, latest.round, preference))
              (anew (fun () ->
                   Lwt.pick
                     [
                       bench.preferred critic
                         ~subject:(Printf.sprintf "the widget %s, round %d against round %d" shown earliest.round latest.round)
                         ~first:earliest.shots ~second:latest.shots;
                       Lwt.map (fun () -> Design.Rounds.Neither) (Lwt_unix.sleep critic_patience);
                     ]))
        | ([ _ ] | []), _ | _, None -> Lwt.return_none
      in
      let prefer (a : version) (b : version) =
        Option.fold ~none:Design.Rounds.Neither
          ~some:(fun (earliest, latest, preference) -> if a.round = earliest && b.round = latest then preference else Design.Rounds.Neither)
          preference
      in
      let best, tally = Design.Rounds.best ~prefer (first, rest) in
      let made running =
        Made { running; trial; purpose; checked = (match (tally.must_fix, tally.should_fix) with 0, 0 -> Clean | _ -> Left (List.filter weighty best.findings)) }
      in
      let others problem =
        match List.filter (fun ((version : version), _) -> version.round <> best.round) (first :: rest) with
        | [] -> None_runs problem
        | next :: later -> Some_run (next, later)
      in
      match on_disk with
      | Ran_on { source; watch } when source = best.source ->
          Result.fold
            ~ok:(fun running -> Lwt.return (Finished (Ok (made running))))
            ~error:(fun failure -> settled ~on_disk:Unran (others (failed (attempt + best.round) failure)))
            (Running.confirmed name Runs watch)
      | Ran_on _ | Unran -> (
          let** watch, fared = built name best.source in
          match fared with
          | Built build ->
              Result.fold
                ~ok:(fun running -> Lwt.map (fun () -> Finished (Ok (made running))) (on (Kept { round = best.round; widget })))
                ~error:(fun failure -> settled ~on_disk:Unran (others (failed (attempt + best.round) failure)))
                (Running.confirmed name build watch)
          | Silent -> settled ~on_disk:Unran (others (Protocol.Widget_unanswered { widget; seconds = patience }))
          | Unwritten _ -> settled ~on_disk (others (Protocol.Widget_unwritable { widget })))
    and settled ~on_disk = function Some_run (first, rest) -> finished ~on_disk first rest | None_runs problem -> Lwt.return (Finished (Error problem))
    and fix number ~source ~history ~note ~on_disk standing =
      let history = history @ [ Servers.Turn.person note ] in
      let* () = on (Fixing { round = number + 1; widget }) in
      let* answer = turned (attempts + number + 1) history in
      match Result.map (fun answer -> (answer, Result.map fresh (written ~draft:(Some source) answer))) answer with
      | Error _ | Ok (_, Error _) -> settled ~on_disk standing
      | Ok (_, Ok fixed) when fixed = source || named fixed <> Some name -> settled ~on_disk standing
      | Ok (answer, Ok fixed) -> (
          let* () = on (Wrote { attempt = attempts + number + 1; widget }) in
          let history = history @ [ Servers.Turn.model answer ] in
          let** watch, fared = built name fixed in
          match fared with
          | Built Runs -> round (number + 1) fixed watch history (match standing with Some_run (first, rest) -> first :: rest | None_runs _ -> [])
          | Built (Breaks failure) -> (
              let* () = on (Broke { attempt = attempts + number + 1; widget; failure }) in
              let standing = match standing with Some_run _ -> standing | None_runs _ -> None_runs (failed (attempt + number + 1) failure) in
              match number + 1 < fixes with
              | true -> fix (number + 1) ~source:fixed ~history ~note:(mended `Unbuilt failure) ~on_disk:Unran standing
              | false -> settled ~on_disk:Unran standing)
          | Silent -> settled ~on_disk:Unran standing
          | Unwritten _ -> settled ~on_disk standing)
    and round number source watch history versions =
      let on_disk = Ran_on { source; watch } in
      let stopped failure =
        let standing = match versions with [] -> None_runs (failed (attempt + number) failure) | first :: rest -> Some_run (first, rest) in
        let* () = on (Stopped_running { round = number; widget; failure }) in
        match number < fixes with
        | true -> fix number ~source ~history ~note:(mended `Stopped failure) ~on_disk:Unran standing
        | false -> settled ~on_disk:Unran standing
      in
      let* () = on (Shooting { round = number; widget }) in
      let* shot = shots shown ~label:(Printf.sprintf "self-review %d" number) in
      match (shot, Running.confirmed name Runs watch, versions) with
      | _, Error failure, _ -> stopped failure
      | Error (`Browser error), Ok running, [] ->
          Lwt.return
            (Finished
               (Ok
                  (Made
                     {
                       running;
                       trial;
                       purpose;
                       checked =
                         Unchecked
                           (match error with
                           | Design.Browser.No_browser -> "no Chrome or Chromium on this machine"
                           | Exited asked -> "the browser stopped while " ^ asked
                           | Timed_out waiting -> "the browser timed out waiting for " ^ waiting
                           | Refused report -> "the browser refused: " ^ report);
                     })))
      | Error (`Browser _), Ok _, first :: rest -> finished ~on_disk first rest
      | Ok shots, Ok _, _ -> (
          let carbon, measured =
            List.partition
              (fun (finding : Design.Critique.finding) -> finding.check = Carbon)
              (Design.Critique.widget_findings (List.concat_map (fun (shot : Studio.shot) -> Option.value ~default:[] shot.findings) shots))
          in
          let judgement (finding : Design.Critique.finding) =
            match finding.check with
            | States | Gaps | Inset | Alignment | Hand_made | Repeated | Behaviour -> weighty finding
            | Contrast | Hierarchy | Spacing | Type_scale | Overflow | Density | Word_breaks | Clipped_text | Field_icons | Accessibility | Carbon -> false
          in
          let* criticised =
            match (List.find_opt judgement measured, critic, shots, Design.Target.widget shown) with
            | None, _, _, _ -> Lwt.return_error (`Critic "nothing that needs judgement")
            | Some _, None, _, _ -> Lwt.return_error (`Critic "no critic")
            | Some _, Some critic, (first_shot : Studio.shot) :: _, Some target ->
                let* () = on (Criticising { round = number; widget }) in
                anew (fun () ->
                    Lwt.pick
                      [
                        bench.criticise critic ~subject:(Printf.sprintf "the widget %s, round %d" shown number) target first_shot.viewport
                          ~shots:(List.map (fun (shot : Studio.shot) -> shot.id) shots)
                          measured;
                        Lwt.map (fun () -> Error (`Critic "the critic did not answer in time")) (Lwt_unix.sleep critic_patience);
                      ])
            | Some _, Some _, [], _ | Some _, Some _, _, None -> Lwt.return_error (`Critic "nothing to show")
          in
          let findings = Result.fold ~ok:(fun (criticism : Studio.criticism) -> criticism.standing @ criticism.seen) ~error:(fun _ -> measured) criticised @ carbon in
          let* () =
            Result.fold ~error:(fun _ -> Lwt.return_unit)
              ~ok:(fun (criticism : Studio.criticism) -> on (Criticised { round = number; widget; seen = criticism.seen }))
              criticised
          in
          let tally = Design.Rounds.tally findings in
          let* () = on (Reviewed { round = number; widget; findings = List.filter weighty findings }) in
          let standing (findings : Design.Critique.finding list) =
            List.sort_uniq compare (List.filter_map (fun (finding : Design.Critique.finding) -> match weighty finding with true -> Some (finding.check, finding.places) | false -> None) findings)
          in
          let moved =
            Option.fold ~none:`Moved
              ~some:(fun ((previous : version), _) -> match standing previous.findings = standing findings with true -> `Unmoved | false -> `Moved)
              (List.fold_left (fun _ version -> Some version) None versions)
          in
          match Running.confirmed name Runs watch with
          | Error failure -> stopped failure
          | Ok _ -> (
              let version = ({ round = number; source; findings; shots = List.map (fun (shot : Studio.shot) -> shot.id) shots }, tally) in
              let first, rest = match versions with [] -> (version, []) | first :: rest -> (first, rest @ [ version ]) in
              match (tally.must_fix, tally.should_fix, number < fixes, moved) with
              | 0, 0, _, _ | _, _, false, _ | _, _, _, `Unmoved -> finished ~on_disk first rest
              | 0, _, true, `Moved when number > 0 -> finished ~on_disk first rest
              | _, _, true, `Moved ->
                  fix number ~source ~history
                    ~note:(fix_note (List.filter (fun (finding : Design.Critique.finding) -> weighty finding || finding.severity = Verify) findings) shots)
                    ~on_disk (Some_run (first, rest))))
    in
    round 0 source watch history []
  in
  let rec attempt number history (told : told) =
    Telemetry.Span.lwt Entry "maker.attempt" [ ("teaide.attempt", `Int number) ] @@ fun _ ->
    let* () = on (Asked { attempt = number }) in
    let* answer = turned number history in
    match answer with
    | Error fault -> Lwt.return (Finished (Error (Protocol.Model_failed { fault })))
    | Ok answer -> (
        let again note = history @ [ Servers.Turn.model answer; Servers.Turn.person note ] in
        let reference names =
          let later = Brief.Choice.widened catalogue names told.shown in
          let added = Brief.Choice.added ~earlier:told.shown ~later in
          (later, match (added :> Brief.Tool.t list) with [] -> "" | _ :: _ -> Brief.shown added)
        in
        match written ~draft:told.draft answer with
        | Error unfit when number < attempts -> attempt (number + 1) (again (unapplied unfit)) told
        | Error (`Edits _) -> Lwt.return (Finished (Error (Protocol.Model_sent_no_module { attempts = number })))
        | Ok source -> (
            let source = fresh source in
            let told = { told with draft = Option.fold ~none:told.draft ~some:(fun _ -> Some source) (named source) } in
            let looks =
              List.filter_map
                (fun line -> Option.map String.trim (Scanf.sscanf_opt (String.trim line) "Look: %s@\n" Fun.id))
                (String.split_on_char '\n' answer)
            in
            let proposal =
              Option.map (fun json -> Project_command.proposed (Derived.Foreign.given json)) (Result.to_option (Derived.parsed Derived.Foreign.of_json (code answer)))
            in
            match (named source, looks, proposal) with
            | None, (_ :: _ as paths), _ when told.peeked < 6 ->
                attempt number
                  (again
                     (String.concat "\n\n" (List.map (fun path -> Printf.sprintf "Look: %s\n%s" path (bench.look path)) paths)
                     ^ "\n\nLook further, or answer with the proposal as one ```json block."))
                  { told with peeked = told.peeked + 1 }
            | None, _, Some (Ok proposal) -> (
                let command = Project_command.proposed_command proposal in
                let title = Project_command.title command in
                let* declared = bench.declare proposal in
                match declared with
                | Refused reason -> Lwt.return (Finished (Ok (Undeclared { title; reason })))
                | Declared command ->
                    let camel =
                      String.concat String.empty
                        (List.mapi (fun at part -> match at with 0 -> part | _ -> String.capitalize_ascii part) (String.split_on_char '_' (Project_command.tool command).name))
                    in
                    attempt (number + 1)
                      (again
                         ("The person allowed it: TeaIDE declared " ^ Project_command.name command ^ ". Call it as `Commands." ^ camel
                        ^ "Once (Encode.object [ ... ]) ToMsg`; its Feed carries a Commands." ^ String.capitalize_ascii camel
                        ^ " with stdout, stderr, exitCode and durationMs. Now write the widget: send the whole module."))
                      told)
            | None, _, Some (Error why) when number < attempts ->
                attempt (number + 1) (again ("The command you proposed does not fit: " ^ why ^ ". Send the whole proposal again as one ```json block.")) told
            | _ ->
            match (named source, needed answer, Brief.requested answer, basis) with
            | None, _, (_ :: _ as names), _ when told.looked < 2 ->
                let shown, text = reference names in
                attempt number
                  (again
                     (match text with
                     | "" -> "Everything you asked to see is in the brief already. Write the widget now: send the whole module."
                     | text -> "What you asked to see, as the modules declare it:\n\n" ^ text ^ "\n\nNow write the widget: send the whole module."))
                  { told with shown; looked = told.looked + 1 }
            | Some name, _, _, Changing { widget = Widget_id kept; source = original } when Widgets.Layer.Name.to_string name <> kept ->
                if number < attempts then
                  attempt (number + 1)
                    (again ("Keep the module name " ^ kept ^ ": this changes " ^ kept ^ " in place. Send the whole module again."))
                    { told with draft = Some original }
                else Lwt.return (Finished (Error (Protocol.Model_sent_no_module { attempts = number })))
            | None, Some integration, _, _ -> Lwt.return (Finished (Ok (Needs integration)))
            | None, None, _, _ when number < attempts ->
                attempt (number + 1) (again "It has no line `module Name exposing (main)` with a name of Latin letters and digits that starts with a capital. Send the whole module.") told
            | None, None, _, _ -> Lwt.return (Finished (Error (Protocol.Model_sent_no_module { attempts = number })))
            | Some name, _, _, _ -> (
                let widget = Widgets.Layer.Name.widget name in
                let* () = on (Wrote { attempt = number; widget }) in
                let** watch, fared = built name source in
                match fared with
                | Unwritten _ -> Lwt.return (Finished (Error (Protocol.Widget_unwritable { widget })))
                | Silent -> Lwt.return (Finished (Error (Protocol.Widget_unanswered { widget; seconds = patience })))
                | Built (Breaks failure) when number < attempts ->
                    let* () = on (Broke { attempt = number; widget; failure }) in
                    let shown, text = reference (referenced (explained failure)) in
                    let live =
                      List.find_opt
                        (fun name -> String.starts_with ~prefix:"Live." name && not (List.mem name [ "Live.program"; "Live.Program"; "Live.attempt"; "Live.perform"; "Live.listen" ]))
                        (referenced (explained failure))
                    in
                    attempt (number + 1)
                      (again
                         ("The core answered:\n" ^ explained failure
                         ^ (match
                              (List.mem "Live.perform" (referenced source), List.mem "perform" (String.split_on_char '`' (explained failure)))
                            with
                           | true, true ->
                               "\n\nIf the task can fail, replace Live.perform with Live.attempt. Make the message take the task's Result and handle Ok and Err in update. Pass the original integration task directly."
                           | _ -> "")
                         ^ Option.fold ~none:"" ~some:(fun kernel -> "\n\n" ^ Kernel.hint kernel) (Kernel.missing failure)
                         ^ Option.fold ~none:""
                             ~some:(fun name ->
                               "\n\nLive has no " ^ name
                               ^ ". It has program, attempt, perform and listen: `main = Live.program { init = ..., update = ..., view = ..., subscriptions = ... }`, as in the brief's smallest widget.")
                             live
                         ^ (match text with "" -> "" | text -> "\n\nWhat it calls, as the modules declare it:\n\n" ^ text)
                         ^ "\n\nFix it: send the blocks of changes, or the whole module."))
                      { told with shown }
                | Built (Breaks failure) -> Lwt.return (Finished (Error (Protocol.Widget_build_failed { widget; attempts = number; failure })))
                | Built Runs -> (
                    let* () = on (Trying { attempt = number; widget }) in
                    let* trial, drive, sighting = tried widget watch in
                    let* () = on (Tried { attempt = number; widget; trial }) in
                    let kept = history @ [ Servers.Turn.model answer ] in
                    let review purpose =
                      let* () =
                        match (trial, Running.confirmed name Runs watch) with
                        | (Fine | Rendered | Awaits_person | Unfed | Silent _), Ok running -> on (Seen_running { running })
                        | (Garbled _ | Failing _ | Empty _ | Unseen | Overdue _), _ | _, Error _ -> Lwt.return_unit
                      in
                      let** made = reviewed name ~attempt:number ~trial ~purpose ~watch ~source ~history:kept in
                      Lwt.return
                        (Finished
                           (Result.map
                              (fun made ->
                                match (made, drive) with
                                | Made made, Missing missing ->
                                    Made
                                      {
                                        made with
                                        checked =
                                          Left
                                            ({ check = Behaviour; severity = Must_fix; summary = missing; places = [] }
                                            :: (match made.checked with Left findings -> findings | Clean | Unchecked _ -> []));
                                      }
                                | Made _, (Undriven | Responds) | (Needs _ | Undeclared _), _ -> made)
                              made))
                    in
                    let purposed () =
                      let* purpose =
                        Purpose.judged
                          (Option.map (fun (sighting : Widgets.Host.sighting) -> Purpose.motion ~sources:sighting.sources sighting.tree) sighting)
                          (fun () ->
                            let shown =
                              Option.fold ~none:"(not seen)"
                                ~some:(fun (sighting : Widgets.Host.sighting) ->
                                  let tree = Yojson.Safe.to_string sighting.tree in
                                  match String.length tree > 8000 with true -> String.sub tree 0 8000 ^ "…" | false -> tree)
                                sighting
                            in
                            let* answer =
                              anew (fun () ->
                                  Lwt.pick
                                    [
                                      Servers.Turn.asked (Option.value ~default:model critic)
                                        ~cue:(Critiquing { subject = Printf.sprintf "whether the widget %s does what the person asked" (Widgets.Layer.Name.to_string name) })
                                        ~system:
                                          (String.concat "\n"
                                            [
                                              "You check whether a widget does what a person asked for, apart from the author who wrote it.";
                                              "A widget does it when a person can do with it what their words ask: give it what the ask needs from them, act, and see the result the words name, drawn from real data or a real call of an integration or a command.";
                                              "It falls short when what the words ask for is missing: it says the function is unavailable or needs something first, draws placeholders or invented results where the result belongs, has controls whose messages change nothing, or does a smaller thing than the words ask.";
                                              "Layout and looks are not your question.";
                                              "Answer with one ```json block and nothing else. It fits this JSON schema: " ^ Yojson.Basic.to_string Purpose.verdict_jsonschema;
                                            ])
                                        [
                                          Servers.Turn.person
                                            ("The person asked for a widget: " ^ wish ^ "\n\nThe widget's whole source:\n\n```elm\n" ^ source
                                           ^ "\n```\n\nWhat its first screen shows, as the tree of Widget constructors it drew:\n\n" ^ shown
                                           ^ "\n\nDoes it do what the person asked?");
                                        ];
                                      Lwt.map (fun () -> Error `Late) (Lwt_unix.sleep critic_patience);
                                    ])
                            in
                            match answer with
                            | Error (`Killed _) -> Lwt.fail Lwt.Canceled
                            | Error (`Model _) -> Lwt.return_error "the judge did not answer"
                            | Error `Late -> Lwt.return_error "the judge did not answer in time"
                            | Ok answer ->
                                Lwt.return (Result.map_error (fun (`Derived _) -> "the judge's answer did not read") (Derived.parsed Purpose.verdict_of_json (code answer))))
                      in
                      match purpose with
                      | Falls_short { lacks; needs } when number < attempts ->
                          let* () = on (Fell_short { attempt = number; widget; lacks }) in
                          attempt (number + 1)
                            (again
                               ("A judge apart from you compared the widget with the person's words: it does not do what they asked. " ^ lacks ^ ". What would make it possible: " ^ needs
                              ^ ".\n\nBuild the whole function the words ask for, from what the person gives it to the result they see, through the integrations and commands in your brief. Never send a widget that says its function is unavailable or draws a placeholder where the result belongs. When nothing in your brief reaches what it needs, write no module and answer with one `Needs:` line that says what is missing.\n\nSend the whole module, or the blocks of changes."))
                            told
                      | Falls_short _ ->
                          Lwt.return
                            (Finished
                               (Result.fold
                                  ~ok:(fun running -> Ok (Made { running; trial; purpose; checked = Unchecked "it does not do what was asked" }))
                                  ~error:(fun failure -> Error (Protocol.Widget_build_failed { widget; attempts = number; failure }))
                                  (Running.confirmed name Runs watch)))
                      | Serves _ | Unjudged _ -> review purpose
                    in
                    match (trial, Trial.retry trial, told.emptiness, drive) with
                    | Trial.Empty _, Some _, Asked_once, _ -> purposed ()
                    | _, Some note, _, _ when number < attempts ->
                        attempt (number + 1) (again (note ^ "\n\nFix it: send the blocks of changes, or the whole module.")) (match trial with Empty _ -> { told with emptiness = Asked_once } | _ -> told)
                    | _, None, _, Missing missing when number < attempts ->
                        attempt (number + 1)
                          (again
                             ("The core drove the widget the way the person's words ask, as a person would play it: " ^ missing
                            ^ ". Wrap what is played in Widget.keys with a message for each key, and make every press change the model.\n\nFix it: send the blocks of changes, or the whole module."))
                          told
                    | _, (Some _ | None), _, _ -> purposed ()))))
  in
  let begun () =
    let request =
      match basis with
      | New_widget -> "The person asks: " ^ wish
      | Changing { widget = Widget_id name; source } ->
          "The person asks you to change the widget " ^ name ^ ": " ^ wish ^ "\n\nIts whole source now:\n\n```elm\n" ^ source ^ "\n```"
    in
    attempt 1
      [
        Servers.Turn.person
          (Option.fold ~none:request
             ~some:(fun context ->
               context ^ "\n\nContinue the original widget request with the latest instruction below. Keep its purpose and constraints unless the person changes them.\n\n" ^ request)
             previous);
      ]
      { emptiness = Unasked; shown = chosen; looked = 0; peeked = 0; draft = (match basis with New_widget -> None | Changing { source; _ } -> Some source) }
  in
  let program name source =
    let open Elm_source in
    File.print
      {
        name = Module_name.known "Main";
        exposing = Only (Build.exposed_value "main", []);
        doc = None;
        imports = [ Build.import ~exposing:Everything "Agent" ];
        declarations =
          [
            Value
              {
                doc = None;
                annotation = Some (Build.named "Task" [ Build.named "IoErr" []; Unit ]);
                name = Lower.known "main";
                arguments = [];
                body = Build.apply (Build.variable "writeIn") [ Build.variable "layer"; String (Widgets.Layer.Name.to_string name ^ ".elm"); String source ];
              };
          ];
      }
  in
  let summary : (made, Protocol.problem) result -> string = function
    | Ok (Made { running; _ }) -> "Made " ^ Widgets.Layer.Name.to_string (Running.widget running) ^ "."
    | Ok (Needs integration) -> "Needs: " ^ integration
    | Ok (Undeclared { title; _ }) -> "The command " ^ title ^ " was not declared."
    | Error _ -> "The widget could not be made."
  in
  Result.fold
    ~error:(fun (`Layer report) -> Lwt.return (Cut ("the folder it writes into could not be granted: " ^ report)))
    ~ok:(fun (os, _) ->
      let workspace = Os.workspace os in
      let course = ref Unbegun and wrote = ref (Refused "no program of the session wrote it") in
      let author (previous : Driver.previous) =
        let* step =
          match (!course, previous) with
          | Unbegun, _ -> begun ()
          | Awaiting next, Rejected report -> next (Refused report)
          | Awaiting next, (Begun | Returned _) -> next !wrote
          | Done result, _ -> Lwt.return (Finished result)
        in
        live @@ fun () ->
        let* step =
          match step with
          | Writing _ -> Lwt.return step
          | Finished _ -> (
              match instructed () with
              | [] -> Lwt.return step
              | _ :: _ ->
                  let* () = on Instructed in
                  begun ())
        in
        match step with
        | Finished result ->
            course := Done result;
            Lwt.return (Driver.Answer (summary result))
        | Writing { name; source; next } ->
            course := Awaiting next;
            wrote := Refused "the program did not write it";
            Lwt.return (Driver.Program (program name source))
      in
      let world =
        {
          Driver.ask = (fun ~system:_ _ -> Lwt.return_error `Silent);
          approve = (fun _ -> Lwt.return Driver.Apply);
          person = (fun _ -> Lwt.return Device.Declines);
          handler = Handler.staged workspace Disabled;
          commit =
            (fun changes ->
              Lwt.map
                (fun committed ->
                  wrote := Result.fold ~ok:(fun () -> Committed) ~error:(fun (`Tools (Tools.Not_found report | Denied report | Conflict report | Unavailable report)) -> Refused report) committed;
                  committed)
                (Tools.commit workspace changes));
          keep = (fun ~name _ -> Lwt.return_error (`Tools (Tools.Denied name)));
          os;
          recorded = [];
        }
      in
      Lwt.catch
        (fun () ->
          let+ report = Session.solve ~author world ~on:session.journal ~cancelled:session.cancelled ("Write the widget the person asked for: " ^ wish) in
          match (Lwt.state session.cancelled, report.ending, !course) with
          | (Return () | Fail _), _, _ | Sleep, Error Cancelled, _ -> Stopped
          | Sleep, _, Done result -> Ended result
          | Sleep, Error stop, (Unbegun | Awaiting _) -> Cut (Driver.explained stop)
          | Sleep, Ok _, (Unbegun | Awaiting _) -> Cut "the session answered before the widget was made")
        (fun problem -> Lwt.return (Cut (Printexc.to_string problem))))
    (Widgets.Layer.granted layer)

let checked_line = function
  | Clean -> "Checked: no must-fix findings"
  | Unchecked why -> "Not checked: " ^ why
  | Left findings -> (
      let must = List.filter (fun (finding : Design.Critique.finding) -> finding.severity = Must_fix) findings in
      match must with
      | [] -> Printf.sprintf "Checked: no must-fix findings; %d smaller %s" (List.length findings) (match findings with [ _ ] -> "note" | _ -> "notes")
      | must ->
          Printf.sprintf "Checked: %d must-fix %s left: %s" (List.length must) (match must with [ _ ] -> "finding" | _ -> "findings")
            (String.concat "; " (List.sort_uniq String.compare (List.map Design.Critique.plain must))))
