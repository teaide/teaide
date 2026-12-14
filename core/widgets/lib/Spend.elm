module Spend exposing (Problem(..), Spent, read)

{-| What a room's agents spent (board L), for a widget whose app.json holds `"spend": "reads"` in `rights.modules`.
`Spend.read` gives, for a room by its conversation id, one line per person and agent: who pays (their id and name), the
agent's key, the tokens it used, and the cost in dollars when the model told it.

    update msg model =
        case msg of
            Look ->
                ( model, Live.attempt GotSpend (Spend.read "c1") )

-}

import Agent exposing (Task)
import Json.Decode as Decode
import Json.Encode as Encode


{-| One person's spend on one agent.
-}
type alias Spent =
    { payer : String, name : String, agent : String, tokens : Int, cost : Maybe Float }


{-| Why a call did not happen.
-}
type Problem
    = NotAllowed
    | NotGranted
    | Failed String


read : String -> Task Problem (List Spent)
read conversation =
    let
        line =
            Decode.map5 (\payer name agent tokens cost -> { payer = payer, name = name, agent = agent, tokens = tokens, cost = cost })
                (Decode.at [ "payer", "person" ] Decode.string)
                (Decode.at [ "payer", "name" ] Decode.string)
                (Decode.field "agent" Decode.string)
                (Decode.field "tokens" Decode.int)
                (Decode.oneOf [ Decode.field "cost" (Decode.nullable Decode.float), Decode.succeed Nothing ])

        problem said =
            case said of
                "not_permitted" ->
                    NotAllowed

                "beyond_other_chat" ->
                    NotAllowed

                _ ->
                    if String.startsWith "the manifest does not grant" said then
                        NotGranted

                    else
                        Failed said
    in
    Elm.Kernel.Agent.call "spend.read" (Encode.object [ ( "kind", Encode.string "spend.read" ), ( "payload", Encode.object [ ( "conversation", Encode.string conversation ) ] ) ])
        |> Agent.mapErr problem
        |> Agent.andThen
            (\answer ->
                Result.withDefault (Agent.fail (Failed "no spend came back"))
                    (Result.map Agent.succeed (Decode.decodeValue (Decode.index 0 (Decode.field "kind" Decode.string |> Decode.andThen (\kind -> if kind == "spend.listed" then Decode.field "payload" (Decode.field "spent" (Decode.list line)) else Decode.fail kind))) answer))
            )
