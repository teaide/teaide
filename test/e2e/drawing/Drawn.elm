port module Drawn exposing (main)

{-| The shell's Drawing on its own, for drawing-json.mjs: each canvas the page sends is decoded as the shell decodes a widget's `Drawing`, and told back re-encoded, or with the decoder's error.
-}

import Browser
import Drawing
import Html
import Json.Decode as Decode
import Json.Encode as Encode


port canvases : (Decode.Value -> msg) -> Sub msg


port told : Encode.Value -> Cmd msg


type Msg
    = Received Decode.Value


main : Program () () Msg
main =
    Browser.element
        { init = \_ -> ( (), Cmd.none )
        , view = \_ -> Html.text ""
        , update =
            \(Received value) () ->
                ( ()
                , told
                    (case Decode.decodeValue Drawing.decoder value of
                        Ok drawing ->
                            Encode.object [ ( "drawing", Drawing.encode drawing ) ]

                        Err error ->
                            Encode.object [ ( "error", Encode.string (Decode.errorToString error) ) ]
                    )
                )
        , subscriptions = \_ -> canvases Received
        }
