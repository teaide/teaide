module Ui.IconButton exposing (Align(..), Kind(..), Size(..), inert, view)

{-| Carbon's icon button, always with its Carbon tooltip naming the action (C-ICONBTN, C-TOOLTIP).
-}

import Html
import Html.Attributes exposing (attribute)
import Html.Events
import Json.Encode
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
    drawn kind size align [ Html.Events.onClick button.onPress ] { glyph = button.glyph, label = button.label }


inert : Kind -> Size -> Align -> { glyph : String, label : String } -> Ui.Block msg
inert kind size align button =
    drawn kind size align [ attribute "disabled" "" ] button


drawn : Kind -> Size -> Align -> List (Html.Attribute msg) -> { glyph : String, label : String } -> Ui.Block msg
drawn kind size align pressing button =
    Ui.embed
        (Html.node "cds-icon-button"
            ([ attribute "kind"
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
             ]
                ++ pressing
            )
            [ Html.node "x-icon" [ Html.Attributes.property "glyph" (Json.Encode.string button.glyph), attribute "slot" "icon" ] []
            , Html.node "span" [ attribute "slot" "tooltip-content" ] [ Html.text button.label ]
            ]
        )
