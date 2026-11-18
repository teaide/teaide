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

let linear { World.Linear.issues } =
  let issues = ref issues in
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
      about = "Team issues in Linear; filter by state and assignee.";
      access = Tool.Reads;
      fields = [ Tool.optional "state" `String "State, e.g. \"In Progress\""; Tool.optional "assignee" `String "Assignee" ];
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
      fields = [ Tool.required "id" `String "Identifier" ];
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

let asana { World.Asana.projects; tasks } =
  let tasks = ref tasks in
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
      about = "Projects in the workspace.";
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
          Tool.optional "project_gid" `String "Project id";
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
      fields = [ Tool.required "task_gid" `String "Task id" ];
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

let trello { World.Trello.board; lists; cards } =
  let cards = ref cards in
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
      about = "Lists on the board \"" ^ board ^ "\".";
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
      fields = [ Tool.required "listId" `String "List id" ];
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
      fields = [ Tool.required "cardId" `String "Card id"; Tool.required "listId" `String "List id" ];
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

let confluence { World.Confluence.spaces; pages } =
  let pages = ref pages in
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
      fields = [ Tool.optional "cql" `String "Text to search for" ];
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
      fields = [ Tool.required "pageId" `String "Page id" ];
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
      fields = [ Tool.required "spaceKey" `String "Space key"; Tool.required "title" `String "Title"; Tool.required "body" `String "Text" ];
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

let figma { World.Figma.files; comments } =
  let comments = ref comments in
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
      about = "Files in the team project.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("files", `List (List.map (fun f -> `Assoc (summary f)) files)) ]));
    };
    {
      name = "get_file";
      about = "A file: its pages and frames.";
      access = Tool.Reads;
      fields = [ Tool.required "file_key" `String "File key" ];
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

let gdrive { World.Gdrive.files } =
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
      fields = [ Tool.required "file_id" `String "File id" ];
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

let gmail { World.Gmail.address; emails } =
  let emails = ref emails in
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
      fields = [ Tool.required "messageId" `String "Email id" ];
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
                      let sent = ("m" ^ string_of_int (List.length !emails + 1), address, to_, subject, "2026-11-18 " ^ clock (), body, [ "SENT" ]) in
                      emails := !emails @ [ sent ];
                      full sent)
                    (Tool.given arguments "body"))));
    };
  ]

let zoom { World.Zoom.meetings; recordings } =
  let meetings = ref meetings in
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
      fields = [ Tool.required "meetingId" `Integer "Meeting id" ];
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
                  let created = (1 + List.fold_left (fun top (id, _, _, _, _, _) -> max top id) 0 !meetings, topic, start, Tool.number arguments "duration" ~default:30, "You", agenda) in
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

let discord { World.Discord.server; members; channels; messages } =
  let messages = Hashtbl.of_seq (List.to_seq messages) in
  let message (id, author, content, timestamp) =
    `Assoc [ ("id", `String id); ("author", `String author); ("content", `String content); ("timestamp", `String timestamp) ]
  in
  let channel arguments =
    Result.bind (Tool.given arguments "channelId") (fun id -> if Hashtbl.mem messages id then Ok id else Error (Tool.unknown "channel" (`String id)))
  in
  [
    {
      Tool.name = "get_server_info";
      about = "The community server and its channels.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ("name", `String server);
                 ("member_count", `Int members);
                 ( "channels",
                   `List (List.map (fun (id, name, topic) -> `Assoc [ ("id", `String id); ("name", `String name); ("topic", `String topic) ]) channels) );
               ]));
    };
    {
      name = "read_messages";
      about = "Latest channel messages, oldest first.";
      access = Tool.Reads;
      fields = [ Tool.required "channelId" `String "Channel id"; Tool.optional "limit" `Integer "How many messages" ];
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

let telegram { World.Telegram.chats; messages } =
  let messages = Hashtbl.of_seq (List.to_seq messages) in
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
      fields = [ Tool.required "chat_id" `Integer "Chat id"; Tool.optional "limit" `Integer "How many messages" ];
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

let hubspot { World.Hubspot.companies; deals } =
  let deals = ref deals in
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
      about = "Companies in the CRM.";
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
      fields = [ Tool.required "dealId" `String "Deal id"; Tool.optional "stage" `String "New stage"; Tool.optional "owner" `String "Owner" ];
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

let zendesk { World.Zendesk.tickets; comments } =
  let tickets = ref tickets in
  let comments = Hashtbl.of_seq (List.to_seq comments) in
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
      fields = [ Tool.required "ticket_id" `Integer "Ticket number" ];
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

let intercom { World.Intercom.contacts; conversations } =
  let conversations = ref conversations in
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
      fields = [ Tool.required "id" `String "Conversation id" ];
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
                        (fun (id, name, email, city, sessions) ->
                          if searched arguments "query" [ name; email; city ] then
                            Some (`Assoc [ ("id", `String id); ("name", `String name); ("email", `String email); ("city", `String city); ("sessions", `Int sessions) ])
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

let airtable { World.Airtable.base; tables; records } =
  let records =
    ref
      (List.map
         (fun (table, id, values) ->
           (table, id, "2026-11-16", List.combine (Option.fold ~none:[] ~some:(fun (_, _, names) -> names) (List.find_opt (fun (t, _, _) -> t = table) tables)) values))
         records)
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
      about = "Tables in the \"" ^ base ^ "\" base.";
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
      fields = [ Tool.required "tableId" `String "Table id"; Tool.optional "status" `String "Value of the Status field" ];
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

let servers (world : World.t) : (string * (unit -> Tool.t list)) list =
  [
    ("linear", fun () -> linear world.World.linear);
    ("asana", fun () -> asana world.World.asana);
    ("trello", fun () -> trello world.World.trello);
    ("confluence", fun () -> confluence world.World.confluence);
    ("figma", fun () -> figma world.World.figma);
    ("gdrive", fun () -> gdrive world.World.gdrive);
    ("gmail", fun () -> gmail world.World.gmail);
    ("zoom", fun () -> zoom world.World.zoom);
    ("discord", fun () -> discord world.World.discord);
    ("telegram", fun () -> telegram world.World.telegram);
    ("hubspot", fun () -> hubspot world.World.hubspot);
    ("zendesk", fun () -> zendesk world.World.zendesk);
    ("intercom", fun () -> intercom world.World.intercom);
    ("airtable", fun () -> airtable world.World.airtable);
  ]
