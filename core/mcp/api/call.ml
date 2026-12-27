type reach = Reads | Shows | Changes
type t = { call : string; kind : string; tool : string; reach : reach }

let all =
  List.map
    (fun (call, kind, reach) -> { call; kind; reach; tool = (match call with "brought.ask" -> "chat__say" | _ -> String.concat "__" (String.split_on_char '.' call)) })
    [
      ("people.invite", "person.invite", Changes);
      ("people.revoke", "invite.revoke", Changes);
      ("phone.pair", "device.pair", Changes);
      ("phone.revoke", "device.revoke", Changes);
      ("phone.decline", "device.decline", Changes);
      ("phone.test", "push.test", Changes);
      ("phone.wifi", "wifi.set", Changes);
      ("cloud.sign_in", "cloud.sign_in", Changes);
      ("cloud.sign_in_stop", "cloud.sign_in_stop", Changes);
      ("cloud.sign_in_reopen", "cloud.sign_in_reopen", Changes);
      ("cloud.sign_out", "cloud.sign_out", Changes);
      ("cloud.revoke", "cloud.revoke", Changes);
      ("cloud.company", "cloud.company", Changes);
      ("brought.rule", "room.agents_rule", Changes);
      ("brought.offers", "room.offers", Reads);
      ("brought.bring", "room.bring", Changes);
      ("brought.pause", "room.agent_pause", Changes);
      ("brought.remove", "room.agent_remove", Changes);
      ("brought.answer", "room.owner_answer", Changes);
      ("brought.ask", "chat.say", Changes);
      ("brought.undo_widget", "widget.undo", Changes);
      ("brought.groom", "groom.step", Changes);
      ("presence.read", "presence.read", Reads);
      ("presence.typing", "presence.typing", Shows);
      ("queue.list", "queue.list", Reads);
      ("queue.raise", "queue.raise", Changes);
      ("queue.send", "queue.send", Changes);
      ("queue.remove", "queue.remove", Changes);
      ("running.look", "question.look", Reads);
      ("running.skip", "question.skip", Changes);
      ("review.remark", "review.remark", Changes);
      ("review.drop", "review.drop", Changes);
      ("review.send", "review.send", Changes);
      ("spend.read", "spend.read", Reads);
      ("plan.read", "plan.read", Reads);
      ("plan.write", "plan.write", Changes);
      ("plan.retitle", "plan.retitle", Changes);
      ("plan.give", "plan.give", Changes);
      ("browse.look", "browser.look", Reads);
      ("browse.fit", "browser.fit", Changes);
      ("browse.open", "browser.open", Changes);
      ("browse.input", "browser.input", Changes);
      ("browse.go", "browser.go", Changes);
      ("browse.copy", "browser.copy", Changes);
      ("browse.hand_back", "browser.hand_back", Changes);
      ("browse.hover", "browser.hover", Shows);
      ("browse.pick", "browser.pick", Reads);
      ("browse.pin", "browser.pin", Changes);
      ("browse.resolve", "browser.resolve", Changes);
      ("browse.pins", "browser.pins", Reads);
      ("browse.logs", "browser.logs", Reads);
      ("browse.forget", "browser.forget", Changes);
      ("bars.place", "bar.place", Changes);
    ]

let of_call call = List.find_opt (fun known -> known.call = call) all
let command call json =
  Option.bind (Result.to_option (Protocol.command_parsed json)) (fun command ->
      match Protocol.command_kind command = call.kind with true -> Some command | false -> None)
