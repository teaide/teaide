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

let servers (world : World.t) : (string * (unit -> Tool.t list)) list =
  [
    ("miro", fun () -> miro world.World.miro);
    ("github", fun () -> github world.World.github);
    ("sentry", fun () -> sentry world.World.sentry);
    ("notion", fun () -> Demo_notion.tools world.World.notion);
  ]
