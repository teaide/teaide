module Chrome exposing (Binding, Chord, Command, Desktop, Handlers, Indicator(..), Layout, Link(..), Modifier(..), Parts, Said(..), Scene, Shows(..), View, chordText, decoder, floating, hiding, moving, offered, opening, placedViews, pressed, saved, scene, showing, toggling, view, visible, zooming)

{-| The compositor's chrome for a workspace pack: it reads the pack's desktop (views, named layouts, status items, header) and draws it with the person's arrangement on top: the header, the activity rail, the three docks around the editor area, views floating over them, and the status bar. Every resize, switch, toggle, move, float and zoom happens here at once and is committed once per gesture; the pack only says what exists and where it starts. Views and editors are surfaces: their bodies live in one flat layer positioned over empty slots (`x-layer`, `x-slot`, docs/os.md §4.5), so moving them never recreates them.

The desktop is the workspace program's: the starter and every layer over it already applied in the core, its palette commands and key bindings offered in the layout they name (`offered`, `pressed`), its rules fired by the shell once per trigger (`Rules`). A view moves to the end of a stack, or of a dock's first stack (a new one when the dock is empty), and shows there with its dock (`moving`). `saved` writes the scene as the frame a pack ships (`Desktop.Frame` on the wire): each stack showing what the person picked, splits weighted by the sizes the person left, docks at their sizes; a frame has no floating views, so a floating view goes back to where it stood before it floated.
-}

import Arrange exposing (Arrangement, Change(..), Visibility(..))
import Placement
import Rules
import Protocol exposing (FramePane(..))
import Dict
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Json.Decode as Decode
import Json.Encode as Encode
import Widget exposing (Act(..), Icon, Widget)


type alias Desktop msg =
    { views : List (View msg)
    , layouts : List Layout
    , status : List (Item msg)
    , header : List (Head msg)
    , commands : List (Command msg)
    , keys : List (Binding msg)
    , rules : List ( Rules.Trigger, msg )
    }


{-| A palette command of the desktop, with the chord of the binding that runs the same action, if any.
-}
type alias Command msg =
    { id : String, title : String, run : msg, keys : String, when : When }


type alias Binding msg =
    { chord : Chord, run : msg, when : When }


type alias Chord =
    { key : String, modifiers : List Modifier }


type Modifier
    = Mod
    | Shift
    | Alt


{-| When a command or a binding is offered.
-}
type When
    = Always
    | InLayout String
    | Unless When
    | AllOf (List When)
    | AnyOf (List When)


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
    | OutlineView
    | ProblemsView
    | Opening Widget.Ref


type alias Layout =
    { name : String, frame : Frame }


type alias Frame =
    { rail : List String, foot : List String, left : Dock, right : Dock, bottom : Dock, center : List Widget.Ref }


type alias Dock =
    { grid : Maybe Placement.Grid, size : Int, shown : Visibility }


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


