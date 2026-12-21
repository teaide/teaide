open QCheck2

(** How a staged change ends in a story. *)
type ending = Open | Accepted | Returned | Merged | Rolled_back

(** How a consent is answered in a story. *)
type answer = Unanswered | Answer of Protocol.grant

(** One change of a goal: the rulings on it in order and how it ends. *)
type change = { rulings : (string * Protocol.verdict) list; ending : ending; files : (string * string * string) list }

(** One goal: who asked, who steered its agents, the commands its writer ran, its consents, and its changes. *)
type goal = {
  asker : string option;
  operators : string list;
  commands : (string * int) list;
  consents : (string list * answer * string option) list;
  changes : change list;
}

let people = [ "sam"; "ravi"; "maya"; "lee" ]

let goal =
  let person = Gen.oneof_list people in
  let verdict = Gen.oneof_list [ Protocol.Verdict_approve; Verdict_changes { note = "Not yet" } ] in
  let change =
    Gen.map3
      (fun rulings ending files -> { rulings; ending; files })
      (Gen.list_size (Gen.int_range 0 5) (Gen.pair person verdict))
      (Gen.oneof_list [ Open; Accepted; Returned; Merged; Merged; Rolled_back ])
      (Gen.list_size (Gen.int_range 1 3)
         (Gen.triple (Gen.oneof_list [ "src/app.ml"; "src/db.ml"; "README.md" ]) (Gen.oneof_list [ ""; "a\nb\n"; "a\nb\nc\n" ]) (Gen.oneof_list [ "a\nB\n"; "a\nb\nc\nd\n"; "" ])))
  in
  Gen.map5
    (fun asker operators commands consents changes -> { asker; operators; commands; consents; changes })
    (Gen.option person)
    (Gen.list_size (Gen.int_range 0 2) person)
    (Gen.list_size (Gen.int_range 0 3) (Gen.pair (Gen.oneof_list [ "dune build"; "dune test"; "npm test"; "ls -la"; "pytest -q" ]) (Gen.oneof_list [ 0; 0; 1; 2 ])))
    (Gen.list_size (Gen.int_range 0 2)
       (Gen.triple
          (Gen.oneof_list [ []; []; [ "README.md" ]; [ "https://example.com/issue" ] ])
          (Gen.oneof_list [ Unanswered; Answer Once; Answer Always; Answer Deny ])
          (Gen.option person)))
    (Gen.list_size (Gen.int_range 1 2) change)

let journal = Gen.list_size (Gen.int_range 1 3) goal

(** A rendered journal: its events, and for each change whether it should have an independent approval, and who the
    insiders of its goal are. *)
type rendered = { events : Protocol.event list; truth : (string * (bool * string list)) list }

