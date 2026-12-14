type t = { call : string; kind : string; tool : string }

let all =
  List.map
    (fun (call, kind) -> { call; kind; tool = (match call with "brought.ask" -> "chat__say" | _ -> String.concat "__" (String.split_on_char '.' call)) })
    [
      ("people.invite", "person.invite");
      ("people.revoke", "invite.revoke");
      ("phone.pair", "device.pair");
      ("phone.revoke", "device.revoke");
      ("phone.test", "push.test");
      ("phone.wifi", "wifi.set");
      ("cloud.sign_in", "cloud.sign_in");
      ("cloud.sign_out", "cloud.sign_out");
      ("cloud.revoke", "cloud.revoke");
      ("brought.rule", "room.agents_rule");
      ("brought.offers", "room.offers");
      ("brought.bring", "room.bring");
      ("brought.pause", "room.agent_pause");
      ("brought.remove", "room.agent_remove");
      ("brought.answer", "room.owner_answer");
      ("brought.ask", "chat.say");
      ("browse.look", "browser.look");
      ("browse.open", "browser.open");
      ("browse.input", "browser.input");
      ("browse.go", "browser.go");
      ("browse.hand_back", "browser.hand_back");
      ("browse.hover", "browser.hover");
      ("browse.pick", "browser.pick");
      ("browse.pin", "browser.pin");
      ("browse.resolve", "browser.resolve");
      ("browse.logs", "browser.logs");
      ("browse.forget", "browser.forget");
    ]

let of_call call = List.find_opt (fun known -> known.call = call) all
let command call json =
  Option.bind (Result.to_option (Protocol.command_of_json json)) (fun command ->
      match Protocol.command_to_json command with `Assoc (("kind", `String kind) :: _) when kind = call.kind -> Some command | _ -> None)
