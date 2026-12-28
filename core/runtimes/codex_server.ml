open Lwt.Syntax
open Jsonkit.Primitives
open Derived.Lenient

type steer = string -> (unit, string) result Lwt.t
type operation = Prompt of { text : string; images : string list } | Review_working_tree
type kept = Kept | Ephemeral of Build.development
type thread = Fresh of kept | Resumed of string | Forked of { parent : string; through : string }
type settings = { cwd : string; model : string option; effort : string; tools : (string * string list) option }
type turned = { reply : Streaming.Reply.t; thread : string; turn : string }

(** What TeaIDE asks, as the app server's protocol names it. *)

type about = { name : string; title : string; version : string } [@@deriving to_json]
type initialize = { about : about [@key "clientInfo"] } [@@deriving to_json]
type located = { cwd : string } [@@deriving to_json]
type approval = Never [@name "never"] | On_request [@name "on-request"] | Approve [@name "approve"] [@@deriving to_json] [@@compact_variants]
(** What a command may do with a path. *)
type access = Deny [@name "deny"] | Look [@name "read"] [@@deriving to_json] [@@compact_variants]

(** Who answers when a command asks for more than its sandbox: the person, or Codex's own second model. *)
type reviewer = Person [@name "user"] | Second_model [@name "auto_review"] [@@deriving json] [@@compact_variants]

type built_in = Workspace [@name ":workspace"] [@@deriving to_json] [@@compact_variants]
type profile = { extends : built_in; filesystem : access Derived.Keyed.t } [@@deriving to_json]
type profiles = { teaide : profile } [@@deriving to_json]
type chosen = Teaide [@name "teaide"] [@@deriving json] [@@compact_variants]
type sandbox = Read_only [@name "read-only"] [@@deriving to_json] [@@compact_variants]
type search = Disabled [@name "disabled"] [@@deriving to_json] [@@compact_variants]

type ours = { command : string; args : string list; startup_timeout_sec : int; tool_timeout_sec : int; default_tools_approval_mode : approval }
[@@deriving to_json]

type theirs = { enabled : bool } [@@deriving to_json]

(** An MCP server in the thread's configuration: TeaIDE's own, or one of the person's, kept off. *)
module Server = struct
  type t = Ours of ours | Theirs of theirs

  let to_json = function Ours ours -> ours_to_json ours | Theirs theirs -> theirs_to_json theirs
end

type config = {
  web_search : search;
  features : bool Derived.Keyed.t;
  mcp_servers : Server.t Derived.Keyed.t;
  default_permissions : chosen option; [@option] [@drop_default]
  permissions : profiles option; [@option] [@drop_default]
}
[@@deriving to_json]

type on_thread = {
  parent : string option; [@key "threadId"] [@option] [@drop_default]
  through : string option; [@key "lastTurnId"] [@option] [@drop_default]
  cwd : string;
  model : string option; [@option] [@drop_default]
  approval : approval; [@key "approvalPolicy"]
  reviewer : reviewer; [@key "approvalsReviewer"]
  sandbox : sandbox option; [@option] [@drop_default]
  config : config;
  ephemeral : bool option; [@option] [@drop_default]
  no_turns : bool option; [@key "excludeTurns"] [@option] [@drop_default]
}
[@@deriving to_json]

type words = Text [@name "text"] [@@deriving to_json] [@@compact_variants]
type picture = Local_image [@name "localImage"] [@@deriving to_json] [@@compact_variants]
type text = { type_ : words; [@key "type"] text : string } [@@deriving to_json]
type image = { type_ : picture; [@key "type"] path : string } [@@deriving to_json]

module Input = struct
  type t = Words of text | Image of image

  let to_json = function Words text -> text_to_json text | Image image -> image_to_json image
end

type prompt = { thread : string; [@key "threadId"] input : Input.t list; effort : string } [@@deriving to_json]
type steered = { thread : string; [@key "threadId"] expected : string; [@key "expectedTurnId"] input : Input.t list } [@@deriving to_json]
type interrupt = { thread : string; [@key "threadId"] turn : string [@key "turnId"] } [@@deriving to_json]
type delivery = Inline [@name "inline"] [@@deriving to_json] [@@compact_variants]
type changes = Uncommitted [@name "uncommittedChanges"] [@@deriving to_json] [@@compact_variants]
type target = { type_ : changes [@key "type"] } [@@deriving to_json]
type review = { thread : string; [@key "threadId"] delivery : delivery; target : target } [@@deriving to_json]

(** Codex's question before a call of an MCP server that may change something; a server's own form reads as none. *)

type approving = Mcp_tool_call [@name "mcp_tool_call"] [@@deriving of_json] [@@compact_variants]
type about_call = { kind : approving; [@key "codex_approval_kind"] tool_name : string; tool_params : Derived.Foreign.t option [@option] } [@@deriving of_json]
type elicited = { server : string; [@key "serverName"] about : about_call [@key "_meta"] } [@@deriving of_json]

(** The requests of the app server TeaIDE answers; it refuses any other. *)
type wanted =
  | Elicitation [@name "mcpServer/elicitation/request"]
  | Command_approval [@name "item/commandExecution/requestApproval"]
  | File_approval [@name "item/fileChange/requestApproval"]
[@@deriving of_json] [@@compact_variants]

type networked = { host : string } [@@deriving of_json]

(** What Codex asks of a command or an edit its sandbox does not cover. *)
type approved = {
  item : string; [@key "itemId"]
  command : string option; [@option]
  reason : string option; [@option]
  network : networked option; [@key "networkApprovalContext"] [@option]
}
[@@deriving of_json]

type action = Accept [@name "accept"] | Decline [@name "decline"] [@@deriving to_json] [@@compact_variants]
type decided = { decision : action } [@@deriving to_json]
type ruled = { action : action; content : Derived.Empty.t option [@option] } [@@deriving to_json]

(** What it answers and tells. *)

type configured = { mcp_servers : Derived.Foreign.t Derived.Keyed.t option [@option] } [@@deriving of_json]
type shown = { config : configured option [@option] } [@@deriving of_json]
type identified = { id : string option [@option] } [@@deriving of_json]
type active = { id : chosen } [@@deriving of_json]
type threaded = { thread : identified option; [@option] profile : active option; [@key "activePermissionProfile"] [@option] reviewer : reviewer option [@key "approvalsReviewer"] [@option] } [@@deriving of_json]
(** The kinds of Codex's errors TeaIDE tells apart ([codexErrorInfo]); any other reads as none. *)
type kind = Usage_limit_exceeded [@name "usageLimitExceeded"] | Unauthorized [@name "unauthorized"] | Server_overloaded [@name "serverOverloaded"]
[@@deriving of_json] [@@compact_variants]

type problem = { message : string option; [@option] kind : kind option [@key "codexErrorInfo"] [@option] } [@@deriving of_json]

(** How a turn ended, as Codex tells it; any other status reads as none. *)
type status = Completed [@name "completed"] | Failed [@name "failed"] | Interrupted [@name "interrupted"] [@@deriving of_json] [@@compact_variants]

type progress = { id : string option; [@option] status : status option; [@option] error : problem option [@option] } [@@deriving of_json]
type begun = { turn : progress option [@option] } [@@deriving of_json]
type accepted = { turn : string option [@key "turnId"] [@option] } [@@deriving of_json]
(** The kinds of a thread's items a turn shows; an item of another kind is not read. *)
type item_kind =
  | Agent_message [@name "agentMessage"]
  | Exited_review_mode [@name "exitedReviewMode"]
  | Command_execution [@name "commandExecution"]
  | File_change [@name "fileChange"]
  | Mcp_tool_call [@name "mcpToolCall"]
  | Web_search [@name "webSearch"]
[@@deriving of_json] [@@compact_variants]

(** What a tool of an MCP server answered. *)
type answered = { content : Derived.Foreign.t option [@option] } [@@deriving of_json]

type changed = { path : string } [@@deriving of_json]

type item = {
  type_ : item_kind; [@key "type"]
  id : string option; [@option]
  text : string option; [@option]
  review : string option; [@option]
  tool : string option; [@option]
  server : string option; [@option]
  result : answered option; [@option]
  error : problem option; [@option]
  command : string option; [@option]
  exit_code : int option; [@key "exitCode"] [@option]
  took : Duration.t option; [@key "durationMs"] [@option]
  output : string option; [@key "aggregatedOutput"] [@option]
  changes : changed list option; [@option]
}
[@@deriving of_json]

(** The notifications of the app server a turn listens to; any other goes unheard. *)
type heard =
  | Turn_started [@name "turn/started"]
  | Agent_message_delta [@name "item/agentMessage/delta"]
  | Command_output_delta [@name "item/commandExecution/outputDelta"]
  | Item_completed [@name "item/completed"]
  | Item_started [@name "item/started"]
  | Token_usage_updated [@name "thread/tokenUsage/updated"]
  | Turn_completed [@name "turn/completed"]
[@@deriving of_json] [@@compact_variants]

type counts = {
  input : int option; [@key "inputTokens"] [@option]
  cached : int option; [@key "cachedInputTokens"] [@option]
  output : int option; [@key "outputTokens"] [@option]
  written : int option; [@key "cacheWriteInputTokens"] [@option]
}
[@@deriving of_json]

type usage = { last : counts option [@option] } [@@deriving of_json]

(** What a notification says; each names only some of it. *)
type notice = {
  thread : string option; [@key "threadId"] [@option]
  turn_id : string option; [@key "turnId"] [@option]
  turn : progress option; [@option]
  item_id : string option; [@key "itemId"] [@option]
  delta : string option; [@option]
  item : Derived.Foreign.t option; [@option]
  usage : usage option; [@key "tokenUsage"] [@option]
}
[@@deriving of_json]

(** Whether the wire is open, or why it closed. *)
type standing = Open | Gone of Problem.t

(** Who hears the server: nobody, or the running turn with all that is asked of it. *)
type ear = Idle | Turn of turn_ear

and turn_ear = {
  notified : heard -> notice -> unit;
  asked : Own_server.t -> Own_server.answer Lwt.t;  (** Answers for calls of the person's own servers. *)
  own : Own_tools.ask -> Own_server.answer Lwt.t;  (** Answers for Codex's own commands and edits. *)
  closed : Problem.t -> unit;
  over : unit Lwt.t;  (** Resolves once the turn ended. *)
}

(** What TeaIDE says to a request of Codex. *)
type said = Decided of decided | Ruled of ruled | Refused of { code : int; report : string }

type t = {
  wire : Wire.t;
  requests : (int, string * (Derived.Foreign.t, Problem.t) result Lwt.u) Hashtbl.t;
  mutable next : int;
  loaded : (string, unit) Hashtbl.t;
  mutable ear : ear;
  changing : (string, string list) Hashtbl.t;  (** The paths each edit under way changes, by its item. *)
  mutable standing : standing;
  mutable stopping : unit Lwt.t;  (** Resolves once Codex let go of the last turn that was stopped: until then it would take a new one's words into that. *)
  gone : Problem.t Lwt.t;  (** Resolves once the wire closed. *)
}

let told of_json answer = Result.to_option (Derived.Foreign.read of_json answer)

let request t method_ params =
  match t.standing with
  | Gone reason -> Lwt.return_error reason
  | Open ->
      t.next <- t.next + 1;
      let id = t.next in
      let result, resolve = Lwt.task () in
      Hashtbl.replace t.requests id (method_, resolve);
      Lwt.catch
        (fun () ->
          let* () = Lwt.protected (Wire.send t.wire (Json_rpc.to_json Bare (Json_rpc.request ~id ~params method_))) in
          result)
        (fun problem ->
          Hashtbl.remove t.requests id;
          match problem with
          | Lwt.Canceled -> Lwt.fail problem
          | problem ->
              let told = Problem.Told (match problem with Failure report -> report | problem -> Printexc.to_string problem) in
              Lwt.map Result.error (Duration.timeout (Duration.of_seconds 4.) ~late:told (Lwt.protected t.gone)))

let opened wire =
  let gone, go = Lwt.wait () in
  let t =
    { wire; requests = Hashtbl.create 8; next = 0; loaded = Hashtbl.create 4; ear = Idle; changing = Hashtbl.create 4; standing = Open; stopping = Lwt.return_unit; gone }
  in
  let answered id ~over work =
    let send said =
      let result json = Json_rpc.answer ~id json in
      Wire.send wire
        (Json_rpc.to_json Bare
           (match said with
           | Decided decided -> result (decided_to_json decided)
           | Ruled ruled -> result (ruled_to_json ruled)
           | Refused { code; report } -> Json_rpc.refusal ~id ~code report))
    in
    Owed.answered ~over ~send ~otherwise:(fun lack -> Refused { code = -32603; report = Owed.explained lack }) work
  in
  let rec read () =
    let* line = Wire.receive wire in
    match line with
    | None ->
        let+ ended = Wire.ended wire in
        let reason = match t.standing with Gone reason -> reason | Open -> Problem.Ended ended in
        t.standing <- Gone reason;
        Hashtbl.iter (fun _ (_, resolve) -> Lwt.wakeup_later resolve (Error reason)) t.requests;
        Hashtbl.reset t.requests;
        Lwt.wakeup_later go reason;
        (match t.ear with Idle -> () | Turn { closed; _ } -> closed reason)
    | Some json ->
        let* () =
          match Json_rpc.read json with
          | Some (Answer { id = Foreign (`Int id); result }) ->
              Option.iter
                (fun (_, resolve) ->
                  Hashtbl.remove t.requests id;
                  Lwt.wakeup_later resolve (Ok result))
                (Hashtbl.find_opt t.requests id);
              Lwt.return_unit
          | Some (Refusal { id = Foreign (`Int id); fault }) ->
              Option.iter
                (fun (_, resolve) ->
                  Hashtbl.remove t.requests id;
                  Lwt.wakeup_later resolve (Error (Problem.Told (Option.value ~default:"Codex rejected the request." fault.message))))
                (Hashtbl.find_opt t.requests id);
              Lwt.return_unit
          | Some (Notification { method_; params }) ->
              Option.iter
                (fun heard -> (match t.ear with Idle -> () | Turn { notified; _ } -> Option.iter (notified heard) (Option.bind params (told notice_of_json))))
                (Derived.Word.read heard_of_json method_);
              Lwt.return_unit
          | Some (Request { id; method_; params }) ->
              let declined = Ruled { action = Decline; content = None } in
              (match t.ear with
              | Idle -> answered id ~over:Lwt.return_unit (fun () -> Lwt.return declined)
              | Turn { asked; own; over; _ } ->
                  let approved ask =
                    Lwt.map
                      (fun (answer : Own_server.answer) -> Decided { decision = (match answer with Allowed -> Accept | Declined -> Decline) })
                      (Option.fold ~none:(Lwt.return Own_server.Declined) ~some:own ask)
                  in
                  let wanted = Option.bind params (told approved_of_json) in
                  answered id ~over (fun () ->
                      match (Derived.Word.read wanted_of_json method_, Option.bind params (told elicited_of_json)) with
                      | None, _ -> Lwt.return (Refused { code = -32601; report = "Codex's own tools are not TeaIDE's; nothing native may change the project." })
                      | Some Command_approval, _ ->
                          approved
                            (Option.bind wanted (fun (asked : approved) ->
                                 match (asked.network, asked.command) with
                                 | Some { host }, _ -> Some (Own_tools.Reaching host)
                                 | None, Some command -> Some (Command { line = Own_tools.script command; why = Derived.Words.spoken asked.reason; ground = Outside })
                                 | None, None -> None))
                      | Some File_approval, _ ->
                          approved (Option.bind wanted (fun (asked : approved) -> Option.map (fun paths -> Own_tools.Writing paths) (Hashtbl.find_opt t.changing asked.item)))
                      | Some Elicitation, None -> Lwt.return declined
                      | Some Elicitation, Some { server; about = { tool_name; tool_params; kind = Mcp_tool_call } } ->
                          Lwt.map
                            (function Own_server.Allowed -> Ruled { action = Accept; content = Some Empty } | Declined -> declined)
                            (asked { server; tool = tool_name; arguments = tool_params })));
              Lwt.return_unit
          | Some (Answer _ | Refusal _) | None -> Lwt.return_unit
        in
        read ()
  in
  Lwt.async read;
  let* initialized = request t "initialize" (initialize_to_json { about = { name = "teaide"; title = "TeaIDE"; version = "1" } }) in
  match initialized with
  | Error _ as error -> Lwt.return error
  | Ok _ ->
      Lwt.catch
        (fun () -> Lwt.map (fun () -> Ok t) (Wire.send wire (Json_rpc.to_json Bare (Json_rpc.notification "initialized"))))
        (fun problem -> Lwt.return_error (Problem.Told (Printexc.to_string problem)))

type offers = { cursor : string option [@option] [@drop_default] } [@@deriving to_json]

type offer = {
  model : string;
  display : string option; [@key "displayName"] [@option]
  hidden : bool option; [@option]
  default : bool option; [@key "isDefault"] [@option]
}
[@@deriving of_json]

type page = { data : offer list; next : string option [@key "nextCursor"] [@option] } [@@deriving of_json]

let models t =
  let rec from read cursor =
    let* answer = request t "model/list" (offers_to_json { cursor }) in
    match Result.map (told page_of_json) answer with
    | Error _ as error -> Lwt.return error
    | Ok None -> Lwt.return_ok read
    | Ok (Some { data; next = Some _ as next }) when data <> [] -> from (read @ data) next
    | Ok (Some { data; _ }) -> Lwt.return_ok (read @ data)
  in
  Lwt.map
    (Result.map (fun offers ->
         let first, others = List.partition (fun offer -> offer.default = Some true) (List.filter (fun offer -> offer.hidden <> Some true) offers) in
         Offered.distinct
           (List.map (fun ({ model; display; _ } : offer) -> { Offered.model; name = Option.value ~default:model display; age = Current }) (first @ others))))
    (from [] None)

let closed t =
  t.standing <- Gone (Told "The Codex app server was stopped.");
  Wire.close t.wire

let turn ?(servers = Own_server.Kept_off) ?(own = Own_tools.Shut) t (settings : settings) ~thread ~operation ~heard ~control =
  let ( let*? ) promise run = Lwt.bind promise (function Ok value -> run value | Error _ as error -> Lwt.return error) in
  let input ?(images = []) text =
    Input.Words { type_ = Text; text } :: List.map (fun path -> Input.Image { type_ = Local_image; path }) images
  in
  let on_thread theirs =
    {
      parent = None;
      through = None;
      cwd = settings.cwd;
      model = settings.model;
      approval = (match (servers, own) with Kept_off, Shut -> Never | Theirs _, _ | Kept_off, Open _ -> On_request);
      reviewer = Person;
      sandbox = (match own with Shut -> Some Read_only | Open _ -> None);
      config =
        {
          web_search = Disabled;
          features =
            Keyed
              (List.map
                 (fun feature -> (feature, false))
                 ((match own with Shut -> [ "shell_tool"; "unified_exec"; "view_image" ] | Open _ -> [])
                 @ [ "image_generation"; "apps"; "plugins"; "browser_use"; "computer_use"; "in_app_browser"; "tool_suggest"; "sleep_tool"; "goals"; "hooks" ]));
          mcp_servers =
            Keyed
              (Option.fold ~none:[]
                 ~some:(fun (command, args) ->
                   [ (Own_server.ours, Server.Ours { command; args; startup_timeout_sec = 30; tool_timeout_sec = 3600; default_tools_approval_mode = Approve }) ])
                 settings.tools
              @ List.map (fun name -> (name, Server.Theirs { enabled = false })) theirs);
          default_permissions = (match own with Shut -> None | Open _ -> Some Teaide);
          permissions =
            (match own with
            | Shut -> None
            | Open { secret; fixed; _ } ->
                Some { teaide = { extends = Workspace; filesystem = Keyed (List.map (fun path -> (path, Deny)) secret @ List.map (fun path -> (path, Look)) fixed) } });
        };
      ephemeral = None;
      no_turns = None;
    }
  in
  let theirs () =
    match servers with
    | Theirs _ -> Lwt.return_ok []
    | Kept_off ->
    Lwt.map
      (function
        | Ok result ->
            let servers = Option.bind (Option.bind (told shown_of_json result) (fun shown -> shown.config)) (fun config -> config.mcp_servers) in
            Ok (Option.fold ~none:[] ~some:(fun (Derived.Keyed.Keyed servers) -> List.filter (fun name -> name <> Own_server.ours) (List.map fst servers)) servers)
        | Error (Problem.Told report) -> Error (Problem.Told ("Codex did not show its configuration, so its own MCP servers could not be kept off: " ^ report))
        | Error (Ended _) as error -> error)
      (request t "config/read" (located_to_json { cwd = settings.cwd }))
  in
  let identified result =
    let answer = told threaded_of_json result in
    match (own, Option.bind answer (fun answer -> answer.profile)) with
    | _ when Option.bind answer (fun answer -> answer.reviewer) = Some Second_model ->
        Error (Problem.Told "Codex would let its own second model answer what only you may allow, so the turn did not start.")
    | Open _, None -> Error (Problem.Told "Codex did not take the limits TeaIDE set for its commands, so the turn did not start.")
    | Open _, Some { id = Teaide } | Shut, _ ->
        Option.to_result ~none:(Problem.Told "Codex did not identify its thread.")
          (Option.bind (Option.bind answer (fun answer -> answer.thread)) (fun (thread : identified) -> thread.id))
  in
  let*? () =
    let* let_go = Duration.timeout (Duration.of_seconds 10.) ~late:`Works_on (Lwt.map (fun () -> `Let_go) (Lwt.protected t.stopping)) in
    match let_go with
    | `Let_go -> Lwt.return_ok ()
    | `Works_on -> Lwt.bind (closed t) (fun () -> Lwt.return_error (Problem.Told "Codex did not stop its last turn, so it was ended; send the message again."))
  in
  let*? thread_id =
    match thread with
    | Resumed id when Hashtbl.mem t.loaded id -> Lwt.return_ok id
    | Resumed id ->
        let*? theirs = theirs () in
        Lwt.map (fun result -> Result.map (fun _ -> id) (Result.bind result identified)) (request t "thread/resume" (on_thread_to_json { (on_thread theirs) with parent = Some id; no_turns = Some true }))
    | Fresh Kept ->
        let*? theirs = theirs () in
        Lwt.map (fun result -> Result.bind result identified) (request t "thread/start" (on_thread_to_json (on_thread theirs)))
    | Fresh (Ephemeral _) ->
        let*? theirs = theirs () in
        Lwt.map (fun result -> Result.bind result identified) (request t "thread/start" (on_thread_to_json { (on_thread theirs) with ephemeral = Some true }))
    | Forked { parent; through } ->
        let*? theirs = theirs () in
        Lwt.map
          (fun result ->
            Result.bind (Result.bind result identified) (fun id ->
                match String.equal id parent with true -> Error (Problem.Told "Codex gave the fork its parent's thread.") | false -> Ok id))
          (request t "thread/fork"
             (on_thread_to_json { (on_thread theirs) with parent = Some parent; through = Some through; ephemeral = Some false; no_turns = Some true }))
  in
  Hashtbl.replace t.loaded thread_id ();
  let native_turn = ref None and answer = ref Streaming.Reply.empty and messages = Hashtbl.create 4 and spent = ref Llm.unused in
  let activity = ref [] in
  let finished, finish = Lwt.task () in
  let emit event =
    answer := Streaming.Reply.heard !answer event;
    heard event
  in
  let left () =
    control None;
    t.ear <- Idle
  in
  let stopping, stopped = Lwt.wait () in
  let let_go () = match Lwt.is_sleeping stopping with true -> Lwt.wakeup_later stopped () | false -> () in
  let interrupted turn = Lwt.async (fun () -> Lwt.map (fun _ -> let_go ()) (request t "turn/interrupt" (interrupt_to_json { thread = thread_id; turn }))) in
  let settle outcome =
    match Lwt.state finished with
    | Sleep ->
        left ();
        Lwt.wakeup_later finish outcome
    | Return _ | Fail _ -> ()
  in
  let busy () =
    emit (Native_activity (List.rev_map snd !activity))
  in
  let in_turn (notice : notice) =
    match !native_turn with Some turn -> notice.thread = Some thread_id && Option.value ~default:turn notice.turn_id = turn | None -> false
  in
  let itemed (notice : notice) hear = Option.iter hear (Option.bind notice.item (told item_of_json)) in
  let notified method_ notice =
      match method_ with
      | Turn_started when notice.thread = Some thread_id && Option.is_none !native_turn ->
          native_turn := Option.bind notice.turn (fun (turn : progress) -> turn.id)
      | Agent_message_delta when in_turn notice -> (
          match (notice.item_id, notice.delta) with
          | Some id, Some delta ->
              let buffer = Option.value ~default:(Buffer.create 128) (Hashtbl.find_opt messages id) in
              Hashtbl.replace messages id buffer;
              Buffer.add_string buffer delta;
              emit (Message { item = Some id; text = Buffer.contents buffer })
          | _ -> ())
      | Command_output_delta when in_turn notice ->
          Option.iter (fun (key, more) -> emit (Command_said { key; more })) (Option.bind notice.item_id (fun key -> Option.map (fun more -> (key, more)) notice.delta))
      | Item_completed when in_turn notice ->
          itemed notice (fun item ->
              match item.type_ with
              | Agent_message -> Option.iter (fun text -> emit (Message { item = item.id; text })) item.text
              | Exited_review_mode -> Option.iter (fun text -> emit (Message { item = item.id; text })) item.review
              | Command_execution | File_change | Mcp_tool_call | Web_search ->
                  Option.iter (Hashtbl.remove t.changing) item.id;
                  Option.iter
                    (fun id ->
                      Option.iter
                        (fun _ ->
                          activity := List.remove_assoc id !activity;
                          busy ())
                        (List.assoc_opt id !activity))
                    item.id;
                  (match (item.type_, item.server, item.tool) with
                  | Command_execution, _, _ ->
                      Option.iter
                        (fun (line, code) ->
                          emit
                            (Own_tool
                               (Command_ran
                                  {
                                    key = Option.value ~default:"" item.id;
                                    line = Own_tools.script line;
                                    why = None;
                                    code;
                                    seconds = Option.fold ~none:0. ~some:Duration.to_seconds item.took;
                                    output = Option.value ~default:"" item.output;
                                  })))
                        (Option.bind item.command (fun line -> Option.map (fun code -> (line, code)) item.exit_code));
                      emit Files_touched
                  | File_change, _, _ -> emit Files_touched
                  | Mcp_tool_call, Some server, Some tool when not (String.equal server Own_server.ours) ->
                      emit
                        (Own_server
                           {
                             server;
                             tool;
                             outcome =
                               Option.fold
                                 ~none:(Ok (Option.fold ~none:"" ~some:Own_server.said (Option.bind item.result (fun result -> result.content))))
                                 ~some:(fun (problem : problem) -> Error (Option.value ~default:"" problem.message))
                                 item.error;
                           })
                  | (Mcp_tool_call | Web_search | Agent_message | Exited_review_mode), _, _ -> ()))
      | Item_started when in_turn notice ->
          itemed notice (fun item ->
              let began work =
                Option.iter (fun id -> activity := (id, work) :: List.remove_assoc id !activity; busy ()) item.id
              in
              match item.type_ with
              | Command_execution -> began (Running_command { key = Option.value ~default:"" item.id; line = Own_tools.script (Option.value ~default:"a command" item.command); why = None; runtime = Wire.pid t.wire })
              | Mcp_tool_call -> began (Calling_integration item.tool)
              | File_change -> Option.iter (fun id -> Hashtbl.replace t.changing id (List.map (fun (changed : changed) -> changed.path) (Option.value ~default:[] item.changes))) item.id
              | Web_search -> began Searching_web
              | Agent_message | Exited_review_mode -> ())
      | Token_usage_updated when in_turn notice ->
          let last = Option.bind notice.usage (fun usage -> usage.last) in
          let count field = Option.value ~default:0 (Option.bind last field) in
          let cached = count (fun last -> last.cached) in
          spent :=
            {
              Llm.input = !spent.input + max 0 (count (fun last -> last.input) - cached);
              cached = !spent.cached + cached;
              output = !spent.output + count (fun last -> last.output);
              written = !spent.written + count (fun last -> last.written);
            };
          emit (Usage !spent)
      | Turn_completed when in_turn notice -> (
          let turn = Option.value ~default:{ id = None; status = None; error = None } notice.turn in
          let finished reply = settle (Ok ({ reply; thread = thread_id; turn = Option.value ~default:"" !native_turn } : turned)) in
          match (turn.id = !native_turn, turn.status, turn.error) with
          | true, Some Completed, _ ->
              emit (Stopped "end_turn");
              finished !answer
          | true, Some Failed, Some { kind; message } ->
              let failed =
                Streaming.Event.Failed
                  (Option.fold
                     ~none:(Streaming.Failure.Unknown (Derived.Words.spoken message))
                     ~some:(function
                       | Usage_limit_exceeded -> Streaming.Failure.Usage_limit { runtime = Codex; resets = None }
                       | Unauthorized -> Signed_out Codex
                       | Server_overloaded -> Overloaded)
                     kind)
              in
              emit failed;
              finished (Streaming.Reply.heard !answer failed)
          | true, _, _ ->
              settle (Error (Problem.Told (Option.value ~default:"Codex did not complete its turn." (Option.bind turn.error (fun (problem : problem) -> problem.message)))))
          | false, _, _ -> ())
      | _ -> ()
  in
  t.ear <-
    Turn
      {
        notified;
        asked = (match servers with Kept_off -> fun _ -> Lwt.return Own_server.Declined | Theirs { asked; _ } -> asked);
        own = (match own with Shut -> fun _ -> Lwt.return Own_server.Declined | Open { asked; _ } -> asked);
        closed = (fun reason -> settle (Error reason));
        over = Lwt.catch (fun () -> Lwt.map ignore (Lwt.protected finished)) (fun _ -> Lwt.return_unit);
      };
  Lwt.on_cancel finished (fun () ->
      left ();
      t.stopping <- stopping;
      Option.iter interrupted !native_turn);
  let started =
    match operation with
    | Prompt { text; images } -> request t "turn/start" (prompt_to_json { thread = thread_id; input = input ~images text; effort = settings.effort })
    | Review_working_tree -> request t "review/start" (review_to_json { thread = thread_id; delivery = Inline; target = { type_ = Uncommitted } })
  in
  Lwt.async (fun () ->
      Lwt.map
        (function
          | Error report ->
              let_go ();
              settle (Error report)
          | Ok started -> (
              match Option.bind (Option.bind (told begun_of_json started) (fun begun -> begun.turn)) (fun (turn : progress) -> turn.id) with
              | None ->
                  let_go ();
                  settle (Error (Problem.Told "Codex did not identify its turn."))
              | Some turn_id -> (
                  let unknown = Option.is_none !native_turn in
                  native_turn := Some turn_id;
                  match (Lwt.state finished, operation) with
                  | Fail _, _ -> if unknown then interrupted turn_id
                  | Return _, _ | Sleep, Review_working_tree -> ()
                  | Sleep, Prompt _ ->
                      control
                        (Some
                           (fun text ->
                             Lwt.map
                               (fun response ->
                                 Result.bind (Result.map_error Problem.words response) (fun response ->
                                     match told accepted_of_json response with
                                     | Some { turn = Some accepted } when accepted = turn_id -> Ok ()
                                     | _ -> Error "Codex did not confirm the correction for the active turn."))
                               (request t "turn/steer" (steered_to_json { thread = thread_id; expected = turn_id; input = input text })))))))
        started);
  finished

let live t = match t.standing with Open -> `Live | Gone _ -> `Closed
