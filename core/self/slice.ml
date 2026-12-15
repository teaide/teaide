type t = { entries : Catalogue.entry list; text : string }

type resolution =
  | Named of Summoning.summoned
  | Asked of { question : string; choices : (string * Summoning.summoned) list }
  | Passed of string

type refusal = Unreadable of string | Outside of string | Unfit of { ref : string; verb : string }

let bound = 2048

let chosen map phrase =
  let words = match Names.words (Names.key phrase) with _ :: (_ :: _ as rest) -> rest | words -> words in
  let kinds = Summoning.kinds_named phrase in
  let rank (entry : Catalogue.entry) = (Option.value ~default:0 (List.find_index (fun kind -> kind = entry.ref.kind) Ref.kinds), Ref.to_uri entry.ref) in
  let line (entry : Catalogue.entry) =
    let flat text = String.map (function '\n' | '\r' | '\t' -> ' ' | c -> c) text in
    let cut text =
      match String.length text <= 80 with
      | true -> text
      | false ->
          let rec boundary at = match at > 0 && Char.code text.[at] land 0xC0 = 0x80 with true -> boundary (at - 1) | false -> at in
          String.sub text 0 (boundary 77) ^ "…"
    in
    Printf.sprintf "%s %s \"%s\" %s [%s]" (Ref.to_uri entry.ref) (Ref.word entry.ref.kind)
      (flat (String.concat "|" (List.filteri (fun at _ -> at < 3) entry.names)))
      (cut (flat entry.about))
      (String.concat " " (List.map Catalogue.acted entry.can.acts))
  in
  let scored =
    List.filter_map
      (fun (entry : Catalogue.entry) ->
        let known = List.concat_map Names.words (entry.about :: entry.names) in
        let score =
          List.fold_left
            (fun sum word -> sum + match (List.mem word known, List.exists (Names.fits word) known) with true, _ -> 3 | false, true -> 2 | false, false -> 0)
            0 words
          + (match List.mem entry.ref.kind kinds with true -> 4 | false -> 0)
          + match Catalogue.focus map = Some entry.ref with true -> 1 | false -> 0
        in
        match score with 0 -> None | _ -> Some (score, entry))
      (Catalogue.entries map)
  in
  let kept, _ =
    List.fold_left
      (fun (kept, size) (_, entry) ->
        let length = String.length (line entry) + 1 in
        match size + length <= bound with true -> (entry :: kept, size + length) | false -> (kept, size))
      ([], 0)
      (List.sort (fun (score, entry) (other_score, other) -> compare (other_score, rank entry) (score, rank other)) scored)
  in
  let entries = List.sort (fun entry other -> compare (rank entry) (rank other)) kept in
  { entries; text = String.concat "\n" (List.map line entries) }

let text t = t.text
let refs t = List.map (fun (entry : Catalogue.entry) -> entry.ref) t.entries

let instructions =
  String.concat "\n"
    [
      "You tell what a person's words name in TeaIDE, the IDE they work in. You get their words and a slice of TeaIDE's self map, one thing a line: its ref, its kind, its names in quotes, what it shows now, and in brackets the verbs that act on it. You never see the screen.";
      "Answer with one JSON object and nothing else, one of:";
      "{\"ref\": \"<a ref of the slice>\", \"verb\": \"show\" | \"hide\" | \"move\" | \"focus\" | \"follow\" | \"switch\" | \"chat\", \"side\": \"left\" | \"right\" | \"bottom\", \"layout\": \"<a teaide:layout/ ref of the slice>\"} when the words name one thing; the verb is one of its brackets; side only when the words say where it goes; layout only when the words name where it shows (\"next to the diff\" is the Diff layout, on the right).";
      "{\"ask\": \"<one short question>\", \"refs\": [two to four refs of the slice]} when two to four things fit and the words cannot tell them apart.";
      "{\"none\": \"<why, in a few words>\"} when nothing in the slice fits, or the words ask for something else: making, saving or deleting a layout, several changes at once, work on the code.";
    ]

module Wire = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type answer = {
    none : string option; [@option]
    ask : string option; [@option]
    refs : Derived.Foreign.t list option; [@option]
    ref_ : string option; [@key "ref"] [@option]
    verb : string option; [@option]
    side : string option; [@option]
    layout : string option; [@option]
  }
  [@@deriving of_json]
end

