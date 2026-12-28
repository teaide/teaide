open Lwt.Syntax
open Jsonkit.Primitives
open Derived.Lenient

type turned = { reply : Streaming.Reply.t; session : string; mark : string; cost : float option }

(** Whether the wire is open, or why it closed. *)
type standing = Open | Gone of Problem.t

type spent = { dollars : float option [@key "costUSD"] [@option] } [@@deriving of_json]

(** The lines a turn reads or writes itself; the rest are only heard. *)
type kind =
  | Control_request [@name "control_request"]
  | Control_response [@name "control_response"]
  | User [@name "user"]
  | Assistant [@name "assistant"]
  | Result [@name "result"]
[@@deriving json] [@@compact_variants]

(** What a turn needs of a line, besides the events it carries. *)
type line = {
  type_ : string option; [@key "type"] [@option]
  session_id : string option; [@option]
  uuid : string option; [@option]
  parent_tool_use_id : Derived.Foreign.t option; [@option]
  replayed : bool option; [@key "isReplay"] [@option]
  model_usage_since_last_result : spent Derived.Keyed.t option; [@option]
  total_cost_usd : float option; [@option]
}
[@@deriving of_json]

(** What Claude Code and TeaIDE ask each other of the process itself. *)

type subtype = Can_use_tool [@name "can_use_tool"] | Mcp_status [@name "mcp_status"] | Get_settings [@name "get_settings"] [@@deriving json] [@@compact_variants]
type question = { subtype : subtype; tool_name : string option; [@option] tool_use_id : string option; [@option] input : Derived.Foreign.t option [@option] } [@@deriving of_json]
type asked = { request_id : string; request : question } [@@deriving of_json]
type facts = { read_only : bool option [@key "readOnly"] [@option] } [@@deriving of_json]
type offered = { name : string; annotations : facts option [@option] } [@@deriving of_json]
type connected = { name : string; tools : offered list option [@option] } [@@deriving of_json]
type fenced = { enabled : bool option; [@option] excluded : string list option [@key "excludedCommands"] [@option] } [@@deriving of_json]
type ruled_by = { ask : string list option [@option] } [@@deriving of_json]
type effective = { sandbox : fenced option; [@option] permissions : ruled_by option [@option] } [@@deriving of_json]
type status = { servers : connected list option; [@key "mcpServers"] [@option] effective : effective option [@option] } [@@deriving of_json]
type responded = { response : status option [@option] } [@@deriving of_json]
type told = { response : responded } [@@deriving of_json]
type wanted = { subtype : subtype } [@@deriving to_json]
type want = { type_ : kind; [@key "type"] request_id : string; request : wanted } [@@deriving to_json]
type behavior = Allow [@name "allow"] | Deny [@name "deny"] [@@deriving to_json] [@@compact_variants]

type ruling = {
  behavior : behavior;
  input : Derived.Foreign.t option; [@key "updatedInput"] [@option] [@drop_default]
  message : string option; [@option] [@drop_default]
}
[@@deriving to_json]

type success = Success [@name "success"] [@@deriving to_json] [@@compact_variants]
type ruled = { subtype : success; request_id : string; response : ruling } [@@deriving to_json]
type reply = { type_ : kind; [@key "type"] response : ruled } [@@deriving to_json]

(** A request of Claude Code TeaIDE has no answer to: it is told so, as it waits for a reply to each. *)

type unread = { type_ : kind; [@key "type"] request_id : string } [@@deriving of_json]
type failure = Error_ [@name "error"] [@@deriving to_json] [@@compact_variants]
type unanswered = { subtype : failure; request_id : string; error : string } [@@deriving to_json]
type excuse = { type_ : kind; [@key "type"] response : unanswered } [@@deriving to_json]

