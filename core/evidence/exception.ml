type kind =
  | Merged_without_independent_approval of Record.absence
  | Granted_always of { consent : string; what : string }
  | Steered_call_allowed of { consent : string; what : string; sources : string list }
  | Tests_not_run
  | Tests_failed of { command : string; code : int }

type t = { change : string; kind : kind }

let of_record (record : Record.t) =
  let unapproved =
    match (record.outcome, record.independence) with
    | Merged _, Absent absence -> [ Merged_without_independent_approval absence ]
    | Merged _, Independent _ | (Waiting | Accepted | Returned _), _ -> []
  in
  let consents =
    List.concat_map
      (fun (consent : Record.consent) ->
        match (consent.answer, consent.steering) with
        | Answered { grant = Always; _ }, Plain -> [ Granted_always { consent = consent.id; what = consent.what } ]
        | Answered { grant = Always; _ }, Steered sources ->
            [ Granted_always { consent = consent.id; what = consent.what }; Steered_call_allowed { consent = consent.id; what = consent.what; sources } ]
        | Answered { grant = Once; _ }, Steered sources -> [ Steered_call_allowed { consent = consent.id; what = consent.what; sources } ]
        | Answered { grant = Once | Deny | Grant_revoked; _ }, Plain | Answered { grant = Deny | Grant_revoked; _ }, Steered _ | Unanswered, _ -> [])
      record.consents
  in
  let tests =
    match (record.origin, List.rev (List.filter (fun (check : Record.check) -> check.kind = Test) record.checks)) with
    | (Person_written | Widget_written _), _ -> []
    | Agent_written _, [] -> [ Tests_not_run ]
    | Agent_written _, { code = 0; _ } :: _ -> []
    | Agent_written _, { command; code; _ } :: _ -> [ Tests_failed { command; code } ]
  in
  List.map (fun kind -> { change = record.change; kind }) (unapproved @ consents @ tests)

let explained = function
  | Merged_without_independent_approval absence -> (
      "Merged without independent approval: "
      ^
      match absence with
      | Asker_unknown -> "the journal does not say who asked for it"
      | Written_by_a_person -> "a person the journal does not name wrote it"
      | Written_by_a_widget -> "a widget's command wrote it"
      | No_approval -> "nobody approved it"
      | Only_insiders insiders -> "only " ^ String.concat ", " (List.map (fun (person : Person.t) -> person.name) insiders) ^ ", who asked for it or steered its agents, approved it")
  | Granted_always { what; _ } -> "Answered \"Always\": " ^ what
  | Steered_call_allowed { what; sources; _ } -> "A call steered by " ^ String.concat ", " sources ^ " was allowed: " ^ what
  | Tests_not_run -> "No tests run before it was staged"
  | Tests_failed { command; code } -> Printf.sprintf "The last test run failed (exit %d): %s" code command

let to_json t =
  `Assoc
    ([
       ("change", `String t.change);
       ( "kind",
         `String
           (match t.kind with
           | Merged_without_independent_approval _ -> "merged-without-independent-approval"
           | Granted_always _ -> "granted-always"
           | Steered_call_allowed _ -> "steered-call-allowed"
           | Tests_not_run -> "tests-not-run"
           | Tests_failed _ -> "tests-failed") );
       ("detail", `String (explained t.kind));
     ]
    @ match t.kind with Granted_always { consent; _ } | Steered_call_allowed { consent; _ } -> [ ("consent", `String consent) ] | Merged_without_independent_approval _ | Tests_not_run | Tests_failed _ -> [])
