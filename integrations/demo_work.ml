let strings values = `List (List.map (fun value -> `String value) values)

let clock () =
  let now = Unix.localtime (Unix.time ()) in
  Printf.sprintf "%02d:%02d" now.tm_hour now.tm_min

let matches arguments key value = Option.fold ~none:true ~some:(String.equal value) (Tool.text arguments key)
let chosen arguments key current = Option.value ~default:current (Tool.text arguments key)

let searched arguments key texts =
  let query = String.lowercase_ascii (Option.value ~default:"" (Tool.text arguments key))
  and text = String.lowercase_ascii (String.concat " " texts) in
  let n = String.length query in
  let rec at i = i + n <= String.length text && (String.sub text i n = query || at (i + 1)) in
  n = 0 || at 0

let linear () =
  let issues =
    ref
      [
        ("MOB-31", "Push notifications not arriving on iOS 18", "In Progress", "Misha", "Urgent", "Release 2.4", "KAI-108", "Since the move to iOS 18, APNs tokens don't register. Sentry S-860, 1290 events.");
        ("MOB-32", "Renew the APNs certificate", "Done", "Misha", "High", "Release 2.4", "KAI-108", "The old certificate expires December 1. Reissued, the key is in the vault.");
        ("MOB-34", "Onboarding screens in the app", "In Progress", "Misha", "High", "Release 2.4", "KAI-105", "Build from Lena's mockups in Figma \"Kaiten — Onboarding 2.4\", screens 1–4.");
        ("MOB-35", "Address step: block Next while the field is empty", "To Do", "Misha", "Urgent", "Release 2.4", "KAI-111", "Client-side guard against an empty address while Igor fixes checkout.ts:88.");
        ("MOB-36", "SBP button on the payment screen", "In Review", "Misha", "High", "Release 2.4", "KAI-104", "Hand off to the bank via deeplink and return to kaiten://pay/result.");
        ("MOB-37", "Geolocation for address auto-detection", "Backlog", "Lena", "Medium", "Release 2.5", "KAI-112", "Ask for location permission at the address step. Needs a denied-permission screen.");
        ("MOB-38", "Reorder from history", "Backlog", "Misha", "Low", "Release 2.5", "KAI-109", "Moved out of 2.4 as decided at standup.");
        ("MOB-39", "Smoke test of the 2.4 build in TestFlight", "To Do", "Oleg", "High", "Release 2.4", "KAI-113", "Run the Airtable checklist, especially the payment retry.");
      ]
  in
  let fields (id, title, state, assignee, priority, project, jira, _) =
    [
      ("id", `String id);
      ("title", `String title);
      ("state", `String state);
      ("assignee", `String assignee);
      ("priority", `String priority);
      ("project", `String project);
      ("jira", `String jira);
    ]
  in
  let found id = Option.to_result ~none:(Tool.unknown "issue" (`String id)) (List.find_opt (fun (i, _, _, _, _, _, _, _) -> i = id) !issues) in
  [
    {
      Tool.name = "list_issues";
      about = "Mobile team issues in Linear; filter by state and assignee.";
      access = Tool.Reads;
      fields = [ Tool.optional "state" `String "State, e.g. \"In Progress\""; Tool.optional "assignee" `String "Assignee, e.g. Misha" ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "issues",
                   `List
                     (List.filter_map
                        (fun ((_, _, state, assignee, _, _, _, _) as issue) ->
                          if matches arguments "state" state && matches arguments "assignee" assignee then Some (`Assoc (fields issue)) else None)
                        !issues) );
               ]));
    };
    {
      name = "get_issue";
      about = "One issue with its description.";
      access = Tool.Reads;
      fields = [ Tool.required "id" `String "Identifier, e.g. MOB-31" ];
      run =
        (fun arguments ->
          Result.map
            (fun ((_, _, _, _, _, _, _, description) as issue) -> `Assoc (fields issue @ [ ("description", `String description) ]))
            (Result.bind (Tool.given arguments "id") found));
    };
    {
      name = "update_issue";
      about = "Change an issue's state, assignee or priority.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "id" `String "Identifier";
          Tool.optional "state" `String "New status";
          Tool.optional "assignee" `String "New assignee";
          Tool.optional "priority" `String "Urgent, High, Medium, Low";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun (id, title, state, assignee, priority, project, jira, description) ->
              let updated =
                (id, title, chosen arguments "state" state, chosen arguments "assignee" assignee, chosen arguments "priority" priority, project, jira, description)
              in
              issues := List.map (fun ((other, _, _, _, _, _, _, _) as issue) -> if other = id then updated else issue) !issues;
              `Assoc (fields updated @ [ ("description", `String description) ]))
            (Result.bind (Tool.given arguments "id") found));
    };
  ]

let asana () =
  let projects = [ ("1201", "Launch 2.4"); ("1202", "Partners: SBP onboarding") ] in
  let tasks =
    ref
      [
        ("8801", "\"What's new in 2.4\" copy for the stores", "In Progress", "Anya", "2026-11-19", "1201", "SBP, new onboarding, iOS push fix (KAI-108).");
        ("8802", "Store screenshots of the new onboarding", "To Do", "Lena", "2026-11-19", "1201", "Take the final screens from Figma after the onboarding review.");
        ("8803", "\"Pay with SBP\" push campaign", "To Do", "Anya", "2026-11-21", "1201", "Only after the iOS push fix (KAI-108), otherwise half won't get it.");
        ("8804", "Promo code for the first SBP order", "Done", "Anya", "2026-11-17", "1201", "Code KAITEN-SBP, 200 ₽ off, until the end of the year.");
        ("8805", "Train support: double charges and refunds", "In Progress", "Oleg", "2026-11-20", "1201", "Script in Confluence, related bug KAI-113.");
        ("8806", "Email restaurants about the SBP launch", "In Progress", "Anya", "2026-11-20", "1202", "Recipients: pilot restaurants from HubSpot.");
        ("8807", "SBP addendum with Voskhod bank", "Done", "Igor", "2026-11-14", "1202", "Signed, production merchant ID received.");
        ("8808", "Onboard 5 pilot restaurants", "To Do", "Igor", "2026-11-25", "1202", "Vesla, Testo, Khinkali 108, Grill Bro, Bulka.");
      ]
  in
  let fields (gid, name, section, assignee, due, project, _) =
    [
      ("gid", `String gid);
      ("name", `String name);
      ("section", `String section);
      ("assignee", `String assignee);
      ("due_on", `String due);
      ("completed", `Bool (section = "Done"));
      ("project", `String (Option.value ~default:"" (List.assoc_opt project projects)));
    ]
  in
  let found gid = Option.to_result ~none:(Tool.unknown "task" (`String gid)) (List.find_opt (fun (g, _, _, _, _, _, _) -> g = gid) !tasks) in
  [
    {
      Tool.name = "asana_get_projects";
      about = "Projects in the Kaiten workspace.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "projects",
                   `List
                     (List.map
                        (fun (gid, name) ->
                          `Assoc
                            [
                              ("gid", `String gid);
                              ("name", `String name);
                              ("tasks", `Int (List.length (List.filter (fun (_, _, _, _, _, project, _) -> project = gid) !tasks)));
                            ])
                        projects) );
               ]));
    };
    {
      name = "asana_search_tasks";
      about = "Tasks; filter by project, assignee and section.";
      access = Tool.Reads;
      fields =
        [
          Tool.optional "project_gid" `String "Project id, e.g. 1201";
          Tool.optional "assignee" `String "Assignee";
          Tool.optional "section" `String "To Do, In Progress, Done";
        ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "tasks",
                   `List
                     (List.filter_map
                        (fun ((_, _, section, assignee, _, project, _) as task) ->
                          if matches arguments "project_gid" project && matches arguments "assignee" assignee && matches arguments "section" section then
                            Some (`Assoc (fields task))
                          else None)
                        !tasks) );
               ]));
    };
    {
      name = "asana_get_task";
      about = "One task with its notes.";
      access = Tool.Reads;
      fields = [ Tool.required "task_gid" `String "Task id, e.g. 8803" ];
      run =
        (fun arguments ->
          Result.map
            (fun ((_, _, _, _, _, _, notes) as task) -> `Assoc (fields task @ [ ("notes", `String notes) ]))
            (Result.bind (Tool.given arguments "task_gid") found));
    };
    {
      name = "asana_update_task";
      about = "Move a task to a section, change its assignee or due date.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "task_gid" `String "Task id";
          Tool.optional "section" `String "To Do, In Progress, Done";
          Tool.optional "assignee" `String "New assignee";
          Tool.optional "due_on" `String "Due date, YYYY-MM-DD";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun (gid, name, section, assignee, due, project, notes) ->
              let updated = (gid, name, chosen arguments "section" section, chosen arguments "assignee" assignee, chosen arguments "due_on" due, project, notes) in
              tasks := List.map (fun ((other, _, _, _, _, _, _) as task) -> if other = gid then updated else task) !tasks;
              `Assoc (fields updated @ [ ("notes", `String notes) ]))
            (Result.bind (Tool.given arguments "task_gid") found));
    };
  ]

let trello () =
  let lists = [ ("L1", "To Do"); ("L2", "In Progress"); ("L3", "Done") ] in
  let cards =
    ref
      [
        ("c1", "L1", "Freeze the release/2.4 branch (Thu 18:00)", "Igor", "2026-11-19", [ "Release" ]);
        ("c2", "L2", "2.4 regression on staging", "Oleg", "2026-11-19", [ "QA" ]);
        ("c3", "L1", "Fix KAI-111 before the freeze", "Igor", "2026-11-19", [ "Blocker" ]);
        ("c4", "L1", "iOS build to TestFlight", "Misha", "2026-11-20", [ "iOS" ]);
        ("c5", "L2", "Android build to internal testing", "Misha", "2026-11-20", [ "Android" ]);
        ("c6", "L2", "Release notes 2.4 in Confluence", "Anya", "2026-11-20", [ "Docs" ]);
        ("c7", "L1", "Release 2.4 go/no-go (17:30)", "Anya", "2026-11-18", [ "Release" ]);
        ("c8", "L3", "Staging monitoring (retro action item)", "Igor", "2026-11-14", [ "Process" ]);
        ("c9", "L3", "Onboarding mockups approved", "Lena", "2026-11-16", [ "Design" ]);
      ]
  in
  let card (id, list, name, member, due, labels) =
    `Assoc
      [
        ("id", `String id);
        ("name", `String name);
        ("list_id", `String list);
        ("members", strings [ member ]);
        ("due", `String due);
        ("labels", strings labels);
      ]
  in
  let list arguments =
    Result.bind (Tool.given arguments "listId") (fun id ->
        if List.mem_assoc id lists then Ok id else Error (Tool.unknown "list" (`String id)))
  in
  [
    {
      Tool.name = "get_lists";
      about = "Lists on the board \"Kaiten: release 2.4 checklist\".";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "lists",
                   `List
                     (List.map
                        (fun (id, name) ->
                          `Assoc
                            [
                              ("id", `String id);
                              ("name", `String name);
                              ("cards", `Int (List.length (List.filter (fun (_, l, _, _, _, _) -> l = id) !cards)));
                            ])
                        lists) );
               ]));
    };
    {
      name = "get_cards_by_list_id";
      about = "Cards in one list.";
      access = Tool.Reads;
      fields = [ Tool.required "listId" `String "List id, e.g. L1" ];
      run =
        (fun arguments ->
          Result.map
            (fun id -> `Assoc [ ("cards", `List (List.filter_map (fun ((_, l, _, _, _, _) as c) -> if l = id then Some (card c) else None) !cards)) ])
            (list arguments));
    };
    {
      name = "move_card";
      about = "Move a card to another list.";
      access = Tool.Changes;
      fields = [ Tool.required "cardId" `String "Card id, e.g. c3"; Tool.required "listId" `String "List id" ];
      run =
        (fun arguments ->
          Result.bind (list arguments) (fun target ->
              Result.bind (Tool.given arguments "cardId") (fun id ->
                  Option.to_result ~none:(Tool.unknown "card" (`String id))
                    (Option.map
                       (fun (c, _, name, member, due, labels) ->
                         let moved = (c, target, name, member, due, labels) in
                         cards := List.map (fun ((other, _, _, _, _, _) as x) -> if other = id then moved else x) !cards;
                         card moved)
                       (List.find_opt (fun (c, _, _, _, _, _) -> c = id) !cards)))));
    };
    {
      name = "add_card_to_list";
      about = "Add a new card to a list.";
      access = Tool.Changes;
      fields = [ Tool.required "listId" `String "List id"; Tool.required "name" `String "Name"; Tool.optional "member" `String "Member" ];
      run =
        (fun arguments ->
          Result.bind (list arguments) (fun target ->
              Result.map
                (fun name ->
                  let added = ("c" ^ string_of_int (List.length !cards + 1), target, name, chosen arguments "member" "You", "", []) in
                  cards := !cards @ [ added ];
                  card added)
                (Tool.given arguments "name")));
    };
  ]

let confluence () =
  let spaces = [ ("KAI", "Kaiten"); ("SUP", "Support") ] in
  let pages =
    ref
      [
        ("101", "KAI", "Release notes 2.4", "Anya", "2026-11-17", "SBP payments (KAI-104). New four-screen onboarding (KAI-105). Push notifications on iOS 18 arrive again (KAI-108). Fixed the cart crash on an empty address (KAI-111).");
        ("102", "KAI", "SBP: integration flow and refunds", "Igor", "2026-11-12", "Client → Voskhod bank via deeplink → webhook /payments/sbp/callback → kaiten://pay/result. Refunds go through the bank API within 3 days. Gateway 504 timeouts are retried (Sentry S-874).");
        ("103", "KAI", "Onboarding 2.4: requirements", "Lena", "2026-11-15", "Screens: Welcome → Address → Catalog → First order. 8 of 12 users drop off at the address step, so 2.5 gets auto-detection (KAI-112).");
        ("104", "KAI", "Release 2.4 test plan", "Oleg", "2026-11-17", "Regression on staging Thursday before the freeze. Blockers: KAI-111 (cart) and KAI-113 (double charge). Cases are in Airtable \"2.4 test cases\".");
        ("105", "KAI", "Postmortem: cart crash on an empty address", "Igor", "2026-11-18", "After the profile migration some users have address = null. checkout.ts:88 reads address.street without a check. 312 events in Sentry (S-881).");
        ("106", "SUP", "Support script: double charge", "Oleg", "2026-11-16", "Apologize, check the payment in the admin panel, refund the second charge. Bug KAI-113 is being fixed for 2.4.");
        ("107", "KAI", "iOS push: APNs checklist", "Misha", "2026-11-14", "New APNs certificate, token re-registration on launch, testing on iOS 18. Issue MOB-31 in Linear.");
      ]
  in
  let fields (id, space, title, author, updated, _) =
    [ ("id", `String id); ("space", `String space); ("title", `String title); ("author", `String author); ("updated", `String updated) ]
  in
  [
    {
      Tool.name = "getConfluenceSpaces";
      about = "Confluence spaces.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "spaces",
                   `List
                     (List.map
                        (fun (key, name) ->
                          `Assoc
                            [
                              ("key", `String key);
                              ("name", `String name);
                              ("pages", `Int (List.length (List.filter (fun (_, s, _, _, _, _) -> s = key) !pages)));
                            ])
                        spaces) );
               ]));
    };
    {
      name = "searchConfluenceUsingCql";
      about = "Pages whose title or text contains the query; an empty query returns all pages.";
      access = Tool.Reads;
      fields = [ Tool.optional "cql" `String "Text to search for, e.g. SBP" ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "results",
                   `List
                     (List.filter_map
                        (fun ((_, _, title, _, _, body) as page) -> if searched arguments "cql" [ title; body ] then Some (`Assoc (fields page)) else None)
                        !pages) );
               ]));
    };
    {
      name = "getConfluencePage";
      about = "A page with its text.";
      access = Tool.Reads;
      fields = [ Tool.required "pageId" `String "Page id, e.g. 101" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "pageId") (fun id ->
              Option.to_result ~none:(Tool.unknown "page" (`String id))
                (Option.map
                   (fun ((_, _, _, _, _, body) as page) -> `Assoc (fields page @ [ ("body", `String body) ]))
                   (List.find_opt (fun (i, _, _, _, _, _) -> i = id) !pages))));
    };
    {
      name = "createConfluencePage";
      about = "Create a page in a space.";
      access = Tool.Changes;
      fields = [ Tool.required "spaceKey" `String "KAI or SUP"; Tool.required "title" `String "Title"; Tool.required "body" `String "Text" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "spaceKey") (fun space ->
              Result.bind (Tool.given arguments "title") (fun title ->
                  Result.map
                    (fun body ->
                      let created = (string_of_int (101 + List.length !pages), space, title, "You", "2026-11-18", body) in
                      pages := !pages @ [ created ];
                      `Assoc (fields created @ [ ("body", `String body) ]))
                    (Tool.given arguments "body"))));
    };
  ]

let figma () =
  let files =
    [
      ( "fK7onb",
        "Kaiten — Onboarding 2.4",
        "2026-11-17T16:40",
        "Lena",
        [
          ("0:1", "Screens", [ "Welcome"; "Address"; "Address auto-detection"; "Catalog"; "First order" ]);
          ("0:2", "Components", [ "Buttons"; "Inputs"; "Icons" ]);
        ] );
      ("fP4pay", "Kaiten — Payments and SBP", "2026-11-12T11:05", "Lena", [ ("0:1", "Checkout", [ "Cart"; "Empty address error"; "Payment method"; "SBP: bank handoff"; "Success" ]) ]);
      ("fDS001", "Kaiten — Design system", "2026-11-03T09:30", "Lena", [ ("0:1", "Tokens", [ "Colors"; "Typography" ]); ("0:2", "Components", [ "Restaurant card"; "Cart" ]) ]);
    ]
  in
  let comments =
    ref
      [
        ("1", "fK7onb", "Anya", "Do we really need the address step before the catalog?", "Address", "2026-11-17T10:20", `Resolved);
        ("2", "fK7onb", "Lena", "Added an auto-detection variant, see KAI-112", "Address auto-detection", "2026-11-17T10:44", `Open);
        ("3", "fK7onb", "Misha", "The welcome animation is heavy for old Androids, can we use a lighter Lottie?", "Welcome", "2026-11-17T12:10", `Open);
        ("4", "fK7onb", "Oleg", "What do we show if location access is denied?", "Address auto-detection", "2026-11-17T15:02", `Open);
        ("5", "fP4pay", "Igor", "The bank sends us back to kaiten://pay/result, so we need a waiting screen", "SBP: bank handoff", "2026-11-11T14:30", `Open);
        ("6", "fP4pay", "Oleg", "No state for an empty address, which is where KAI-111 comes from", "Empty address error", "2026-11-12T09:15", `Resolved);
        ("7", "fP4pay", "Lena", "Drew the address error screen, Igor, take a look", "Empty address error", "2026-11-12T11:05", `Open);
      ]
  in
  let summary (key, name, modified, editor, _) =
    [ ("key", `String key); ("name", `String name); ("last_modified", `String modified); ("editor", `String editor) ]
  in
  let comment (id, _, author, message, frame, created, status) =
    `Assoc
      [
        ("id", `String id);
        ("author", `String author);
        ("message", `String message);
        ("frame", `String frame);
        ("created_at", `String created);
        ("resolved", `Bool (match status with `Resolved -> true | `Open -> false));
      ]
  in
  let file arguments =
    Result.bind (Tool.given arguments "file_key") (fun key ->
        Option.to_result ~none:(Tool.unknown "file" (`String key)) (List.find_opt (fun (k, _, _, _, _) -> k = key) files))
  in
  [
    {
      Tool.name = "get_project_files";
      about = "Files in the Kaiten project.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("files", `List (List.map (fun f -> `Assoc (summary f)) files)) ]));
    };
    {
      name = "get_file";
      about = "A file: its pages and frames.";
      access = Tool.Reads;
      fields = [ Tool.required "file_key" `String "File key, e.g. fK7onb" ];
      run =
        (fun arguments ->
          Result.map
            (fun ((_, _, _, _, pages) as f) ->
              `Assoc
                (summary f
                @ [
                    ( "pages",
                      `List (List.map (fun (id, name, frames) -> `Assoc [ ("id", `String id); ("name", `String name); ("frames", strings frames) ]) pages) );
                  ]))
            (file arguments));
    };
    {
      name = "get_comments";
      about = "Comments on a file.";
      access = Tool.Reads;
      fields = [ Tool.required "file_key" `String "File key" ];
      run =
        (fun arguments ->
          Result.map
            (fun (key, _, _, _, _) ->
              `Assoc [ ("comments", `List (List.filter_map (fun ((_, k, _, _, _, _, _) as c) -> if k = key then Some (comment c) else None) !comments)) ])
            (file arguments));
    };
    {
      name = "post_comment";
      about = "Leave a comment on a file.";
      access = Tool.Changes;
      fields = [ Tool.required "file_key" `String "File key"; Tool.required "message" `String "Text"; Tool.optional "frame" `String "Frame" ];
      run =
        (fun arguments ->
          Result.bind (file arguments) (fun (key, _, _, _, _) ->
              Result.map
                (fun message ->
                  let posted = (string_of_int (List.length !comments + 1), key, "You", message, chosen arguments "frame" "", "2026-11-18T" ^ clock (), `Open) in
                  comments := !comments @ [ posted ];
                  comment posted)
                (Tool.given arguments "message")));
    };
  ]

let gdrive () =
  let files =
    [
      ("d1", "Kaiten — onboarding metrics (November)", "application/vnd.google-apps.spreadsheet", "Anya", "2026-11-17T18:20", "Step,Users,Conversion\nWelcome,12400,100%\nAddress,9100,73%\nCatalog,7300,59%\nFirst order,3900,31%");
      ("d2", "Release 2.4 rollout plan", "application/vnd.google-apps.document", "Anya", "2026-11-17T12:00", "Thu 18:00: freeze. Fri 10:00: 10% Android, 12:00: 50%, 16:00: 100% if Sentry shows no new errors. iOS after App Store review.");
      ("d3", "SBP: Voskhod bank fees", "application/vnd.google-apps.spreadsheet", "Igor", "2026-11-10T15:45", "Type,Fee\nPayment,0.4%\nRefund,0 ₽\nPer-transaction limit,1 000 000 ₽");
      ("d4", "Research: why users drop off at the address step", "application/vnd.google-apps.document", "Lena", "2026-11-14T11:30", "12 interviews. 8 people quit at the address: it takes long to type and they mix up the entrance. Recommendation: auto-detect from geolocation (KAI-112).");
      ("d5", "KAI-111: cart crash logs", "text/plain", "Oleg", "2026-11-18T09:10", "TypeError: Cannot read properties of undefined (reading 'street')\n  at checkout.ts:88\nuser_id=48211 address=null after the profile migration");
      ("d6", "Sprint 13 retro: summary", "application/vnd.google-apps.document", "Anya", "2026-11-14T17:00", "Went well: shipped the catalog fast. Slowed us down: staging went down 3 times, SBP requirements kept changing. Action items: staging monitoring, freeze one day before release.");
      ("d7", "Kaiten — 2.5 roadmap", "application/vnd.google-apps.document", "Anya", "2026-11-16T10:00", "Address auto-detection (KAI-112), one-tap reorder (KAI-109), onboarding funnel analytics (KAI-107).");
    ]
  in
  [
    {
      Tool.name = "gdrive_search";
      about = "Google Drive files whose name or text contains the query.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Text to search for" ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "files",
                   `List
                     (List.filter_map
                        (fun (id, name, mime, owner, modified, content) ->
                          if searched arguments "query" [ name; content ] then
                            Some
                              (`Assoc
                                 [
                                   ("id", `String id);
                                   ("name", `String name);
                                   ("mime_type", `String mime);
                                   ("owner", `String owner);
                                   ("modified_time", `String modified);
                                 ])
                          else None)
                        files) );
               ]));
    };
    {
      name = "gdrive_read_file";
      about = "File contents as text (spreadsheets as CSV).";
      access = Tool.Reads;
      fields = [ Tool.required "file_id" `String "File id, e.g. d1" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "file_id") (fun id ->
              Option.to_result ~none:(Tool.unknown "file" (`String id))
                (Option.map
                   (fun (id, name, mime, _, _, content) ->
                     `Assoc [ ("id", `String id); ("name", `String name); ("mime_type", `String mime); ("content", `String content) ])
                   (List.find_opt (fun (i, _, _, _, _, _) -> i = id) files))));
    };
  ]

let gmail () =
  let emails =
    ref
      [
        ("m1", "App Store Connect <no-reply@apple.com>", "you@kaiten.example", "Kaiten 2.4 (1187): Waiting for Review", "2026-11-18 08:02", "Build 2.4 (1187) was submitted for review. Review usually takes up to 48 hours.", [ "INBOX"; "UNREAD" ]);
        ("m2", "Voskhod Bank <sbp@voskhod-bank.example>", "you@kaiten.example", "SBP: production merchant ID issued", "2026-11-14 16:30", "The addendum is signed. Production merchant ID: MRC-KAI-0042. The test environment will be switched off on December 1.", [ "INBOX" ]);
        ("m3", "Sentry <noreply@sentry.io>", "you@kaiten.example", "kaiten: 3 new errors this week", "2026-11-18 07:00", "TypeError in checkout.ts:88: 312 events; PaymentTimeout SBP 504: 48; Push token is not registered: 1290.", [ "INBOX"; "UNREAD" ]);
        ("m4", "Anya <anya@kaiten.example>", "team@kaiten.example", "2.4 rollout plan", "2026-11-17 12:05", "Team, the plan is in Google Drive, \"Release 2.4 rollout plan\". Go/no-go today at 17:30, we decide on KAI-111 and KAI-113.", [ "INBOX" ]);
        ("m5", "Artyom Li <owner@vesla-sushi.example>", "you@kaiten.example", "When will SBP payments be available?", "2026-11-17 19:40", "Our guests ask about SBP. We're ready to join the pilot and have reviewed the contract.", [ "INBOX"; "UNREAD" ]);
        ("m6", "Figma <comments@figma.com>", "you@kaiten.example", "Oleg commented on \"Kaiten — Onboarding 2.4\"", "2026-11-17 15:02", "\"What do we show if location access is denied?\" on the frame \"Address auto-detection\".", [ "INBOX" ]);
        ("m7", "Oleg <oleg@kaiten.example>", "team@kaiten.example", "2.4 regression: two blockers", "2026-11-18 09:30", "Failed cases: cart with an empty address (KAI-111) and payment retry (KAI-113). Everything else is green.", [ "INBOX"; "UNREAD" ]);
        ("m8", "Zoom <no-reply@zoom.us>", "you@kaiten.example", "\"Onboarding review\" recording is ready", "2026-11-17 13:10", "The meeting recording and transcript are available in the Zoom cloud.", [ "INBOX" ]);
      ]
  in
  let header (id, from, _, subject, date, body, labels) =
    [ ("id", `String id); ("from", `String from); ("subject", `String subject); ("date", `String date); ("snippet", `String body); ("labels", strings labels) ]
  in
  let full ((_, _, to_, _, _, body, _) as email) = `Assoc (header email @ [ ("to", `String to_); ("body", `String body) ]) in
  [
    {
      Tool.name = "search_emails";
      about = "Emails whose sender, subject or text contains the query; newest first.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Text to search for"; Tool.optional "maxResults" `Integer "How many emails" ];
      run =
        (fun arguments ->
          let found =
            List.filter (fun (_, from, _, subject, _, body, _) -> searched arguments "query" [ from; subject; body ]) !emails
            |> List.sort (fun (_, _, _, _, a, _, _) (_, _, _, _, b, _, _) -> compare b a)
          in
          let limit = Tool.number arguments "maxResults" ~default:20 in
          Ok (`Assoc [ ("messages", `List (List.filteri (fun i _ -> i < limit) found |> List.map (fun e -> `Assoc (header e)))) ]));
    };
    {
      name = "read_email";
      about = "A whole email.";
      access = Tool.Reads;
      fields = [ Tool.required "messageId" `String "Email id, e.g. m7" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "messageId") (fun id ->
              Option.to_result ~none:(Tool.unknown "email" (`String id)) (Option.map full (List.find_opt (fun (i, _, _, _, _, _, _) -> i = id) !emails))));
    };
    {
      name = "send_email";
      about = "Send an email.";
      access = Tool.Changes;
      fields = [ Tool.required "to" `String "Address"; Tool.required "subject" `String "Subject"; Tool.required "body" `String "Text" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "to") (fun to_ ->
              Result.bind (Tool.given arguments "subject") (fun subject ->
                  Result.map
                    (fun body ->
                      let sent = ("m" ^ string_of_int (List.length !emails + 1), "you@kaiten.example", to_, subject, "2026-11-18 " ^ clock (), body, [ "SENT" ]) in
                      emails := !emails @ [ sent ];
                      full sent)
                    (Tool.given arguments "body"))));
    };
  ]

let zoom () =
  let meetings =
    ref
      [
        (85310021, "Kaiten standup", "2026-11-18T10:00", 15, "Anya", "Who is doing what, release 2.4 blockers.");
        (85310022, "2.5 grooming", "2026-11-18T15:00", 30, "Anya", "Address auto-detection (KAI-112), reorder (KAI-109).");
        (85310023, "Release 2.4 go/no-go", "2026-11-18T17:30", 30, "Anya", "Status of KAI-111 and KAI-113, App Store review, rollout plan.");
        (85310024, "SBP call with Voskhod bank", "2026-11-19T11:00", 45, "Igor", "Gateway 504 timeouts, refunds, going to production.");
        (85310025, "Onboarding demo for partner restaurants", "2026-11-20T14:00", 60, "Lena", "Show the new onboarding and SBP payments to the pilot restaurants.");
      ]
  in
  let recordings =
    [
      (85310011, "Onboarding review", "2026-11-17T12:00", 52, "The address step stays before the catalog. Auto-detection goes into 2.5 (KAI-112). Lena will draw the location-denied screen.");
      (85310012, "Kaiten standup", "2026-11-17T10:00", 14, "Reorder (KAI-109) moves to 2.5. Igor takes KAI-111 first thing.");
      (85310009, "Sprint 13 retro", "2026-11-14T16:00", 58, "Staging went down 3 times, Igor will set up monitoring. Freeze one day before release.");
    ]
  in
  let fields (id, topic, start, duration, host, _) =
    [
      ("id", `Int id);
      ("topic", `String topic);
      ("start_time", `String start);
      ("duration", `Int duration);
      ("host", `String host);
      ("join_url", `String ("https://zoom.us/j/" ^ string_of_int id));
    ]
  in
  [
    {
      Tool.name = "list_meetings";
      about = "Upcoming meetings.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("meetings", `List (List.map (fun m -> `Assoc (fields m)) !meetings)) ]));
    };
    {
      name = "get_meeting";
      about = "A meeting with its agenda.";
      access = Tool.Reads;
      fields = [ Tool.required "meetingId" `Integer "Meeting id, e.g. 85310023" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given_number arguments "meetingId") (fun id ->
              Option.to_result ~none:(Tool.unknown "meeting" (`Int id))
                (Option.map
                   (fun ((_, _, _, _, _, agenda) as m) -> `Assoc (fields m @ [ ("agenda", `String agenda) ]))
                   (List.find_opt (fun (i, _, _, _, _, _) -> i = id) !meetings))));
    };
    {
      name = "create_meeting";
      about = "Schedule a meeting.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "topic" `String "Subject";
          Tool.required "start_time" `String "Start, e.g. 2026-11-19T12:00";
          Tool.optional "duration" `Integer "Minutes, 30 by default";
          Tool.optional "agenda" `String "Agenda";
        ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "topic") (fun topic ->
              Result.map
                (fun start ->
                  let agenda = chosen arguments "agenda" "" in
                  let created = (85310026 + List.length !meetings, topic, start, Tool.number arguments "duration" ~default:30, "You", agenda) in
                  meetings := !meetings @ [ created ];
                  `Assoc (fields created @ [ ("agenda", `String agenda) ]))
                (Tool.given arguments "start_time")));
    };
    {
      name = "list_recordings";
      about = "Cloud recordings of past meetings with a short summary.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "recordings",
                   `List
                     (List.map
                        (fun (id, topic, start, duration, summary) ->
                          `Assoc
                            [ ("id", `Int id); ("topic", `String topic); ("start_time", `String start); ("duration", `Int duration); ("summary", `String summary) ])
                        recordings) );
               ]));
    };
  ]

