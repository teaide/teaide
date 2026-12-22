open QCheck2

let count = Pbt.count 300

let agent_logins = [ "claude[bot]"; "chatgpt-codex-connector[bot]"; "cursor[bot]"; "Copilot"; "copilot-swe-agent[bot]"; "devin-ai-integration[bot]" ]

let trailers =
  [
    "Co-Authored-By: Claude <noreply@anthropic.com>";
    "Co-authored-by: Claude Opus 4.5 <noreply@anthropic.com>";
    "Co-authored-by: Cursor Agent <cursoragent@cursor.com>";
    "Co-authored-by: Copilot <198982749+Copilot@users.noreply.github.com>";
    "Co-authored-by: devin-ai-integration[bot] <158243242+devin-ai-integration[bot]@users.noreply.github.com>";
    "co-authored-by: Codex <codex@openai.com>";
    "Co-authored-by: lena <lena@users.noreply.github.com>";
    "Co-authored-by: Claudette <claudette@example.com>";
  ]

let markers =
  [
    "🤖 Generated with [Claude Code](https://claude.com/claude-code)";
    "https://chatgpt.com/codex/tasks/task_e_1";
    "[Open in Cursor](https://cursor.com/background-agent?bcId=bc-1)";
    "Learn more in [Copilot coding agent tips](https://gh.io/copilot-coding-agent-tips)";
    "Link to Devin run: https://app.devin.ai/sessions/1";
    "Fixes #12";
  ]

let metadata =
  let open Gen in
  let some items = map (List.filter_map (fun (keep, item) -> if keep then Some item else None)) (flatten_list (List.map (fun item -> map (fun keep -> (keep, item)) bool) items)) in
  let author = oneof_weighted [ (3, oneof_list agent_logins); (3, oneof_list [ "misha"; "lena"; "dependabot[bot]"; "renovate[bot]" ]); (1, Pbt.utf8) ] in
  let branch = oneof [ oneof_list [ "claude/issue-1"; "codex/x"; "cursor/y-1"; "copilot/fix-80"; "devin/1-z"; "feat/a"; "main"; "Claude/upper" ]; Pbt.utf8 ] in
  let message = map2 (fun headline lines -> String.concat "\n" (headline :: "" :: lines)) (oneof_list [ "Fix"; "Add a test" ]) (some trailers) in
  map
    (fun (author, app_account, branch, (body, labels, messages, apps)) : Inbox.Attribution.metadata ->
      { author; account = (if app_account then App else Person); branch; body; labels; messages; apps })
    (quad author bool branch
       (quad
          (map (String.concat "\n") (some markers))
          (some [ "codex"; "claude"; "bug"; "copilot"; "Cursor"; "devin"; "ui" ])
          (list_size (int_range 0 3) message)
          (some [ "github-actions"; "copilot-swe-agent"; "claude"; "devin-ai-integration"; "vercel" ])))

let print_metadata (m : Inbox.Attribution.metadata) =
  Printf.sprintf "author %S (%s), branch %S\nbody %S\nlabels %s\nmessages %s\napps %s" m.author
    (match m.account with App -> "app" | Person -> "person")
    m.branch m.body (String.concat ", " m.labels) (String.concat " | " m.messages) (String.concat ", " m.apps)

let strength : Protocol.signal -> int = function
  | By_author _ -> 0
  | By_trailer _ -> 1
  | By_marker _ -> 2
  | By_check _ -> 3
  | By_label _ -> 4
  | By_branch _ -> 5

let position vendor =
  let rec from at = function [] -> at | known :: rest -> if known = vendor then at else from (at + 1) rest in
  from 0 Inbox.Attribution.vendors

let candidates (m : Inbox.Attribution.metadata) : Protocol.signal list =
  let lower = String.lowercase_ascii in
  let contains text part =
    let rec from at = at + String.length part <= String.length text && (String.sub text at (String.length part) = part || from (at + 1)) in
    from 0
  in
  (Protocol.By_author { login = m.author } :: By_branch { branch = m.branch } :: List.map (fun label : Protocol.signal -> By_label { label }) m.labels)
  @ List.map (fun app : Protocol.signal -> By_check { app }) m.apps
  @ List.concat_map
      (fun message ->
        List.filter_map
          (fun line -> if String.starts_with ~prefix:"co-authored-by:" (lower (String.trim line)) then Some (Protocol.By_trailer { trailer = String.trim line }) else None)
          (String.split_on_char '\n' message))
      m.messages
  @ List.filter_map
      (fun marker -> if contains (lower m.body) marker then Some (Protocol.By_marker { marker }) else None)
      [
        "generated with [claude code]"; "claude.com/claude-code"; "claude.ai/code"; "chatgpt.com/codex/tasks/"; "codex task:"; "cursor.com/background-agent"; "cursor.com/agents";
        "open in cursor"; "gh.io/copilot-coding-agent"; "copilot coding agent"; "app.devin.ai/sessions/"; "link to devin run";
      ]

