module IdeWidgets exposing (main)

{-| The Classic IDE's Widgets panel: the project's screens and widgets with their build state; picking one opens it as a tab of the editor area, and the gallery opens every widget as a card in a tab of its own.
-}

import Action exposing (Action(..), Ref(..))
import Bus
import Live
import Widget


main : Live.Program (List Bus.Hosted) (List Bus.Hosted) (Widget.Widget (List Bus.Hosted))
main =
    Live.program
        { init = ( [], Cmd.none )
        , update = \widgets _ -> ( widgets, Cmd.none )
        , view = view
        , subscriptions = \_ -> Bus.on Bus.widgets identity
        }


view : List Bus.Hosted -> Widget.Widget msg
view widgets =
    let
        row hosted =
            Widget.row
                { icon =
                    Just
                        (case hosted.built of
                            Bus.Healthy ->
                                Widget.SuccessIcon

                            Bus.Building ->
                                Widget.RunningIcon

                            Bus.Waiting _ ->
                                Widget.TimeIcon

                            Bus.Broken ->
                                Widget.FailureIcon

                            Bus.Gone _ ->
                                Widget.WarningIcon

                            Bus.Elsewhere _ ->
                                Widget.InfoIcon
                        )
                , title = hosted.name
                , detail =
                    case hosted.built of
                        Bus.Healthy ->
                            ""

                        Bus.Building ->
                            "Building"

                        Bus.Waiting integration ->
                            "Waiting for " ++ integration

                        Bus.Broken ->
                            "Did not build"

                        Bus.Gone path ->
                            "File is gone: " ++ path

                        Bus.Elsewhere _ ->
                            ""
                , meta = ""
                , pick = Widget.Unpicked
                , run = Just (Open (Hosted hosted.name))
                }

        listed hosted =
            case hosted.built of
                Bus.Elsewhere path ->
                    Widget.column [ row hosted, Widget.line [ Widget.tooltip "Made in another TeaIDE setup" path, Widget.ruling (Widget.RemoveWidget hosted.name) ] ]

                _ ->
                    row hosted

        screens =
            List.filter (\hosted -> hosted.shape == Bus.Screen) widgets

        cards =
            List.filter (\hosted -> hosted.shape == Bus.Card) widgets
    in
    Widget.column
        (Widget.paneBar [ Widget.iconButton Widget.ViewIcon "Every widget as a card" (Open Gallery), Widget.iconButton Widget.DashboardIcon "Screens layout" (Switch "Screens") ]
            :: (case widgets of
                    [] ->
                        [ Widget.emptyState Widget.NoData "No widgets yet" "Put an .elm file into widgets/, or ask an agent for one; it shows here as it builds." [] ]

                    _ ->
                        [ Widget.label ("Screens · " ++ String.fromInt (List.length screens))
                        , Widget.column (List.map listed screens)
                        , Widget.label ("Widgets · " ++ String.fromInt (List.length cards))
                        , Widget.column (List.map listed cards)
                        ]
               )
        )