{-| What the chrome asks of the shell when the person acts on it; a gesture's changes arrive together and are committed once, and `quieted` drops a status message once it has faded.
-}
type alias Handlers msg =
    { act : Act -> msg
    , arrange : List Change -> msg
    , save : msg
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
    , surfaces : List ( String, Html msg )
    , evidence : Html msg
    , board : Html msg
    , threads : Html msg
    , toasts : Html msg
    , outline : Html msg
    , diagnostics : Html msg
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

                                                "Outline" ->
                                                    OutlineView

                                                "Problems" ->
                                                    ProblemsView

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

        whenOf =
            tagged
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "InLayout" ->
                                Decode.map InLayout (Decode.index 1 Decode.string)

                            "Unless" ->
                                Decode.map Unless (Decode.index 1 (Decode.lazy (\_ -> whenOf)))

                            "AllOf" ->
                                Decode.map AllOf (Decode.index 1 (Decode.list (Decode.lazy (\_ -> whenOf))))

                            "AnyOf" ->
                                Decode.map AnyOf (Decode.index 1 (Decode.list (Decode.lazy (\_ -> whenOf))))

                            _ ->
                                Decode.succeed Always
                    )

        chordOf =
            Decode.map2 Chord
                (Decode.field "key" (Decode.map String.toLower Decode.string))
                (Decode.field "modifiers"
                    (Decode.map (\given -> List.filter (\modifier -> List.member modifier given) [ Mod, Shift, Alt ])
                        (Decode.list
                            (Decode.string
                                |> Decode.andThen
                                    (\name ->
                                        case name of
                                            "Mod" ->
                                                Decode.succeed Mod

                                            "Shift" ->
                                                Decode.succeed Shift

                                            "Alt" ->
                                                Decode.succeed Alt

                                            _ ->
                                                Decode.fail name
                                    )
                            )
                        )
                    )
                )

        optional field decode =
            Decode.oneOf [ Decode.field field decode, Decode.succeed [] ]

        bindingOf index =
            Decode.map3 (\chord run when -> Maybe.map (\running -> { chord = chord, run = running, when = when }) run)
                (Decode.field "chord" chordOf)
                (Decode.field "run" (Widget.actionOf wiring [ key "keys", int index, key "run" ]))
                (Decode.field "when" whenOf)

        named =
            Decode.oneOf
                [ Decode.map2 (\tag argument -> tag ++ " " ++ argument) (Decode.index 0 Decode.string) (Decode.index 1 Decode.string)
                , Decode.map2 (\tag argument -> tag ++ " " ++ argument) (Decode.index 0 Decode.string) (Decode.index 1 (Decode.oneOf [ Decode.index 0 Decode.string, Decode.string ]))
                , Decode.succeed ""
                ]

        bound =
            optional "keys" (Decode.list (Decode.map2 Tuple.pair (Decode.field "run" named) (Decode.field "chord" chordOf)))

        commandOf chords index =
            Decode.map4
                (\id title ( raw, run ) when ->
                    Maybe.map
                        (\running ->
                            { id = id
                            , title = title
                            , run = running
                            , keys =
                                Maybe.withDefault ""
                                    (List.head (List.filterMap (\( action, chord ) -> if action == raw && action /= "" then Just (chordText chord) else Nothing) chords))
                            , when = when
                            }
                        )
                        run
                )
                (Decode.field "id" Decode.string)
                (Decode.field "title" Decode.string)
                (Decode.field "run" (Decode.map2 Tuple.pair named (Widget.actionOf wiring [ key "commands", int index, key "run" ])))
                (Decode.field "when" whenOf)

        ruleOf index =
            Decode.map2 (\on run -> Maybe.map (\running -> ( on, running )) run)
                (Decode.field "on"
                    (tagged
                        |> Decode.andThen
                            (\tag ->
                                case tag of
                                    "Entered" ->
                                        Decode.map Rules.Entered (Decode.index 1 Decode.string)

                                    _ ->
                                        Decode.succeed Rules.Started
                            )
                    )
                )
                (Decode.field "run" (Widget.actionOf wiring [ key "rules", int index, key "run" ]))
    in
    Decode.map7 Desktop
        (Decode.field "views" (indexed viewOf))
        (Decode.field "layouts" (Decode.list (Decode.map2 Layout (Decode.field "name" Decode.string) (Decode.field "frame" frameOf))))
        (Decode.field "status" (indexed itemOf))
        (Decode.field "header" (indexed headOf))
        (bound |> Decode.andThen (\chords -> optional "commands" (Decode.map (List.filterMap identity) (indexed (commandOf chords)))))
        (optional "keys" (Decode.map (List.filterMap identity) (indexed bindingOf)))
        (optional "rules" (Decode.map (List.filterMap identity) (indexed ruleOf)))


chordText : Chord -> String
chordText chord =
    String.concat
        (List.map
            (\modifier ->
                case modifier of
                    Mod ->
                        "⌘"

                    Shift ->
                        "⇧"

                    Alt ->
                        "⌥"
            )
            chord.modifiers
        )
        ++ (case chord.key of
                " " ->
                    "Space"

                "`" ->
                    "`"

                other ->
                    String.toUpper other
           )


