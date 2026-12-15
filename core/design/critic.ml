type item = { number : int; finding : Critique.finding }
type verdict = Defect | No_defect
type claim = { summary : string; x : float; y : float; check : Critique.check }
type probed = { where : string; chain : string list }
type answer = { verdicts : (int * verdict) list; claims : claim list }

let checklist findings =
  List.mapi
    (fun at finding -> { number = at + 1; finding })
    (List.filter (fun (finding : Critique.finding) -> finding.severity <> Verify) findings)

let system =
  String.concat "\n"
    [
      "You critique a design you did not make. Someone else built it; you only judge it, from the shots and the measurements you are given.";
      "Answer each numbered question with defect or no_defect. \"no_defect\" is a good answer when the measured value is intended or does not hurt a person using it every day in a dense IDE.";
      "Then list what else you see that is wrong and that no question names, each at one point of the first shot in CSS pixels (x from its left edge, y from its top), under one check: "
      ^ String.concat ", " (List.map Critique.check_name Critique.checks)
      ^ ". Say nothing you cannot point at.";
      "hand_made is anything drawn by hand where Carbon has a component: a table of pipes or of aligned text, a board of characters, a checkbox of brackets, status as emoji or colour alone, a tab bar or a button made of plain text.";
      "repeated is a block, a heading with what is under it, drawn more than once word for word.";
      "Answer with one ```json block and nothing after it: {\"items\": [{\"id\": 1, \"verdict\": \"defect\" | \"no_defect\", \"why\": \"...\"}], \"claims\": [{\"summary\": \"...\", \"x\": 120, \"y\": 40, \"check\": \"alignment\"}]}";
    ]

let asked ~subject items =
  String.concat "\n"
    ([ "What you judge: " ^ subject ^ "."; ""; "The questions:" ]
    @ List.map
        (fun item ->
          Printf.sprintf "%d. [%s, %s] Measured: %s%s. Is this a defect?" item.number (Critique.check_name item.finding.check)
            (Critique.severity_name item.finding.severity) item.finding.summary
            (match item.finding.places with [] -> "" | places -> " (at " ^ String.concat "; " places ^ ")"))
        items
    @ match items with [] -> [ "(none: every check passed by measurement)" ] | _ :: _ -> [])

let block text =
  let lines = String.split_on_char '\n' text in
  let rec inside acc = function [] -> List.rev acc | line :: _ when String.starts_with ~prefix:"```" (String.trim line) -> List.rev acc | line :: rest -> inside (line :: acc) rest in
  let rec opening = function [] -> text | line :: rest when String.starts_with ~prefix:"```" (String.trim line) -> String.concat "\n" (inside [] rest) | _ :: rest -> opening rest in
  opening lines

(** A critic's answer as it writes it, each field read only when it has its type. *)
module Said = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type verdict = { id : int option; [@option] verdict : string option [@option] } [@@deriving of_json]

  type claim = { summary : string option; [@option] x : float option; [@option] y : float option; [@option] check : string option [@option] }
  [@@deriving of_json]

  type t = { items : verdict list option; [@option] claims : claim list option [@option] } [@@deriving of_json]

  (** Which of two versions a critic found better. *)
  type preferred = { better : string option [@option] } [@@deriving of_json]
end

let read text =
  match Yojson.Safe.from_string (block text) with
  | exception Yojson.Json_error report -> Error (`Critic ("not JSON: " ^ report))
  | json ->
      let said = Result.value ~default:{ Said.items = None; claims = None } (Derived.read Said.of_json json) in
      Ok
        {
          verdicts =
            List.filter_map
              (fun (item : Said.verdict) ->
                match (item.id, item.verdict) with
                | Some id, Some "defect" -> Some (id, Defect)
                | Some id, Some ("no_defect" | "no defect") -> Some (id, No_defect)
                | _ -> None)
              (Option.value ~default:[] said.items);
          claims =
            List.filter_map
              (fun (item : Said.claim) ->
                match
                  (item.summary, item.x, item.y, Option.bind item.check (fun name -> List.find_opt (fun check -> Critique.check_name check = name) Critique.checks))
                with
                | Some summary, Some x, Some y, Some check -> Some { summary; x; y; check }
                | _ -> None)
              (Option.value ~default:[] said.claims);
        }

let confirmed items answer =
  List.filter_map
    (fun item ->
      match (item.finding.severity, List.assoc_opt item.number answer.verdicts) with
      | Must_fix, _ | _, (Some Defect | None) -> Some item.finding
      | (Should_fix | Consider | Verify), Some No_defect -> None)
    items

let verified ~measured claims =
  List.filter_map
    (fun (claim, probed) ->
      Option.bind probed (fun probed ->
          match
            List.exists
              (fun (finding : Critique.finding) -> finding.check = claim.check && List.exists (fun place -> List.mem place probed.chain) finding.places)
              measured
          with
          | true -> None
          | false ->
              Some
                {
                  Critique.check = claim.check;
                  severity = Verify;
                  summary = Printf.sprintf "Seen, not measured: %s (the critic, at %g,%g)" claim.summary claim.x claim.y;
                  places = [ probed.where ];
                }))
    claims

let comparing =
  String.concat "\n"
    [
      "You compare two versions of one design that you did not make, for a person who uses it every day in a dense IDE.";
      "The first shots are the first version, the next ones the second. Judge what a person sees and does, not which one is newer.";
      "\"neither\" is a good answer when neither is better.";
      "Answer with one ```json block and nothing after it: {\"better\": \"first\" | \"second\" | \"neither\", \"why\": \"...\"}";
    ]

let compared ~subject = "Two versions of " ^ subject ^ ". Which is better?"

let preference text =
  match Yojson.Safe.from_string (block text) with
  | exception Yojson.Json_error _ -> Rounds.Neither
  | json -> (
      match Option.bind (Result.to_option (Derived.read Said.preferred_of_json json)) (fun (said : Said.preferred) -> said.better) with
      | Some "first" -> First
      | Some "second" -> Second
      | Some _ | None -> Neither)
