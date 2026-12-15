open Jsonkit.Primitives

module Wire = struct
  type slack_channel = {
    id : string;
    name : string;
    topic : string;
    purpose : string;
    is_private : bool;
    unread_count : int;
  }
  [@@deriving to_json]

  type slack_profile = {
    title : string;
    email : string;
    display_name : string;
    status_text : string;
  }
  [@@deriving to_json]

  type slack_identity = {
    id : string;
    name : string;
  }
  [@@deriving to_json]

  type slack_search = {
    messages : Derived.Foreign.t;
    total : int;
  }
  [@@deriving to_json]

  type slack_channels = {
    channels : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type slack_history = {
    channel : Derived.Foreign.t;
    messages : Derived.Foreign.t;
    has_more : bool;
  }
  [@@deriving to_json]

  type slack_thread = {
    channel : Derived.Foreign.t;
    messages : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type slack_users = {
    users : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type slack_user_info = {
    user : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type slack_posted = {
    ok : bool;
    channel : string;
    ts : string;
    message : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type slack_draft = {
    ok : bool;
    draft_id : string;
    channel : string;
  }
  [@@deriving to_json]

  type slack_scheduled = {
    ok : bool;
    scheduled_message_id : string;
    channel : string;
    post_at : int;
  }
  [@@deriving to_json]

  type drive_item = {
    id : string;
    title : string;
    parent_id : string; [@key "parentId"]
    mime_type : string; [@key "mimeType"]
    file_size : string; [@key "fileSize"]
    description : string;
    content_snippet : string; [@key "contentSnippet"]
    view_url : string; [@key "viewUrl"]
    created_time : string; [@key "createdTime"]
    modified_time : string; [@key "modifiedTime"]
    owner : string;
    can_add_children : bool; [@key "canAddChildren"]
  }
  [@@deriving to_json]

  type drive_items = {
    files : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type drive_content = {
    file_content : string; [@key "fileContent"]
    content_anchored_comments : Derived.Foreign.t; [@key "contentAnchoredComments"]
    unanchored_comments : Derived.Foreign.t; [@key "unanchoredComments"]
  }
  [@@deriving to_json]

  type drive_permissions = {
    permissions : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type drive_permission = {
    role : string;
    type_ : string; [@key "type"]
    display_name : string; [@key "displayName"]
    email_address : string; [@key "emailAddress"]
  }
  [@@deriving to_json]

  type gmail_message = {
    id : string;
    snippet : string;
    subject : string;
    sender : string;
    to_recipients : Derived.Foreign.t; [@key "toRecipients"]
    cc_recipients : Derived.Foreign.t; [@key "ccRecipients"]
    date : string;
    plaintext_body : string; [@key "plaintextBody"]
    label_ids : Derived.Foreign.t; [@key "labelIds"]
  }
  [@@deriving to_json]

  type gmail_thread = {
    id : string;
    messages : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type gmail_outgoing = {
    id : string;
    thread_id : string; [@key "threadId"]
    subject : string;
    to_recipients : Derived.Foreign.t; [@key "toRecipients"]
    cc_recipients : Derived.Foreign.t; [@key "ccRecipients"]
    bcc_recipients : Derived.Foreign.t; [@key "bccRecipients"]
    date : string;
    plaintext_body : string; [@key "plaintextBody"]
  }
  [@@deriving to_json]

  type gmail_threads = {
    threads : Derived.Foreign.t;
    result_count_estimate : string; [@key "resultCountEstimate"]
  }
  [@@deriving to_json]

  type gmail_labels = {
    labels : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type gmail_label = {
    label_id : string; [@key "labelId"]
    name : string;
    threads_total : int; [@key "threadsTotal"]
    threads_unread : int; [@key "threadsUnread"]
  }
  [@@deriving to_json]

  type gmail_drafts = {
    drafts : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type calendar_time = {
    date_time : string; [@key "dateTime"]
    time_zone : string; [@key "timeZone"]
  }
  [@@deriving to_json]

  type calendar_organizer = {
    email : string;
    display_name : string; [@key "displayName"]
    self : bool;
  }
  [@@deriving to_json]

  type calendar_attendee = {
    email : string;
    display_name : string; [@key "displayName"]
    organizer : bool;
    self : bool;
    response_status : string; [@key "responseStatus"]
  }
  [@@deriving to_json]

  type calendar_list = {
    calendars : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type calendar = {
    id : string;
    summary : string;
    description : string;
    time_zone : string; [@key "timeZone"]
  }
  [@@deriving to_json]

  type calendar_events = {
    summary : string;
    time_zone : string; [@key "timeZone"]
    access_role : string; [@key "accessRole"]
    events : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type zoom_summary = {
    overview : string;
    next_steps : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type zoom_meetings = {
    meetings : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type zoom_recording_link = {
    recording_type : string;
    play_url : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type zoom_recordings = {
    meetings : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type zoom_transcript_row = {
    ts : string;
    speaker : string;
    text : string;
  }
  [@@deriving to_json]

  type discord_author = {
    id : string;
    username : string;
    bot : bool;
  }
  [@@deriving to_json]

  type discord_reaction = {
    emoji : string;
    count : int;
  }
  [@@deriving to_json]

  type discord_sent = {
    success : bool;
    message_id : string; [@key "messageId"]
  }
  [@@deriving to_json]

  type discord_login = {
    logged_in : bool; [@key "loggedIn"]
    username : string;
  }
  [@@deriving to_json]

  type discord_servers = {
    servers : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type discord_server = {
    id : string;
    name : string;
    member_count : int; [@key "memberCount"]
  }
  [@@deriving to_json]

  type discord_server_info = {
    id : string;
    name : string;
    member_count : int; [@key "memberCount"]
    channels : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type discord_channel = {
    id : string;
    name : string;
    type_ : string; [@key "type"]
    topic : string;
  }
  [@@deriving to_json]

  type discord_members = {
    members : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type discord_member = {
    id : string;
    username : string;
    roles : Derived.Foreign.t;
    bot : bool;
  }
  [@@deriving to_json]

  type discord_history = {
    channel_id : string; [@key "channelId"]
    message_count : int; [@key "messageCount"]
    messages : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type discord_search = {
    messages : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type discord_posted = {
    success : bool;
    message_id : string; [@key "messageId"]
    channel_id : string; [@key "channelId"]
  }
  [@@deriving to_json]

  type slack_user = {
    id : string;
    name : string;
    real_name : string;
    tz : string;
    is_bot : bool;
    profile : slack_profile;
  }
  [@@deriving to_json]

  type calendar_event = {
    id : string;
    status : string;
    html_link : string; [@key "htmlLink"]
    summary : string;
    description : string;
    location : string;
    organizer : calendar_organizer;
    start : Derived.Foreign.t;
    end_ : Derived.Foreign.t; [@key "end"]
    attendees : Derived.Foreign.t;
    conference_url : string; [@key "conferenceUrl"]
    event_type : string; [@key "eventType"]
  }
  [@@deriving to_json]

  type discord_message = {
    id : string;
    content : string;
    author : discord_author;
    timestamp : string;
    reactions : Derived.Foreign.t;
    channel_id : string option; [@key "channelId"] [@option] [@drop_default]
    channel_name : string option; [@key "channelName"] [@option] [@drop_default]
  }
  [@@deriving to_json]
  type zoom_meeting = {
    id : int;
    uuid : string;
    topic : string;
    start_time : string;
    duration : int;
    host : string;
    agenda : string;
    join_url : string;
    play_url : string option; [@option] [@drop_default]
    summary : Derived.Foreign.t option; [@option] [@drop_default]
    has_recording : bool option; [@option] [@drop_default]
    recording_count : int option; [@option] [@drop_default]
    share_url : string option; [@option] [@drop_default]
    recordings : zoom_recording_link list option; [@option] [@drop_default]
    documents : Derived.Foreign.t list option; [@option] [@drop_default]
    transcript : zoom_transcript_row list option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  module Read = struct
    open Derived.Lenient

    type attendee = { email : string option [@option] } [@@deriving of_json]
    type event = { attendees : attendee list option [@option] } [@@deriving of_json]

    module Meeting = struct
      type t = Id of string

      let of_json = function
        | `String id -> Id id
        | `Int id -> Id (string_of_int id)
        | json -> Jsonkit.of_json_error ~json "expected a meeting ID"
    end

    type meeting = { meeting_id : Meeting.t option [@key "meetingId"] [@option] } [@@deriving of_json]
  end

end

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
  let post_info (post : World.Slack.post) : Slack_web.Wire.message =
    { ts = post.ts; user = post.user; user_name = named post.user; text = post.text;
      reactions =
        List.map
          (fun (reaction : World.Slack.reaction) : Slack_web.Wire.reaction ->
            { name = reaction.emoji; count = List.length reaction.users; users = reaction.users })
          post.reactions;
      thread_ts = None; reply_count = 0; reply_users = None; latest_reply = None }
  in
  let message (message : World.Slack.message) =
    let info = post_info message.post in
    let info =
      match List.rev message.replies with
      | [] -> info
      | (latest : World.Slack.post) :: _ ->
          { info with thread_ts = Some message.post.ts; reply_count = List.length message.replies;
            reply_users = Some (List.sort_uniq compare (List.map (fun (reply : World.Slack.post) -> reply.user) message.replies));
            latest_reply = Some latest.ts }
    in
    (Slack_web.Wire.message_to_json info :> Yojson.Safe.t)
  in
  let reply parent post =
    (Slack_web.Wire.message_to_json { (post_info post) with thread_ts = Some parent } :> Yojson.Safe.t)
  in
  let summary (channel : World.Slack.channel) =
    (Wire.slack_channel_to_json {
        id = channel.id;
        name = channel.name;
        topic = channel.topic;
        purpose = channel.purpose;
        is_private = (channel.visibility = World.Slack.Private);
        unread_count = channel.unread;
      } :> Yojson.Safe.t)
  in
  let channel arguments =
    Result.bind (By_fields.given arguments "channel_id") (fun id ->
        Option.to_result ~none:(Tool.unknown "channel" (`String id)) (List.find_opt (fun (channel : World.Slack.channel) -> channel.id = id) !channels))
  in
  let profile (user : World.Slack.user) =
    (Wire.slack_user_to_json {
        id = user.id;
        name = user.handle;
        real_name = user.real_name;
        tz = user.tz;
        is_bot = (user.member = World.Slack.Bot);
        profile = {
          title = user.title;
          email = user.email;
          display_name = user.handle;
          status_text = user.status;
        };
      } :> Yojson.Safe.t)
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
             (fun _ -> `Thread (parent, By_fields.flag arguments "reply_broadcast" ~set:`Broadcast ~unset:`Thread_only))
             (List.find_opt (fun (message : World.Slack.message) -> message.post.ts = parent) channel.messages)))
      (By_fields.text arguments "thread_ts")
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
                              (let info = post_info post in
                               (Slack_web.Wire.match__to_json
                                  {
                                    channel = { id = channel.id; name = channel.name };
                                    ts = info.ts;
                                    user = info.user;
                                    user_name = info.user_name;
                                    text = info.text;
                                    reactions = info.reactions;
                                    thread_ts = parent;
                                    permalink = "https://slack.com/archives/" ^ channel.id ^ "/p" ^ String.concat "" (String.split_on_char '.' post.ts);
                                  }
                                 :> Yojson.Safe.t)) )
                        else None)
                      ((message.post, None) :: List.map (fun reply -> (reply, Some message.post.ts)) message.replies))
                  channel.messages
              else [])
            !channels
        in
        let newest = List.map snd (List.sort (fun (a, _) (b, _) -> compare b a) found) in
        (Wire.slack_search_to_json {
            messages = Derived.Foreign.taken (`List (List.filteri (fun i _ -> i < By_fields.number arguments "limit" ~default:20) newest));
            total = (List.length newest);
          } :> Yojson.Safe.t))
      (By_fields.given arguments "query")
  in
  let search_fields =
    [
      By_fields.required "query" `String "Search text; understands in:#channel and from:@user";
      By_fields.optional "limit" `Integer "How many results";
      By_fields.optional "cursor" `String "Pagination cursor";
      By_fields.optional "sort" (`Choice [ "score"; "timestamp" ]) "Order of the results";
      By_fields.optional "sort_dir" (`Choice [ "asc"; "desc" ]) "Direction";
      By_fields.optional "content_types" `String "messages, files";
      By_fields.optional "include_context" `Boolean "Surrounding messages";
      By_fields.optional "response_format" (`Choice [ "detailed"; "concise" ]) "Detail";
    ]
  in
  let outgoing arguments k =
    Result.bind (channel arguments) (fun channel ->
        Result.bind (By_fields.given arguments "message") (fun text -> Result.bind (thread arguments channel) (fun thread -> k channel text thread)))
  in
  [
    {
      By_fields.name = "slack_search_channels";
      about = "Channels whose name, topic or purpose matches the query.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "query" `String "Part of a channel name or description";
          By_fields.optional "limit" `Integer "How many channels";
          By_fields.optional "cursor" `String "Pagination cursor";
          By_fields.optional "include_archived" `Boolean "Archived channels too";
          By_fields.optional "response_format" (`Choice [ "detailed"; "concise" ]) "Detail";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun query ->
              (Wire.slack_channels_to_json {
                  channels = Derived.Foreign.taken (`List
                      (List.map summary
                         (List.filter
                            (fun (channel : World.Slack.channel) -> contains ~within:(String.concat " " [ channel.name; channel.topic; channel.purpose ]) query)
                            !channels)));
                } :> Yojson.Safe.t))
            (By_fields.given arguments "query"));
    };
    {
      name = "slack_read_channel";
      about = "A channel's messages, newest first.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "channel_id" `String "Channel id (C…, G…, D…)";
          By_fields.optional "limit" `Integer "How many messages";
          By_fields.optional "cursor" `String "Pagination cursor";
          By_fields.optional "latest" `String "Upper timestamp bound";
          By_fields.optional "oldest" `String "Lower timestamp bound";
          By_fields.optional "response_format" (`Choice [ "detailed"; "concise" ]) "Detail";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun (channel : World.Slack.channel) ->
              let newest = List.rev channel.messages in
              let limit = By_fields.number arguments "limit" ~default:50 in
              (Wire.slack_history_to_json {
                  channel = Derived.Foreign.taken (summary channel);
                  messages = Derived.Foreign.taken (`List (List.map message (List.filteri (fun i _ -> i < limit) newest)));
                  has_more = (List.length newest > limit);
                } :> Yojson.Safe.t))
            (channel arguments));
    };
    {
      name = "slack_read_thread";
      about = "A thread: its parent message, then the replies oldest first.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "channel_id" `String "Channel of the thread";
          By_fields.required "message_ts" `String "Timestamp of the parent message";
          By_fields.optional "limit" `Integer "How many replies";
          By_fields.optional "cursor" `String "Pagination cursor";
          By_fields.optional "response_format" (`Choice [ "detailed"; "concise" ]) "Detail";
        ];
      run =
        (fun arguments ->
          Result.bind (channel arguments) (fun (channel : World.Slack.channel) ->
              Result.bind (By_fields.given arguments "message_ts") (fun ts ->
                  Option.to_result ~none:(Tool.unknown "message" (`String ts))
                    (Option.map
                       (fun (parent : World.Slack.message) ->
                         (Wire.slack_thread_to_json {
                             channel = Derived.Foreign.taken (summary channel);
                             messages = Derived.Foreign.taken (`List (message parent :: List.map (reply ts) parent.replies));
                           } :> Yojson.Safe.t))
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
          By_fields.required "query" `String "Name, email or title";
          By_fields.optional "limit" `Integer "How many users";
          By_fields.optional "cursor" `String "Pagination cursor";
          By_fields.optional "response_format" (`Choice [ "detailed"; "concise" ]) "Detail";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun query ->
              (Wire.slack_users_to_json {
                  users = Derived.Foreign.taken (`List
                      (List.map profile
                         (List.filter
                            (fun (user : World.Slack.user) -> contains ~within:(String.concat " " [ user.handle; user.real_name; user.title; user.email ]) query)
                            users)));
                } :> Yojson.Safe.t))
            (By_fields.given arguments "query"));
    };
    {
      name = "slack_read_user_profile";
      about = "A user's profile: name, title, email, time zone and status; the person's own without user_id.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "user_id" `String "User id, e.g. U01";
          By_fields.optional "include_locale" `Boolean "Locale fields";
          By_fields.optional "response_format" (`Choice [ "detailed"; "concise" ]) "Detail";
        ];
      run =
        (fun arguments ->
          let id = Option.value ~default:me (By_fields.text arguments "user_id") in
          Option.to_result ~none:(Tool.unknown "user" (`String id))
            (Option.map (fun user -> (Wire.slack_user_info_to_json {
                user = Derived.Foreign.taken (profile user);
              } :> Yojson.Safe.t)) (List.find_opt (fun (user : World.Slack.user) -> user.id = id) users)));
    };
    {
      name = "slack_send_message";
      about = "Send a message to a channel, or reply in a thread with thread_ts.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "channel_id" `String "Channel id";
          By_fields.required "message" `String "Message text, Slack markdown";
          By_fields.optional "thread_ts" `String "Parent message timestamp, to reply in its thread";
          By_fields.optional "reply_broadcast" `Boolean "Also send the thread reply to the channel";
          By_fields.optional "draft_id" `String "A draft this message sends and removes";
        ];
      run =
        (fun arguments ->
          outgoing arguments (fun channel text thread ->
              let post = { World.Slack.ts = now (); user = me; text; reactions = [] } in
              posted channel post thread;
              drafts := List.filter (fun (id, _, _) -> Some id <> By_fields.text arguments "draft_id") !drafts;
              Ok
                (Wire.slack_posted_to_json {
                    ok = true;
                    channel = channel.id;
                    ts = post.ts;
                    message = Derived.Foreign.taken (match thread with `Channel -> message { post; replies = [] } | `Thread (parent, _) -> reply parent post);
                  } :> Yojson.Safe.t)));
    };
    {
      name = "slack_send_message_draft";
      about = "Save a message as a draft in a channel or thread without sending it.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "channel_id" `String "Channel id";
          By_fields.required "message" `String "Draft text";
          By_fields.optional "thread_ts" `String "Parent message timestamp";
        ];
      run =
        (fun arguments ->
          outgoing arguments (fun channel text _ ->
              let id = Printf.sprintf "Dr%02d" (List.length !drafts + 1) in
              drafts := !drafts @ [ (id, channel.id, text) ];
              Ok (Wire.slack_draft_to_json {
                  ok = true;
                  draft_id = id;
                  channel = channel.id;
                } :> Yojson.Safe.t)));
    };
    {
      name = "slack_schedule_message";
      about = "Schedule a message for a later time.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "channel_id" `String "Channel id";
          By_fields.required "message" `String "Message text";
          By_fields.required "post_at" `Integer "Unix time in the future";
          By_fields.optional "thread_ts" `String "Parent message timestamp";
          By_fields.optional "reply_broadcast" `Boolean "Also send the thread reply to the channel";
          By_fields.optional "draft_id" `String "A draft to remove once scheduled";
        ];
      run =
        (fun arguments ->
          outgoing arguments (fun channel text _ ->
              Result.map
                (fun at ->
                  let id = Printf.sprintf "Q%02d" (List.length !scheduled + 1) in
                  scheduled := !scheduled @ [ (id, channel.id, text, at) ];
                  (Wire.slack_scheduled_to_json {
                      ok = true;
                      scheduled_message_id = id;
                      channel = channel.id;
                      post_at = at;
                    } :> Yojson.Safe.t))
                (By_fields.given_number arguments "post_at")));
    };
  ]

let listed arguments key =
  match By_fields.field arguments key with
  | Some (`String value) -> List.filter (fun part -> part <> "") (List.map String.trim (String.split_on_char ',' value))
  | _ -> Option.value ~default:[] (By_fields.string_list arguments key)

let paged arguments ~default values = List.filteri (fun i _ -> i < By_fields.number arguments "pageSize" ~default) values

let gdrive { World.Gdrive.me; files } =
  let files = ref files in
  let file (file : World.Gdrive.file) =
    (Wire.drive_item_to_json {
        id = file.id;
        title = file.title;
        parent_id = file.parent;
        mime_type = file.mime;
        file_size = (string_of_int (String.length file.content));
        description = file.description;
        content_snippet = (if String.length file.content > 120 then String.sub file.content 0 120 else file.content);
        view_url = ("https://drive.google.com/file/d/" ^ file.id ^ "/view");
        created_time = file.created;
        modified_time = file.modified;
        owner = file.owner;
        can_add_children = (file.mime = "application/vnd.google-apps.folder");
      } :> Yojson.Safe.t)
  in
  let found arguments =
    Result.bind (By_fields.given arguments "fileId") (fun id ->
        Option.to_result ~none:(Tool.unknown "file" (`String id)) (List.find_opt (fun (file : World.Gdrive.file) -> file.id = id) !files))
  in
  let clause = Str.regexp "^ *\\([A-Za-z]+\\) +\\(contains\\|!=\\|=\\) +'\\(.*\\)' *$" in
  [
    {
      By_fields.name = "search_files";
      about =
        "Drive files that match a query of clauses joined by and: title contains 'x', fullText contains 'x', mimeType = 'x', parentId = 'folder id' ('root' for My Drive), owner = 'email' ('me' for the person).";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "query" `String "For example: parentId = 'root' and title contains 'plan'";
          By_fields.optional "pageSize" `Integer "How many files";
          By_fields.optional "pageToken" `String "Pagination token";
          By_fields.optional "excludeContentSnippets" `Boolean "Leave contentSnippet out";
        ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "query") (fun query ->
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
              Result.map (fun keeps -> (Wire.drive_items_to_json {
                  files = Derived.Foreign.taken (`List (List.map file (paged arguments ~default:50 (List.filter keeps !files))));
                } :> Yojson.Safe.t)) keeps));
    };
    {
      name = "list_recent_files";
      about = "The person's files, most recently changed first.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "orderBy" (`Choice [ "recency"; "lastModified"; "lastModifiedByMe" ]) "Sort order";
          By_fields.optional "pageSize" `Integer "How many files, 10 by default";
          By_fields.optional "pageToken" `String "Pagination token";
          By_fields.optional "excludeContentSnippets" `Boolean "Leave contentSnippet out";
        ];
      run =
        (fun arguments ->
          Ok
            (Wire.drive_items_to_json {
                files = Derived.Foreign.taken (`List
                     (List.map file
                        (paged arguments ~default:10
                           (List.sort
                              (fun (a : World.Gdrive.file) (b : World.Gdrive.file) -> compare b.modified a.modified)
                              (List.filter (fun (file : World.Gdrive.file) -> file.mime <> "application/vnd.google-apps.folder") !files)))));
              } :> Yojson.Safe.t));
    };
    {
      name = "get_file_metadata";
      about = "One file's metadata.";
      access = Tool.Reads;
      fields = [ By_fields.required "fileId" `String "File id"; By_fields.optional "excludeContentSnippets" `Boolean "Leave contentSnippet out" ];
      run = (fun arguments -> Result.map file (found arguments));
    };
    {
      name = "read_file_content";
      about = "A file's content as text (spreadsheets as CSV).";
      access = Tool.Reads;
      fields = [ By_fields.required "fileId" `String "File id"; By_fields.optional "includeComments" `Boolean "Inline the comments" ];
      run =
        (fun arguments ->
          Result.map
            (fun (file : World.Gdrive.file) ->
              (Wire.drive_content_to_json {
                  file_content = file.content;
                  content_anchored_comments = Derived.Foreign.taken (`List []);
                  unanchored_comments = Derived.Foreign.taken (`List []);
                } :> Yojson.Safe.t))
            (found arguments));
    };
    {
      name = "get_file_permissions";
      about = "Who a file is shared with.";
      access = Tool.Reads;
      fields = [ By_fields.required "fileId" `String "File id" ];
      run =
        (fun arguments ->
          Result.map
            (fun (file : World.Gdrive.file) ->
              (Wire.drive_permissions_to_json {
                  permissions = Derived.Foreign.taken (`List
                      (List.map
                         (fun (permission : World.Gdrive.permission) ->
                           (Wire.drive_permission_to_json {
                               role = permission.role;
                               type_ = permission.kind;
                               display_name = permission.name;
                               email_address = permission.email;
                             } :> Yojson.Safe.t))
                         file.shared));
                } :> Yojson.Safe.t))
            (found arguments));
    };
    {
      name = "create_file";
      about = "Create a file in Drive from text content.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "title" `String "File title";
          By_fields.optional "textContent" `String "UTF-8 text content";
          By_fields.optional "contentMimeType" `String "MIME type of the content, e.g. text/plain";
          By_fields.optional "parentId" `String "Folder id; My Drive by default";
          By_fields.optional "disableConversionToGoogleType" `Boolean "Keep the content's MIME type";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun title ->
              let created =
                {
                  World.Gdrive.id = Printf.sprintf "n%d" (List.length !files + 1);
                  title;
                  parent = Option.value ~default:"root" (By_fields.text arguments "parentId");
                  mime =
                    By_fields.flag arguments "disableConversionToGoogleType"
                      ~set:(Option.value ~default:"text/plain" (By_fields.text arguments "contentMimeType"))
                      ~unset:"application/vnd.google-apps.document";
                  owner = me;
                  created = "2026-11-18T12:00:00Z";
                  modified = "2026-11-18T12:00:00Z";
                  description = "";
                  content = Option.value ~default:"" (By_fields.text arguments "textContent");
                  shared = [ { role = "owner"; kind = "user"; name = "Me"; email = me } ];
                }
              in
              files := !files @ [ created ];
              file created)
            (By_fields.given arguments "title"));
    };
  ]

let gmail { World.Gmail.labels; threads; _ } =
  let threads = ref threads and drafts = ref [] in
  let message (message : World.Gmail.message) =
    (Wire.gmail_message_to_json {
        id = message.id;
        snippet = message.body;
        subject = message.subject;
        sender = message.sender;
        to_recipients = Derived.Foreign.taken (strings message.recipients);
        cc_recipients = Derived.Foreign.taken (strings message.cc);
        date = (String.map (fun c -> if c = ' ' then 'T' else c) message.date);
        plaintext_body = message.body;
        label_ids = Derived.Foreign.taken (strings message.labels);
      } :> Yojson.Safe.t)
  in
  let thread (thread : World.Gmail.thread) = (Wire.gmail_thread_to_json {
      id = thread.id;
      messages = Derived.Foreign.taken (`List (List.map message thread.messages));
    } :> Yojson.Safe.t) in
  let latest (thread : World.Gmail.thread) = List.fold_left (fun top (message : World.Gmail.message) -> max top message.date) "" thread.messages in
  let draft (id, thread, recipients, cc, subject, body) =
    (Wire.gmail_outgoing_to_json {
        id = id;
        thread_id = thread;
        subject = subject;
        to_recipients = Derived.Foreign.taken (strings recipients);
        cc_recipients = Derived.Foreign.taken (strings cc);
        bcc_recipients = Derived.Foreign.taken (`List []);
        date = "2026-11-18";
        plaintext_body = body;
      } :> Yojson.Safe.t)
  in
  let relabelled name ~about change =
    {
      By_fields.name;
      about;
      access = Tool.Changes;
      fields = [ By_fields.required "threadId" `String "Thread id"; By_fields.required "labelIds" `Strings "Label ids, e.g. INBOX, UNREAD, STARRED or a user label's id" ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "threadId") (fun id ->
              Option.to_result ~none:(Tool.unknown "thread" (`String id))
                (Option.map
                   (fun (found : World.Gmail.thread) ->
                     let changed =
                       { found with messages = List.map (fun (message : World.Gmail.message) -> { message with labels = change (listed arguments "labelIds") message.labels }) found.messages }
                     in
                     threads := List.map (fun (other : World.Gmail.thread) -> if other.id = id then changed else other) !threads;
                     Derived.no_fields)
                   (List.find_opt (fun (thread : World.Gmail.thread) -> thread.id = id) !threads))));
    }
  in
  [
    {
      By_fields.name = "search_threads";
      about = "Threads that match a Gmail query (label:, in:, is:unread, is:starred, from:, subject:, words), newest first.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "query" `String "Gmail search syntax; every thread but spam and trash without it";
          By_fields.optional "pageSize" `Integer "How many threads, 20 by default";
          By_fields.optional "pageToken" `String "Pagination token";
          By_fields.optional "includeTrash" `Boolean "Trash too";
          By_fields.optional "view" (`Choice [ "THREAD_VIEW_MINIMAL"; "THREAD_VIEW_METADATA_ONLY" ]) "Which fields come back";
        ];
      run =
        (fun arguments ->
          let words = List.filter (fun word -> word <> "") (String.split_on_char ' ' (Option.value ~default:"" (By_fields.text arguments "query"))) in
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
          Ok (Wire.gmail_threads_to_json {
              threads = Derived.Foreign.taken (`List (List.map thread (paged arguments ~default:20 found)));
              result_count_estimate = (string_of_int (List.length found));
            } :> Yojson.Safe.t));
    };
    {
      name = "get_thread";
      about = "One thread with its messages, oldest first.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "threadId" `String "Thread id";
          By_fields.optional "messageFormat" (`Choice [ "MINIMAL"; "FULL_CONTENT"; "METADATA_ONLY" ]) "How much of each message";
        ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "threadId") (fun id ->
              Option.to_result ~none:(Tool.unknown "thread" (`String id)) (Option.map thread (List.find_opt (fun (thread : World.Gmail.thread) -> thread.id = id) !threads))));
    };
    {
      name = "list_labels";
      about = "The mailbox's labels with their thread counts.";
      access = Tool.Reads;
      fields = [ By_fields.optional "pageSize" `Integer "How many labels"; By_fields.optional "pageToken" `String "Pagination token" ];
      run =
        (fun _ ->
          let count wanted =
            List.length
              (List.filter (fun (thread : World.Gmail.thread) -> List.exists (fun (message : World.Gmail.message) -> List.for_all (fun id -> List.mem id message.labels) wanted) thread.messages) !threads)
          in
          Ok
            (Wire.gmail_labels_to_json {
                labels = Derived.Foreign.taken (`List
                     (List.map
                        (fun (label : World.Gmail.label) ->
                          (Wire.gmail_label_to_json {
                              label_id = label.id;
                              name = label.name;
                              threads_total = (if label.id = "DRAFT" then List.length !drafts else count [ label.id ]);
                              threads_unread = (count [ label.id; "UNREAD" ]);
                            } :> Yojson.Safe.t))
                        labels));
              } :> Yojson.Safe.t));
    };
    {
      name = "list_drafts";
      about = "Drafts, newest first.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "pageSize" `Integer "How many drafts";
          By_fields.optional "pageToken" `String "Pagination token";
          By_fields.optional "query" `String "Gmail search syntax";
          By_fields.optional "view" (`Choice [ "DRAFT_VIEW_METADATA_ONLY"; "DRAFT_VIEW_FULL" ]) "Which fields come back";
        ];
      run = (fun arguments -> Ok (Wire.gmail_drafts_to_json {
          drafts = Derived.Foreign.taken (`List (List.map draft (paged arguments ~default:20 (List.rev !drafts))));
        } :> Yojson.Safe.t));
    };
    {
      name = "create_draft";
      about = "Save a draft: a new message, or a reply with replyToMessageId. The person sends it from Gmail.";
      access = Tool.Changes;
      fields =
        [
          By_fields.optional "to" `Strings "Recipient addresses";
          By_fields.optional "cc" `Strings "Cc addresses";
          By_fields.optional "bcc" `Strings "Bcc addresses";
          By_fields.optional "subject" `String "Subject";
          By_fields.optional "body" `String "Plain text";
          By_fields.optional "htmlBody" `String "HTML";
          By_fields.optional "replyToMessageId" `String "The message this draft replies to";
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
              (By_fields.text arguments "replyToMessageId")
          in
          Result.map
            (fun replied ->
              let subject =
                Option.value
                  ~default:(Option.fold ~none:"" ~some:(fun (_, (message : World.Gmail.message)) -> if String.starts_with ~prefix:"Re: " message.subject then message.subject else "Re: " ^ message.subject) replied)
                  (By_fields.text arguments "subject")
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
                  Option.value ~default:"" (By_fields.text arguments "body") )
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
  let event ?(status = "confirmed") (event : World.Calendar.event) =
    let moment at = (Wire.calendar_time_to_json {
        date_time = at;
        time_zone = time_zone;
      } :> Yojson.Safe.t) in
    let named email =
      Option.fold ~none:email ~some:(fun (attendee : World.Calendar.attendee) -> attendee.name) (List.find_opt (fun (attendee : World.Calendar.attendee) -> attendee.email = email) event.attendees)
    in
    (Wire.calendar_event_to_json {
        id = event.id;
        status;
        html_link = ("https://calendar.google.com/calendar/event?eid=" ^ event.id);
        summary = event.summary;
        description = event.description;
        location = event.location;
        organizer = {
          email = event.organizer;
          display_name = (named event.organizer);
          self = (event.organizer = me);
        };
        start = Derived.Foreign.taken (moment event.start);
        end_ = Derived.Foreign.taken (moment event.finish);
        attendees = Derived.Foreign.taken (`List
            (List.map
               (fun (attendee : World.Calendar.attendee) ->
                 (Wire.calendar_attendee_to_json {
                     email = attendee.email;
                     display_name = attendee.name;
                     organizer = (attendee.email = event.organizer);
                     self = (attendee.email = me);
                     response_status = (response attendee.response);
                   } :> Yojson.Safe.t))
               event.attendees));
        conference_url = event.conference;
        event_type = "DEFAULT";
      } :> Yojson.Safe.t)
  in
  let found arguments =
    Result.bind (By_fields.given arguments "eventId") (fun id ->
        Option.to_result ~none:(Tool.unknown "event" (`String id)) (List.find_opt (fun (event : World.Calendar.event) -> event.id = id) !events))
  in
  let replaced (changed : World.Calendar.event) =
    events := List.map (fun (other : World.Calendar.event) -> if other.id = changed.id then changed else other) !events;
    event changed
  in
  let local time = if String.length time >= 19 then String.sub time 0 19 else if String.length time = 16 then time ^ ":00" else time in
  let which = By_fields.optional "calendarId" `String "Calendar id (an email address); the primary calendar by default" in
  let notify = By_fields.optional "notificationLevel" (`Choice [ "NONE"; "EXTERNAL_ONLY"; "ALL" ]) "Who gets an email about it" in
  [
    {
      By_fields.name = "list_calendars";
      about = "The calendars the person sees.";
      access = Tool.Reads;
      fields = [ By_fields.optional "pageSize" `Integer "How many calendars"; By_fields.optional "pageToken" `String "Pagination token" ];
      run =
        (fun _ ->
          Ok
            (Wire.calendar_list_to_json {
                calendars = Derived.Foreign.taken (`List
                     (List.map
                        (fun (calendar : World.Calendar.calendar) ->
                          (Wire.calendar_to_json {
                              id = calendar.id;
                              summary = calendar.summary;
                              description = calendar.description;
                              time_zone = time_zone;
                            } :> Yojson.Safe.t))
                        (primary :: others)));
              } :> Yojson.Safe.t));
    };
    {
      name = "list_events";
      about = "Events of a calendar between startTime and endTime, by start time.";
      access = Tool.Reads;
      fields =
        [
          which;
          By_fields.optional "startTime" `String "Lower bound, ISO 8601";
          By_fields.optional "endTime" `String "Upper bound, ISO 8601";
          By_fields.optional "timeZone" `String "IANA zone of times given without one";
          By_fields.optional "orderBy" (`Choice [ "default"; "startTime"; "startTimeDesc"; "lastModified" ]) "Sort order";
          By_fields.optional "fullText" `String "Words in the title, description, location or attendees";
          By_fields.optional "pageSize" `Integer "How many events, 100 by default";
          By_fields.optional "pageToken" `String "Pagination token";
        ];
      run =
        (fun arguments ->
          let calendar = Option.value ~default:primary.id (By_fields.text arguments "calendarId") in
          let within (event : World.Calendar.event) =
            (event.calendar = calendar || (calendar = "primary" && event.calendar = primary.id))
            && Option.fold ~none:true ~some:(fun from -> event.finish > local from) (By_fields.text arguments "startTime")
            && Option.fold ~none:true ~some:(fun until -> event.start < local until) (By_fields.text arguments "endTime")
            && Option.fold ~none:true
                 ~some:(fun words ->
                   contains
                     ~within:(String.concat " " ([ event.summary; event.description; event.location ] @ List.map (fun (attendee : World.Calendar.attendee) -> attendee.name) event.attendees))
                     words)
                 (By_fields.text arguments "fullText")
          in
          let ordered = List.sort (fun (a : World.Calendar.event) (b : World.Calendar.event) -> compare a.start b.start) (List.filter within !events) in
          Ok
            (Wire.calendar_events_to_json {
                summary = (Option.fold ~none:calendar ~some:(fun (found : World.Calendar.calendar) -> found.summary) (List.find_opt (fun (one : World.Calendar.calendar) -> one.id = calendar) (primary :: others)));
                time_zone = time_zone;
                access_role = "owner";
                events = Derived.Foreign.taken (`List (List.map event (paged arguments ~default:100 (match By_fields.text arguments "orderBy" with Some "startTimeDesc" -> List.rev ordered | _ -> ordered))));
              } :> Yojson.Safe.t));
    };
    {
      name = "get_event";
      about = "One event with its attendees.";
      access = Tool.Reads;
      fields = [ By_fields.required "eventId" `String "Event id"; which ];
      run = (fun arguments -> Result.map event (found arguments));
    };
    {
      name = "create_event";
      about = "Create an event and invite its attendees.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "summary" `String "Title";
          By_fields.required "startTime" `String "Start, ISO 8601, e.g. 2026-11-19T12:00:00";
          By_fields.required "endTime" `String "End, ISO 8601";
          By_fields.optional "attendees" `Objects "Attendees, each {email}";
          By_fields.optional "description" `String "Description";
          By_fields.optional "location" `String "Location";
          By_fields.optional "addGoogleMeetUrl" `Boolean "Add a Google Meet link";
          By_fields.optional "timeZone" `String "IANA zone";
          which;
          notify;
        ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "summary") (fun summary ->
              Result.bind (By_fields.given arguments "startTime") (fun start ->
                  Result.map
                    (fun finish ->
                      let id = Printf.sprintf "ev%02d" (List.length !events + 1) in
                      let invited =
                        match Derived.read Wire.Read.event_of_json arguments with
                        | Ok { attendees = Some guests } ->
                            List.filter_map
                              (fun (guest : Wire.Read.attendee) ->
                                Option.map
                                  (fun email ->
                                    {
                                      World.Calendar.email;
                                      name = String.capitalize_ascii (List.hd (String.split_on_char '@' email));
                                      response = World.Calendar.Needs_action;
                                    })
                                  guest.email)
                              guests
                        | _ -> []
                      in
                      let created =
                        {
                          World.Calendar.id;
                          calendar = (match By_fields.text arguments "calendarId" with None | Some "primary" -> primary.id | Some other -> other);
                          summary;
                          description = Option.value ~default:"" (By_fields.text arguments "description");
                          location = Option.value ~default:"" (By_fields.text arguments "location");
                          start = local start;
                          finish = local finish;
                          organizer = me;
                          attendees = { email = me; name = primary.summary; response = World.Calendar.Accepted } :: invited;
                          conference = By_fields.flag arguments "addGoogleMeetUrl" ~set:("https://meet.google.com/tea-" ^ id) ~unset:"";
                        }
                      in
                      events := !events @ [ created ];
                      event created)
                    (By_fields.given arguments "endTime"))));
    };
    {
      name = "update_event";
      about = "Change an event's title, time, place or description.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "eventId" `String "Event id";
          By_fields.optional "summary" `String "Title";
          By_fields.optional "startTime" `String "Start, ISO 8601";
          By_fields.optional "endTime" `String "End, ISO 8601";
          By_fields.optional "description" `String "Description";
          By_fields.optional "location" `String "Location";
          which;
          notify;
        ];
      run =
        (fun arguments ->
          Result.map
            (fun (found : World.Calendar.event) ->
              let text key current = Option.value ~default:current (By_fields.text arguments key) in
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
      fields = [ By_fields.required "eventId" `String "Event id"; which; notify ];
      run =
        (fun arguments ->
          Result.map
            (fun (found : World.Calendar.event) ->
              events := List.filter (fun (other : World.Calendar.event) -> other.id <> found.id) !events;
              event ~status:"cancelled" found)
            (found arguments));
    };
    {
      name = "respond_to_event";
      about = "Answer an invitation: accepted, tentative or declined.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "eventId" `String "Event id";
          By_fields.required "responseStatus" (`Choice [ "accepted"; "tentative"; "declined" ]) "The answer";
          By_fields.optional "responseComment" `String "A comment for the organizer";
          which;
          notify;
        ];
      run =
        (fun arguments ->
          Result.bind (found arguments) (fun (found : World.Calendar.event) ->
              Result.bind (By_fields.given arguments "responseStatus") (fun status ->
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
    Option.fold ~none:true ~some:(fun from -> String.sub meeting.start 0 10 >= String.sub (from ^ "          ") 0 10) (By_fields.text arguments "from")
    && Option.fold ~none:true ~some:(fun until -> String.sub meeting.start 0 10 <= String.sub (until ^ "          ") 0 10) (By_fields.text arguments "to")
  in
  let fields (meeting : World.Zoom.meeting) : Wire.zoom_meeting =
    {
      id = meeting.id;
      uuid = Printf.sprintf "uuid-%d" meeting.id;
      topic = meeting.topic;
      start_time = meeting.start;
      duration = meeting.minutes;
      host = meeting.host;
      agenda = meeting.agenda;
      join_url = "https://zoom.us/j/" ^ string_of_int meeting.id;
      play_url = None;
      summary = None;
      has_recording = None;
      recording_count = None;
      share_url = None;
      recordings = None;
      documents = None;
      transcript = None;
    }
  in
  let summary (recap : World.Zoom.recap) =
    Derived.Foreign.of_json
      (Wire.zoom_summary_to_json { overview = recap.summary; next_steps = Derived.Foreign.taken (strings recap.next_steps) })
  in
  let play (meeting : World.Zoom.meeting) = Printf.sprintf "https://zoom.us/rec/play/%d" meeting.id in
  let found arguments =
    let id =
      match Derived.read Wire.Read.meeting_of_json arguments with
      | Ok { meeting_id = Some (Id id) } -> Ok id
      | Ok _ | Error _ -> By_fields.given arguments "meetingId"
    in
    Result.bind id (fun id ->
        Option.to_result ~none:(Tool.unknown "meeting" (`String id))
          (List.find_opt (fun (meeting : World.Zoom.meeting) -> string_of_int meeting.id = id || Printf.sprintf "uuid-%d" meeting.id = id) meetings))
  in
  let paging = [ By_fields.optional "page_size" `Integer "How many results"; By_fields.optional "next_page_token" `String "Pagination token" ] in
  [
    {
      By_fields.name = "search_meetings";
      about = "Meetings the person hosts or attends, past and upcoming, that match the words; past ones carry their AI summary.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "q" `String "Search words";
          By_fields.optional "from" `String "Start date or time, UTC";
          By_fields.optional "to" `String "End date or time, UTC";
          By_fields.optional "include_zoom_my_notes" `Boolean "My Notes too";
        ]
        @ paging;
      run =
        (fun arguments ->
          let words = Option.value ~default:"" (By_fields.text arguments "q") in
          Ok
            (Wire.zoom_meetings_to_json {
                meetings = Derived.Foreign.taken (`List
                     (List.filter_map
                        (fun (meeting : World.Zoom.meeting) ->
                          let recap = Option.fold ~none:"" ~some:(fun (recap : World.Zoom.recap) -> recap.summary) meeting.recap in
                          if between arguments meeting && contains ~within:(String.concat " " [ meeting.topic; meeting.agenda; recap ]) words then
                            Some
                              (Wire.zoom_meeting_to_json
                                 { (fields meeting) with summary = Some (Derived.Foreign.of_json (string_to_json recap)); has_recording = Some (Option.is_some meeting.recap) }
                                :> Yojson.Safe.t)
                          else None)
                        meetings));
              } :> Yojson.Safe.t));
    };
    {
      name = "get_meeting_assets";
      about = "What a meeting left behind: its AI summary, next steps, recordings and linked documents.";
      access = Tool.Reads;
      fields = [ By_fields.required "meetingId" `String "Meeting number or UUID" ];
      run =
        (fun arguments ->
          Result.map
            (fun (meeting : World.Zoom.meeting) ->
              let recordings =
                Option.fold ~none:[]
                  ~some:(fun _ ->
                    [ ({ recording_type = "shared_screen_with_speaker_view"; play_url = Derived.Foreign.of_json (string_to_json (play meeting)) } : Wire.zoom_recording_link) ])
                  meeting.recap
              in
              (Wire.zoom_meeting_to_json
                 { (fields meeting) with summary = Option.map summary meeting.recap; recordings = Some recordings; documents = Some [] }
                :> Yojson.Safe.t))
            (found arguments));
    };
    {
      name = "recordings_list";
      about = "Cloud recordings of the person's meetings, newest first.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "from" `String "Start date";
          By_fields.optional "to" `String "End date";
          By_fields.optional "meeting_id" `Integer "Only this meeting number";
          By_fields.optional "trash" `Boolean "Trashed recordings";
        ]
        @ paging;
      run =
        (fun arguments ->
          Ok
            (Wire.zoom_recordings_to_json {
                meetings = Derived.Foreign.taken (`List
                     (List.rev
                        (List.filter_map
                           (fun (meeting : World.Zoom.meeting) ->
                             Option.bind meeting.recap (fun _ ->
                                 if between arguments meeting then Some
                                   (Wire.zoom_meeting_to_json { (fields meeting) with recording_count = Some 1; share_url = Some (play meeting) } :> Yojson.Safe.t) else None))
                           meetings)));
              } :> Yojson.Safe.t));
    };
    {
      name = "get_recording_resource";
      about = "A recording's resources: the summary, next steps, the transcript timeline and the play link.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "meetingId" `String "Meeting UUID or number";
          By_fields.optional "types" `String "Which resources: summary, transcript, play_url";
          By_fields.optional "clip_num" `Integer "Clip of the recording";
          By_fields.optional "play_time" `Integer "Playback position";
        ];
      run =
        (fun arguments ->
          Result.bind (found arguments) (fun (meeting : World.Zoom.meeting) ->
              Option.to_result ~none:(Tool.unknown "recording" (`Int meeting.id))
                (Option.map
                   (fun (recap : World.Zoom.recap) ->
                     let transcript =
                       List.map
                         (fun (line : World.Zoom.line) : Wire.zoom_transcript_row -> { ts = line.at; speaker = line.speaker; text = line.text })
                         recap.transcript
                     in
                     (Wire.zoom_meeting_to_json
                        { (fields meeting) with play_url = Some (play meeting); summary = Some (summary recap); transcript = Some transcript }
                       :> Yojson.Safe.t))
                   meeting.recap)));
    };
  ]