offered : String -> Desktop msg -> { commands : List (Command msg), keys : List (Binding msg) }
offered layout desktop =
    let
        holds when =
            case when of
                Always ->
                    True

                InLayout name ->
                    name == layout

                Unless inner ->
                    not (holds inner)

                AllOf all ->
                    List.all holds all

                AnyOf any ->
                    List.any holds any
    in
    { commands = List.filter (\command -> holds command.when) desktop.commands
    , keys = List.filter (\binding -> holds binding.when) desktop.keys
    }


pressed : Chord -> String -> Desktop msg -> Maybe msg
pressed chord layout desktop =
    List.head (List.filterMap (\binding -> if binding.chord == chord then Just binding.run else Nothing) (offered layout desktop).keys)


gridDecoder : Decode.Decoder Placement.Grid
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
                        Decode.map4 (\axis first second rest -> Placement.Split axis (first :: second :: rest))
                            (Decode.index 1 (Decode.map (\name -> if name == "Down" then Placement.Down else Placement.Across) Decode.string))
                            (Decode.index 2 part)
                            (Decode.index 3 part)
                            (Decode.index 4 (Decode.list part))

                    _ ->
                        Decode.map3 Placement.Stack (Decode.index 1 (Decode.list Decode.string)) (Decode.index 2 Decode.string) (Decode.index 3 (Decode.list Decode.string))
            )


{-| A named layout of the desktop with the person's arrangement on top: where every view stands now.
-}
type alias Scene =
    { layout : Layout, declared : List ( String, String ), placed : Placement.Placed }


scene : String -> Arrangement -> Desktop msg -> Maybe Scene
scene name arrangement desktop =
    Maybe.map
        (\layout ->
            { layout = layout
            , declared = List.map (\each -> ( each.id, each.title )) desktop.views
            , placed =
                Placement.effective (List.map .id desktop.views)
                    (Arrange.placements layout.name arrangement)
                    { left = layout.frame.left.grid, right = layout.frame.right.grid, bottom = layout.frame.bottom.grid }
            }
        )
        (case List.filter (\layout -> layout.name == name) desktop.layouts of
            found :: _ ->
                Just found

            [] ->
                List.head desktop.layouts
        )


docksOf : Placement.Placed -> List ( String, Maybe Placement.Tree )
docksOf placed =
    [ ( "left", placed.left ), ( "right", placed.right ), ( "bottom", placed.bottom ) ]


{-| Where a view stands in a scene: the dock that holds it, its stack's key, and the view the stack shows by default.
-}
type alias Place =
    { dock : String, stack : String, default : String }


placeOf : String -> Scene -> Maybe Place
placeOf viewId current =
    let
        found dockName tree =
            case tree of
                Placement.Stacked stack ->
                    if List.member viewId (stack.before ++ stack.shown :: stack.after) then
                        Just { dock = dockName, stack = stack.key, default = stack.shown }

                    else
                        Nothing

                Placement.Parted split ->
                    List.head (List.filterMap (\( _, part ) -> found dockName part) split.parts)
    in
    List.head (List.filterMap (\( name, tree ) -> Maybe.andThen (found name) tree) (docksOf current.placed))


placedViews : Scene -> List { id : String, title : String, dock : String }
placedViews current =
    List.filterMap
        (\( id, title ) -> Maybe.map (\place -> { id = id, title = title, dock = place.dock }) (placeOf id current))
        current.declared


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


showing : String -> Scene -> List Change
showing viewId current =
    Maybe.withDefault [] (Maybe.map (\place -> [ Picked place.stack viewId, Toggled place.dock Shown ]) (placeOf viewId current))


hiding : String -> Scene -> List Change
hiding viewId current =
    Maybe.withDefault [] (Maybe.map (\place -> [ Toggled place.dock Hidden ]) (placeOf viewId current))


dockVisibility : Scene -> Arrangement -> String -> Visibility
dockVisibility current arrangement dockName =
    let
        layout =
            current.layout
    in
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


