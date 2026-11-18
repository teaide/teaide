let slack () =
  let channels =
    [
      ("C01", "kaiten-dev", "Kaiten development. Release 2.4 ships Friday");
      ("C02", "design", "Mockups, reviews, onboarding");
      ("C03", "incidents", "Prod is on fire? Post here");
    ]
  in
  let history =
    Hashtbl.of_seq
      (List.to_seq
         [
           ( "C01",
             [
               ("09:12", "Anya", "Morning! Reminder: release 2.4 ships Friday, code freeze Thursday at 18:00", 2, [ "👍 4" ]);
               ("09:40", "Igor", "KAI-104 (SBP payments) is almost done, waiting for a review on PR #212", 1, []);
               ("10:05", "Oleg", "Cart crashes on staging when the address is empty, filed KAI-111", 3, [ "👀 2" ]);
               ("10:31", "Misha", "Fixing iOS push notifications, will pick up KAI-108 after lunch", 0, []);
               ("11:02", "Igor", "Sentry keeps throwing TypeError in checkout.ts. Is it the same bug as KAI-111?", 2, []);
               ("11:15", "Anya", "Let's decide at standup what we cut from 2.4. KAI-109 is in question", 5, [ "🙏 3" ]);
             ] );
           ( "C02",
             [
               ("10:00", "Lena", "New onboarding screens are in Miro, board \"Onboarding: user journey\"", 1, [ "🔥 3" ]);
               ("10:20", "Anya", "Do we really need the address step before the catalog?", 2, []);
               ("10:44", "Lena", "Yes, we can't show restaurants without an address. But we could auto-detect it", 0, []);
             ] );
           ( "C03",
             [
               ("08:55", "Sentry", "🔴 TypeError: Cannot read properties of undefined (reading 'street') — checkout.ts:88, 312 events", 4, []);
               ("09:03", "Igor", "Looking. Seems like an empty address after the profile migration", 0, [ "👀 1" ]);
             ] );
         ])
  in
  let message (time, user, text, replies, reactions) =
    `Assoc
      [
        ("ts", `String time);
        ("user", `String user);
        ("text", `String text);
        ("replies", `Int replies);
        ("reactions", `List (List.map (fun reaction -> `String reaction) reactions));
      ]
  in
  [
    {
      Tool.name = "slack_list_channels";
      about = "Workspace channels.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "channels",
                   `List
                     (List.map
                        (fun (id, name, topic) ->
                          `Assoc
                            [
                              ("id", `String id);
                              ("name", `String name);
                              ("topic", `String topic);
                              ("messages", `Int (List.length (Option.value ~default:[] (Hashtbl.find_opt history id))));
                            ])
                        channels) );
               ]));
    };
    {
      name = "slack_get_channel_history";
      about = "Latest channel messages, oldest first.";
      access = Tool.Reads;
      fields = [ Tool.required "channel_id" `String "Channel id, e.g. C01"; Tool.optional "limit" `Integer "How many messages" ];
      run =
        (fun arguments ->
          Result.map
            (fun id ->
              let all = Option.value ~default:[] (Hashtbl.find_opt history id) in
              let limit = Tool.number arguments "limit" ~default:50 in
              let skip = max 0 (List.length all - limit) in
              `Assoc [ ("messages", `List (List.map message (List.filteri (fun i _ -> i >= skip) all))) ])
            (Tool.given arguments "channel_id"));
    };
    {
      name = "slack_post_message";
      about = "Post a message to a channel.";
      access = Tool.Changes;
      fields = [ Tool.required "channel_id" `String "Channel id"; Tool.required "text" `String "Text" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "channel_id") (fun id ->
              Result.map
                (fun text ->
                  let now = Unix.localtime (Unix.time ()) in
                  let posted = (Printf.sprintf "%02d:%02d" now.tm_hour now.tm_min, "You", text, 0, []) in
                  Hashtbl.replace history id (Option.value ~default:[] (Hashtbl.find_opt history id) @ [ posted ]);
                  message posted)
                (Tool.given arguments "text")));
    };
  ]

let jira () =
  let issues =
    ref
      [
        ("KAI-101", "Story", "Restaurant catalog: cuisine filter", "Done", "Igor", "Medium", 5);
        ("KAI-104", "Story", "SBP payments", "In Review", "Igor", "High", 8);
        ("KAI-105", "Story", "Onboarding: new screens", "In Progress", "Lena", "High", 5);
        ("KAI-107", "Task", "Onboarding funnel analytics", "To Do", "Anya", "Medium", 3);
        ("KAI-108", "Bug", "Push notifications not arriving on iOS 18", "In Progress", "Misha", "High", 3);
        ("KAI-109", "Story", "One-tap reorder", "To Do", "Misha", "Low", 5);
        ("KAI-111", "Bug", "Cart crashes when the address is empty", "To Do", "Igor", "Critical", 2);
        ("KAI-112", "Task", "Address auto-detection", "To Do", "Lena", "Medium", 3);
        ("KAI-113", "Bug", "Double charge on payment retry", "Testing", "Oleg", "Critical", 3);
      ]
  in
  let issue (key, kind, summary, status, assignee, priority, points) =
    `Assoc
      [
        ("key", `String key);
        ("type", `String kind);
        ("summary", `String summary);
        ("status", `String status);
        ("assignee", `String assignee);
        ("priority", `String priority);
        ("points", `Int points);
      ]
  in
  let found key = List.find_opt (fun (k, _, _, _, _, _, _) -> k = key) !issues in
  [
    {
      Tool.name = "searchJiraIssuesUsingJql";
      about = "Issues by JQL. Understands status = \"…\", assignee = \"…\", type = \"…\" joined with AND; an empty query returns the whole sprint.";
      access = Tool.Reads;
      fields = [ Tool.optional "jql" `String "For example: status = \"In Progress\" AND assignee = \"Igor\"" ];
      run =
        (fun arguments ->
          let conditions =
            List.filter_map
              (fun part ->
                match String.split_on_char '=' part with
                | [ field; value ] ->
                    let unquoted = String.trim value |> String.split_on_char '"' |> String.concat "" in
                    Some (String.lowercase_ascii (String.trim field), unquoted)
                | _ -> None)
              (let text = Option.value ~default:"" (Tool.text arguments "jql") in
               let rec go start i acc =
                 if i + 5 > String.length text then List.rev (String.sub text start (String.length text - start) :: acc)
                 else if String.uppercase_ascii (String.sub text i 5) = " AND " then go (i + 5) (i + 5) (String.sub text start (i - start) :: acc)
                 else go start (i + 1) acc
               in
               go 0 0 [])
          in
          let keeps (_, kind, _, status, assignee, _, _) =
            List.for_all
              (fun (field, value) ->
                match field with
                | "status" -> status = value
                | "assignee" -> assignee = value
                | "type" -> kind = value
                | _ -> true)
              conditions
          in
          Ok (`Assoc [ ("issues", `List (List.map issue (List.filter keeps !issues))) ]));
    };
    {
      name = "getJiraIssue";
      about = "One issue with its description.";
      access = Tool.Reads;
      fields = [ Tool.required "issueIdOrKey" `String "Key, e.g. KAI-104" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "issueIdOrKey") (fun key ->
              Option.to_result ~none:(Tool.unknown "issue" (`String key))
                (Option.map
                   (fun found ->
                     match issue found with
                     | `Assoc fields -> `Assoc (fields @ [ ("description", `String "Issue description from the demo Jira.") ])
                     | other -> other)
                   (found key))));
    };
    {
      name = "transitionJiraIssue";
      about = "Move an issue to another status.";
      access = Tool.Changes;
      fields = [ Tool.required "issueIdOrKey" `String "Key"; Tool.required "status" `String "New status" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "issueIdOrKey") (fun key ->
              Result.bind (Tool.given arguments "status") (fun status ->
                  Option.to_result ~none:(Tool.unknown "issue" (`String key))
                    (Option.map
                       (fun (k, kind, summary, _, assignee, priority, points) ->
                         let moved = (k, kind, summary, status, assignee, priority, points) in
                         issues := List.map (fun ((k', _, _, _, _, _, _) as i) -> if k' = key then moved else i) !issues;
                         issue moved)
                       (found key)))));
    };
  ]

let miro () =
  let boards = [ ("B1", "Sprint 13 retro"); ("B2", "Onboarding: user journey") ] in
  let items =
    ref
      [
        ("B1", "f1", "frame", "What went well", "gray", 0, 0, 300, 420, "");
        ("B1", "f2", "frame", "What slowed us down", "gray", 340, 0, 300, 420, "");
        ("B1", "f3", "frame", "Action items", "gray", 680, 0, 300, 420, "");
        ("B1", "s1", "sticky", "Shipped the catalog fast", "green", 20, 60, 120, 90, "f1");
        ("B1", "s2", "sticky", "Reviews got faster", "green", 160, 60, 120, 90, "f1");
        ("B1", "s3", "sticky", "Staging went down 3 times", "red", 360, 60, 120, 90, "f2");
        ("B1", "s4", "sticky", "SBP requirements kept changing", "red", 500, 60, 120, 90, "f2");
        ("B1", "s5", "sticky", "Staging monitoring: Igor", "yellow", 700, 60, 120, 90, "f3");
        ("B1", "s6", "sticky", "Freeze one day before release", "yellow", 840, 60, 120, 90, "f3");
        ("B2", "o1", "sticky", "Welcome", "blue", 0, 0, 140, 90, "");
        ("B2", "o2", "sticky", "Address", "blue", 180, 0, 140, 90, "");
        ("B2", "o3", "sticky", "Catalog", "blue", 360, 0, 140, 90, "");
        ("B2", "o4", "sticky", "First order", "blue", 540, 0, 140, 90, "");
        ("B2", "o5", "sticky", "Auto-detect address? (KAI-112)", "yellow", 180, 130, 140, 90, "");
      ]
  in
  let item (_, id, kind, text, color, x, y, width, height, parent) =
    `Assoc
      [
        ("id", `String id);
        ("type", `String kind);
        ("text", `String text);
        ("color", `String color);
        ("x", `Int x);
        ("y", `Int y);
        ("width", `Int width);
        ("height", `Int height);
        ("parent", `String parent);
      ]
  in
  [
    {
      Tool.name = "board_list";
      about = "Boards.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("boards", `List (List.map (fun (id, name) -> `Assoc [ ("id", `String id); ("name", `String name) ]) boards)) ]));
    };
    {
      name = "board_list_items";
      about = "Stickies, frames and text on a board, with coordinates.";
      access = Tool.Reads;
      fields = [ Tool.required "board_id" `String "Board id, e.g. B1" ];
      run =
        (fun arguments ->
          Result.map
            (fun board ->
              `Assoc
                [
                  ("name", `String (Option.value ~default:"" (List.assoc_opt board boards)));
                  ("items", `List (List.filter_map (fun ((b, _, _, _, _, _, _, _, _, _) as i) -> if b = board then Some (item i) else None) !items));
                ])
            (Tool.given arguments "board_id"));
    };
    {
      name = "board_create_sticky";
      about = "Add a sticky note to a board.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "board_id" `String "Board id";
          Tool.required "text" `String "Text";
          Tool.optional "color" `String "yellow, green, red, blue";
        ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "board_id") (fun board ->
              Result.map
                (fun text ->
                  let count = List.length !items in
                  let sticky =
                    ( board,
                      "n" ^ string_of_int count,
                      "sticky",
                      text,
                      Option.value ~default:"yellow" (Tool.text arguments "color"),
                      40 * (count mod 10),
                      460,
                      120,
                      90,
                      "" )
                  in
                  items := !items @ [ sticky ];
                  item sticky)
                (Tool.given arguments "text")));
    };
  ]

