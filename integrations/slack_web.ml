(** A bot token that is safe to hand to curl: xox…, then letters, digits and dashes. *)
type token = Token of string

(** One Slack Web API method called with form arguments, answered with its reply or a tool failure. *)
type call = string -> (string * string) list -> (Yojson.Safe.t, Tool.failure) result

let token = function
  | Some text
    when String.starts_with ~prefix:"xox" text
         && String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' -> true | _ -> false) text ->
      Ok (Token text)
  | Some _ -> Error "SLACK_BOT_TOKEN is not a Slack token (xoxb-…)"
  | None -> Error "SLACK_BOT_TOKEN is not set; paste the bot token in Integrations → Slack"

let answer meth json =
  let at key = match json with `Assoc fields -> List.assoc_opt key fields | _ -> None in
  let refused error =
    let text =
      match error with
      | "not_in_channel" -> "The TeaIDE bot is not in this channel; run /invite @TeaIDE in it"
      | "channel_not_found" -> "No such channel, or the bot cannot see it; run /invite @TeaIDE in it"
      | "not_authed" | "invalid_auth" | "token_revoked" | "token_expired" | "account_inactive" ->
          "The Slack bot token is missing, invalid or revoked; paste a fresh xoxb token in Integrations → Slack"
      | "missing_scope" ->
          Printf.sprintf "The Slack app lacks the scope %s; add it to the app's manifest and reinstall the app"
            (match at "needed" with Some (`String scope) -> scope | _ -> "it needs")
      | "not_allowed_token_type" -> meth ^ " needs a user token; a bot token cannot call it"
      | "ratelimited" -> "Slack is rate limiting TeaIDE; try again in a minute"
      | "user_not_found" | "users_not_found" -> "No such Slack user"
      | "message_not_found" | "thread_not_found" -> "No such message"
      | "already_reacted" -> "That reaction is already there"
      | other -> Printf.sprintf "Slack refused %s: %s" meth other
    in
    Error { Tool.code = "slack_" ^ error; id = `String meth; text }
  in
  match (at "ok", at "error") with
  | Some (`Bool true), _ -> Ok json
  | _, Some (`String error) -> refused error
  | _, _ -> refused "unreadable_reply"

let curl (Token token) : call =
 fun meth arguments ->
  let unreachable report = Error { Tool.code = "slack_unreachable"; id = `String meth; text = "No answer from slack.com: " ^ report } in
  let output, input, errors =
    Unix.open_process_args_full "curl"
      (Array.of_list
         ([ "curl"; "-sS"; "--max-time"; "30"; "-K"; "-"; "-X"; "POST" ]
         @ List.concat_map (fun (key, value) -> [ "--data-urlencode"; key ^ "=" ^ value ]) arguments
         @ [ "--"; "https://slack.com/api/" ^ meth ]))
      (Unix.environment ())
  in
  output_string input (Printf.sprintf "header = \"Authorization: Bearer %s\"\n" token);
  close_out input;
  let body = In_channel.input_all output and report = In_channel.input_all errors in
  match Unix.close_process_full (output, input, errors) with
  | Unix.WEXITED 0 -> ( match Yojson.Safe.from_string body with json -> answer meth json | exception Yojson.Json_error _ -> unreachable "a reply that is not JSON")
  | Unix.WEXITED 127 -> unreachable "curl is not on PATH"
  | Unix.WEXITED _ | Unix.WSIGNALED _ | Unix.WSTOPPED _ -> unreachable (String.trim report)

