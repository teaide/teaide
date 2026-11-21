port module Render exposing (main)

{-| The shell's widget renderer on its own, for render.mjs: the same tree drawn twice, node by node from the trees the
display channel patches (unchanged subtrees keep their identity, so lazy nodes skip them), and whole from a fresh copy
every step, as the renderer drew before it drew node by node.
-}

import Browser
import Dict
import Html exposing (Html)
import Html.Attributes exposing (id)
import Html.Keyed
import Json.Decode as Decode
import Json.Encode as Encode
import Widget


port trees : (Decode.Value -> msg) -> Sub msg


{-| The step, the tree as the display channel patched it, and the same tree as a fresh copy.
-}
type alias Model =
    { step : Int, patched : Decode.Value, fresh : Decode.Value }


type Msg
    = Received Decode.Value
    | Pressed


hooks : Widget.Hooks Msg
hooks =
    Widget.Hooks
        { press = \_ _ -> Pressed
        , submit = \_ _ _ -> Pressed
        , fold = \_ _ -> Pressed
        , embedded = \_ _ _ -> Widget.Text Widget.Muted ""
        }


drawn : (Widget.Wiring Msg -> Decode.Decoder (Widget.Widget Msg)) -> Decode.Value -> Html Msg
drawn decoder tree =
    case Decode.decodeValue (decoder { hooks = hooks, widget = "w", scope = "w-w", folds = Dict.empty, embeds = Dict.empty, compositor = Nothing }) tree of
        Ok widget ->
            Html.div [] [ Widget.view widget, Widget.page widget ]

        Err error ->
            Html.text (Decode.errorToString error)


nodeByNode : Widget.Wiring Msg -> Decode.Decoder (Widget.Widget Msg)
nodeByNode wiring =
    Widget.fromWire wiring []


main : Program () Model Msg
main =
    Browser.element
        { init = \_ -> ( { step = 0, patched = Encode.null, fresh = Encode.null }, Cmd.none )
        , update =
            \msg model ->
                case msg of
                    Received value ->
                        ( Result.withDefault model
                            (Decode.decodeValue
                                (Decode.map3 Model (Decode.field "step" Decode.int) (Decode.field "patched" Decode.value) (Decode.field "fresh" Decode.value))
                                value
                            )
                        , Cmd.none
                        )

                    Pressed ->
                        ( model, Cmd.none )
        , view =
            \model ->
                Html.div []
                    [ Html.div [ id "patched" ] [ drawn nodeByNode model.patched ]
                    , Html.Keyed.node "div" [ id "fresh" ] [ ( String.fromInt model.step, drawn Widget.whole model.fresh ) ]
                    ]
        , subscriptions = \_ -> trees Received
        }
