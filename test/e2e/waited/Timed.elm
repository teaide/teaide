port module Timed exposing (main)

{-| The shell's Waited on its own, for waited.mjs: a run of looks at a chat's step, folded in order; after each it tells the page the seconds shown.
-}

import Browser
import Html
import Json.Decode as Decode
import Json.Encode as Encode
import Waited


port runs : (Decode.Value -> msg) -> Sub msg


port told : Encode.Value -> Cmd msg


type Msg
    = Received Decode.Value


main : Program Decode.Value () Msg
main =
    Browser.element
        { init = \_ -> ( (), Cmd.none )
        , update = update
        , view = \_ -> Html.text ""
        , subscriptions = \_ -> runs Received
        }


update : Msg -> () -> ( (), Cmd Msg )
update msg () =
    case msg of
        Received value ->
            let
                look =
                    Decode.map3 (\chat since now -> { chat = chat, since = since, now = now }) (Decode.field "chat" Decode.string) (Decode.field "since" Decode.float) (Decode.field "now" Decode.float)

                looks =
                    Result.withDefault [] (Decode.decodeValue (Decode.list look) value)

                played =
                    List.foldl
                        (\each ( waited, shown ) ->
                            let
                                next =
                                    Waited.ticked each waited
                            in
                            ( next, Waited.seconds { chat = each.chat, since = each.since } next :: shown )
                        )
                        ( Waited.none, [] )
                        looks
            in
            ( (), told (Encode.list Encode.int (List.reverse (Tuple.second played))) )