let shuffled =
  Gen.(
    metadata >>= fun m ->
    map3 (fun labels messages apps -> (m, { m with labels; messages; apps })) (shuffle_list m.labels) (shuffle_list m.messages) (shuffle_list m.apps))

let snapshot =
  let open Gen in
  let vendor = oneof_list [ Protocol.Claude_code; Codex; Cursor; Copilot; Devin; Other_bot; Human ] in
  map
    (fun ((number, updated, revision, title), (vendor, labels), (checks, files, issues)) : Protocol.pull_snapshot ->
      {
        pull = Inbox.Snapshot.key ~repository:"taxonomy-team/taxonomy" number;
        repository = "taxonomy-team/taxonomy";
        number;
        revision;
        updated;
        title;
        url = Printf.sprintf "https://github.com/taxonomy-team/taxonomy/pull/%d" number;
        author = "misha";
        base = "main";
        head = "feat/x";
        body = title;
        labels;
        attribution = { vendor; signal = By_author { login = "misha" }; also = [] };
        asked_by = Some "misha";
        task = None;
        task_link = None;
        checks = List.map (fun state : Protocol.pull_check -> { name = "CI"; app = "github-actions"; state }) checks;
        issues = List.map (fun number : Protocol.linked_issue -> { number; title = "" }) issues;
        commits = [ { sha = revision; headline = title; author = "misha" } ];
        files = List.map (fun (path, (additions, deletions)) : Protocol.pull_file -> { path; change = File_modified; additions; deletions; patch = "@@ -1 +1 @@\n-a\n+b" }) files;
        notes = [];
      })
    (triple
       (quad (int_range 1 3) (oneof_list [ "2026-11-18T09:00:00Z"; "2026-11-18T10:00:00Z"; "2026-11-18T11:00:00Z" ]) (oneof_list [ "a1"; "b2" ]) (oneof_list [ "x"; "y" ]))
       (pair vendor (oneof_list [ []; [ "bug" ] ]))
       (triple
          (list_size (int_range 0 4) (oneof_list [ Protocol.Check_passed; Check_failed; Check_pending ]))
          (oneof_list [ [ ("a.ts", (1, 0)) ]; []; [ ("a.ts", (3, 2)); ("lib/b.ts", (0, 7)) ] ])
          (oneof_list [ []; [ 12 ]; [ 12; 40 ] ])))

(** One thing the log can say about a pull request. *)
type said = Landed of Protocol.pull_snapshot | Ruled of Protocol.pull_id * Inbox.Queue.ruled | Ended of Protocol.pull_id * Protocol.pull_ending

let said =
  let open Gen in
  let pull = map (Inbox.Snapshot.key ~repository:"taxonomy-team/taxonomy") (int_range 1 3) in
  let ruling = oneof [ pure Protocol.Approve_pull; map (fun note -> Protocol.Ask_changes { note }) (oneof_list [ "n"; "m" ]); map (fun note -> Protocol.Comment_pull { note }) (oneof_list [ "n"; "m" ]) ] in
  oneof_weighted
    [
      (5, map (fun s -> Landed s) snapshot);
      ( 2,
        map3
          (fun pull revision (ruling, (by, name)) -> Ruled (pull, { revision; ruling; by; name; review = "1" }))
          pull (oneof_list [ "a1"; "b2" ]) (pair ruling (oneof_list [ (Protocol.Person_id "p1", "Anya"); (Person_id "p2", "Ben") ])) );
      (1, map2 (fun pull ending -> Ended (pull, ending)) pull (oneof_list [ Protocol.Ended_merged; Ended_closed ]));
    ]

