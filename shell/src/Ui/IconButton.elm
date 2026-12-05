module Ui.IconButton exposing (Align(..), Kind(..), Size(..), view)

{-| Carbon's icon button, always with its Carbon tooltip naming the action (C-ICONBTN, C-TOOLTIP).
-}

import Html
import Html.Attributes exposing (attribute)
import Html.Events
import Json.Encode as Encode
import Ui


{-| The kinds an icon button takes; ghost in toolbars and pane headers.
-}
type Kind
    = Ghost
    | Primary
    | Secondary
    | Tertiary


{-| Carbon's icon button sizes: 32, 40 and 48 px.
-}
type Size
    = Small
    | Medium
    | Large


{-| Where the tooltip opens, so it never covers the control that opened it.
-}
type Align
    = Top
    | TopStart
    | TopEnd
    | Bottom
    | BottomStart
    | BottomEnd
    | Left
    | Right


view : Kind -> Size -> Align -> { glyph : String, label : String, onPress : msg } -> Ui.Block msg
view kind size align button =
    Ui.embed
        (Html.node "cds-icon-button"
            [ attribute "kind"
                (case kind of
                    Ghost ->
                        "ghost"

                    Primary ->
                        "primary"

                    Secondary ->
                        "secondary"

                    Tertiary ->
                        "tertiary"
                )
            , attribute "size"
                (case size of
                    Small ->
                        "sm"

                    Medium ->
                        "md"

                    Large ->
                        "lg"
                )
            , attribute "align"
                (case align of
                    Top ->
                        "top"

                    TopStart ->
                        "top-left"

                    TopEnd ->
                        "top-right"

                    Bottom ->
                        "bottom"

                    BottomStart ->
                        "bottom-left"

                    BottomEnd ->
                        "bottom-right"

                    Left ->
                        "left"

                    Right ->
                        "right"
                )
            , Html.Events.onClick button.onPress
            ]
            [ Html.node "x-icon" [ Html.Attributes.property "glyph" (Encode.string button.glyph), attribute "slot" "icon" ] []
            , Html.node "span" [ attribute "slot" "tooltip-content" ] [ Html.text button.label ]
            ]
        )
