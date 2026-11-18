let slack { World.Slack.channels; history } =
  let history = Hashtbl.of_seq (List.to_seq history) in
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

let jira { World.Jira.issues } =
  let issues = ref issues in
  let issue (key, kind, summary, status, assignee, priority, points, _) =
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
  let found key = List.find_opt (fun (k, _, _, _, _, _, _, _) -> k = key) !issues in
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
          let keeps (_, kind, _, status, assignee, _, _, _) =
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
      fields = [ Tool.required "issueIdOrKey" `String "Issue key" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "issueIdOrKey") (fun key ->
              Option.to_result ~none:(Tool.unknown "issue" (`String key))
                (Option.map
                   (fun ((_, _, _, _, _, _, _, description) as found) ->
                     match issue found with
                     | `Assoc fields -> `Assoc (fields @ [ ("description", `String description) ])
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
                       (fun (k, kind, summary, _, assignee, priority, points, description) ->
                         let moved = (k, kind, summary, status, assignee, priority, points, description) in
                         issues := List.map (fun ((k', _, _, _, _, _, _, _) as i) -> if k' = key then moved else i) !issues;
                         issue moved)
                       (found key)))));
    };
  ]

let miro { World.Miro.boards; items } =
  let items = ref items in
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
      fields = [ Tool.required "board_id" `String "Board id" ];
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

let github { World.Github.repository; pulls } =
  [
    {
      Tool.name = "list_pull_requests";
      about = "Pull requests in the " ^ repository ^ " repository.";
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

let calendar { World.Calendar.events } =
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

let sentry { World.Sentry.project; issues; frames } =
  let summary (id, title, culprit, count, users, level, seen) =
    [
      ("id", `String id);
      ("title", `String title);
      ("culprit", `String culprit);
      ("count", `Int count);
      ("users", `Int users);
      ("level", `String level);
      ("lastSeen", `String seen);
    ]
  in
  [
    {
      Tool.name = "search_issues";
      about = "Unresolved errors in the " ^ project ^ " project over the last day.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("issues", `List (List.map (fun issue -> `Assoc (summary issue)) issues)) ]));
    };
    {
      name = "get_issue_details";
      about = "One error with its stack trace, innermost frame first.";
      access = Tool.Reads;
      fields = [ Tool.required "issueId" `String "Issue id" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "issueId") (fun id ->
              Option.to_result ~none:(Tool.unknown "issue" (`String id))
                (Option.map
                   (fun issue ->
                     `Assoc
                       (summary issue
                       @ [
                           ( "stacktrace",
                             `List
                               (List.map
                                  (fun (file, name, line, column, code) ->
                                    `Assoc
                                      [ ("filename", `String file); ("function", `String name); ("lineno", `Int line); ("colno", `Int column); ("context", `String code) ])
                                  (Option.value ~default:[] (List.assoc_opt id frames))) );
                         ]))
                   (List.find_opt (fun (i, _, _, _, _, _, _) -> i = id) issues))));
    };
  ]

let notion { World.Notion.pages } =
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

let servers (world : World.t) : (string * (unit -> Tool.t list)) list =
  [
    ("slack", fun () -> slack world.World.slack);
    ("jira", fun () -> jira world.World.jira);
    ("miro", fun () -> miro world.World.miro);
    ("github", fun () -> github world.World.github);
    ("calendar", fun () -> calendar world.World.calendar);
    ("sentry", fun () -> sentry world.World.sentry);
    ("notion", fun () -> notion world.World.notion);
  ]
