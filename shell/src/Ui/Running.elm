module Ui.Running exposing (Extent(..), Pulse(..), Shown, lasted, skipped, view)

{-| The command an agent runs now (board `long`): how long it has run, whether it is alive, the end of its output, and a way to end only it.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class)
import Html.Events exposing (onClick)
import Ui.Answer


{-| How much of the output is shown.
-}
type Extent
    = LastLines
    | AllLines


{-| Whether the command does anything.
-}
type Pulse
    = Works
    | DoesNothing


type alias Shown msg =
    { command : String
    , seconds : Float
    , pulse : Pulse
    , output : Maybe String
    , extent : Extent
    , onExtent : Extent -> msg
    , onSkip : msg
    }


view : Shown msg -> Html msg
view shown =
    let
        state =
            case ( shown.pulse, shown.output ) of
                ( Works, Just _ ) ->
                    []

                ( Works, Nothing ) ->
                    [ Html.span [] [ Html.text "No output yet, but it is working" ] ]

                ( DoesNothing, Nothing ) ->
                    [ Html.span [ class "rc-stuck" ] [ Html.text "No output, and it does nothing. It may be waiting for something" ] ]

                ( DoesNothing, Just _ ) ->
                    [ Html.span [ class "rc-stuck" ] [ Html.text "No new output, and it does nothing. It may be waiting for something" ] ]

        said output =
            let
                rows =
                    String.lines (String.trimRight output)

                short =
                    6

                log extent lines =
                    Html.div [ class "rc-out", attribute "role" "log", attribute "tabindex" "0", attribute "aria-label" "Its output", attribute "data-extent" extent ]
                        [ Html.div [] [ Html.text (String.join "\n" lines) ] ]

                foot expanded words next =
                    Html.div [ class "rc-foot" ]
                        [ Html.button [ class "hs-ghost", attribute "type" "button", attribute "aria-expanded" expanded, onClick (shown.onExtent next) ] [ Html.text words ] ]
            in
            if List.length rows <= short then
                [ log "last" rows ]

            else
                case shown.extent of
                    LastLines ->
                        [ log "last" (List.drop (List.length rows - short) rows), foot "false" "Show all output" AllLines ]

                    AllLines ->
                        [ log "all" rows, foot "true" "Show the last lines" LastLines ]
    in
    Html.section [ class "rc", attribute "aria-label" "Running now" ]
        (Html.div [ class "rc-top" ]
            [ Html.span [ class "ch-spin", attribute "aria-hidden" "true" ] []
            , Html.span []
                [ Html.code [] [ Html.text shown.command ]
                , Html.span [ class "rc-state" ] (Html.span [] [ Html.text (lasted shown.seconds) ] :: state)
                ]
            , Html.button [ class "hs-secondary", attribute "type" "button", onClick shown.onSkip ] [ Html.text "Skip this command" ]
            ]
            :: Maybe.withDefault [] (Maybe.map said shown.output)
        )


lasted : Float -> String
lasted seconds =
    let
        whole =
            max 1 (floor seconds)
    in
    if whole < 60 then
        String.fromInt whole ++ " s"

    else
        String.fromInt (whole // 60) ++ " min " ++ String.padLeft 2 '0' (String.fromInt (modBy 60 whole)) ++ " s"


skipped : { command : String, seconds : Float } -> Html msg
skipped ended =
    Html.p [ class "rc-skipped" ] [ Html.text "You skipped ", Ui.Answer.inlineCode ended.command, Html.text (" after " ++ lasted ended.seconds) ]
