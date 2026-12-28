module Chrome exposing (Binding, Chord, Command, Desktop, Handlers, HomeParts, Layout, Mark(..), Modifier(..), Parts, Shows(..), View, When(..), chordText, decoder, home, offered, opening, pressed, saved, scene, view)

{-| The compositor for the home screen, TeaIDE OS's one desktop (docs/home.md): it reads the workspace program's desktop (views, named home layouts, status facts, commands, keys and rules) and draws its home screen with the person's arrangement on top. Views are surfaces: their bodies live in one flat layer positioned over empty slots (`x-layer`, `x-slot`, docs/os.md §4.5), so opening an app never recreates them.

The desktop is the workspace program's: the starter and every layer over it already applied in the core, its palette commands and key bindings offered in the layout they name (`offered`, `pressed`), its rules fired by the shell once per trigger (`Rules`). `saved` writes a home layout as the frame a pack ships (`Desktop.Frame` on wire).
-}

import Protocol
import Look
import Arrange exposing (Arrangement)
import Chats
import HomeScreen
import Ui.Os
import Mosaic
import Start
import Rules
import Springboard
import System
import Html exposing (Html)
import Html.Attributes exposing (attribute, class)
import Json.Decode as Decode
import Json.Encode as Encode
import Widget exposing (Act(..), Icon, Widget)


type alias Desktop msg =
    { views : List (View msg)
    , layouts : List Layout
    , status : List { id : String, text : String }
    , commands : List (Command msg)
    , keys : List (Binding msg)
    , rules : List ( Rules.Trigger, msg )
    , leader : Maybe Chord
    , launchers : List ( Chord, Launcher )
    }


{-| A home screen's key that the compositor takes before the editor or the terminal: back home, or a step through the recent apps.
-}
type Launcher
    = ToStart
    | NextApp
    | PreviousApp


{-| A palette command of the desktop, with the chord of the binding that runs the same action, if any.
-}
type alias Command msg =
    { id : String, title : String, run : msg, keys : String, when : When }


type alias Binding msg =
    { chord : Chord, run : msg, when : When }


type alias Chord =
    { key : String, modifiers : List Modifier }


{-| A modifier; `Leader` is the desktop's leader pressed before the key.
-}
type Modifier
    = Mod
    | Shift
    | Alt
    | Leader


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