visible : String -> Scene -> Arrangement -> Visibility
visible viewId current arrangement =
    Maybe.withDefault Hidden
        (Maybe.map
            (\place ->
                case ( dockVisibility current arrangement place.dock, Maybe.withDefault place.default (Arrange.picked current.layout.name place.stack arrangement) == viewId ) of
                    ( Shown, True ) ->
                        Shown

                    _ ->
                        Hidden
            )
            (placeOf viewId current)
        )


toggling : String -> Scene -> Arrangement -> List Change
toggling key current arrangement =
    let
        layout =
            current.layout

        flipped dockName =
            case dockVisibility current arrangement dockName of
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
                    case ( dockVisibility current arrangement place.dock, Maybe.withDefault place.default (Arrange.picked layout.name place.stack arrangement) == key ) of
                        ( Shown, True ) ->
                            [ Toggled place.dock Hidden ]

                        _ ->
                            showing key current
                )
                (placeOf key current)
            )


moving : String -> String -> Scene -> List Change
moving viewId target current =
    let
        dockName =
            Maybe.withDefault target (List.head (String.split "/" target))

        stack =
            if List.member target [ "left", "right", "bottom" ] then
                Maybe.withDefault target
                    (List.head (Placement.stackKeys (Maybe.andThen Tuple.second (List.head (List.filter (\( name, _ ) -> name == target) (docksOf current.placed))))))

            else
                target
    in
    [ Placed viewId (Placement.InStack stack 999), Picked stack viewId, Toggled dockName Shown ]


floating : String -> List Change
floating viewId =
    [ Placed viewId (Placement.Floating { x = 96, y = 64, width = 420, height = 360 }) ]


zooming : FramePane -> Scene -> Arrangement -> List Change
zooming pane current arrangement =
    if Arrange.maximized current.layout.name arrangement == Just pane then
        [ Restored ]

    else
        [ Maximized pane ]


saved : Scene -> Arrangement -> List Widget.Ref -> Encode.Value
saved current arrangement center =
    let
        name =
            current.layout.name

        frame =
            current.layout.frame

        placed =
            Placement.effective (List.map Tuple.first current.declared)
                (List.filter
                    (\( _, place ) ->
                        case place of
                            Placement.InStack _ _ ->
                                True

                            Placement.Floating _ ->
                                False
                    )
                    (Arrange.placements name arrangement)
                )
                { left = frame.left.grid, right = frame.right.grid, bottom = frame.bottom.grid }

        strings =
            Encode.list Encode.string

        tree found =
            let
                grid frozen =
                    case frozen of
                        Placement.Stack before front after ->
                            Encode.list identity [ Encode.string "Stack", strings before, Encode.string front, strings after ]

                        Placement.Split axis parts ->
                            let
                                part ( weight, inner ) =
                                    Encode.list identity [ Encode.int weight, grid inner ]
                            in
                            case parts of
                                first :: second :: rest ->
                                    Encode.list identity
                                        [ Encode.string "Split"
                                        , Encode.string
                                            (case axis of
                                                Placement.Across ->
                                                    "Across"

                                                Placement.Down ->
                                                    "Down"
                                            )
                                        , part first
                                        , part second
                                        , Encode.list part rest
                                        ]

                                _ ->
                                    Maybe.withDefault Encode.null (Maybe.map (\( _, only ) -> grid only) (List.head parts))
            in
            grid (Placement.frozen (\stack -> Arrange.picked name stack arrangement) (\split index -> Arrange.size name split (String.fromInt index) arrangement) found)

        dock dockName split declared placedTree =
            Encode.object
                [ ( "grid", Maybe.withDefault (Encode.string "Nothing") (Maybe.map (\found -> Encode.list identity [ Encode.string "Just", tree found ]) placedTree) )
                , ( "size", Encode.int (Maybe.withDefault declared.size (Arrange.size name split dockName arrangement)) )
                , ( "shown"
                  , Encode.string
                        (case Maybe.withDefault declared.shown (Arrange.visibility name dockName arrangement) of
                            Shown ->
                                "Shown"

                            Hidden ->
                                "Hidden"
                        )
                  )
                ]
    in
    Encode.object
        [ ( "rail", strings frame.rail )
        , ( "foot", strings frame.foot )
        , ( "left", dock "left" "frame" frame.left placed.left )
        , ( "right", dock "right" "frame" frame.right placed.right )
        , ( "bottom", dock "bottom" "center" frame.bottom placed.bottom )
        , ( "center"
          , Encode.list identity
                [ Encode.string "Documents"
                , Encode.list
                    (\ref ->
                        case ref of
                            Widget.FileRef path ->
                                Encode.list identity [ Encode.string "File", Encode.string path ]

                            Widget.LineRef path line ->
                                Encode.list identity [ Encode.string "Line", Encode.string path, Encode.int line ]

                            Widget.ReviewRef diff ->
                                Encode.list identity [ Encode.string "Review", Encode.string diff ]

                            Widget.HostedRef widget ->
                                Encode.list identity [ Encode.string "Hosted", Encode.string widget ]

                            Widget.BoardRef ->
                                Encode.string "AgentsBoard"

                            Widget.GalleryRef ->
                                Encode.string "Gallery"

                            Widget.ProjectsRef ->
                                Encode.string "Projects"
                    )
                    center
                ]
          )
        ]



