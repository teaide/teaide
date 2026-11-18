module Pin exposing (Msg, Pins, answered, asked, empty, update, view)

{-| Tool results the shell shows, each with the action that pins it as a live widget.
-}

import Dict exposing (Dict)
import Html exposing (Html)
import Html.Attributes exposing (attribute, class)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import Modal
import Protocol exposing (Command(..))


{-| One tool call the shell made: which tool, with what arguments.
-}
type alias Call =
    { integration : String, tool : String, arguments : Encode.Value }


{-| What the result dialog shows: nothing, or one call and its answer.
-}
type Shown
    = Hidden
    | Showing { call : Call, result : Decode.Value }


type alias Pins =
    { calls : Dict String Call, next : Int, shown : Shown }


type Msg
    = Pin
    | Close


empty : Pins
empty =
    { calls = Dict.empty, next = 0, shown = Hidden }


asked : String -> Pins -> Maybe ( Pins, Command )
asked text pins =
    case String.words text of
        "call" :: target :: rest ->
            case String.split "." target of
                [ integration, tool ] ->
                    let
                        id =
                            "pin-" ++ String.fromInt pins.next

                        call =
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
                    in
                    Just
                        ( { pins | calls = Dict.insert id call pins.calls, next = pins.next + 1 }
                        , ToolCall { call = id, integration = integration, tool = tool, arguments = call.arguments }
                        )

                _ ->
                    Nothing

        _ ->
            Nothing


answered : String -> Decode.Value -> Pins -> Pins
answered id result pins =
    Maybe.withDefault pins
        (Maybe.map (\call -> { pins | calls = Dict.remove id pins.calls, shown = Showing { call = call, result = result } })
            (Dict.get id pins.calls)
        )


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

        _ ->
            ( { pins | shown = Hidden }, Nothing )


view : Pins -> List (Html Msg)
view pins =
    case pins.shown of
        Hidden ->
            []

        Showing showing ->
            [ Modal.view
                { name = "pin", label = "Tool result · " ++ showing.call.integration, heading = showing.call.tool, size = Modal.Large, close = Close }
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                    [ Html.p [ class "cds--type-body-01 tone-muted" ]
                        [ Html.text "Pin it, and a live widget keeps calling this tool with the same arguments. It appears on the Widgets page." ]
                    , Html.node "cds-code-snippet"
                        [ attribute "type" "multi", attribute "feedback" "Copied", class "pin-result" ]
                        [ Html.text (Encode.encode 2 showing.result) ]
                    ]
                ]
                [ Html.node "cds-modal-footer-button" [ attribute "kind" "secondary", Html.Events.onClick Close ] [ Html.text "Close" ]
                , Html.node "cds-modal-footer-button" [ attribute "kind" "primary", class "pin-action", Html.Events.onClick Pin ] [ Html.text "Pin as widget" ]
                ]
            ]
