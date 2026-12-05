module Ui.OverflowMenu exposing (Item(..), Size(..), view)

{-| Carbon's overflow menu (C-OVERFLOW): one per pane header, items in Carbon's order with a danger item last.
-}

import Html
import Html.Attributes exposing (attribute)
import Html.Events
import Json.Encode as Encode
import Ui


{-| Carbon's overflow menu trigger and row heights: 24, 32, 40 and 48 px.
-}
type Size
    = ExtraSmall
    | Small
    | Medium
    | Large


{-| A menu item, or the danger item that ends the menu.
-}
type Item msg
    = Item String msg
    | DangerItem String msg


view : Size -> String -> List (Item msg) -> Ui.Block msg
view size label items =
    let
        sizeName =
            case size of
                ExtraSmall ->
                    "xs"

                Small ->
                    "sm"

                Medium ->
                    "md"

                Large ->
                    "lg"

        item each =
            case each of
                Item words onPress ->
                    Html.node "cds-overflow-menu-item" [ attribute "size" sizeName, Html.Events.onClick onPress ] [ Html.text words ]

                DangerItem words onPress ->
                    Html.node "cds-overflow-menu-item"
                        [ attribute "size" sizeName, attribute "danger" "", attribute "divider" "", Html.Events.onClick onPress ]
                        [ Html.text words ]
    in
    Ui.embed
        (Html.node "cds-overflow-menu"
            [ attribute "size" sizeName, attribute "kind" "ghost" ]
            [ Html.node "x-icon" [ Html.Attributes.property "glyph" (Encode.string "overflow-menu--vertical"), attribute "slot" "icon" ] []
            , Html.node "span" [ attribute "slot" "tooltip-content" ] [ Html.text label ]
            , Html.node "cds-overflow-menu-body" [ attribute "size" sizeName ] (List.map item items)
            ]
        )
