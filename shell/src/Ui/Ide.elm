module Ui.Ide exposing
    ( Front
    , Head
    , Rail(..)
    , Region
    , Regions(..)
    , Rows(..)
    , Sized
    , Split(..)
    , Width(..)
    , front
    , region
    , stack
    , stacked
    , tabbed
    , titled
    , window
    )

{-| The IDE window (C-IDE-1): the UI shell's content region under the header and beside the rail, its regions each a Layer with a pane bar (a contained list's header) over its own scroller; from `md` side by side in Carbon's resizer (C-X-RESIZER-1), below `md` one region at a time on the 2x Grid, picked from a 48 px content switcher.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class)
import Html.Events
import Html.Keyed
import Json.Decode
import Ui


{-| Whether the side nav's rail stands beside the content region (from `md`; below it the menu button opens the side nav over the page).
-}
type Rail
    = WithRail
    | WithoutRail


{-| One region: its key, whether its Layer paints `$layer-01` (a dock) or leaves the `$background` (the editor area), and what it holds.
-}
type Region msg
    = Region { key : String, ground : Ui.Ground, body : List (Html msg) }


{-| How the window lays out its regions: one at a time below `md`, or side by side from `md`.
-}
type Regions msg
    = OneAtATime (List (Region msg))
    | SideBySide (Split msg)


{-| Regions side by side: one alone, a sized region before the rest, or the rest before a sized region.
-}
type Split msg
    = Alone (Region msg)
    | Leading (Sized msg) (Split msg)
    | Trailing (Split msg) (Sized msg)


{-| A region beside the rest: its width, its handle's name, what letting go of the handle commits (the region's new width in px) and what a double click on it commits.
-}
type alias Sized msg =
    { region : Region msg, width : Width, label : String, onResize : Int -> msg, onReset : msg }


{-| A sized region's width: the px kept for it (at most half the split), or its share against the rest's.
-}
type Width
    = Pixels Int
    | Shares Int Int


{-| A region over a lower one (the editors over the bottom panel): both, the lower one so many px high; or one alone, the other
kept in the page but not drawn, so what it holds keeps its place.
-}
type Rows
    = Both Int
    | UpperAlone
    | LowerAlone


{-| The content switcher that puts one region in front below `md`: the regions by key and name, and the one in front.
-}
type Front msg
    = Front { picked : String, regions : List { key : String, label : String }, onPick : String -> msg }


region : { key : String, ground : Ui.Ground } -> List (Html msg) -> Region msg
region placed body =
    Region { key = placed.key, ground = placed.ground, body = body }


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


stacked : { key : String, label : String, rows : Rows, onResize : Int -> msg, onReset : msg } -> ( String, Html msg ) -> ( String, Html msg ) -> Html msg
stacked split upper lower =
    let
        ( ( start, end ), ( upperFold, handleFold, lowerFold ) ) =
            case split.rows of
                Both height ->
                    ( ( "minmax(0, 1fr)", "min(" ++ String.fromInt height ++ "px, 75%)" ), ( [], [], [] ) )

                UpperAlone ->
                    ( ( "minmax(0, 1fr)", "0px" ), ( [], shut, shut ) )

                LowerAlone ->
                    ( ( "0px", "minmax(0, 1fr)" ), ( shut, shut, [] ) )

        shut =
            [ attribute "data-fold" "shut" ]

        panel slot ( key, body ) fold =
            Html.node "cds-resizer-panel" (attribute "slot" slot :: class "ui-ide-region wb-pane" :: attribute "data-pane" key :: fold) [ body ]
    in
    Html.node "cds-resizer-grid"
        [ attribute "axis" "y"
        , attribute "data-split" split.key
        , Html.Attributes.style "--ui-ide-start" start
        , Html.Attributes.style "--ui-ide-end" end
        ]
        [ panel "top" upper upperFold
        , resizer { slot = "handle-vertical", sibling = "nextElementSibling", extent = "offsetHeight", growth = negate } split handleFold
        , panel "bottom" lower lowerFold
        ]


