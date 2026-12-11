module Words = Set.Make (String)

type entry = { id : Ulid.t; updated : Stamp.t; title : Words.t; body : Words.t }
type t = entry list

let words text =
  let separator c = Char.code c < 0x80 && not ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')) in
  Words.of_list
    (List.filter (fun word -> word <> "")
       (String.split_on_char ' ' (String.map (fun c -> if separator c then ' ' else c) (String.lowercase_ascii text))))

let build conversations =
  List.map
    (fun (conversation : Conversation.t) ->
      {
        id = conversation.id;
        updated = conversation.updated;
        title = words conversation.title;
        body =
          words
            (String.concat " "
               (List.map
                  (fun (turn : Conversation.turn) ->
                    match turn.turn with
                    | Said { text; _ } | Answered { text; _ } -> text
                    | Unanswered _ | Moved _ | Acted _ -> "")
                  conversation.turns));
      })
    conversations

let search t query =
  let wanted = Words.elements (words query) in
  let starts set word = Words.exists (fun known -> String.starts_with ~prefix:word known) set in
  List.map snd
    (List.sort
       (fun ((score, one) : int * entry) (other_score, other) ->
         match Int.compare other_score score with 0 -> Stamp.compare other.updated one.updated | order -> order)
       (List.filter_map
          (fun entry ->
            if List.for_all (fun word -> starts entry.title word || starts entry.body word) wanted then
              Some (List.length (List.filter (starts entry.title) wanted), entry)
            else None)
          t))
  |> List.map (fun (entry : entry) -> entry.id)
