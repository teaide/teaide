let markdown (conversation : Conversation.t) =
  let time (stamp : Stamp.t) =
    let t = Unix.gmtime (Duration.to_seconds (Duration.of_ms stamp.time)) in
    Printf.sprintf "%04d-%02d-%02d %02d:%02d UTC" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min
  in
  let who (author : Author.t) = match author with Person { name; _ } -> name | Assistant { model } -> "Assistant (" ^ model ^ ")" in
  let turn (turn : Conversation.turn) =
    let heading = Printf.sprintf "### %s · %s" (who turn.author) (time turn.stamp) in
    match turn.turn with
    | Said { text; _ } -> String.concat "\n\n" [ heading; String.concat "\n" (List.map (fun line -> "> " ^ line) (String.split_on_char '\n' text)) ]
    | Answered { text; sources; _ } ->
        String.concat "\n\n"
          ([ heading; text ]
          @
          match sources with
          | [] -> []
          | _ :: _ ->
              [
                "Sources:\n\n"
                ^ String.concat "\n"
                    (List.map
                       (fun (source : Protocol.citation) ->
                         Printf.sprintf "- `%s%s`" source.path (Option.fold ~none:"" ~some:(fun line -> ":" ^ string_of_int line) source.line))
                       sources);
              ])
    | Unanswered _ -> String.concat "\n\n" [ heading; "_Not answered._" ]
    | Moved { into; _ } -> String.concat "\n\n" [ heading; "_Moved to " ^ into ^ "._" ]
    | Acted _ -> heading
  in
  String.concat "\n\n"
    ([
       "# " ^ conversation.title;
       Printf.sprintf "_Conversation %s, started by %s on %s, %s._" (Ulid.to_string conversation.id) (who conversation.starter)
         (time conversation.started)
         (match conversation.visibility with Shared -> "shared" | Private -> "private");
     ]
    @ List.map turn conversation.turns)
  ^ "\n"