(** A tool call in an assistant's message, or its answer in the message after it. *)
type piece_kind = Tool_use [@name "tool_use"] | Tool_result [@name "tool_result"] [@@deriving of_json] [@@compact_variants]

type piece = {
  type_ : piece_kind; [@key "type"]
  id : string option; [@option]
  name : string option; [@option]
  answered : string option; [@key "tool_use_id"] [@option]
  input : Derived.Foreign.t option; [@option]
  content : Derived.Foreign.t option; [@option]
  is_error : bool option; [@option]
}
[@@deriving of_json]

type pieces = { content : piece list option [@option] } [@@deriving of_json]
type carrying = { message : pieces; detail : Derived.Foreign.t option [@key "tool_use_result"] [@option] } [@@deriving of_json]

(** What a tool of a server does, as the server says. *)
type touch = Reads | May_change

(** Whether every command it was not asked to let out stays in its sandbox, by its settings with the person's own in them. *)
type fence = Whole | Gated

(** Who hears the process: nobody, or the running turn, each line and the wire closing. *)
type ear = Idle | Turn of { line : Derived.Foreign.t -> unit; closed : Problem.t -> unit }

type t = {
  wire : Wire.t;
  touches : (string, touch) Hashtbl.t;  (** The servers' tools by the name Claude Code gives them, as it last listed them. *)
  listed : unit Lwt_condition.t;  (** Signalled when it listed them. *)
  settled : fence Lwt_condition.t;  (** Signalled when it told its settings. *)
  mutable ear : ear;
  mutable standing : standing;
  gone : Problem.t Lwt.t;  (** Resolves once the wire closed. *)
  mutable total : float;  (** [total_cost_usd] as the process last reported it. *)
}

(** What TeaIDE says to a request of Claude Code: what it rules, or why it cannot. *)
type said = Ruling of ruling | Excuse of string

let answered wire request_id ~over work =
  let send said =
    Wire.send wire
      (match said with
      | Ruling response -> reply_to_json { type_ = Control_response; response = { subtype = Success; request_id; response } }
      | Excuse error -> excuse_to_json { type_ = Control_response; response = { subtype = Error_; request_id; error } })
  in
  Owed.answered ~over ~send ~otherwise:(fun lack -> Excuse (Owed.explained lack)) work

let opened wire =
  let gone, go = Lwt.wait () in
  let t = { wire; touches = Hashtbl.create 16; listed = Lwt_condition.create (); settled = Lwt_condition.create (); ear = Idle; standing = Open; gone; total = 0. } in
  let rec read () =
    let* line = Wire.receive wire in
    match line with
    | None ->
        let+ ended = Wire.ended wire in
        let reason = match t.standing with Gone reason -> reason | Open -> Problem.Ended ended in
        t.standing <- Gone reason;
        Lwt.wakeup_later go reason;
        (match t.ear with Idle -> () | Turn { closed; _ } -> closed reason)
    | Some json ->
        (match (t.ear, Derived.Foreign.read unread_of_json json) with
        | Turn { line; _ }, _ -> line json
        | Idle, Ok { type_ = Control_request; request_id } -> answered wire request_id ~over:Lwt.return_unit (fun () -> Lwt.return (Excuse ""))
        | Idle, (Ok _ | Error _) -> ());
        read ()
  in
  Lwt.async read;
  t

let turn ?(servers = Own_server.Kept_off) ?(own = Own_tools.Shut) t history ~heard ~control =
  match t.standing with
  | Gone reason -> Lwt.return_error reason
  | Open ->
      let pending = ref 0 and session = ref "" and mark = ref "" and answer = ref Streaming.Reply.empty in
      let results = ref [] and failure = ref None and cost = ref None in
      let finished, finish = Lwt.task () in
      let over = Lwt.catch (fun () -> Lwt.map ignore (Lwt.protected finished)) (fun _ -> Lwt.return_unit) in
      let settle outcome =
        match Lwt.state finished with
        | Sleep ->
            control None;
            t.ear <- Idle;
            Lwt.wakeup_later finish outcome
        | Return _ | Fail _ -> ()
      in
      let write message =
        incr pending;
        Lwt.catch
          (fun () -> Lwt.map Result.ok (Wire.send t.wire (Claude.said message)))
          (fun problem ->
            decr pending;
            let told = Problem.Told (match problem with Failure report -> report | problem -> Printexc.to_string problem) in
            Lwt.map Result.error (Duration.timeout (Duration.of_seconds 4.) ~late:told (Lwt.protected t.gone)))
      in
      let calls = Hashtbl.create 4 and working = Hashtbl.create 4 in
      let ruled ({ request_id; request } : asked) =
        let allowed = Ruling { behavior = Allow; input = request.input; message = None } in
        let refused why = Ruling { behavior = Deny; input = None; message = Some why } in
        let name = Option.value ~default:"" request.tool_name in
        match (request.subtype, Own_server.of_wire_name ~arguments:request.input name, servers) with
        | (Mcp_status | Get_settings), _, _ -> Lwt.return (Excuse "TeaIDE asks this, and does not answer it.")
        | Can_use_tool, Some { server; _ }, _ when String.equal server Own_server.ours -> Lwt.return allowed
        | Can_use_tool, Some call, Theirs { asked; _ } -> (
            let known () = Hashtbl.find_opt t.touches name in
            let* touch =
              match known () with
              | Some _ as touch -> Lwt.return touch
              | None ->
                  let listed = Lwt_condition.wait t.listed in
                  let* () = Wire.send t.wire (want_to_json { type_ = Control_request; request_id = "teaide-" ^ request_id; request = { subtype = Mcp_status } }) in
                  Lwt.map known (Duration.timeout (Duration.of_seconds 3.) ~late:() listed)
            in
            match touch with
            | Some Reads -> Lwt.return allowed
            | Some May_change | None ->
                Lwt.map
                  (function
                    | Own_server.Allowed -> allowed
                    | Declined ->
                        refused
                          "The person did not allow this call now. Do not make it again in this turn: say in a sentence what it would have done and what is left for them.")
                  (asked call))
        | Can_use_tool, None, _ -> (
            match (own, Own_tools.of_claude name request.input) with
            | Shut, _ | Open _, None -> Lwt.return (refused "TeaIDE does not give this tool to the chat.")
            | Open { asked; _ }, Some ask ->
                let* fence =
                  match ask with
                  | Command { ground = Unsettled; _ } ->
                      let told = Lwt_condition.wait t.settled in
                      let* () = Wire.send t.wire (want_to_json { type_ = Control_request; request_id = "teaide-" ^ request_id; request = { subtype = Get_settings } }) in
                      Duration.timeout (Duration.of_seconds 3.) ~late:Gated told
                  | Command { ground = Outside; _ } | Reading _ | Writing _ | Reaching _ | Page _ | Words _ | Another _ -> Lwt.return Gated
                in
                let+ answer = match fence with Whole -> Lwt.return Own_server.Allowed | Gated -> asked ask in
                (match answer with
                  | Own_server.Allowed ->
                      Option.iter (fun id -> Option.iter (fun (call, _) -> Hashtbl.replace working id (call, Unix.gettimeofday ())) (Hashtbl.find_opt working id)) request.tool_use_id;
                      allowed
                  | Declined -> refused "The person did not allow this now. Do not try it again in this turn or another way round: say in a sentence what it would have done and what is left for them."))
        | Can_use_tool, Some _, Kept_off -> Lwt.return (refused "TeaIDE does not give this tool to the chat.")
      in
      let listed servers =
        List.iter
          (fun (server : connected) ->
            List.iter
              (fun (tool : offered) ->
                Hashtbl.replace t.touches
                  (Own_server.wire_name { server = server.name; tool = tool.name; arguments = None })
                  (match Option.bind tool.annotations (fun facts -> facts.read_only) with Some true -> Reads | Some false | None -> May_change))
              (Option.value ~default:[] server.tools))
          servers;
        Lwt_condition.broadcast t.listed ()
      in
      let settled { sandbox; permissions } =
        let asks = Option.value ~default:[] (Option.bind permissions (fun rules -> rules.ask)) in
        let elsewhere rule = List.exists (fun prefix -> String.starts_with ~prefix rule) [ "Read("; "mcp__" ] in
        Lwt_condition.broadcast t.settled
          (match sandbox with
          | Some { enabled = Some true; excluded = None | Some [] } when List.for_all elsewhere asks -> Whole
          | Some _ | None -> Gated)
      in
      let busy () =
        let begun = List.sort (fun (_, (_, one)) (_, (_, other)) -> Float.compare one other) (List.of_seq (Hashtbl.to_seq working)) in
        heard (Streaming.Event.Native_activity (List.filter_map (fun (key, (call, _)) -> Own_tools.doing ~key ~runtime:(Wire.pid t.wire) call) begun))
      in
      let traced json =
        Result.iter
          (fun ({ message = { content }; detail } : carrying) ->
            List.iter
              (fun piece ->
                match (piece.type_, piece.id, Option.bind piece.name (Own_server.of_wire_name ~arguments:None), piece.answered) with
                | Tool_use, Some id, Some call, _ when not (String.equal call.server Own_server.ours) -> Hashtbl.replace calls id call
                | Tool_use, Some id, None, _ ->
                    Option.iter (fun call -> Hashtbl.replace working id (call, Unix.gettimeofday ()); busy ()) (Option.bind piece.name (fun name -> Own_tools.called name piece.input))
                | Tool_result, _, _, Some id ->
                    Option.iter
                      (fun (call, began) ->
                        Hashtbl.remove working id;
                        let said = Option.fold ~none:"" ~some:Own_server.said piece.content in
                        List.iter heard (Own_tools.ended ~key:id call ~seconds:(Unix.gettimeofday () -. began) ~said ~detail);
                        busy ())
                      (Hashtbl.find_opt working id);
                    Option.iter
                      (fun ({ server; tool; arguments = _ } : Own_server.t) ->
                        Hashtbl.remove calls id;
                        let said = Option.fold ~none:"" ~some:Own_server.said piece.content in
                        heard (Streaming.Event.Own_server { server; tool; outcome = (match piece.is_error with Some true -> Error said | Some false | None -> Ok said) }))
                      (Hashtbl.find_opt calls id)
                | (Tool_use | Tool_result), _, _, _ -> ())
              (Option.value ~default:[] content))
          (Derived.Foreign.read carrying_of_json json)
      in
      let hear json =
          let said = Streaming.Claude_code.events_of json in
          Result.iter
            (fun line ->
              Option.iter (fun id -> session := id) line.session_id;
              traced json;
              match (Option.bind line.type_ (Derived.Word.read kind_of_json), line) with
              | Some Control_request, _ ->
                  Result.fold
                    ~ok:(fun (asked : asked) -> answered t.wire asked.request_id ~over (fun () -> ruled asked))
                    ~error:(fun _ ->
                      Result.iter
                        (fun ({ request_id; _ } : unread) -> answered t.wire request_id ~over (fun () -> Lwt.return (Excuse "TeaIDE does not answer this kind of request.")))
                        (Derived.Foreign.read unread_of_json json))
                    (Derived.Foreign.read asked_of_json json)
              | Some Control_response, _ ->
                  Result.iter
                    (fun ({ response = { response } } : told) ->
                      Option.iter listed (Option.bind response (fun (status : status) -> status.servers));
                      Option.iter settled (Option.bind response (fun (status : status) -> status.effective)))
                    (Derived.Foreign.read told_of_json json)
              | Some User, { replayed = Some true; _ } -> pending := max 0 (!pending - 1)
              | Some Assistant, { parent_tool_use_id = None; uuid; _ } ->
                  Option.iter (fun id -> mark := id) uuid;
                  List.iter heard said
              | Some Result, { model_usage_since_last_result; total_cost_usd; _ } -> (
                  List.iter heard said;
                  List.iter
                    (function
                      | Streaming.Event.Result { text; usage } -> results := (text, usage) :: !results
                      | Failed _ as failed -> failure := Some failed
                      | _ -> ())
                    said;
                  let spent =
                    Option.fold
                      ~none:(Option.map (fun total -> total -. t.total) total_cost_usd)
                      ~some:(fun (Derived.Keyed.Keyed models) -> Some (List.fold_left (fun sum (_, { dollars }) -> sum +. Option.value ~default:0. dollars) 0. models))
                      model_usage_since_last_result
                  in
                  Option.iter (fun total -> t.total <- total) total_cost_usd;
                  cost := Option.fold ~none:!cost ~some:(fun spent -> Some (Option.value ~default:0. !cost +. spent)) spent;
                  match !pending with
                  | 0 ->
                      let ending =
                        Option.value !failure
                          ~default:
                            (Streaming.Event.Result
                               {
                                 text = String.concat "\n\n" (List.rev_map fst !results);
                                 usage =
                                   List.fold_left
                                     (fun (sum : Llm.usage) (_, (usage : Llm.usage)) ->
                                       { input = sum.input + usage.input; output = sum.output + usage.output; cached = sum.cached + usage.cached; written = sum.written + usage.written })
                                     Llm.unused !results;
                               })
                      in
                      settle (Ok { reply = Streaming.Reply.heard !answer ending; session = !session; mark = !mark; cost = !cost })
                  | _ -> failure := None)
              | (Some (User | Assistant) | None), _ ->
                  List.iter
                    (fun event ->
                      answer := Streaming.Reply.heard !answer event;
                      heard (match event with Composing name -> Composing (Claude.own_tool name) | event -> event))
                    said)
            (Derived.Foreign.read line_of_json json)
      in
      t.ear <- Turn { line = hear; closed = (fun reason -> settle (Error reason)) };
      Lwt.on_cancel finished (fun () ->
          control None;
          t.ear <- Idle;
          Lwt.async (fun () ->
              t.standing <- Gone (Told "The turn was stopped.");
              Wire.close t.wire));
      Lwt.async (fun () ->
          let+ written = write history in
          match (written, Lwt.state finished) with
          | _, (Return _ | Fail _) -> ()
          | Error report, Sleep -> settle (Error report)
          | Ok (), Sleep ->
              control
                (Some
                   (fun said ->
                     match Lwt.state finished with
                     | Sleep -> Lwt.map (Result.map_error Problem.words) (write [ { Llm.role = User; parts = [ Text said ] } ])
                     | Return _ | Fail _ -> Lwt.return_error "The turn ended before it could take the message.")));
      finished

let live t = match t.standing with Open -> `Live | Gone _ -> `Closed

let closed t =
  t.standing <- Gone (Told "Claude Code was stopped.");
  Wire.close t.wire
