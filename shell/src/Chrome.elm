module Chrome exposing (Desktop, Grid(..), Handlers, Indicator(..), Layout, Link(..), Parts, Said(..), Shows(..), View, current, decoder, hiding, opening, showing, toggling, view)

{-| The compositor's chrome for a workspace pack: it reads the pack's desktop (views, named layouts, status items, header) and draws it with the person's arrangement on top: the header, the activity rail, the three docks around the editor area, and the status bar. Every resize, switch and toggle happens here at once and is committed once per gesture; the pack only says what exists and where it starts.
-}

import Arrange exposing (Arrangement, Change(..), Visibility(..))
import Dict
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Json.Decode as Decode
import Json.Encode as Encode
import Widget exposing (Act(..), Icon, Widget)


type alias Desktop msg =
    { views : List (View msg), layouts : List Layout, status : List (Item msg), header : List (Head msg) }


type alias View msg =
    { id : String, title : String, icon : Icon, mark : Mark, shows : Shows msg }


{-| What a rail item carries beside its icon.
-}
type Mark
    = Unmarked
    | Dotted
    | Counted Int


type Shows msg
    = Drawn (Widget msg)
    | Named String
    | Evidence
    | BoardView
    | ThreadsView
    | Opening Widget.Ref


type alias Layout =
    { name : String, frame : Frame }


type alias Frame =
    { rail : List String, foot : List String, left : Dock, right : Dock, bottom : Dock, center : List Widget.Ref }


type alias Dock =
    { grid : Maybe Grid, size : Int, shown : Visibility }


type Grid
    = Split Widget.Axis (List ( Int, Grid ))
    | Stack (List String) String (List String)


{-| A side of the status bar.
-}
type Side
    = Leading
    | Trailing


type alias Item msg =
    { id : String, side : Side, rank : Int, shows : Fact msg }


{-| What a status item shows: a fact of the program, or one only the shell knows.
-}
type Fact msg
    = Fact { icon : Maybe Icon, text : String, tip : String, run : Maybe msg }
    | Indicator Indicator


type Indicator
    = CursorPosition
    | FileEncoding
    | FileLanguage
    | OpenProblems
    | CoreConnection
    | NoticeBell


{-| Whether the shell is connected to the core.
-}
type Link
    = Linked
    | Unlinked


type Head msg
    = Menu { id : String, icon : Icon, text : String, items : List ( String, Maybe msg ) }
    | CommandCentre
    | LayoutMenu
    | ReviewQueue
    | NoticePanel
    | People


{-| What the chrome asks of the shell when the person acts on it; `quieted` drops a status message once it has faded.
-}
type alias Handlers msg =
    { act : Act -> msg
    , arrange : Change -> msg
    , palette : msg
    , queue : msg
    , notices : msg
    , quieted : Int -> msg
    }


{-| A routine event the status bar says for a moment, by its number: news, or a caution about what the person did (visual.md 2.14).
-}
type Said
    = Told Int String
    | Warned Int String


{-| What only the shell draws or knows, handed to the chrome: the editor area, the trusted views, any widget by name, and the facts of the header and the status bar.
-}
type alias Parts msg =
    { editors : Html msg
    , evidence : Html msg
    , board : Html msg
    , threads : Html msg
    , said : Maybe Said
    , widget : String -> Maybe (Widget msg)
    , waiting : Int
    , unread : Int
    , notices : Visibility
    , people : Html msg
    , connected : Link
    , problems : { errors : Int, warnings : Int }
    , cursor : Maybe Int
    , language : Maybe String
    }


