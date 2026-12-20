open Jsonkit.Primitives
open Derived.Lenient

(** A finished item of a Codex turn that ran a command. *)
type item = {
  type_ : string option; [@key "type"] [@option]
  command : string option; [@option]
  exit_code : int option; [@key "exitCode"] [@option]
  took : Duration.t option; [@key "durationMs"] [@option]
  aggregated_output : string option; [@key "aggregatedOutput"] [@option]
}
[@@deriving of_json]

let kept = 8_000

let tail output =
  match String.length output - kept with
  | over when over > 0 ->
      let cut = String.sub output over kept in
      Option.fold ~none:cut ~some:(fun newline -> String.sub cut (newline + 1) (String.length cut - newline - 1)) (String.index_opt cut '\n')
  | _ -> output

let ran ~command ~code ~seconds ~output : Protocol.chat_action =
  Action_ran { command; outcome = (match code with 0 -> Ran_done { seconds } | code -> Ran_failed { code }); output = tail output }

type failure = { label : string; said : string }

let failure value =
  let line = String.trim (List.hd (String.split_on_char '\n' (String.trim value))) in
  let carried =
    Option.bind (String.index_opt line '"') (fun first ->
        Option.bind (String.rindex_opt line '"') (fun last ->
            Option.map
              (fun said ->
                let words =
                  List.filter_map Derived.Words.of_string
                    (String.split_on_char ' ' (String.concat " " (String.split_on_char '(' (String.sub line 0 first))))
                in
                let said = tail said in
                {
                  label =
                    (match words with
                    | [] -> String.trim (List.hd (String.split_on_char '\n' (String.trim said)))
                    | _ :: _ -> String.concat " " (List.map Derived.Words.said words));
                  said;
                })
              (Result.to_option (Derived.parsed Jsonkit.Primitives.string_of_json (String.sub line first (last - first + 1))))))
  in
  Option.value ~default:{ label = line; said = "" } carried

let called name result : Protocol.chat_action =
  let shown value = match value with Value.V_string text -> text | value -> Value.to_elm value in
  let output = Result.fold ~ok:shown ~error:shown result in
  Action_called
    {
      call = (match String.split_on_char '.' name with [ "api"; module_called; tool ] -> module_called ^ "." ^ tool | _ -> name);
      outcome = Result.fold ~ok:(fun _ -> Protocol.Call_answered) ~error:(fun _ -> Protocol.Call_failed) result;
      output = String.sub output 0 (min (String.length output) 1_200);
    }

let of_tool (tool : Value.tool) result ~seconds =
  let rec plain = function Value.V_labelled { value; _ } -> plain value | value -> value in
  match (tool, Result.map plain result) with
  | Read path, Ok (V_string text) ->
      let lines = List.length (String.split_on_char '\n' text) - match String.ends_with ~suffix:"\n" text with true -> 1 | false -> 0 in
      Some (Protocol.Action_read { path; lines = Some lines })
  | Grep { pattern; _ }, Ok (V_list found) -> Some (Action_searched { pattern; matches = List.length found })
  | Shell command, Ok (V_record fields) -> (
      match (Option.map plain (List.assoc_opt "code" fields), Option.map plain (List.assoc_opt "out" fields)) with
      | Some (V_number code), output ->
          Some (ran ~command ~code:(Float.to_int code) ~seconds ~output:(match output with Some (V_string text) -> text | Some _ | None -> ""))
      | (Some _ | None), _ -> None)
  | (Read _ | Grep _ | Shell _ | Run _ | Write _ | Edit _ | Call _ | Enter _ | Leave | Merge _ | Open _ | Duplicate _ | Send _ | Receive _), _ -> None

let of_codex item =
  match Derived.Foreign.read item_of_json item with
  | Ok { type_ = Some "commandExecution"; command = Some command; exit_code = Some code; took; aggregated_output } ->
      Some
        (ran ~command ~code
           ~seconds:(Option.fold ~none:0. ~some:Duration.to_seconds took)
           ~output:(Option.value ~default:"" aggregated_output))
  | Ok _ | Error _ -> None
