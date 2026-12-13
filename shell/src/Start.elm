module Start exposing (App, Awaiting(..), Drag(..), Editing(..), Entry, Event(..), Face, Fold(..), Form(..), Listing(..), Menu(..), Naming(..), Pinning(..), Section, Session, Showing(..), Switching(..), Tone(..), idle, preview, view)

{-| The compositor's start screen (`Desktop.Start`, the live tiles preset): groups of live tiles packed on a grid of square cells (`Mosaic`), scrolled vertically, each tile drawing the live face its thing has at its size; and the app on screen, full screen under a thin bar that goes back to Start. Pressing a tile opens its thing; dragging it moves it at frame rate inside `x-start` (`shell/www/start.js`) while the others flow out of its way, and only the drop is committed. Apps are surfaces of the surface layer (docs/os.md §4.5), so going back and forth never recreates an editor or a terminal. The compositor's session (the app on screen, the recent apps, a drag, a menu, the switcher, the All apps list, a group being renamed) is never committed; the person's groups and tiles are (`Arrange.Started`).
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Json.Decode as Decode
import Json.Encode as Encode
import Mosaic exposing (Mosaic)
import Ui.Os
import Widget


{-| What fills the window: the start screen, or an app by its tile's key.
-}
type Showing
    = Home
    | Showing String


{-| A tile being dragged: its key, the start screen when it was lifted, and where it would land now (nothing until the pointer reaches another place).
-}
type Drag
    = Still
    | Lifted { key : String, before : Mosaic, target : Maybe Mosaic.Spot }


{-| The context menu open on a tile or a group's header, at a point of the window.
-}
type Menu
    = Unmenued
    | TileMenu String Int Int
    | GroupMenu Int Int Int


{-| Whether the switcher is up, and the recent app it points at.
-}
type Switching
    = Resting
    | Switching Int


{-| Whether the All apps list is open, and its filter.
-}
type Listing
    = Unlisted
    | Listed String


{-| The group whose header is being renamed.
-}
type Naming
    = Unnamed
    | Naming Int


{-| Whether the person just gave the agents a goal from here, and how many goals the board had then: the next goal to arrive is pinned.
-}
type Awaiting
    = NoGoal
    | AwaitingGoal Int


{-| Whether a home screen is being arranged (Edit home: a remove button on each widget and a row to add one) or used.
-}
type Editing
    = Using
    | Editing


{-| Whether something folded away on a home screen (the phone's pill of agents, the tray's other apps, a widget's sheet) is open.
-}
type Fold
    = Folded
    | Unfolded


{-| The compositor's session; on a home screen also the page on show (0 is the prompt's), Edit home, the phone's pill, its tray's other apps, the account's sheet, the People sheet Share opens, and who is here now.
-}
type alias Session =
    { showing : Showing, recent : List String, drag : Drag, menu : Menu, switching : Switching, listing : Listing, naming : Naming, seen : List ( String, Int ), awaiting : Awaiting, page : Int, editing : Editing, island : Fold, tray : Fold, account : Fold, share : Fold, here : Ui.Os.Gathering }


idle : Session
idle =
    { showing = Home, recent = [], drag = Still, menu = Unmenued, switching = Resting, listing = Unlisted, naming = Unnamed, seen = [], awaiting = NoGoal, page = 0, editing = Using, island = Folded, tray = Folded, account = Folded, share = Folded, here = { you = Nothing, others = [] } }


{-| Whether a start screen is drawn on a computer (groups of six cells side by side) or a phone (one column four cells wide).
-}
type Form
    = Wide
    | Narrow


{-| A tile's colour family, from the kind of thing it shows: a Carbon tag colour mixed quietly into the layer.
-}
type Tone
    = Blue
    | Purple
    | Magenta
    | Teal
    | Cyan
    | Green
    | Gray


{-| What a tile draws: its name, its icon, its tone, its face at its size (frames it flips through and its badge), and what keeps its data live (display markers).
-}
type alias Face msg =
    { title : String, icon : String, tone : Tone, inner : Html msg, live : List (Html msg) }


{-| Whether the app on screen is pinned to the start screen.
-}
type Pinning
    = Pinned
    | Unpinned


{-| The app on screen: its tile's key, the surface it shows (none for an app the compositor draws itself), its title, a detail, its icon, the actions its content lifts, and whether it is pinned.
-}
type alias App msg =
    { key : String, surface : Maybe String, title : String, detail : String, icon : String, actions : List (Html msg), pinning : Pinning }


{-| Something the All apps list offers to open or pin.
-}
type alias Entry =
    { key : String, title : String, detail : String, icon : String }


type alias Section =
    { name : String, entries : List Entry }


{-| What the person did on the start screen or the home screen: on a home screen also a page turned, the prompt written and sent, a question answered (its id and the answer), Edit home turned on or off, the phone's pill, its tray's other apps, the account's sheet or the People sheet opened or closed, who is here now told; a widget taken off is `UnpinnedKey`, one put on `PinnedKey`.
-}
type Event
    = Opened String
    | WentBackToChat
    | WentBackWorkspace
    | WentBackFromEditor
    | Commands
    | WentHome
    | Switched Int
    | SwitchedTo String
    | SwitchEnded
    | ClosedApp String
    | Resized String Mosaic.Size
    | UnpinnedKey String
    | PinnedKey String
    | Moved String Mosaic.Spot
    | Grabbed String
    | Hovered Int Int Int
    | Dropped
    | Cancelled
    | Menued Menu
    | Renaming Naming
    | Renamed Int String
    | Ungrouped Int
    | Listing Listing
    | PinnedShown
    | Paged Int
    | Prompted String
    | Prompting
    | Answered String String
    | Edited Editing
    | Islanded Fold
    | Trayed Fold
    | Accounted Fold
    | Shared Fold
    | Gathered Ui.Os.Gathering


preview : Session -> Mosaic -> List Mosaic.Group
preview session mosaic =
    case session.drag of
        Lifted lifted ->
            let
                groups =
                    Mosaic.groups lifted.before

                moved =
                    { key = lifted.key, size = Maybe.withDefault Mosaic.Medium (Mosaic.sizeOf lifted.key lifted.before) }

                without =
                    List.map (\group -> { group | tiles = List.filter (\tile -> tile.key /= lifted.key) group.tiles }) groups
            in
            case lifted.target of
                Nothing ->
                    groups

                Just (Mosaic.Into index at) ->
                    if index >= List.length groups then
                        without ++ [ { name = "", tiles = [ moved ] } ]

                    else
                        List.indexedMap (\each group -> if each == index then { group | tiles = List.take at group.tiles ++ moved :: List.drop at group.tiles } else group) without

                Just (Mosaic.Apart index) ->
                    List.take index without ++ { name = "", tiles = [ moved ] } :: List.drop index without

        Still ->
            Mosaic.groups mosaic


view :
    { event : Event -> msg }
    -> { mosaic : Mosaic, session : Session, face : String -> Mosaic.Size -> Face msg, form : Form, top : { lead : List (Html msg), centre : List (Html msg), trail : List (Html msg) }, appTop : List (Html msg), app : Maybe (App msg), sections : List Section, chords : Encode.Value, said : Html msg }
    -> List (Html msg)
view config drawn =
    let
        event =
            config.event

        session =
            drawn.session

        shown =
            preview session drawn.mosaic

        across =
            case drawn.form of
                Wide ->
                    6

                Narrow ->
                    4

        flow =
            Mosaic.Across across

        lifted =
            case session.drag of
                Lifted found ->
                    Just found.key

                Still ->
                    Nothing

        sizeName size =
            case size of
                Mosaic.Small ->
                    "small"

                Mosaic.Medium ->
                    "medium"

                Mosaic.Wide ->
                    "wide"

                Mosaic.Large ->
                    "large"

        toneName tone =
            case tone of
                Blue ->
                    "blue"

                Purple ->
                    "purple"

                Magenta ->
                    "magenta"

                Teal ->
                    "teal"

                Cyan ->
                    "cyan"

                Green ->
                    "green"

                Gray ->
                    "gray"

        placedStyle placed =
            "--x:" ++ String.fromInt placed.x ++ ";--y:" ++ String.fromInt placed.y ++ ";--w:" ++ String.fromInt placed.width ++ ";--h:" ++ String.fromInt placed.height ++ ";--s:" ++ String.fromInt (modBy 5 (placed.x * 3 + placed.y * 7 + String.length placed.key))

        tile placed =
            let
                face =
                    drawn.face placed.key placed.size
            in
            Html.div
                [ class ("st-tile st-" ++ sizeName placed.size ++ " st-tone-" ++ toneName face.tone)
                , attribute "style" (placedStyle placed)
                , attribute "data-tile" placed.key
                , attribute "data-size" (sizeName placed.size)
                , attribute "data-place" (String.join "," (List.map String.fromInt [ placed.x, placed.y, placed.width, placed.height ]))
                , Html.Events.onClick (event (Opened placed.key))
                , Html.Events.preventDefaultOn "contextmenu" (Decode.map2 (\x y -> ( event (Menued (TileMenu placed.key x y)), True )) (Decode.field "clientX" Decode.int) (Decode.field "clientY" Decode.int))
                ]
                (Html.button [ class "st-open", attribute "type" "button", attribute "aria-labelledby" ("st-name-" ++ placed.key), attribute "data-tile-open" placed.key ] []
                    :: face.inner
                    :: Html.span [ class "st-name cds--type-label-01", id ("st-name-" ++ placed.key) ] [ Html.text face.title ]
                    :: Html.button
                        [ class "st-more"
                        , attribute "type" "button"
                        , attribute "aria-label" ("Tile actions: " ++ face.title)
                        , attribute "data-tile-more" placed.key
                        , Html.Events.stopPropagationOn "click" (Decode.map2 (\x y -> ( event (Menued (TileMenu placed.key x y)), True )) (Decode.field "clientX" Decode.int) (Decode.field "clientY" Decode.int))
                        ]
                        [ Widget.icon "overflow-menu--vertical" [] ]
                    :: face.live
                )

        rowsOf placedTiles =
            List.foldl (\placed most -> max most (placed.y + placed.height)) 0 placedTiles

        groupView index group =
            let
                packed =
                    Mosaic.pack flow group.tiles

                header =
                    case session.naming of
                        Naming naming ->
                            if naming == index then
                                Html.input
                                    [ class "cds--text-input st-group-input cds--type-heading-compact-01"
                                    , id ("st-group-name-" ++ String.fromInt index)
                                    , attribute "value" group.name
                                    , attribute "aria-label" "Group name"
                                    , attribute "placeholder" "Name group"
                                    , Html.Events.on "change" (Decode.map (\name -> event (Renamed index name)) (Decode.at [ "target", "value" ] Decode.string))
                                    , Html.Events.on "keydown"
                                        (Decode.field "key" Decode.string
                                            |> Decode.andThen
                                                (\key ->
                                                    case key of
                                                        "Escape" ->
                                                            Decode.succeed (event (Renaming Unnamed))

                                                        "Enter" ->
                                                            Decode.map (\name -> event (Renamed index name)) (Decode.at [ "target", "value" ] Decode.string)

                                                        _ ->
                                                            Decode.fail key
                                                )
                                        )
                                    ]
                                    []

                            else
                                named

                        Unnamed ->
                            named

                named =
                    Html.button
                        [ class
                            ("st-group-name cds--type-heading-compact-01"
                                ++ (if String.isEmpty group.name then
                                        " st-group-unnamed"

                                    else
                                        ""
                                   )
                            )
                        , attribute "type" "button"
                        , attribute "data-group-name" (String.fromInt index)
                        , Html.Events.onClick (event (Renaming (Naming index)))
                        , Html.Events.preventDefaultOn "contextmenu" (Decode.map2 (\x y -> ( event (Menued (GroupMenu index x y)), True )) (Decode.field "clientX" Decode.int) (Decode.field "clientY" Decode.int))
                        ]
                        [ Html.text
                            (if String.isEmpty group.name then
                                "Name group"

                             else
                                group.name
                            )
                        ]

                placeholder =
                    List.filterMap
                        (\placed ->
                            if Just placed.key == lifted then
                                Just ( "placeholder", Html.div [ class "st-placeholder", attribute "style" (placedStyle placed), attribute "aria-hidden" "true" ] [] )

                            else
                                Nothing
                        )
                        packed
            in
            ( "group-" ++ String.fromInt index
            , Html.section [ class "st-group", attribute "aria-label" (if String.isEmpty group.name then "Group " ++ String.fromInt (index + 1) else group.name) ]
                [ Html.div [ class "st-group-head" ] [ header ]
                , Html.Keyed.node "div"
                    [ class "st-grid"
                    , attribute "data-group-grid" (String.fromInt index)
                    , attribute "data-across" (String.fromInt across)
                    , attribute "style" ("--across:" ++ String.fromInt across ++ ";--rows:" ++ String.fromInt (max 1 (rowsOf packed)))
                    , attribute "role" "group"
                    ]
                    (List.filterMap
                        (\placed ->
                            if Just placed.key == lifted then
                                Nothing

                            else
                                Just ( placed.key, tile placed )
                        )
                        packed
                        ++ placeholder
                    )
                ]
            )

        groupCount =
            List.length shown

        lift =
            case session.drag of
                Lifted found ->
                    Maybe.withDefault (Html.text "")
                        (Maybe.map
                            (\size ->
                                let
                                    ( width, height ) =
                                        Mosaic.cells size

                                    face =
                                        drawn.face found.key size
                                in
                                Html.div
                                    [ class ("st-tile st-lifted st-" ++ sizeName size ++ " st-tone-" ++ toneName face.tone)
                                    , attribute "style" ("--w:" ++ String.fromInt width ++ ";--h:" ++ String.fromInt height)
                                    , attribute "aria-hidden" "true"
                                    ]
                                    [ face.inner, Html.span [ class "st-name cds--type-label-01" ] [ Html.text face.title ] ]
                            )
                            (Mosaic.sizeOf found.key found.before)
                        )

                Still ->
                    Html.text ""

        screen =
            Html.div
                [ class
                    (case session.drag of
                        Lifted _ ->
                            "st-screen st-moving"

                        Still ->
                            "st-screen"
                    )
                , attribute "data-start" ""
                , attribute "style" ("--st-count:" ++ String.fromInt (max 1 groupCount))
                ]
                [ Html.Keyed.node "div"
                    [ class "st-groups" ]
                    (List.indexedMap groupView shown
                        ++ (case session.drag of
                                Lifted _ ->
                                    [ ( "group-new"
                                      , Html.section [ class "st-group st-group-new" ]
                                            [ Html.div [ class "st-group-head" ] [ Html.span [ class "cds--type-heading-compact-01 st-group-unnamed" ] [ Html.text "New group" ] ]
                                            , Html.div [ class "st-grid st-grid-new", attribute "data-group-grid" (String.fromInt groupCount), attribute "data-across" (String.fromInt across), attribute "style" ("--across:" ++ String.fromInt across ++ ";--rows:2") ] []
                                            ]
                                      )
                                    ]

                                Still ->
                                    []
                           )
                    )
                , lift
                ]

        iconButton glyph label act extra =
            Html.node "cds-icon-button"
                ([ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom", Html.Events.onClick act ] ++ extra)
                [ Widget.icon glyph [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text label ] ]

        appBar app =
            Html.header [ class "st-top st-appbar", attribute "data-app" app.key ]
                [ iconButton "arrow--left" "Start (⌘Esc)" (event WentHome) [ class "st-home", attribute "data-start-home" "" ]
                , Widget.icon app.icon [ class "st-app-icon" ]
                , Html.h1 [ class "st-app-title cds--type-heading-compact-01" ] [ Html.text app.title ]
                , Html.span [ class "st-app-detail cds--type-label-01" ] [ Html.text app.detail ]
                , Html.div [ class "st-app-actions" ] app.actions
                , Html.span [ class "st-spacer" ] []
                , drawn.said
                , Html.div [ class "st-app-top" ] drawn.appTop
                , case app.pinning of
                    Pinned ->
                        iconButton "pin--filled" "Unpin from Start" (event PinnedShown) [ attribute "data-start-pin" "pinned" ]

                    Unpinned ->
                        iconButton "pin" "Pin to Start" (event PinnedShown) [ attribute "data-start-pin" "unpinned" ]
                , iconButton "switcher" "Switch apps (⌥Tab)" (event (Switched 1)) [ attribute "data-start-switch" "" ]
                , iconButton "close" "Close the app" (event (ClosedApp app.key)) [ attribute "data-start-close" "" ]
                ]

        startBar =
            Html.header [ class "st-top st-startbar" ]
                [ Html.div [ class "st-lead" ] (Html.h1 [ class "st-title cds--type-heading-03" ] [ Html.text "Start" ] :: drawn.top.lead)
                , Html.div [ class "st-centre" ] drawn.top.centre
                , Html.div [ class "st-trail" ]
                    (drawn.said
                        :: drawn.top.trail
                        ++ [ Html.node "cds-button"
                                [ attribute "kind" "ghost", attribute "size" "sm", class "st-all", attribute "data-start-all" "", attribute "aria-label" "All apps", Html.Events.onClick (event (Listing (Listed ""))) ]
                                [ Html.span [ class "st-all-label" ] [ Html.text "All apps" ], Widget.icon "apps" [ attribute "slot" "icon" ] ]
                           ]
                    )
                ]

        recentEntries =
            List.map (\key -> ( key, drawn.face key Mosaic.Small )) session.recent

        switcher =
            case session.switching of
                Switching at ->
                    Html.div [ class "st-switcher", attribute "role" "dialog", attribute "aria-label" "Recent apps" ]
                        [ Html.p [ class "cds--type-label-01 st-switcher-title" ] [ Html.text "Recent apps · ⌥Tab" ]
                        , Html.div [ class "st-switcher-row", attribute "role" "listbox" ]
                            (List.indexedMap
                                (\index ( key, face ) ->
                                    Html.button
                                        [ class
                                            ("st-switch-item st-tone-"
                                                ++ toneName face.tone
                                                ++ (if index == modBy (max 1 (List.length recentEntries)) at then
                                                        " st-switch-current"

                                                    else
                                                        ""
                                                   )
                                            )
                                        , attribute "type" "button"
                                        , attribute "role" "option"
                                        , attribute "data-switch" key
                                        , Html.Events.onClick (event (SwitchedTo key))
                                        ]
                                        [ Widget.icon face.icon [], Html.span [ class "cds--type-label-01" ] [ Html.text face.title ] ]
                                )
                                (( "start", { title = "Start", icon = "grid", tone = Gray, inner = Html.text "", live = [] } ) :: recentEntries)
                            )
                        ]

                Resting ->
                    Html.text ""

        menuItem label act extra =
            Html.node "cds-menu-item" ([ attribute "label" label, attribute "data-menu-item" label, Html.Events.onClick act ] ++ extra) []

        menu =
            let
                at x y items =
                    Html.node "cds-menu"
                        [ attribute "open" ""
                        , attribute "size" "sm"
                        , attribute "label" "Tile actions"
                        , class "st-menu"
                        , property "x" (Encode.int x)
                        , property "y" (Encode.int y)
                        , Html.Events.on "cds-menu-closed" (Decode.succeed (event (Menued Unmenued)))
                        ]
                        items
            in
            case session.menu of
                TileMenu key x y ->
                    let
                        current =
                            Mosaic.sizeOf key drawn.mosaic

                        sized size label =
                            menuItem label
                                (event (Resized key size))
                                (attribute "slot" "submenu"
                                    :: (if current == Just size then
                                            [ attribute "disabled" "" ]

                                        else
                                            []
                                       )
                                )

                        here =
                            List.head (List.filterMap identity (List.indexedMap (\index group -> if List.any (\each -> each.key == key) group.tiles then Just index else Nothing) (Mosaic.groups drawn.mosaic)))
                    in
                    at x
                        y
                        [ menuItem "Open" (event (Opened key)) []
                        , Html.node "cds-menu-item"
                            [ attribute "label" "Resize", attribute "data-menu-item" "Resize" ]
                            [ sized Mosaic.Small "Small", sized Mosaic.Medium "Medium", sized Mosaic.Wide "Wide", sized Mosaic.Large "Large" ]
                        , Html.node "cds-menu-item"
                            [ attribute "label" "Move to", attribute "data-menu-item" "Move to" ]
                            (List.filterMap identity
                                (List.indexedMap
                                    (\index group ->
                                        if Just index == here then
                                            Nothing

                                        else
                                            Just
                                                (menuItem
                                                    (if String.isEmpty group.name then
                                                        "Group " ++ String.fromInt (index + 1)

                                                     else
                                                        group.name
                                                    )
                                                    (event (Moved key (Mosaic.Into index 999)))
                                                    [ attribute "slot" "submenu" ]
                                                )
                                    )
                                    (Mosaic.groups drawn.mosaic)
                                )
                                ++ [ menuItem "A new group" (event (Moved key (Mosaic.Apart (List.length (Mosaic.groups drawn.mosaic))))) [ attribute "slot" "submenu" ] ]
                            )
                        , Html.node "cds-menu-item-divider" [] []
                        , menuItem "Unpin from Start" (event (UnpinnedKey key)) [ attribute "kind" "danger" ]
                        ]

                GroupMenu index x y ->
                    at x
                        y
                        [ menuItem "Rename group" (event (Renaming (Naming index))) []
                        , menuItem "Remove group" (event (Ungrouped index)) []
                        ]

                Unmenued ->
                    Html.text ""

        pinnedKeys =
            Mosaic.keys drawn.mosaic

        allApps =
            case session.listing of
                Listed filter ->
                    let
                        wanted entry =
                            String.isEmpty filter || String.contains (String.toLower filter) (String.toLower (entry.title ++ " " ++ entry.detail))

                        row entry =
                            Html.div [ class "st-entry", attribute "data-entry" entry.key ]
                                [ Html.button [ class "st-entry-open", attribute "type" "button", Html.Events.onClick (event (Opened entry.key)) ]
                                    [ Widget.icon entry.icon [ class "st-entry-icon" ]
                                    , Html.span [ class "st-entry-title cds--type-body-compact-01" ] [ Html.text entry.title ]
                                    , Html.span [ class "st-entry-detail cds--type-label-01" ] [ Html.text entry.detail ]
                                    ]
                                , if List.member entry.key pinnedKeys then
                                    iconButton "pin--filled" "Unpin from Start" (event (UnpinnedKey entry.key)) [ attribute "data-entry-pin" "pinned" ]

                                  else
                                    iconButton "pin" "Pin to Start" (event (PinnedKey entry.key)) [ attribute "data-entry-pin" "unpinned" ]
                                ]
                    in
                    Html.aside [ class "st-apps", attribute "aria-label" "All apps" ]
                        [ Html.div [ class "st-apps-head" ]
                            [ Html.h2 [ class "cds--type-heading-compact-01" ] [ Html.text "All apps" ]
                            , iconButton "close" "Close" (event (Listing Unlisted)) [ attribute "data-apps-close" "" ]
                            ]
                        , Html.input
                            [ class "cds--text-input st-apps-filter"
                            , id "st-apps-filter"
                            , attribute "placeholder" "Filter"
                            , attribute "aria-label" "Filter apps"
                            , property "value" (Encode.string filter)
                            , Html.Events.on "input" (Decode.map (\text -> event (Listing (Listed text))) (Decode.at [ "target", "value" ] Decode.string))
                            ]
                            []
                        , Html.div [ class "st-apps-list" ]
                            (List.concatMap
                                (\section ->
                                    case List.filter wanted section.entries of
                                        [] ->
                                            []

                                        entries ->
                                            Html.h3 [ class "st-apps-section cds--type-label-01" ] [ Html.text section.name ] :: List.map row entries
                                )
                                drawn.sections
                            )
                        ]

                Unlisted ->
                    Html.text ""

        body =
            case drawn.app of
                Just app ->
                    Html.div [ class "st-app" ]
                        [ Maybe.withDefault (Html.text "") (Maybe.map (\surface -> Html.node "x-slot" [ attribute "surface" surface, class "wb-slot st-app-slot" ] []) app.surface) ]

                Nothing ->
                    screen
    in
    [ Maybe.withDefault startBar (Maybe.map appBar drawn.app)
    , Html.node "x-start"
        [ class
            (case drawn.form of
                Wide ->
                    "st-body"

                Narrow ->
                    "st-body st-narrow"
            )
        , attribute "role" "main"
        , attribute "aria-label" (Maybe.withDefault "Start" (Maybe.map .title drawn.app))
        , property "chords" drawn.chords
        , Html.Events.on "start-key"
            (Decode.at [ "detail", "run" ] Decode.string
                |> Decode.andThen
                    (\run ->
                        case run of
                            "start" ->
                                Decode.succeed (event WentHome)

                            "next" ->
                                Decode.succeed (event (Switched 1))

                            "previous" ->
                                Decode.succeed (event (Switched -1))

                            _ ->
                                Decode.fail run
                    )
            )
        , Html.Events.on "start-switched" (Decode.succeed (event SwitchEnded))
        , Html.Events.on "start-grab" (Decode.map (\key -> event (Grabbed key)) (Decode.at [ "detail", "key" ] Decode.string))
        , Html.Events.on "start-hover"
            (Decode.map3 (\group x y -> event (Hovered group x y))
                (Decode.at [ "detail", "group" ] Decode.int)
                (Decode.at [ "detail", "x" ] Decode.int)
                (Decode.at [ "detail", "y" ] Decode.int)
            )
        , Html.Events.on "start-drop" (Decode.succeed (event Dropped))
        , Html.Events.on "start-cancel" (Decode.succeed (event Cancelled))
        ]
        [ body ]
    , switcher
    , menu
    , allApps
    ]
