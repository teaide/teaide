module Ui.Shell exposing
    ( Action
    , Badge(..)
    , Entry
    , Hook(..)
    , Link
    , Nav
    , Navigation(..)
    , Place(..)
    , Stance(..)
    , Switch
    , entry
    , header
    , item
    , link
    , menu
    , note
    , opens
    , press
    , switch
    , switcher
    )

{-| Carbon's UI shell (C-SHELL): the 48 px header with its menu button, name, header menus and 48 px global actions, each owning one header panel; the side nav, as a rail of views or only as the small-screen home of the header menus; the switcher.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, id, property)
import Html.Events
import Json.Decode
import Json.Encode


{-| A data attribute other code finds an element by, or none.
-}
type Hook
    = Hook String String
    | Unhooked


{-| Whether a link or a menu entry is the current place.
-}
type Place
    = Current
    | Elsewhere


{-| A count on a global action, through Carbon's badge indicator, or none.
-}
type Badge
    = Counted Int
    | Unbadged


{-| What a global action's press does to it: nothing it keeps, a toggle it holds (aria-pressed), or a panel it opens (aria-expanded).
-}
type Stance
    = Plain
    | Pressed Place
    | Expanded Place


{-| A header menu entry: one that goes somewhere, or a line that only says something (a section's name, a refusal).
-}
type Entry msg
    = Goes { label : String, place : Place, hook : Hook, onGo : msg }
    | Says String


{-| What the header's navigation holds, in the header from `lg` and in the side nav below it: a header menu, or a header nav item that goes somewhere at once.
-}
type Nav msg
    = Menu { key : String, label : String, trigger : String, glyph : String, entries : List (Entry msg) }
    | Item { label : String, place : Place, hooks : List Hook, onGo : msg }


{-| A header global action: one that does something, or one that opens its header panel.
-}
type Action msg
    = Press { key : String, label : String, glyph : String, badge : Badge, stance : Stance, hooks : List Hook, onPress : msg }
    | Opens { key : String, label : String, glyph : String, badge : Badge, hooks : List Hook, panel : List (Html msg) }


{-| A side nav link of the rail.
-}
type Link msg
    = Link { label : String, glyph : String, place : Place, hook : Hook, onGo : msg }


{-| The side nav: a rail of views over a foot, or only the header menus below `lg`.
-}
type Navigation msg
    = Rail (List (Link msg)) (List (Link msg))
    | MenusOnly


{-| A switcher item of the switcher panel.
-}
type Switch msg
    = Switch { label : String, place : Place, hook : Hook, onGo : msg }


entry : String -> Place -> Hook -> msg -> Entry msg
entry label place hook onGo =
    Goes { label = label, place = place, hook = hook, onGo = onGo }


note : String -> Entry msg
note words =
    Says words


menu : { key : String, label : String, trigger : String, glyph : String } -> List (Entry msg) -> Nav msg
menu named entries =
    Menu { key = named.key, label = named.label, trigger = named.trigger, glyph = named.glyph, entries = entries }


item : { label : String, place : Place, hooks : List Hook } -> msg -> Nav msg
item named onGo =
    Item { label = named.label, place = named.place, hooks = named.hooks, onGo = onGo }


press : { key : String, label : String, glyph : String, badge : Badge, stance : Stance, hooks : List Hook } -> msg -> Action msg
press named onPress =
    Press { key = named.key, label = named.label, glyph = named.glyph, badge = named.badge, stance = named.stance, hooks = named.hooks, onPress = onPress }


opens : { key : String, label : String, glyph : String, badge : Badge, hooks : List Hook } -> List (Html msg) -> Action msg
opens named panel =
    Opens { key = named.key, label = named.label, glyph = named.glyph, badge = named.badge, hooks = named.hooks, panel = panel }


link : { label : String, glyph : String, place : Place, hook : Hook } -> msg -> Link msg
link named onGo =
    Link { label = named.label, glyph = named.glyph, place = named.place, hook = named.hook, onGo = onGo }


switch : { label : String, place : Place, hook : Hook } -> msg -> Switch msg
switch named onGo =
    Switch { label = named.label, place = named.place, hook = named.hook, onGo = onGo }


switcher : String -> List (Switch msg) -> Html msg
switcher label items =
    Html.node "cds-switcher"
        [ attribute "aria-label" label ]
        (List.map
            (\(Switch each) ->
                Html.node "cds-switcher-item"
                    (attribute "href" "#"
                        :: Html.Events.preventDefaultOn "click" (Json.Decode.succeed ( each.onGo, True ))
                        :: hooked each.hook
                        ++ chosen "selected" each.place
                    )
                    [ Html.text each.label ]
            )
            items
        )


header : { label : String, product : String, home : String } -> List (Nav msg) -> List (Action msg) -> Navigation msg -> Html msg
header brand menus actions navigation =
    let
        glyph slot name =
            Html.node "x-icon" [ property "glyph" (Json.Encode.string name), attribute "slot" slot ] []

        badged badge =
            case badge of
                Counted count ->
                    if count > 0 then
                        [ Html.node "cds-badge-indicator" [ attribute "slot" "badge-indicator", attribute "count" (String.fromInt count) ] [] ]

                    else
                        []

                Unbadged ->
                    []

        last =
            List.length actions - 1

        aligned at =
            if at == last then
                [ attribute "tooltip-alignment" "right" ]

            else
                []

        action at each =
            case each of
                Press pressed ->
                    let
                        held state place =
                            case place of
                                Current ->
                                    [ property "active" (Json.Encode.bool True), attribute state "true" ]

                                Elsewhere ->
                                    [ property "active" (Json.Encode.bool False), attribute state "false" ]
                    in
                    Html.node "cds-header-global-action"
                        (id pressed.key
                            :: attribute "aria-label" pressed.label
                            :: attribute "tooltip-text" pressed.label
                            :: Html.Events.onClick pressed.onPress
                            :: (case pressed.stance of
                                    Plain ->
                                        []

                                    Pressed place ->
                                        held "data-aria-pressed" place

                                    Expanded place ->
                                        held "data-aria-expanded" place
                               )
                            ++ aligned at
                            ++ List.concatMap hooked pressed.hooks
                        )
                        (glyph "icon" (pressed.glyph ++ "/20") :: badged pressed.badge)

                Opens panel ->
                    Html.node "cds-header-global-action"
                        (id panel.key
                            :: attribute "aria-label" panel.label
                            :: attribute "tooltip-text" panel.label
                            :: attribute "panel-id" (panel.key ++ "-panel")
                            :: aligned at
                            ++ List.concatMap hooked panel.hooks
                        )
                        (glyph "icon" (panel.glyph ++ "/20") :: badged panel.badge)

        panels =
            List.filterMap
                (\each ->
                    case each of
                        Press _ ->
                            Nothing

                        Opens panel ->
                            Just (Html.node "cds-header-panel" [ id (panel.key ++ "-panel"), attribute "aria-label" panel.label ] panel.panel)
                )
                actions

        headerMenu nav =
            case nav of
                Menu named ->
                    dropdown named

                Item going ->
                    Html.node "cds-header-nav-item"
                        (attribute "href" "#"
                            :: Html.Events.preventDefaultOn "click" (Json.Decode.succeed ( going.onGo, True ))
                            :: List.concatMap hooked going.hooks
                            ++ chosen "is-active" going.place
                        )
                        [ Html.text going.label ]

        dropdown named =
            Html.node "cds-header-menu"
                [ id named.key, attribute "menu-label" named.label, attribute "trigger-content" named.trigger, attribute "data-menu" named.key ]
                (List.map
                    (\each ->
                        case each of
                            Goes going ->
                                Html.node "cds-header-menu-item"
                                    (attribute "href" "#"
                                        :: Html.Events.preventDefaultOn "click" (Json.Decode.succeed ( going.onGo, True ))
                                        :: hooked going.hook
                                        ++ chosen "is-active" going.place
                                    )
                                    [ Html.text going.label ]

                            Says words ->
                                Html.node "cds-header-menu-item" [ attribute "href" "#", attribute "aria-disabled" "true", attribute "data-heading" words ] [ Html.text words ]
                    )
                    named.entries
                )

        sideMenu nav =
            case nav of
                Menu named ->
                    sideDropdown named

                Item going ->
                    Html.node "cds-side-nav-link"
                        (attribute "href" "#"
                            :: Html.Events.preventDefaultOn "click" (Json.Decode.succeed ( going.onGo, True ))
                            :: chosen "active" going.place
                        )
                        [ Html.text going.label ]

        sideDropdown named =
            Html.node "cds-side-nav-menu"
                [ Html.Attributes.property "title" (Json.Encode.string named.trigger) ]
                (glyph "title-icon" named.glyph
                    :: List.filterMap
                        (\each ->
                            case each of
                                Goes going ->
                                    Just
                                        (Html.node "cds-side-nav-menu-item"
                                            (attribute "href" "#"
                                                :: Html.Events.preventDefaultOn "click" (Json.Decode.succeed ( going.onGo, True ))
                                                :: chosen "active" going.place
                                            )
                                            [ Html.text going.label ]
                                        )

                                Says _ ->
                                    Nothing
                        )
                        named.entries
                )

        sideLink (Link each) =
            Html.node "cds-side-nav-link"
                (attribute "href" "#"
                    :: Html.Events.preventDefaultOn "click" (Json.Decode.succeed ( each.onGo, True ))
                    :: hooked each.hook
                    ++ chosen "active" each.place
                )
                [ glyph "title-icon" each.glyph, Html.text each.label ]

        menuItems =
            if List.isEmpty menus then
                []

            else
                [ Html.node "cds-header-side-nav-items" [ attribute "has-divider" "" ] (List.map sideMenu menus) ]

        side =
            case navigation of
                Rail top foot ->
                    Html.node "cds-side-nav"
                        [ attribute "aria-label" "Views", attribute "collapse-mode" "rail", id "rail" ]
                        [ Html.node "cds-side-nav-items"
                            []
                            (menuItems
                                ++ List.map sideLink top
                                ++ (if List.isEmpty foot then
                                        []

                                    else
                                        Html.node "cds-side-nav-divider" [] [] :: List.map sideLink foot
                                   )
                            )
                        ]

                MenusOnly ->
                    Html.node "cds-side-nav"
                        [ attribute "aria-label" "Menus", attribute "collapse-mode" "responsive", attribute "is-not-persistent" "" ]
                        [ Html.node "cds-side-nav-items" [] menuItems ]
    in
    Html.node "cds-header"
        [ attribute "aria-label" brand.label ]
        ([ Html.node "cds-header-menu-button" [ attribute "button-label-active" "Close navigation", attribute "button-label-inactive" "Open navigation" ] []
         , Html.node "cds-header-name" [ attribute "href" brand.home, attribute "prefix" "" ] [ Html.text brand.product ]
         , Html.node "cds-header-nav" [ attribute "menu-bar-label" brand.label ] (List.map headerMenu menus)
         , Html.div [ Html.Attributes.class "cds--header__global" ] (List.indexedMap action actions)
         ]
            ++ panels
            ++ [ side ]
        )


hooked : Hook -> List (Html.Attribute msg)
hooked hook =
    case hook of
        Hook name value ->
            [ attribute ("data-" ++ name) value ]

        Unhooked ->
            []


chosen : String -> Place -> List (Html.Attribute msg)
chosen name place =
    case place of
        Current ->
            [ attribute name "" ]

        Elsewhere ->
            []