{-| What an app's icon carries beside it.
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
    | HintsView
    | BrowserView
    | Opening Widget.Ref


{-| A named home layout: its dock's apps and its pages of widgets after the first.
-}
type alias Layout =
    { name : String, dock : List String, pages : List Springboard.Page }


{-| What the compositor asks of the shell when the person acts on it: an action a program placed, the person's arrangement changed, or the home screen's own events.
-}
type alias Handlers msg =
    { act : Act -> msg
    , arrange : List Arrange.Change -> msg
    , start : Start.Event -> msg
    }


{-| What only the shell draws or knows, handed to the compositor: the open documents and the shell's own views as surfaces, the trusted views, any widget by name, what waits for review, and the home screen's parts.
-}
type alias Parts msg =
    { surfaces : List ( String, Html msg )
    , evidence : Html msg
    , board : Html msg
    , threads : Html msg
    , outline : Html msg
    , diagnostics : Html msg
    , widget : String -> Maybe (Widget msg)
    , waiting : Int
    , home : HomeParts msg
    }



{-| What only the shell knows of a home screen: its session, each widget's live face, the agents as live activities, the questions waiting (the first rises on the first page), the project's name when known, the prompt's words, the app on screen, the Chats app when it is the one and the key of its open chat, how much of a page a screen shows, the agents at work, what Edit home offers to add, the system layer's queue with Stop for an agent and the review queue for the rest, the open app's way back and forward, the chat on show's agents for Share → Agents, and for a guest whose TeaIDE and project it is and Leave.
-}
type alias HomeParts msg =
    { session : Start.Session
    , face : String -> Mosaic.Size -> Start.Face msg
    , activity : String -> Maybe HomeScreen.Activity
    , decisions : List HomeScreen.Decision
    , project : Maybe String
    , draft : String
    , below : List (Html msg)
    , modelChip : String -> Html msg
    , host : Maybe String
    , searchKey : String
    , look : Look.Look
    , device : Protocol.DeviceForm
    , app : Maybe { key : String, surface : Maybe String, hosted : List String, title : String, back : Maybe Start.Event }
    , chats : List (Html msg)
    , extras : List (Ui.Os.Barred msg)
    , chat : Maybe String
    , agents : List Ui.Os.Face
    , chatDraft : String
    , screen : Springboard.Screen
    , working : Int
    , offered : { apps : List Start.Entry, others : List Start.Entry }
    , held : System.Queue (Ui.Os.Notice msg)
    , stop : String -> msg
    , more : msg
    , history : { back : Maybe (Ui.Os.Action msg), forward : Maybe (Ui.Os.Action msg) }
    , nudge : Maybe { about : String, glyph : String, question : String, said : String, primary : Ui.Os.Action msg, secondary : Ui.Os.Action msg }
    , pairing : Maybe { key : String, about : String, from : String, question : String, said : String, code : String, lasting : { before : String, clock : Ui.Os.Clock, after : String }, presses : List (Ui.Os.Press msg) }
    , roster : Maybe (Chats.Roster msg)
    , guest : Maybe { whose : String, host : String, project : String, onLeave : msg }
    }



home : Layout -> Arrangement -> { dock : List String, pages : List Springboard.Page }
home layout arrangement =
    { dock = layout.dock
    , pages = Maybe.withDefault layout.pages (Maybe.map (\edits -> Springboard.edited edits layout.pages) (Arrange.homed layout.name arrangement))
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
                                Decode.map Drawn (Decode.index 1 (Decode.map (Widget.Wired wiring [ key "views", int index, key "shows", int 1 ]) Decode.value))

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

                                                "Hints" ->
                                                    HintsView

                                                "Browser" ->
                                                    BrowserView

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

        pinOf =
            Decode.index 0 Decode.string
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "ViewPin" ->
                                Decode.map (\id -> Just ("view:" ++ id)) (Decode.index 1 Decode.string)

                            "CommandPin" ->
                                Decode.map (\id -> Just ("command:" ++ id)) (Decode.index 1 Decode.string)

                            "AgentPin" ->
                                Decode.map (\id -> Just ("agent:" ++ id)) (Decode.index 1 Decode.string)

                            "ThreadPin" ->
                                Decode.map (\id -> Just ("thread:" ++ id)) (Decode.index 1 Decode.string)

                            "IntegrationPin" ->
                                Decode.map (\id -> Just ("integration:" ++ id)) (Decode.index 1 Decode.string)

                            _ ->
                                Decode.map Start.documentKey (Decode.index 1 Widget.refOf)
                    )

        tilesOf =
            Decode.map (List.filterMap identity)
                (Decode.list
                    (Decode.map2 (\pinned size -> Maybe.map (\found -> { key = found, size = size }) pinned)
                        (Decode.field "pin" pinOf)
                        (Decode.field "size"
                            (Decode.map
                                (\size ->
                                    case size of
                                        "Small" ->
                                            Mosaic.Small

                                        "Wide" ->
                                            Mosaic.Wide

                                        "Large" ->
                                            Mosaic.Large

                                        _ ->
                                            Mosaic.Medium
                                )
                                Decode.string
                            )
                        )
                    )
                )

        homeOf =
            Decode.map2 (\dock pages -> { dock = List.filterMap identity dock, pages = List.concatMap Springboard.paged pages })
                (Decode.field "dock" (Decode.list pinOf))
                (Decode.field "pages" (Decode.list (Decode.index 1 tilesOf)))

        layoutOf =
            Decode.map2 (\name found -> Maybe.map (\placed -> { name = name, dock = placed.dock, pages = placed.pages }) found)
                (Decode.field "name" Decode.string)
                (Decode.field "frame"
                    (Decode.field "center"
                        (Decode.index 0 Decode.string
                            |> Decode.andThen
                                (\tag ->
                                    if tag == "Home" then
                                        Decode.map Just (Decode.index 1 homeOf)

                                    else
                                        Decode.succeed Nothing
                                )
                        )
                    )
                )

        factOf =
            Decode.map2 (\id text -> Maybe.map (\found -> { id = id, text = found }) text)
                (Decode.field "id" Decode.string)
                (Decode.field "shows"
                    (Decode.oneOf
                        [ Decode.index 0 Decode.string
                            |> Decode.andThen
                                (\tag ->
                                    if tag == "Fact" then
                                        Decode.map Just (Decode.index 1 (Decode.field "text" Decode.string))

                                    else
                                        Decode.succeed Nothing
                                )
                        , Decode.succeed Nothing
                        ]
                    )
                )

        whenOf () =
            tagged
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "InLayout" ->
                                Decode.map InLayout (Decode.index 1 Decode.string)

                            "Unless" ->
                                Decode.map Unless (Decode.index 1 (Decode.lazy (\_ -> whenOf ())))

                            "AllOf" ->
                                Decode.map AllOf (Decode.index 1 (Decode.list (Decode.lazy (\_ -> whenOf ()))))

                            "AnyOf" ->
                                Decode.map AnyOf (Decode.index 1 (Decode.list (Decode.lazy (\_ -> whenOf ()))))

                            _ ->
                                Decode.succeed Always
                    )

        chordOf =
            Decode.map2 Chord
                (Decode.field "key" (Decode.map String.toLower Decode.string))
                (Decode.field "modifiers"
                    (Decode.map (\given -> List.filter (\modifier -> List.member modifier given) [ Leader, Mod, Shift, Alt ])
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

                                            "Leader" ->
                                                Decode.succeed Leader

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
                (Decode.field "when" (whenOf ()))

        named () =
            Decode.oneOf
                [ Decode.string
                , Decode.map String.fromInt Decode.int
                , Decode.map (String.join " ") (Decode.list (Decode.lazy (\_ -> named ())))
                , Decode.succeed ""
                ]

        bound =
            optional "keys" (Decode.list (Decode.map2 Tuple.pair (Decode.field "run" (named ())) (Decode.field "chord" chordOf)))

        leading =
            Decode.map List.head
                (optional "keys"
                    (Decode.map (List.filterMap identity)
                        (Decode.list
                            (Decode.map2
                                (\run chord ->
                                    if run == "Lead" then
                                        Just chord

                                    else
                                        Nothing
                                )
                                (Decode.field "run" (Decode.oneOf [ Decode.string, Decode.succeed "" ]))
                                (Decode.field "chord" chordOf)
                            )
                        )
                    )
                )

        commandOf leader chords index =
            Decode.map4
                (\id title ( raw, run ) when ->
                    Maybe.map
                        (\running ->
                            { id = id
                            , title = title
                            , run = running
                            , keys =
                                Maybe.withDefault ""
                                    (List.head (List.filterMap (\( action, chord ) -> if action == raw && action /= "" then Just (chordText leader chord) else Nothing) chords))
                            , when = when
                            }
                        )
                        run
                )
                (Decode.field "id" Decode.string)
                (Decode.field "title" Decode.string)
                (Decode.field "run" (Decode.map2 Tuple.pair (named ()) (Widget.actionOf wiring [ key "commands", int index, key "run" ])))
                (Decode.field "when" (whenOf ()))

        ruleOf index =
            Decode.map2 (\on run -> Maybe.map (\running -> ( on, running )) run)
                (Decode.field "on"
                    (tagged
                        |> Decode.andThen
                            (\tag ->
                                case tag of
                                    "Entered" ->
                                        Decode.map Rules.Entered (Decode.index 1 Decode.string)

                                    "ChangeStaged" ->
                                        Decode.succeed Rules.ChangeStaged

                                    _ ->
                                        Decode.succeed Rules.Started
                            )
                    )
                )
                (Decode.field "run" (Widget.actionOf wiring [ key "rules", int index, key "run" ]))
    in
    Decode.map3 (\made launchers chords -> made launchers chords)
        (Decode.map7
            (\views layouts status commands keys rules leader launchers _ ->
                { views = views, layouts = layouts, status = status, commands = commands, keys = keys, rules = rules, leader = leader, launchers = launchers }
            )
            (Decode.field "views" (indexed viewOf))
            (Decode.field "layouts" (Decode.map (List.filterMap identity) (Decode.list layoutOf)))
            (Decode.field "status" (Decode.map (List.filterMap identity) (Decode.list factOf)))
            (Decode.map2 Tuple.pair leading bound |> Decode.andThen (\( leader, chords ) -> optional "commands" (Decode.map (List.filterMap identity) (indexed (commandOf leader chords)))))
            (optional "keys" (Decode.map (List.filterMap identity) (indexed bindingOf)))
            (optional "rules" (Decode.map (List.filterMap identity) (indexed ruleOf)))
            leading
        )
        (optional "keys"
            (Decode.map (List.filterMap identity)
                (Decode.list
                    (Decode.map2 (\launcher chord -> Maybe.map (\found -> ( chord, found )) launcher)
                        (Decode.field "run"
                            (Decode.oneOf
                                [ Decode.index 1 Decode.string
                                    |> Decode.map
                                        (\run ->
                                            if run == "ShowStart" then
                                                Just ToStart

                                            else
                                                Nothing
                                        )
                                , Decode.index 1 (Decode.index 0 Decode.string)
                                    |> Decode.andThen
                                        (\run ->
                                            if run == "SwitchApp" then
                                                Decode.map
                                                    (\by ->
                                                        if by < 0 then
                                                            Just PreviousApp

                                                        else
                                                            Just NextApp
                                                    )
                                                    (Decode.index 1 (Decode.index 1 Decode.int))

                                            else
                                                Decode.succeed Nothing
                                        )
                                , Decode.succeed Nothing
                                ]
                            )
                        )
                        (Decode.field "chord" chordOf)
                    )
                )
            )
        )
        bound


chordText : Maybe Chord -> Chord -> String
chordText leader chord =
    (if List.member Leader chord.modifiers then
        Maybe.withDefault "" (Maybe.map (\led -> chordText Nothing led ++ " ") leader)

     else
        ""
    )
        ++ String.concat
        (List.map
            (\modifier ->
                case modifier of
                    Mod ->
                        "⌘"

                    Shift ->
                        "⇧"

                    Alt ->
                        "⌥"

                    Leader ->
                        ""
            )
            chord.modifiers
        )
        ++ (case chord.key of
                " " ->
                    "Space"

                "arrowleft" ->
                    "←"

                "arrowright" ->
                    "→"

                "arrowup" ->
                    "↑"

                "arrowdown" ->
                    "↓"

                "enter" ->
                    "↵"

                "tab" ->
                    "Tab"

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

scene : String -> Desktop msg -> Maybe Layout
scene name desktop =
    case List.filter (\layout -> layout.name == name) desktop.layouts of
        found :: _ ->
            Just found

        [] ->
            List.head desktop.layouts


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



saved : Layout -> Arrangement -> Encode.Value
saved layout arrangement =
    let
        reference ref =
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

                Widget.StoreRef ->
                    Encode.string "Store"

                Widget.StoreIntegrationsRef ->
                    Encode.string "Store"

                Widget.AccountRef ->
                    Encode.string "Account"

                Widget.NewestReviewRef ->
                    Encode.string "NewestReview"

                Widget.ThreadRef thread ->
                    Encode.list identity [ Encode.string "Thread", Encode.string thread ]

        pin key =
            let
                tagged tag rest =
                    Just (Encode.list identity [ Encode.string tag, Encode.string (String.dropLeft (String.length rest) key) ])
            in
            if String.startsWith "view:" key then
                tagged "ViewPin" "view:"

            else if String.startsWith "command:" key then
                tagged "CommandPin" "command:"

            else if String.startsWith "agent:" key then
                tagged "AgentPin" "agent:"

            else if String.startsWith "thread:" key then
                tagged "ThreadPin" "thread:"

            else if String.startsWith "integration:" key then
                tagged "IntegrationPin" "integration:"

            else
                Maybe.map (\ref -> Encode.list identity [ Encode.string "DocumentPin", reference ref ]) (Start.reference key)

        tiled tiles =
            Encode.list identity
                (List.filterMap
                    (\tile ->
                        Maybe.map
                            (\pinned ->
                                Encode.object
                                    [ ( "pin", pinned )
                                    , ( "size"
                                      , Encode.string
                                            (case tile.size of
                                                Mosaic.Small ->
                                                    "Small"

                                                Mosaic.Medium ->
                                                    "Medium"

                                                Mosaic.Wide ->
                                                    "Wide"

                                                Mosaic.Large ->
                                                    "Large"
                                            )
                                      )
                                    ]
                            )
                            (pin tile.key)
                    )
                    tiles
                )

        placed =
            home layout arrangement

        empty =
            Encode.object [ ( "grid", Encode.string "Nothing" ), ( "size", Encode.int 0 ), ( "shown", Encode.string "Hidden" ) ]
    in
    Encode.object
        [ ( "rail", Encode.list Encode.string [] )
        , ( "foot", Encode.list Encode.string [] )
        , ( "left", empty )
        , ( "right", empty )
        , ( "bottom", empty )
        , ( "center"
          , Encode.list identity
                [ Encode.string "Home"
                , Encode.object
                    [ ( "dock", Encode.list identity (List.filterMap pin placed.dock) )
                    , ( "pages", Encode.list (\page -> Encode.list identity [ Encode.string "Page", tiled (Springboard.tiles page) ]) placed.pages )
                    ]
                ]
          )
        ]


view : Handlers msg -> Parts msg -> Arrangement -> Layout -> Desktop msg -> Html msg
view handlers parts arrangement layout desktop =
    let
        viewOf viewId =
            List.head (List.filter (\found -> found.id == viewId) desktop.views)

        lifted widget =
            case Widget.peek widget of
                Widget.Screen screen ->
                    lifted screen.body

                Widget.Stack Widget.Column ((Widget.PaneBar _) :: _) ->
                    ( [], widget )

                Widget.Stack Widget.Column ((Widget.PageHeader header) :: rest) ->
                    ( []
                    , Widget.Keyed
                        ((if String.isEmpty header.subtitle then
                            []

                          else
                            [ ( "subtitle", Widget.Text Widget.Muted header.subtitle ) ]
                         )
                            ++ (if List.isEmpty header.actions then
                                    []

                                else
                                    [ ( "actions", Widget.Stack Widget.Row header.actions ) ]
                               )
                            ++ List.indexedMap (\at part -> ( "part-" ++ String.fromInt at, part )) rest
                        )
                    )

                Widget.Stack Widget.Column ((Widget.Label _) :: _) ->
                    ( [], Widget.afterFirst widget )

                other ->
                    ( [], other )

        content found =
            case found.shows of
                Drawn widget ->
                    lifted widget

                Named name ->
                    Maybe.withDefault ( [], Widget.Skeleton 4 )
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

                HintsView ->
                    ( [], Widget.Native (hints ()) )

                BrowserView ->
                    ( [], Widget.Native (Html.text "") )

                Opening _ ->
                    ( [], Widget.Native (Html.text "") )

        leaderCommands () =
            Maybe.withDefault []
                (Maybe.map
                    (\leader ->
                        List.filter (\command -> String.startsWith (chordText Nothing leader ++ " ") command.keys) (offered layout.name desktop).commands
                    )
                    desktop.leader
                )

        chips keys =
            Html.span [ class "wb-keys" ]
                (List.concatMap
                    (\chord ->
                        let
                            modifiers =
                                List.filter (\glyph -> List.member glyph [ "⌘", "⇧", "⌥" ]) (List.map String.fromChar (String.toList chord))
                        in
                        List.map (\key -> Html.kbd [ class "wb-key cds--type-label-01" ] [ Html.text key ])
                            (modifiers ++ List.filter (\rest -> not (String.isEmpty rest)) [ String.dropLeft (List.length modifiers) chord ])
                    )
                    (String.words keys)
                )

        hints () =
            let
                led =
                    Maybe.withDefault "" (Maybe.map (\leader -> chordText Nothing leader ++ " ") desktop.leader)

                row ( name, keys ) =
                    Html.div [ class "wb-watermark-row" ] [ Html.span [ class "cds--type-body-compact-01" ] [ Html.text name ], chips keys ]
            in
            Html.div [ class "wb-hints", attribute "data-hints" "" ]
                [ Html.div [ class "wb-watermark-list" ]
                    (List.map row [ ( "Find a file", "⌘P" ), ( "Run a command", "⇧⌘P" ), ( "Give the agents a goal", "⌘I" ), ( "Every key, to search", "⌘/" ) ]
                        ++ (if String.isEmpty led then
                                []

                            else
                                [ Html.p [ class "wb-hints-leader cds--type-label-01" ] [ Html.text "After the leader", chips (String.trim led) ] ]
                           )
                        ++ List.map
                        (\( name, keys ) ->
                            row
                                ( name
                                , if not (String.isEmpty led) && String.startsWith led keys then
                                    String.dropLeft (String.length led) keys

                                  else
                                    keys
                                )
                        )
                        (List.foldl
                                (\command found ->
                                    let
                                        words =
                                            String.words command.title

                                        last =
                                            Maybe.withDefault "" (List.head (List.reverse words))

                                        stem =
                                            String.join " " (List.reverse (List.drop 1 (List.reverse words)))

                                        family =
                                            if String.toInt last /= Nothing then
                                                Just ( stem ++ " 1–9", String.dropRight 1 command.keys ++ "1–9" )

                                            else if List.member last [ "left", "down", "up", "right" ] then
                                                Just ( stem, command.keys )

                                            else
                                                Nothing
                                    in
                                    case family of
                                        Just ( title, keys ) ->
                                            if List.any (\( known, _ ) -> known == title) found then
                                                List.map
                                                    (\( known, had ) ->
                                                        if known == title && not (String.endsWith "1–9" keys) then
                                                            ( known, had ++ " " ++ Maybe.withDefault "" (List.head (List.reverse (String.words keys))) )

                                                        else
                                                            ( known, had )
                                                    )
                                                    found

                                            else
                                                found ++ [ ( title, keys ) ]

                                        Nothing ->
                                            found ++ [ ( command.title, command.keys ) ]
                                )
                                []
                                (leaderCommands ())
                        )
                    )
                ]
        body each =
            case each.shows of
                Named name ->
                    [ Widget.surface name, Widget.view (Tuple.second (content each)) ]

                _ ->
                    [ Widget.view (Tuple.second (content each)) ]

        surfacesKept live recent pinned =
            List.filterMap
                (\key ->
                    Maybe.map
                        (\each ->
                            ( key
                            , Html.div [ class "wb-view wb-surface st-surface", attribute "data-view" each.id, attribute "data-surface" key ]
                                (if List.member key live then
                                    body each

                                 else
                                    [ Widget.view (Tuple.second (content each)) ]
                                )
                            )
                        )
                        (viewOf (String.dropLeft 5 key))
                )
                (List.foldl
                    (\key known ->
                        if List.member key known || not (String.startsWith "view:" key) then
                            known

                        else
                            known ++ [ key ]
                    )
                    []
                    (live
                        ++ recent
                        ++ List.filter
                            (\key ->
                                case Maybe.map .shows (viewOf (String.dropLeft 5 key)) of
                                    Just (Drawn widget) ->
                                        case Widget.peek widget of
                                            Widget.Terminal _ ->
                                                True

                                            _ ->
                                                False

                                    _ ->
                                        False
                            )
                            pinned
                    )
                )

        launched =
            Encode.list
                (\( chord, launcher ) ->
                    Encode.object
                        [ ( "key", Encode.string chord.key )
                        , ( "mod", Encode.bool (List.member Mod chord.modifiers) )
                        , ( "shift", Encode.bool (List.member Shift chord.modifiers) )
                        , ( "alt", Encode.bool (List.member Alt chord.modifiers) )
                        , ( "run"
                          , Encode.string
                                (case launcher of
                                    ToStart ->
                                        "start"

                                    NextApp ->
                                        "next"

                                    PreviousApp ->
                                        "previous"
                                )
                          )
                        ]
                )
                desktop.launchers

        homeRoot found =
            let
                placed =
                    home layout arrangement

                live =
                    Maybe.withDefault [] (Maybe.map (\app -> Maybe.withDefault [] (Maybe.map List.singleton app.surface) ++ app.hosted) found.app)

                drawnHome =
                    HomeScreen.view { event = handlers.start }
                        { session = found.session
                        , dock = placed.dock
                        , pages = placed.pages
                        , screen = found.screen
                        , face = found.face
                        , activity = found.activity
                        , decisions = found.decisions
                        , place =
                                (Maybe.map
                                    (\project ->
                                        String.join " · "
                                            (Maybe.withDefault [] (Maybe.map List.singleton found.host) ++ project :: List.filterMap (\fact -> if fact.id == "branch" then Just fact.text else Nothing) desktop.status |> List.take 3)
                                    )
                                    found.project
                                )
                        , draft = found.draft
                        , below = found.below
                        , modelChip = found.modelChip
                        , host = found.host
                        , searchKey = found.searchKey
                        , look = found.look
                        , device = found.device
                        , app = found.app
                        , chats = found.chats
                        , extras = found.extras
                        , chat = found.chat
                        , agents = found.agents
                        , chatDraft = found.chatDraft
                        , roster = found.roster
                        , guest = found.guest
                        , working = found.working
                        , waiting = parts.waiting
                        , offered =
                            let
                                hidden =
                                    Maybe.withDefault [] (Maybe.map .hidden (Arrange.homed layout.name arrangement))
    
                                free =
                                    List.filter (\entry -> not (List.member entry.key (placed.dock ++ List.concatMap (Springboard.tiles >> List.map .key) placed.pages)))

                                ( taken, apps ) =
                                    List.partition (\entry -> List.member entry.key hidden) (free found.offered.apps)
                            in
                            List.map (\entry -> { key = entry.key, title = entry.title })
                                (taken ++ List.filter (\entry -> List.member entry.key hidden) (free found.offered.others) ++ apps)
                        , chords = launched
                        , switchKey =
                            Maybe.withDefault "⌥Tab"
                                (List.head
                                    (List.filterMap
                                        (\( chord, launcher ) ->
                                            if launcher == NextApp then
                                                Just (chordText desktop.leader chord)
    
                                            else
                                                Nothing
                                        )
                                        desktop.launchers
                                    )
                                )
                        , held = found.held
                        , stop = found.stop
                        , more = found.more
                        , history = found.history
                        , nudge = found.nudge
                        , pairing = found.pairing
                        , account =
                            { marker = Widget.surface "Devices"
                            , sheet =
                                Maybe.andThen
                                    (\sheet ->
                                        Maybe.map
                                            (\badge -> { badge = badge, heading = sheet.heading, body = List.map Widget.view sheet.body, asks = sheet.asks })
                                            (case sheet.opener of
                                                Widget.OpenedByFace name ->
                                                    Just (Ui.Os.Named name)

                                                Widget.OpenedByWords words ->
                                                    Just (Ui.Os.Worded words)

                                                Widget.OpenedByShare ->
                                                    Nothing
                                            )
                                    )
                                    (Maybe.andThen Widget.sheetOf (parts.widget "Devices"))
                            }
                        , people =
                            { marker = Widget.surface "Share"
                            , sheet =
                                Maybe.andThen
                                    (\sheet ->
                                        case sheet.opener of
                                            Widget.OpenedByShare ->
                                                Just { heading = sheet.heading, body = List.map Widget.view sheet.body, asks = sheet.asks }

                                            _ ->
                                                Nothing
                                    )
                                    (Maybe.andThen Widget.sheetOf (parts.widget "Share"))
                            }
                        }
            in
            Ui.Os.root
                { layout = layout.name
                , showing =
                    case found.session.showing of
                        Start.Home ->
                            "start"

                        Start.Showing key ->
                            key
                }
                { screen = drawnHome.screen
                , layer = List.sortBy Tuple.first (surfacesKept live found.session.recent (placed.dock ++ List.concatMap (Springboard.tiles >> List.map .key) placed.pages) ++ parts.surfaces)
                , system = drawnHome.system
                }

    in
    homeRoot parts.home
