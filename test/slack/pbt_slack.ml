open QCheck2

let users =
  {|{"ok":true,"members":[
     {"id":"U01","name":"anya","real_name":"Anya Volkova","tz":"Europe/Moscow","is_bot":false,
      "profile":{"title":"Team lead","email":"anya@example.com","display_name":"anya","status_text":"Release 2.4"}},
     {"id":"U02","name":"igor","real_name":"Igor Smirnov","tz":"Europe/Moscow","is_bot":false,
      "profile":{"title":"Backend engineer","email":"igor@example.com","display_name":"","status_text":""}}]}|}

let info =
  {|{"ok":true,"channel":{"id":"C01","name":"dev","is_private":false,
     "topic":{"value":"Release Friday","creator":"U01","last_set":0},"purpose":{"value":"Engineering","creator":"U01","last_set":0}}}|}

let history =
  {|{"ok":true,"has_more":true,"messages":[
     {"type":"message","user":"U02","text":"PR #212 needs a review","ts":"1700000100.000200",
      "thread_ts":"1700000100.000200","reply_count":2,"reply_users":["U01","U02"],"latest_reply":"1700000300.000400",
      "reactions":[{"name":"eyes","users":["U01"],"count":1}]},
     {"type":"message","subtype":"bot_message","bot_id":"B07","username":"Sentry","text":"TypeError in checkout.ts","ts":"1700000000.000100"}]}|}

let recorded ~failing : Slack_web.call =
 fun meth _ ->
  let reply =
    match (meth, failing) with
    | m, `Fails_on (wanted, error) when m = wanted -> Printf.sprintf {|{"ok":false,"error":%S,"needed":"channels:history"}|} error
    | "users.list", _ -> users
    | "conversations.info", _ -> info
    | "conversations.history", _ -> history
    | "conversations.replies", _ ->
        {|{"ok":true,"messages":[{"user":"U02","text":"PR #212 needs a review","ts":"1700000100.000200","thread_ts":"1700000100.000200","reply_count":1,"reply_users":["U01"],"latest_reply":"1700000300.000400"},
                                 {"user":"U01","text":"Taking it","ts":"1700000300.000400","thread_ts":"1700000100.000200"}]}|}
    | "chat.postMessage", _ -> {|{"ok":true,"channel":"C01","ts":"1700000400.000500","message":{"user":"U01","text":"Shipped","ts":"1700000400.000500"}}|}
    | _ -> {|{"ok":false,"error":"unknown_method"}|}
  in
  Slack_web.answer meth (Yojson.Safe.from_string reply)

let tool name = List.find (fun (tool : By_fields.t) -> tool.name = name) (Slack_web.tools (recorded ~failing:`Never))

let read_channel_shape =
  Test.make ~name:"conversations.history maps to the demo slack_read_channel shape" ~count:1 Gen.unit (fun () ->
      let expected =
        Yojson.Safe.from_string
          {|{"channel":{"id":"C01","name":"dev","topic":"Release Friday","purpose":"Engineering","is_private":false,"unread_count":0},
             "messages":[
               {"ts":"1700000100.000200","user":"U02","user_name":"Igor Smirnov","text":"PR #212 needs a review",
                "reactions":[{"name":"eyes","count":1,"users":["U01"]}],
                "thread_ts":"1700000100.000200","reply_count":2,"reply_users":["U01","U02"],"latest_reply":"1700000300.000400"},
               {"ts":"1700000000.000100","user":"B07","user_name":"Sentry","text":"TypeError in checkout.ts","reactions":[],"reply_count":0}],
             "has_more":true}|}
      in
      match (tool "slack_read_channel").run (`Assoc [ ("channel_id", `String "C01") ]) with
      | Ok answer when Yojson.Safe.equal answer expected -> true
      | Ok answer -> Test.fail_reportf "got %s" (Yojson.Safe.pretty_to_string answer)
      | Error failure -> Test.fail_reportf "%s" failure.text)