let read t ~said answer =
  let reach = Summoning.reach said in
  let entry uri = Option.to_result ~none:(`Slice (Outside uri)) (List.find_opt (fun (entry : Catalogue.entry) -> Ref.to_uri entry.ref = uri) t.entries) in
  let unreadable why = Error (`Slice (Unreadable why)) in
  let json =
    match (String.index_opt answer '{', String.rindex_opt answer '}') with
    | Some first, Some last when first < last -> (
        match Yojson.Safe.from_string (String.sub answer first (last - first + 1)) with json -> Ok json | exception Yojson.Json_error why -> unreadable why)
    | _ -> unreadable "no JSON object"
  in
  Result.bind json (fun json ->
    match Derived.read Derived.Keys.of_json json, Derived.read Wire.answer_of_json json with
    | Ok (Derived.Keys.Keys keys), Ok fields -> (
        let text key value =
          match value with Some _ -> Ok value | None when List.mem key keys -> unreadable (key ^ " is not text") | None -> Ok None
        in
        match List.sort compare keys with
        | [ "none" ] -> Result.map (fun why -> Passed (Option.value ~default:"" why)) (text "none" fields.none)
        | [ "ask"; "refs" ] -> (
            match (fields.ask, fields.refs) with
            | Some question, Some (_ :: _ :: _ as refs) when List.length refs <= 4 ->
                Result.bind
                  (List.fold_left
                     (fun found ref ->
                       Result.bind found (fun entries ->
                           match Derived.Foreign.given ref with `String uri -> Result.map (fun entry -> entries @ [ entry ]) (entry uri) | _ -> unreadable "a ref is not text"))
                     (Ok []) refs)
                  (fun entries ->
                    let choices =
                      List.filter_map
                        (fun (entry : Catalogue.entry) ->
                          Option.map (fun summoned -> (entry.title ^ " (" ^ Summoning.noun entry.ref.kind ^ ")", summoned)) (Summoning.acting reach entry Show None))
                        entries
                    in
                    match choices with
                    | [] -> Error (`Slice (Unfit { ref = String.concat ", " (List.map (fun (entry : Catalogue.entry) -> Ref.to_uri entry.ref) entries); verb = "show" }))
                    | [ (_, only) ] -> Ok (Named only)
                    | _ :: _ :: _ -> Ok (Asked { question; choices }))
            | _ -> unreadable "a question needs two to four refs")
        | [ "ref"; "verb" ] | [ "ref"; "side"; "verb" ] | [ "layout"; "ref"; "verb" ] | [ "layout"; "ref"; "side"; "verb" ] ->
            Result.bind (text "ref" fields.ref_) (fun uri ->
                Result.bind (text "verb" fields.verb) (fun verb ->
                    Result.bind (text "side" fields.side) (fun side ->
                        Result.bind (text "layout" fields.layout) (fun layout ->
                            Result.bind (entry (Option.value ~default:"" uri)) (fun (named : Catalogue.entry) ->
                                Result.bind
                                  (Option.fold ~none:(Ok None)
                                     ~some:(fun uri ->
                                       Result.bind (entry uri) (fun (layout : Catalogue.entry) ->
                                           match layout.ref.kind with Layout -> Ok (Some layout.ref.id) | _ -> unreadable (uri ^ " is not a layout")))
                                     layout)
                                  (fun layout ->
                                    let action : (Catalogue.action, _) result =
                                      match verb with
                                      | Some "show" -> Ok Show
                                      | Some "hide" -> Ok Hide
                                      | Some "move" -> Ok Move
                                      | Some "focus" -> Ok Focus
                                      | Some "follow" -> Ok Follow
                                      | Some "switch" -> Ok Switch
                                      | Some "chat" -> Ok Chat
                                      | Some other -> unreadable ("not a verb: " ^ other)
                                      | None -> unreadable "no verb"
                                    in
                                    let dock : (Protocol.dock_side option, _) result =
                                      match side with
                                      | None -> Ok None
                                      | Some "left" -> Ok (Some Code_dock)
                                      | Some "right" -> Ok (Some Right_dock)
                                      | Some "bottom" -> Ok (Some Bottom_dock)
                                      | Some other -> unreadable ("not a side: " ^ other)
                                    in
                                    Result.bind action (fun action ->
                                        Result.bind dock (fun dock ->
                                            Option.fold
                                              ~none:(Error (`Slice (Unfit { ref = Ref.to_uri named.ref; verb = Catalogue.acted action })))
                                              ~some:(fun (summoned : Summoning.summoned) ->
                                                Ok
                                                  (Named
                                                     (Option.fold ~none:summoned
                                                        ~some:(fun layout ->
                                                          {
                                                            summoned with
                                                            said = summoned.said ^ " In " ^ layout ^ ".";
                                                            ops =
                                                              Protocol.Switch_layout { layout }
                                                              :: List.map
                                                                   (function
                                                                     | Protocol.Place_view placed -> Protocol.Place_view { placed with layout = Some layout }
                                                                     | op -> op)
                                                                   summoned.ops;
                                                          })
                                                        layout)))
                                              (Summoning.acting reach named action dock)))))))))
        | _ -> unreadable "not one of the three answers")
    | _ -> unreadable "not a JSON object")

let explained = function
  | Unreadable why -> "The answer does not read: " ^ why ^ "."
  | Outside uri -> "The answer names " ^ uri ^ ", which the slice does not hold."
  | Unfit { ref; verb } -> "The answer asks to " ^ verb ^ " " ^ ref ^ ", which that does not do."
