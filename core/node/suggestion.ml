open Jsonkit.Primitives

type marker = Fixme | Todo | Hack | Xxx

type fact =
  | Marker of { marker : marker; path : string; line : int; text : string }
  | Failing of { test : string; path : string option; message : string }
  | Issue of { number : int; title : string }

type t = { goal : string; fact : fact }

let word = function Fixme -> "FIXME" | Todo -> "TODO" | Hack -> "HACK" | Xxx -> "XXX"

let derive facts =
  let unique = List.sort_uniq compare facts in
  let failing = List.filter (function Failing _ -> true | Marker _ | Issue _ -> false) unique in
  let issues =
    List.sort
      (fun left right -> match (left, right) with Issue left, Issue right -> compare right.number left.number | _ -> compare left right)
      (List.filter (function Issue _ -> true | Marker _ | Failing _ -> false) unique)
  in
  let markers =
    let rank = function
      | Marker { marker; text; path; line } ->
          let folders = String.split_on_char '/' (String.lowercase_ascii path) in
          let among names = List.exists (fun folder -> List.mem folder names) folders in
          ( ( (if String.starts_with ~prefix:"LATER" text then 1 else 0),
              if among [ "doc"; "docs"; "example"; "examples"; "website"; "site" ] || List.exists (fun suffix -> String.ends_with ~suffix path) [ ".md"; ".txt"; ".rst"; ".adoc" ] then 2
              else if among [ "test"; "tests"; "spec"; "__tests__" ] then 1
              else 0 ),
            (match marker with Fixme -> 0 | Todo -> 1 | Hack -> 2 | Xxx -> 3),
            path,
            line )
      | Failing _ | Issue _ -> ((2, 3), 4, "", 0)
    in
    let ranked = List.sort (fun left right -> compare (rank left, left) (rank right, right)) (List.filter (function Marker _ -> true | Failing _ | Issue _ -> false) unique) in
    List.rev
      (snd
         (List.fold_left
            (fun (seen, kept) fact ->
              match fact with
              | Marker { path; _ } when List.mem path seen -> (seen, kept)
              | Marker { path; _ } -> (path :: seen, fact :: kept)
              | Failing _ | Issue _ -> (seen, kept))
            ([], []) ranked))
  in
  let rec deal buckets taken =
    match (List.length taken, List.filter (fun bucket -> bucket <> []) buckets) with
    | 3, _ | _, [] -> List.rev taken
    | count, buckets ->
        let round = List.filteri (fun index _ -> index < 3 - count) (List.map List.hd buckets) in
        deal (List.map List.tl buckets) (List.rev_append round taken)
  in
  List.map
    (fun fact ->
      {
        fact;
        goal =
          (match fact with
          | Marker { marker; path; line; text } -> Printf.sprintf "%s (%s in %s:%d)" text (word marker) path line
          | Failing { test; path; _ } -> Printf.sprintf "Make the failing test %s pass%s" test (Option.fold ~none:"" ~some:(Printf.sprintf " (%s)") path)
          | Issue { number; title } -> Printf.sprintf "Resolve issue #%d: %s" number title);
      })
    (deal [ failing; issues; markers ] [])

let marker_of_grep line =
  let ident = function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false in
  let found =
    match String.split_on_char ':' line with
    | path :: number :: rest when String.length line <= 400 -> Option.map (fun number -> (path, number, String.concat ":" rest)) (int_of_string_opt number)
    | _ -> None
  in
  Option.bind found (fun (path, number, content) ->
      let length = String.length content in
      let rec scan at =
        if at >= length then None
        else
          match
            List.find_opt
              (fun marker ->
                let w = word marker in
                let stop = at + String.length w in
                stop <= length
                && String.sub content at (String.length w) = w
                && (at = 0 || not (ident content.[at - 1]))
                && (stop = length || not (ident content.[stop])))
              [ Fixme; Todo; Hack; Xxx ]
          with
          | Some marker -> Some (marker, at + String.length (word marker))
          | None -> scan (at + 1)
      in
      let openers = [ "//"; "#"; "(*"; "/*"; "--"; "<!--"; ";"; "*"; "%"; "{-"; "\"\"\"" ] in
      let blocks = [ ("(*", "*)"); ("/*", "*/"); ("<!--", "-->"); ("{-", "-}") ] in
      Option.bind (scan 0) (fun (marker, after) ->
          let before = String.trim (String.sub content 0 (after - String.length (word marker))) in
          let unclosed =
            List.exists
              (fun (opening, closing) ->
                String.ends_with ~suffix:opening before && not (String.ends_with ~suffix:closing (String.trim (String.sub content after (length - after)))))
              blocks
          in
          if not (before = "" || List.exists (fun opener -> String.ends_with ~suffix:opener before) openers) then None
          else
          let rest = String.sub content after (length - after) in
          let rest =
            let trimmed = String.trim rest in
            if String.starts_with ~prefix:"(" trimmed then Option.fold ~none:trimmed ~some:(fun close -> String.sub trimmed (close + 1) (String.length trimmed - close - 1)) (String.index_opt trimmed ')') else trimmed
          in
          let rec strip_front text =
            let text = String.trim text in
            if text <> "" && String.contains ":-" text.[0] then strip_front (String.sub text 1 (String.length text - 1)) else text
          in
          let rec strip_back text =
            let text = String.trim text in
            match List.find_opt (fun ending -> String.ends_with ~suffix:ending text) [ "*)"; "*/"; "-->"; "#}"; "%>"; "."; ";" ] with
            | Some ending -> strip_back (String.sub text 0 (String.length text - String.length ending))
            | None -> text
          in
          let text = strip_back (strip_front rest) in
          if String.length text < 12 || not (String.contains text ' ') then None
          else Some (Marker { marker; path; line = number; text = (if unclosed then text ^ "…" else text) })))

(** Where a suggestion comes from, as an answer tells it. *)
type source = {
  kind : string;
  marker : string option; [@option] [@drop_default]
  test : string option; [@option] [@drop_default]
  number : int option; [@option] [@drop_default]
  path : string option; [@option] [@drop_default]
  line : int option; [@option] [@drop_default]
  title : string option; [@option] [@drop_default]
  text : string option; [@option] [@drop_default]
  message : string option; [@option] [@drop_default]
}
[@@deriving to_json]

type told = { goal : string; source : source } [@@deriving to_json]

let to_json { goal; fact } =
  let none = { kind = ""; marker = None; test = None; number = None; path = None; line = None; title = None; text = None; message = None } in
  told_to_json
    {
      goal;
      source =
        (match fact with
        | Marker { marker; path; line; text } -> { none with kind = "marker"; marker = Some (word marker); path = Some path; line = Some line; text = Some text }
        | Failing { test; path; message } -> { none with kind = "failing"; test = Some test; message = Some message; path }
        | Issue { number; title } -> { none with kind = "issue"; number = Some number; title = Some title });
    }
