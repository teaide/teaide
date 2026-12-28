module Wire = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type arguments = {
    command : string option; [@option]
    branch : string option; [@option]
    name : string option; [@option]
    amend : bool option; [@option]
    message : string option; [@option]
    paths : string list option; [@option]
    agent : string option; [@option]
  }
  [@@deriving of_json]
end

type question = Plain of Protocol.consent_call | Steered of { call : Protocol.consent_call; by : string * string list }

let steering ~untrusted sources call =
  let covers source (outside : Handler.outside) =
    match ((source : Value.source), outside) with
    | Driver name, Answers named when String.equal name named || String.starts_with ~prefix:(named ^ ".") name -> Some name
    | (File written | Search written), Root root when Tools.place written = `Root root -> Some written
    | (File _ | Search _ | Command | Child | Driver _), (Answers _ | Root _) -> None
  in
  match List.sort_uniq String.compare (List.filter_map (fun source -> List.find_map (covers source) (Handler.Answers "fetch" :: untrusted)) sources) with
  | [] -> Plain call
  | first :: rest -> Steered { call; by = (first, rest) }

let teagent : Device.question -> question = function
  | Plain question -> Plain (Teagent_question { question })
  | Steered { question; by = [] } -> Steered { call = Teagent_question { question }; by = ("text from outside", []) }
  | Steered { question; by = first :: rest } -> Steered { call = Teagent_question { question }; by = (first, rest) }

let arguments json =
  Result.value ~default:{ Wire.command = None; branch = None; name = None; amend = None; message = None; paths = None; agent = None }
    (Derived.read (Derived.Object.first Wire.arguments_of_json) json)

let reach = function
  | Protocol.Integration_call { integration = "terminal"; arguments = given; _ } -> (
      match Option.map Shell_reach.of_script (arguments given).command with
      | Some Reads -> Protocol.Call_reads
      | Some (Changes _) | None -> Call_changes)
  | Command_call { reach; _ } -> reach
  | Integration_call _ | Command_proposal _ | Teagent_question _ | App_rights _ | Toolchain_switch _ | App_install _ | Microphone_call _ -> Call_changes

let binding = function
  | Protocol.Integration_call { integration = "terminal"; arguments = given; _ } ->
      Option.bind (arguments given).command (fun command -> if String.trim command <> "" then Some (Shell_grant.of_command command) else None)
  | Integration_call _ | Command_call _ | Command_proposal _ | Teagent_question _ | App_rights _ | Toolchain_switch _ | App_install _ | Microphone_call _ -> None

type provenance = Shipped | Made | Foreign | Serving of string
type hand = Steers | Looks
type cause = Input of { by : Protocol.steerer; control : Yojson.Safe.t; hand : hand } | Unattended
type answerer = Person of Protocol.steerer | Card

let answerer provenance cause question =
  match (provenance, cause, question) with
  | Shipped, Input { by; hand = Steers; _ }, Plain _ -> Person by
  | Serving served, Input { by; hand = Steers; _ }, Plain (Integration_call { integration; _ }) when String.equal served integration -> Person by
  | (Shipped | Serving _), Input { hand = Looks; _ }, Plain _
  | (Shipped | Serving _), Input _, Steered _
  | (Shipped | Serving _), Unattended, _
  | Serving _, Input _, Plain _
  | (Made | Foreign), _, _ ->
      Card

type widget = { widget : Protocol.widget_id; title : string; provenance : provenance; cause : cause }

let named events = function
  | Protocol.For_agent agent ->
      "Agent "
      ^ Option.value ~default:(let (Protocol.Agent_id id) = agent in id)
          (List.find_map
             (fun (event : Protocol.event) ->
               match event.body with
               | Agent_spawned { agent = known; title; task; _ } when known = agent ->
                   Some
                     (Option.value title
                        ~default:
                          (let first = List.hd (String.split_on_char '\n' (String.trim task)) in
                           if String.length first > 60 then String.sub first 0 57 ^ "…" else first))
               | _ -> None)
             events)
  | For_widget (Widget_id widget) -> "Widget " ^ widget
  | For_review (Pull_id pull) -> "The review of " ^ pull
  | For_teaide -> "TeaIDE"

(** What a card says: worded here from the call, or the caller's own plain words. *)
type wording = From_call | Worded of string

let offered ?question log ~session asker ~who ~control ~wording call steered =
  let said =
    match wording with
    | Worded said -> said
    | From_call -> (
    match call with
    | Protocol.Integration_call { integration; tool; arguments = given } -> (
        let given = arguments given in
        let text value = Option.value ~default:"" value in
        let paths () = String.concat ", " (Option.value ~default:[] given.paths) in
        match (integration, tool) with
        | "git", "git_checkout" -> who ^ " wants to switch the branch to " ^ text given.branch
        | "git", ("git_create_branch" | "git_branch_create") -> who ^ " wants to create the branch " ^ text given.name
        | "git", "git_branch_delete" -> who ^ " wants to delete the branch " ^ text given.name
        | "git", "git_commit" -> (
            match (given.amend, text given.message) with
            | Some true, "" -> who ^ " wants to amend the last commit"
            | Some true, message -> who ^ " wants to amend the last commit as “" ^ message ^ "”"
            | _, message -> who ^ " wants to commit “" ^ message ^ "”")
        | "git", "git_stage" -> who ^ " wants to stage " ^ paths ()
        | "git", "git_unstage" -> who ^ " wants to unstage " ^ paths ()
        | "git", "git_discard" -> who ^ " wants to discard the changes to " ^ paths ()
        | "git", ("git_push" | "git_pull" | "git_fetch") -> who ^ " wants to " ^ String.sub tool 4 (String.length tool - 4)
        | "git", _ ->
            who ^ " wants to run git " ^ String.map (function '_' -> ' ' | c -> c) (if String.starts_with ~prefix:"git_" tool then String.sub tool 4 (String.length tool - 4) else tool)
        | "terminal", _ -> (
            match List.filter (fun line -> String.trim line <> "") (String.split_on_char '\n' (text given.command)) with
            | [] -> who ^ " wants to run the task " ^ text given.name
            | lines ->
                who ^ " wants to run "
                ^ (match lines with [ line ] -> line | _ -> Printf.sprintf "a %d-line shell script" (List.length lines))
                ^ match Shell_reach.of_script (text given.command) with Reads -> ", which only reads" | Changes change -> "; " ^ Shell_reach.said change)
        | "lane", "run" -> (
            match given.agent with
            | Some agent -> agent ^ " wants to run " ^ text given.command ^ " in its lane"
            | _ -> who ^ " wants to run " ^ text given.command ^ " in a lane")
        | _ -> who ^ " wants to call " ^ integration ^ "." ^ tool)
    | Command_call { title; choices; input; reach; _ } ->
        who ^ " wants to run " ^ title
        ^ (match choices with [] -> "" | _ :: _ -> " (" ^ String.concat ", " choices ^ ")")
        ^ Option.fold ~none:"" ~some:(fun noun -> " on " ^ noun) input
        ^ (match reach with Call_reads -> ", read only" | Call_changes -> "; what it changes waits for your review")
    | Command_proposal { title; _ } -> who ^ " wants to add the command " ^ title ^ " to this project"
    | Teagent_question { question } -> who ^ " asks: " ^ question
    | App_rights { title; rights; _ } -> who ^ " wants the rights of " ^ title ^ ": " ^ String.concat ", " rights
    | Toolchain_switch { switch; _ } -> who ^ " wants to use the opam switch " ^ switch
    | Microphone_call _ -> "Allow " ^ who ^ " to use your microphone?"
    | App_install { title; step; _ } -> (
        match (asker, step) with
        | Protocol.For_teaide, Protocol.Fresh_install -> "Install " ^ title ^ "?"
        | For_teaide, Grown_rights _ -> "Update " ^ title ^ "?"
        | (For_agent _ | For_widget _ | For_review _), Fresh_install -> who ^ " wants to install " ^ title
        | (For_agent _ | For_widget _ | For_review _), Grown_rights _ -> who ^ " wants to update " ^ title))
  in
  let consent = Protocol.Consent_id (Printf.sprintf "c%d" (Log.last log + 1)) in
  let binds =
    Option.map
      (function
        | Shell_grant.Programs (first, rest) -> Protocol.Shell_programs { programs = List.map Shell_grant.Program.to_string (first :: rest) }
        | Exact command -> Shell_command { command })
      (binding call)
  in
  ignore (Log.append log ~session (Consent_asked { consent; asker; call; steered; reach = Some (reach call); said = Some said; control; binds; question }));
  consent

let offer log ~session asker call = ignore (offered log ~session asker ~who:(named (Log.since log 0) asker) ~control:None ~wording:From_call call None)

let unsettled events =
  let answered = Hashtbl.create 16 in
  List.iter (fun (event : Protocol.event) -> match event.body with Consent_answered { consent; _ } -> Hashtbl.replace answered consent () | _ -> ()) events;
  List.filter
    (fun (event : Protocol.event) -> match event.body with Consent_asked { consent; _ } -> not (Hashtbl.mem answered consent) | _ -> false)
    events

(** One caller waiting for the answer of a card. *)
type waiter = { log : Log.t; consent : Protocol.consent_id }

let waiters : waiter list ref = ref []

type gone = Turn of Protocol.question_id | Last_run

let withdraw log ~session gone =
  let left consent (call : Protocol.consent_call) question =
    match (gone, call) with
    | Turn over, _ -> question = Some over
    | Last_run, (Toolchain_switch _ | App_rights _) -> Option.is_some question
    | Last_run, (Integration_call _ | Command_call _ | Command_proposal _ | Teagent_question _ | Microphone_call _ | App_install _) ->
        not (List.exists (fun waiter -> waiter.log == log && waiter.consent = consent) !waiters)
  in
  List.iter
    (fun (event : Protocol.event) ->
      match event.body with
      | Consent_asked { consent; call; question; _ } when left consent call question -> ignore (Log.append log ~session (Consent_answered { consent; grant = Grant_revoked; by = None }))
      | _ -> ())
    (unsettled (Log.since log 0))

let answered log ~session ~from consent pick =
  let waiter = { log; consent } in
  waiters := waiter :: !waiters;
  let left () = waiters := List.filter (fun other -> other != waiter) !waiters in
  let waits other = other.log == log && other.consent = consent in
  let opened (event : Protocol.event) = match event.body with Consent_asked asked -> asked.consent = consent | _ -> false in
  let answer = Log.awaited log ~from (function Protocol.Consent_answered { consent = known; grant; _ } when known = consent -> Some (pick grant) | _ -> None) in
  Lwt.on_cancel answer (fun () ->
      left ();
      if (not (List.exists waits !waiters)) && List.exists opened (unsettled (Log.since log 0)) then
        ignore (Log.append log ~session (Consent_answered { consent; grant = Grant_revoked; by = None })));
  Lwt.on_success answer (fun _ -> left ());
  answer

let remembered events asker requested =
  let scope = function
    | Protocol.For_widget (Widget_id widget) -> Some ("widget " ^ widget)
    | For_review _ | For_teaide -> None
    | For_agent agent ->
        List.find_map
          (fun (event : Protocol.event) ->
            match event.body with
            | Agent_spawned { agent = known; goal = Goal_id goal; _ } when known = agent -> Some ("goal " ^ goal)
            | _ -> None)
          events
  in
  let standing asker call =
    Option.bind (scope asker) (fun scope ->
        match (binding call, call) with
        | Some shell, _ -> Some (`Shell shell)
        | None, Protocol.Integration_call { integration = "terminal"; tool; arguments } -> Some (`Scoped (scope, `Called (tool, arguments)))
        | None, Integration_call { integration; tool; _ } -> Some (`Scoped (scope, `Tool (integration, tool)))
        | None, Command_call { command; shape; _ } -> Some (`Scoped (scope, `Shape (command, shape)))
        | None, Teagent_question { question } -> Some (`Scoped (scope, `Question question))
        | None, App_rights { app; rights; _ } -> Some (`Scoped (scope, `Rights (app, rights)))
        | None, Toolchain_switch { switch; _ } -> Some (`Scoped (scope, `Switch switch))
        | None, App_install { app; version; rights; _ } -> Some (`Scoped (scope, `Install (app, version, rights)))
        | None, (Microphone_call _ | Command_proposal _) -> None)
  in
  let revoked = List.filter_map (fun (event : Protocol.event) -> match event.body with Consent_answered { consent; grant = Grant_revoked; _ } -> Some consent | _ -> None) events in
  let granted =
    List.filter_map
      (fun (event : Protocol.event) ->
        match event.body with
        | Consent_answered { consent; grant = Always; _ } when not (List.mem consent revoked) ->
            List.find_map
              (fun (asked : Protocol.event) ->
                match asked.body with
                | Consent_asked { consent = known; asker; call; steered = None; _ } when known = consent -> standing asker call
                | _ -> None)
              events
        | _ -> None)
      events
  in
  match requested with
  | Steered _ -> None
  | Plain call ->
      Option.bind (standing asker call) (function
        | `Shell shell -> Option.map ignore (Shell_grant.covered ~granted:(List.filter_map (function `Shell given -> Some given | `Scoped _ -> None) granted) shell)
        | `Scoped _ as scoped -> Option.map ignore (List.find_opt (( = ) scoped) granted))

