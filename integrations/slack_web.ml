(** A bot token that is safe to hand to curl: xox…, then letters, digits and dashes. *)
type token = Token of string

(** One Slack Web API method called with form arguments, answered with its reply or a tool failure. *)
type call = string -> (string * string) list -> (Yojson.Safe.t, Tool.failure) result

open Jsonkit.Primitives

module Wire = struct
  type reaction = { name : string; count : int; users : string list } [@@deriving to_json, jsonschema]

  type message = {
    ts : string;
    user : string;
    user_name : string;
    text : string;
    reactions : reaction list;
    thread_ts : string option; [@option] [@drop_default]
    reply_count : int;
    reply_users : string list option; [@option] [@drop_default]
    latest_reply : string option; [@option] [@drop_default]
  }
  [@@deriving to_json, jsonschema]

  type channel = { id : string; name : string; topic : string; purpose : string; is_private : bool; unread_count : int }
  [@@deriving to_json, jsonschema]

  type profile = { title : string; email : string; display_name : string; status_text : string } [@@deriving to_json, jsonschema]

  type person = { id : string; name : string; real_name : string; tz : string; is_bot : bool; profile : profile }
  [@@deriving to_json, jsonschema]

  type channel_search = { channels : channel list } [@@deriving to_json, jsonschema]
  type history = { channel : channel; messages : message list; has_more : bool } [@@deriving to_json, jsonschema]
  type thread = { channel : channel; messages : message list } [@@deriving to_json, jsonschema]
  type people = { users : person list } [@@deriving to_json, jsonschema]
  type user = { user : person } [@@deriving to_json, jsonschema]
  type sent = { ok : bool; channel : string; ts : string; message : message } [@@deriving to_json, jsonschema]
  type scheduled = { ok : bool; scheduled_message_id : string; channel : string; post_at : int } [@@deriving to_json, jsonschema]
  type accepted = { ok : bool } [@@deriving to_json, jsonschema]
  type team = { id : string; name : string; domain : string } [@@deriving to_json, jsonschema]
  type workspace = { team : team } [@@deriving to_json, jsonschema]

  type channel_ref = { id : string; name : string } [@@deriving to_json, jsonschema]
  type match_ = {
    channel : channel_ref;
    ts : string;
    user : string;
    user_name : string;
    text : string;
    reactions : reaction list;
    thread_ts : string option; [@option] [@drop_default]
    permalink : string;
  }
  [@@deriving to_json, jsonschema]

  type search = { messages : match_ list; total : int } [@@deriving jsonschema]
  type draft = { ok : bool; draft_id : string; channel : string } [@@deriving jsonschema]

  module Read = struct
    open Derived.Lenient

    type answer = { ok : bool option; [@option] error : string option; [@option] needed : string option [@option] }
    [@@deriving of_json]
  end
end

let token = function
  | Some text
    when String.starts_with ~prefix:"xox" text
         && String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' -> true | _ -> false) text ->
      Ok (Token text)
  | Some _ -> Error "SLACK_BOT_TOKEN is not a Slack token (xoxb-…)"
  | None -> Error "SLACK_BOT_TOKEN is not set; paste the bot token in Integrations → Slack"

let answer meth json =
  let given = Result.to_option (Derived.read Wire.Read.answer_of_json json) in
  let refused error =
    let text =
      match error with
      | "not_in_channel" -> "The TeaIDE bot is not in this channel; run /invite @TeaIDE in it"
      | "channel_not_found" -> "No such channel, or the bot cannot see it; run /invite @TeaIDE in it"
      | "not_authed" | "invalid_auth" | "token_revoked" | "token_expired" | "account_inactive" ->
          "The Slack bot token is missing, invalid or revoked; paste a fresh xoxb token in Integrations → Slack"
      | "missing_scope" ->
          Printf.sprintf "The Slack app lacks the scope %s; add it to the app's manifest and reinstall the app"
            (Option.value ~default:"it needs" (Option.bind given (fun answer -> answer.needed)))
      | "not_allowed_token_type" -> meth ^ " needs a user token; a bot token cannot call it"
      | "ratelimited" -> "Slack is rate limiting TeaIDE; try again in a minute"
      | "user_not_found" | "users_not_found" -> "No such Slack user"
      | "message_not_found" | "thread_not_found" -> "No such message"
      | "already_reacted" -> "That reaction is already there"
      | other -> Printf.sprintf "Slack refused %s: %s" meth other
    in
    Error { Tool.code = "slack_" ^ error; id = Tool.Named meth; text }
  in
  match given with
  | Some { ok = Some true; _ } -> Ok json
  | Some { error = Some error; _ } -> refused error
  | Some _ | None -> refused "unreadable_reply"

