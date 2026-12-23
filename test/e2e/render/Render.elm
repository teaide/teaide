port module Render exposing (main)

{-| The shell's widget renderer on its own, for render.mjs: the same tree drawn twice, node by node from the trees the
display channel patches (unchanged subtrees keep their identity, so lazy nodes skip them), and whole from a fresh copy
every step, as the renderer drew before it drew node by node; in the density the flags name ("dense" for a pack's).
Hidden beside them, the same two again the way a pack's dock lifts a view: its root left unopened, peeked, and drawn
without its first part.
-}

import Browser
import Dict
import Html exposing (Html)
import Html.Attributes exposing (class, hidden, id)
import Html.Keyed
import Json.Decode as Decode
import Json.Encode as Encode
import Widget


port trees : (Decode.Value -> msg) -> Sub msg


{-| The density drawn in, the step, the tree as the display channel patched it, and the same tree as a fresh copy.
-}
type alias Model =
    { density : Widget.Density, step : Int, patched : Decode.Value, fresh : Decode.Value }


type Msg
    = Received Decode.Value
    | Pressed


roomyHooks : Widget.Hooks Msg
roomyHooks =
    hooks Widget.Roomy


denseHooks : Widget.Hooks Msg
denseHooks =
    hooks Widget.Dense


hooks : Widget.Density -> Widget.Hooks Msg
hooks density =
    Widget.Hooks
        { press = \_ _ -> Pressed
        , submit = \_ _ _ -> Pressed
        , secret = \_ _ -> Pressed
        , typed = \_ _ _ -> Pressed
        , cleared = \_ msg -> msg
        , started = \_ _ -> Pressed
        , presented = \_ _ -> Pressed
        , pointed = \_ -> Pressed
        , pointer = \_ _ _ -> Pressed
        , fold = \_ _ -> Pressed
        , embedded = \_ _ _ -> Widget.Text Widget.Muted ""
        , density = density
        }


drawn : Widget.Density -> (Widget.Wiring Msg -> Decode.Decoder (Widget.Widget Msg)) -> (Widget.Widget Msg -> List (Html Msg)) -> Decode.Value -> Html Msg
drawn density decoder parts tree =
    let
        chosen =
            case density of
                Widget.Dense ->
                    denseHooks

                Widget.Roomy ->
                    roomyHooks
    in
    case Decode.decodeValue (decoder { hooks = chosen, widget = "w", scope = "w-w", local = Widget.untouched, embeds = Dict.empty, compositor = Nothing }) tree of
        Ok widget ->
            Html.div [ class "wb-view" ] (parts widget)

        Err error ->
            Html.text (Decode.errorToString error)


main : Program Decode.Value Model Msg
main =
    Browser.element
        { init =
            \flags ->
                ( { density =
                        case Decode.decodeValue (Decode.field "density" Decode.string) flags of
                            Ok "dense" ->
                                Widget.Dense

                            _ ->
                                Widget.Roomy
                  , step = 0
                  , patched = Encode.null
                  , fresh = Encode.null
                  }
                , Cmd.none
                )
        , update =
            \msg model ->
                case msg of
                    Received value ->
                        ( Result.withDefault model
                            (Decode.decodeValue
                                (Decode.map3 (Model model.density) (Decode.field "step" Decode.int) (Decode.field "patched" Decode.value) (Decode.field "fresh" Decode.value))
                                value
                            )
                        , Cmd.none
                        )

                    Pressed ->
                        ( model, Cmd.none )
        , view =
            \model ->
                let
                    whole widget =
                        [ Widget.view widget, Widget.page model.density "w" widget ]

                    lifted widget =
                        [ Widget.view (Widget.peek widget), Widget.view (Widget.afterFirst widget) ]
                in
                Html.div []
                    (Html.div [ id "patched" ] [ drawn model.density (\wiring -> Widget.fromWire wiring []) whole model.patched ]
                        :: Html.Keyed.node "div" [ id "fresh" ] [ ( String.fromInt model.step, drawn model.density Widget.whole whole model.fresh ) ]
                        :: (case Decode.decodeValue (Decode.null ()) model.fresh of
                                Ok () ->
                                    []

                                Err _ ->
                                    [ Html.div [ id "rooted", hidden True ] [ drawn model.density (\wiring -> Decode.map (Widget.Wired wiring []) Decode.value) lifted model.patched ]
                                    , Html.Keyed.node "div" [ id "rooted-whole", hidden True ] [ ( String.fromInt model.step, drawn model.density Widget.whole lifted model.fresh ) ]
                                    ]
                           )
                    )
        , subscriptions = \_ -> trees Received
        }
