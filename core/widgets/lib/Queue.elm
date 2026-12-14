module Queue exposing (Chat(..), Problem(..), Queued, list, raise, remove, sendNow)

{-| The messages waiting in a chat's queue (board L), as the person who pressed, for a widget whose app.json holds
`"queue": "reads"` (list) or `"queue": "acts"` (also reorder, send and remove) in `rights.modules`. Anyone in the room
who may start work may change its queue. `Queue.list` gives the queue in order: each message's number, its words and
who wrote it. `Queue.raise` moves a message one place up, `Queue.sendNow` sends it ahead of the queue, and
`Queue.remove` takes it out; each answers the queue as it is after. Every change asks the person first.

    update msg model =
        case msg of
            Up number ->
                ( model, Live.attempt GotQueue (Queue.raise (Queue.Thread "c1") number) )

-}

import Agent exposing (Task)
import Json.Decode as Decode
import Json.Encode as Encode


{-| A chat by its id: a goal's, or a thread's (a room's conversation).
-}
type Chat
    = Goal String
    | Thread String


{-| A waiting message: its number in the queue, its words, and the name of who wrote it.
-}
type alias Queued =
    { number : Int, text : String, by : String }


{-| Why a call did not happen.
-}
type Problem
    = NotAllowed
    | NotQueued
    | NobodyPressed
    | Declined
    | NotGranted
    | Failed String


list : Chat -> Task Problem (List Queued)
list chat =
    answered "queue.listed" (Elm.Kernel.Agent.call "queue.list" (command "queue.list" chat []))


raise : Chat -> Int -> Task Problem (List Queued)
raise chat number =
    answered "queue.listed" (Elm.Kernel.Agent.call "queue.raise" (command "queue.raise" chat [ ( "number", Encode.int number ) ]))


sendNow : Chat -> Int -> Task Problem (List Queued)
sendNow chat number =
    answered "queue.listed" (Elm.Kernel.Agent.call "queue.send" (command "queue.send" chat [ ( "number", Encode.int number ) ]))


remove : Chat -> Int -> Task Problem (List Queued)
remove chat number =
    answered "queue.listed" (Elm.Kernel.Agent.call "queue.remove" (command "queue.remove" chat [ ( "number", Encode.int number ) ]))


command : String -> Chat -> List ( String, Encode.Value ) -> Encode.Value
command kind chat fields =
    let
        session =
            case chat of
                Goal goal ->
                    Encode.list identity [ Encode.string "goal", Encode.object [ ( "goal", Encode.string goal ) ] ]

                Thread conversation ->
                    Encode.list identity [ Encode.string "thread", Encode.object [ ( "conversation", Encode.string conversation ) ] ]
    in
    Encode.object [ ( "kind", Encode.string kind ), ( "payload", Encode.object (( "session", session ) :: fields) ) ]


answered : String -> Task String Decode.Value -> Task Problem (List Queued)
answered expected call =
    let
        queued =
            Decode.map3 (\number text by -> { number = number, text = text, by = by })
                (Decode.field "number" Decode.int)
                (Decode.field "text" Decode.string)
                (Decode.at [ "by", "name" ] Decode.string)

        problem said =
            case said of
                "not_permitted" ->
                    NotAllowed

                "beyond_other_chat" ->
                    NotAllowed

                "correction_refused" ->
                    NotQueued

                "unattended" ->
                    NobodyPressed

                "declined" ->
                    Declined

                _ ->
                    if String.startsWith "the manifest does not grant" said then
                        NotGranted

                    else
                        Failed said
    in
    call
        |> Agent.mapErr problem
        |> Agent.andThen
            (\answer ->
                Result.withDefault (Agent.fail (Failed "no queue came back"))
                    (Result.map Agent.succeed (Decode.decodeValue (Decode.index 0 (Decode.field "kind" Decode.string |> Decode.andThen (\kind -> if kind == expected then Decode.field "payload" (Decode.field "queued" (Decode.list queued)) else Decode.fail kind))) answer))
            )
