type tally = { must_fix : int; should_fix : int; consider : int }
type preference = First | Second | Neither

let tally findings =
  List.fold_left
    (fun tally (finding : Critique.finding) ->
      match finding.severity with
      | Must_fix -> { tally with must_fix = tally.must_fix + 1 }
      | Should_fix -> { tally with should_fix = tally.should_fix + 1 }
      | Consider -> { tally with consider = tally.consider + 1 }
      | Verify -> tally)
    { must_fix = 0; should_fix = 0; consider = 0 }
    findings

let agreed ~shown ~swapped =
  match (shown, swapped) with First, Second -> First | Second, First -> Second | (First | Second | Neither), (First | Second | Neither) -> Neither

let best ~prefer (first, rest) =
  List.fold_left
    (fun ((kept, kept_tally) as best) ((version, version_tally) as next) ->
      let order (tally : tally) = (tally.must_fix, tally.should_fix, tally.consider) in
      match compare (order version_tally) (order kept_tally) with
      | n when n < 0 -> next
      | 0 -> ( match prefer kept version with Second -> next | First | Neither -> best)
      | _ -> best)
    first rest
