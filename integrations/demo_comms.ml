let contains ~within query =
  let within = String.lowercase_ascii within and query = String.lowercase_ascii query in
  let n = String.length query in
  let rec at i = i + n <= String.length within && (String.sub within i n = query || at (i + 1)) in
  n = 0 || at 0

let strings values = `List (List.map (fun value -> `String value) values)

let slack { World.Slack.me; users; channels } =
  let channels = ref channels and drafts = ref [] and scheduled = ref [] and stamp = ref 0 in
  let named id = Option.fold ~none:id ~some:(fun (user : World.Slack.user) -> user.real_name) (List.find_opt (fun (user : World.Slack.user) -> user.id = id) users) in
  let now () =
    incr stamp;
    Printf.sprintf "%.0f.%06d" (Unix.time ()) !stamp
  in
  let post_fields (post : World.Slack.post) =
    [
      ("ts", `String post.ts);
      ("user", `String post.user);
      ("user_name", `String (named post.user));
      ("text", `String post.text);
      ( "reactions",
        `List
          (List.map
             (fun (reaction : World.Slack.reaction) ->
               `Assoc [ ("name", `String reaction.emoji); ("count", `Int (List.length reaction.users)); ("users", strings reaction.users) ])
             post.reactions) );
    ]
  in
  let message (message : World.Slack.message) =
    `Assoc
      (post_fields message.post
      @
      match List.rev message.replies with
      | [] -> [ ("reply_count", `Int 0) ]
      | latest :: _ ->
          [
            ("thread_ts", `String message.post.ts);
            ("reply_count", `Int (List.length message.replies));
            ("reply_users", strings (List.sort_uniq compare (List.map (fun (reply : World.Slack.post) -> reply.user) message.replies)));
            ("latest_reply", `String latest.ts);
          ])
  in
  let reply parent (post : World.Slack.post) = `Assoc (post_fields post @ [ ("thread_ts", `String parent); ("reply_count", `Int 0) ]) in
  let summary (channel : World.Slack.channel) =
    `Assoc
      [
        ("id", `String channel.id);
        ("name", `String channel.name);
        ("topic", `String channel.topic);
        ("purpose", `String channel.purpose);
        ("is_private", `Bool (channel.visibility = World.Slack.Private));
        ("unread_count", `Int channel.unread);
      ]
  in
  let channel arguments =
    Result.bind (Tool.given arguments "channel_id") (fun id ->
        Option.to_result ~none:(Tool.unknown "channel" (`String id)) (List.find_opt (fun (channel : World.Slack.channel) -> channel.id = id) !channels))
  in
  let profile (user : World.Slack.user) =
    `Assoc
      [
        ("id", `String user.id);
        ("name", `String user.handle);
        ("real_name", `String user.real_name);
        ("tz", `String user.tz);
        ("is_bot", `Bool (user.member = World.Slack.Bot));
        ( "profile",
          `Assoc
            [
              ("title", `String user.title);
              ("email", `String user.email);
              ("display_name", `String user.handle);
              ("status_text", `String user.status);
            ] );
      ]
  in
  let posted (channel : World.Slack.channel) post thread =
    let changed =
      match thread with
      | `Channel -> { channel with messages = channel.messages @ [ { World.Slack.post; replies = [] } ] }
      | `Thread (parent, broadcast) ->
          let threaded =
            List.map
              (fun (message : World.Slack.message) -> if message.post.ts = parent then { message with replies = message.replies @ [ post ] } else message)
              channel.messages
          in
          {
            channel with
            messages = (match broadcast with `Broadcast -> threaded @ [ { World.Slack.post; replies = [] } ] | `Thread_only -> threaded);
          }
    in
    channels := List.map (fun (other : World.Slack.channel) -> if other.id = channel.id then changed else other) !channels
  in
  let thread arguments (channel : World.Slack.channel) =
    Option.fold ~none:(Ok `Channel)
      ~some:(fun parent ->
        Option.to_result ~none:(Tool.unknown "message" (`String parent))
          (Option.map
             (fun _ -> `Thread (parent, Tool.flag arguments "reply_broadcast" ~set:`Broadcast ~unset:`Thread_only))
             (List.find_opt (fun (message : World.Slack.message) -> message.post.ts = parent) channel.messages)))
      (Tool.text arguments "thread_ts")
  in
  let search visible arguments =
    Result.map
      (fun query ->
        let words = String.split_on_char ' ' (String.trim query) |> List.filter (fun word -> word <> "") in
        let modifier prefix =
          List.find_map
            (fun word ->
              if String.starts_with ~prefix word then Some (Str.global_replace (Str.regexp "[#@<>]") "" (Str.string_after word (String.length prefix)))
              else None)
            words
        in
        let room = modifier "in:" and author = modifier "from:" in
        let plain = List.filter (fun word -> not (String.starts_with ~prefix:"in:" word || String.starts_with ~prefix:"from:" word)) words in
        let wrote (post : World.Slack.post) =
          Option.fold ~none:true
            ~some:(fun wanted ->
              post.user = wanted
              || List.exists (fun (user : World.Slack.user) -> user.id = post.user && (user.handle = String.lowercase_ascii wanted || contains ~within:user.real_name wanted)) users)
            author
        in
        let found =
          List.concat_map
            (fun (channel : World.Slack.channel) ->
              if visible channel && Option.fold ~none:true ~some:(fun name -> name = channel.name || name = channel.id) room then
                List.concat_map
                  (fun (message : World.Slack.message) ->
                    List.filter_map
                      (fun ((post : World.Slack.post), parent) ->
                        if wrote post && List.for_all (fun word -> contains ~within:post.text word) plain then
                          Some
                            ( post.ts,
                              `Assoc
                                ([ ("channel", `Assoc [ ("id", `String channel.id); ("name", `String channel.name) ]) ]
                                @ post_fields post
                                @ Option.fold ~none:[] ~some:(fun ts -> [ ("thread_ts", `String ts) ]) parent
                                @ [
                                    ( "permalink",
                                      `String
                                        ("https://slack.com/archives/" ^ channel.id ^ "/p" ^ String.concat "" (String.split_on_char '.' post.ts)) );
                                  ]) )
                        else None)
                      ((message.post, None) :: List.map (fun reply -> (reply, Some message.post.ts)) message.replies))
                  channel.messages
              else [])
            !channels
        in
        let newest = List.map snd (List.sort (fun (a, _) (b, _) -> compare b a) found) in
        `Assoc [ ("messages", `List (List.filteri (fun i _ -> i < Tool.number arguments "limit" ~default:20) newest)); ("total", `Int (List.length newest)) ])
      (Tool.given arguments "query")
  in
  let search_fields =
    [
      Tool.required "query" `String "Search text; understands in:#channel and from:@user";
      Tool.optional "limit" `Integer "How many results";
      Tool.optional "cursor" `String "Pagination cursor";
      Tool.optional "sort" (`Choice [ "score"; "timestamp" ]) "Order of the results";
      Tool.optional "sort_dir" (`Choice [ "asc"; "desc" ]) "Direction";
      Tool.optional "content_types" `String "messages, files";
      Tool.optional "include_context" `Boolean "Surrounding messages";
      Tool.optional "response_format" (`Choice [ "detailed"; "concise" ]) "Detail";
    ]
  in
  let outgoing arguments k =
    Result.bind (channel arguments) (fun channel ->
        Result.bind (Tool.given arguments "message") (fun text -> Result.bind (thread arguments channel) (fun thread -> k channel text thread)))
  in
  [
    {
      Tool.name = "slack_search_channels";
      about = "Channels whose name, topic or purpose matches the query.";
      access = Tool.Reads;
      fields =
        [
          Tool.required "query" `String "Part of a channel name or description";
          Tool.optional "limit" `Integer "How many channels";
          Tool.optional "cursor" `String "Pagination cursor";
          Tool.optional "include_archived" `Boolean "Archived channels too";
          Tool.optional "response_format" (`Choice [ "detailed"; "concise" ]) "Detail";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun query ->
              `Assoc
                [
                  ( "channels",
                    `List
                      (List.map summary
                         (List.filter
                            (fun (channel : World.Slack.channel) -> contains ~within:(String.concat " " [ channel.name; channel.topic; channel.purpose ]) query)
                            !channels)) );
                ])
            (Tool.given arguments "query"));
    };
    {
      name = "slack_read_channel";
      about = "A channel's messages, newest first.";
      access = Tool.Reads;
      fields =
        [
          Tool.required "channel_id" `String "Channel id (C…, G…, D…)";
          Tool.optional "limit" `Integer "How many messages";
          Tool.optional "cursor" `String "Pagination cursor";
          Tool.optional "latest" `String "Upper timestamp bound";
          Tool.optional "oldest" `String "Lower timestamp bound";
          Tool.optional "response_format" (`Choice [ "detailed"; "concise" ]) "Detail";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun (channel : World.Slack.channel) ->
              let newest = List.rev channel.messages in
              let limit = Tool.number arguments "limit" ~default:50 in
              `Assoc
                [
                  ("channel", summary channel);
                  ("messages", `List (List.map message (List.filteri (fun i _ -> i < limit) newest)));
                  ("has_more", `Bool (List.length newest > limit));
                ])
            (channel arguments));
    };
    {
      name = "slack_read_thread";
      about = "A thread: its parent message, then the replies oldest first.";
      access = Tool.Reads;
      fields =
        [
          Tool.required "channel_id" `String "Channel of the thread";
          Tool.required "message_ts" `String "Timestamp of the parent message";
          Tool.optional "limit" `Integer "How many replies";
          Tool.optional "cursor" `String "Pagination cursor";
          Tool.optional "response_format" (`Choice [ "detailed"; "concise" ]) "Detail";
        ];
      run =
        (fun arguments ->
          Result.bind (channel arguments) (fun (channel : World.Slack.channel) ->
              Result.bind (Tool.given arguments "message_ts") (fun ts ->
                  Option.to_result ~none:(Tool.unknown "message" (`String ts))
                    (Option.map
                       (fun (parent : World.Slack.message) ->
                         `Assoc [ ("channel", summary channel); ("messages", `List (message parent :: List.map (reply ts) parent.replies)) ])
                       (List.find_opt (fun (message : World.Slack.message) -> message.post.ts = ts) channel.messages)))));
    };
    {
      name = "slack_search_public";
      about = "Messages in public channels that match the query, newest first.";
      access = Tool.Reads;
      fields = search_fields;
      run = search (fun channel -> channel.visibility = World.Slack.Public);
    };
    {
      name = "slack_search_public_and_private";
      about = "Messages in public and private channels the person is in that match the query, newest first.";
      access = Tool.Reads;
      fields = search_fields;
      run = search (fun _ -> true);
    };
    {
      name = "slack_search_users";
      about = "People and apps whose name, handle, title or email matches the query.";
      access = Tool.Reads;
      fields =
        [
          Tool.required "query" `String "Name, email or title";
          Tool.optional "limit" `Integer "How many users";
          Tool.optional "cursor" `String "Pagination cursor";
          Tool.optional "response_format" (`Choice [ "detailed"; "concise" ]) "Detail";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun query ->
              `Assoc
                [
                  ( "users",
                    `List
                      (List.map profile
                         (List.filter
                            (fun (user : World.Slack.user) -> contains ~within:(String.concat " " [ user.handle; user.real_name; user.title; user.email ]) query)
                            users)) );
                ])
            (Tool.given arguments "query"));
    };
    {
      name = "slack_read_user_profile";
      about = "A user's profile: name, title, email, time zone and status; the person's own without user_id.";
      access = Tool.Reads;
      fields =
        [
          Tool.optional "user_id" `String "User id, e.g. U01";
          Tool.optional "include_locale" `Boolean "Locale fields";
          Tool.optional "response_format" (`Choice [ "detailed"; "concise" ]) "Detail";
        ];
      run =
        (fun arguments ->
          let id = Option.value ~default:me (Tool.text arguments "user_id") in
          Option.to_result ~none:(Tool.unknown "user" (`String id))
            (Option.map (fun user -> `Assoc [ ("user", profile user) ]) (List.find_opt (fun (user : World.Slack.user) -> user.id = id) users)));
    };
    {
      name = "slack_send_message";
      about = "Send a message to a channel, or reply in a thread with thread_ts.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "channel_id" `String "Channel id";
          Tool.required "message" `String "Message text, Slack markdown";
          Tool.optional "thread_ts" `String "Parent message timestamp, to reply in its thread";
          Tool.optional "reply_broadcast" `Boolean "Also send the thread reply to the channel";
          Tool.optional "draft_id" `String "A draft this message sends and removes";
        ];
      run =
        (fun arguments ->
          outgoing arguments (fun channel text thread ->
              let post = { World.Slack.ts = now (); user = me; text; reactions = [] } in
              posted channel post thread;
              drafts := List.filter (fun (id, _, _) -> Some id <> Tool.text arguments "draft_id") !drafts;
              Ok
                (`Assoc
                   [
                     ("ok", `Bool true);
                     ("channel", `String channel.id);
                     ("ts", `String post.ts);
                     ("message", match thread with `Channel -> message { post; replies = [] } | `Thread (parent, _) -> reply parent post);
                   ])));
    };
    {
      name = "slack_send_message_draft";
      about = "Save a message as a draft in a channel or thread without sending it.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "channel_id" `String "Channel id";
          Tool.required "message" `String "Draft text";
          Tool.optional "thread_ts" `String "Parent message timestamp";
        ];
      run =
        (fun arguments ->
          outgoing arguments (fun channel text _ ->
              let id = Printf.sprintf "Dr%02d" (List.length !drafts + 1) in
              drafts := !drafts @ [ (id, channel.id, text) ];
              Ok (`Assoc [ ("ok", `Bool true); ("draft_id", `String id); ("channel", `String channel.id) ])));
    };
    {
      name = "slack_schedule_message";
      about = "Schedule a message for a later time.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "channel_id" `String "Channel id";
          Tool.required "message" `String "Message text";
          Tool.required "post_at" `Integer "Unix time in the future";
          Tool.optional "thread_ts" `String "Parent message timestamp";
          Tool.optional "reply_broadcast" `Boolean "Also send the thread reply to the channel";
          Tool.optional "draft_id" `String "A draft to remove once scheduled";
        ];
      run =
        (fun arguments ->
          outgoing arguments (fun channel text _ ->
              Result.map
                (fun at ->
                  let id = Printf.sprintf "Q%02d" (List.length !scheduled + 1) in
                  scheduled := !scheduled @ [ (id, channel.id, text, at) ];
                  `Assoc [ ("ok", `Bool true); ("scheduled_message_id", `String id); ("channel", `String channel.id); ("post_at", `Int at) ])
                (Tool.given_number arguments "post_at")));
    };
  ]

