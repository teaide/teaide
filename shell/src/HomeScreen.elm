module HomeScreen exposing (Activity, Decision, view)

{-| The compositor's home screen (`Desktop.Home`, docs/home.md §1, the mock-ups F, G and the phone): a dock of apps at the bottom and pages of widgets above it, right to left, with dots between. The first page is the prompt, and the decision card of an agent that needs the person rising in its middle; the next pages hold the widgets on a grid (`Springboard`), an agent as a live activity, an agent that needs the person as its decision card in place. An app opens full screen under a bar with Home and the switcher. The same screen on a phone: a pill of the agents at the top, two columns, a floating tray of four icons, and the home indicator (a tap goes home, a hold opens the switcher). Drawn only through the OS layer's components (`Ui.Os`); the layout follows the width in their sheet, each widget carrying its place on four, three and two columns.
-}

import Html exposing (Html)
import Json.Encode as Encode
import Mosaic
import Springboard
import Start
import Ui.Os


{-| A question an agent waits on: its id, what it is about, the question, the answers offered, and the agent's widget key.
-}
type alias Decision =
    { id : String, about : String, question : String, options : List String, key : String }


{-| An agent as a live activity: its name, its current step, how it stands, the share of its token budget spent (0 to 100), its tokens, and the question it waits on.
-}
type alias Activity =
    { name : String, step : String, state : Ui.Os.State, spent : Int, tokens : String, asking : Maybe Decision }


view :
    { event : Start.Event -> msg }
    ->
        { session : Start.Session
        , dock : List String
        , pages : List Springboard.Page
        , face : String -> Mosaic.Size -> Start.Face msg
        , activity : String -> Maybe Activity
        , decisions : List Decision
        , place : String
        , draft : String
        , app : Maybe { key : String, surface : Maybe String, title : String }
        , chats : List (Html msg)
        , working : Int
        , waiting : Int
        , offered : List { key : String, title : String }
        , chords : Encode.Value
        , switchKey : String
        }
    -> List (Html msg)