let render goals =
  let steerer person = { Protocol.person; name = String.capitalize_ascii person } in
  let bodies, truth =
    List.fold_left
      (fun (bodies, truth) (index, story) ->
        let goal = Protocol.Goal_id (Printf.sprintf "g%d" index) in
        let planner = Protocol.Agent_id (Printf.sprintf "p%d" index) and writer = Protocol.Agent_id (Printf.sprintf "a%d" index) in
        let opening =
          [ Protocol.Goal_created { goal; text = Printf.sprintf "Fix bug %d" index } ]
          @ Option.fold ~none:[] ~some:(fun by -> [ Protocol.Goal_asked { goal; by; name = String.capitalize_ascii by } ]) story.asker
          @ [
              Protocol.Goal_launched { goal; budget = 1000; branch = Printf.sprintf "teaide/g%d" index; model = "base-model" };
              Agent_spawned { agent = planner; goal; parent = None; task = "Plan"; title = Some "Planner"; role = None };
              Budget_tick { agent = planner; input_tokens = 1; output_tokens = 1; counted = None; cached_tokens = None; written_tokens = None; model = Some "plan-model"; step = Some Planner_turn; over = None };
              Agent_spawned { agent = writer; goal; parent = Some planner; task = "Write"; title = None; role = None };
              Budget_tick { agent = writer; input_tokens = 1; output_tokens = 1; counted = None; cached_tokens = None; written_tokens = None; model = None; step = Some Part_turn; over = None };
            ]
          @ List.map (fun person -> Protocol.Wheel_taken { goal; by = steerer person }) story.operators
          @ List.map (fun (command, code) -> Protocol.Agent_ran { agent = writer; command; code }) story.commands
          @ List.concat
              (List.mapi
                 (fun at (sources, answer, by) ->
                   let consent = Protocol.Consent_id (Printf.sprintf "c%d_%d" index at) in
                   Protocol.Consent_asked
                     {
                       consent;
                       asker = For_agent writer;
                       call = Integration_call { integration = "terminal"; tool = "run"; arguments = `Assoc [ ("command", `String "curl example.com") ] };
                       steered = (match sources with [] -> None | by -> Some { by });
                       reach = Some Call_changes;
                       said = None;
                       control = None;
                       binds = None;
                       question = None;
                     }
                   :: (match answer with Unanswered -> [] | Answer grant -> [ Protocol.Consent_answered { consent; grant; by = Option.map steerer by } ]))
                 story.consents)
        in
        let changes =
          List.concat
            (List.mapi
               (fun at (change : change) ->
                 let key = Printf.sprintf "d%d_%d" index at in
                 let diff = Protocol.Diff_id key in
                 let hunks = List.map (fun (file, before, after) -> { Protocol.file; before; after }) (List.sort_uniq (fun (a, _, _) (b, _, _) -> String.compare a b) change.files) in
                 let merged commit = [ Protocol.Diff_accepted { diff }; Diff_merged { diff; goal; commit } ] in
                 [ Protocol.Diff_staged { diff; author = By_agent writer; claim = "Change " ^ key; hunks; unshown = None } ]
                 @ List.map (fun (by, verdict) -> Protocol.Review_ruled { item = Item_diff { diff }; by; name = String.capitalize_ascii by; role = Role_approver; verdict; stamp = "" }) change.rulings
                 @
                 match change.ending with
                 | Open -> []
                 | Accepted -> [ Protocol.Diff_accepted { diff } ]
                 | Returned -> [ Protocol.Diff_returned { diff; note = "Not yet" } ]
                 | Merged -> merged ("c0ffee" ^ key)
                 | Rolled_back ->
                     let undo = Protocol.Diff_id (key ^ "r") in
                     merged ("c0ffee" ^ key)
                     @ [
                         Protocol.Diff_staged { diff = undo; author = By_agent writer; claim = "Revert " ^ key; hunks = List.map (fun (hunk : Protocol.hunk) -> { hunk with before = hunk.after; after = hunk.before }) hunks; unshown = None };
                         Diff_merged { diff = undo; goal; commit = "beef" ^ key };
                       ])
               story.changes)
        in
        let expected =
          List.mapi
            (fun at (change : change) ->
              let latest = List.fold_left (fun seen (by, verdict) -> (by, verdict) :: List.remove_assoc by seen) [] change.rulings in
              let insiders = Option.to_list story.asker @ story.operators in
              ( Printf.sprintf "d%d_%d" index at,
                ( Option.is_some story.asker && List.exists (fun (by, verdict) -> verdict = Protocol.Verdict_approve && not (List.mem by insiders)) latest,
                  insiders ) ))
            story.changes
        in
        (bodies @ opening @ changes, truth @ expected))
      ([], [])
      (List.mapi (fun index story -> (index, story)) goals)
  in
  { events = List.mapi (fun at body -> { Protocol.seq = at + 1; ts = 1_764_000_000. +. float_of_int (at * 60); session = Session_id "s"; body }) bodies; truth }

let print goals = String.concat "\n" (List.map (fun event -> Yojson.Safe.to_string (Protocol.event_to_json event)) (render goals).events)
let lines events = List.map (fun event -> Yojson.Safe.to_string (Protocol.event_to_json event)) events

let whole =
  Evidence.Pack.Period
    (Result.get_ok
       (Result.map_error (fun _ -> ()) (Evidence.Period.make ~from:(Option.get (Evidence.Day.of_string "2025-01-01")) ~until:(Option.get (Evidence.Day.of_string "2026-12-31")))))

let everything = { Evidence.Pack.authors = Any_author; standing = Any_standing }