resizer : { slot : String, sibling : String, extent : String, growth : Float -> Float } -> { a | label : String, onResize : Int -> msg, onReset : msg } -> List (Html.Attribute msg) -> Html msg
resizer placed sized attributes =
    Html.node "cds-resizer-handle"
        ([ attribute "slot" placed.slot
         , attribute "aria-label" sized.label
         , Html.Events.on "resize-end"
            (Json.Decode.at [ "detail", "delta" ] Json.Decode.float
                |> Json.Decode.andThen
                    (\delta ->
                        if delta == 0 then
                            Json.Decode.fail "a click without a move"

                        else
                            Json.Decode.map2
                                (\size dragged ->
                                    sized.onResize
                                        (Maybe.withDefault (size + round (placed.growth delta)) (Maybe.map (\_ -> size) dragged))
                                )
                                (Json.Decode.at [ "target", placed.sibling, placed.extent ] Json.Decode.int)
                                (Json.Decode.maybe (Json.Decode.at [ "target", "dataset", "syntheticActive" ] Json.Decode.string))
                    )
            )
         , Html.Events.on "resize-reset" (Json.Decode.succeed sized.onReset)
         ]
            ++ attributes
        )
        []


window : Rail -> { label : String, front : Maybe (Front msg) } -> Regions msg -> List (Html msg) -> Html msg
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

        pane (Region placed) =
            Html.div
                [ class
                    (case placed.ground of
                        Ui.WithBackground ->
                            "cds--layer-two cds--layer__with-background ui-ide-pane"

                        Ui.Transparent ->
                            "ui-ide-pane"
                    )
                ]
                placed.body

        column (Region placed) =
            Html.div [ class "cds--css-grid-column cds--sm:col-span-4 cds--md:col-span-8 cds--lg:col-span-16", attribute "data-region" placed.key ] [ pane (Region placed) ]

        panel attributes (Region placed) =
            Html.node "cds-resizer-panel" (class "ui-ide-region" :: attribute "data-region" placed.key :: attributes) [ pane (Region placed) ]

        handle sized sibling growth =
            resizer { slot = "handle-horizontal", sibling = sibling, extent = "offsetWidth", growth = growth } sized []

        widths width =
            case width of
                Pixels size ->
                    ( "min(" ++ String.fromInt size ++ "px, 50%)", "minmax(0, 1fr)" )

                Shares own rest ->
                    ( "minmax(0, " ++ String.fromInt own ++ "fr)", "minmax(0, " ++ String.fromInt rest ++ "fr)" )

        grid attributes ( start, end ) halves =
            Html.node "cds-resizer-grid"
                (attribute "axis" "x"
                    :: Html.Attributes.style "--ui-ide-start" start
                    :: Html.Attributes.style "--ui-ide-end" end
                    :: attributes
                )
                halves

        split attributes arranged =
            case arranged of
                Alone placed ->
                    panel attributes placed

                Leading sized rest ->
                    grid attributes
                        (widths sized.width)
                        [ panel [ attribute "slot" "left" ] sized.region, handle sized "previousElementSibling" identity, slotted "right" rest ]

                Trailing rest sized ->
                    grid attributes
                        ((\( own, other ) -> ( other, own )) (widths sized.width))
                        [ slotted "left" rest, handle sized "nextElementSibling" negate, panel [ attribute "slot" "right" ] sized.region ]

        slotted side arranged =
            case arranged of
                Alone placed ->
                    panel [ attribute "slot" side ] placed

                _ ->
                    Html.node "cds-resizer-panel" [ attribute "slot" side, class "ui-ide-region" ] [ split [] arranged ]
        shape arranged =
            case arranged of
                Alone (Region placed) ->
                    placed.key

                Leading sized rest ->
                    (\(Region placed) -> placed.key) sized.region ++ "|" ++ shape rest

                Trailing rest sized ->
                    shape rest ++ "|" ++ (\(Region placed) -> placed.key) sized.region
    in
    Html.Keyed.node "main"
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
                    [ ( "front"
                      , Html.div [ class "cds--css-grid cds--css-grid--full-width" ]
                            [ Html.div [ class "cds--css-grid-column cds--sm:col-span-4 cds--md:col-span-8 cds--lg:col-span-16" ] [ switcher picking ] ]
                      )
                    ]
                )
                frame.front
            )
            ++ (case regions of
                    OneAtATime shown ->
                        ( "one"
                        , Html.div [ class "cds--css-grid cds--css-grid--full-width cds--css-grid--condensed cds--layer-one ui-ide-grid" ] (List.map column shown)
                        )

                    SideBySide arranged ->
                        ( "side:" ++ shape arranged, split [ class "cds--layer-one ui-ide-split" ] arranged )
               )
            :: List.indexedMap (\index each -> ( "after:" ++ String.fromInt index, each )) after
        )
