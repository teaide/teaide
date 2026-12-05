module Ui.Shell exposing
    ( Action
    , Collapse(..)
    , Expansion(..)
    , Link
    , Navigation(..)
    , Place(..)
    , link
    , opens
    , press
    , view
    )

{-| Carbon's UI shell: the header, its global actions and panels, the side nav, and the content region (C-SHELL).
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import Ui


{-| A header global action: one that does something, or one that opens its header panel.
-}
type Action msg
    = Press { label : String, glyph : String, onPress : msg }
    | Opens { key : String, label : String, glyph : String, expansion : Expansion, body : List (Ui.Block msg) }


{-| Whether a header panel or an expandable side nav is open.
-}
type Expansion
    = Expanded
    | Collapsed


{-| The side nav's collapse modes in `cds-side-nav`.
-}
type Collapse
    = Fixed
    | Rail
    | Responsive


{-| A surface with a side nav, or one with only the header.
-}
type Navigation msg
    = HeaderOnly
    | SideNav Collapse String (List (Link msg))


{-| Whether a side nav link is the current place.
-}
type Place
    = Current
    | Elsewhere


{-| A side nav link.
-}
type Link msg
    = Link { label : String, href : String, place : Place, onGo : msg }


press : String -> String -> msg -> Action msg
press label glyph onPress =
    Press { label = label, glyph = glyph, onPress = onPress }


opens : { key : String, label : String, glyph : String, expansion : Expansion } -> List (Ui.Block msg) -> Action msg
opens panel body =
    Opens { key = panel.key, label = panel.label, glyph = panel.glyph, expansion = panel.expansion, body = body }


link : String -> String -> Place -> msg -> Link msg
link label href place onGo =
    Link { label = label, href = href, place = place, onGo = onGo }


view : { label : String, prefix : String, product : String, home : String } -> List (Action msg) -> Navigation msg -> Ui.Grid msg -> List (Html msg)
view brand actions navigation content =
    let
        glyph name =
            Html.node "x-icon" [ Html.Attributes.property "glyph" (Encode.string name), attribute "slot" "icon" ] []

        action each =
            case each of
                Press pressed ->
                    Html.node "cds-header-global-action"
                        [ attribute "aria-label" pressed.label
                        , attribute "tooltip-text" pressed.label
                        , Html.Events.onClick pressed.onPress
                        ]
                        [ glyph pressed.glyph ]

                Opens panel ->
                    Html.node "cds-header-global-action"
                        [ attribute "aria-label" panel.label
                        , attribute "tooltip-text" panel.label
                        , attribute "panel-id" panel.key
                        ]
                        [ glyph panel.glyph ]

        panels =
            List.filterMap
                (\each ->
                    case each of
                        Press _ ->
                            Nothing

                        Opens panel ->
                            Just
                                (Html.node "cds-header-panel"
                                    (attribute "id" panel.key
                                        :: attribute "aria-label" panel.label
                                        :: expanded panel.expansion
                                    )
                                    (List.map Ui.blockHtml panel.body)
                                )
                )
                actions

        expanded expansion =
            case expansion of
                Expanded ->
                    [ attribute "expanded" "" ]

                Collapsed ->
                    []

        name =
            Html.node "cds-header-name" [ attribute "href" brand.home, attribute "prefix" brand.prefix ] [ Html.text brand.product ]

        global =
            Html.div [ class "cds--header__global" ] (List.map action actions)

        header =
            case navigation of
                HeaderOnly ->
                    [ name, global ] ++ panels

                SideNav collapse label links ->
                    [ Html.node "cds-header-menu-button"
                        [ attribute "button-label-active" "Close menu", attribute "button-label-inactive" "Open menu" ]
                        []
                    , name
                    , global
                    , Html.node "cds-side-nav"
                        [ attribute "aria-label" label
                        , attribute "collapse-mode"
                            (case collapse of
                                Fixed ->
                                    "fixed"

                                Rail ->
                                    "rail"

                                Responsive ->
                                    "responsive"
                            )
                        ]
                        [ Html.node "cds-side-nav-items" [] (List.map sideLink links) ]
                    ]
                        ++ panels

        sideLink (Link each) =
            Html.node "cds-side-nav-link"
                (attribute "href" each.href
                    :: Html.Events.preventDefaultOn "click" (Decode.succeed ( each.onGo, True ))
                    :: (case each.place of
                            Current ->
                                [ attribute "active" "" ]

                            Elsewhere ->
                                []
                       )
                )
                [ Html.text each.label ]
    in
    [ Html.node "cds-header" [ attribute "aria-label" brand.label ] header
    , Html.main_ [ class "cds--content" ] [ Ui.gridHtml content ]
    ]
