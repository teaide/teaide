type recalled = { turn : Conversation.turn; text : string; fit : Protocol.fit }

let kept ~item ~total turns =
  let said (turn : Conversation.turn) =
    match turn.turn with Said { text; _ } | Answered { text; _ } -> text | Unanswered _ -> "(not answered)" | Moved { into; _ } -> "(moved to " ^ into ^ ")" | Acted _ -> "(a line of work)"
  in
  let rec walk room kept = function
    | [] -> kept
    | turn :: older -> (
        let text, fit = Assist.Clip.cut ~room:(min item room) (said turn) in
        match fit with
        | Protocol.Left_out -> kept
        | Whole | Clipped _ -> walk (room - String.length text) ({ turn; text; fit } :: kept) older)
  in
  walk total [] (List.rev turns)

let prompt (conversation : Conversation.t) =
  let quoted text = String.concat "&quot;" (String.split_on_char '"' text) in
  let recalled = kept ~item:Assist.Context.item_cap ~total:Assist.Context.total_cap conversation.turns in
  match recalled with
  | [] -> ""
  | _ :: _ ->
      String.concat "\n"
        ((Printf.sprintf "<conversation title=\"%s\" earlier=\"%d\">" (quoted conversation.title)
            (List.length conversation.turns - List.length recalled)
         :: List.map
              (fun { turn; text; fit } ->
                Printf.sprintf "<turn kind=\"%s\" author=\"%s\"%s>\n%s\n</turn>"
                  (match turn.turn with Said _ -> "question" | Answered _ -> "answer" | Unanswered _ -> "unanswered" | Moved _ -> "moved" | Acted _ -> "acted")
                  (quoted (match turn.author with Person { name; _ } -> name | Assistant { model } -> "assistant " ^ model))
                  (match fit with Protocol.Clipped { kept; total } -> Printf.sprintf " clipped=\"%d of %d\"" kept total | Whole | Left_out -> "")
                  text)
              recalled)
        @ [ "</conversation>" ])
