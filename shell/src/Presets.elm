module Presets exposing (Place(..), Preset(..), named, switches, view)

{-| The workspace presets a person moves between, and the one small switcher every preset shows in the same words: at the start of the Tiling WM's status line, and on the bar of Live tiles. In the header of the Classic IDE (its Agents and Diff canvases included) it is the UI shell's switcher (`switches`). It names the preset on screen and lists all five; moving is the person's explicit pick in it (or the palette's Switch workspace), never a key.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id)
import Html.Events
import Ui.Shell


type Preset
    = Home
    | AgentFirst
    | ClassicIde
    | TilingWm
    | LiveTiles


{-| Where the switcher stands, which sets its size and which way its menu opens.
-}
type Place
    = StatusLine
    | StartBar


named : Preset -> String
named preset =
    case preset of
        Home ->
            "Home"

        AgentFirst ->
            "Agents"

        ClassicIde ->
            "Classic IDE"

        TilingWm ->
            "Tiling WM"

        LiveTiles ->
            "Live tiles"


switches : { current : Preset, pick : Preset -> msg } -> List (Ui.Shell.Switch msg)
switches switcher =
    List.map
        (\preset ->
            Ui.Shell.switch
                { label = named preset
                , place =
                    if preset == switcher.current then
                        Ui.Shell.Current

                    else
                        Ui.Shell.Elsewhere
                , hook = Ui.Shell.Hook "preset-item" (named preset)
                }
                (switcher.pick preset)
        )
        [ Home, AgentFirst, ClassicIde, TilingWm, LiveTiles ]


view : { current : Preset, pick : Preset -> msg, place : Place } -> Html msg
view switcher =
    let
        ( size, alignment ) =
            case switcher.place of
                StatusLine ->
                    ( "xs", "top-start" )

                StartBar ->
                    ( "sm", "bottom-start" )

        about preset =
            case preset of
                Home ->
                    "A dock and pages of widgets"

                AgentFirst ->
                    "Agents and Diff: give a goal, review the change"

                ClassicIde ->
                    "Docks around the editor"

                TilingWm ->
                    "Tiles driven by ⌘; keys"

                LiveTiles ->
                    "A start screen of live tiles"

        item preset =
            Html.node "cds-menu-item-selectable"
                ([ attribute "label" (named preset)
                 , attribute "data-preset-item" (named preset)
                 , Html.Events.onClick (switcher.pick preset)
                 ]
                    ++ (if preset == switcher.current then
                            [ attribute "selected" "" ]

                        else
                            []
                       )
                )
                []
    in
    Html.node "cds-menu-button"
        [ attribute "label" (named switcher.current)
        , attribute "kind" "ghost"
        , attribute "size" size
        , attribute "menu-alignment" alignment
        , class "wb-presets"
        , id "presets"
        , attribute "data-preset" (named switcher.current)
        , attribute "data-place"
            (case switcher.place of
                StatusLine ->
                    "status"

                StartBar ->
                    "start"
            )
        ]
        [ Html.node "cds-menu" [ attribute "label" "Workspace preset" ] (List.map item [ Home, AgentFirst, ClassicIde, TilingWm, LiveTiles ]) ]
