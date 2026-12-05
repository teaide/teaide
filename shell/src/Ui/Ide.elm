module Ui.Ide exposing
    ( Front
    , Head
    , Rail(..)
    , Region
    , front
    , region
    , stack
    , tabbed
    , titled
    , window
    )

{-| The IDE window on Carbon's 2x Grid (C-IDE-1): the UI shell's content region under the header and beside the rail, one full-width condensed grid whose columns are the regions, each a Layer with a pane bar (a contained list's header) over its own scroller; below `md` one region at a time, picked from a 48 px content switcher.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class)
import Html.Events
import Json.Decode
import Ui


{-| Whether the side nav's rail stands beside the content region (from `md`; below it the menu button opens the side nav over the page).
-}
type Rail
    = WithRail
    | WithoutRail


{-| A column of the window's grid holding one region: its key, its spans at each breakpoint, whether its Layer paints `$layer-01` (a dock) or leaves the `$background` (the editor area), and what it holds.
-}
type Region msg
    = Region { key : String, spans : Ui.Spans, ground : Ui.Ground, body : List (Html msg) }


{-| The content switcher that puts one region in front below `md`: the regions by key and name, and the one in front.
-}
type Front msg
    = Front { picked : String, regions : List { key : String, label : String }, onPick : String -> msg }


region : { key : String, spans : Ui.Spans, ground : Ui.Ground } -> List (Html msg) -> Region msg
region placed body =
    Region { key = placed.key, spans = placed.spans, ground = placed.ground, body = body }


front : { picked : String, regions : List { key : String, label : String }, onPick : String -> msg } -> Front msg
front switcher =
    Front switcher


{-| What heads a stack of views: the shown view's title in a contained list's header, or the views as contained tabs.
-}
type Head msg
    = Titled { title : String, drag : String }
    | Tabbed { picked : String, tabs : List { value : String, label : String }, onPick : String -> msg }


titled : { title : String, drag : String } -> Head msg
titled bar =
    Titled bar


tabbed : { picked : String, tabs : List { value : String, label : String }, onPick : String -> msg } -> Head msg
tabbed strip =
    Tabbed strip


stack : { drop : String, surface : String, onZoom : msg } -> Head msg -> List (Html msg) -> Html msg
stack placed head actions =
    let
        acting slot =
            if List.isEmpty actions then
                []

            else
                [ Html.div (slot ++ [ class "cds--stack-horizontal" ]) actions ]

        zoom =
            Html.Events.on "dblclick" (Json.Decode.succeed placed.onZoom)

        bar =
            case head of
                Titled named ->
                    Html.node "cds-contained-list"
                        [ attribute "label" named.title
                        , attribute "kind" "on-page"
                        , attribute "size" "sm"
                        , attribute "draggable" "true"
                        , attribute "data-view-drag" named.drag
                        , zoom
                        ]
                        (acting [ attribute "slot" "action" ])

                Tabbed strip ->
                    Html.div [ class "ui-ide-tabbar", zoom ]
                        (Html.node "cds-tabs"
                            [ attribute "type" "contained"
                            , attribute "size" "sm"
                            , attribute "value" strip.picked
                            , Html.Events.on "cds-tabs-selected" (Json.Decode.map strip.onPick (Json.Decode.at [ "detail", "item", "value" ] Json.Decode.string))
                            ]
                            (List.map
                                (\tab ->
                                    Html.node "cds-tab"
                                        [ attribute "value" tab.value, attribute "data-view" tab.value, attribute "draggable" "true", attribute "data-view-drag" tab.value ]
                                        [ Html.text tab.label ]
                                )
                                strip.tabs
                            )
                            :: acting []
                        )
    in
    Html.div [ class "ui-ide-stack", attribute "data-view-drop" placed.drop ]
        [ bar, Html.node "x-slot" [ attribute "surface" placed.surface, class "wb-slot" ] [] ]


window : Rail -> { label : String, front : Maybe (Front msg) } -> List (Region msg) -> List (Html msg) -> Html msg
window rail frame regions after =
    let
        switcher (Front picking) =
            Html.node "cds-content-switcher"
                [ attribute "aria-label" "Region in front"
                , attribute "size" "lg"
                , attribute "low-contrast" ""
                , attribute "value" picking.picked
                , attribute "data-fronts" ""
                , Html.Events.on "cds-content-switcher-selected"
                    (Json.Decode.at [ "detail", "item", "value" ] Json.Decode.string
                        |> Json.Decode.andThen
                            (\value ->
                                if value == picking.picked then
                                    Json.Decode.fail "the region in front"

                                else
                                    Json.Decode.succeed (picking.onPick value)
                            )
                    )
                ]
                (List.map
                    (\each ->
                        Html.node "cds-content-switcher-item"
                            (attribute "value" each.key
                                :: attribute "data-front" each.key
                                :: (if each.key == picking.picked then
                                        [ attribute "selected" "" ]

                                    else
                                        []
                                   )
                            )
                            [ Html.text each.label ]
                    )
                    picking.regions
                )

        column (Region placed) =
            Html.div [ class (Ui.spanClasses placed.spans), attribute "data-region" placed.key ]
                [ Html.div
                    [ class
                        (case placed.ground of
                            Ui.WithBackground ->
                                "cds--layer-two cds--layer__with-background ui-ide-pane"

                            Ui.Transparent ->
                                "ui-ide-pane"
                        )
                    ]
                    placed.body
                ]
    in
    Html.main_
        [ class
            (case rail of
                WithRail ->
                    "cds--content ui-ide ui-ide--rail"

                WithoutRail ->
                    "cds--content ui-ide"
            )
        , attribute "aria-label" frame.label
        ]
        (Maybe.withDefault []
            (Maybe.map
                (\picking ->
                    [ Html.div [ class "cds--css-grid cds--css-grid--full-width" ]
                        [ Html.div [ class "cds--css-grid-column cds--sm:col-span-4 cds--md:col-span-8 cds--lg:col-span-16" ] [ switcher picking ] ]
                    ]
                )
                frame.front
            )
            ++ Html.div [ class "cds--css-grid cds--css-grid--full-width cds--css-grid--condensed cds--layer-one ui-ide-grid" ] (List.map column regions)
            :: after
        )