let discord () =
  let channels = [ ("1001", "announcements", "App news"); ("1002", "bugs", "Found a bug? Post here"); ("1003", "ideas", "What Kaiten is missing") ] in
  let messages =
    Hashtbl.of_seq
      (List.to_seq
         [
           ( "1001",
             [
               ("m11", "Anya (Kaiten)", "2.4 ships on Friday: SBP payments and a new onboarding 🎉", "2026-11-17T12:00");
               ("m12", "Anya (Kaiten)", "Promo code KAITEN-SBP: 200 ₽ off your first SBP order", "2026-11-17T12:05");
             ] );
           ( "1002",
             [
               ("m21", "kira_m", "After the beta update the cart crashes if the address is empty 😩", "2026-11-18T09:41");
               ("m22", "dimon_ios", "On iOS 18 order status push notifications don't arrive at all", "2026-11-18T09:55");
               ("m23", "Oleg (Kaiten)", "Thanks! Both bugs are known: KAI-111 and KAI-108, fixing them for 2.4", "2026-11-18T10:10");
               ("m24", "petr_r", "I was charged twice when I retried the payment, will I get the money back?", "2026-11-18T10:32");
               ("m25", "Oleg (Kaiten)", "You will, message support in the app and we'll issue a refund", "2026-11-18T10:40");
             ] );
           ( "1003",
             [
               ("m31", "kira_m", "Detect the address from geolocation, I'm tired of typing it every time", "2026-11-16T20:14");
               ("m32", "vasya_k", "One-tap reorder! I order the same thing every Friday", "2026-11-16T21:02");
               ("m33", "Lena (Kaiten)", "Address auto-detection is already planned for 2.5 👀", "2026-11-17T10:00");
             ] );
         ])
  in
  let message (id, author, content, timestamp) =
    `Assoc [ ("id", `String id); ("author", `String author); ("content", `String content); ("timestamp", `String timestamp) ]
  in
  let channel arguments =
    Result.bind (Tool.given arguments "channelId") (fun id -> if Hashtbl.mem messages id then Ok id else Error (Tool.unknown "channel" (`String id)))
  in
  [
    {
      Tool.name = "get_server_info";
      about = "The Kaiten beta testers server and its channels.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ("name", `String "Kaiten beta testers");
                 ("member_count", `Int 1342);
                 ( "channels",
                   `List (List.map (fun (id, name, topic) -> `Assoc [ ("id", `String id); ("name", `String name); ("topic", `String topic) ]) channels) );
               ]));
    };
    {
      name = "read_messages";
      about = "Latest channel messages, oldest first.";
      access = Tool.Reads;
      fields = [ Tool.required "channelId" `String "Channel id, e.g. 1002"; Tool.optional "limit" `Integer "How many messages" ];
      run =
        (fun arguments ->
          Result.map
            (fun id ->
              let all = Hashtbl.find messages id in
              let skip = max 0 (List.length all - Tool.number arguments "limit" ~default:50) in
              `Assoc [ ("messages", `List (List.map message (List.filteri (fun i _ -> i >= skip) all))) ])
            (channel arguments));
    };
    {
      name = "send_message";
      about = "Post a message to a channel.";
      access = Tool.Changes;
      fields = [ Tool.required "channelId" `String "Channel id"; Tool.required "message" `String "Text" ];
      run =
        (fun arguments ->
          Result.bind (channel arguments) (fun id ->
              Result.map
                (fun text ->
                  let all = Hashtbl.find messages id in
                  let sent = (id ^ "-" ^ string_of_int (List.length all + 1), "You", text, "2026-11-18T" ^ clock ()) in
                  Hashtbl.replace messages id (all @ [ sent ]);
                  message sent)
                (Tool.given arguments "message")));
    };
  ]

