module Pin exposing (Msg, Pins, Shelf(..), answered, asked, drawn, empty, ran, refused, undrawn, update, view)

{-| Tool results the shell shows, drawn by Auto, each with the action that pins it as a live widget.
-}

import Dict exposing (Dict)
import Html exposing (Html)
import Html.Attributes exposing (attribute, class)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import Modal
import Protocol exposing (Command(..))
import Widget


{-| One tool call the shell made: which tool, with what arguments.
-}
type alias Call =
    { integration : String, tool : String, arguments : Encode.Value }


{-| How far the drawing of an answer got: asked of Auto, drawn as a widget tree, or only the JSON.
-}
type Drawing
    = Drawing
    | Drawn Decode.Value
    | Plain


{-| What the result dialog shows: nothing, a call still running, or one call and its answer.
-}
type Shown
    = Hidden
    | Running Call
    | Showing { id : String, call : Call, result : Decode.Value, drawing : Drawing }


type alias Pins =
    { calls : Dict String Call, next : Int, shown : Shown }


type Msg
    = Pin
    | Close
    | Ignored


empty : Pins
empty =
    { calls = Dict.empty, next = 0, shown = Hidden }


ran : Call -> Pins -> ( Pins, Command )
ran call pins =
    let
        id =
            "pin-" ++ String.fromInt pins.next
    in
    ( { pins | calls = Dict.insert id call pins.calls, next = pins.next + 1, shown = Running call }
    , ToolCall { call = id, integration = call.integration, tool = call.tool, arguments = call.arguments }
    )


asked : String -> Pins -> Maybe ( Pins, Command )
asked text pins =
    case String.words text of
        "call" :: target :: rest ->
            case String.split "." target of
                [ integration, tool ] ->
                    Just
                        (ran
                            { integration = integration
                            , tool = tool
                            , arguments =
                                Encode.object
                                    (List.filterMap
                                        (\word ->
                                            case String.split "=" word of
                                                key :: value :: more ->
                                                    let
                                                        raw =
                                                            String.join "=" (value :: more)
                                                    in
                                                    Just ( key, Result.withDefault (Encode.string raw) (Decode.decodeString Decode.value raw) )

                                                _ ->
                                                    Nothing
                                        )
                                        rest
                                    )
                            }
                            pins
                        )

                _ ->
                    Nothing

        _ ->
            Nothing


answered : String -> Decode.Value -> Pins -> Maybe ( Pins, Command )
answered id result pins =
    Maybe.map
        (\call ->
            ( { pins | calls = Dict.remove id pins.calls, shown = Showing { id = id, call = call, result = result, drawing = Drawing } }
            , AutoView { call = id, value = result }
            )
        )
        (Dict.get id pins.calls)


refused : String -> Pins -> Maybe Pins
refused id pins =
    Maybe.map (\_ -> { pins | calls = Dict.remove id pins.calls, shown = Hidden }) (Dict.get id pins.calls)


drawn : String -> Decode.Value -> Pins -> Pins
drawn id tree pins =
    case pins.shown of
        Showing showing ->
            if showing.id == id then
                { pins | shown = Showing { showing | drawing = Drawn tree } }

            else
                pins

        _ ->
            pins


undrawn : String -> Pins -> Pins
undrawn id pins =
    case pins.shown of
        Showing showing ->
            if showing.id == id then
                { pins | shown = Showing { showing | drawing = Plain } }

            else
                pins

        _ ->
            pins


update : Msg -> Pins -> ( Pins, Maybe Command )
update msg pins =
    case ( msg, pins.shown ) of
        ( Pin, Showing showing ) ->
            ( { pins | shown = Hidden }
            , Just
                (WidgetCreate
                    { name = Nothing
                    , integration = showing.call.integration
                    , tool = showing.call.tool
                    , arguments = showing.call.arguments
                    }
                )
            )

        ( Ignored, _ ) ->
            ( pins, Nothing )

        _ ->
            ( { pins | shown = Hidden }, Nothing )


{-| Where a pinned widget shows up: the built-in Widgets page, or a pack's Widgets view and its gallery of cards.
-}
type Shelf
    = WidgetsPage
    | WidgetsView


view : Shelf -> Pins -> List (Html Msg)
view shelf pins =
    let
        snippet result =
            Html.node "cds-code-snippet" [ attribute "type" "multi", attribute "feedback" "Copied" ] [ Html.text (Encode.encode 2 result) ]
    in
    case pins.shown of
        Hidden ->
            []

        Running call ->
            [ Modal.view
                { name = "pin", label = "Tool result · " ++ call.integration, heading = call.tool, size = Modal.Large, close = Close }
                [ Html.node "cds-inline-loading" [ attribute "status" "active", class "pin-running" ] [ Html.text ("Running " ++ call.integration ++ "." ++ call.tool) ] ]
                [ Html.node "cds-modal-footer-button" [ attribute "kind" "secondary", Html.Events.onClick Close ] [ Html.text "Close" ] ]
            ]

        Showing showing ->
            [ Modal.view
                { name = "pin", label = "Tool result · " ++ showing.call.integration, heading = showing.call.tool, size = Modal.Large, close = Close }
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                    [ Html.p [ class "cds--type-body-01 tone-muted" ]
                        [ Html.text
                            ("Pin it, and a live widget keeps calling this tool with the same arguments. "
                                ++ (case shelf of
                                        WidgetsPage ->
                                            "It appears on the Widgets page."

                                        WidgetsView ->
                                            "It appears in the Widgets view and its gallery of cards."
                                   )
                            )
                        ]
                    , Html.div [ class "pin-result cds--layer-two" ]
                        [ case showing.drawing of
                            Drawn tree ->
                                case
                                    Decode.decodeValue
                                        (Widget.fromWire
                                            { hooks = Widget.Hooks { press = \_ _ -> Ignored, submit = \_ _ _ -> Ignored, secret = \_ _ -> Ignored, typed = \_ _ _ -> Ignored, cleared = \_ _ -> Ignored, fold = \_ _ -> Ignored, embedded = \_ _ _ -> Widget.Text Widget.Muted "", density = Widget.Roomy, presented = \_ _ -> Ignored, pointed = \_ -> Ignored, pointer = \_ _ _ -> Ignored, started = \_ _ -> Ignored }
                                            , widget = "pin"
                                            , scope = "pin"
                                            , local = Widget.untouched
                                            , embeds = Dict.empty
                                            , compositor = Nothing
                                          }
                                            []
                                        )
                                        tree
                                of
                                    Ok widget ->
                                        Widget.view widget

                                    Err _ ->
                                        snippet showing.result

                            Drawing ->
                                Widget.view (Widget.Skeleton 4)

                            Plain ->
                                snippet showing.result
                        ]
                    ]
                ]
                [ Html.node "cds-modal-footer-button" [ attribute "kind" "secondary", Html.Events.onClick Close ] [ Html.text "Close" ]
                , Html.node "cds-modal-footer-button" [ attribute "kind" "primary", class "pin-action", Html.Events.onClick Pin ] [ Html.text "Pin as widget" ]
                ]
            ]
