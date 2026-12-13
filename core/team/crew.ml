type brand = Anthropic | Openai | Alibaba
type t = { name : string; model : string; brand : brand option }

let in_chat room ~mark events =
  let named model =
    let first = Option.value ~default:model (List.find_opt (fun word -> word <> "") (String.split_on_char ' ' (String.trim model))) in
    let lowered = String.lowercase_ascii first in
    let program = List.nth (List.rev (String.split_on_char '/' lowered)) 0 in
    let starts prefix = String.starts_with ~prefix lowered in
    if program = "codex" || starts "gpt-" then { name = "Codex"; model; brand = Some Openai }
    else if program = "claude" || starts "claude-" || List.mem lowered [ "sonnet"; "opus"; "haiku"; "fable" ] then { name = "Claude"; model; brand = Some Anthropic }
    else if starts "qwen" then { name = "Qwen"; model; brand = Some Alibaba }
    else { name = first; model; brand = None }
  in
  let ran =
    List.rev
      (snd
         (List.fold_left
            (fun (reader, kept) (event : Protocol.event) ->
              let reader, shown = Sight.shown reader event in
              ( reader,
                match Option.map (fun (event : Protocol.event) -> event.body) shown with
                | Some (Budget_tick { model = Some model; _ }) -> model :: kept
                | Some _ | None -> kept ))
            (Sight.Held (Sight.hold room), [])
            events))
  in
  List.rev
    (List.fold_left
       (fun kept model ->
         let agent = named model in
         Option.fold ~none:(agent :: kept) ~some:(fun _ -> kept) (List.find_opt (fun (known : t) -> known.name = agent.name) kept))
       []
       (List.filter (fun model -> String.trim model <> "") (Option.to_list mark @ ran)))
