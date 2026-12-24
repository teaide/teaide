open Lwt.Syntax
open Jsonkit.Primitives
open Derived.Lenient

type turned = { reply : Streaming.Reply.t; session : string; mark : string; cost : float option }

(** Whether the wire is open, or why it closed. *)
type standing = Open | Gone of Problem.t

type spent = { dollars : float option [@key "costUSD"] [@option] } [@@deriving of_json]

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

type t = {
  wire : Wire.t;
  mutable listener : Derived.Foreign.t -> unit;  (** The running turn's ear for each line. *)
  mutable closing : Problem.t -> unit;  (** The running turn's ear for the wire closing. *)
  mutable standing : standing;
  gone : Problem.t Lwt.t;  (** Resolves once the wire closed. *)
  mutable total : float;  (** [total_cost_usd] as the process last reported it. *)
}

let opened wire =
  let gone, go = Lwt.wait () in
  let t = { wire; listener = ignore; closing = ignore; standing = Open; gone; total = 0. } in
  let rec read () =
    let* line = Wire.receive wire in
    match line with
    | None ->
        let+ ended = Wire.ended wire in
        let reason = match t.standing with Gone reason -> reason | Open -> Problem.Ended ended in
        t.standing <- Gone reason;
        Lwt.wakeup_later go reason;
        t.closing reason
    | Some json ->
        t.listener json;
        read ()
  in
  Lwt.async read;
  t

let turn t history ~heard ~control =
  match t.standing with
  | Gone reason -> Lwt.return_error reason
  | Open ->
      let pending = ref 0 and session = ref "" and mark = ref "" and answer = ref Streaming.Reply.empty in
      let results = ref [] and failure = ref None and cost = ref None in
      let finished, finish = Lwt.task () in
      let settle outcome =
        match Lwt.state finished with
        | Sleep ->
            control None;
            t.listener <- ignore;
            t.closing <- ignore;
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
      t.closing <- (fun reason -> settle (Error reason));
      t.listener <-
        (fun json ->
          let said = Streaming.Claude_code.events_of json in
          Result.iter
            (fun line ->
              Option.iter (fun id -> session := id) line.session_id;
              match line with
              | { type_ = Some "user"; replayed = Some true; _ } -> pending := max 0 (!pending - 1)
              | { type_ = Some "assistant"; parent_tool_use_id = None; uuid; _ } ->
                  Option.iter (fun id -> mark := id) uuid;
                  List.iter heard said
              | { type_ = Some "result"; model_usage_since_last_result; total_cost_usd; _ } -> (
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
              | _ ->
                  List.iter
                    (fun event ->
                      answer := Streaming.Reply.heard !answer event;
                      heard (match event with Composing name -> Composing (Claude.own_tool name) | event -> event))
                    said)
            (Derived.Foreign.read line_of_json json));
      Lwt.on_cancel finished (fun () ->
          control None;
          t.listener <- ignore;
          t.closing <- ignore;
          Lwt.async (fun () ->
              t.standing <- Gone (Told "The turn was stopped.");
              Wire.close t.wire));
      let* written = write history in
      (match written with
      | Error report -> settle (Error report)
      | Ok () ->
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