let asked ?question log ~session (asker : Protocol.asker) ~who ~control ~wording requested =
  let events = Log.since log 0 in
  let call, steered =
    match requested with
    | Plain call -> (call, None)
    | Steered { call; by = first, rest } -> (call, Some { Protocol.by = first :: rest })
  in
  let waiting =
    match asker with
    | For_widget _ ->
        List.find_map
          (fun (event : Protocol.event) ->
            match event.body with
            | Consent_asked { consent; asker = known; call = same; steered = alike; question = related; _ } when related = question && known = asker && same = call && alike = steered ->
                Some consent
            | _ -> None)
          (unsettled events)
    | For_agent _ | For_review _ | For_teaide -> None
  in
  match remembered events asker requested with
  | Some () -> Lwt.return Device.Agrees
  | None ->
      let from = Log.last log in
      let consent = match waiting with Some consent -> consent | None -> offered ?question log ~session asker ~who:(who events) ~control ~wording call steered in
      answered log ~session ~from consent (function Protocol.Once | Always -> Device.Agrees | Deny | Grant_revoked -> Device.Declines)

let ask ?question log ~session asker requested = asked ?question log ~session asker ~who:(fun events -> named events asker) ~control:None ~wording:From_call requested

let ask_worded log ~session asker ~said question = asked log ~session asker ~who:(fun events -> named events asker) ~control:None ~wording:(Worded said) question