let listed arguments key =
  match Yojson.Safe.Util.member key arguments with
  | `List values -> List.filter_map Yojson.Safe.Util.to_string_option values
  | `String value -> List.filter (fun part -> part <> "") (List.map String.trim (String.split_on_char ',' value))
  | _ -> []

let paged arguments ~default values = List.filteri (fun i _ -> i < Tool.number arguments "pageSize" ~default) values

let gdrive { World.Gdrive.me; files } =
  let files = ref files in
  let file (file : World.Gdrive.file) =
    `Assoc
      [
        ("id", `String file.id);
        ("title", `String file.title);
        ("parentId", `String file.parent);
        ("mimeType", `String file.mime);
        ("fileSize", `String (string_of_int (String.length file.content)));
        ("description", `String file.description);
        ("contentSnippet", `String (if String.length file.content > 120 then String.sub file.content 0 120 else file.content));
        ("viewUrl", `String ("https://drive.google.com/file/d/" ^ file.id ^ "/view"));
        ("createdTime", `String file.created);
        ("modifiedTime", `String file.modified);
        ("owner", `String file.owner);
        ("canAddChildren", `Bool (file.mime = "application/vnd.google-apps.folder"));
      ]
  in
  let found arguments =
    Result.bind (Tool.given arguments "fileId") (fun id ->
        Option.to_result ~none:(Tool.unknown "file" (`String id)) (List.find_opt (fun (file : World.Gdrive.file) -> file.id = id) !files))
  in
  let clause = Str.regexp "^ *\\([A-Za-z]+\\) +\\(contains\\|!=\\|=\\) +'\\(.*\\)' *$" in
  [
    {
      Tool.name = "search_files";
      about =
        "Drive files that match a query of clauses joined by and: title contains 'x', fullText contains 'x', mimeType = 'x', parentId = 'folder id' ('root' for My Drive), owner = 'email' ('me' for the person).";
      access = Tool.Reads;
      fields =
        [
          Tool.required "query" `String "For example: parentId = 'root' and title contains 'plan'";
          Tool.optional "pageSize" `Integer "How many files";
          Tool.optional "pageToken" `String "Pagination token";
          Tool.optional "excludeContentSnippets" `Boolean "Leave contentSnippet out";
        ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "query") (fun query ->
              let keeps =
                List.fold_left
                  (fun keeps part ->
                    Result.bind keeps (fun keeps ->
                        if Str.string_match clause part 0 then
                          let term = Str.matched_group 1 part and operator = Str.matched_group 2 part and value = Str.matched_group 3 part in
                          let test (file : World.Gdrive.file) =
                            let compared actual = match operator with "contains" -> contains ~within:actual value | "=" -> actual = value | _ -> actual <> value in
                            match term with
                            | "title" -> compared file.title
                            | "fullText" -> compared (file.title ^ " " ^ file.content)
                            | "mimeType" -> compared file.mime
                            | "parentId" -> compared file.parent
                            | "owner" -> compared (if value = "me" && file.owner = me then "me" else file.owner)
                            | _ -> true
                          in
                          Ok (fun file -> keeps file && test file)
                        else Error { Tool.code = "invalid_query"; id = `String part; text = "Cannot read the clause " ^ part })
                    )
                  (Ok (fun _ -> true))
                  (Str.split (Str.regexp_case_fold " +and +") query)
              in
              Result.map (fun keeps -> `Assoc [ ("files", `List (List.map file (paged arguments ~default:50 (List.filter keeps !files)))) ]) keeps));
    };
    {
      name = "list_recent_files";
      about = "The person's files, most recently changed first.";
      access = Tool.Reads;
      fields =
        [
          Tool.optional "orderBy" (`Choice [ "recency"; "lastModified"; "lastModifiedByMe" ]) "Sort order";
          Tool.optional "pageSize" `Integer "How many files, 10 by default";
          Tool.optional "pageToken" `String "Pagination token";
          Tool.optional "excludeContentSnippets" `Boolean "Leave contentSnippet out";
        ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "files",
                   `List
                     (List.map file
                        (paged arguments ~default:10
                           (List.sort
                              (fun (a : World.Gdrive.file) (b : World.Gdrive.file) -> compare b.modified a.modified)
                              (List.filter (fun (file : World.Gdrive.file) -> file.mime <> "application/vnd.google-apps.folder") !files)))) );
               ]));
    };
    {
      name = "get_file_metadata";
      about = "One file's metadata.";
      access = Tool.Reads;
      fields = [ Tool.required "fileId" `String "File id"; Tool.optional "excludeContentSnippets" `Boolean "Leave contentSnippet out" ];
      run = (fun arguments -> Result.map file (found arguments));
    };
    {
      name = "read_file_content";
      about = "A file's content as text (spreadsheets as CSV).";
      access = Tool.Reads;
      fields = [ Tool.required "fileId" `String "File id"; Tool.optional "includeComments" `Boolean "Inline the comments" ];
      run =
        (fun arguments ->
          Result.map
            (fun (file : World.Gdrive.file) ->
              `Assoc [ ("fileContent", `String file.content); ("contentAnchoredComments", `List []); ("unanchoredComments", `List []) ])
            (found arguments));
    };
    {
      name = "get_file_permissions";
      about = "Who a file is shared with.";
      access = Tool.Reads;
      fields = [ Tool.required "fileId" `String "File id" ];
      run =
        (fun arguments ->
          Result.map
            (fun (file : World.Gdrive.file) ->
              `Assoc
                [
                  ( "permissions",
                    `List
                      (List.map
                         (fun (permission : World.Gdrive.permission) ->
                           `Assoc
                             [
                               ("role", `String permission.role);
                               ("type", `String permission.kind);
                               ("displayName", `String permission.name);
                               ("emailAddress", `String permission.email);
                             ])
                         file.shared) );
                ])
            (found arguments));
    };
    {
      name = "create_file";
      about = "Create a file in Drive from text content.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "title" `String "File title";
          Tool.optional "textContent" `String "UTF-8 text content";
          Tool.optional "contentMimeType" `String "MIME type of the content, e.g. text/plain";
          Tool.optional "parentId" `String "Folder id; My Drive by default";
          Tool.optional "disableConversionToGoogleType" `Boolean "Keep the content's MIME type";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun title ->
              let created =
                {
                  World.Gdrive.id = Printf.sprintf "n%d" (List.length !files + 1);
                  title;
                  parent = Option.value ~default:"root" (Tool.text arguments "parentId");
                  mime =
                    Tool.flag arguments "disableConversionToGoogleType"
                      ~set:(Option.value ~default:"text/plain" (Tool.text arguments "contentMimeType"))
                      ~unset:"application/vnd.google-apps.document";
                  owner = me;
                  created = "2026-11-18T12:00:00Z";
                  modified = "2026-11-18T12:00:00Z";
                  description = "";
                  content = Option.value ~default:"" (Tool.text arguments "textContent");
                  shared = [ { role = "owner"; kind = "user"; name = "Me"; email = me } ];
                }
              in
              files := !files @ [ created ];
              file created)
            (Tool.given arguments "title"));
    };
  ]

