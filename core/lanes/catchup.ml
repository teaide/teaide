type speaker = Person of string | Agent of { key : string; name : string } | Chat_agent | Room
type message = { at : float; chat : string; speaker : speaker; words : string }
type joining = Summary | Whole_chat | From_now
type sight = Every_chat | Held_to of string list
type reader = { key : string; joined : float; last : float option; joining : joining; sight : sight }

let bound = 2400
let visible sight messages = match sight with Every_chat -> messages | Held_to chats -> List.filter (fun message -> List.mem message.chat chats) messages

let line message =
  (match message.speaker with Person name | Agent { name; _ } -> name | Chat_agent -> "The chat's agent" | Room -> "The room") ^ ": " ^ message.words

let digest messages =
  let cut text =
    let limit = 200 in
    if String.length text <= limit then text
    else
      let rec back at = if at > 0 && Char.code text.[at] land 0xC0 = 0x80 then back (at - 1) else at in
      String.sub text 0 (back (limit - 3)) ^ "…"
  in
  let lines =
    List.rev_map
      (fun message -> cut (line { message with words = String.trim (List.hd (String.split_on_char '\n' (String.trim message.words))) }))
      messages
  in
  let rec kept taken size = function
    | [] -> taken
    | newest :: older -> if size + String.length newest + 1 > bound - 80 then taken else kept (newest :: taken) (size + String.length newest + 1) older
  in
  let shown = kept [] 0 lines in
  String.concat "\n"
    ((match List.length messages - List.length shown with
     | 0 -> []
     | left -> [ Printf.sprintf "(%d earlier messages left out; Room.read reads them.)" left ])
    @ shown)

let caught reader ~answering messages =
  let others =
    List.filter
      (fun message -> match message.speaker with Agent { key; _ } -> key <> reader.key | Person _ | Chat_agent | Room -> true)
      (visible reader.sight messages)
  in
  let before =
    match String.trim answering with
    | "" -> others
    | wanted ->
        let rec dropped = function
          | [] -> []
          | newest :: older -> if String.ends_with ~suffix:wanted (String.trim newest.words) then older else newest :: dropped older
        in
        List.rev (dropped (List.rev others))
  in
  let told heading = function [] -> "" | some -> heading ^ "\n" ^ String.concat "\n" (List.map line some) in
  match (reader.last, reader.joining) with
  | Some last, _ ->
      told "Said in the room since your last turn:"
        (List.filter (fun message -> message.at > Duration.to_seconds (Duration.of_seconds last)) before)
  | None, Summary -> ( match before with [] -> "" | _ :: _ -> "The room before your first turn, in short:\n" ^ digest before)
  | None, Whole_chat -> told "The chat so far:" before
  | None, From_now -> told "Said in the room since you joined:" (List.filter (fun message -> message.at >= reader.joined) before)