view config drawn =
    let
        event =
            config.event

        session =
            drawn.session

        count =
            1 + List.length drawn.pages

        current =
            clamp 0 (count - 1) session.page

        mode =
            case session.editing of
                Start.Editing ->
                    Ui.Os.Editing

                Start.Using ->
                    Ui.Os.Using

        agentOf activity =
            { name = activity.name, step = activity.step, state = activity.state, spent = activity.spent, tokens = activity.tokens }

        glyph key =
            if key == "view:threads" then
                "chat"

            else if key == "view:explorer" then
                "code"

            else if key == "view:agents" then
                "compare"

            else
                (drawn.face key Mosaic.Small).icon

        decisionCard rise decision =
            Ui.Os.decision rise
                { id = decision.id
                , about = decision.about
                , question = decision.question
                , primary =
                    Maybe.withDefault { label = "Answer", onPress = event (Start.Opened decision.key) }
                        (Maybe.map (\option -> { label = option, onPress = event (Start.Answered decision.id option) }) (List.head decision.options))
                , secondary = List.map (\option -> { label = option, onPress = event (Start.Answered decision.id option) }) (List.take 2 (List.drop 1 decision.options))
                }

        cell places tile =
            let
                face =
                    drawn.face tile.key
                        (case tile.size of
                            Mosaic.Small ->
                                Mosaic.Medium

                            other ->
                                other
                        )

                at =
                    { key = tile.key, onOpen = event (Start.Opened tile.key), onHold = event (Start.Edited Start.Editing) }
            in
            ( tile.key
            , case Maybe.andThen .asking (drawn.activity tile.key) of
                Just decision ->
                    Ui.Os.Asked { places = places, card = decisionCard Ui.Os.InPlace decision }

                Nothing ->
                    Ui.Os.Placed
                        { places = places
                        , size =
                            case tile.size of
                                Mosaic.Small ->
                                    Ui.Os.Small

                                Mosaic.Medium ->
                                    Ui.Os.Medium

                                Mosaic.Wide ->
                                    Ui.Os.Wide

                                Mosaic.Large ->
                                    Ui.Os.Large
                        , body =
                            Maybe.withDefault (Ui.Os.widget at { title = face.title, face = face.inner })
                                (Maybe.map (\activity -> Ui.Os.agent at (agentOf activity)) (drawn.activity tile.key))
                        , live = face.live
                        , remove =
                            case mode of
                                Ui.Os.Editing ->
                                    Just { label = face.title, onPress = event (Start.UnpinnedKey tile.key) }

                                Ui.Os.Using ->
                                    Nothing
                        }
            )

        widgetPage index page =
            let
                shown =
                    Maybe.withDefault page
                        (Springboard.page
                            (List.map
                                (\tile -> Maybe.withDefault tile (Maybe.map (\_ -> { tile | size = Mosaic.Large }) (Maybe.andThen .asking (drawn.activity tile.key))))
                                (Springboard.tiles page)
                            )
                        )

                on columns =
                    List.map
                        (\found -> ( found.key, { columns = columns, x = found.x, y = found.y, width = found.width, height = found.height } ))
                        (Springboard.place (Springboard.Columns columns) shown)

                placesOf key =
                    List.filterMap
                        (\( found, place ) ->
                            if found == key then
                                Just place

                            else
                                Nothing
                        )
                        (on 4 ++ on 3 ++ on 2)

                cells =
                    List.foldl
                        (\tile sum ->
                            sum
                                + (case tile.size of
                                    Mosaic.Small ->
                                        1

                                    Mosaic.Large ->
                                        4

                                    _ ->
                                        2
                                  )
                        )
                        0
                        (Springboard.tiles page)
            in
            Ui.Os.widgets
                { index = index
                , mode = mode
                , cells = List.map (\tile -> cell (placesOf tile.key) tile) (Springboard.tiles shown)
                , adding =
                    case mode of
                        Ui.Os.Editing ->
                            if index == List.length drawn.pages - 1 then
                                Just
                                    { room =
                                        if cells >= 12 then
                                            Ui.Os.Full

                                        else
                                            Ui.Os.HasRoom
                                    , offers = List.map (\offer -> { key = offer.key, title = offer.title, onPress = event (Start.PinnedKey offer.key) }) (List.take 4 drawn.offered)
                                    }

                            else
                                Nothing

                        Ui.Os.Using ->
                            Nothing
                }

        prompt where_ =
            Ui.Os.prompt where_ { draft = drawn.draft, onInput = \text -> event (Start.Prompted text), onEnter = event Start.Prompting }

        agentsHere =
            List.filterMap (\key -> Maybe.map (\activity -> ( key, activity )) (drawn.activity key)) (List.concatMap (Springboard.tiles >> List.map .key) drawn.pages)

        first =
            Ui.Os.first
                [ prompt Ui.Os.OnPage
                , case drawn.decisions of
                    decision :: _ ->
                        decisionCard Ui.Os.Rising decision

                    [] ->
                        Ui.Os.calm
                            ("All quiet. "
                                ++ (case List.length (List.filter (\( _, activity ) -> activity.state == Ui.Os.Working) agentsHere) of
                                        0 ->
                                            ""

                                        1 ->
                                            "1 agent working. "

                                        many ->
                                            String.fromInt many ++ " agents working. "
                                   )
                                ++ (if List.isEmpty drawn.pages then
                                        ""

                                    else
                                        "Swipe for widgets."
                                   )
                            )
                ]

        tiles =
            List.map
                (\key ->
                    let
                        face =
                            drawn.face key Mosaic.Small
                    in
                    { key = key
                    , title = face.title
                    , glyph = glyph key
                    , here =
                        if Maybe.map .key drawn.app == Just key then
                            Ui.Os.HereNow

                        else
                            Ui.Os.Elsewhere
                    , needs =
                        if key == "view:agents" && drawn.waiting > 0 then
                            Just drawn.waiting

                        else
                            Nothing
                    , onOpen = event (Start.Opened key)
                    }
                )
                drawn.dock

        needing =
            List.length (List.filter (\( _, activity ) -> activity.state == Ui.Os.NeedsYou) agentsHere) + List.length (List.filter (\decision -> not (List.any (\( key, _ ) -> key == decision.key) agentsHere)) drawn.decisions)

        island =
            if List.isEmpty agentsHere && List.isEmpty drawn.decisions then
                []

            else
                case session.island of
                    Start.Folded ->
                        [ Ui.Os.pill (event (Start.Islanded Start.Unfolded)) (Ui.Os.Line { agents = List.length agentsHere, needing = needing }) ]

                    Start.Unfolded ->
                        [ Ui.Os.pill (event (Start.Islanded Start.Folded)) (Ui.Os.Listed (List.map (\( _, activity ) -> agentOf activity) agentsHere)) ]

        home =
            Ui.Os.top
                { place = drawn.place
                , mode = mode
                , onEdit =
                    event
                        (Start.Edited
                            (case mode of
                                Ui.Os.Editing ->
                                    Start.Using

                                Ui.Os.Using ->
                                    Start.Editing
                            )
                        )
                }
                :: island
                ++ [ prompt Ui.Os.OnTop
                   , Ui.Os.pages { page = current, onTurn = \index -> event (Start.Paged index) } (first :: List.indexedMap widgetPage drawn.pages)
                   , Ui.Os.dots { current = current, count = count, onPick = \index -> event (Start.Paged index) }
                   , Ui.Os.dock tiles
                   ]
                ++ Ui.Os.tray
                    { tiles = tiles
                    , more =
                        case session.tray of
                            Start.Unfolded ->
                                Ui.Os.Shown

                            Start.Folded ->
                                Ui.Os.Tucked
                    , onMore =
                        event
                            (Start.Trayed
                                (case session.tray of
                                    Start.Unfolded ->
                                        Start.Folded

                                    Start.Folded ->
                                        Start.Unfolded
                                )
                            )
                    }

        switcher =
            case session.switching of
                Start.Switching at ->
                    let
                        entries =
                            Maybe.withDefault [] (Maybe.map (\app -> [ app.key ]) drawn.app) ++ List.filter (\key -> Just key /= Maybe.map .key drawn.app) session.recent
                    in
                    [ Ui.Os.switcher
                        { cards =
                            List.map
                                (\key ->
                                    { key = key
                                    , note =
                                        if Just key == Maybe.map .key drawn.app then
                                            "open now"

                                        else
                                            "recent"
                                    , name = (drawn.face key Mosaic.Small).title
                                    , onPick = event (Start.SwitchedTo key)
                                    }
                                )
                                entries
                        , chosen = max 0 (modBy (max 1 (List.length entries + 1)) at - 1)
                        , home = { key = "home", note = "⌘Esc", name = "Home", onPick = event (Start.SwitchedTo "start") }
                        }
                    ]

                Start.Resting ->
                    []

        appView app =
            [ Ui.Os.appBar
                { key = app.key
                , title = app.title
                , switchKey = drawn.switchKey
                , working =
                    (if drawn.working == 1 then
                        "1 agent"

                     else
                        String.fromInt drawn.working ++ " agents"
                    )
                        ++ " working"
                , onHome = event Start.WentHome
                , onSwitch = event (Start.Switched 1)
                }
            , Ui.Os.app (Maybe.withDefault (Ui.Os.Drawn drawn.chats) (Maybe.map Ui.Os.Slot app.surface))
            ]
    in
    Ui.Os.screen
        { screen = Maybe.withDefault (Ui.Os.AtHome mode) (Maybe.map (\app -> Ui.Os.InApp app.title) drawn.app)
        , chords = drawn.chords
        , home = event Start.WentHome
        , next = event (Start.Switched 1)
        , previous = event (Start.Switched -1)
        , switched = event Start.SwitchEnded
        }
        (Maybe.withDefault home (Maybe.map appView drawn.app))
        :: switcher
        ++ [ Ui.Os.indicator
                { label = Maybe.withDefault "Hold to switch apps" (Maybe.map (\_ -> "Home (hold to switch apps)") drawn.app)
                , onTap =
                    event
                        (case session.switching of
                            Start.Switching _ ->
                                Start.SwitchEnded

                            Start.Resting ->
                                Start.WentHome
                        )
                , onHold = event (Start.Switched 1)
                }
           ]