let discord { World.Discord.guild; server; me; members; channels } =
  let channels = ref channels and sent = ref 0 in
  let named id = Option.fold ~none:id ~some:(fun (member : World.Discord.member) -> member.name) (List.find_opt (fun (member : World.Discord.member) -> member.id = id) members) in
  let message ?channel_id ?channel_name (message : World.Discord.message) =
    (Wire.discord_message_to_json {
        id = message.id;
        content = message.content;
        author = {
          id = message.author;
          username = (named message.author);
          bot = (message.author = me);
        };
        timestamp = message.timestamp;
        channel_id;
        channel_name;
        reactions = Derived.Foreign.taken (`List (List.map (fun (emoji, count) -> (Wire.discord_reaction_to_json {
            emoji = emoji;
            count = count;
          } :> Yojson.Safe.t)) message.reactions));
      } :> Yojson.Safe.t)
  in
  let channel arguments =
    Result.bind (By_fields.given arguments "channelId") (fun id ->
        Option.to_result ~none:(Tool.unknown "channel" (`String id)) (List.find_opt (fun (channel : World.Discord.channel) -> channel.id = id) !channels))
  in
  let kept (changed : World.Discord.channel) = channels := List.map (fun (other : World.Discord.channel) -> if other.id = changed.id then changed else other) !channels in
  let on_message arguments change =
    Result.bind (channel arguments) (fun (channel : World.Discord.channel) ->
        Result.bind (By_fields.given arguments "messageId") (fun id ->
            Option.to_result ~none:(Tool.unknown "message" (`String id))
              (Option.map
                 (fun found ->
                   let changed = change found in
                   kept { channel with messages = List.concat_map (fun (other : World.Discord.message) -> if other.id = id then Option.to_list changed else [ other ]) channel.messages };
                   (Wire.discord_sent_to_json {
                       success = true;
                       message_id = id;
                     } :> Yojson.Safe.t))
                 (List.find_opt (fun (message : World.Discord.message) -> message.id = id) channel.messages))))
  in
  let guilded arguments k =
    Result.bind (By_fields.given arguments "guildId") (fun id -> if id = guild then Ok (k ()) else Error (Tool.unknown "server" (`String id)))
  in
  let reacting = [ By_fields.required "channelId" `String "Channel id"; By_fields.required "messageId" `String "Message id"; By_fields.required "emoji" `String "Emoji" ] in
  let reacted arguments step =
    Result.bind (By_fields.given arguments "emoji") (fun emoji ->
        on_message arguments (fun (found : World.Discord.message) ->
            let count = step (Option.value ~default:0 (List.assoc_opt emoji found.reactions)) in
            let others = List.remove_assoc emoji found.reactions in
            Some { found with reactions = (if count > 0 then others @ [ (emoji, count) ] else others) }))
  in
  [
    {
      By_fields.name = "discord_login";
      about = "Log in to Discord with the configured token.";
      access = Tool.Reads;
      fields = [ By_fields.optional "token" `String "Bot token; the configured one by default" ];
      run = (fun _ -> Ok (Wire.discord_login_to_json {
          logged_in = true;
          username = (named me);
        } :> Yojson.Safe.t));
    };
    {
      name = "discord_list_servers";
      about = "The servers the bot is in.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (Wire.discord_servers_to_json {
          servers = Derived.Foreign.taken (`List [ (Wire.discord_server_to_json {
          id = guild;
          name = server;
          member_count = (List.length members);
        } :> Yojson.Safe.t) ]);
        } :> Yojson.Safe.t));
    };
    {
      name = "discord_get_server_info";
      about = "A server with its channels.";
      access = Tool.Reads;
      fields = [ By_fields.required "guildId" `String "Server id" ];
      run =
        (fun arguments ->
          guilded arguments (fun () ->
              (Wire.discord_server_info_to_json {
                  id = guild;
                  name = server;
                  member_count = (List.length members);
                  channels = Derived.Foreign.taken (`List
                      (List.map
                         (fun (channel : World.Discord.channel) ->
                           (Wire.discord_channel_to_json {
                               id = channel.id;
                               name = channel.name;
                               type_ = "text";
                               topic = channel.topic;
                             } :> Yojson.Safe.t))
                         !channels));
                } :> Yojson.Safe.t)));
    };
    {
      name = "discord_list_members";
      about = "A server's members with their roles.";
      access = Tool.Reads;
      fields = [ By_fields.required "guildId" `String "Server id"; By_fields.optional "limit" `Integer "How many members"; By_fields.optional "after" `String "Member id to continue after" ];
      run =
        (fun arguments ->
          guilded arguments (fun () ->
              (Wire.discord_members_to_json {
                  members = Derived.Foreign.taken (`List
                      (List.map
                         (fun (member : World.Discord.member) ->
                           (Wire.discord_member_to_json {
                               id = member.id;
                               username = member.name;
                               roles = Derived.Foreign.taken (strings member.roles);
                               bot = (member.id = me);
                             } :> Yojson.Safe.t))
                         members));
                } :> Yojson.Safe.t)));
    };
    {
      name = "discord_read_messages";
      about = "A channel's latest messages, newest first.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "channelId" `String "Channel id";
          By_fields.optional "limit" `Integer "How many messages, 50 by default";
          By_fields.optional "before" `String "Message id or ISO 8601 date";
          By_fields.optional "after" `String "Message id or ISO 8601 date";
          By_fields.optional "around" `String "Message id or ISO 8601 date";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun (channel : World.Discord.channel) ->
              let newest = List.filteri (fun i _ -> i < By_fields.number arguments "limit" ~default:50) (List.rev channel.messages) in
              (Wire.discord_history_to_json {
                  channel_id = channel.id;
                  message_count = (List.length newest);
                  messages = Derived.Foreign.taken (`List (List.map message newest));
                } :> Yojson.Safe.t))
            (channel arguments));
    };
    {
      name = "discord_search_messages";
      about = "Messages of a server whose text contains the words.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "guildId" `String "Server id";
          By_fields.optional "content" `String "Words to look for";
          By_fields.optional "authorId" `String "Only this author";
          By_fields.optional "channelId" `String "Only this channel";
          By_fields.optional "limit" `Integer "How many messages";
        ];
      run =
        (fun arguments ->
          guilded arguments (fun () ->
              let words = Option.value ~default:"" (By_fields.text arguments "content") in
              (Wire.discord_search_to_json {
                  messages = Derived.Foreign.taken (`List
                      (List.concat_map
                         (fun (channel : World.Discord.channel) ->
                           if Option.fold ~none:true ~some:(String.equal channel.id) (By_fields.text arguments "channelId") then
                             List.filter_map
                               (fun (found : World.Discord.message) ->
                                 if contains ~within:found.content words && Option.fold ~none:true ~some:(String.equal found.author) (By_fields.text arguments "authorId") then
                                   Some (message ~channel_id:channel.id ~channel_name:channel.name found)
                                 else None)
                               channel.messages
                           else [])
                         !channels));
                } :> Yojson.Safe.t)));
    };
    {
      name = "discord_send";
      about = "Send a message to a channel, optionally as a reply.";
      access = Tool.Changes;
      fields = [ By_fields.required "channelId" `String "Channel id"; By_fields.required "message" `String "Text"; By_fields.optional "replyToMessageId" `String "The message to reply to" ];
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
                  (Wire.discord_posted_to_json {
                      success = true;
                      message_id = posted.id;
                      channel_id = channel.id;
                    } :> Yojson.Safe.t))
                (By_fields.given arguments "message")));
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
      fields = reacting @ [ By_fields.optional "userId" `String "Whose reaction; the bot's own by default" ];
      run = (fun arguments -> reacted arguments pred);
    };
    {
      name = "discord_delete_message";
      about = "Delete a message from a channel.";
      access = Tool.Changes;
      fields = [ By_fields.required "channelId" `String "Channel id"; By_fields.required "messageId" `String "Message id"; By_fields.optional "reason" `String "Why" ];
      run = (fun arguments -> on_message arguments (fun _ -> None));
    };
  ]

let servers (world : World.t) : (string * (unit -> By_fields.t list)) list =
  [
    ("slack", fun () -> slack world.World.slack);
    ("gdrive", fun () -> gdrive world.World.gdrive);
    ("gmail", fun () -> gmail world.World.gmail);
    ("calendar", fun () -> calendar world.World.calendar);
    ("zoom", fun () -> zoom world.World.zoom);
    ("discord", fun () -> discord world.World.discord);
  ]