let action tool =
  let rec after_last text =
    match Str.bounded_split (Str.regexp_string "___") text 2 with [ _; rest ] -> after_last rest | _ -> text
  in
  String.lowercase_ascii (String.map (function '_' | '-' -> ' ' | c -> c) (after_last tool))

let tool_said ~who ~app ~tool ~about =
  let sentence =
    match String.split_on_char '\n' (String.trim about) with
    | first :: _ ->
        let first = String.trim first in
        Option.fold ~none:first ~some:(fun stop -> String.sub first 0 (stop + 1)) (String.index_opt first '.')
    | [] -> ""
  in
  (if String.equal who app then app ^ " wants to " ^ action tool else who ^ " wants to " ^ action tool ^ " in " ^ app)
  ^ match sentence with "" -> "" | said -> ". " ^ (if String.length said > 160 then String.sub said 0 157 ^ "…" else said)

let widget_ask ?question log ~session (widget : widget) ~wording requested =
  asked ?question log ~session (For_widget widget.widget) ~who:(fun _ -> widget.title)
    ~control:(match widget.cause with Input { control; _ } -> Some control | Unattended -> None)
    ~wording requested

let performed log ~session asker by question run =
  let call = match question with Plain call | Steered { call; _ } -> call in
  ignore (Log.append log ~session (Integration_called { asker; call; by }));
  Lwt.map Result.ok (run ())

let gated log ~session asker question run =
  Lwt.bind (ask log ~session asker question) (function
    | Device.Declines -> Lwt.return_error `Declined
    | Agrees -> performed log ~session asker None question run)

let widget_gated ?question log ~session (widget : widget) ~wording requested run =
  match answerer widget.provenance widget.cause requested with
  | Person by -> performed log ~session (For_widget widget.widget) (Some by) requested run
  | Card ->
      Lwt.bind (widget_ask ?question log ~session widget ~wording requested) (function
        | Device.Declines -> Lwt.return_error `Declined
        | Agrees -> performed log ~session (For_widget widget.widget) None requested run)

let widget_remembered log (widget : widget) requested = remembered (Log.since log 0) (Protocol.For_widget widget.widget) requested

let granted log ~session asker ~said call =
  let from = Log.last log in
  let consent = offered log ~session asker ~who:(named (Log.since log 0) asker) ~control:None ~wording:(Worded said) call None in
  answered log ~session ~from consent Fun.id
