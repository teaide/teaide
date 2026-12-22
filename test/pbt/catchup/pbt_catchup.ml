open QCheck2

let chats = [ "room"; "other"; "third" ]
let marker number = Printf.sprintf "<said-%d>" number

let messages =
  Gen.(
    map
      (fun drawn ->
        List.mapi
          (fun number (gap, chat, speaker, words) ->
            ({ Lanes.Catchup.at = float_of_int (number * 10 + gap); chat; speaker; words = words ^ " " ^ marker number } : Lanes.Catchup.message))
          drawn)
      (list_size (int_range 0 60)
         (quad (int_range 0 9) (oneof_list chats)
            (oneof_list
               [ Lanes.Catchup.Person "Gleb"; Person "Asya"; Agent { key = "claude"; name = "Claude (Gleb's)" }; Agent { key = "codex"; name = "Codex (Asya's)" }; Chat_agent; Room ])
            (oneof_list [ "fix infer_schema"; "Looks good.\nSecond line"; ""; String.make 500 'x'; "ünïcödé " ^ String.concat "" (List.init 90 (fun _ -> "é")) ]))))

let reader =
  Gen.(
    map4
      (fun key joined last (joining, sight) -> { Lanes.Catchup.key; joined = float_of_int joined; last = Option.map float_of_int last; joining; sight })
      (oneof_list [ "claude"; "codex"; "qwen" ])
      (int_range 0 600) (option (int_range 0 600))
      (pair
         (oneof_list [ Lanes.Catchup.Summary; Whole_chat; From_now ])
         (oneof_list [ Lanes.Catchup.Every_chat; Held_to [ "room" ]; Held_to [ "room"; "other" ]; Held_to [] ])))

let print (reader, messages) =
  Printf.sprintf "%s joined %.0f last %s; %d messages" reader.Lanes.Catchup.key reader.joined
    (Option.fold ~none:"none" ~some:(Printf.sprintf "%.0f") reader.last)
    (List.length messages)

let contains text piece =
  let n = String.length piece in
  let rec at index = index + n <= String.length text && (String.sub text index n = piece || at (index + 1)) in
  at 0

let () =
  let count = Pbt.count 500 in
  Pbt.run
    [
      Test.make ~name:"the catch-up never includes a message its owner cannot see" ~count ~print Gen.(pair reader messages) (fun (reader, messages) ->
          let told = Lanes.Catchup.caught reader ~answering:"" messages in
          let seen = Lanes.Catchup.visible reader.sight messages in
          List.for_all
            (fun (message : Lanes.Catchup.message) ->
              List.exists (fun (shown : Lanes.Catchup.message) -> shown == message) seen || not (contains told (marker (truncate (message.at /. 10.)))))
            messages);
      Test.make ~name:"From now on reads nothing from before it joined" ~count ~print Gen.(pair reader messages) (fun (reader, messages) ->
          let told = Lanes.Catchup.caught { reader with joining = From_now; last = None } ~answering:"" messages in
          List.for_all
            (fun (message : Lanes.Catchup.message) -> message.at >= reader.joined || not (contains told (marker (truncate (message.at /. 10.)))))
            messages);
      Test.make ~name:"the digest stays within its bound, however long the chat" ~count ~print:(fun messages -> string_of_int (List.length messages)) messages
        (fun messages -> String.length (Lanes.Catchup.digest messages) <= Lanes.Catchup.bound);
      Test.make ~name:"a later turn reads only what others said since its last turn" ~count ~print Gen.(pair reader messages) (fun (reader, messages) ->
          let last = Option.value ~default:0. reader.last in
          let told = Lanes.Catchup.caught { reader with last = Some last } ~answering:"" messages in
          List.for_all
            (fun (message : Lanes.Catchup.message) ->
              let own = match message.speaker with Agent { key; _ } -> key = reader.key | Person _ | Chat_agent | Room -> false in
              let marked = contains told (marker (truncate (message.at /. 10.))) in
              if message.at <= last || own then not marked else marked = List.memq message (Lanes.Catchup.visible reader.sight messages))
            messages);
      Test.make ~name:"a message said before its turn began is not told again to the next turn, though the chat stamps it to the millisecond"
        ~count ~print:(fun (began, before) -> Printf.sprintf "began %.6f, said %.6f s before" began before)
        Gen.(pair (map (fun micros -> 1_797_931_889. +. (float_of_int micros /. 1e6)) (int_range 0 2_000_000)) (map (fun micros -> float_of_int micros /. 1e6) (int_range 0 999)))
        (fun (began, before) ->
          let stamped = Duration.to_seconds (Duration.of_ms (Instant.to_ms (Instant.of_seconds (began -. before)))) in
          let said = { Lanes.Catchup.at = stamped; chat = "room"; speaker = Person "Asya"; words = "show me the env" } in
          let reader = { Lanes.Catchup.key = "codex"; joined = 0.; last = Some began; joining = Summary; sight = Every_chat } in
          not (contains (Lanes.Catchup.caught reader ~answering:"a widget asks" [ said ]) "show me the env"));
    ]