let tools (call : call) =
  let at key json = match json with `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null in
  let field key json = match at key json with `String text -> text | _ -> "" in
  let number key json = match at key json with `Int count -> count | _ -> 0 in
  let listed key json = match at key json with `List items -> items | _ -> [] in
  let mentions ~within query =
    match Str.search_forward (Str.regexp_string_case_fold query) within 0 with _ -> true | exception Not_found -> false
  in
  let passed arguments keys = List.filter_map (fun key -> Option.map (fun value -> (key, value)) (By_fields.text arguments key)) keys in
  let limited arguments ~default items = List.filteri (fun i _ -> i < By_fields.number arguments "limit" ~default) items in
  let directory = lazy (Result.map (listed "members") (call "users.list" [ ("limit", "1000") ])) in
  let real user = match field "real_name" user with "" -> field "name" user | name -> name in
  let person id = Result.fold ~error:(fun _ -> None) ~ok:(fun users -> Option.map real (List.find_opt (fun user -> field "id" user = id) users)) (Lazy.force directory) in
  let rooms = Hashtbl.create 16 in
  let room id =
    match Hashtbl.find_opt rooms id with
    | Some known -> known
    | None ->
        let known = Result.fold ~error:(fun _ -> None) ~ok:(fun reply -> match field "name" (at "channel" reply) with "" -> None | name -> Some name) (call "conversations.info" [ ("channel", id) ]) in
        Hashtbl.replace rooms id known;
        known
  in
  let post json =
    let user = match field "user" json with "" -> field "bot_id" json | id -> id in
    [
      ("ts", `String (field "ts" json));
      ("user", `String user);
      ("user_name", `String (match field "username" json with "" -> Option.value ~default:user (person user) | name -> name));
      ("text", `String (Slack_mention.rendered ~user:person ~room (Slack_mention.parse (field "text" json))));
      ( "reactions",
        `List
          (List.map
             (fun reaction -> `Assoc [ ("name", `String (field "name" reaction)); ("count", `Int (number "count" reaction)); ("users", `List (listed "users" reaction)) ])
             (listed "reactions" json)) );
    ]
  in
  let message json =
    `Assoc
      (post json
      @
      match number "reply_count" json with
      | count when count > 0 ->
          [
            ("thread_ts", `String (field "thread_ts" json));
            ("reply_count", `Int count);
            ("reply_users", `List (listed "reply_users" json));
            ("latest_reply", `String (field "latest_reply" json));
          ]
      | _ -> [ ("reply_count", `Int 0) ])
  in
  let threaded parent json = `Assoc (post json @ [ ("thread_ts", `String parent); ("reply_count", `Int 0) ]) in
  let summary json =
    `Assoc
      [
        ("id", `String (field "id" json));
        ("name", `String (field "name" json));
        ("topic", `String (field "value" (at "topic" json)));
        ("purpose", `String (field "value" (at "purpose" json)));
        ("is_private", `Bool (at "is_private" json = `Bool true));
        ("unread_count", `Int (number "unread_count" json));
      ]
  in
  let profile json =
    let about = at "profile" json in
    `Assoc
      [
        ("id", `String (field "id" json));
        ("name", `String (field "name" json));
        ("real_name", `String (real json));
        ("tz", `String (field "tz" json));
        ("is_bot", `Bool (at "is_bot" json = `Bool true));
        ( "profile",
          `Assoc
            [
              ("title", `String (field "title" about));
              ("email", `String (field "email" about));
              ("display_name", `String (match field "display_name" about with "" -> field "name" json | name -> name));
              ("status_text", `String (field "status_text" about));
            ] );
      ]
  in
  let channel arguments =
    Result.bind (By_fields.given arguments "channel_id") (fun id ->
        Result.map
          (fun reply ->
            let found = at "channel" reply in
            Hashtbl.replace rooms id (match field "name" found with "" -> None | name -> Some name);
            found)
          (call "conversations.info" [ ("channel", id) ]))
  in
  let outgoing arguments k = Result.bind (By_fields.given arguments "channel_id") (fun id -> Result.bind (By_fields.given arguments "message") (fun text -> k id text)) in
  let broadcast arguments = By_fields.flag arguments "reply_broadcast" ~set:[ ("reply_broadcast", "true") ] ~unset:[] in
  let search _ =
    Error
      {
        Tool.code = "slack_needs_user_token";
        id = `String "search.messages";
        text = "Slack search needs a user token (xoxp); a bot token cannot call search.messages. Read a channel with slack_read_channel instead";
      }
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
          Result.bind (By_fields.given arguments "query") (fun query ->
              Result.map
                (fun reply ->
                  `Assoc
                    [
                      ( "channels",
                        `List
                          (limited arguments ~default:100
                             (List.map summary
                                (List.filter
                                   (fun room ->
                                     mentions ~within:(String.concat " " [ field "name" room; field "value" (at "topic" room); field "value" (at "purpose" room) ]) query)
                                   (listed "channels" reply)))) );
                    ])
                (call "conversations.list"
                   [
                     ("types", "public_channel,private_channel");
                     ("limit", "1000");
                     ("exclude_archived", By_fields.flag arguments "include_archived" ~set:"false" ~unset:"true");
                   ])));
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
          Result.bind (channel arguments) (fun room ->
              Result.map
                (fun reply ->
                  `Assoc
                    [
                      ("channel", summary room);
                      ("messages", `List (List.map message (listed "messages" reply)));
                      ("has_more", `Bool (at "has_more" reply = `Bool true));
                    ])
                (call "conversations.history"
                   ([ ("channel", field "id" room); ("limit", string_of_int (By_fields.number arguments "limit" ~default:50)) ]
                   @ passed arguments [ "cursor"; "latest"; "oldest" ]))));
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
          Result.bind (channel arguments) (fun room ->
              Result.bind (By_fields.given arguments "message_ts") (fun ts ->
                  Result.bind
                    (call "conversations.replies"
                       ([ ("channel", field "id" room); ("ts", ts); ("limit", string_of_int (By_fields.number arguments "limit" ~default:100)) ] @ passed arguments [ "cursor" ]))
                    (fun reply ->
                      match listed "messages" reply with
                      | parent :: replies -> Ok (`Assoc [ ("channel", summary room); ("messages", `List (message parent :: List.map (threaded ts) replies)) ])
                      | [] -> Error (Tool.unknown "message" (`String ts))))));
    };
    {
      name = "slack_search_public";
      about = "Messages in public channels that match the query, newest first. Needs a user token.";
      access = Tool.Reads;
      fields = search_fields;
      run = search;
    };
    {
      name = "slack_search_public_and_private";
      about = "Messages in public and private channels that match the query, newest first. Needs a user token.";
      access = Tool.Reads;
      fields = search_fields;
      run = search;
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
          Result.bind (By_fields.given arguments "query") (fun query ->
              Result.map
                (fun users ->
                  `Assoc
                    [
                      ( "users",
                        `List
                          (limited arguments ~default:100
                             (List.map profile
                                (List.filter
                                   (fun user ->
                                     mentions
                                       ~within:(String.concat " " [ field "name" user; real user; field "title" (at "profile" user); field "email" (at "profile" user) ])
                                       query)
                                   users))) );
                    ])
                (Lazy.force directory)));
    };
    {
      name = "slack_read_user_profile";
      about = "A user's profile: name, title, email, time zone and status; the bot's own without user_id.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "user_id" `String "User id, e.g. U01";
          By_fields.optional "include_locale" `Boolean "Locale fields";
          By_fields.optional "response_format" (`Choice [ "detailed"; "concise" ]) "Detail";
        ];
      run =
        (fun arguments ->
          Result.bind
            (Option.fold ~none:(Result.map (field "user_id") (call "auth.test" [])) ~some:Result.ok (By_fields.text arguments "user_id"))
            (fun id -> Result.map (fun reply -> `Assoc [ ("user", profile (at "user" reply)) ]) (call "users.info" [ ("user", id) ])));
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
          outgoing arguments (fun id text ->
              Result.map
                (fun reply ->
                  `Assoc
                    [
                      ("ok", `Bool true);
                      ("channel", `String (field "channel" reply));
                      ("ts", `String (field "ts" reply));
                      ("message", Option.fold ~none:(message (at "message" reply)) ~some:(fun parent -> threaded parent (at "message" reply)) (By_fields.text arguments "thread_ts"));
                    ])
                (call "chat.postMessage" ([ ("channel", id); ("text", text) ] @ passed arguments [ "thread_ts" ] @ broadcast arguments))));
    };
    {
      name = "slack_send_message_draft";
      about = "Save a message as a draft. Slack keeps no drafts for bots, so this always fails live.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "channel_id" `String "Channel id";
          By_fields.required "message" `String "Draft text";
          By_fields.optional "thread_ts" `String "Parent message timestamp";
        ];
      run =
        (fun _ ->
          Error { Tool.code = "slack_no_drafts"; id = `String "drafts"; text = "Slack's Web API keeps no drafts for a bot; send the message or schedule it" });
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
          outgoing arguments (fun id text ->
              Result.bind (By_fields.given_number arguments "post_at") (fun at_time ->
                  Result.map
                    (fun reply ->
                      `Assoc
                        [
                          ("ok", `Bool true);
                          ("scheduled_message_id", `String (field "scheduled_message_id" reply));
                          ("channel", `String (field "channel" reply));
                          ("post_at", `Int (number "post_at" reply));
                        ])
                    (call "chat.scheduleMessage"
                       ([ ("channel", id); ("text", text); ("post_at", string_of_int at_time) ] @ passed arguments [ "thread_ts" ] @ broadcast arguments)))));
    };
    {
      name = "slack_add_reaction";
      about = "Add an emoji reaction to a message.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "channel_id" `String "Channel id";
          By_fields.required "message_ts" `String "Timestamp of the message";
          By_fields.required "emoji" `String "Emoji name without colons, e.g. eyes";
        ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "channel_id") (fun id ->
              Result.bind (By_fields.given arguments "message_ts") (fun ts ->
                  Result.bind (By_fields.given arguments "emoji") (fun emoji ->
                      Result.map (fun _ -> `Assoc [ ("ok", `Bool true) ]) (call "reactions.add" [ ("channel", id); ("timestamp", ts); ("name", emoji) ])))));
    };
    {
      name = "slack_read_workspace";
      about = "The workspace the bot is installed in: id, name and domain.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Result.map
            (fun reply ->
              let team = at "team" reply in
              `Assoc [ ("team", `Assoc [ ("id", `String (field "id" team)); ("name", `String (field "name" team)); ("domain", `String (field "domain" team)) ]) ])
            (call "team.info" []));
    };
  ]

let answers =
  let reactions = Answer.(Many (Fields [ required "name" Text; required "count" Whole; required "users" (Many Text) ])) in
  let post = Answer.[ required "ts" Text; required "user" Text; required "user_name" Text; required "text" Text; required "reactions" reactions ] in
  let message =
    Answer.(
      Fields
        (post
        @ [ required "reply_count" Whole; optional "thread_ts" Text; optional "reply_users" (Many Text); optional "latest_reply" Text ]))
  in
  let room =
    Answer.(
      Fields
        [
          required "id" Text;
          required "name" Text;
          required "topic" Text;
          required "purpose" Text;
          required "is_private" Truth;
          required "unread_count" Whole;
        ])
  in
  let person =
    Answer.(
      Fields
        [
          required "id" Text;
          required "name" Text;
          required "real_name" Text;
          required "tz" Text;
          required "is_bot" Truth;
          required "profile"
            (Fields [ required "title" Text; required "email" Text; required "display_name" Text; required "status_text" Text ]);
        ])
  in
  let found =
    Answer.(
      Fields
        [
          required "messages"
            (Many
               (Fields
                  ((required "channel" (Fields [ required "id" Text; required "name" Text ]) :: post)
                  @ [ optional "thread_ts" Text; required "permalink" Text ])));
          required "total" Whole;
        ])
  in
  Answer.
    [
      ("slack_search_channels", Fields [ required "channels" (Many room) ]);
      ("slack_read_channel", Fields [ required "channel" room; required "messages" (Many message); required "has_more" Truth ]);
      ("slack_read_thread", Fields [ required "channel" room; required "messages" (Many message) ]);
      ("slack_search_public", found);
      ("slack_search_public_and_private", found);
      ("slack_search_users", Fields [ required "users" (Many person) ]);
      ("slack_read_user_profile", Fields [ required "user" person ]);
      ("slack_send_message", Fields [ required "ok" Truth; required "channel" Text; required "ts" Text; required "message" message ]);
      ("slack_send_message_draft", Fields [ required "ok" Truth; required "draft_id" Text; required "channel" Text ]);
      ("slack_schedule_message", Fields [ required "ok" Truth; required "scheduled_message_id" Text; required "channel" Text; required "post_at" Whole ]);
      ("slack_add_reaction", Fields [ required "ok" Truth ]);
      ("slack_read_workspace", Fields [ required "team" (Fields [ required "id" Text; required "name" Text; required "domain" Text ]) ]);
    ]
