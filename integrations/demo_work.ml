open Jsonkit.Primitives

module Wire = struct
  type asana_projects = {
    projects : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type asana_project = {
    gid : string;
    name : string;
    tasks : int;
  }
  [@@deriving to_json]

  type asana_tasks = {
    tasks : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type trello_card = {
    id : string;
    name : string;
    list_id : string;
    members : Derived.Foreign.t;
    due : string;
    labels : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type trello_lists = {
    lists : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type trello_list = {
    id : string;
    name : string;
    cards : int;
  }
  [@@deriving to_json]

  type trello_cards = {
    cards : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type figma_comment = {
    id : string;
    author : string;
    message : string;
    frame : string;
    created_at : string;
    resolved : bool;
  }
  [@@deriving to_json]

  type figma_files = {
    files : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type figma_file = {
    id : string;
    name : string;
    frames : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type figma_comments = {
    comments : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type telegram_message = {
    id : int;
    from_ : string; [@key "from"]
    text : string;
    date : string;
  }
  [@@deriving to_json]

  type telegram_chats = {
    chats : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type telegram_chat = {
    id : int;
    title : string;
    type_ : string; [@key "type"]
    unread : int;
  }
  [@@deriving to_json]

  type telegram_messages = {
    messages : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type hubspot_deal = {
    id : string;
    name : string;
    stage : string;
    amount : int;
    company : string;
    owner : string;
    close_date : string;
  }
  [@@deriving to_json]

  type hubspot_companies = {
    companies : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type hubspot_company = {
    id : string;
    name : string;
    city : string;
    contact : string;
    lifecycle_stage : string;
    deals : int;
  }
  [@@deriving to_json]

  type hubspot_deals = {
    deals : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type zendesk_comment = {
    author : string;
    body : string;
  }
  [@@deriving to_json]

  type zendesk_tickets = {
    tickets : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type intercom_reply = {
    author : string;
    body : string;
    created_at : string;
  }
  [@@deriving to_json]

  type intercom_conversations = {
    conversations : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type intercom_contacts = {
    contacts : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type intercom_contact = {
    id : string;
    name : string;
    email : string;
    city : string;
    sessions : int;
  }
  [@@deriving to_json]

  type airtable_record = {
    id : string;
    created_time : string; [@key "createdTime"]
    fields : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type airtable_tables = {
    tables : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type airtable_table = {
    id : string;
    name : string;
    fields : Derived.Foreign.t;
    records : int;
  }
  [@@deriving to_json]

  type airtable_records = {
    records : Derived.Foreign.t;
  }
  [@@deriving to_json]
  type asana_task = {
    gid : string;
    name : string;
    section : string;
    assignee : string;
    due_on : string;
    completed : bool;
    project : string;
    notes : string option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type figma_summary = {
    key : string;
    name : string;
    last_modified : string;
    editor : string;
    pages : figma_file list option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type zendesk_ticket = {
    id : int;
    subject : string;
    status : string;
    priority : string;
    requester : string;
    assignee : string;
    created_at : string;
    jira : string;
    description : string option; [@option] [@drop_default]
    comments : zendesk_comment list option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type intercom_conversation = {
    id : string;
    contact : string;
    title : string;
    state : string;
    updated_at : string;
    parts : intercom_reply list option; [@option] [@drop_default]
    last_message : string option; [@option] [@drop_default]
  }
  [@@deriving to_json]

end

let strings values = `List (List.map (fun value -> `String value) values)

let clock () =
  let now = Unix.localtime (Unix.time ()) in
  Printf.sprintf "%02d:%02d" now.tm_hour now.tm_min

let matches arguments key value = Option.fold ~none:true ~some:(String.equal value) (By_fields.text arguments key)
let chosen arguments key current = Option.value ~default:current (By_fields.text arguments key)

let contains query texts =
  let query = String.lowercase_ascii query
  and text = String.lowercase_ascii (String.concat " " texts) in
  let n = String.length query in
  let rec at i = i + n <= String.length text && (String.sub text i n = query || at (i + 1)) in
  n = 0 || at 0

let searched arguments key texts = contains (Option.value ~default:"" (By_fields.text arguments key)) texts

let asana { World.Asana.projects; tasks } =
  let tasks = ref tasks in
  let fields (gid, name, section, assignee, due_on, project, _) : Wire.asana_task =
    { gid; name; section; assignee; due_on; completed = (section = "Done");
      project = Option.value ~default:"" (List.assoc_opt project projects); notes = None }
  in
  let detailed ((_, _, _, _, _, _, notes) as task) =
    (Wire.asana_task_to_json { (fields task) with notes = Some notes } :> Yojson.Safe.t)
  in
  let found gid = Option.to_result ~none:(Tool.unknown "task" (`Named gid)) (List.find_opt (fun (g, _, _, _, _, _, _) -> g = gid) !tasks) in
  [
    {
      By_fields.name = "asana_get_projects";
      about = "Projects in the workspace.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (Wire.asana_projects_to_json {
                projects = Derived.Foreign.taken (`List
                     (List.map
                        (fun (gid, name) ->
                          (Wire.asana_project_to_json {
                              gid = gid;
                              name = name;
                              tasks = (List.length (List.filter (fun (_, _, _, _, _, project, _) -> project = gid) !tasks));
                            } :> Yojson.Safe.t))
                        projects));
              } :> Yojson.Safe.t));
    };
    {
      name = "asana_search_tasks";
      about = "Tasks; filter by project, assignee and section.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "project_gid" `String "Project id";
          By_fields.optional "assignee" `String "Assignee";
          By_fields.optional "section" `String "To Do, In Progress, Done";
        ];
      run =
        (fun arguments ->
          Ok
            (Wire.asana_tasks_to_json {
                tasks = Derived.Foreign.taken (`List
                     (List.filter_map
                        (fun ((_, _, section, assignee, _, project, _) as task) ->
                          if matches arguments "project_gid" project && matches arguments "assignee" assignee && matches arguments "section" section then
                            Some (Wire.asana_task_to_json (fields task) :> Yojson.Safe.t)
                          else None)
                        !tasks));
              } :> Yojson.Safe.t));
    };
    {
      name = "asana_get_task";
      about = "One task with its notes.";
      access = Tool.Reads;
      fields = [ By_fields.required "task_gid" `String "Task id" ];
      run =
        (fun arguments ->
          Result.map
            detailed
            (Result.bind (By_fields.given arguments "task_gid") found));
    };
    {
      name = "asana_update_task";
      about = "Move a task to a section, change its assignee or due date.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "task_gid" `String "Task id";
          By_fields.optional "section" `String "To Do, In Progress, Done";
          By_fields.optional "assignee" `String "New assignee";
          By_fields.optional "due_on" `String "Due date, YYYY-MM-DD";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun (gid, name, section, assignee, due, project, notes) ->
              let updated = (gid, name, chosen arguments "section" section, chosen arguments "assignee" assignee, chosen arguments "due_on" due, project, notes) in
              tasks := List.map (fun ((other, _, _, _, _, _, _) as task) -> if other = gid then updated else task) !tasks;
              detailed updated)
            (Result.bind (By_fields.given arguments "task_gid") found));
    };
  ]

let trello { World.Trello.board; lists; cards } =
  let cards = ref cards in
  let card (id, list, name, member, due, labels) =
    (Wire.trello_card_to_json {
        id = id;
        name = name;
        list_id = list;
        members = Derived.Foreign.taken (strings [ member ]);
        due = due;
        labels = Derived.Foreign.taken (strings labels);
      } :> Yojson.Safe.t)
  in
  let list arguments =
    Result.bind (By_fields.given arguments "listId") (fun id ->
        if List.mem_assoc id lists then Ok id else Error (Tool.unknown "list" (`Named id)))
  in
  [
    {
      By_fields.name = "get_lists";
      about = "Lists on the board \"" ^ board ^ "\".";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (Wire.trello_lists_to_json {
                lists = Derived.Foreign.taken (`List
                     (List.map
                        (fun (id, name) ->
                          (Wire.trello_list_to_json {
                              id = id;
                              name = name;
                              cards = (List.length (List.filter (fun (_, l, _, _, _, _) -> l = id) !cards));
                            } :> Yojson.Safe.t))
                        lists));
              } :> Yojson.Safe.t));
    };
    {
      name = "get_cards_by_list_id";
      about = "Cards in one list.";
      access = Tool.Reads;
      fields = [ By_fields.required "listId" `String "List id" ];
      run =
        (fun arguments ->
          Result.map
            (fun id -> (Wire.trello_cards_to_json {
                cards = Derived.Foreign.taken (`List (List.filter_map (fun ((_, l, _, _, _, _) as c) -> if l = id then Some (card c) else None) !cards));
              } :> Yojson.Safe.t))
            (list arguments));
    };
    {
      name = "move_card";
      about = "Move a card to another list.";
      access = Tool.Changes;
      fields = [ By_fields.required "cardId" `String "Card id"; By_fields.required "listId" `String "List id" ];
      run =
        (fun arguments ->
          Result.bind (list arguments) (fun target ->
              Result.bind (By_fields.given arguments "cardId") (fun id ->
                  Option.to_result ~none:(Tool.unknown "card" (`Named id))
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
      fields = [ By_fields.required "listId" `String "List id"; By_fields.required "name" `String "Name"; By_fields.optional "member" `String "Member" ];
      run =
        (fun arguments ->
          Result.bind (list arguments) (fun target ->
              Result.map
                (fun name ->
                  let added = ("c" ^ string_of_int (List.length !cards + 1), target, name, chosen arguments "member" "You", "", []) in
                  cards := !cards @ [ added ];
                  card added)
                (By_fields.given arguments "name")));
    };
  ]

let figma { World.Figma.files; comments } =
  let comments = ref comments in
  let summary (key, name, last_modified, editor, _) : Wire.figma_summary =
    { key; name; last_modified; editor; pages = None }
  in
  let comment (id, _, author, message, frame, created, status) =
    (Wire.figma_comment_to_json {
        id = id;
        author = author;
        message = message;
        frame = frame;
        created_at = created;
        resolved = (match status with `Resolved -> true | `Open -> false);
      } :> Yojson.Safe.t)
  in
  let file arguments =
    Result.bind (By_fields.given arguments "file_key") (fun key ->
        Option.to_result ~none:(Tool.unknown "file" (`Named key)) (List.find_opt (fun (k, _, _, _, _) -> k = key) files))
  in
  [
    {
      By_fields.name = "get_project_files";
      about = "Files in the team project.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (Wire.figma_files_to_json {
          files = Derived.Foreign.taken (`List (List.map (fun f -> (Wire.figma_summary_to_json (summary f) :> Yojson.Safe.t)) files));
        } :> Yojson.Safe.t));
    };
    {
      name = "get_file";
      about = "A file: its pages and frames.";
      access = Tool.Reads;
      fields = [ By_fields.required "file_key" `String "File key" ];
      run =
        (fun arguments ->
          Result.map
            (fun ((_, _, _, _, pages) as f) ->
              let pages = List.map (fun (id, name, frames) : Wire.figma_file -> { id; name; frames = Derived.Foreign.taken (strings frames) }) pages in
              (Wire.figma_summary_to_json { (summary f) with pages = Some pages } :> Yojson.Safe.t))
            (file arguments));
    };
    {
      name = "get_comments";
      about = "Comments on a file.";
      access = Tool.Reads;
      fields = [ By_fields.required "file_key" `String "File key" ];
      run =
        (fun arguments ->
          Result.map
            (fun (key, _, _, _, _) ->
              (Wire.figma_comments_to_json {
                  comments = Derived.Foreign.taken (`List (List.filter_map (fun ((_, k, _, _, _, _, _) as c) -> if k = key then Some (comment c) else None) !comments));
                } :> Yojson.Safe.t))
            (file arguments));
    };
    {
      name = "post_comment";
      about = "Leave a comment on a file.";
      access = Tool.Changes;
      fields = [ By_fields.required "file_key" `String "File key"; By_fields.required "message" `String "Text"; By_fields.optional "frame" `String "Frame" ];
      run =
        (fun arguments ->
          Result.bind (file arguments) (fun (key, _, _, _, _) ->
              Result.map
                (fun message ->
                  let posted = (string_of_int (List.length !comments + 1), key, "You", message, chosen arguments "frame" "", "2026-11-18T" ^ clock (), `Open) in
                  comments := !comments @ [ posted ];
                  comment posted)
                (By_fields.given arguments "message")));
    };
  ]

let telegram { World.Telegram.chats; messages } =
  let messages = Hashtbl.of_seq (List.to_seq messages) in
  let message (id, from, text, date) = (Wire.telegram_message_to_json {
      id = id;
      from_ = from;
      text = text;
      date = date;
    } :> Yojson.Safe.t) in
  let chat arguments =
    Result.bind (By_fields.given_number arguments "chat_id") (fun id ->
        if Hashtbl.mem messages id then Ok id else Error (Tool.unknown "chat" (`Numbered id)))
  in
  [
    {
      By_fields.name = "get_chats";
      about = "The account's chats.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (Wire.telegram_chats_to_json {
                chats = Derived.Foreign.taken (`List
                     (List.map
                        (fun (id, title, kind, unread) -> (Wire.telegram_chat_to_json {
                            id = id;
                            title = title;
                            type_ = kind;
                            unread = unread;
                          } :> Yojson.Safe.t))
                        chats));
              } :> Yojson.Safe.t));
    };
    {
      name = "get_messages";
      about = "Latest chat messages, oldest first.";
      access = Tool.Reads;
      fields = [ By_fields.required "chat_id" `Integer "Chat id"; By_fields.optional "limit" `Integer "How many messages" ];
      run =
        (fun arguments ->
          Result.map
            (fun id ->
              let all = Hashtbl.find messages id in
              let skip = max 0 (List.length all - By_fields.number arguments "limit" ~default:50) in
              (Wire.telegram_messages_to_json {
                  messages = Derived.Foreign.taken (`List (List.map message (List.filteri (fun i _ -> i >= skip) all)));
                } :> Yojson.Safe.t))
            (chat arguments));
    };
    {
      name = "send_message";
      about = "Send a message to a chat.";
      access = Tool.Changes;
      fields = [ By_fields.required "chat_id" `Integer "Chat id"; By_fields.required "message" `String "Text" ];
      run =
        (fun arguments ->
          Result.bind (chat arguments) (fun id ->
              Result.map
                (fun text ->
                  let all = Hashtbl.find messages id in
                  let sent = (List.length all + 1, "You", text, clock ()) in
                  Hashtbl.replace messages id (all @ [ sent ]);
                  message sent)
                (By_fields.given arguments "message")));
    };
  ]

let hubspot { World.Hubspot.companies; deals } =
  let deals = ref deals in
  let company id = Option.fold ~none:"" ~some:(fun (_, name, _, _, _) -> name) (List.find_opt (fun (i, _, _, _, _) -> i = id) companies) in
  let deal (id, name, stage, amount, owner_company, owner, close) =
    (Wire.hubspot_deal_to_json {
        id = id;
        name = name;
        stage = stage;
        amount = amount;
        company = (company owner_company);
        owner = owner;
        close_date = close;
      } :> Yojson.Safe.t)
  in
  [
    {
      By_fields.name = "search_companies";
      about = "Companies in the CRM.";
      access = Tool.Reads;
      fields = [ By_fields.optional "query" `String "Part of a name or city" ];
      run =
        (fun arguments ->
          Ok
            (Wire.hubspot_companies_to_json {
                companies = Derived.Foreign.taken (`List
                     (List.filter_map
                        (fun (id, name, city, contact, stage) ->
                          if searched arguments "query" [ name; city ] then
                            Some
                              (Wire.hubspot_company_to_json {
                                  id = id;
                                  name = name;
                                  city = city;
                                  contact = contact;
                                  lifecycle_stage = stage;
                                  deals = (List.length (List.filter (fun (_, _, _, _, c, _, _) -> c = id) !deals));
                                } :> Yojson.Safe.t)
                          else None)
                        companies));
              } :> Yojson.Safe.t));
    };
    {
      name = "search_deals";
      about = "Deals; filter by stage.";
      access = Tool.Reads;
      fields = [ By_fields.optional "stage" `String "For example \"Negotiation\"" ];
      run =
        (fun arguments ->
          Ok
            (Wire.hubspot_deals_to_json {
                deals = Derived.Foreign.taken (`List (List.filter_map (fun ((_, _, stage, _, _, _, _) as d) -> if matches arguments "stage" stage then Some (deal d) else None) !deals));
              } :> Yojson.Safe.t));
    };
    {
      name = "update_deal";
      about = "Move a deal to another stage or change its owner.";
      access = Tool.Changes;
      fields = [ By_fields.required "dealId" `String "Deal id"; By_fields.optional "stage" `String "New stage"; By_fields.optional "owner" `String "Owner" ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "dealId") (fun id ->
              Option.to_result ~none:(Tool.unknown "deal" (`Named id))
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
  let fields (id, subject, status, priority, requester, assignee, created_at, jira, _) : Wire.zendesk_ticket =
    { id; subject; status; priority; requester; assignee; created_at; jira; description = None; comments = None }
  in
  let full ((id, _, _, _, _, _, _, _, description) as ticket) =
    let notes = List.map (fun (author, body) : Wire.zendesk_comment -> { author; body }) (Option.value ~default:[] (Hashtbl.find_opt comments id)) in
    (Wire.zendesk_ticket_to_json { (fields ticket) with description = Some description; comments = Some notes } :> Yojson.Safe.t)
  in
  let found arguments =
    Result.bind (By_fields.given_number arguments "ticket_id") (fun id ->
        Option.to_result ~none:(Tool.unknown "ticket" (`Numbered id)) (List.find_opt (fun (i, _, _, _, _, _, _, _, _) -> i = id) !tickets))
  in
  [
    {
      By_fields.name = "get_tickets";
      about = "Support tickets; filter by status.";
      access = Tool.Reads;
      fields = [ By_fields.optional "status" `String "New, Open, Pending, Solved" ];
      run =
        (fun arguments ->
          Ok
            (Wire.zendesk_tickets_to_json {
                tickets = Derived.Foreign.taken (`List
                     (List.filter_map
                        (fun ((_, _, status, _, _, _, _, _, _) as t) -> if matches arguments "status" status then Some (Wire.zendesk_ticket_to_json (fields t) :> Yojson.Safe.t) else None)
                        !tickets));
              } :> Yojson.Safe.t));
    };
    {
      name = "get_ticket";
      about = "A ticket with its description and comments.";
      access = Tool.Reads;
      fields = [ By_fields.required "ticket_id" `Integer "Ticket number" ];
      run = (fun arguments -> Result.map full (found arguments));
    };
    {
      name = "update_ticket";
      about = "Change a ticket's status, priority or assignee.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "ticket_id" `Integer "Ticket number";
          By_fields.optional "status" `String "New status";
          By_fields.optional "priority" `String "Urgent, High, Normal, Low";
          By_fields.optional "assignee" `String "Assignee";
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
      fields = [ By_fields.required "ticket_id" `Integer "Ticket number"; By_fields.required "comment" `String "Reply text" ];
      run =
        (fun arguments ->
          Result.bind (found arguments) (fun ((id, _, _, _, _, _, _, _, _) as ticket) ->
              Result.map
                (fun body ->
                  Hashtbl.replace comments id (Option.value ~default:[] (Hashtbl.find_opt comments id) @ [ ("You", body) ]);
                  full ticket)
                (By_fields.given arguments "comment")));
    };
  ]

let intercom { World.Intercom.contacts; conversations } =
  let conversations = ref conversations in
  let name id = Option.fold ~none:"" ~some:(fun (_, name, _, _, _) -> name) (List.find_opt (fun (i, _, _, _, _) -> i = id) contacts) in
  let header (id, contact, title, state, updated_at, _) : Wire.intercom_conversation =
    { id; contact = name contact; title; state; updated_at; parts = None; last_message = None }
  in
  let full ((_, _, _, _, _, parts) as conversation) =
    let parts = List.map (fun (author, body, created_at) : Wire.intercom_reply -> { author; body; created_at }) parts in
    (Wire.intercom_conversation_to_json { (header conversation) with parts = Some parts } :> Yojson.Safe.t)
  in
  let found arguments =
    Result.bind (By_fields.given arguments "id") (fun id ->
        Option.to_result ~none:(Tool.unknown "conversation" (`Named id)) (List.find_opt (fun (i, _, _, _, _, _) -> i = id) !conversations))
  in
  [
    {
      By_fields.name = "search_conversations";
      about = "In-app chat conversations; filter by state.";
      access = Tool.Reads;
      fields = [ By_fields.optional "state" `String "open, snoozed or closed" ];
      run =
        (fun arguments ->
          Ok
            (Wire.intercom_conversations_to_json {
                conversations = Derived.Foreign.taken (`List
                     (List.filter_map
                        (fun ((_, _, _, state, _, parts) as c) ->
                          if matches arguments "state" state then
                            Some
                              (Wire.intercom_conversation_to_json
                                 { (header c) with last_message = Some (List.fold_left (fun _ (_, body, _) -> body) "" parts) }
                                :> Yojson.Safe.t)
                          else None)
                        !conversations));
              } :> Yojson.Safe.t));
    };
    {
      name = "get_conversation";
      about = "A conversation with all its messages.";
      access = Tool.Reads;
      fields = [ By_fields.required "id" `String "Conversation id" ];
      run = (fun arguments -> Result.map full (found arguments));
    };
    {
      name = "search_contacts";
      about = "App users.";
      access = Tool.Reads;
      fields = [ By_fields.optional "query" `String "Part of a name, email or city" ];
      run =
        (fun arguments ->
          Ok
            (Wire.intercom_contacts_to_json {
                contacts = Derived.Foreign.taken (`List
                     (List.filter_map
                        (fun (id, name, email, city, sessions) ->
                          if searched arguments "query" [ name; email; city ] then
                            Some (Wire.intercom_contact_to_json {
                                id = id;
                                name = name;
                                email = email;
                                city = city;
                                sessions = sessions;
                              } :> Yojson.Safe.t)
                          else None)
                        contacts));
              } :> Yojson.Safe.t));
    };
    {
      name = "reply_to_conversation";
      about = "Reply in a conversation.";
      access = Tool.Changes;
      fields = [ By_fields.required "id" `String "Conversation id"; By_fields.required "body" `String "Reply text" ];
      run =
        (fun arguments ->
          Result.bind (found arguments) (fun (id, contact, title, state, _, parts) ->
              Result.map
                (fun body ->
                  let time = clock () in
                  let replied = (id, contact, title, state, "2026-11-18T" ^ time, parts @ [ ("You", body, time) ]) in
                  conversations := List.map (fun ((other, _, _, _, _, _) as c) -> if other = id then replied else c) !conversations;
                  full replied)
                (By_fields.given arguments "body")));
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
    (Wire.airtable_record_to_json {
        id = id;
        created_time = created;
        fields = Derived.Foreign.of_json (Derived.Keyed.to_json string_to_json (Keyed values));
      } :> Yojson.Safe.t)
  in
  let table arguments =
    Result.bind (By_fields.given arguments "tableId") (fun id ->
        Option.to_result ~none:(Tool.unknown "table" (`Named id)) (List.find_opt (fun (t, _, _) -> t = id) tables))
  in
  [
    {
      By_fields.name = "list_tables";
      about = "Tables in the \"" ^ base ^ "\" base.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (Wire.airtable_tables_to_json {
                tables = Derived.Foreign.taken (`List
                     (List.map
                        (fun (id, name, names) ->
                          (Wire.airtable_table_to_json {
                              id = id;
                              name = name;
                              fields = Derived.Foreign.taken (strings names);
                              records = (List.length (List.filter (fun (t, _, _, _) -> t = id) !records));
                            } :> Yojson.Safe.t))
                        tables));
              } :> Yojson.Safe.t));
    };
    {
      name = "list_records";
      about = "Records of a table; can be filtered by the Status field.";
      access = Tool.Reads;
      fields = [ By_fields.required "tableId" `String "Table id"; By_fields.optional "status" `String "Value of the Status field" ];
      run =
        (fun arguments ->
          Result.map
            (fun (id, _, _) ->
              (Wire.airtable_records_to_json {
                  records = Derived.Foreign.taken (`List
                      (List.filter_map
                         (fun ((t, _, _, values) as r) ->
                           if t = id && matches arguments "status" (Option.value ~default:"" (List.find_map (function "Status", value -> Some value | _ -> None) values)) then Some (record r) else None)
                         !records));
                } :> Yojson.Safe.t))
            (table arguments));
    };
    {
      name = "create_record";
      about = "Add a record; fields is an object of field: string.";
      access = Tool.Changes;
      fields = [ By_fields.required "tableId" `String "Table id"; By_fields.required "fields" `Object "For example {\"Case\": \"…\", \"Status\": \"In Progress\"}" ];
      run =
        (fun arguments ->
          Result.bind (table arguments) (fun (id, _, names) ->
              match Option.bind (By_fields.field arguments "fields") Derived.Object.fields with
              | Some given ->
                  let values =
                    List.filter_map (fun name -> Option.map (fun value -> (name, value)) (Option.bind (List.assoc_opt name given) (function `String text -> Some text | _ -> None))) names
                  in
                  let created = (id, Printf.sprintf "rec%02d" (List.length !records + 21), "2026-11-18", values) in
                  records := !records @ [ created ];
                  Ok (record created)
              | _ -> Error { Tool.code = "invalid_argument"; id = Tool.Named "fields"; text = "Argument fields must be an object" }));
    };
  ]

let servers (world : World.t) : (string * (unit -> By_fields.t list)) list =
  [
    ("asana", fun () -> asana world.World.asana);
    ("trello", fun () -> trello world.World.trello);
    ("figma", fun () -> figma world.World.figma);
    ("telegram", fun () -> telegram world.World.telegram);
    ("hubspot", fun () -> hubspot world.World.hubspot);
    ("zendesk", fun () -> zendesk world.World.zendesk);
    ("intercom", fun () -> intercom world.World.intercom);
    ("airtable", fun () -> airtable world.World.airtable);
  ]
