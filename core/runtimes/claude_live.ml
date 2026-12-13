open Lwt.Syntax

type turned = { reply : Streaming.Reply.t; session : string; mark : string; cost : float option }

(** Whether the wire is open, or why it closed. *)
type standing = Open | Gone of string

type t = {
  wire : Wire.t;
  mutable listener : Yojson.Safe.t -> unit;  (** The running turn's ear for each line. *)
  mutable closing : string -> unit;  (** The running turn's ear for the wire closing. *)
  mutable standing : standing;
  mutable total : float;  (** [total_cost_usd] as the process last reported it. *)
}

let opened wire =
  let t = { wire; listener = ignore; closing = ignore; standing = Open; total = 0. } in
  let rec read () =
    let* line = Wire.receive wire in
    match line with
    | None ->
        let reason = "Claude Code closed." in
        t.standing <- Gone reason;
        t.closing reason;
        Lwt.return_unit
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
      let open Yojson.Safe.Util in
      let text key json = to_string_option (member key json) in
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
            Lwt.return_error (match problem with Failure report -> report | problem -> Printexc.to_string problem))
      in
      t.closing <- (fun reason -> settle (Error reason));
      t.listener <-
        (fun json ->
          Option.iter (fun id -> session := id) (text "session_id" json);
          match text "type" json with
          | Some "user" when member "isReplay" json = `Bool true -> pending := max 0 (!pending - 1)
          | Some "assistant" when member "parent_tool_use_id" json = `Null ->
              Option.iter (fun id -> mark := id) (text "uuid" json);
              List.iter heard (Streaming.Claude_code.parsed (Yojson.Safe.to_string json))
          | Some "result" -> (
              let said = Streaming.Claude_code.parsed (Yojson.Safe.to_string json) in
              List.iter heard said;
              List.iter
                (function
                  | Streaming.Event.Result { text; usage } -> results := (text, usage) :: !results
                  | Failed _ as failed -> failure := Some failed
                  | _ -> ())
                said;
              let spent =
                match member "model_usage_since_last_result" json with
                | `Assoc models -> Some (List.fold_left (fun sum (_, model) -> sum +. Option.value ~default:0. (to_number_option (member "costUSD" model))) 0. models)
                | _ -> Option.map (fun total -> total -. t.total) (to_number_option (member "total_cost_usd" json))
              in
              Option.iter (fun total -> t.total <- total) (to_number_option (member "total_cost_usd" json));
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
          | Some _ | None ->
              List.iter
                (fun event ->
                  answer := Streaming.Reply.heard !answer event;
                  heard event)
                (Streaming.Claude_code.parsed (Yojson.Safe.to_string json)));
      Lwt.on_cancel finished (fun () ->
          control None;
          t.listener <- ignore;
          t.closing <- ignore;
          Lwt.async (fun () ->
              t.standing <- Gone "The turn was stopped.";
              Wire.close t.wire));
      let* written = write history in
      (match written with
      | Error report -> settle (Error report)
      | Ok () ->
          control
            (Some
               (fun said ->
                 match Lwt.state finished with
                 | Sleep -> write [ { Llm.role = User; parts = [ Text said ] } ]
                 | Return _ | Fail _ -> Lwt.return_error "The turn ended before it could take the message.")));
      finished

let live t = match t.standing with Open -> `Live | Gone _ -> `Closed

let closed t =
  t.standing <- Gone "Claude Code was stopped.";
  Wire.close t.wire