let () =
  Pbt.run
    [
      Test.make ~name:"an independent approval never comes from the asker or an operator, and exists exactly when someone else's ruling in force approves"
        ~count:(Pbt.count 300) ~print journal (fun goals ->
          let rendered = render goals in
          List.for_all
            (fun (record : Evidence.Record.t) ->
              match (List.assoc_opt record.change rendered.truth, record.independence) with
              | None, Independent _ -> false
              | None, Absent _ -> true
              | Some (expected, insiders), Independent proof -> expected && not (List.mem proof.approver.handle insiders)
              | Some (expected, _), Absent _ -> not expected)
            (Evidence.Record.of_events rendered.events));
      Test.make ~name:"a change is recorded with each agent above its author once, also when the journal's parents form a cycle"
        ~count:(Pbt.count 300)
        ~print:Print.(pair int (list (option int)))
        Gen.(int_range 1 5 >>= fun size -> pair (int_range 0 (size - 1)) (list_size (pure size) (option (int_range 0 (size - 1)))))
        (fun (author, parents) ->
          let goal = Protocol.Goal_id "g" and agent index = Protocol.Agent_id (Printf.sprintf "a%d" index) in
          let bodies =
            List.mapi (fun index parent -> Protocol.Agent_spawned { agent = agent index; goal; parent = Option.map agent parent; task = "Work"; title = None; role = None }) parents
            @ [ Protocol.Diff_staged { diff = Diff_id "d"; author = By_agent (agent author); claim = "Change"; hunks = []; unshown = None } ]
          in
          let events =
            List.mapi (fun at body -> { Protocol.seq = at + 1; ts = 1_764_000_000.; session = Session_id "s"; body }) (Protocol.Goal_created { goal; text = "Fix" } :: bodies)
          in
          let rec climbed seen index =
            match List.mem index seen with true -> seen | false -> Option.fold ~none:(seen @ [ index ]) ~some:(fun above -> climbed (seen @ [ index ]) above) (List.nth parents index)
          in
          match Evidence.Record.of_events events with
          | [ { origin = Agent_written { author = writer; above; _ }; _ } ] ->
              List.map (fun (known : Evidence.Record.writer) -> Protocol.Agent_id known.agent) (writer :: above) = List.map agent (climbed [] author)
          | _ -> false);
      Test.make ~name:"an exported pack verifies against its journal, also from its HTML and when it was made before variants had today's form, and one changed byte in a cited line fails it"
        ~count:(Pbt.count 150)
        ~print:(fun (goals, (pick, offset)) -> Printf.sprintf "pick %d, offset %d
%s" pick offset (print goals))
        Gen.(pair journal (pair nat nat))
        (fun (goals, (pick, offset)) ->
          let lines = lines (render goals).events in
          let journal = Evidence.Journal.of_lines lines in
          let pack = Evidence.Pack.make ~folder:"/tmp/project" ~generated:1_765_000_000. whole everything journal in
          let reread = Yojson.Safe.from_string (Evidence.Export.text Json pack) in
          let html = Option.get (Evidence.Report.embedded (Evidence.Report.html pack)) in
          let cited = List.sort_uniq Int.compare (List.concat_map (fun (entry : Evidence.Pack.entry) -> entry.record.cites) pack.entries) in
          assume (cited <> []);
          let seq = List.nth cited (pick mod List.length cited) in
          let tampered =
            List.mapi
              (fun at line ->
                match at + 1 = seq with
                | false -> line
                | true ->
                    let where = offset mod String.length line in
                    String.mapi (fun i c -> match i = where with true -> (match c with 'a' -> 'b' | '0' -> '1' | _ -> 'a') | false -> c) line)
              lines
          in
          let earlier =
            let lines = List.map (fun line -> Yojson.Safe.to_string (Older.event_before (Yojson.Safe.from_string line))) lines in
            Evidence.Pack.to_json (Evidence.Pack.make ~folder:"/tmp/project" ~generated:1_765_000_000. whole everything (Evidence.Journal.of_lines lines))
          in
          match
            ( Result.bind (Evidence.Pack.verify reread journal) (fun _ -> Evidence.Pack.verify earlier journal),
              Evidence.Pack.verify html journal,
              Evidence.Pack.verify reread (Evidence.Journal.of_lines tampered) )
          with
          | Ok _, Ok _, Error (`Verify (_ :: _)) -> true
          | Ok _, Ok _, Error (`Verify []) | Ok _, Ok _, Ok _ -> Test.fail_reportf "line %d changed and the pack still verifies" seq
          | Error (`Verify failures), _, _ | _, Error (`Verify failures), _ ->
              Test.fail_reportf "the untouched pack fails: %s" (String.concat "; " (List.map Evidence.Pack.explained failures)));
      Test.make ~name:"the exceptions are exactly the merged changes without independent approval, plus the consents, untested and failed tests"
        ~count:(Pbt.count 300) ~print journal (fun goals ->
          let rendered = render goals in
          let pack = Evidence.Pack.make ~folder:"/tmp/project" ~generated:1_765_000_000. whole everything (Evidence.Journal.of_lines (lines rendered.events)) in
          let found kind = List.sort compare (List.filter_map (fun (exception_ : Evidence.Exception.t) -> kind exception_.change exception_.kind) pack.summary.exceptions) in
          let unapproved = found (fun change -> function Merged_without_independent_approval _ -> Some change | _ -> None) in
          let always = found (fun _ -> function Granted_always { consent; _ } -> Some consent | _ -> None) in
          let steered = found (fun _ -> function Steered_call_allowed { consent; _ } -> Some consent | _ -> None) in
          let untested = found (fun change -> function Tests_not_run -> Some change | _ -> None) in
          let failed = found (fun change -> function Tests_failed { code; _ } -> Some (change ^ string_of_int code) | _ -> None) in
          let records = List.map (fun (entry : Evidence.Pack.entry) -> entry.record) pack.entries in
          let expected pick = List.sort compare (List.concat_map pick records) in
          let tests (record : Evidence.Record.t) = List.rev (List.filter (fun (check : Evidence.Record.check) -> check.kind = Test) record.checks) in
          unapproved
          = expected (fun (record : Evidence.Record.t) ->
                match (record.outcome, record.independence, List.assoc_opt record.change rendered.truth) with
                | Merged _, Absent _, (Some (false, _) | None) -> [ record.change ]
                | Merged _, Absent _, Some (true, _) -> [ "contradicts the story: " ^ record.change ]
                | _ -> [])
          && always
             = expected (fun (record : Evidence.Record.t) ->
                   List.filter_map (fun (consent : Evidence.Record.consent) -> match consent.answer with Answered { grant = Always; _ } -> Some consent.id | _ -> None) record.consents)
          && steered
             = expected (fun (record : Evidence.Record.t) ->
                   List.filter_map
                     (fun (consent : Evidence.Record.consent) ->
                       match (consent.answer, consent.steering) with Answered { grant = Once | Always; _ }, Steered _ -> Some consent.id | _ -> None)
                     record.consents)
          && untested = expected (fun (record : Evidence.Record.t) -> match tests record with [] -> [ record.change ] | _ :: _ -> [])
          && failed
             = expected (fun (record : Evidence.Record.t) ->
                 match tests record with { code; _ } :: _ when code <> 0 -> [ record.change ^ string_of_int code ] | _ -> []));
          Test.make ~name:"words name the month asked for, in English and Russian, and ask nothing without both the export verb and evidence"
        ~count:(Pbt.count 300)
        ~print:(fun (year, month, (sentence, _, _)) -> Printf.sprintf "%d-%02d %s" year month sentence)
        Gen.(
          triple (int_range 1970 2100) (int_range 1 12)
            (oneof_list
               [
                 ("Export evidence for %s %d", `English, `Asks);
                 ("export the evidence of %s, %d", `English, `Asks);
                 ("Выгрузи доказательства за %s %d", `Russian, `Asks);
                 ("экспортируй доказательства за %s %d", `Russian, `Asks);
                 ("Show the evidence for %s %d", `English, `Says_nothing);
                 ("export the posts of %s %d", `English, `Says_nothing);
               ]))
        (fun (year, month, (sentence, language, meant)) ->
          let english = [| "January"; "February"; "March"; "April"; "May"; "June"; "July"; "August"; "September"; "October"; "November"; "December" |] in
          let russian = [| "январь"; "февраль"; "март"; "апрель"; "май"; "июнь"; "июль"; "август"; "сентябрь"; "октябрь"; "Ноябрь"; "декабрь" |] in
          let names = match language with `Russian -> russian | `English -> english in
          let text = Printf.sprintf (Scanf.format_from_string sentence "%s %d") names.(month - 1) year in
          let read = Evidence.Asked.read ~now:1_796_400_000. text in
          match meant with
          | `Asks -> Option.equal ( = ) read (Evidence.Period.month ~year ~month)
          | `Says_nothing -> Option.is_none read);
    ]