let gmail { World.Gmail.labels; threads; _ } =
  let threads = ref threads and drafts = ref [] in
  let message (message : World.Gmail.message) =
    `Assoc
      [
        ("id", `String message.id);
        ("snippet", `String message.body);
        ("subject", `String message.subject);
        ("sender", `String message.sender);
        ("toRecipients", strings message.recipients);
        ("ccRecipients", strings message.cc);
        ("date", `String (String.map (fun c -> if c = ' ' then 'T' else c) message.date));
        ("plaintextBody", `String message.body);
        ("labelIds", strings message.labels);
      ]
  in
  let thread (thread : World.Gmail.thread) = `Assoc [ ("id", `String thread.id); ("messages", `List (List.map message thread.messages)) ] in
  let latest (thread : World.Gmail.thread) = List.fold_left (fun top (message : World.Gmail.message) -> max top message.date) "" thread.messages in
  let draft (id, thread, recipients, cc, subject, body) =
    `Assoc
      [
        ("id", `String id);
        ("threadId", `String thread);
        ("subject", `String subject);
        ("toRecipients", strings recipients);
        ("ccRecipients", strings cc);
        ("bccRecipients", `List []);
        ("date", `String "2026-11-18");
        ("plaintextBody", `String body);
      ]
  in
  let relabelled name ~about change =
    {
      Tool.name;
      about;
      access = Tool.Changes;
      fields = [ Tool.required "threadId" `String "Thread id"; Tool.required "labelIds" `Strings "Label ids, e.g. INBOX, UNREAD, STARRED or a user label's id" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "threadId") (fun id ->
              Option.to_result ~none:(Tool.unknown "thread" (`String id))
                (Option.map
                   (fun (found : World.Gmail.thread) ->
                     let changed =
                       { found with messages = List.map (fun (message : World.Gmail.message) -> { message with labels = change (listed arguments "labelIds") message.labels }) found.messages }
                     in
                     threads := List.map (fun (other : World.Gmail.thread) -> if other.id = id then changed else other) !threads;
                     `Assoc [])
                   (List.find_opt (fun (thread : World.Gmail.thread) -> thread.id = id) !threads))));
    }
  in
  [
    {
      Tool.name = "search_threads";
      about = "Threads that match a Gmail query (label:, in:, is:unread, is:starred, from:, subject:, words), newest first.";
      access = Tool.Reads;
      fields =
        [
          Tool.optional "query" `String "Gmail search syntax; every thread but spam and trash without it";
          Tool.optional "pageSize" `Integer "How many threads, 20 by default";
          Tool.optional "pageToken" `String "Pagination token";
          Tool.optional "includeTrash" `Boolean "Trash too";
          Tool.optional "view" (`Choice [ "THREAD_VIEW_MINIMAL"; "THREAD_VIEW_METADATA_ONLY" ]) "Which fields come back";
        ];
      run =
        (fun arguments ->
          let words = List.filter (fun word -> word <> "") (String.split_on_char ' ' (Option.value ~default:"" (Tool.text arguments "query"))) in
          let labelled wanted (message : World.Gmail.message) =
            List.exists
              (fun id ->
                String.lowercase_ascii id = String.lowercase_ascii wanted
                || List.exists (fun (label : World.Gmail.label) -> label.id = id && String.lowercase_ascii label.name = String.lowercase_ascii wanted) labels)
              message.labels
          in
          let matches (message : World.Gmail.message) word =
            match String.index_opt word ':' with
            | Some at -> (
                let value = Str.string_after word (at + 1) in
                match String.sub word 0 at with
                | "label" -> labelled value message
                | "in" -> labelled (match value with "drafts" -> "DRAFT" | other -> other) message
                | "is" -> labelled value message
                | "from" -> contains ~within:message.sender value
                | "subject" -> contains ~within:message.subject value
                | _ -> true)
            | None -> contains ~within:(String.concat " " [ message.sender; message.subject; message.body ]) word
          in
          let found =
            List.filter (fun (thread : World.Gmail.thread) -> List.for_all (fun word -> List.exists (fun message -> matches message word) thread.messages) words) !threads
            |> List.sort (fun a b -> compare (latest b) (latest a))
          in
          Ok (`Assoc [ ("threads", `List (List.map thread (paged arguments ~default:20 found))); ("resultCountEstimate", `String (string_of_int (List.length found))) ]));
    };
    {
      name = "get_thread";
      about = "One thread with its messages, oldest first.";
      access = Tool.Reads;
      fields =
        [
          Tool.required "threadId" `String "Thread id";
          Tool.optional "messageFormat" (`Choice [ "MINIMAL"; "FULL_CONTENT"; "METADATA_ONLY" ]) "How much of each message";
        ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "threadId") (fun id ->
              Option.to_result ~none:(Tool.unknown "thread" (`String id)) (Option.map thread (List.find_opt (fun (thread : World.Gmail.thread) -> thread.id = id) !threads))));
    };
    {
      name = "list_labels";
      about = "The mailbox's labels with their thread counts.";
      access = Tool.Reads;
      fields = [ Tool.optional "pageSize" `Integer "How many labels"; Tool.optional "pageToken" `String "Pagination token" ];
      run =
        (fun _ ->
          let count wanted =
            List.length
              (List.filter (fun (thread : World.Gmail.thread) -> List.exists (fun (message : World.Gmail.message) -> List.for_all (fun id -> List.mem id message.labels) wanted) thread.messages) !threads)
          in
          Ok
            (`Assoc
               [
                 ( "labels",
                   `List
                     (List.map
                        (fun (label : World.Gmail.label) ->
                          `Assoc
                            [
                              ("labelId", `String label.id);
                              ("name", `String label.name);
                              ("threadsTotal", `Int (if label.id = "DRAFT" then List.length !drafts else count [ label.id ]));
                              ("threadsUnread", `Int (count [ label.id; "UNREAD" ]));
                            ])
                        labels) );
               ]));
    };
    {
      name = "list_drafts";
      about = "Drafts, newest first.";
      access = Tool.Reads;
      fields =
        [
          Tool.optional "pageSize" `Integer "How many drafts";
          Tool.optional "pageToken" `String "Pagination token";
          Tool.optional "query" `String "Gmail search syntax";
          Tool.optional "view" (`Choice [ "DRAFT_VIEW_METADATA_ONLY"; "DRAFT_VIEW_FULL" ]) "Which fields come back";
        ];
      run = (fun arguments -> Ok (`Assoc [ ("drafts", `List (List.map draft (paged arguments ~default:20 (List.rev !drafts)))) ]));
    };
    {
      name = "create_draft";
      about = "Save a draft: a new message, or a reply with replyToMessageId. The person sends it from Gmail.";
      access = Tool.Changes;
      fields =
        [
          Tool.optional "to" `Strings "Recipient addresses";
          Tool.optional "cc" `Strings "Cc addresses";
          Tool.optional "bcc" `Strings "Bcc addresses";
          Tool.optional "subject" `String "Subject";
          Tool.optional "body" `String "Plain text";
          Tool.optional "htmlBody" `String "HTML";
          Tool.optional "replyToMessageId" `String "The message this draft replies to";
        ];
      run =
        (fun arguments ->
          let replied =
            Option.fold ~none:(Ok None)
              ~some:(fun id ->
                Option.to_result ~none:(Tool.unknown "message" (`String id))
                  (List.find_map
                     (fun (thread : World.Gmail.thread) ->
                       Option.map (fun message -> Some (thread, message)) (List.find_opt (fun (message : World.Gmail.message) -> message.id = id) thread.messages))
                     !threads))
              (Tool.text arguments "replyToMessageId")
          in
          Result.map
            (fun replied ->
              let subject =
                Option.value
                  ~default:(Option.fold ~none:"" ~some:(fun (_, (message : World.Gmail.message)) -> if String.starts_with ~prefix:"Re: " message.subject then message.subject else "Re: " ^ message.subject) replied)
                  (Tool.text arguments "subject")
              in
              let recipients =
                match (listed arguments "to", replied) with [], Some (_, (message : World.Gmail.message)) -> [ message.sender ] | given, _ -> given
              in
              let saved =
                ( Printf.sprintf "r%d" (List.length !drafts + 1),
                  Option.fold ~none:"" ~some:(fun ((thread : World.Gmail.thread), _) -> thread.id) replied,
                  recipients,
                  listed arguments "cc",
                  subject,
                  Option.value ~default:"" (Tool.text arguments "body") )
              in
              drafts := !drafts @ [ saved ];
              draft saved)
            replied);
    };
    relabelled "label_thread" ~about:"Add labels to every message of a thread (STARRED to star it, UNREAD to mark it unread)." (fun added current ->
        current @ List.filter (fun id -> not (List.mem id current)) added);
    relabelled "unlabel_thread" ~about:"Remove labels from a thread (INBOX to archive it, UNREAD to mark it read)." (fun removed current ->
        List.filter (fun id -> not (List.mem id removed)) current);
  ]

let calendar { World.Calendar.me; time_zone; calendars = primary, others; events } =
  let events = ref events in
  let response = function
    | World.Calendar.Needs_action -> "needsAction"
    | Accepted -> "accepted"
    | Tentative -> "tentative"
    | Declined -> "declined"
  in
  let event (event : World.Calendar.event) =
    let moment at = `Assoc [ ("dateTime", `String at); ("timeZone", `String time_zone) ] in
    let named email =
      Option.fold ~none:email ~some:(fun (attendee : World.Calendar.attendee) -> attendee.name) (List.find_opt (fun (attendee : World.Calendar.attendee) -> attendee.email = email) event.attendees)
    in
    `Assoc
      [
        ("id", `String event.id);
        ("status", `String "confirmed");
        ("htmlLink", `String ("https://calendar.google.com/calendar/event?eid=" ^ event.id));
        ("summary", `String event.summary);
        ("description", `String event.description);
        ("location", `String event.location);
        ("organizer", `Assoc [ ("email", `String event.organizer); ("displayName", `String (named event.organizer)); ("self", `Bool (event.organizer = me)) ]);
        ("start", moment event.start);
        ("end", moment event.finish);
        ( "attendees",
          `List
            (List.map
               (fun (attendee : World.Calendar.attendee) ->
                 `Assoc
                   [
                     ("email", `String attendee.email);
                     ("displayName", `String attendee.name);
                     ("organizer", `Bool (attendee.email = event.organizer));
                     ("self", `Bool (attendee.email = me));
                     ("responseStatus", `String (response attendee.response));
                   ])
               event.attendees) );
        ("conferenceUrl", `String event.conference);
        ("eventType", `String "DEFAULT");
      ]
  in
  let found arguments =
    Result.bind (Tool.given arguments "eventId") (fun id ->
        Option.to_result ~none:(Tool.unknown "event" (`String id)) (List.find_opt (fun (event : World.Calendar.event) -> event.id = id) !events))
  in
  let replaced (changed : World.Calendar.event) =
    events := List.map (fun (other : World.Calendar.event) -> if other.id = changed.id then changed else other) !events;
    event changed
  in
  let local time = if String.length time >= 19 then String.sub time 0 19 else if String.length time = 16 then time ^ ":00" else time in
  let which = Tool.optional "calendarId" `String "Calendar id (an email address); the primary calendar by default" in
  let notify = Tool.optional "notificationLevel" (`Choice [ "NONE"; "EXTERNAL_ONLY"; "ALL" ]) "Who gets an email about it" in
  [
    {
      Tool.name = "list_calendars";
      about = "The calendars the person sees.";
      access = Tool.Reads;
      fields = [ Tool.optional "pageSize" `Integer "How many calendars"; Tool.optional "pageToken" `String "Pagination token" ];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "calendars",
                   `List
                     (List.map
                        (fun (calendar : World.Calendar.calendar) ->
                          `Assoc
                            [ ("id", `String calendar.id); ("summary", `String calendar.summary); ("description", `String calendar.description); ("timeZone", `String time_zone) ])
                        (primary :: others)) );
               ]));
    };
    {
      name = "list_events";
      about = "Events of a calendar between startTime and endTime, by start time.";
      access = Tool.Reads;
      fields =
        [
          which;
          Tool.optional "startTime" `String "Lower bound, ISO 8601";
          Tool.optional "endTime" `String "Upper bound, ISO 8601";
          Tool.optional "timeZone" `String "IANA zone of times given without one";
          Tool.optional "orderBy" (`Choice [ "default"; "startTime"; "startTimeDesc"; "lastModified" ]) "Sort order";
          Tool.optional "fullText" `String "Words in the title, description, location or attendees";
          Tool.optional "pageSize" `Integer "How many events, 100 by default";
          Tool.optional "pageToken" `String "Pagination token";
        ];
      run =
        (fun arguments ->
          let calendar = Option.value ~default:primary.id (Tool.text arguments "calendarId") in
          let within (event : World.Calendar.event) =
            (event.calendar = calendar || (calendar = "primary" && event.calendar = primary.id))
            && Option.fold ~none:true ~some:(fun from -> event.finish > local from) (Tool.text arguments "startTime")
            && Option.fold ~none:true ~some:(fun until -> event.start < local until) (Tool.text arguments "endTime")
            && Option.fold ~none:true
                 ~some:(fun words ->
                   contains
                     ~within:(String.concat " " ([ event.summary; event.description; event.location ] @ List.map (fun (attendee : World.Calendar.attendee) -> attendee.name) event.attendees))
                     words)
                 (Tool.text arguments "fullText")
          in
          let ordered = List.sort (fun (a : World.Calendar.event) (b : World.Calendar.event) -> compare a.start b.start) (List.filter within !events) in
          Ok
            (`Assoc
               [
                 ("summary", `String (Option.fold ~none:calendar ~some:(fun (found : World.Calendar.calendar) -> found.summary) (List.find_opt (fun (one : World.Calendar.calendar) -> one.id = calendar) (primary :: others))));
                 ("timeZone", `String time_zone);
                 ("accessRole", `String "owner");
                 ("events", `List (List.map event (paged arguments ~default:100 (match Tool.text arguments "orderBy" with Some "startTimeDesc" -> List.rev ordered | _ -> ordered))));
               ]));
    };
    {
      name = "get_event";
      about = "One event with its attendees.";
      access = Tool.Reads;
      fields = [ Tool.required "eventId" `String "Event id"; which ];
      run = (fun arguments -> Result.map event (found arguments));
    };
    {
      name = "create_event";
      about = "Create an event and invite its attendees.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "summary" `String "Title";
          Tool.required "startTime" `String "Start, ISO 8601, e.g. 2026-11-19T12:00:00";
          Tool.required "endTime" `String "End, ISO 8601";
          Tool.optional "attendees" `Objects "Attendees, each {email}";
          Tool.optional "description" `String "Description";
          Tool.optional "location" `String "Location";
          Tool.optional "addGoogleMeetUrl" `Boolean "Add a Google Meet link";
          Tool.optional "timeZone" `String "IANA zone";
          which;
          notify;
        ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "summary") (fun summary ->
              Result.bind (Tool.given arguments "startTime") (fun start ->
                  Result.map
                    (fun finish ->
                      let id = Printf.sprintf "ev%02d" (List.length !events + 1) in
                      let invited =
                        match Yojson.Safe.Util.member "attendees" arguments with
                        | `List guests ->
                            List.filter_map
                              (fun guest ->
                                Option.map
                                  (fun email ->
                                    {
                                      World.Calendar.email;
                                      name = String.capitalize_ascii (List.hd (String.split_on_char '@' email));
                                      response = World.Calendar.Needs_action;
                                    })
                                  (Tool.text guest "email"))
                              guests
                        | _ -> []
                      in
                      let created =
                        {
                          World.Calendar.id;
                          calendar = (match Tool.text arguments "calendarId" with None | Some "primary" -> primary.id | Some other -> other);
                          summary;
                          description = Option.value ~default:"" (Tool.text arguments "description");
                          location = Option.value ~default:"" (Tool.text arguments "location");
                          start = local start;
                          finish = local finish;
                          organizer = me;
                          attendees = { email = me; name = primary.summary; response = World.Calendar.Accepted } :: invited;
                          conference = Tool.flag arguments "addGoogleMeetUrl" ~set:("https://meet.google.com/tea-" ^ id) ~unset:"";
                        }
                      in
                      events := !events @ [ created ];
                      event created)
                    (Tool.given arguments "endTime"))));
    };
    {
      name = "update_event";
      about = "Change an event's title, time, place or description.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "eventId" `String "Event id";
          Tool.optional "summary" `String "Title";
          Tool.optional "startTime" `String "Start, ISO 8601";
          Tool.optional "endTime" `String "End, ISO 8601";
          Tool.optional "description" `String "Description";
          Tool.optional "location" `String "Location";
          which;
          notify;
        ];
      run =
        (fun arguments ->
          Result.map
            (fun (found : World.Calendar.event) ->
              let text key current = Option.value ~default:current (Tool.text arguments key) in
              replaced
                {
                  found with
                  summary = text "summary" found.summary;
                  description = text "description" found.description;
                  location = text "location" found.location;
                  start = local (text "startTime" found.start);
                  finish = local (text "endTime" found.finish);
                })
            (found arguments));
    };
    {
      name = "delete_event";
      about = "Delete an event.";
      access = Tool.Changes;
      fields = [ Tool.required "eventId" `String "Event id"; which; notify ];
      run =
        (fun arguments ->
          Result.map
            (fun (found : World.Calendar.event) ->
              events := List.filter (fun (other : World.Calendar.event) -> other.id <> found.id) !events;
              match event found with `Assoc fields -> `Assoc (("status", `String "cancelled") :: List.remove_assoc "status" fields) | other -> other)
            (found arguments));
    };
    {
      name = "respond_to_event";
      about = "Answer an invitation: accepted, tentative or declined.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "eventId" `String "Event id";
          Tool.required "responseStatus" (`Choice [ "accepted"; "tentative"; "declined" ]) "The answer";
          Tool.optional "responseComment" `String "A comment for the organizer";
          which;
          notify;
        ];
      run =
        (fun arguments ->
          Result.bind (found arguments) (fun (found : World.Calendar.event) ->
              Result.bind (Tool.given arguments "responseStatus") (fun status ->
                  Result.map
                    (fun answer ->
                      replaced
                        {
                          found with
                          attendees =
                            List.map (fun (attendee : World.Calendar.attendee) -> if attendee.email = me then { attendee with response = answer } else attendee) found.attendees;
                        })
                    (match status with
                    | "accepted" -> Ok World.Calendar.Accepted
                    | "tentative" -> Ok World.Calendar.Tentative
                    | "declined" -> Ok World.Calendar.Declined
                    | other -> Error { Tool.code = "invalid_response"; id = `String other; text = "No response status " ^ other }))));
    };
  ]

let zoom { World.Zoom.meetings } =
  let between arguments (meeting : World.Zoom.meeting) =
    Option.fold ~none:true ~some:(fun from -> String.sub meeting.start 0 10 >= String.sub (from ^ "          ") 0 10) (Tool.text arguments "from")
    && Option.fold ~none:true ~some:(fun until -> String.sub meeting.start 0 10 <= String.sub (until ^ "          ") 0 10) (Tool.text arguments "to")
  in
  let fields (meeting : World.Zoom.meeting) =
    [
      ("id", `Int meeting.id);
      ("uuid", `String (Printf.sprintf "uuid-%d" meeting.id));
      ("topic", `String meeting.topic);
      ("start_time", `String meeting.start);
      ("duration", `Int meeting.minutes);
      ("host", `String meeting.host);
      ("agenda", `String meeting.agenda);
      ("join_url", `String ("https://zoom.us/j/" ^ string_of_int meeting.id));
    ]
  in
  let summary (recap : World.Zoom.recap) = `Assoc [ ("overview", `String recap.summary); ("next_steps", strings recap.next_steps) ] in
  let play (meeting : World.Zoom.meeting) = `String (Printf.sprintf "https://zoom.us/rec/play/%d" meeting.id) in
  let found arguments =
    let id =
      match Yojson.Safe.Util.member "meetingId" arguments with
      | `Int id -> Ok (string_of_int id)
      | `String id -> Ok id
      | _ -> Tool.given arguments "meetingId"
    in
    Result.bind id (fun id ->
        Option.to_result ~none:(Tool.unknown "meeting" (`String id))
          (List.find_opt (fun (meeting : World.Zoom.meeting) -> string_of_int meeting.id = id || Printf.sprintf "uuid-%d" meeting.id = id) meetings))
  in
  let paging = [ Tool.optional "page_size" `Integer "How many results"; Tool.optional "next_page_token" `String "Pagination token" ] in
  [
    {
      Tool.name = "search_meetings";
      about = "Meetings the person hosts or attends, past and upcoming, that match the words; past ones carry their AI summary.";
      access = Tool.Reads;
      fields =
        [
          Tool.optional "q" `String "Search words";
          Tool.optional "from" `String "Start date or time, UTC";
          Tool.optional "to" `String "End date or time, UTC";
          Tool.optional "include_zoom_my_notes" `Boolean "My Notes too";
        ]
        @ paging;
      run =
        (fun arguments ->
          let words = Option.value ~default:"" (Tool.text arguments "q") in
          Ok
            (`Assoc
               [
                 ( "meetings",
                   `List
                     (List.filter_map
                        (fun (meeting : World.Zoom.meeting) ->
                          let recap = Option.fold ~none:"" ~some:(fun (recap : World.Zoom.recap) -> recap.summary) meeting.recap in
                          if between arguments meeting && contains ~within:(String.concat " " [ meeting.topic; meeting.agenda; recap ]) words then
                            Some (`Assoc (fields meeting @ [ ("summary", `String recap); ("has_recording", `Bool (Option.is_some meeting.recap)) ]))
                          else None)
                        meetings) );
               ]));
    };
    {
      name = "get_meeting_assets";
      about = "What a meeting left behind: its AI summary, next steps, recordings and linked documents.";
      access = Tool.Reads;
      fields = [ Tool.required "meetingId" `String "Meeting number or UUID" ];
      run =
        (fun arguments ->
          Result.map
            (fun (meeting : World.Zoom.meeting) ->
              `Assoc
                (fields meeting
                @ Option.fold
                    ~none:[ ("recordings", `List []); ("documents", `List []) ]
                    ~some:(fun recap ->
                      [
                        ("summary", summary recap);
                        ("recordings", `List [ `Assoc [ ("recording_type", `String "shared_screen_with_speaker_view"); ("play_url", play meeting) ] ]);
                        ("documents", `List []);
                      ])
                    meeting.recap))
            (found arguments));
    };
    {
      name = "recordings_list";
      about = "Cloud recordings of the person's meetings, newest first.";
      access = Tool.Reads;
      fields =
        [
          Tool.optional "from" `String "Start date";
          Tool.optional "to" `String "End date";
          Tool.optional "meeting_id" `Integer "Only this meeting number";
          Tool.optional "trash" `Boolean "Trashed recordings";
        ]
        @ paging;
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "meetings",
                   `List
                     (List.rev
                        (List.filter_map
                           (fun (meeting : World.Zoom.meeting) ->
                             Option.bind meeting.recap (fun _ ->
                                 if between arguments meeting then Some (`Assoc (fields meeting @ [ ("recording_count", `Int 1); ("share_url", play meeting) ])) else None))
                           meetings)) );
               ]));
    };
    {
      name = "get_recording_resource";
      about = "A recording's resources: the summary, next steps, the transcript timeline and the play link.";
      access = Tool.Reads;
      fields =
        [
          Tool.required "meetingId" `String "Meeting UUID or number";
          Tool.optional "types" `String "Which resources: summary, transcript, play_url";
          Tool.optional "clip_num" `Integer "Clip of the recording";
          Tool.optional "play_time" `Integer "Playback position";
        ];
      run =
        (fun arguments ->
          Result.bind (found arguments) (fun (meeting : World.Zoom.meeting) ->
              Option.to_result ~none:(Tool.unknown "recording" (`Int meeting.id))
                (Option.map
                   (fun (recap : World.Zoom.recap) ->
                     `Assoc
                       (fields meeting
                       @ [
                           ("play_url", play meeting);
                           ("summary", summary recap);
                           ( "transcript",
                             `List
                               (List.map
                                  (fun (line : World.Zoom.line) -> `Assoc [ ("ts", `String line.at); ("speaker", `String line.speaker); ("text", `String line.text) ])
                                  recap.transcript) );
                         ]))
                   meeting.recap)));
    };
  ]

let discord { World.Discord.guild; server; me; members; channels } =
  let channels = ref channels and sent = ref 0 in
  let named id = Option.fold ~none:id ~some:(fun (member : World.Discord.member) -> member.name) (List.find_opt (fun (member : World.Discord.member) -> member.id = id) members) in
  let message (message : World.Discord.message) =
    `Assoc
      [
        ("id", `String message.id);
        ("content", `String message.content);
        ("author", `Assoc [ ("id", `String message.author); ("username", `String (named message.author)); ("bot", `Bool (message.author = me)) ]);
        ("timestamp", `String message.timestamp);
        ("reactions", `List (List.map (fun (emoji, count) -> `Assoc [ ("emoji", `String emoji); ("count", `Int count) ]) message.reactions));
      ]
  in
  let channel arguments =
    Result.bind (Tool.given arguments "channelId") (fun id ->
        Option.to_result ~none:(Tool.unknown "channel" (`String id)) (List.find_opt (fun (channel : World.Discord.channel) -> channel.id = id) !channels))
  in
  let kept (changed : World.Discord.channel) = channels := List.map (fun (other : World.Discord.channel) -> if other.id = changed.id then changed else other) !channels in
  let on_message arguments change =
    Result.bind (channel arguments) (fun (channel : World.Discord.channel) ->
        Result.bind (Tool.given arguments "messageId") (fun id ->
            Option.to_result ~none:(Tool.unknown "message" (`String id))
              (Option.map
                 (fun found ->
                   let changed = change found in
                   kept { channel with messages = List.concat_map (fun (other : World.Discord.message) -> if other.id = id then Option.to_list changed else [ other ]) channel.messages };
                   `Assoc [ ("success", `Bool true); ("messageId", `String id) ])
                 (List.find_opt (fun (message : World.Discord.message) -> message.id = id) channel.messages))))
  in
  let guilded arguments k =
    Result.bind (Tool.given arguments "guildId") (fun id -> if id = guild then Ok (k ()) else Error (Tool.unknown "server" (`String id)))
  in
  let reacting = [ Tool.required "channelId" `String "Channel id"; Tool.required "messageId" `String "Message id"; Tool.required "emoji" `String "Emoji" ] in
  let reacted arguments step =
    Result.bind (Tool.given arguments "emoji") (fun emoji ->
        on_message arguments (fun (found : World.Discord.message) ->
            let count = step (Option.value ~default:0 (List.assoc_opt emoji found.reactions)) in
            let others = List.remove_assoc emoji found.reactions in
            Some { found with reactions = (if count > 0 then others @ [ (emoji, count) ] else others) }))
  in
  [
    {
      Tool.name = "discord_login";
      about = "Log in to Discord with the configured token.";
      access = Tool.Reads;
      fields = [ Tool.optional "token" `String "Bot token; the configured one by default" ];
      run = (fun _ -> Ok (`Assoc [ ("loggedIn", `Bool true); ("username", `String (named me)) ]));
    };
    {
      name = "discord_list_servers";
      about = "The servers the bot is in.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("servers", `List [ `Assoc [ ("id", `String guild); ("name", `String server); ("memberCount", `Int (List.length members)) ] ]) ]));
    };
    {
      name = "discord_get_server_info";
      about = "A server with its channels.";
      access = Tool.Reads;
      fields = [ Tool.required "guildId" `String "Server id" ];
      run =
        (fun arguments ->
          guilded arguments (fun () ->
              `Assoc
                [
                  ("id", `String guild);
                  ("name", `String server);
                  ("memberCount", `Int (List.length members));
                  ( "channels",
                    `List
                      (List.map
                         (fun (channel : World.Discord.channel) ->
                           `Assoc [ ("id", `String channel.id); ("name", `String channel.name); ("type", `String "text"); ("topic", `String channel.topic) ])
                         !channels) );
                ]));
    };
    {
      name = "discord_list_members";
      about = "A server's members with their roles.";
      access = Tool.Reads;
      fields = [ Tool.required "guildId" `String "Server id"; Tool.optional "limit" `Integer "How many members"; Tool.optional "after" `String "Member id to continue after" ];
      run =
        (fun arguments ->
          guilded arguments (fun () ->
              `Assoc
                [
                  ( "members",
                    `List
                      (List.map
                         (fun (member : World.Discord.member) ->
                           `Assoc [ ("id", `String member.id); ("username", `String member.name); ("roles", strings member.roles); ("bot", `Bool (member.id = me)) ])
                         members) );
                ]));
    };
    {
      name = "discord_read_messages";
      about = "A channel's latest messages, newest first.";
      access = Tool.Reads;
      fields =
        [
          Tool.required "channelId" `String "Channel id";
          Tool.optional "limit" `Integer "How many messages, 50 by default";
          Tool.optional "before" `String "Message id or ISO 8601 date";
          Tool.optional "after" `String "Message id or ISO 8601 date";
          Tool.optional "around" `String "Message id or ISO 8601 date";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun (channel : World.Discord.channel) ->
              let newest = List.filteri (fun i _ -> i < Tool.number arguments "limit" ~default:50) (List.rev channel.messages) in
              `Assoc [ ("channelId", `String channel.id); ("messageCount", `Int (List.length newest)); ("messages", `List (List.map message newest)) ])
            (channel arguments));
    };
    {
      name = "discord_search_messages";
      about = "Messages of a server whose text contains the words.";
      access = Tool.Reads;
      fields =
        [
          Tool.required "guildId" `String "Server id";
          Tool.optional "content" `String "Words to look for";
          Tool.optional "authorId" `String "Only this author";
          Tool.optional "channelId" `String "Only this channel";
          Tool.optional "limit" `Integer "How many messages";
        ];
      run =
        (fun arguments ->
          guilded arguments (fun () ->
              let words = Option.value ~default:"" (Tool.text arguments "content") in
              `Assoc
                [
                  ( "messages",
                    `List
                      (List.concat_map
                         (fun (channel : World.Discord.channel) ->
                           if Option.fold ~none:true ~some:(String.equal channel.id) (Tool.text arguments "channelId") then
                             List.filter_map
                               (fun (found : World.Discord.message) ->
                                 if contains ~within:found.content words && Option.fold ~none:true ~some:(String.equal found.author) (Tool.text arguments "authorId") then
                                   Some (match message found with `Assoc fields -> `Assoc (fields @ [ ("channelId", `String channel.id); ("channelName", `String channel.name) ]) | other -> other)
                                 else None)
                               channel.messages
                           else [])
                         !channels) );
                ]));
    };
    {
      name = "discord_send";
      about = "Send a message to a channel, optionally as a reply.";
      access = Tool.Changes;
      fields = [ Tool.required "channelId" `String "Channel id"; Tool.required "message" `String "Text"; Tool.optional "replyToMessageId" `String "The message to reply to" ];
      run =
        (fun arguments ->
          Result.bind (channel arguments) (fun (channel : World.Discord.channel) ->
              Result.map
                (fun content ->
                  incr sent;
                  let now = Unix.gmtime (Unix.time ()) in
                  let posted =
                    {
                      World.Discord.id = Printf.sprintf "s%d" !sent;
                      author = me;
                      content;
                      timestamp = Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (now.tm_year + 1900) (now.tm_mon + 1) now.tm_mday now.tm_hour now.tm_min now.tm_sec;
                      reactions = [];
                    }
                  in
                  kept { channel with messages = channel.messages @ [ posted ] };
                  `Assoc [ ("success", `Bool true); ("messageId", `String posted.id); ("channelId", `String channel.id) ])
                (Tool.given arguments "message")));
    };
    {
      name = "discord_add_reaction";
      about = "React to a message with an emoji.";
      access = Tool.Changes;
      fields = reacting;
      run = (fun arguments -> reacted arguments succ);
    };
    {
      name = "discord_remove_reaction";
      about = "Take a reaction off a message.";
      access = Tool.Changes;
      fields = reacting @ [ Tool.optional "userId" `String "Whose reaction; the bot's own by default" ];
      run = (fun arguments -> reacted arguments pred);
    };
    {
      name = "discord_delete_message";
      about = "Delete a message from a channel.";
      access = Tool.Changes;
      fields = [ Tool.required "channelId" `String "Channel id"; Tool.required "messageId" `String "Message id"; Tool.optional "reason" `String "Why" ];
      run = (fun arguments -> on_message arguments (fun _ -> None));
    };
  ]

let servers (world : World.t) : (string * (unit -> Tool.t list)) list =
  [
    ("slack", fun () -> slack world.World.slack);
    ("gdrive", fun () -> gdrive world.World.gdrive);
    ("gmail", fun () -> gmail world.World.gmail);
    ("calendar", fun () -> calendar world.World.calendar);
    ("zoom", fun () -> zoom world.World.zoom);
    ("discord", fun () -> discord world.World.discord);
  ]