decoder : Widget.Wiring msg -> Decode.Decoder (Desktop msg)
decoder wiring =
    let
        int =
            Encode.int

        key =
            Encode.string

        indexed decode =
            Decode.list Decode.value
                |> Decode.andThen
                    (\items ->
                        List.foldr (Decode.map2 (::)) (Decode.succeed [])
                            (List.indexedMap
                                (\index item ->
                                    case Decode.decodeValue (decode index) item of
                                        Ok decoded ->
                                            Decode.succeed decoded

                                        Err error ->
                                            Decode.fail (Decode.errorToString error)
                                )
                                items
                            )
                    )

        tagged =
            Decode.oneOf [ Decode.string, Decode.index 0 Decode.string ]

        markOf =
            tagged
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "Dotted" ->
                                Decode.succeed Dotted

                            "Counted" ->
                                Decode.map Counted (Decode.index 1 Decode.int)

                            _ ->
                                Decode.succeed Unmarked
                    )

        showsOf index =
            tagged
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "Drawn" ->
                                Decode.map Drawn (Decode.index 1 (Widget.fromWire wiring [ key "views", int index, key "shows", int 1 ]))

                            "WidgetNamed" ->
                                Decode.map Named (Decode.index 1 Decode.string)

                            "Opens" ->
                                Decode.map Opening (Decode.index 1 Widget.refOf)

                            _ ->
                                Decode.index 1 Decode.string
                                    |> Decode.map
                                        (\system ->
                                            case system of
                                                "Board" ->
                                                    BoardView

                                                "Threads" ->
                                                    ThreadsView

                                                _ ->
                                                    Evidence
                                        )
                    )

        viewOf index =
            Decode.map5 View
                (Decode.field "id" Decode.string)
                (Decode.field "title" Decode.string)
                (Decode.field "icon" Widget.iconOf)
                (Decode.field "mark" markOf)
                (Decode.field "shows" (showsOf index))

        dockOf =
            Decode.map3 Dock
                (Decode.field "grid" (Decode.oneOf [ Decode.index 1 gridDecoder |> Decode.map Just, Decode.succeed Nothing ]))
                (Decode.field "size" Decode.int)
                (Decode.field "shown" (Decode.map (\shown -> if shown == "Hidden" then Hidden else Shown) Decode.string))

        frameOf =
            Decode.map6 Frame
                (Decode.field "rail" (Decode.list Decode.string))
                (Decode.field "foot" (Decode.list Decode.string))
                (Decode.field "left" dockOf)
                (Decode.field "right" dockOf)
                (Decode.field "bottom" dockOf)
                (Decode.field "center" (Decode.index 1 (Decode.list Widget.refOf)))

        itemOf index =
            Decode.map4 Item
                (Decode.field "id" Decode.string)
                (Decode.field "side" (Decode.map (\side -> if side == "Trailing" then Trailing else Leading) Decode.string))
                (Decode.field "rank" Decode.int)
                (Decode.field "shows"
                    (tagged
                        |> Decode.andThen
                            (\tag ->
                                case tag of
                                    "Fact" ->
                                        Decode.index 1
                                            (Decode.map4 (\icon text tip run -> Fact { icon = icon, text = text, tip = tip, run = run })
                                                (Decode.field "icon" (Decode.oneOf [ Decode.index 1 Widget.iconOf |> Decode.map Just, Decode.succeed Nothing ]))
                                                (Decode.field "text" Decode.string)
                                                (Decode.field "tip" Decode.string)
                                                (Decode.field "run" (Decode.oneOf [ Decode.index 1 (Widget.actionOf wiring [ key "status", int index, key "shows", int 1, key "run", int 1 ]), Decode.succeed Nothing ]))
                                            )

                                    _ ->
                                        Decode.index 1 Decode.string
                                            |> Decode.map
                                                (\name ->
                                                    Indicator
                                                        (case name of
                                                            "CursorPosition" ->
                                                                CursorPosition

                                                            "FileEncoding" ->
                                                                FileEncoding

                                                            "FileLanguage" ->
                                                                FileLanguage

                                                            "OpenProblems" ->
                                                                OpenProblems

                                                            "CoreConnection" ->
                                                                CoreConnection

                                                            _ ->
                                                                NoticeBell
                                                        )
                                                )
                            )
                    )
                )

        headOf index =
            tagged
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "Menu" ->
                                Decode.index 1
                                    (Decode.map4 (\menu icon text items -> Menu { id = menu, icon = icon, text = text, items = items })
                                        (Decode.field "id" Decode.string)
                                        (Decode.field "icon" Widget.iconOf)
                                        (Decode.field "text" Decode.string)
                                        (Decode.field "items"
                                            (indexed
                                                (\item ->
                                                    Decode.map2 Tuple.pair
                                                        (Decode.index 0 Decode.string)
                                                        (Decode.index 1 (Widget.actionOf wiring [ key "header", int index, int 1, key "items", int item, int 1 ]))
                                                )
                                            )
                                        )
                                    )

                            "CommandCentre" ->
                                Decode.succeed CommandCentre

                            "LayoutMenu" ->
                                Decode.succeed LayoutMenu

                            "ReviewQueue" ->
                                Decode.succeed ReviewQueue

                            "NoticePanel" ->
                                Decode.succeed NoticePanel

                            _ ->
                                Decode.succeed People
                    )
    in
    Decode.map4 Desktop
        (Decode.field "views" (indexed viewOf))
        (Decode.field "layouts" (Decode.list (Decode.map2 Layout (Decode.field "name" Decode.string) (Decode.field "frame" frameOf))))
        (Decode.field "status" (indexed itemOf))
        (Decode.field "header" (indexed headOf))


