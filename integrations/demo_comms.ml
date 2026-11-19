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

let servers (world : World.t) : (string * (unit -> Tool.t list)) list = [ ("slack", fun () -> slack world.World.slack) ]