let thread_and_post_shapes =
  Test.make ~name:"replies and chat.postMessage map to the demo thread and send shapes" ~count:1 Gen.unit (fun () ->
      let thread = (tool "slack_read_thread").run (`Assoc [ ("channel_id", `String "C01"); ("message_ts", `String "1700000100.000200") ]) in
      let sent = (tool "slack_send_message").run (`Assoc [ ("channel_id", `String "C01"); ("message", `String "Shipped") ]) in
      match (thread, sent) with
      | Ok thread, Ok sent ->
          let open Yojson.Safe.Util in
          let replies = to_list (member "messages" thread) in
          List.length replies = 2
          && member "reply_count" (List.hd replies) = `Int 1
          && member "thread_ts" (List.nth replies 1) = `String "1700000100.000200"
          && member "user_name" (List.nth replies 1) = `String "Anya Volkova"
          && member "ts" sent = `String "1700000400.000500"
          && member "reply_count" (member "message" sent) = `Int 0
      | Error failure, _ | _, Error failure -> Test.fail_reportf "%s" failure.text)

let error_word = Gen.(map (String.concat "_") (list_size (int_range 1 3) (string_size ~gen:(char_range 'a' 'z') (int_range 1 8))))

let refusals_are_errors =
  Test.make ~name:"ok:false becomes a slack_<error> failure naming the method" ~count:(Pbt.count 300) ~print:Fun.id error_word (fun error ->
      match Slack_web.answer "conversations.history" (`Assoc [ ("ok", `Bool false); ("error", `String error) ]) with
      | Error { Tool.code; id = Tool.Named "conversations.history"; text } -> code = "slack_" ^ error && text <> ""
      | Error _ | Ok _ -> false)