gridDecoder : Decode.Decoder Grid
gridDecoder =
    Decode.index 0 Decode.string
        |> Decode.andThen
            (\tag ->
                let
                    part =
                        Decode.map2 Tuple.pair (Decode.index 0 Decode.int) (Decode.index 1 (Decode.lazy (\_ -> gridDecoder)))
                in
                case tag of
                    "Split" ->
                        Decode.map4 (\axis first second rest -> Split axis (first :: second :: rest))
                            (Decode.index 1 (Decode.map (\name -> if name == "Down" then Widget.Down else Widget.Across) Decode.string))
                            (Decode.index 2 part)
                            (Decode.index 3 part)
                            (Decode.index 4 (Decode.list part))

                    _ ->
                        Decode.map3 Stack (Decode.index 1 (Decode.list Decode.string)) (Decode.index 2 Decode.string) (Decode.index 3 (Decode.list Decode.string))
            )


current : String -> Desktop msg -> Maybe Layout
current name desktop =
    case List.filter (\layout -> layout.name == name) desktop.layouts of
        found :: _ ->
            Just found

        [] ->
            List.head desktop.layouts


{-| Where a view stands in a layout: the dock that holds it, the key its stack keeps the person's pick under, and the view the stack shows by default.
-}
type alias Place =
    { dock : String, stack : String, default : String }


placeOf : String -> Layout -> Maybe Place
placeOf viewId layout =
    let
        found dockName path grid =
            case grid of
                Stack before shown after ->
                    if List.member viewId (before ++ shown :: after) then
                        Just { dock = dockName, stack = dockName ++ path, default = shown }

                    else
                        Nothing

                Split _ parts ->
                    List.head (List.filterMap identity (List.indexedMap (\index ( _, inner ) -> found dockName (path ++ "/" ++ String.fromInt index) inner) parts))
    in
    List.head
        (List.filterMap
            (\( name, dock ) -> Maybe.andThen (found name "") dock.grid)
            [ ( "left", layout.frame.left ), ( "right", layout.frame.right ), ( "bottom", layout.frame.bottom ) ]
        )


opening : String -> Desktop msg -> Maybe Widget.Ref
opening viewId desktop =
    List.head
        (List.filterMap
            (\found ->
                case found.shows of
                    Opening ref ->
                        Just ref

                    _ ->
                        Nothing
            )
            (List.filter (\found -> found.id == viewId) desktop.views)
        )


showing : String -> Layout -> List Change
showing viewId layout =
    Maybe.withDefault [] (Maybe.map (\place -> [ Picked place.stack viewId, Toggled place.dock Shown ]) (placeOf viewId layout))


hiding : String -> Layout -> List Change
hiding viewId layout =
    Maybe.withDefault [] (Maybe.map (\place -> [ Toggled place.dock Hidden ]) (placeOf viewId layout))