let telegram () =
  let chats = [ (-1001, "Kaiten couriers", "group", 14); (-1002, "Kaiten: release 2.4", "group", 3); (5001, "Lena", "private", 1) ] in
  let messages =
    Hashtbl.of_seq
      (List.to_seq
         [
           ( -1001,
             [
               (1, "Dispatcher Sveta", "Folks, we expect a peak from 18 to 21 today, the SBP promo starts on Friday", "09:00");
               (2, "Azamat (courier)", "Another order with no address, the customer isn't picking up. #48211", "09:12");
               (3, "Dispatcher Sveta", "It's an app bug, the developers know. We cancel the order with no penalty", "09:15");
               (4, "Denis (courier)", "Third time today the address has no entrance number", "11:40");
               (5, "Dispatcher Sveta", "Passed it to Lena: the address step will get an entrance field and auto-detection", "11:52");
             ] );
           ( -1002,
             [
               (1, "Igor", "Reproduced KAI-111: address = null after the profile migration, fix by tonight", "10:20");
               (2, "Misha", "TestFlight build 1187 is uploaded, push on iOS 18 works on my two devices", "11:05");
               (3, "Oleg", "KAI-113 still reproduces on payment retry, we don't ship without it", "12:30");
               (4, "Anya", "Ok, we decide on KAI-113 at the 17:30 go/no-go", "12:34");
             ] );
           (5001, [ (1, "Lena", "Updated the empty address error screen in Figma, take a look before the freeze", "11:05"); (2, "Lena", "And the location-denied screen for KAI-112", "11:07") ]);
         ])
  in
  let message (id, from, text, date) = `Assoc [ ("id", `Int id); ("from", `String from); ("text", `String text); ("date", `String date) ] in
  let chat arguments =
    Result.bind (Tool.given_number arguments "chat_id") (fun id ->
        if Hashtbl.mem messages id then Ok id else Error (Tool.unknown "chat" (`Int id)))
  in
  [
    {
      Tool.name = "get_chats";
      about = "The account's chats.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "chats",
                   `List
                     (List.map
                        (fun (id, title, kind, unread) -> `Assoc [ ("id", `Int id); ("title", `String title); ("type", `String kind); ("unread", `Int unread) ])
                        chats) );
               ]));
    };
    {
      name = "get_messages";
      about = "Latest chat messages, oldest first.";
      access = Tool.Reads;
      fields = [ Tool.required "chat_id" `Integer "Chat id, e.g. -1001"; Tool.optional "limit" `Integer "How many messages" ];
      run =
        (fun arguments ->
          Result.map
            (fun id ->
              let all = Hashtbl.find messages id in
              let skip = max 0 (List.length all - Tool.number arguments "limit" ~default:50) in
              `Assoc [ ("messages", `List (List.map message (List.filteri (fun i _ -> i >= skip) all))) ])
            (chat arguments));
    };
    {
      name = "send_message";
      about = "Send a message to a chat.";
      access = Tool.Changes;
      fields = [ Tool.required "chat_id" `Integer "Chat id"; Tool.required "message" `String "Text" ];
      run =
        (fun arguments ->
          Result.bind (chat arguments) (fun id ->
              Result.map
                (fun text ->
                  let all = Hashtbl.find messages id in
                  let sent = (List.length all + 1, "You", text, clock ()) in
                  Hashtbl.replace messages id (all @ [ sent ]);
                  message sent)
                (Tool.given arguments "message")));
    };
  ]

