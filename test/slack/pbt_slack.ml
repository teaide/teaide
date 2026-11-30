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

let tool name = List.find (fun (tool : Tool.t) -> tool.name = name) (Slack_web.tools (recorded ~failing:`Never))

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
      | Error { Tool.code; id = `String "conversations.history"; text } -> code = "slack_" ^ error && text <> ""
      | Error _ | Ok _ -> false)

let refusals_reach_tools =
  Test.make ~name:"a refused call fails the tool with Slack's error" ~count:(Pbt.count 100) ~print:Fun.id error_word (fun error ->
      let read = List.find (fun (tool : Tool.t) -> tool.name = "slack_read_channel") (Slack_web.tools (recorded ~failing:(`Fails_on ("conversations.history", error)))) in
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
        (fun (tool : Tool.t) ->
          (tool.access = Tool.Changes) = List.mem tool.name [ "slack_send_message"; "slack_send_message_draft"; "slack_schedule_message"; "slack_add_reaction" ])
        (Slack_web.tools (recorded ~failing:`Never)))

let tokens =
  Test.make ~name:"only xox tokens of letters, digits and dashes are accepted" ~count:(Pbt.count 300) ~print:Fun.id Pbt.utf8 (fun text ->
      match Slack_web.token (Some ("xoxb-" ^ text)) with
      | Ok _ -> String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' -> true | _ -> false) text
      | Error _ -> not (String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' -> true | _ -> false) text))

let () = Pbt.run [ read_channel_shape; thread_and_post_shapes; refusals_are_errors; refusals_reach_tools; well_known_refusals; writes_ask_consent; tokens ]
