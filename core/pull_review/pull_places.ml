type span = { first : int; count : int }
type hunk = { before : span; after : span }
type t = hunk list
type placed = Protocol.pull_line

let of_diff diff =
  let span sign text =
    match (String.length text > 1 && text.[0] = sign, String.split_on_char ',' (String.sub text (min 1 (String.length text)) (max 0 (String.length text - 1)))) with
    | true, [ first ] -> Option.map (fun first -> { first; count = 1 }) (int_of_string_opt first)
    | true, [ first; count ] -> Option.bind (int_of_string_opt first) (fun first -> Option.map (fun count -> { first; count }) (int_of_string_opt count))
    | _ -> None
  in
  List.filter_map
    (fun line ->
      match String.split_on_char ' ' line with
      | "@@" :: before :: after :: "@@" :: _ -> Option.bind (span '-' before) (fun before -> Option.map (fun after -> { before; after }) (span '+' after))
      | _ -> None)
    (String.split_on_char '\n' diff)

let placed t line =
  let within span at = at >= span.first && at < span.first + span.count in
  Option.map
    (fun _ -> line)
    (List.find_opt (fun hunk -> match (line : Protocol.pull_line) with Old_line { line } -> within hunk.before line | New_line { line } -> within hunk.after line) t)
