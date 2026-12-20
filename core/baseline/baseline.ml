type run = { code : int; out : string }
type verdict = Missing of { first : string } | Already_fails of { first : string } | Worse

let lines run = List.filter (fun line -> String.length line > 0) (List.map String.trim (String.split_on_char '\n' run.out))

let within text part =
  let width = String.length part in
  Seq.exists (fun at -> String.sub text at width = part) (Seq.init (max 0 (String.length text - width + 1)) Fun.id)

let first run =
  let shown = lines run in
  Option.value ~default:"" (List.find_map Fun.id [ List.find_opt (fun line -> within (String.lowercase_ascii line) "error") shown; List.nth_opt shown 0 ])

let unfound run = match Exit_status.of_shell run.code with Unfound -> Some (Missing { first = first run }) | Ended _ -> None

let judged ~edited ~plain =
  let unnumbered run = List.map (String.map (function '0' .. '9' -> '#' | other -> other)) (lines run) in
  let before = unnumbered plain in
  match edited.code = plain.code && List.for_all (fun line -> List.mem line before) (unnumbered edited) with
  | true -> Already_fails { first = first edited }
  | false -> Worse

let repeated excused ~failure =
  let plain = String.concat "" (String.split_on_char '\\' failure) in
  List.find_map
    (fun (command, verdict) ->
      match verdict with
      | Missing { first } | Already_fails { first } when List.exists (fun part -> String.length part > 0 && within plain part) [ first; command ] -> Some (command, first)
      | Missing _ | Already_fails _ | Worse -> None)
    excused