view : Handlers msg -> Parts msg -> Arrangement -> Scene -> Desktop msg -> Html msg
view handlers parts arrangement current desktop =
    let
        layout =
            current.layout

        frame =
            layout.frame

        zoomed =
            Arrange.maximized layout.name arrangement

        arrange =
            handlers.arrange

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
            case shownOf "left" frame.left of
                Shown ->
                    Maybe.map (\stack -> pickOf stack.key (stack.before ++ stack.shown :: stack.after) stack.shown) (Maybe.andThen (Placement.holding frame.rail) current.placed.left)

                Hidden ->
                    Nothing

        lifted widget =
            case Widget.peek widget of
                Widget.Screen screen ->
                    lifted screen.body

                Widget.Stack Widget.Column ((Widget.PaneBar actions) :: rest) ->
                    ( actions, Widget.Stack Widget.Column rest )

                Widget.Stack Widget.Column ((Widget.PageHeader header) :: rest) ->
                    ( []
                    , Widget.Stack Widget.Column
                        ((if String.isEmpty header.subtitle then
                            []

                          else
                            [ Widget.Text Widget.Muted header.subtitle ]
                         )
                            ++ (if List.isEmpty header.actions then
                                    []

                                else
                                    [ Widget.Stack Widget.Row header.actions ]
                               )
                            ++ rest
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

                OutlineView ->
                    ( [], Widget.Native parts.outline )

                ProblemsView ->
                    ( [], Widget.Native parts.diagnostics )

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
                , Html.Events.on "split-resized" (Decode.map (\text -> arrange [ Resized splitKey (sizes text) ]) (Decode.at [ "detail", "sizes" ] Decode.string))
                ]
                (List.map (\pane -> ( pane.key, Html.div [ class "wb-pane", attribute "slot" ("pane-" ++ pane.key), attribute "data-pane" pane.key ] [ pane.body ] )) panes)

        closer dockName label =
            Html.node "cds-icon-button"
                [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom-right", class "wb-dock-close", Html.Events.onClick (arrange [ Toggled dockName Hidden ]) ]
                [ Widget.icon "close" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text label ] ]

        paneOf dockName =
            case dockName of
                "left" ->
                    LeftPane

                "right" ->
                    RightPane

                _ ->
                    BottomPane

        dockTitle dockName =
            case dockName of
                "left" ->
                    "the left dock"

                "right" ->
                    "the right dock"

                _ ->
                    "the bottom panel"

        menu dockName viewId =
            Html.node "cds-overflow-menu"
                [ attribute "enable-v12-overflowmenu" "", attribute "label" "View actions", attribute "size" "sm", attribute "align" "bottom-right", class "wb-view-menu", attribute "data-view-menu" viewId ]
                [ Widget.icon "overflow-menu--vertical" [ attribute "slot" "icon" ]
                , Html.node "cds-menu"
                    []
                    (List.map
                        (\( label, changes ) -> Html.node "cds-menu-item" [ attribute "label" label, attribute "data-action" label, Html.Events.onClick (arrange changes) ] [])
                        (List.filterMap
                            (\other ->
                                if other == dockName then
                                    Nothing

                                else
                                    Just ( "Move to " ++ dockTitle other, moving viewId other current )
                            )
                            [ "left", "right", "bottom" ]
                            ++ ( "Float", floating viewId )
                            :: ( case zoomed of
                                    Just _ ->
                                        "Restore"

                                    Nothing ->
                                        "Maximize"
                               , zooming (paneOf dockName) current arrangement
                               )
                            :: (case Arrange.placed layout.name viewId arrangement of
                                    Just _ ->
                                        [ ( "Reset location", [ Unplaced viewId ] ) ]

                                    Nothing ->
                                        []
                               )
                        )
                    )
                ]

        slot viewId =
            Html.div [ class "wb-views" ] [ Html.node "x-slot" [ attribute "surface" ("view:" ++ viewId), class "wb-slot" ] [] ]

        body each =
            case each.shows of
                Named name ->
                    [ Widget.surface name, Widget.view (Tuple.second (content each)) ]

                _ ->
                    [ Widget.view (Tuple.second (content each)) ]

        stacked dockName stackKey tabbed members chosen =
            let
                found =
                    List.filterMap viewOf members

                actions =
                    Maybe.withDefault [] (Maybe.map (\each -> Tuple.first (content each)) (viewOf chosen))

                zoom =
                    Html.Events.on "dblclick" (Decode.succeed (arrange (zooming (paneOf dockName) current arrangement)))
            in
            case tabbed of
                Tabbed ->
                    Html.div [ class "wb-stack wb-stack-tabbed", attribute "data-view-drop" stackKey ]
                        [ Html.div [ class "wb-tab-strip", zoom ]
                            [ Html.node "cds-tabs"
                                [ attribute "value" chosen
                                , class "wb-tabs"
                                , Html.Events.on "cds-tabs-selected" (Decode.map (\item -> arrange [ Picked stackKey item ]) (Decode.at [ "detail", "item", "value" ] Decode.string))
                                ]
                                (List.map
                                    (\each ->
                                        Html.node "cds-tab"
                                            [ attribute "value" each.id, attribute "data-view" each.id, attribute "draggable" "true", attribute "data-view-drag" each.id ]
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
                            , Html.div [ class "wb-pane-actions" ] (List.map Widget.view actions ++ [ menu dockName chosen, closer dockName "Close the panel" ])
                            ]
                        , slot chosen
                        ]

                Titled ->
                    Html.div [ class "wb-stack", attribute "data-view-drop" stackKey ]
                        [ Html.div [ class "wb-pane-header", attribute "draggable" "true", attribute "data-view-drag" chosen, zoom ]
                            [ Html.h2 [ class "cds--type-heading-compact-01 wb-pane-title" ] [ Html.text (Maybe.withDefault "" (Maybe.map .title (viewOf chosen))) ]
                            , Html.div [ class "wb-pane-actions" ]
                                (List.map Widget.view actions
                                    ++ menu dockName chosen
                                    :: (if dockName == "right" then
                                            [ closer dockName "Hide the pane" ]

                                        else
                                            []
                                       )
                                )
                            ]
                        , slot chosen
                        ]

        gridView dockName tabbed tree =
            case tree of
                Placement.Stacked stack ->
                    stacked dockName stack.key tabbed (stack.before ++ stack.shown :: stack.after) (pickOf stack.key (stack.before ++ stack.shown :: stack.after) stack.shown)

                Placement.Parted split ->
                    splitter split.key
                        (case split.axis of
                            Placement.Across ->
                                Widget.Across

                            Placement.Down ->
                                Widget.Down
                        )
                        (List.indexedMap
                            (\index ( weight, inner ) ->
                                { key = String.fromInt index
                                , least = 96
                                , most = Nothing
                                , extent = ( "share", Encode.int (max 1 weight) )
                                , shown = Shown
                                , body = gridView dockName Titled inner
                                }
                            )
                            split.parts
                        )

        chosenViews tree =
            case tree of
                Placement.Stacked stack ->
                    [ pickOf stack.key (stack.before ++ stack.shown :: stack.after) stack.shown ]

                Placement.Parted split ->
                    List.concatMap (\( _, inner ) -> chosenViews inner) split.parts

        surfaces =
            List.filterMap
                (\viewId ->
                    Maybe.map
                        (\each ->
                            ( "view:" ++ each.id
                            , Html.div
                                [ class
                                    (if List.any (\( floated, _ ) -> floated == each.id) current.placed.floating then
                                        "wb-view wb-surface wb-surface-floating"

                                     else
                                        "wb-view wb-surface"
                                    )
                                , attribute "data-view" each.id
                                , attribute "data-surface" ("view:" ++ each.id)
                                ]
                                (body each)
                            )
                        )
                        (viewOf viewId)
                )
                (List.concatMap (\( _, tree ) -> Maybe.withDefault [] (Maybe.map chosenViews tree)) (docksOf current.placed) ++ List.map Tuple.first current.placed.floating)

        floats =
            Html.Keyed.node "div"
                [ class "wb-floats" ]
                (List.filterMap
                    (\( viewId, rect ) ->
                        Maybe.map
                            (\each ->
                                ( each.id
                                , Html.node "x-float"
                                    [ class "wb-float"
                                    , attribute "data-view" each.id
                                    , property "rect" (Encode.object [ ( "x", Encode.int rect.x ), ( "y", Encode.int rect.y ), ( "width", Encode.int rect.width ), ( "height", Encode.int rect.height ) ])
                                    , Html.Events.on "float-moved"
                                        (Decode.map4 (\x y width height -> arrange [ Placed each.id (Placement.Floating { x = x, y = y, width = width, height = height }) ])
                                            (Decode.at [ "detail", "x" ] Decode.int)
                                            (Decode.at [ "detail", "y" ] Decode.int)
                                            (Decode.at [ "detail", "width" ] Decode.int)
                                            (Decode.at [ "detail", "height" ] Decode.int)
                                        )
                                    ]
                                    [ Html.div [ class "wb-pane-header wb-float-handle", attribute "data-float-handle" "" ]
                                        [ Html.h2 [ class "cds--type-heading-compact-01 wb-pane-title" ] [ Html.text each.title ]
                                        , Html.div [ class "wb-pane-actions" ]
                                            (List.map Widget.view (Tuple.first (content each))
                                                ++ [ Html.node "cds-icon-button"
                                                        [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom-right", class "wb-float-dock", Html.Events.onClick (arrange [ Unplaced each.id ]) ]
                                                        [ Widget.icon "open-panel--left" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text "Dock it again" ] ]
                                                   ]
                                            )
                                        ]
                                    , Html.div [ class "wb-views" ] [ Html.node "x-slot" [ attribute "surface" ("view:" ++ each.id), class "wb-slot" ] [] ]
                                    , Html.div [ class "wb-float-grip", attribute "data-float-grip" "", attribute "aria-hidden" "true" ] []
                                    ]
                                )
                            )
                            (viewOf viewId)
                    )
                    current.placed.floating
                )

        zones =
            Html.div [ class "wb-drop-zones", attribute "aria-hidden" "true" ]
                (List.map (\dockName -> Html.div [ class ("wb-drop-zone wb-drop-zone-" ++ dockName), attribute "data-view-drop" dockName ] []) [ "left", "right", "bottom" ])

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
                                            arrange [ Toggled "left" Hidden ]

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
                                                ++ [ Html.node "cds-header-menu-item" [ attribute "href" "#", attribute "data-layout-action" "reset", Html.Events.preventDefaultOn "click" (Decode.succeed ( arrange [ Reset ], True )) ] [ Html.text ("Reset " ++ layout.name) ]
                                                   , Html.node "cds-header-menu-item" [ attribute "href" "#", attribute "data-layout-action" "save", Html.Events.preventDefaultOn "click" (Decode.succeed ( handlers.save, True )) ] [ Html.text ("Save " ++ layout.name ++ " as code") ]
                                                   ]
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
                            let
                                counted number word =
                                    String.fromInt number
                                        ++ " "
                                        ++ word
                                        ++ (if number == 1 then
                                                ""

                                            else
                                                "s"
                                           )
                            in
                            Html.button
                                [ class "wb-status-item"
                                , attribute "type" "button"
                                , attribute "title" ("Problems in open files: " ++ counted parts.problems.errors "error" ++ " · " ++ counted parts.problems.warnings "warning")
                                , attribute "data-status" item.id
                                , Html.Events.onClick (handlers.act (ShowView "problems"))
                                ]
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
                                            (Widget.icon "notification" [ class "wb-status-icon" ]
                                                :: (if parts.unread == 0 then
                                                        []

                                                    else
                                                        [ Html.span [ class "wb-status-unread" ] [ Html.text (String.fromInt parts.unread) ] ]
                                                   )
                                            )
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

        zoomedTo pane shown =
            case zoomed of
                Nothing ->
                    shown

                Just wanted ->
                    if wanted == pane then
                        Shown

                    else
                        Hidden

        dockPane dockName dock tree least most tabbed =
            Maybe.map
                (\found ->
                    { key = dockName
                    , least = least
                    , most =
                        case zoomed of
                            Just _ ->
                                Nothing

                            Nothing ->
                                most
                    , extent = ( "pixels", Encode.int dock.size )
                    , shown = zoomedTo (paneOf dockName) (shownOf dockName dock)
                    , body = gridView dockName tabbed found
                    }
                )
                tree
    in
    Html.div
        [ class "wb cds--layout--size-sm cds--layout--density-condensed"
        , id "code"
        , attribute "data-layout" layout.name
        , attribute "data-maximized"
            (case zoomed of
                Just LeftPane ->
                    "left"

                Just RightPane ->
                    "right"

                Just BottomPane ->
                    "bottom"

                Just EditorsPane ->
                    "editors"

                Nothing ->
                    ""
            )
        , Html.Events.on "view-drop"
            (Decode.map2 (\viewId target -> arrange (moving viewId target current))
                (Decode.at [ "detail", "view" ] Decode.string)
                (Decode.at [ "detail", "stack" ] Decode.string)
            )
        ]
        [ header
        , Html.div [ class "wb-body" ]
            [ Html.nav [ class "wb-rail", attribute "aria-label" "Views" ]
                [ Html.div [ class "wb-rail-top" ] (List.map railItem frame.rail)
                , Html.div [ class "wb-rail-foot" ] (List.map railItem frame.foot)
                ]
            , splitter "frame"
                Widget.Across
                (List.filterMap identity
                    [ dockPane "left" frame.left current.placed.left 160 (Just 640) Titled
                    , Just
                        { key = "center"
                        , least = 320
                        , most = Nothing
                        , extent = ( "share", Encode.int 1 )
                        , shown =
                            case zoomed of
                                Just LeftPane ->
                                    Hidden

                                Just RightPane ->
                                    Hidden

                                _ ->
                                    Shown
                        , body =
                            splitter "center"
                                Widget.Down
                                (List.filterMap identity
                                    [ Just { key = "editors", least = 120, most = Nothing, extent = ( "share", Encode.int 1 ), shown = zoomedTo EditorsPane Shown, body = parts.editors }
                                    , dockPane "bottom" frame.bottom current.placed.bottom 80 Nothing Tabbed
                                    ]
                                )
                        }
                    , dockPane "right" frame.right current.placed.right 240 (Just 720) Titled
                    ]
                )
            , floats
            , zones
            , Html.Keyed.node "x-layer" [ class "wb-layer" ] (List.sortBy Tuple.first (surfaces ++ parts.surfaces))
            ]
        , Html.footer [ class "wb-status", attribute "aria-label" "Status" ]
            [ Html.div [ class "wb-status-side" ] (List.map statusItem (side Leading))
            , Html.div [ class "wb-status-side wb-status-trailing" ] (List.map statusItem (side Trailing))
            ]
        , parts.toasts
        ]


{-| Whether a stack draws its views as tabs, or titles the one the rail picked.
-}
type Tabbing
    = Tabbed
    | Titled