let github () =
  let pulls =
    [
      (212, "SBP: payments and refunds", "Igor", "open", "passing", "1 approval, waiting for a second", "KAI-104");
      (215, "Onboarding: screens 1–3", "Lena", "open", "failing", "no reviews", "KAI-105");
      (216, "Fix push notifications on iOS 18", "Misha", "draft", "pending", "draft", "KAI-108");
      (209, "Cuisine filter", "Igor", "merged", "passing", "merged", "KAI-101");
    ]
  in
  [
    {
      Tool.name = "list_pull_requests";
      about = "Pull requests in the kaiten/app repository.";
      access = Tool.Reads;
      fields = [ Tool.optional "state" `String "open, merged or all" ];
      run =
        (fun arguments ->
          let state = Option.value ~default:"all" (Tool.text arguments "state") in
          Ok
            (`Assoc
               [
                 ( "pulls",
                   `List
                     (List.filter_map
                        (fun (number, title, author, st, checks, review, issue) ->
                          if state = "all" || state = st || (state = "open" && st = "draft") then
                            Some
                              (`Assoc
                                 [
                                   ("number", `Int number);
                                   ("title", `String title);
                                   ("author", `String author);
                                   ("state", `String st);
                                   ("checks", `String checks);
                                   ("review", `String review);
                                   ("issue", `String issue);
                                 ])
                          else None)
                        pulls) );
               ]));
    };
  ]

let calendar () =
  let events =
    [
      ("10:00", "10:15", "Kaiten standup", "Anya, Igor, Lena, Misha, Oleg", "Zoom");
      ("12:00", "13:00", "Onboarding review", "Lena, Anya", "Wasabi meeting room");
      ("15:00", "15:30", "2.5 grooming", "Anya, Igor, Misha", "Zoom");
      ("17:30", "18:00", "Release 2.4 go/no-go", "Everyone", "Zoom");
    ]
  in
  [
    {
      Tool.name = "list_events";
      about = "Today's calendar events.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "events",
                   `List
                     (List.map
                        (fun (start, finish, title, people, place) ->
                          `Assoc [ ("start", `String start); ("end", `String finish); ("title", `String title); ("attendees", `String people); ("place", `String place) ])
                        events) );
               ]));
    };
  ]