let fold saids =
  List.fold_left
    (fun queue -> function
      | Landed snapshot -> Inbox.Queue.add snapshot queue
      | Ruled (pull, ruled) -> Inbox.Queue.rule pull ruled queue
      | Ended (pull, ending) -> Inbox.Queue.end_ pull ending queue)
    Inbox.Queue.empty saids

let print_saids saids =
  String.concat "\n"
    (List.map
       (function
         | Landed s -> Printf.sprintf "landed %s %s %s %s" (match s.pull with Pull_id id -> id) s.updated s.revision s.title
         | Ruled (Pull_id id, ruled) -> Printf.sprintf "%s ruled %s %s %s" ruled.name id ruled.revision (Yojson.Basic.to_string (Protocol.pull_ruling_to_json ruled.ruling))
         | Ended (Pull_id id, ending) -> Printf.sprintf "ended %s %s" id (Yojson.Basic.to_string (Protocol.pull_ending_to_json ending)))
       saids)

let answers =
  let open Gen in
  let file = map3 (fun path status (additions, deletions) -> (path, status, additions, deletions)) (oneof [ oneof_list [ "a.ts"; "lib/b.ts"; "app/(x)/page.tsx" ]; Pbt.utf8 ]) (oneof_list [ "added"; "modified"; "removed"; "renamed" ]) (pair nat_small nat_small) in
  let check = triple (oneof_list [ "CI / lint"; "Copilot"; "build" ]) (oneof_list [ "github-actions"; "copilot-swe-agent"; "" ]) (oneof_list [ ("completed", "success"); ("completed", "failure"); ("completed", "skipped"); ("in_progress", "") ]) in
  map
    (fun ((number, title, (author, bot), sha), (body, files, checks, (labels_as_objects, threads))) ->
      let strings_or_objects items = `List (List.map (fun item -> if labels_as_objects then `Assoc [ ("name", `String item) ] else `String item) items) in
      ( (number, title, author, sha, List.map (fun (path, _, _, _) -> path) files),
        {
          Inbox.Snapshot.pull =
            `Assoc
              [
                ("number", `Int number);
                ("title", `String title);
                ("body", `String body);
                ("html_url", `String "https://github.com/o/r/pull/1");
                ("updated_at", `String "2026-11-18T10:00:00Z");
                ("user", `Assoc [ ("login", `String author); ("type", `String (if bot then "Bot" else "User")) ]);
                ("labels", strings_or_objects [ "bug"; "codex" ]);
                ("assignees", strings_or_objects [ "lena" ]);
                ("head", `Assoc [ ("ref", `String "codex/x"); ("sha", `String sha) ]);
                ("base", `Assoc [ ("ref", `String "main"); ("sha", `String "0") ]);
              ];
          files =
            `List
              (List.map
                 (fun (path, status, additions, deletions) ->
                   `Assoc
                     ([ ("filename", `String path); ("status", `String status); ("additions", `Int additions); ("deletions", `Int deletions); ("patch", `String "@@ -1 +1 @@\n-a\n+b") ]
                     @ if status = "renamed" then [ ("previous_filename", `String "old.ts") ] else []))
                 files);
          commits =
            `List
              [
                `Assoc [ ("sha", `String sha); ("commit", `Assoc [ ("message", `String "Fix\n\nCo-Authored-By: Claude <noreply@anthropic.com>"); ("author", `Assoc [ ("name", `String "misha") ]) ]) ];
                `Assoc [ ("sha", `String "2"); ("message", `String "Tidy"); ("author", `Assoc [ ("name", `String "misha") ]) ];
              ];
          checks =
            `Assoc
              [
                ( "check_runs",
                  `List
                    (List.map
                       (fun (name, app, (status, conclusion)) ->
                         `Assoc [ ("name", `String name); ("status", `String status); ("conclusion", if conclusion = "" then `Null else `String conclusion); ("app", `Assoc [ ("slug", `String app) ]) ])
                       checks) );
              ];
          statuses = `Assoc [ ("statuses", `List [ `Assoc [ ("context", `String "Vercel"); ("state", `String "success") ] ]) ];
          threads =
            `Assoc
              [
                ( "review_threads",
                  `List
                    (List.init threads (fun index ->
                         `Assoc
                           [
                             ("is_resolved", `Bool (index mod 2 = 0));
                             ("comments", `List [ `Assoc [ ("body", `String "Why?"); ("path", `String "a.ts"); ("line", `Int (index + 1)); ("author", `String "igor") ] ]);
                           ])) );
              ];
          issues = [ { number = 12; title = "Twelve" } ];
        } ))
    (pair
       (quad nat (oneof [ pure "Fix"; Pbt.utf8 ]) (pair (oneof [ oneof_list agent_logins; pure "misha"; Pbt.utf8 ]) bool) (oneof_list [ "abc123"; "def456" ]))
       (quad (oneof [ oneof_list markers; Pbt.utf8 ]) (list_size (int_range 0 4) file) (list_size (int_range 0 3) check) (pair bool (int_range 0 3))))

let tests =
  [
    Test.make ~name:"vendor detection is total: one attribution whose signal is in the metadata and names its vendor" ~count ~print:print_metadata metadata
      (fun m ->
        let found = Inbox.Attribution.detect m in
        let present = candidates m in
        let named = List.filter_map (fun signal -> Option.map (fun vendor -> (signal, vendor)) (Inbox.Attribution.names signal)) present in
        (match found.vendor with
        | Claude_code | Codex | Cursor | Copilot | Devin ->
            Inbox.Attribution.names found.signal = Some found.vendor && List.mem found.signal present
        | Human -> found.signal = By_author { login = m.author } && named = [] && m.account = Person && not (String.ends_with ~suffix:"[bot]" m.author)
        | Other_bot -> found.signal = By_author { login = m.author } && named = [] && (m.account = App || String.ends_with ~suffix:"[bot]" m.author))
        && List.for_all (fun signal -> Inbox.Attribution.names signal = Some found.vendor && List.mem signal present && signal <> found.signal) found.also);
    Test.make ~name:"vendor detection is stable: the order of labels, commits and checks never changes it" ~count
      ~print:(fun (m, _) -> print_metadata m)
      shuffled
      (fun (m, reordered) -> Inbox.Attribution.detect m = Inbox.Attribution.detect reordered && Inbox.Attribution.detect m = Inbox.Attribution.detect m);
    Test.make ~name:"precedence: the strongest kind of signal wins, then the vendor listed first" ~count ~print:print_metadata metadata (fun m ->
        let found = Inbox.Attribution.detect m in
        List.for_all
          (fun signal ->
            match Inbox.Attribution.names signal with
            | None -> true
            | Some vendor ->
                strength signal > strength found.signal || (strength signal = strength found.signal && position vendor >= position found.vendor))
          (candidates m));
    Test.make ~name:"precedence: an agent's own account decides whatever else the pull request says" ~count
      ~print:(fun (login, m) -> login ^ "\n" ^ print_metadata m)
      Gen.(pair (oneof_list agent_logins) metadata)
      (fun (login, m) ->
        let found = Inbox.Attribution.detect { m with author = login } in
        found.signal = By_author { login } && Inbox.Attribution.names (By_author { login }) = Some found.vendor);
    Test.make ~name:"a pull request maps to a queue item that round-trips through JSON" ~count
      ~print:(fun ((number, title, author, sha, _), _) -> Printf.sprintf "#%d %S by %S at %s" number title author sha)
      answers
      (fun ((number, title, author, sha, paths), answers) ->
        match Inbox.Snapshot.parse ~repository:"o/r" answers with
        | Error (`Snapshot (Misshaped { part; found })) -> Test.fail_reportf "misshaped %s: %s" part found
        | Ok parsed ->
            let event : Protocol.event = { seq = 1; ts = 0.; session = Session_id "s"; body = Pull_landed { snapshot = parsed } } in
            parsed.number = number && parsed.title = title && parsed.author = author && parsed.revision = sha
            && parsed.pull = Inbox.Snapshot.key ~repository:"o/r" number
            && List.map (fun (file : Protocol.pull_file) -> file.path) parsed.files = paths
            && Protocol.pull_snapshot_parsed (Protocol.pull_snapshot_to_json parsed :> Yojson.Safe.t) = Ok parsed
            && Protocol.event_parsed (Yojson.Safe.from_string (Yojson.Safe.to_string (Protocol.event_to_json event))) = Ok event
            && List.map (fun (item : Inbox.Queue.item) -> item.snapshot) (Inbox.Queue.items (Inbox.Queue.of_events [ event ])) = [ parsed ]);
    Test.make ~name:"queue items deduplicate: any refresh order, and any repeat, lands on the same queue" ~count ~print:(fun (a, _) -> print_saids a)
      Gen.(list_size (int_range 0 20) said >>= fun saids -> map (fun other -> (saids, other)) (shuffle_list saids))
      (fun (saids, reordered) ->
        Inbox.Queue.items (fold saids) = Inbox.Queue.items (fold reordered)
        && Inbox.Queue.items (fold (saids @ reordered)) = Inbox.Queue.items (fold saids)
        && List.for_all (function Landed snapshot -> Inbox.Queue.news (fold saids) snapshot = None | Ruled _ | Ended _ -> true) saids);
    Test.make ~name:"merging queues is commutative, associative and idempotent" ~count
      ~print:(fun (a, b, c) -> String.concat "\n--\n" (List.map print_saids [ a; b; c ]))
      Gen.(triple (list_size (int_range 0 8) said) (list_size (int_range 0 8) said) (list_size (int_range 0 8) said))
      (fun (a, b, c) ->
        let a, b, c = (fold a, fold b, fold c) in
        let same x y = Inbox.Queue.items x = Inbox.Queue.items y in
        same (Inbox.Queue.merge a b) (Inbox.Queue.merge b a)
        && same (Inbox.Queue.merge a (Inbox.Queue.merge b c)) (Inbox.Queue.merge (Inbox.Queue.merge a b) c)
        && same (Inbox.Queue.merge a a) a);
    Test.make ~name:"news is exactly what changes the queue" ~count ~print:(fun (saids, _) -> print_saids saids)
      Gen.(pair (list_size (int_range 0 12) said) snapshot)
      (fun (saids, snapshot) ->
        let queue = fold saids in
        match Inbox.Queue.news queue snapshot with
        | Some fresh -> fresh = snapshot && Inbox.Queue.items (Inbox.Queue.add snapshot queue) <> Inbox.Queue.items queue
        | None ->
            Inbox.Queue.items (Inbox.Queue.add snapshot queue) = Inbox.Queue.items queue
            || Option.fold ~none:false ~some:(fun (item : Inbox.Queue.item) -> item.ending <> None) (Inbox.Queue.find (Inbox.Queue.add snapshot queue) snapshot.pull));
    Test.make ~name:"a listing of pull requests written from its type reads back the same, its words as a person says them" ~count
      Gen.(
        pair
          (option (oneof_list Inbox.Queue.Row.[ Claude_code; Codex; Cursor; Copilot; Devin; Other_bot; Human ]))
          (option (oneof_list Inbox.Pulls.[ Waiting; Approved; Changes_requested; Merged; Closed; All ])))
      (fun (vendor, standing) ->
        let words = String.split_on_char '"' (Yojson.Basic.to_string (Inbox.Pulls.listing_to_json { vendor; standing })) in
        Inbox.Pulls.listing_of_json (Inbox.Pulls.listing_to_json { vendor; standing }) = { vendor; standing }
        && (standing <> Some All || List.mem "all" words)
        && (vendor <> Some Other_bot || List.mem "other_bot" words));
    Test.make ~name:"a ruling maps to exactly one GitHub review, and the review maps back to it" ~count
      ~print:(fun (s, r, _) -> Printf.sprintf "%d %s %s" s.Protocol.number s.revision (Yojson.Basic.to_string (Protocol.pull_ruling_to_json r)))
      Gen.(
        let ruling = oneof [ pure Protocol.Approve_pull; map (fun note -> Protocol.Ask_changes { note }) Pbt.utf8; map (fun note -> Protocol.Comment_pull { note }) Pbt.utf8 ] in
        triple snapshot ruling ruling)
      (fun (snapshot, ruling, other) ->
        let write = Inbox.Write.of_ruling snapshot ruling in
        let arguments = Inbox.Write.arguments write in
        Inbox.Write.ruling write = ruling
        && Inbox.Write.of_arguments arguments = Ok write
        && Inbox.Write.of_arguments (Yojson.Safe.from_string (Yojson.Safe.to_string arguments)) = Ok write
        && write.number = snapshot.number && write.commit = snapshot.revision
        && (ruling = other || Inbox.Write.arguments (Inbox.Write.of_ruling snapshot other) <> arguments));
  ]

(** A piece of a pull request's description. *)
type piece =
  | Closes of { verb : string; between : string; issue : int }  (** A closing verb and the issue it names. *)
  | Mentions of int  (** An issue named without a closing verb. *)
  | Prose of string
  | Not_an_issue of string  (** A closing verb before a reference that is no number. *)

let written pieces =
  String.concat ""
    (List.map
       (fun (separator, piece) ->
         separator
         ^
         match piece with
         | Closes { verb; between; issue } -> Printf.sprintf "%s%s#%d" verb between issue
         | Mentions issue -> Printf.sprintf "see #%d" issue
         | Prose word -> word
         | Not_an_issue verb -> verb ^ " #abc")
       pieces)

let queue_tests =
  let description =
    let open Gen in
    let verb = oneof_list [ "close"; "Closes"; "CLOSED"; "fix"; "Fixes"; "fixed"; "Resolve"; "resolves"; "RESOLVED" ] in
    let piece =
      oneof_weighted
        [
          (3, map3 (fun verb between issue -> Closes { verb; between; issue }) verb (oneof_list [ " "; ": "; "  " ]) (int_range 1 30));
          (2, map (fun issue -> Mentions issue) (int_range 1 30));
          (3, map (fun word -> Prose word) (oneof_list [ "see"; "the"; "fixture"; "prefix"; "closet"; "unfixed"; "refs"; "#"; "PR"; "Fixing" ]));
          (1, map (fun verb -> Not_an_issue verb) verb);
        ]
    in
    let separator = oneof_list [ " "; "\n"; ", "; ". "; " ("; ")\n"; "; "; ": "; "! "; "\t"; " ["; "]\r\n" ] in
    list_size (int_range 0 12) (pair separator piece)
  in
  [
    Test.make ~name:"the issues a description closes are found in order, once each, whatever the verb's case and the punctuation around them; a mention links nothing"
      ~count ~print:written description (fun pieces ->
        let closed = List.filter_map (function _, Closes { issue; _ } -> Some issue | _, (Mentions _ | Prose _ | Not_an_issue _) -> None) pieces in
        let once = List.fold_left (fun kept issue -> if List.mem issue kept then kept else kept @ [ issue ]) [] closed in
        Inbox.Snapshot.linked (written pieces) = once);
    Test.make ~name:"issues are linked from the description as GitHub reads it" ~count:1 Gen.unit (fun () ->
        Inbox.Snapshot.linked "Fixes #12, closes #40.\nSee #7; fixed: #12 (resolves #3)" = [ 12; 40; 3 ]
        && Inbox.Snapshot.linked "" = []
        && Inbox.Snapshot.linked "fixes#12 fixes # fixes #x12" = []);
    Test.make
      ~name:"a pull request in the queue reads as merged or closed once it ended, else sent back if anyone asked changes on its revision, else approved if anyone approved it, else waiting; a comment or a ruling on an older revision leaves it waiting"
      ~count ~print:print_saids
      Gen.(list_size (int_range 0 20) said)
      (fun saids ->
        List.for_all
          (fun (item : Inbox.Queue.item) ->
            let row = Inbox.Queue.row item in
            let ours = function
              | Landed _ -> false
              | Ruled (pull, _) | Ended (pull, _) -> pull = item.snapshot.pull
            in
            let ended = List.filter_map (function Ended (_, ending) as said when ours said -> Some ending | _ -> None) saids in
            let on_revision verdict =
              List.filter_map
                (function
                  | Ruled (_, ruled) as said when ours said && ruled.revision = item.snapshot.revision -> Option.map (fun () -> ruled.name) (verdict ruled.ruling)
                  | Landed _ | Ruled _ | Ended _ -> None)
                saids
            in
            let asked = on_revision (function Protocol.Ask_changes _ -> Some () | Approve_pull | Comment_pull _ -> None)
            and approved = on_revision (function Protocol.Approve_pull -> Some () | Ask_changes _ | Comment_pull _ -> None) in
            match (row.standing, row.ruled_by) with
            | Merged, None -> List.mem Protocol.Ended_merged ended
            | Closed, None -> List.mem Protocol.Ended_closed ended
            | Changes_requested, Some name -> ended = [] && List.mem name asked
            | Approved, Some name -> ended = [] && asked = [] && List.mem name approved
            | Waiting, None -> ended = [] && asked = [] && approved = []
            | (Merged | Closed | Changes_requested | Approved | Waiting), _ -> false)
          (Inbox.Queue.items (fold saids)));
    Test.make ~name:"a queue row counts each check once by how it ended, and sums the lines its files add and remove" ~count
      ~print:(fun (snapshot : Protocol.pull_snapshot) -> Yojson.Basic.to_string (Protocol.pull_snapshot_to_json snapshot))
      snapshot
      (fun snapshot ->
        let row = Inbox.Queue.row { snapshot; rulings = []; ending = None } in
        let counted state = List.length (List.filter (fun (check : Protocol.pull_check) -> check.state = state) snapshot.checks) in
        row.checks.passed + row.checks.failed + row.checks.pending = List.length snapshot.checks
        && row.checks.passed = counted Check_passed
        && row.checks.failed = counted Check_failed
        && row.additions = List.fold_left (fun sum (file : Inbox.Queue.Row.file) -> sum + file.additions) 0 row.files
        && row.deletions = List.fold_left (fun sum (file : Inbox.Queue.Row.file) -> sum + file.deletions) 0 row.files
        && List.length row.files = List.length snapshot.files
        && row.issues = List.map (fun (issue : Protocol.linked_issue) -> issue.number) snapshot.issues);
  ]

let shared () =
  let dir = Filename.temp_dir "teaide-pbt-inbox" "" in
  at_exit (fun () -> ignore (Sys.command (Filename.quote_command "rm" [ "-rf"; dir ])));
  let log = Result.get_ok (Log.open_ ~dir) in
  let hub = Integration.Hub.start ~project:dir ~path:[] in
  (log, hub, Inbox.Pulls.create log ~session:(Session_id "s") hub, ref 0)

let pulled (log, _, _, cases) saids =
  incr cases;
  let repository = Printf.sprintf "case-%d/taxonomy" !cases in
  let moved pull = Inbox.Snapshot.key ~repository (List.find (fun number -> Inbox.Snapshot.key ~repository:"taxonomy-team/taxonomy" number = pull) [ 1; 2; 3; 4 ]) in
  List.iter
    (fun said ->
      ignore
        (Log.append log ~session:(Session_id "s")
           (match said with
           | Landed snapshot -> Pull_landed { snapshot = { snapshot with repository; pull = moved snapshot.pull } }
           | Ruled (pull, { revision; ruling; by; name; review }) -> Pull_ruled { pull = moved pull; revision; ruling; by; name; review }
           | Ended (pull, ending) -> Pull_ended { pull = moved pull; ending })))
    saids;
  (repository, moved)

let pulls_tests =
  let ruling_on = lazy (shared ()) in
  let listing =
    lazy
      (let ((_, _, pulls, _) as made) = shared () in
       Result.get_ok (Inbox.Pulls.host pulls);
       made)
  in
  [
    Test.make
      ~name:"a ruling is refused for a pull request the queue lacks, one that ended, or one this person already ruled on this revision; a blank note is refused before anyone is asked; else the person is asked, and nothing is logged as ruled unless GitHub took it"
      ~count
      ~print:(fun (saids, ((number, (Protocol.Person_id by, _)), ruling, grant)) ->
        Printf.sprintf "%s\n%s rules #%d %s, %s" (print_saids saids) by number
          (Yojson.Basic.to_string (Protocol.pull_ruling_to_json ruling))
          (Yojson.Basic.to_string (Protocol.grant_to_json grant)))
      Gen.(
        pair
          (list_size (int_range 0 12) said)
          (triple
             (pair (int_range 1 4) (oneof_list [ (Protocol.Person_id "p1", "Anya"); (Person_id "p2", "Ben") ]))
             (oneof
                [
                  pure Protocol.Approve_pull;
                  map (fun note -> Protocol.Ask_changes { note }) (oneof_list [ ""; "  \n"; "please split it" ]);
                  map (fun note -> Protocol.Comment_pull { note }) (oneof_list [ ""; "nice" ]);
                ])
             (oneof_list [ Protocol.Once; Deny ])))
      (fun (saids, ((number, (by, name)), ruling, grant)) ->
        let ((log, _, pulls, _) as shared) = Lazy.force ruling_on in
        let _, moved = pulled shared saids in
        let given = Inbox.Snapshot.key ~repository:"taxonomy-team/taxonomy" number in
        let pull = moved given in
        let from = Log.last log in
        let answering =
          Lwt.bind
            (Log.awaited log ~from (function Consent_asked { consent; asker = For_review asked; _ } when asked = pull -> Some consent | _ -> None))
            (fun consent -> Lwt.return (ignore (Log.append log ~session:(Session_id "s") (Consent_answered { consent; grant; by = None }))))
        in
        let result = Lwt_main.run (Inbox.Pulls.rule pulls ~by ~name ~identity:Owners_integration pull ruling) in
        Lwt.cancel answering;
        let after = List.map (fun (event : Protocol.event) -> event.body) (Log.since log from) in
        let asked = List.exists (function Protocol.Consent_asked _ -> true | _ -> false) after in
        let expected : (unit, Protocol.problem) result =
          match Inbox.Queue.find (fold saids) given with
          | None -> Error (Pull_not_found { pull })
          | Some item ->
              let ruled_before =
                List.exists
                  (function
                    | Ruled (p, ruled) -> p = given && ruled.by = by && ruled.revision = item.snapshot.revision && (match ruled.ruling with Approve_pull | Ask_changes _ -> true | Comment_pull _ -> false)
                    | Landed _ | Ended _ -> false)
                  saids
              in
              let blank = match ruling with Approve_pull -> false | Ask_changes { note } | Comment_pull { note } -> String.trim note = "" in
              if item.ending <> None || ruled_before then Error (Pull_settled { pull })
              else if blank then Error (Pull_note_empty { pull })
              else Error (match grant with Deny -> Pull_declined { pull } | Once | Always | Grant_revoked -> Pull_unwritten { pull; report = "" })
        in
        let same =
          match (result, expected) with
          | Error (Pull_unwritten { pull = got; _ }), Error (Pull_unwritten { pull = wanted; _ }) -> got = wanted
          | _ -> result = expected
        in
        let should_ask = match expected with Error (Pull_declined _ | Pull_unwritten _) -> true | _ -> false in
        (same || Test.fail_reportf "got %s" (Result.fold ~ok:(fun () -> "ok") ~error:(fun problem -> Yojson.Basic.to_string (Protocol.problem_to_json problem)) result))
        && (asked = should_ask || Test.fail_reportf "asked: %b" asked)
        && not (List.exists (function Protocol.Pull_ruled _ -> true | _ -> false) after));
    Test.make ~name:"the queue lists the waiting pull requests unless asked for another standing, every one when asked for all, and only one vendor's when asked" ~count
      ~print:(fun (saids, _) -> print_saids saids)
      Gen.(
        pair
          (list_size (int_range 0 15) said)
          (pair
             (option (oneof_list Inbox.Queue.Row.[ Claude_code; Codex; Cursor; Copilot; Devin; Other_bot; Human ]))
             (option (oneof_list Inbox.Pulls.[ Waiting; Approved; Changes_requested; Merged; Closed; All ]))))
      (fun (saids, (vendor, standing)) ->
        let ((_, hub, _, _) as shared) = Lazy.force listing in
        let repository, moved = pulled shared saids in
        let listed =
          Lwt_main.run (Integration.Hub.call hub ~integration:"queue" ~tool:"pulls" (Inbox.Pulls.listing_to_json { vendor; standing } :> Yojson.Safe.t))
          |> Result.get_ok |> Yojson.Safe.Util.member "pulls" |> Yojson.Safe.Util.to_list
          |> List.filter_map (fun row -> Yojson.Safe.Util.(if to_string (member "repository" row) = repository then Some (to_string (member "pull" row)) else None))
        in
        let wanted (row : Inbox.Queue.Row.t) =
          Option.fold ~none:true ~some:(fun vendor -> vendor = row.vendor) vendor
          &&
          match (standing, row.standing) with
          | Some All, _ -> true
          | (None | Some Waiting), Waiting | Some Approved, Approved | Some Changes_requested, Changes_requested | Some Merged, Merged | Some Closed, Closed -> true
          | _ -> false
        in
        listed
        = List.filter_map
            (fun item ->
              let row = Inbox.Queue.row item in
              if wanted row then Some (let (Pull_id pull) = moved (Pull_id row.pull) in pull) else None)
            (Inbox.Queue.items (fold saids)));
  ]

let () = Pbt.run (tests @ queue_tests @ pulls_tests)