let hubspot () =
  let companies =
    [
      ("501", "Vesla Sushi", "Moscow", "Artyom Li", "Customer");
      ("502", "Testo Pizzeria", "Kazan", "Maria Guseva", "Customer");
      ("503", "Grill Bro Burgers", "Moscow", "Ruslan Akhmetov", "Customer");
      ("504", "Khinkali 108", "Saint Petersburg", "Nino Gelashvili", "Lead");
      ("505", "Lapsha-Lapsha Wok", "Novosibirsk", "Den Pak", "Customer");
      ("506", "Bulka Bakery", "Moscow", "Olga Belova", "Opportunity");
    ]
  in
  let deals =
    ref
      [
        ("901", "Vesla: SBP pilot", "Contract sent", 120000, "501", "Anya", "2026-11-25");
        ("902", "Testo: SBP pilot", "Negotiation", 80000, "502", "Anya", "2026-11-28");
        ("903", "Grill Bro: SBP pilot", "Closed won", 95000, "503", "Igor", "2026-11-14");
        ("904", "Khinkali 108: joining Kaiten", "Qualification", 150000, "504", "Anya", "2026-12-05");
        ("905", "Lapsha-Lapsha: contract renewal", "Contract sent", 60000, "505", "Anya", "2026-11-30");
        ("906", "Bulka: new onboarding promo", "Negotiation", 40000, "506", "Lena", "2026-12-01");
        ("907", "Testo: delivery to new districts", "Closed lost", 70000, "502", "Anya", "2026-11-10");
      ]
  in
  let company id = Option.fold ~none:"" ~some:(fun (_, name, _, _, _) -> name) (List.find_opt (fun (i, _, _, _, _) -> i = id) companies) in
  let deal (id, name, stage, amount, owner_company, owner, close) =
    `Assoc
      [
        ("id", `String id);
        ("name", `String name);
        ("stage", `String stage);
        ("amount", `Int amount);
        ("company", `String (company owner_company));
        ("owner", `String owner);
        ("close_date", `String close);
      ]
  in
  [
    {
      Tool.name = "search_companies";
      about = "Partner restaurants in the CRM.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Part of a name or city" ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "companies",
                   `List
                     (List.filter_map
                        (fun (id, name, city, contact, stage) ->
                          if searched arguments "query" [ name; city ] then
                            Some
                              (`Assoc
                                 [
                                   ("id", `String id);
                                   ("name", `String name);
                                   ("city", `String city);
                                   ("contact", `String contact);
                                   ("lifecycle_stage", `String stage);
                                   ("deals", `Int (List.length (List.filter (fun (_, _, _, _, c, _, _) -> c = id) !deals)));
                                 ])
                          else None)
                        companies) );
               ]));
    };
    {
      name = "search_deals";
      about = "Deals; filter by stage.";
      access = Tool.Reads;
      fields = [ Tool.optional "stage" `String "For example \"Negotiation\"" ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [ ("deals", `List (List.filter_map (fun ((_, _, stage, _, _, _, _) as d) -> if matches arguments "stage" stage then Some (deal d) else None) !deals)) ]));
    };
    {
      name = "update_deal";
      about = "Move a deal to another stage or change its owner.";
      access = Tool.Changes;
      fields = [ Tool.required "dealId" `String "Deal id, e.g. 901"; Tool.optional "stage" `String "New stage"; Tool.optional "owner" `String "Owner" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "dealId") (fun id ->
              Option.to_result ~none:(Tool.unknown "deal" (`String id))
                (Option.map
                   (fun (i, name, stage, amount, owner_company, owner, close) ->
                     let updated = (i, name, chosen arguments "stage" stage, amount, owner_company, chosen arguments "owner" owner, close) in
                     deals := List.map (fun ((other, _, _, _, _, _, _) as d) -> if other = id then updated else d) !deals;
                     deal updated)
                   (List.find_opt (fun (i, _, _, _, _, _, _) -> i = id) !deals))));
    };
  ]

