module Room exposing (Happened, listen)

{-| The rooms of the person's chats, for a widget they let in with `"reads": "words"` in app.json's `chat` section
(board L). A room is a chat where several agents work at once, each in its own lane: `Room.listen` gives every event
of its thread as the core logged it, one kind at a time (`room.opened`, `room.claimed`, `room.said`,
`room.checkpoint`, and for brought agents `room.agents_set`, `room.agent_paused`, `room.agent_left`, `room.spent`, and what a brought agent asks its owner, `room.owner_asked` and `room.owner_answered`), the same events the built-in chat folds into its lanes, plan and checkpoints.

    subscriptions _ =
        Room.listen GotRoom

-}

import Json.Decode as Decode
import Live


{-| One event of a room: its number in the log, its kind such as "room.checkpoint", and its fields.
-}
type alias Happened =
    { seq : Int, kind : String, payload : Decode.Value }


listen : (List Happened -> msg) -> Sub msg
listen toMsg =
    let
        happened =
            Decode.map3 (\seq kind payload -> { seq = seq, kind = kind, payload = payload })
                (Decode.field "seq" Decode.int)
                (Decode.field "kind" Decode.string)
                (Decode.field "payload" Decode.value)

        heard value =
            toMsg (Result.withDefault [] (Decode.decodeValue (Decode.list happened) value))
    in
    Sub.batch
        [ Live.listen "room.opened" heard
        , Live.listen "room.joined" heard
        , Live.listen "room.roles" heard
        , Live.listen "room.narrowed" heard
        , Live.listen "room.task_written" heard
        , Live.listen "room.task_titled" heard
        , Live.listen "room.claimed" heard
        , Live.listen "room.said" heard
        , Live.listen "room.turn_began" heard
        , Live.listen "room.stepped" heard
        , Live.listen "room.acted" heard
        , Live.listen "room.edited" heard
        , Live.listen "room.spoke" heard
        , Live.listen "room.turn_ended" heard
        , Live.listen "room.caught_up" heard
        , Live.listen "room.checkpoint" heard
        , Live.listen "room.agents_set" heard
        , Live.listen "room.agent_paused" heard
        , Live.listen "room.agent_left" heard
        , Live.listen "room.spent" heard
        , Live.listen "room.owner_asked" heard
        , Live.listen "room.owner_answered" heard
        ]