toggling : String -> Layout -> Arrangement -> List Change
toggling key layout arrangement =
    let
        visibilityOf dockName =
            Maybe.withDefault
                (case dockName of
                    "left" ->
                        layout.frame.left.shown

                    "right" ->
                        layout.frame.right.shown

                    _ ->
                        layout.frame.bottom.shown
                )
                (Arrange.visibility layout.name dockName arrangement)

        flipped dockName =
            case visibilityOf dockName of
                Shown ->
                    [ Toggled dockName Hidden ]

                Hidden ->
                    [ Toggled dockName Shown ]
    in
    if List.member key [ "left", "right", "bottom" ] then
        flipped key

    else
        Maybe.withDefault []
            (Maybe.map
                (\place ->
                    case ( visibilityOf place.dock, Maybe.withDefault place.default (Arrange.picked layout.name place.stack arrangement) == key ) of
                        ( Shown, True ) ->
                            [ Toggled place.dock Hidden ]

                        _ ->
                            showing key layout
                )
                (placeOf key layout)
            )


view : Handlers msg -> Parts msg -> Arrangement -> Layout -> Desktop msg -> Html msg
view handlers parts arrangement layout desktop =
    let
        frame =
            layout.frame

        viewOf viewId =
            List.head (List.filter (\found -> found.id == viewId) desktop.views)

        shownOf name dock =
            Maybe.withDefault dock.shown (Arrange.visibility layout.name name arrangement)

        pickOf host members fallback =
            case Arrange.picked layout.name host arrangement of
                Just found ->
                    if List.member found members then
                        found

                    else
                        fallback

                Nothing ->
                    fallback

        leftShown =
            case Maybe.map (\grid -> ( grid, shownOf "left" frame.left )) frame.left.grid of
                Just ( Stack before shown after, Shown ) ->
                    Just (pickOf "left" (before ++ shown :: after) shown)

                _ ->
                    Nothing

        lifted widget =
            case Widget.peek widget of
                Widget.Screen screen ->
                    lifted screen.body

                Widget.Stack Widget.Column ((Widget.PaneBar actions) :: rest) ->
                    ( actions, Widget.Stack Widget.Column rest )

                Widget.Stack Widget.Column ((Widget.PageHeader header) :: rest) ->
                    ( List.map
                        (\action ->
                            case Widget.peek action of
                                Widget.Button button ->
                                    Widget.ActButton { label = button.label, run = Just button.onPress }

                                other ->
                                    other
                        )
                        header.actions
                    , Widget.Stack Widget.Column
                        (if String.isEmpty header.subtitle then
                            rest

                         else
                            Widget.Text Widget.Muted header.subtitle :: rest
                        )
                    )

                Widget.Stack Widget.Column ((Widget.Label _) :: rest) ->
                    ( [], Widget.Stack Widget.Column rest )

                other ->
                    ( [], other )

        content found =
            case found.shows of
                Drawn widget ->
                    lifted widget

                Named name ->
                    Maybe.withDefault ( [], Widget.Notification { kind = Widget.Info, title = "No widget named " ++ name, subtitle = "Put widgets/" ++ name ++ ".elm in the project, or change the pack." } )
                        (Maybe.map lifted (parts.widget name))

                Evidence ->
                    ( [], Widget.Native parts.evidence )

                BoardView ->
                    ( [], Widget.Native parts.board )

                ThreadsView ->
                    ( [], Widget.Native parts.threads )

                Opening _ ->
                    ( [], Widget.Native (Html.text "") )

        sizes text =
            List.filterMap
                (\pair ->
                    case String.split "=" pair of
                        [ pane, size ] ->
                            Maybe.map (\pixels -> ( pane, pixels )) (String.toInt size)

                        _ ->
                            Nothing
                )
                (String.split "," text)

        splitter splitKey axis panes =
            Html.Keyed.node "x-split"
                [ class ("wb-split wb-split-" ++ splitKey)
                , property "layout"
                    (Encode.object
                        [ ( "key", Encode.string splitKey )
                        , ( "axis"
                          , Encode.string
                                (case axis of
                                    Widget.Across ->
                                        "across"

                                    Widget.Down ->
                                        "down"
                                )
                          )
                        , ( "panes"
                          , Encode.list
                                (\pane ->
                                    Encode.object
                                        [ ( "key", Encode.string pane.key )
                                        , ( "least", Encode.int pane.least )
                                        , ( "most", Maybe.withDefault Encode.null (Maybe.map Encode.int pane.most) )
                                        , pane.extent
                                        , ( "fold"
                                          , Encode.string
                                                (case pane.shown of
                                                    Shown ->
                                                        "open"

                                                    Hidden ->
                                                        "shut"
                                                )
                                          )
                                        ]
                                )
                                panes
                          )
                        , ( "kept", Arrange.kept layout.name splitKey arrangement )
                        ]
                    )
                , Html.Events.on "split-resized" (Decode.map (\text -> handlers.arrange (Resized splitKey (sizes text))) (Decode.at [ "detail", "sizes" ] Decode.string))
                ]
                (List.map (\pane -> ( pane.key, Html.div [ class "wb-pane", attribute "slot" ("pane-" ++ pane.key), attribute "data-pane" pane.key ] [ pane.body ] )) panes)

        bar title actions extra =
            Html.div [ class "wb-pane-header" ]
                [ Html.h2 [ class "cds--type-heading-compact-01 wb-pane-title" ] [ Html.text title ]
                , Html.div [ class "wb-pane-actions" ] (List.map Widget.view actions ++ extra)
                ]

        closer dockName label =
            Html.node "cds-icon-button"
                [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom-right", class "wb-dock-close", Html.Events.onClick (handlers.arrange (Toggled dockName Hidden)) ]
                [ Widget.icon "close" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text label ] ]

        stacked dockName tabbed members chosen =
            let
                found =
                    List.filterMap viewOf members

                bodies =
                    Html.Keyed.node "div"
                        [ class "wb-views" ]
                        (List.map
                            (\each ->
                                ( each.id
                                , Html.div [ class "wb-view", attribute "data-view" each.id ]
                                    (case each.shows of
                                        Named name ->
                                            [ Widget.surface name, Widget.view (Tuple.second (content each)) ]

                                        _ ->
                                            [ Widget.view (Tuple.second (content each)) ]
                                    )
                                )
                            )
                            (List.filter (\each -> each.id == chosen) found)
                        )

                actions =
                    Maybe.withDefault [] (Maybe.map (\each -> Tuple.first (content each)) (viewOf chosen))
            in
            case tabbed of
                Tabbed ->
                    Html.div [ class "wb-stack wb-stack-tabbed" ]
                        [ Html.div [ class "wb-tab-strip" ]
                            [ Html.node "cds-tabs"
                                [ attribute "value" chosen
                                , class "wb-tabs"
                                , Html.Events.on "cds-tabs-selected" (Decode.map (\item -> handlers.arrange (Picked dockName item)) (Decode.at [ "detail", "item", "value" ] Decode.string))
                                ]
                                (List.map
                                    (\each ->
                                        Html.node "cds-tab"
                                            [ attribute "value" each.id, attribute "data-view" each.id ]
                                            (Html.text each.title
                                                :: (case each.mark of
                                                        Counted count ->
                                                            [ Html.span [ class "cds--tag cds--tag--sm cds--tag--gray wb-tab-count" ] [ Html.span [ class "cds--tag__label" ] [ Html.text (String.fromInt count) ] ] ]

                                                        _ ->
                                                            []
                                                   )
                                            )
                                    )
                                    found
                                )
                            , Html.div [ class "wb-pane-actions" ] (List.map Widget.view actions ++ [ closer dockName "Close the panel" ])
                            ]
                        , bodies
                        ]

                Titled ->
                    Html.div [ class "wb-stack" ]
                        [ bar (Maybe.withDefault "" (Maybe.map .title (viewOf chosen))) actions
                            (if dockName == "right" then
                                [ closer dockName "Hide the pane" ]

                             else
                                []
                            )
                        , bodies
                        ]

        gridView dockName tabbed path grid =
            case grid of
                Stack before shown after ->
                    stacked dockName tabbed (before ++ shown :: after) (pickOf (dockName ++ path) (before ++ shown :: after) shown)

                Split axis parts ->
                    splitter (dockName ++ path)
                        axis
                        (List.indexedMap
                            (\index ( weight, inner ) ->
                                { key = String.fromInt index
                                , least = 96
                                , most = Nothing
                                , extent = ( "share", Encode.int (max 1 weight) )
                                , shown = Shown
                                , body = gridView dockName Titled (path ++ "/" ++ String.fromInt index) inner
                                }
                            )
                            parts
                        )

        dockBody dockName tabbed dock =
            Maybe.withDefault (Html.text "") (Maybe.map (gridView dockName tabbed "") dock.grid)

        mark each =
            case each.mark of
                Unmarked ->
                    []

                Dotted ->
                    [ Html.span [ class "wb-rail-dot", attribute "aria-hidden" "true" ] [] ]

                Counted count ->
                    [ Html.span [ class "wb-rail-count cds--type-label-01" ] [ Html.text (String.fromInt count) ] ]

        railItem viewId =
            Maybe.withDefault (Html.text "")
                (Maybe.map
                    (\each ->
                        let
                            pick =
                                if leftShown == Just each.id then
                                    Widget.Picked

                                else
                                    Widget.Unpicked
                        in
                        Html.div
                            [ class
                                (case pick of
                                    Widget.Picked ->
                                        "wb-rail-slot wb-rail-current"

                                    Widget.Unpicked ->
                                        "wb-rail-slot"
                                )
                            ]
                            (Html.node "cds-icon-button"
                                ([ attribute "kind" "ghost"
                                 , attribute "size" "lg"
                                 , attribute "align" "right"
                                 , class "wb-rail-item"
                                 , attribute "data-view" each.id
                                 , Html.Events.onClick
                                    (case ( pick, each.shows ) of
                                        ( _, Opening ref ) ->
                                            handlers.act (OpenRef ref)

                                        ( Widget.Picked, _ ) ->
                                            handlers.arrange (Toggled "left" Hidden)

                                        ( Widget.Unpicked, _ ) ->
                                            handlers.act (ShowView each.id)
                                    )
                                 ]
                                    ++ (case pick of
                                            Widget.Picked ->
                                                [ attribute "is-selected" "" ]

                                            Widget.Unpicked ->
                                                []
                                       )
                                )
                                [ Widget.icon (Widget.iconName each.icon) [ attribute "slot" "icon" ]
                                , Html.span [ attribute "slot" "tooltip-content" ] [ Html.text each.title ]
                                ]
                                :: mark each
                            )
                    )
                    (viewOf viewId)
                )

        header =
            Html.node "cds-header"
                [ attribute "aria-label" "TeaIDE", class "wb-header" ]
                (Html.node "cds-header-name" [ attribute "prefix" "", attribute "href" "#" ] [ Html.text "TeaIDE" ]
                    :: List.map
                        (\head ->
                            case head of
                                Menu menu ->
                                    Html.node "cds-header-nav"
                                        [ attribute "menu-bar-label" menu.text, class "wb-header-menu" ]
                                        [ Html.node "cds-header-menu"
                                            [ attribute "menu-label" menu.text, attribute "trigger-content" menu.text, attribute "data-menu" menu.id ]
                                            (List.map
                                                (\( label, run ) ->
                                                    Html.node "cds-header-menu-item"
                                                        (attribute "href" "#" :: Maybe.withDefault [] (Maybe.map (\message -> [ Html.Events.preventDefaultOn "click" (Decode.succeed ( message, True )) ]) run))
                                                        [ Html.text label ]
                                                )
                                                menu.items
                                            )
                                        ]

                                CommandCentre ->
                                    Html.div [ class "wb-command-centre" ]
                                        [ Html.button [ class "wb-command-centre-field", id "command-centre", attribute "type" "button", Html.Events.onClick handlers.palette ]
                                            [ Widget.icon "search" [ class "wb-command-centre-icon" ]
                                            , Html.span [ class "cds--type-body-compact-01" ] [ Html.text "Search files, symbols and commands" ]
                                            , Html.span [ class "wb-keys" ] [ Html.kbd [ class "wb-key cds--type-label-01" ] [ Html.text "⌘" ], Html.kbd [ class "wb-key cds--type-label-01" ] [ Html.text "P" ] ]
                                            ]
                                        ]

                                LayoutMenu ->
                                    Html.node "cds-header-nav"
                                        [ attribute "menu-bar-label" "Layouts", class "wb-header-menu" ]
                                        [ Html.node "cds-header-menu"
                                            [ attribute "menu-label" ("Layout: " ++ layout.name), attribute "trigger-content" ("Layout: " ++ layout.name), id "layout-menu" ]
                                            (List.map
                                                (\each ->
                                                    Html.node "cds-header-menu-item"
                                                        [ attribute "href" "#", attribute "data-layout" each.name, Html.Events.preventDefaultOn "click" (Decode.succeed ( handlers.act (SwitchLayout each.name), True )) ]
                                                        [ Html.text each.name ]
                                                )
                                                desktop.layouts
                                            )
                                        ]

                                ReviewQueue ->
                                    Html.node "cds-header-global-action"
                                        [ attribute "aria-label" ("Waiting for you: " ++ String.fromInt parts.waiting), attribute "tooltip-text" ("Waiting for you: " ++ String.fromInt parts.waiting), attribute "tooltip-alignment" "right", id "queue-action", class "wb-header-action", Html.Events.onClick handlers.queue ]
                                        (Widget.glyph "task/20"
                                            :: (if parts.waiting == 0 then
                                                    []

                                                else
                                                    [ Html.node "cds-badge-indicator" [ attribute "count" (String.fromInt parts.waiting) ] [] ]
                                               )
                                        )

                                NoticePanel ->
                                    Html.node "cds-header-global-action"
                                        [ attribute "aria-label" ("Notifications: " ++ String.fromInt parts.unread ++ " unread")
                                        , attribute "tooltip-text" "Notifications"
                                        , attribute "tooltip-alignment" "right"
                                        , id "notifications-action"
                                        , class "wb-header-action"
                                        , Html.Events.onClick handlers.notices
                                        , property "active"
                                            (Encode.bool
                                                (case parts.notices of
                                                    Shown ->
                                                        True

                                                    Hidden ->
                                                        False
                                                )
                                            )
                                        ]
                                        [ Widget.glyph "notification/20" ]

                                People ->
                                    Html.div [ class "wb-people" ] [ parts.people ]
                        )
                        desktop.header
                )

        statusItem item =
            case item.shows of
                Fact fact ->
                    let
                        inner =
                            Maybe.withDefault [] (Maybe.map (\shape -> [ Widget.icon (Widget.iconName shape) (class "wb-status-icon" :: iconTone shape) ]) fact.icon)
                                ++ [ Html.span [] [ Html.text fact.text ] ]
                    in
                    case fact.run of
                        Just message ->
                            Html.button [ class "wb-status-item", attribute "type" "button", attribute "title" fact.tip, attribute "data-status" item.id, Html.Events.onClick message ] inner

                        Nothing ->
                            Html.span [ class "wb-status-item", attribute "title" fact.tip, attribute "data-status" item.id ] inner

                Indicator indicator ->
                    case indicator of
                        CursorPosition ->
                            Maybe.withDefault (Html.text "") (Maybe.map (\line -> Html.span [ class "wb-status-item", attribute "data-status" item.id ] [ Html.text ("Ln " ++ String.fromInt line) ]) parts.cursor)

                        FileEncoding ->
                            Maybe.withDefault (Html.text "") (Maybe.map (\_ -> Html.span [ class "wb-status-item", attribute "title" "TeaIDE opens and writes UTF-8 only", attribute "data-status" item.id ] [ Html.text "UTF-8" ]) parts.language)

                        FileLanguage ->
                            Maybe.withDefault (Html.text "") (Maybe.map (\language -> Html.span [ class "wb-status-item", attribute "data-status" item.id ] [ Html.text language ]) parts.language)

                        OpenProblems ->
                            Html.button
                                [ class "wb-status-item", attribute "type" "button", attribute "title" "Problems in open files", attribute "data-status" item.id, Html.Events.onClick (handlers.act (ShowView "problems")) ]
                                [ Widget.icon "error--filled" [ class "wb-status-icon tone-danger" ]
                                , Html.span [] [ Html.text (String.fromInt parts.problems.errors) ]
                                , Widget.icon "warning--alt--filled" [ class "wb-status-icon tone-caution" ]
                                , Html.span [] [ Html.text (String.fromInt parts.problems.warnings) ]
                                ]

                        CoreConnection ->
                            case parts.connected of
                                Linked ->
                                    Html.span [ class "wb-status-item", attribute "title" "Connected to the core", attribute "data-status" item.id ] [ Widget.icon "connect" [ class "wb-status-icon tone-good" ], Html.span [] [ Html.text "Core" ] ]

                                Unlinked ->
                                    Html.span [ class "wb-status-item", attribute "title" "Connection to the core lost", attribute "data-status" item.id ] [ Widget.icon "warning--alt--filled" [ class "wb-status-icon tone-caution" ], Html.span [] [ Html.text "Core lost" ] ]

                        NoticeBell ->
                            Html.Keyed.node "span"
                                [ class "wb-status-said" ]
                                (Maybe.withDefault []
                                    (Maybe.map
                                        (\said ->
                                            let
                                                ( number, glyph, text ) =
                                                    case said of
                                                        Told told words ->
                                                            ( told, [], words )

                                                        Warned told words ->
                                                            ( told, [ Widget.icon "warning--alt--filled" [ class "wb-status-icon tone-caution" ] ], words )
                                            in
                                            [ ( String.fromInt number
                                              , Html.span [ class "wb-status-item wb-status-message", attribute "role" "status", attribute "title" text, Html.Events.on "animationend" (Decode.succeed (handlers.quieted number)) ]
                                                    (glyph ++ [ Html.span [] [ Html.text text ] ])
                                              )
                                            ]
                                        )
                                        parts.said
                                    )
                                    ++ [ ( "bell"
                                         , Html.button [ class "wb-status-item", attribute "type" "button", attribute "title" ("Notifications: " ++ String.fromInt parts.unread ++ " unread"), attribute "data-status" item.id, Html.Events.onClick handlers.notices ]
                                            [ Widget.icon "notification" [ class "wb-status-icon" ] ]
                                         )
                                       ]
                                )

        iconTone shape =
            case shape of
                Widget.SuccessIcon ->
                    [ class "tone-good" ]

                Widget.FailureIcon ->
                    [ class "tone-danger" ]

                Widget.RunningIcon ->
                    [ class "tone-accent" ]

                Widget.AttentionIcon ->
                    [ class "tone-caution" ]

                _ ->
                    []

        side wanted =
            List.sortBy .rank (List.filter (\item -> item.side == wanted) desktop.status)

        dockPane dockName dock least most tabbed =
            Maybe.map
                (\_ ->
                    { key = dockName
                    , least = least
                    , most = most
                    , extent = ( "pixels", Encode.int dock.size )
                    , shown = shownOf dockName dock
                    , body = dockBody dockName tabbed dock
                    }
                )
                dock.grid
    in
    Html.div [ class "wb cds--layout--size-sm cds--layout--density-condensed", attribute "data-layout" layout.name ]
        [ header
        , Html.div [ class "wb-body" ]
            [ Html.nav [ class "wb-rail", attribute "aria-label" "Views" ]
                [ Html.div [ class "wb-rail-top" ] (List.map railItem frame.rail)
                , Html.div [ class "wb-rail-foot" ] (List.map railItem frame.foot)
                ]
            , splitter "frame"
                Widget.Across
                (List.filterMap identity
                    [ dockPane "left" frame.left 160 (Just 640) Titled
                    , Just
                        { key = "center"
                        , least = 320
                        , most = Nothing
                        , extent = ( "share", Encode.int 1 )
                        , shown = Shown
                        , body =
                            splitter "center"
                                Widget.Down
                                (List.filterMap identity
                                    [ Just { key = "editors", least = 120, most = Nothing, extent = ( "share", Encode.int 1 ), shown = Shown, body = parts.editors }
                                    , dockPane "bottom" frame.bottom 80 Nothing Tabbed
                                    ]
                                )
                        }
                    , dockPane "right" frame.right 240 (Just 720) Titled
                    ]
                )
            ]
        , Html.footer [ class "wb-status", attribute "aria-label" "Status" ]
            [ Html.div [ class "wb-status-side" ] (List.map statusItem (side Leading))
            , Html.div [ class "wb-status-side wb-status-trailing" ] (List.map statusItem (side Trailing))
            ]
        ]


{-| Whether a stack draws its views as tabs, or titles the one the rail picked.
-}
type Tabbing
    = Tabbed
    | Titled