let zendesk () =
  let tickets =
    ref
      [
        (4101, "App crashes in the cart", "Open", "Urgent", "Kira Morozova", "Oleg", "2026-11-18T09:44", "KAI-111", "I add food to the cart, tap Checkout and the app closes. The address in my profile is empty for some reason.");
        (4102, "Order notifications don't arrive", "Open", "High", "Dmitry Kim", "Misha", "2026-11-18T09:58", "KAI-108", "iPhone 15, iOS 18.1. Notifications are on, but nothing arrives about the order status.");
        (4103, "Charged twice", "Pending", "Urgent", "Pyotr Romanov", "Igor", "2026-11-18T10:35", "KAI-113", "The payment failed the first time, I tapped again and was charged 1 340 ₽ twice.");
        (4104, "Can I pay with SBP?", "Solved", "Low", "Alina Safina", "Anya", "2026-11-16T14:20", "KAI-104", "I want to pay with SBP, paying by card is inconvenient.");
        (4105, "I have to enter my address every time", "New", "Normal", "Olga Belova", "Lena", "2026-11-17T19:05", "KAI-112", "Why can't you detect the address from geolocation? Couriers mix up the entrance.");
        (4106, "Promo code KAITEN-SBP doesn't apply", "Open", "Normal", "Maxim Orlov", "Oleg", "2026-11-18T08:30", "", "I enter the promo code and it says \"invalid\". I pay by card.");
        (4107, "Can't get through onboarding, Next is greyed out", "New", "High", "Sergey Volkov", "Lena", "2026-11-18T07:50", "KAI-105", "Beta version. On the second screen the Next button is disabled unless you allow location access.");
        (4108, "The courier couldn't find the address", "Solved", "Normal", "Irina Kotova", "Oleg", "2026-11-15T21:10", "", "The order arrived an hour late, the courier couldn't find the entrance.");
      ]
  in
  let comments =
    Hashtbl.of_seq
      (List.to_seq
         [
           (4101, [ ("Oleg", "Thanks, we reproduced it. The fix ships in version 2.4 on Friday.") ]);
           (4103, [ ("Igor", "We'll refund the second charge within 3 days."); ("Pyotr Romanov", "Waiting, thanks.") ]);
           (4104, [ ("Anya", "SBP payments arrive on Friday in version 2.4!") ]);
           (4106, [ ("Oleg", "The promo code only works when paying with SBP, please check your payment method.") ]);
         ])
  in
  let fields (id, subject, status, priority, requester, assignee, created, jira, _) =
    [
      ("id", `Int id);
      ("subject", `String subject);
      ("status", `String status);
      ("priority", `String priority);
      ("requester", `String requester);
      ("assignee", `String assignee);
      ("created_at", `String created);
      ("jira", `String jira);
    ]
  in
  let full ((id, _, _, _, _, _, _, _, description) as ticket) =
    `Assoc
      (fields ticket
      @ [
          ("description", `String description);
          ( "comments",
            `List
              (List.map
                 (fun (author, body) -> `Assoc [ ("author", `String author); ("body", `String body) ])
                 (Option.value ~default:[] (Hashtbl.find_opt comments id))) );
        ])
  in
  let found arguments =
    Result.bind (Tool.given_number arguments "ticket_id") (fun id ->
        Option.to_result ~none:(Tool.unknown "ticket" (`Int id)) (List.find_opt (fun (i, _, _, _, _, _, _, _, _) -> i = id) !tickets))
  in
  [
    {
      Tool.name = "get_tickets";
      about = "Support tickets; filter by status.";
      access = Tool.Reads;
      fields = [ Tool.optional "status" `String "New, Open, Pending, Solved" ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "tickets",
                   `List
                     (List.filter_map
                        (fun ((_, _, status, _, _, _, _, _, _) as t) -> if matches arguments "status" status then Some (`Assoc (fields t)) else None)
                        !tickets) );
               ]));
    };
    {
      name = "get_ticket";
      about = "A ticket with its description and comments.";
      access = Tool.Reads;
      fields = [ Tool.required "ticket_id" `Integer "Ticket number, e.g. 4101" ];
      run = (fun arguments -> Result.map full (found arguments));
    };
    {
      name = "update_ticket";
      about = "Change a ticket's status, priority or assignee.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "ticket_id" `Integer "Ticket number";
          Tool.optional "status" `String "New status";
          Tool.optional "priority" `String "Urgent, High, Normal, Low";
          Tool.optional "assignee" `String "Assignee";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun (id, subject, status, priority, requester, assignee, created, jira, description) ->
              let updated =
                ( id,
                  subject,
                  chosen arguments "status" status,
                  chosen arguments "priority" priority,
                  requester,
                  chosen arguments "assignee" assignee,
                  created,
                  jira,
                  description )
              in
              tickets := List.map (fun ((other, _, _, _, _, _, _, _, _) as t) -> if other = id then updated else t) !tickets;
              full updated)
            (found arguments));
    };
    {
      name = "create_ticket_comment";
      about = "Reply on a ticket.";
      access = Tool.Changes;
      fields = [ Tool.required "ticket_id" `Integer "Ticket number"; Tool.required "comment" `String "Reply text" ];
      run =
        (fun arguments ->
          Result.bind (found arguments) (fun ((id, _, _, _, _, _, _, _, _) as ticket) ->
              Result.map
                (fun body ->
                  Hashtbl.replace comments id (Option.value ~default:[] (Hashtbl.find_opt comments id) @ [ ("You", body) ]);
                  full ticket)
                (Tool.given arguments "comment")));
    };
  ]

let intercom () =
  let contacts =
    [
      ("u1", "Kira Morozova", "kira.m@mail.example", "Moscow", 23);
      ("u2", "Dmitry Kim", "dkim@post.example", "Moscow", 41);
      ("u3", "Pyotr Romanov", "p.romanov@inbox.example", "Kazan", 7);
      ("u4", "Alina Safina", "alina.s@mail.example", "Kazan", 12);
      ("u5", "Olga Belova", "belova.o@post.example", "Saint Petersburg", 58);
      ("u6", "Sergey Volkov", "volkov.s@inbox.example", "Novosibirsk", 0);
    ]
  in
  let conversations =
    ref
      [
        ("215", "u1", "Cart crashes", "open", "2026-11-18T09:50", [ ("Kira Morozova", "The cart closes at checkout", "09:41"); ("Oleg", "It's a known bug, KAI-111, we'll fix it on Friday", "09:50") ]);
        ("216", "u3", "Double charge", "open", "2026-11-18T10:40", [ ("Pyotr Romanov", "Charged 1 340 ₽ twice", "10:32"); ("Igor", "We'll refund the second charge within 3 days", "10:40") ]);
        ("217", "u2", "Push notifications don't arrive", "snoozed", "2026-11-18T10:05", [ ("Dmitry Kim", "No order status notifications on iPhone", "09:58"); ("Misha", "The fix is in 2.4, we'll follow up after the release", "10:05") ]);
        ("218", "u4", "How do I pay with SBP?", "closed", "2026-11-16T14:30", [ ("Alina Safina", "Where's the SBP button?", "14:20"); ("Anya", "It arrives in version 2.4 on Friday", "14:30") ]);
        ("219", "u5", "Address from scratch every time", "open", "2026-11-17T19:05", [ ("Olga Belova", "Why can't you remember my address or detect it from geolocation?", "19:05") ]);
        ("220", "u6", "Onboarding: Next doesn't respond", "open", "2026-11-18T07:55", [ ("Sergey Volkov", "Stuck on the second screen, the button is grey", "07:50"); ("Lena", "Skip location access and enter the address manually", "07:55") ]);
      ]
  in
  let name id = Option.fold ~none:"" ~some:(fun (_, name, _, _, _) -> name) (List.find_opt (fun (i, _, _, _, _) -> i = id) contacts) in
  let header (id, contact, title, state, updated, _) =
    [ ("id", `String id); ("contact", `String (name contact)); ("title", `String title); ("state", `String state); ("updated_at", `String updated) ]
  in
  let full ((_, _, _, _, _, parts) as conversation) =
    `Assoc
      (header conversation
      @ [
          ( "parts",
            `List (List.map (fun (author, body, time) -> `Assoc [ ("author", `String author); ("body", `String body); ("created_at", `String time) ]) parts) );
        ])
  in
  let found arguments =
    Result.bind (Tool.given arguments "id") (fun id ->
        Option.to_result ~none:(Tool.unknown "conversation" (`String id)) (List.find_opt (fun (i, _, _, _, _, _) -> i = id) !conversations))
  in
  [
    {
      Tool.name = "search_conversations";
      about = "In-app chat conversations; filter by state.";
      access = Tool.Reads;
      fields = [ Tool.optional "state" `String "open, snoozed or closed" ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "conversations",
                   `List
                     (List.filter_map
                        (fun ((_, _, _, state, _, parts) as c) ->
                          if matches arguments "state" state then
                            Some
                              (`Assoc
                                 (header c @ [ ("last_message", `String (List.fold_left (fun _ (_, body, _) -> body) "" parts)) ]))
                          else None)
                        !conversations) );
               ]));
    };
    {
      name = "get_conversation";
      about = "A conversation with all its messages.";
      access = Tool.Reads;
      fields = [ Tool.required "id" `String "Conversation id, e.g. 215" ];
      run = (fun arguments -> Result.map full (found arguments));
    };
    {
      name = "search_contacts";
      about = "App users.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Part of a name, email or city" ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "contacts",
                   `List
                     (List.filter_map
                        (fun (id, name, email, city, orders) ->
                          if searched arguments "query" [ name; email; city ] then
                            Some (`Assoc [ ("id", `String id); ("name", `String name); ("email", `String email); ("city", `String city); ("orders", `Int orders) ])
                          else None)
                        contacts) );
               ]));
    };
    {
      name = "reply_to_conversation";
      about = "Reply in a conversation.";
      access = Tool.Changes;
      fields = [ Tool.required "id" `String "Conversation id"; Tool.required "body" `String "Reply text" ];
      run =
        (fun arguments ->
          Result.bind (found arguments) (fun (id, contact, title, state, _, parts) ->
              Result.map
                (fun body ->
                  let time = clock () in
                  let replied = (id, contact, title, state, "2026-11-18T" ^ time, parts @ [ ("You", body, time) ]) in
                  conversations := List.map (fun ((other, _, _, _, _, _) as c) -> if other = id then replied else c) !conversations;
                  full replied)
                (Tool.given arguments "body")));
    };
  ]

let airtable () =
  let tables =
    [
      ("tblTests", "2.4 test cases", [ "Case"; "Issue"; "Platform"; "Status"; "Tester" ]);
      ("tblPilots", "SBP pilot restaurants", [ "Restaurant"; "City"; "Status"; "Owner"; "Launch" ]);
    ]
  in
  let records =
    ref
      (List.map
         (fun (table, id, values) ->
           (table, id, "2026-11-16", List.combine (Option.fold ~none:[] ~some:(fun (_, _, names) -> names) (List.find_opt (fun (t, _, _) -> t = table) tables)) values))
         [
           ("tblTests", "rec01", [ "SBP payment: happy path"; "KAI-104"; "iOS and Android"; "Passed"; "Oleg" ]);
           ("tblTests", "rec02", [ "SBP: refund"; "KAI-104"; "Android"; "Passed"; "Oleg" ]);
           ("tblTests", "rec03", [ "Payment retry doesn't charge twice"; "KAI-113"; "iOS and Android"; "Failed"; "Oleg" ]);
           ("tblTests", "rec04", [ "Cart with an empty address"; "KAI-111"; "iOS and Android"; "Failed"; "Oleg" ]);
           ("tblTests", "rec05", [ "Order status push on iOS 18"; "KAI-108"; "iOS"; "Blocked"; "Misha" ]);
           ("tblTests", "rec06", [ "Onboarding: four screens"; "KAI-105"; "iOS and Android"; "In Progress"; "Oleg" ]);
           ("tblTests", "rec07", [ "Catalog cuisine filter"; "KAI-101"; "iOS and Android"; "Passed"; "Oleg" ]);
           ("tblPilots", "rec11", [ "Vesla Sushi"; "Moscow"; "Contract"; "Anya"; "2026-11-25" ]);
           ("tblPilots", "rec12", [ "Testo Pizzeria"; "Kazan"; "Negotiation"; "Anya"; "2026-11-28" ]);
           ("tblPilots", "rec13", [ "Grill Bro Burgers"; "Moscow"; "Live"; "Igor"; "2026-11-20" ]);
           ("tblPilots", "rec14", [ "Khinkali 108"; "Saint Petersburg"; "Qualification"; "Anya"; "2026-12-05" ]);
           ("tblPilots", "rec15", [ "Bulka Bakery"; "Moscow"; "Waiting for SBP"; "Lena"; "2026-12-01" ]);
         ])
  in
  let record (_, id, created, values) =
    `Assoc [ ("id", `String id); ("createdTime", `String created); ("fields", `Assoc (List.map (fun (name, value) -> (name, `String value)) values)) ]
  in
  let table arguments =
    Result.bind (Tool.given arguments "tableId") (fun id ->
        Option.to_result ~none:(Tool.unknown "table" (`String id)) (List.find_opt (fun (t, _, _) -> t = id) tables))
  in
  [
    {
      Tool.name = "list_tables";
      about = "Tables in the \"Kaiten: release 2.4\" base.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "tables",
                   `List
                     (List.map
                        (fun (id, name, names) ->
                          `Assoc
                            [
                              ("id", `String id);
                              ("name", `String name);
                              ("fields", strings names);
                              ("records", `Int (List.length (List.filter (fun (t, _, _, _) -> t = id) !records)));
                            ])
                        tables) );
               ]));
    };
    {
      name = "list_records";
      about = "Records of a table; can be filtered by the Status field.";
      access = Tool.Reads;
      fields = [ Tool.required "tableId" `String "Table id, e.g. tblTests"; Tool.optional "status" `String "Value of the Status field" ];
      run =
        (fun arguments ->
          Result.map
            (fun (id, _, _) ->
              `Assoc
                [
                  ( "records",
                    `List
                      (List.filter_map
                         (fun ((t, _, _, values) as r) ->
                           if t = id && matches arguments "status" (Option.value ~default:"" (List.assoc_opt "Status" values)) then Some (record r) else None)
                         !records) );
                ])
            (table arguments));
    };
    {
      name = "create_record";
      about = "Add a record; fields is an object of field: string.";
      access = Tool.Changes;
      fields = [ Tool.required "tableId" `String "Table id"; Tool.required "fields" `Object "For example {\"Case\": \"…\", \"Status\": \"In Progress\"}" ];
      run =
        (fun arguments ->
          Result.bind (table arguments) (fun (id, _, names) ->
              match Yojson.Safe.Util.member "fields" arguments with
              | `Assoc given ->
                  let values =
                    List.filter_map (fun name -> Option.map (fun value -> (name, value)) (Option.bind (List.assoc_opt name given) Yojson.Safe.Util.to_string_option)) names
                  in
                  let created = (id, Printf.sprintf "rec%02d" (List.length !records + 21), "2026-11-18", values) in
                  records := !records @ [ created ];
                  Ok (record created)
              | _ -> Error { Tool.code = "invalid_argument"; id = `String "fields"; text = "Argument fields must be an object" }));
    };
  ]

(** Demo servers; each entry is a server name for [teaide-mcp NAME] and its tools. *)
let servers : (string * (unit -> Tool.failure Tool.t list)) list =
  [
    ("linear", linear);
    ("asana", asana);
    ("trello", trello);
    ("confluence", confluence);
    ("figma", figma);
    ("gdrive", gdrive);
    ("gmail", gmail);
    ("zoom", zoom);
    ("discord", discord);
    ("telegram", telegram);
    ("hubspot", hubspot);
    ("zendesk", zendesk);
    ("intercom", intercom);
    ("airtable", airtable);
  ]