let curl (Token token) : call =
 fun meth arguments ->
  let unreachable report = Error { Tool.code = "slack_unreachable"; id = Tool.Named meth; text = "No answer from slack.com: " ^ report } in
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
  let at key json =
    match Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) json with
    | Ok (Derived.Keyed.Keyed fields) -> Option.fold ~none:`Null ~some:Derived.Foreign.given (List.assoc_opt key fields)
    | Error _ -> `Null
  in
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
  let strings = List.filter_map (function `String text -> Some text | _ -> None) in
  let post json : Wire.message =
    let user = match field "user" json with "" -> field "bot_id" json | id -> id in
    {
      ts = field "ts" json;
      user;
      user_name = (match field "username" json with "" -> Option.value ~default:user (person user) | name -> name);
      text = Slack_mention.rendered ~user:person ~room (Slack_mention.parse (field "text" json));
      reactions =
        List.map
          (fun reaction : Wire.reaction ->
            { name = field "name" reaction; count = number "count" reaction; users = strings (listed "users" reaction) })
          (listed "reactions" json);
      thread_ts = None;
      reply_count = 0;
      reply_users = None;
      latest_reply = None;
    }
  in
  let message json : Wire.message =
    let given = post json in
    match number "reply_count" json with
    | count when count > 0 ->
        { given with thread_ts = Some (field "thread_ts" json); reply_count = count;
          reply_users = Some (strings (listed "reply_users" json)); latest_reply = Some (field "latest_reply" json) }
    | _ -> given
  in
  let threaded parent json : Wire.message = { (post json) with thread_ts = Some parent } in
  let summary json : Wire.channel =
    {
      id = field "id" json;
      name = field "name" json;
      topic = field "value" (at "topic" json);
      purpose = field "value" (at "purpose" json);
      is_private = (at "is_private" json = `Bool true);
      unread_count = number "unread_count" json;
    }
  in
  let profile json : Wire.person =
    let about = at "profile" json in
    {
      id = field "id" json;
      name = field "name" json;
      real_name = real json;
      tz = field "tz" json;
      is_bot = (at "is_bot" json = `Bool true);
      profile =
        { title = field "title" about; email = field "email" about;
          display_name = (match field "display_name" about with "" -> field "name" json | name -> name);
          status_text = field "status_text" about };
    }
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
        id = Tool.Named "search.messages";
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
                  let matches room =
                    mentions ~within:(String.concat " " [ field "name" room; field "value" (at "topic" room); field "value" (at "purpose" room) ]) query
                  in
                  (Wire.channel_search_to_json
                     { channels = limited arguments ~default:100 (List.map summary (List.filter matches (listed "channels" reply))) }
                    :> Yojson.Safe.t))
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
                  (Wire.history_to_json
                     { channel = summary room; messages = List.map message (listed "messages" reply); has_more = (at "has_more" reply = `Bool true) }
                    :> Yojson.Safe.t))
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
                      | parent :: replies -> Ok (Wire.thread_to_json { channel = summary room; messages = message parent :: List.map (threaded ts) replies } :> Yojson.Safe.t)
                      | [] -> Error (Tool.unknown "message" (`Named ts))))));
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
                  let matches user =
                    mentions
                      ~within:(String.concat " " [ field "name" user; real user; field "title" (at "profile" user); field "email" (at "profile" user) ])
                      query
                  in
                  (Wire.people_to_json { users = limited arguments ~default:100 (List.map profile (List.filter matches users)) } :> Yojson.Safe.t))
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
            (fun id -> Result.map (fun reply -> (Wire.user_to_json { user = profile (at "user" reply) } :> Yojson.Safe.t)) (call "users.info" [ ("user", id) ])));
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
                  let message =
                    Option.fold ~none:(message (at "message" reply)) ~some:(fun parent -> threaded parent (at "message" reply)) (By_fields.text arguments "thread_ts")
                  in
                  (Wire.sent_to_json { ok = true; channel = field "channel" reply; ts = field "ts" reply; message } :> Yojson.Safe.t))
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
          Error { Tool.code = "slack_no_drafts"; id = Tool.Named "drafts"; text = "Slack's Web API keeps no drafts for a bot; send the message or schedule it" });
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
                      (Wire.scheduled_to_json
                         { ok = true; scheduled_message_id = field "scheduled_message_id" reply; channel = field "channel" reply; post_at = number "post_at" reply }
                        :> Yojson.Safe.t))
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
                      Result.map (fun _ -> (Wire.accepted_to_json { ok = true } :> Yojson.Safe.t)) (call "reactions.add" [ ("channel", id); ("timestamp", ts); ("name", emoji) ])))));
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
              (Wire.workspace_to_json { team = { id = field "id" team; name = field "name" team; domain = field "domain" team } } :> Yojson.Safe.t))
            (call "team.info" []));
    };
  ]

let answers =
  Wire.
    [
      ("slack_search_channels", channel_search_jsonschema);
      ("slack_read_channel", history_jsonschema);
      ("slack_read_thread", thread_jsonschema);
      ("slack_search_public", search_jsonschema);
      ("slack_search_public_and_private", search_jsonschema);
      ("slack_search_users", people_jsonschema);
      ("slack_read_user_profile", user_jsonschema);
      ("slack_send_message", sent_jsonschema);
      ("slack_send_message_draft", draft_jsonschema);
      ("slack_schedule_message", scheduled_jsonschema);
      ("slack_add_reaction", accepted_jsonschema);
      ("slack_read_workspace", workspace_jsonschema);
    ]
