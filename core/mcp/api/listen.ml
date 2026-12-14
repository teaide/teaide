type t = { after : int; kinds : string list; conversation : string option; wait : float }
type refusal = Misshaped of { field : string; expected : string }

let name = "listen"
let most = 200

let listed =
  `Assoc
    [
      ("name", `String name);
      ( "description",
        `String
          "Read the events your page follows (the room, chats, people, agents, asks), after a cursor; filter by kind and \
           conversation; waits up to `wait` seconds for the first. Answers {events, cursor}: pass cursor as `after` next." );
      ( "inputSchema",
        `Assoc
          [
            ("type", `String "object");
            ( "properties",
              `Assoc
                [
                  ("after", `Assoc [ ("type", `String "integer"); ("minimum", `Int 0); ("description", `String "The cursor: events after this sequence number. 0 reads from the start.") ]);
                  ( "kinds",
                    `Assoc
                      [
                        ("type", `String "array");
                        ("items", `Assoc [ ("type", `String "string"); ("enum", `List (List.map (fun (event : Schema.message) -> `String event.kind) Schema.protocol.events)) ]);
                        ("description", `String "Only events of these kinds, such as room.said or chat.appeared; all when absent.");
                      ] );
                  ("conversation", `Assoc [ ("type", `String "string"); ("description", `String "Only events of this conversation (a room's or a chat's id).") ]);
                  ("wait", `Assoc [ ("type", `String "number"); ("minimum", `Int 0); ("maximum", `Int 60); ("description", `String "Seconds to wait for a first event; 0 answers at once.") ]);
                ] );
            ("additionalProperties", `Bool false);
          ] );
      ("annotations", `Assoc [ ("readOnlyHint", `Bool true) ]);
    ]

let of_arguments arguments =
  let ( let* ) = Result.bind in
  let field key = match arguments with `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null in
  let misshaped field expected = Error (Misshaped { field; expected }) in
  let known = List.map (fun (event : Schema.message) -> event.kind) Schema.protocol.events in
  let* after = match field "after" with `Null -> Ok 0 | `Int after when after >= 0 -> Ok after | _ -> misshaped "after" "a sequence number, 0 or more" in
  let* kinds =
    match field "kinds" with
    | `Null -> Ok []
    | `List items ->
        List.fold_right
          (fun item kept ->
            Result.bind kept (fun kept ->
                match item with `String kind when List.mem kind known -> Ok (kind :: kept) | _ -> misshaped "kinds" "event kinds of the protocol, such as room.said"))
          items (Ok [])
    | _ -> misshaped "kinds" "a list of event kinds"
  in
  let* conversation = match field "conversation" with `Null -> Ok None | `String conversation -> Ok (Some conversation) | _ -> misshaped "conversation" "a conversation id" in
  let* wait =
    match field "wait" with
    | `Null -> Ok 0.
    | `Int seconds -> Ok (Float.of_int seconds)
    | `Float seconds -> Ok seconds
    | _ -> misshaped "wait" "seconds, a number from 0 to 60"
  in
  Ok { after; kinds; conversation; wait = Float.min 60. (Float.max 0. wait) }

let explained (Misshaped { field; expected }) = "listen: " ^ field ^ " should be " ^ expected ^ "."

let kept listen events =
  let rec mentions conversation = function
    | `Assoc fields -> List.exists (fun (key, value) -> (key = "conversation" && value = `String conversation) || mentions conversation value) fields
    | `List items -> List.exists (mentions conversation) items
    | _ -> false
  in
  List.filter
    (fun event ->
      let member key = match event with `Assoc fields -> List.assoc_opt key fields | _ -> None in
      (listen.kinds = [] || List.exists (fun kind -> member "kind" = Some (`String kind)) listen.kinds)
      && Option.fold ~none:true ~some:(fun conversation -> Option.fold ~none:false ~some:(mentions conversation) (member "payload")) listen.conversation)
    events

let answer ~cursor events = `Assoc [ ("events", `List events); ("cursor", `Int cursor) ]
