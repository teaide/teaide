module Ui.Switching exposing (Contained(..), Contrast(..), Line(..), SwitcherSize(..), Tabs(..), contentSwitcher, tabs)

{-| Carbon's content switcher and tabs (C-SWITCH, C-TABS): one picked item, named by its value.
-}

import Html
import Html.Attributes exposing (attribute)
import Html.Events
import Json.Decode
import Ui


{-| Carbon's content switcher heights: 32, 40 and 48 px.
-}
type SwitcherSize
    = SmallSwitcher
    | MediumSwitcher
    | LargeSwitcher


{-| A content switcher's selected item: a filled block, or outlined in low contrast.
-}
type Contrast
    = HighContrast
    | LowContrast


{-| Line tabs inside a surface, or contained tabs on a page band, each with only the sizes Carbon gives it.
-}
type Tabs
    = LineTabs Line
    | ContainedTabs Contained


{-| Line tabs' heights: 32 and 40 px.
-}
type Line
    = SmallLine
    | MediumLine


{-| Contained tabs' heights: 32, 40 and 48 px.
-}
type Contained
    = SmallContained
    | MediumContained
    | LargeContained


contentSwitcher : SwitcherSize -> Contrast -> { label : String, picked : String, items : List { value : String, label : String }, onPick : String -> msg } -> Ui.Block msg
contentSwitcher size contrast switcher =
    Ui.embed
        (Html.node "cds-content-switcher"
            ([ attribute "aria-label" switcher.label
             , attribute "value" switcher.picked
             , Html.Events.on "cds-content-switcher-selected" (Json.Decode.map switcher.onPick (Json.Decode.at [ "detail", "item", "value" ] Json.Decode.string))
             ]
                ++ (case size of
                        SmallSwitcher ->
                            [ attribute "size" "sm" ]

                        MediumSwitcher ->
                            []

                        LargeSwitcher ->
                            [ attribute "size" "lg" ]
                   )
                ++ (case contrast of
                        HighContrast ->
                            []

                        LowContrast ->
                            [ attribute "low-contrast" "" ]
                   )
            )
            (List.map
                (\item -> Html.node "cds-content-switcher-item" [ attribute "value" item.value ] [ Html.text item.label ])
                switcher.items
            )
        )


tabs : Tabs -> { label : String, picked : String, items : List { value : String, label : String }, onPick : String -> msg } -> Ui.Block msg
tabs kind strip =
    Ui.embed
        (Html.node "cds-tabs"
            ([ attribute "aria-label" strip.label
             , attribute "value" strip.picked
             , Html.Events.on "cds-tabs-selected" (Json.Decode.map strip.onPick (Json.Decode.at [ "detail", "item", "value" ] Json.Decode.string))
             ]
                ++ (case kind of
                        LineTabs SmallLine ->
                            [ attribute "size" "sm" ]

                        LineTabs MediumLine ->
                            [ attribute "size" "md" ]

                        ContainedTabs SmallContained ->
                            [ attribute "type" "contained", attribute "size" "sm" ]

                        ContainedTabs MediumContained ->
                            [ attribute "type" "contained", attribute "size" "md" ]

                        ContainedTabs LargeContained ->
                            [ attribute "type" "contained", attribute "size" "lg" ]
                   )
            )
            (List.map (\item -> Html.node "cds-tab" [ attribute "value" item.value ] [ Html.text item.label ]) strip.items)
        )