let sentry () =
  let issues =
    [
      ("S-881", "TypeError: Cannot read properties of undefined (reading 'street')", "checkout.ts:88", 312, 140, "error", "5 min ago");
      ("S-874", "PaymentTimeout: SBP gateway 504", "payments/sbp.ts:41", 48, 31, "error", "1 h ago");
      ("S-860", "Push token is not registered", "ios/PushService.swift:120", 1290, 610, "warning", "3 min ago");
    ]
  in
  [
    {
      Tool.name = "search_issues";
      about = "Unresolved errors in the kaiten project over the last day.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "issues",
                   `List
                     (List.map
                        (fun (id, title, culprit, count, users, level, seen) ->
                          `Assoc
                            [
                              ("id", `String id);
                              ("title", `String title);
                              ("culprit", `String culprit);
                              ("count", `Int count);
                              ("users", `Int users);
                              ("level", `String level);
                              ("lastSeen", `String seen);
                            ])
                        issues) );
               ]));
    };
  ]

let notion () =
  let pages =
    [
      ("N1", "Release 2.4 checklist", "Anya", "yesterday", "Freeze Thursday 18:00. Go/no-go Friday 17:30. Release owner: Igor.");
      ("N2", "Onboarding: research", "Lena", "3 days ago", "8 of 12 users drop off at the address step. Hypothesis: auto-detection.");
      ("N3", "Prod on-call rota", "Igor", "a week ago", "Week 47: Igor, week 48: Misha.");
    ]
  in
  let page (id, title, author, updated, _) = `Assoc [ ("id", `String id); ("title", `String title); ("author", `String author); ("updated", `String updated) ] in
  [
    {
      Tool.name = "search";
      about = "Pages whose title contains the query.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Part of the title" ];
      run =
        (fun arguments ->
          let query = String.lowercase_ascii (Option.value ~default:"" (Tool.text arguments "query")) in
          let has (_, title, _, _, _) =
            let title = String.lowercase_ascii title and n = String.length query in
            let rec at i = i + n <= String.length title && (String.sub title i n = query || at (i + 1)) in
            n = 0 || at 0
          in
          Ok (`Assoc [ ("pages", `List (List.map page (List.filter has pages))) ]));
    };
    {
      name = "fetch";
      about = "Page text.";
      access = Tool.Reads;
      fields = [ Tool.required "id" `String "Page id" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "id") (fun id ->
              Option.to_result ~none:(Tool.unknown "page" (`String id))
                (Option.map
                   (fun ((_, _, _, _, text) as p) -> match page p with `Assoc fields -> `Assoc (fields @ [ ("text", `String text) ]) | other -> other)
                   (List.find_opt (fun (i, _, _, _, _) -> i = id) pages))));
    };
  ]
