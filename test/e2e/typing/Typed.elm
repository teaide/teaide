port module Typed exposing (main)

{-| The shell's Typing on its own, for typing.mjs: a run of keystrokes into fields and ticks of its clock, folded through Typing in order; after every step it tells the page what went to the core and what each field draws.
-}

import Browser
import Dict
import Html exposing (Html)
import Json.Decode as Decode
import Json.Encode as Encode
import Typing


port runs : (Decode.Value -> msg) -> Sub msg


port told : Encode.Value -> Cmd msg


{-| A step of a run: the person typed a text into a field, or the clock ticked.
-}
type Step
    = Keyed String String
    | Ticked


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
                step =
                    Decode.field "tick" Decode.bool
                        |> Decode.andThen
                            (\tick ->
                                if tick then
                                    Decode.succeed Ticked

                                else
                                    Decode.map2 Keyed (Decode.field "field" Decode.string) (Decode.field "text" Decode.string)
                            )

                steps =
                    Result.withDefault [] (Decode.decodeValue (Decode.list step) value)

                played =
                    List.foldl
                        (\each ( typing, lines ) ->
                            let
                                ( next, sent ) =
                                    case each of
                                        Keyed field text ->
                                            Typing.typed field [] text typing

                                        Ticked ->
                                            Typing.ticked typing
                            in
                            ( next
                            , lines
                                ++ [ Encode.object
                                        [ ( "sent", Encode.list (\out -> Encode.list Encode.string [ out.widget, out.text ]) sent )
                                        , ( "texts", Encode.list (\( key, text ) -> Encode.list Encode.string [ key, text ]) (Dict.toList (Typing.texts next)) )
                                        ]
                                   ]
                            )
                        )
                        ( Typing.empty, [] )
                        steps
            in
            ( (), told (Encode.list identity (Tuple.second played)) )
