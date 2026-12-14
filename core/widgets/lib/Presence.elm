module Presence exposing (Person, Problem(..), read, stopped, typing)

{-| Who is in the project now, and their typing, for a widget whose app.json holds `"presence": "reads"` (read) or
`"presence": "acts"` (also typing) in `rights.modules`. `Presence.read` gives everyone here: their id, name, the screen
they look at, the item there (a chat's key, such as "goal:g1@sqlgg"), and the chat they type in now. `Presence.typing`
shows the person who pressed as typing in a chat, by its key, for four seconds; `Presence.stopped` stops it at once.
A guest let into one chat sees only the people in that chat, and types only there.

    update msg model =
        case msg of
            Look ->
                ( model, Live.attempt GotPeople Presence.read )

-}

import Agent exposing (Task)
import Json.Decode as Decode
import Json.Encode as Encode


{-| Someone here: their id, name, the screen and item they look at, and the chat they type in.
-}
type alias Person =
    { id : String, name : String, screen : Maybe String, item : Maybe String, typing : Maybe String }


{-| Why a call did not happen.
-}
type Problem
    = NotAllowed
    | NobodyPressed
    | NotGranted
    | Failed String


read : Task Problem (List Person)
read =
    let
        optional name =
            Decode.oneOf [ Decode.field name (Decode.nullable Decode.string), Decode.succeed Nothing ]

        person =
            Decode.map5 (\id name screen item typed -> { id = id, name = name, screen = screen, item = item, typing = typed })
                (Decode.field "person" Decode.string)
                (Decode.field "name" Decode.string)
                (optional "screen")
                (optional "item")
                (optional "typing")
    in
    Elm.Kernel.Agent.call "presence.read" (Encode.object [ ( "kind", Encode.string "presence.read" ), ( "payload", Encode.object [] ) ])
        |> Agent.mapErr problem
        |> Agent.andThen
            (\answer ->
                Result.withDefault (Agent.fail (Failed "no people came back"))
                    (Result.map Agent.succeed (Decode.decodeValue (Decode.index 0 (Decode.field "kind" Decode.string |> Decode.andThen (\kind -> if kind == "presence.listed" then Decode.field "payload" (Decode.field "people" (Decode.list person)) else Decode.fail kind))) answer))
            )


typing : String -> Task Problem ()
typing item =
    Elm.Kernel.Agent.call "presence.typing"
        (Encode.object
            [ ( "kind", Encode.string "presence.typing" )
            , ( "payload", Encode.object [ ( "state", Encode.object [ ( "tag", Encode.string "typing" ), ( "item", Encode.string item ) ] ) ] )
            ]
        )
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


stopped : Task Problem ()
stopped =
    Elm.Kernel.Agent.call "presence.typing"
        (Encode.object [ ( "kind", Encode.string "presence.typing" ), ( "payload", Encode.object [ ( "state", Encode.object [ ( "tag", Encode.string "stopped" ) ] ) ] ) ])
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


problem : String -> Problem
problem said =
    case said of
        "not_permitted" ->
            NotAllowed

        "beyond_other_chat" ->
            NotAllowed

        "unattended" ->
            NobodyPressed

        _ ->
            if String.startsWith "the manifest does not grant" said then
                NotGranted

            else
                Failed said
