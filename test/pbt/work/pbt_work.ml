open QCheck2

let ulid time entropy = Chat.Ulid.make ~time ~entropy
let issues = [| ulid 1_700_000_000_000 "issue00000"; ulid 1_700_000_000_000 "issue00001"; ulid 1_700_000_000_000 "issue00002" |]
let board = ulid 1_700_000_000_000 "board00000"
let people = [| ("01JD000000000000000000000A:p1", "Ada", "purple"); ("01JD000000000000000000000B:p1", "Bo", "teal"); ("01JD000000000000000000000C:p2", "Cy", "cyan") |]

let person machine =
  let key, name, colour = people.(machine) in
  Chat.Author.person ~key ~name ~colour

let category = Gen.oneof_list [ Work.Event.To_do; In_progress; Done ]
let column = Gen.oneof_list [ "To Do"; "In Progress"; "Review"; "Done" ]
let relation = Gen.oneof_list [ Work.Event.Blocks; Relates; Duplicates; Clones; Child_of; Named "Causes" ]
let foreign key : Work.Event.origin = { source = Jira; key; url = "https://site.invalid/browse/" ^ key }

let change =
  Gen.(
    oneof_weighted
      [
        (4, map (fun text -> `Issue (Work.Event.Set (Title text))) Pbt.utf8);
        (2, map (fun text -> `Issue (Work.Event.Set (Body text))) Pbt.utf8);
        (2, map2 (fun name category -> `Issue (Work.Event.Set (Status { name; category }))) column category);
        (2, map (fun who -> `Issue (Work.Event.Set (Assignee who))) (option (oneof_list [ "Ada"; "Bo"; "Cy" ])));
        (2, map (fun labels -> `Issue (Work.Event.Set (Labels labels))) (list_small (oneof_list [ "good-first-issue"; "backend"; "docs"; "ж" ])));
        ( 3,
          map3
            (fun relation direction target -> `Issue (Work.Event.Linked { relation; direction; target }))
            relation
            (oneof_list [ Work.Event.Outward; Inward ])
            (oneof [ map (fun at -> Work.Event.Native issues.(at)) (int_range 0 2); map (fun n -> Work.Event.Foreign (foreign (Printf.sprintf "EXT-%d" n))) (int_range 1 3) ]) );
        (3, map (fun text -> `Issue (Work.Event.Commented text)) Pbt.utf8);
        (1, pure (`Issue (Work.Event.Imported (foreign "DREAM-12"))));
        (1, pure (`Issue (Work.Event.Created Issue)));
        (1, pure (`Board (Work.Event.Created Board)));
        (1, map (fun text -> `Board (Work.Event.Set (Title text))) Pbt.utf8);
        (1, map (fun columns -> `Board (Work.Event.Set (Columns columns))) (list_small column));
        (3, map2 (fun at column -> `Board (Work.Event.Set (Card { issue = issues.(at); column }))) (int_range 0 2) (option column));
      ])

let run = Gen.(list_size (int_range 1 50) (tup5 (int_range 0 2) (int_range 0 2) (int_range 1_700_000_000_000 1_700_000_000_300) (string_size (pure 10)) change))

let simulated script =
  let clocks = Array.make 3 Chat.Stamp.zero in
  let made = Array.make 3 false in
  let boarded = ref false in
  List.concat_map
    (fun (machine, which, wall, entropy, step) ->
      let event subject change =
        let stamp = Chat.Stamp.next clocks.(machine) ~now:wall in
        clocks.(machine) <- stamp;
        ({ id = ulid wall (String.sub (Digest.string (entropy ^ string_of_int (Chat.Stamp.(stamp.count)))) 0 10); subject; stamp; author = person machine; change } : Work.Event.t)
      in
      match step with
      | `Issue change ->
          let first = if made.(which) then [] else [ event issues.(which) (Created Issue) ] in
          made.(which) <- true;
          first @ [ event issues.(which) change ]
      | `Board change ->
          let first = if !boarded then [] else [ event board (Created Board) ] in
          boarded := true;
          first @ [ event board change ])
    script

let ledger events = List.fold_left (fun ledger event -> Work.Ledger.add event ledger) Work.Ledger.empty events
let shuffled seed list = List.map snd (List.sort compare (List.mapi (fun at item -> (Hashtbl.hash (seed, at), item)) list))
let views ledger = (Work.Ledger.issues ledger, Work.Ledger.boards ledger)
let ids ledger = List.map (fun (event : Work.Event.t) -> Chat.Ulid.to_string event.id) (Work.Ledger.events ledger)

let converge =
  Test.make ~name:"native objects converge whatever order and grouping the events arrive in" ~count:(Pbt.count 500)
    Gen.(tup3 run int int)
    (fun (script, one, other) ->
      let events = simulated script in
      let parts seed = List.partition (fun (event : Work.Event.t) -> Hashtbl.hash (seed, Chat.Ulid.to_string event.id) mod 2 = 0) events in
      let a, b = parts one in
      let c, d = parts other in
      let whole = ledger events in
      views (ledger (shuffled one events)) = views whole
      && views (Work.Ledger.union (ledger a) (ledger b)) = views whole
      && views (Work.Ledger.union (Work.Ledger.union (ledger d) (ledger (shuffled other c))) (ledger a)) = views whole)

let union_laws =
  Test.make ~name:"merging ledgers is commutative, associative and idempotent" ~count:(Pbt.count 300)
    Gen.(tup3 run run run)
    (fun (x, y, z) ->
      let x = ledger (simulated x) and y = ledger (simulated y) and z = ledger (simulated z) in
      ids (Work.Ledger.union x y) = ids (Work.Ledger.union y x)
      && ids (Work.Ledger.union x (Work.Ledger.union y z)) = ids (Work.Ledger.union (Work.Ledger.union x y) z)
      && ids (Work.Ledger.union x x) = ids x
      && views (Work.Ledger.union x y) = views (Work.Ledger.union y x))

let registers =
  Test.make ~name:"every field is held by its latest writer, links and comments only grow" ~count:(Pbt.count 500) run (fun script ->
      let events = simulated script in
      let whole = ledger events in
      let latest subject pick =
        List.fold_left (fun found (event : Work.Event.t) -> if event.subject = subject then Option.fold ~none:found ~some:Option.some (pick event.change) else found) None (Work.Ledger.events whole)
      in
      List.for_all
        (fun (issue : Work.Issue.t) ->
          issue.title = Option.value ~default:"" (latest issue.id (function Work.Event.Set (Title title) -> Some title | _ -> None))
          && issue.assignee = Option.join (latest issue.id (function Work.Event.Set (Assignee who) -> Some who | _ -> None))
          && List.length issue.comments = List.length (List.filter (fun (event : Work.Event.t) -> event.subject = issue.id && match event.change with Commented _ -> true | _ -> false) events)
          && List.length issue.links = List.length (List.sort_uniq compare (List.filter_map (fun (event : Work.Event.t) -> if event.subject = issue.id then match event.change with Linked link -> Some (link.relation, link.direction, link.target) | _ -> None else None) events)))
        (Work.Ledger.issues whole)
      && List.for_all
           (fun (found : Work.Board.t) ->
             List.for_all
               (fun at ->
                 let issue = issues.(at) in
                 List.assoc_opt issue found.cards = Option.join (latest board (function Work.Event.Set (Card card) when card.issue = issue -> Some card.column | _ -> None)))
               [ 0; 1; 2 ])
           (Work.Ledger.boards whole))

let sheets =
  Test.make ~name:"a sheet reads back sorted and once each; any union of two sheets reads back as the merge" ~count:(Pbt.count 300)
    Gen.(tup3 run run int)
    (fun (one, other, seed) ->
      let one = simulated one and other = simulated other in
      let write events = Work.Sheet.write ~to_json:Work.Event.to_json ~compare:Work.Event.compare events in
      let read text = fst (Work.Sheet.read ~of_json:Work.Event.of_json text) in
      let lines text = List.filter (fun line -> line <> "") (String.split_on_char '\n' text) in
      let mixed = String.concat "\n" ([ "<<<<<<< ours" ] @ shuffled seed (lines (write one) @ lines (write other) @ lines (write one)) @ [ ">>>>>>> theirs"; "" ]) in
      read (write one) = List.sort_uniq Work.Event.compare one
      && ids (ledger (read mixed)) = ids (Work.Ledger.union (ledger one) (ledger other)))

let json =
  Test.make ~name:"every event reads back from its JSON, also from the form before 2026-12-14" ~count:(Pbt.count 300) run (fun script ->
      List.for_all
        (fun event ->
          let written = Work.Event.to_json event in
          Work.Event.of_json written = Ok event && Yojson.Safe.equal (Older.value Older.work_event (Older.before Older.work_event written)) written)
        (simulated script))

let site = "https://dream-team.atlassian.net"

let export =
  Gen.(
    let key n = Printf.sprintf "DRM-%d" n in
    let link = tup3 (oneof_list [ "Blocks"; "Relates"; "Duplicate"; "Cloners"; "Causes" ]) (oneof_list [ `Out; `In ]) (oneof [ map key (int_range 1 10); pure "OPS-7" ]) in
    let issue n =
      map4
        (fun (summary, status) labels links (parent, comments, day) ->
          ( key n,
            `Assoc
              [
                ("id", `String (string_of_int (10000 + n)));
                ("key", `String (key n));
                ("self", `String (site ^ "/rest/api/3/issue/" ^ string_of_int (10000 + n)));
                ( "fields",
                  `Assoc
                    ([
                       ("summary", `String summary);
                       ("status", `Assoc [ ("name", `String (fst status)); ("statusCategory", `Assoc [ ("key", `String (snd status)) ]) ]);
                       ("labels", `List (List.map (fun label -> `String label) labels));
                       ("created", `String (Printf.sprintf "2026-11-%02dT09:%02d:00.000+0000" day n));
                       ("updated", `String (Printf.sprintf "2026-11-%02dT10:00:00.000+0100" (day + 1)));
                       ("assignee", `Null);
                       ("project", `Assoc [ ("key", `String "DRM"); ("name", `String "Dream web") ]);
                       ( "issuelinks",
                         `List
                           (List.map
                              (fun (name, side, other) ->
                                `Assoc
                                  [
                                    ("type", `Assoc [ ("name", `String name); ("inward", `String "is linked by"); ("outward", `String "links") ]);
                                    ((match side with `Out -> "outwardIssue" | `In -> "inwardIssue"), `Assoc [ ("key", `String other) ]);
                                  ])
                              links) );
                       ( "comment",
                         `Assoc [ ("comments", `List (List.map (fun text -> `Assoc [ ("author", `Assoc [ ("displayName", `String "Maya Chen") ]); ("body", `String text); ("created", `String "2026-11-20T08:00:00.000Z") ]) comments)) ] );
                     ]
                    @ Option.fold ~none:[] ~some:(fun parent -> [ ("parent", `Assoc [ ("key", `String (key parent)) ]) ]) parent) );
              ] ))
        (pair Pbt.utf8 (oneof_list [ ("To Do", "new"); ("In Progress", "indeterminate"); ("Done", "done") ]))
        (list_small (oneof_list [ "good-first-issue"; "backend"; "ж" ]))
        (list_size (int_range 0 3) link)
        (triple (option (int_range 1 10)) (list_small Pbt.utf8) (int_range 1 20))
    in
    bind (int_range 1 8) (fun size -> flatten_list (List.init size (fun at -> issue (at + 1)))))

let imported events = Result.map (fun (imported : Work.Jira.imported) -> imported) (Work.Jira.import (`Assoc [ ("issues", `List (List.map snd events)) ]))

let jira_ids =
  Test.make ~name:"a Jira import keeps every key as one native issue, and importing again or reordered adds nothing" ~count:(Pbt.count 300)
    Gen.(pair export int)
    (fun (exported, seed) ->
      match (imported exported, imported (shuffled seed exported)) with
      | Ok first, Ok again ->
          let whole = ledger first.events in
          let issued = Work.Ledger.issues whole in
          List.for_all
            (fun (key, _) ->
              match List.filter (fun (issue : Work.Issue.t) -> Option.map (fun (origin : Work.Event.origin) -> origin.key) issue.origin = Some key) issued with
              | [ issue ] -> issue.id = Work.Jira.subject ~site key && Work.Issue.handle issue = key
              | _ -> false)
            exported
          && List.length issued = List.length exported
          && ids (ledger again.events) = ids whole
          && ids (Work.Ledger.union whole (ledger again.events)) = ids whole
          && List.length (Work.Ledger.boards whole) = 1
      | Error _, _ | _, Error _ -> false)

let jira_kept =
  Test.make ~name:"a Jira import gives its events the ids it gave them when variants were written the other way" ~count:1 (Gen.pure ()) (fun () ->
      let exported : Yojson.Safe.t =
        `Assoc
          [
            ("key", `String "DRM-1");
            ("self", `String (site ^ "/rest/api/3/issue/10001"));
            ( "fields",
              `Assoc
                [
                  ("summary", `String "Route ids");
                  ("status", `Assoc [ ("name", `String "In Progress"); ("statusCategory", `Assoc [ ("key", `String "indeterminate") ]) ]);
                  ("labels", `List [ `String "backend" ]);
                  ("created", `String "2026-11-20T08:00:00.000Z");
                  ("updated", `String "2026-11-21T08:00:00.000Z");
                  ("assignee", `Null);
                  ("project", `Assoc [ ("key", `String "DRM"); ("name", `String "Dream web") ]);
                  ("parent", `Assoc [ ("key", `String "DRM-9") ]);
                  ("issuelinks", `List [ `Assoc [ ("type", `Assoc [ ("name", `String "Causes") ]); ("outwardIssue", `Assoc [ ("key", `String "OPS-7") ]) ] ]);
                  ( "comment",
                    `Assoc
                      [
                        ( "comments",
                          `List [ `Assoc [ ("author", `Assoc [ ("displayName", `String "Maya Chen") ]); ("body", `String "done"); ("created", `String "2026-11-20T08:00:00.000Z") ] ] );
                      ] );
                ] );
          ]
      in
      let before =
        [
          "01M7VZGC00A62FW8V2H91667J1"; "01M7VZGC0017Q7EYMF5SP8B8M2"; "01M7YHX300PCY7Y4ZPERDHSCMA"; "01M7YHX300YF960KC59SGC9HT4"; "01M7YHX300K12244N4Y9AHZWYS";
          "01M7YHX300PBNMCT60MCRQHM9X"; "01M7YHX300JB86DXV7B4YEMNWH"; "01M7VZGC00TKJSFYX7WYPGR1E9"; "01M7VZGC00C10DZB3AWP79HBSJ"; "01M7VZGC00DSNZGH2WP4KMSDGX";
        ]
      in
      match imported [ ("DRM-1", exported) ] with
      | Error (`Jira _) -> false
      | Ok { events; _ } ->
          let given = List.map (fun (event : Work.Event.t) -> Chat.Ulid.to_string event.id) events in
          List.filteri (fun at _ -> at < List.length before) given = before || Test.fail_reportf "%s" (String.concat " " given))

let jira_links =
  Test.make ~name:"a Jira import keeps every link: native between exported issues, to Jira otherwise" ~count:(Pbt.count 300) export (fun exported ->
      match imported exported with
      | Error _ -> false
      | Ok result ->
          let issued = Work.Ledger.issues (ledger result.events) in
          let issue key = List.find (fun (issue : Work.Issue.t) -> issue.id = Work.Jira.subject ~site key) issued in
          let has key link = List.exists (fun (found : Work.Issue.link) -> found = link) (issue key).links in
          let named name : Work.Event.relation =
            match name with "Blocks" -> Blocks | "Relates" -> Relates | "Duplicate" -> Duplicates | "Cloners" -> Clones | other -> Named other
          in
          let entries =
            List.concat_map
              (fun (key, json) ->
                let open Yojson.Safe.Util in
                List.map
                  (fun link ->
                    let name = to_string (member "name" (member "type" link)) in
                    match (member "outwardIssue" link, member "inwardIssue" link) with
                    | `Assoc _ as out, _ -> (key, name, `Out, to_string (member "key" out))
                    | _, other -> (key, name, `In, to_string (member "key" other)))
                  (to_list (member "issuelinks" (member "fields" json))))
              exported
          in
          let exported_key key = List.mem_assoc key exported in
          List.for_all
            (fun (key, name, side, other) ->
              let relation = named name in
              match (side, exported_key other) with
              | `Out, true -> has key { relation; direction = Outward; target = Native (Work.Jira.subject ~site other) }
              | `In, true -> has other { relation; direction = Outward; target = Native (Work.Jira.subject ~site key) }
              | `Out, false -> has key { relation; direction = Outward; target = Foreign { source = Jira; key = other; url = site ^ "/browse/" ^ other } }
              | `In, false -> has key { relation; direction = Inward; target = Foreign { source = Jira; key = other; url = site ^ "/browse/" ^ other } })
            entries
          && result.links
             = List.length
                 (List.sort_uniq compare
                    (List.filter_map
                       (fun (key, name, side, other) ->
                         match (side, exported_key other) with `Out, true -> Some (key, name, other) | `In, true -> Some (other, name, key) | _, false -> None)
                       entries)))

let notion_export =
  Gen.(
    let hex = map (fun chars -> String.of_seq (List.to_seq chars)) (list_size (pure 32) (oneof_list (String.to_seq "0123456789abcdef" |> List.of_seq))) in
    bind (int_range 1 6) (fun size ->
        bind (list_size (pure size) (pair hex (oneof_list [ "Handbook"; "Deploying dream-web"; "Café menu"; "Онбординг"; "Handbook"; "!!" ]))) (fun pages ->
            let pages = List.sort_uniq (fun (one, _) (other, _) -> String.compare one other) pages in
            let links =
              list_size (int_range 0 4)
                (oneof
                   [
                     map2 (fun at form -> `Known (at, form)) (int_range 0 (List.length pages - 1)) (oneof_list [ `Relative; `Url; `Dashed ]);
                     map (fun id -> `Unknown id) hex;
                     pure `Web;
                   ])
            in
            map
              (fun bodies ->
                List.map2
                  (fun (id, title) body ->
                    let target = function
                      | `Known (at, `Relative) ->
                          let other, name = List.nth pages at in
                          String.concat "%20" (String.split_on_char ' ' name) ^ "%20" ^ other ^ ".md"
                      | `Known (at, `Url) ->
                          let other, _ = List.nth pages at in
                          "https://www.notion.so/Page-" ^ other
                      | `Known (at, `Dashed) ->
                          let other, _ = List.nth pages at in
                          "https://www.notion.so/" ^ String.concat "-" [ String.sub other 0 8; String.sub other 8 4; String.sub other 12 4; String.sub other 16 4; String.sub other 20 12 ]
                      | `Unknown other -> "https://www.notion.so/Elsewhere-" ^ other
                      | `Web -> "https://aantron.github.io/dream/"
                    in
                    ( (title ^ " " ^ id ^ ".md", "# " ^ title ^ "\n\n" ^ String.concat "\n" (List.mapi (fun at link -> Printf.sprintf "- [link %d](%s)" at (target link)) body) ^ "\n"),
                      (id, List.map (fun link -> (target link, match link with `Known (at, _) -> Some (fst (List.nth pages at)) | `Unknown _ | `Web -> None)) body) ))
                  pages bodies)
              (list_size (pure (List.length pages)) links))))

let notion =
  Test.make ~name:"a Notion import keeps every page id once and rewrites links to exported pages, whatever the file order" ~count:(Pbt.count 300)
    Gen.(pair notion_export int)
    (fun (generated, seed) ->
      let files = List.map fst generated in
      match (Work.Notion.import files, Work.Notion.import (shuffled seed files @ [ ("Data 0123456789abcdef0123456789abcdef.csv", "a,b") ])) with
      | Ok pages, Ok again ->
          let path id = List.find_map (fun (page : Work.Notion.page) -> if page.id = id then Some page.path else None) pages in
          let read (page : Work.Notion.page) = Work.Doc.of_markdown ~path:page.path page.markdown in
          pages = again
          && List.length (List.sort_uniq compare (List.map (fun (page : Work.Notion.page) -> page.path) pages)) = List.length pages
          && List.for_all (fun (page : Work.Notion.page) -> Option.map (fun (origin : Work.Event.origin) -> origin.key) (read page).origin = Some page.id) pages
          && List.for_all
               (fun (_, (id, links)) ->
                 let page = List.find (fun (page : Work.Notion.page) -> page.id = id) pages in
                 List.for_all
                   (fun (target, known) ->
                     let contains part = List.exists (fun line -> String.ends_with ~suffix:("](" ^ part ^ ")") line) (String.split_on_char '\n' page.markdown) in
                     Option.fold ~none:(contains target) ~some:(fun other -> Option.fold ~none:false ~some:contains (path other)) known)
                   links)
               generated
      | Error _, _ | _, Error _ -> false)

let () = Pbt.run [ converge; union_laws; registers; sheets; json; jira_ids; jira_kept; jira_links; notion ]