let refusals_reach_tools =
  Test.make ~name:"a refused call fails the tool with Slack's error" ~count:(Pbt.count 100) ~print:Fun.id error_word (fun error ->
      let read = List.find (fun (tool : By_fields.t) -> tool.name = "slack_read_channel") (Slack_web.tools (recorded ~failing:(`Fails_on ("conversations.history", error)))) in
      match read.run (`Assoc [ ("channel_id", `String "C01") ]) with Error failure -> failure.code = "slack_" ^ error | Ok _ -> false)

let well_known_refusals =
  Test.make ~name:"not_in_channel and missing_scope tell what to do" ~count:1 Gen.unit (fun () ->
      let said error =
        Result.fold ~ok:(fun _ -> "") ~error:(fun (failure : Tool.failure) -> failure.text)
          (Slack_web.answer "m" (`Assoc [ ("ok", `Bool false); ("error", `String error); ("needed", `String "chat:write") ]))
      in
      let has needle text = match Str.search_forward (Str.regexp_string needle) text 0 with _ -> true | exception Not_found -> false in
      has "/invite @TeaIDE" (said "not_in_channel") && has "chat:write" (said "missing_scope"))

let writes_ask_consent =
  Test.make ~name:"posting, scheduling and reacting are changes; reading is not" ~count:1 Gen.unit (fun () ->
      List.for_all
        (fun (tool : By_fields.t) ->
          (tool.access = Tool.Changes) = List.mem tool.name [ "slack_send_message"; "slack_send_message_draft"; "slack_schedule_message"; "slack_add_reaction" ])
        (Slack_web.tools (recorded ~failing:`Never)))

let tokens =
  Test.make ~name:"only xox tokens of letters, digits and dashes are accepted" ~count:(Pbt.count 300) ~print:Fun.id Pbt.utf8 (fun text ->
      match Slack_web.token (Some ("xoxb-" ^ text)) with
      | Ok _ -> String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' -> true | _ -> false) text
      | Error _ -> not (String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' -> true | _ -> false) text))

let people = [ ("U01", "Anya Volkova"); ("U02", "Igor Smirnov") ]
let rooms = [ ("C01", "dev"); ("C02", "incidents") ]

(** A mention as Slack writes it, and what a reader sees in its place. *)
type mention = { written : string; seen : string }

let mentions =
  let open Gen in
  let id prefix = map (fun tail -> prefix ^ tail) (string_size ~gen:(oneof [ char_range 'A' 'Z'; char_range '0' '9' ]) (int_range 1 9)) in
  let label = string_size ~gen:(oneof [ char_range 'a' 'z'; pure ' '; pure '-'; pure '@' ]) (int_range 1 10) in
  let known table = oneof_list table in
  oneof
    [
      map (fun (id, name) -> { written = "<@" ^ id ^ ">"; seen = "@" ^ name }) (known people);
      map (fun id -> { written = "<@" ^ id ^ ">"; seen = "@" ^ id }) (id "U9");
      map (fun (id, label) -> { written = "<@" ^ id ^ "|" ^ label ^ ">"; seen = "@" ^ label }) (pair (id "U9") label);
      map (fun (id, name) -> { written = "<#" ^ id ^ ">"; seen = "#" ^ name }) (known rooms);
      map (fun (id, label) -> { written = "<#" ^ id ^ "|" ^ label ^ ">"; seen = "#" ^ label }) (pair (id "C9") label);
      map (fun id -> { written = "<#" ^ id ^ ">"; seen = "#" ^ id }) (id "C9");
      map (fun who -> { written = "<!" ^ who ^ ">"; seen = "@" ^ who }) (oneof_list [ "here"; "channel"; "everyone" ]);
      map (fun (id, label) -> { written = "<!subteam^" ^ id ^ "|@" ^ label ^ ">"; seen = "@" ^ label }) (pair (id "S") label);
      map (fun id -> { written = "<!subteam^" ^ id ^ ">"; seen = "@" ^ id }) (id "S");
      map (fun label -> { written = "<https://example.com/a?b=1|" ^ label ^ ">"; seen = label }) label;
      pure { written = "<https://example.com/x>"; seen = "https://example.com/x" };
      pure { written = "<mailto:anya@example.com|anya@example.com>"; seen = "anya@example.com" };
      pure { written = "<!date^1700000000^{date}|Nov 14>"; seen = "Nov 14" };
    ]

let plain = Gen.map (String.concat "") (Gen.list_size (Gen.int_range 0 6) (Gen.oneof [ Pbt.utf8; Gen.oneof_list [ ">"; "&lt;"; "|"; "@U01"; "#dev"; " " ] ]))
let without_opening text = String.concat "" (String.split_on_char '<' text)

let mentions_read =
  Test.make ~name:"mentions read as names; the text around them is unchanged and an unknown id stays readable" ~count:(Pbt.count 500)
    ~print:(fun (first, rest) -> String.concat "" (first :: List.concat_map (fun (mention, text) -> [ mention.written; text ]) rest))
    Gen.(pair (map without_opening plain) (list_size (int_range 0 5) (pair mentions (map without_opening plain))))
    (fun (first, rest) ->
      let written = String.concat "" (first :: List.concat_map (fun (mention, text) -> [ mention.written; text ]) rest) in
      let expected = String.concat "" (first :: List.concat_map (fun (mention, text) -> [ mention.seen; text ]) rest) in
      let seen = Slack_mention.rendered ~user:(fun id -> List.assoc_opt id people) ~room:(fun id -> List.assoc_opt id rooms) (Slack_mention.parse written) in
      seen = expected || Test.fail_reportf "saw %S, expected %S" seen expected)

let stray_brackets =
  Test.make ~name:"text with no mention reads exactly as written, stray angle brackets included" ~count:(Pbt.count 500) ~print:Fun.id
    Gen.(map (String.concat "") (list_size (int_range 0 8) (oneof [ Pbt.utf8; oneof_list [ "<"; ">"; "<>"; "a < b"; "<<"; "x>y" ] ])))
    (fun text ->
      let no_mention =
        List.for_all (function Slack_mention.Plain _ -> true | User _ | Room _ | Everyone _ | Group _ | Link _ | Marked _ -> false) (Slack_mention.parse text)
      in
      (not no_mention) || Slack_mention.rendered ~user:(fun _ -> None) ~room:(fun _ -> None) (Slack_mention.parse text) = text)

let mentions_in_channels =
  Test.make ~name:"a channel read live shows mentions by name" ~count:1 Gen.unit (fun () ->
      let call : Slack_web.call =
       fun meth arguments ->
        Slack_web.answer meth
          (Yojson.Safe.from_string
             (match (meth, arguments) with
             | "users.list", _ -> users
             | "conversations.info", [ ("channel", "C02") ] -> {|{"ok":true,"channel":{"id":"C02","name":"incidents"}}|}
             | "conversations.info", [ ("channel", "C77") ] -> {|{"ok":false,"error":"channel_not_found"}|}
             | "conversations.info", _ -> info
             | "conversations.history", _ ->
                 {|{"ok":true,"messages":[{"user":"U02","ts":"1.1","text":"<@U01> see <#C02>, <#C77> and <@U404> <!here>"}]}|}
             | _ -> {|{"ok":false,"error":"unknown_method"}|}))
      in
      let read = List.find (fun (tool : By_fields.t) -> tool.name = "slack_read_channel") (Slack_web.tools call) in
      match read.run (`Assoc [ ("channel_id", `String "C01") ]) with
      | Ok answer -> (
          match Yojson.Safe.Util.(member "messages" answer |> to_list |> List.map (fun message -> member "text" message)) with
          | [ `String "@Anya Volkova see #incidents, #C77 and @U404 @here" ] -> true
          | other -> Test.fail_reportf "got %s" (Yojson.Safe.to_string (`List other)))
      | Error failure -> Test.fail_reportf "%s" failure.text)

let rec fits (shape : Yojson.Basic.t) (json : Yojson.Safe.t) =
  let open Yojson.Basic.Util in
  match (member "anyOf" shape, member "type" shape, json) with
  | `List alternatives, _, value -> List.exists (fun alternative -> fits alternative value) alternatives
  | _, `String "string", `String _ | _, `String "integer", `Int _ | _, `String "boolean", `Bool _ | _, `String "null", `Null -> true
  | _, `List types, value -> List.exists (fun kind -> fits (`Assoc [ ("type", kind) ]) value) types
  | _, `String "array", `List items -> List.for_all (fits (member "items" shape)) items
  | _, `String "object", `Assoc members ->
      let required = member "required" shape |> to_option to_list |> Option.value ~default:[] |> List.map to_string in
      let properties = member "properties" shape |> to_assoc in
      List.for_all (fun key -> List.mem_assoc key members) required
      && List.for_all (fun (name, property) -> Option.fold ~none:true ~some:(fits property) (List.assoc_opt name members)) properties
  | _ -> false

let answers_are_typed =
  Test.make ~name:"every live Slack tool declares a typed answer, and its recorded answers fit it" ~count:1 Gen.unit (fun () ->
      let tools = Slack_web.tools (recorded ~failing:`Never) in
      let declared = List.for_all (fun (tool : By_fields.t) -> List.mem_assoc tool.name Slack_web.answers) tools in
      let answered name arguments =
        match ((List.find (fun (tool : By_fields.t) -> tool.name = name) tools).run (`Assoc arguments), List.assoc_opt name Slack_web.answers) with
        | Ok answer, Some shape -> fits shape answer || Test.fail_reportf "%s answered %s" name (Yojson.Safe.to_string answer)
        | Error failure, _ -> Test.fail_reportf "%s: %s" name failure.text
        | Ok _, None -> Test.fail_reportf "%s has no answer" name
      in
      declared
      && answered "slack_read_channel" [ ("channel_id", `String "C01") ]
      && answered "slack_read_thread" [ ("channel_id", `String "C01"); ("message_ts", `String "1700000100.000200") ]
      && answered "slack_send_message" [ ("channel_id", `String "C01"); ("message", `String "Shipped") ]
      && answered "slack_search_users" [ ("query", `String "a") ])

let () =
  Pbt.run
    [
      read_channel_shape;
      thread_and_post_shapes;
      refusals_are_errors;
      refusals_reach_tools;
      well_known_refusals;
      writes_ask_consent;
      tokens;
      mentions_read;
      stray_brackets;
      mentions_in_channels;
      answers_are_typed;
    ]
