module HomeScreen exposing (Activity, Decision, view)

{-| The compositor's home screen (`Desktop.Home`, docs/home.md §1, the mock-ups F, G and the phone): a dock of apps at the bottom and pages of widgets above it, right to left, with dots between. The first page is the prompt, with the decision card of an agent that needs the person rising in its middle, or, when nothing waits, the first screen of widgets under it; the pages after it hold the widgets on a grid (`Springboard`), an agent as a live activity, an agent that needs the person as its decision card in place. An app opens full screen under a bar with Home and the switcher; a guest's bar says whose TeaIDE and project it is, with Leave, and a guest gets no home indicator. The same screen on a phone: a pill of the agents at the top, two columns, a floating tray of four icons, and the home indicator (a tap goes home, a hold opens the switcher). Over it all, the system layer (docs/home.md §8, H3): the queue of what waits on the person, its front as G's banner on a desktop or in the pill on a phone, an agent's question left out of it while the home screen shows its card, and the agents with Stop. Drawn only through the OS layer's components (`Ui.Os`); the layout follows the width in their sheet, each widget carrying its place on four, three and two columns.
-}

import Look
import Chats
import Html exposing (Html)
import Json.Encode as Encode
import Mosaic
import Protocol
import Springboard
import Start
import System
import Ui.Os


{-| A question an agent waits on: its id, what it is about, the question, the answers offered, and the agent's widget key.
-}
type alias Decision =
    { id : String, about : String, question : String, options : List String, key : String }


{-| An agent as a live activity: its name, its current step, how it stands, the share of its token budget spent (0 to 100), its tokens, and the question it waits on.
-}
type alias Activity =
    { name : String, step : String, state : Ui.Os.State, spent : Int, tokens : String, asking : Maybe Decision }


{-| What page 1 of Home shows: a phone's code to type rising, an agent's decision rising, a nudge, the first screen of widgets under the prompt, or the prompt alone when there are no widgets.
-}
type PageOne msg
    = Pairs { key : String, about : String, from : String, question : String, said : String, code : String, lasting : { before : String, clock : Ui.Os.Clock, after : String }, presses : List (Ui.Os.Press msg) }
    | Rises Decision
    | Nudges { about : String, glyph : String, question : String, said : String, primary : Ui.Os.Action msg, secondary : Ui.Os.Action msg }
    | Leads Springboard.Page (List Springboard.Page)
    | Quiet


view :
    { event : Start.Event -> msg }
    ->
        { session : Start.Session
        , dock : List String
        , pages : List Springboard.Page
        , screen : Springboard.Screen
        , face : String -> Mosaic.Size -> Start.Face msg
        , activity : String -> Maybe Activity
        , decisions : List Decision
        , place : Maybe String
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
        , working : Int
        , waiting : Int
        , offered : List { key : String, title : String }
        , chords : Encode.Value
        , switchKey : String
        , held : System.Queue (Ui.Os.Notice msg)
        , stop : String -> msg
        , more : msg
        , history : { back : Maybe (Ui.Os.Action msg), forward : Maybe (Ui.Os.Action msg) }
        , nudge : Maybe { about : String, glyph : String, question : String, said : String, primary : Ui.Os.Action msg, secondary : Ui.Os.Action msg }
        , pairing : Maybe { key : String, about : String, from : String, question : String, said : String, code : String, lasting : { before : String, clock : Ui.Os.Clock, after : String }, presses : List (Ui.Os.Press msg) }
        , account : { marker : Html msg, sheet : Maybe { badge : Ui.Os.Badge, heading : String, body : List (Html msg), asks : Maybe { answers : List (Ui.Os.Press msg), dismiss : msg } } }
        , people : { marker : Html msg, sheet : Maybe { heading : String, body : List (Html msg), asks : Maybe { answers : List (Ui.Os.Press msg), dismiss : msg } } }
        , chat : Maybe String
        , chatDraft : String
        , agents : List Ui.Os.Face
        , roster : Maybe (Chats.Roster msg)
        , guest : Maybe { whose : String, host : String, project : String, onLeave : msg }
        }
    -> { screen : List (Html msg), system : Html msg }
view config drawn =
    let
        event =
            config.event

        session =
            drawn.session

        screens =
            List.concatMap
                (\page ->
                    Springboard.screens drawn.screen
                        (Maybe.withDefault page
                            (Springboard.page
                                (List.map
                                    (\tile -> Maybe.withDefault tile (Maybe.map (\_ -> { tile | size = Mosaic.Large }) (Maybe.andThen .asking (drawn.activity tile.key))))
                                    (Springboard.tiles page)
                                )
                            )
                        )
                )
                drawn.pages

        pageOne =
            case ( drawn.pairing, drawn.decisions, ( drawn.nudge, screens ) ) of
                ( Just card, _, _ ) ->
                    Pairs card

                ( Nothing, decision :: _, _ ) ->
                    Rises decision

                ( Nothing, [], ( Just card, _ ) ) ->
                    Nudges card

                ( Nothing, [], ( Nothing, lead :: rest ) ) ->
                    Leads lead rest

                ( Nothing, [], ( Nothing, [] ) ) ->
                    Quiet

        opening =
            case pageOne of
                Leads _ _ ->
                    Springboard.FirstScreen

                Pairs _ ->
                    Springboard.OwnPage

                Rises _ ->
                    Springboard.OwnPage

                Nudges _ ->
                    Springboard.OwnPage

                Quiet ->
                    Springboard.OwnPage

        count =
            case opening of
                Springboard.OwnPage ->
                    1 + List.length screens

                Springboard.FirstScreen ->
                    List.length screens

        current =
            Springboard.shown opening (List.length screens) session.page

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

            else if key == "view:browser" then
                "earth"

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
                            Maybe.withDefault (Ui.Os.widget at { title = face.title, icon = face.icon, face = face.inner })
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

        widgetPage where_ index shown =
            let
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
                        (List.concatMap Springboard.tiles (List.take 1 (List.reverse drawn.pages)))
            in
            Ui.Os.widgets
                { index = index
                , mode = mode
                , prompt = prompt where_
                , cells = List.map (\tile -> cell (placesOf tile.key) tile) (Springboard.tiles shown)
                , adding =
                    case mode of
                        Ui.Os.Editing ->
                            if index == count - 1 then
                                Just
                                    { room =
                                        if cells >= 12 then
                                            Ui.Os.Full

                                        else
                                            Ui.Os.HasRoom
                                    , offers = List.map (\offer -> { key = offer.key, title = offer.title, onPress = event (Start.PinnedKey offer.key) }) drawn.offered
                                    }

                            else
                                Nothing

                        Ui.Os.Using ->
                            Nothing
                }

        prompt where_ =
            Ui.Os.prompt where_
                { draft = drawn.draft
                , model = drawn.modelChip
                , onInput = \text -> event (Start.Prompted text)
                , onEnter = event Start.Prompting
                , below =
                    case where_ of
                        Ui.Os.OnWidgets _ ->
                            []

                        _ ->
                            drawn.below
                }

        agentsHere =
            List.filterMap (\key -> Maybe.map (\activity -> ( key, activity )) (drawn.activity key)) (List.concatMap (Springboard.tiles >> List.map .key) drawn.pages)

        strip =
            let
                later index screen =
                    widgetPage (Ui.Os.OnWidgets index) index screen

                apart shown =
                    Ui.Os.first [ prompt Ui.Os.OnTop, shown ] :: List.indexedMap (\index -> later (index + 1)) screens
            in
            case pageOne of
                Pairs card ->
                    apart (Ui.Os.codeCard card)

                Rises decision ->
                    apart (decisionCard Ui.Os.Rising decision)

                Nudges card ->
                    apart (Ui.Os.nudge card)

                Quiet ->
                    apart (Ui.Os.calm "All quiet.")

                Leads lead rest ->
                    widgetPage Ui.Os.OverWidgets 0 lead :: List.indexedMap (\index -> later (index + 1)) rest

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
            System.waiting drawn.held

        shown =
            Maybe.withDefault (Ui.Os.AtHome mode) (Maybe.map (\app -> Ui.Os.InApp app.title) drawn.app)

        front =
            case
                System.front
                    (Maybe.withDefault
                        (System.keep
                            (\notice ->
                                case (Ui.Os.noticed notice).held of
                                    Ui.Os.Question ->
                                        Nothing

                                    _ ->
                                        Just notice
                            )
                            drawn.held
                        )
                        (Maybe.map (\_ -> drawn.held) drawn.app)
                    )
            of
                System.Showing notice more ->
                    Just ( notice, { count = more, onMore = drawn.more } )

                System.Calm ->
                    Nothing

        steered =
            List.map
                (\( key, activity ) ->
                    { agent = agentOf activity
                    , stop =
                        case activity.state of
                            Ui.Os.Working ->
                                Just { label = "Stop", onPress = drawn.stop key }

                            _ ->
                                Nothing
                    }
                )
                agentsHere

        pressing item =
            event
                (Start.Barred
                    (if session.extra == Just item.key then
                        Nothing

                     else
                        Just item.key
                    )
                )

        extrasOpen open =
            List.map
                (\item ->
                    { app = item
                    , look =
                        if open == Just item.key then
                            Ui.Os.Shown

                        else
                            Ui.Os.Tucked
                    , onPress = pressing item
                    }
                )
                drawn.extras

        pillExtras =
            extrasOpen
                (case List.filter (\item -> session.extra == Just item.key) drawn.extras of
                    chosen :: _ ->
                        Just chosen.key

                    [] ->
                        Maybe.map .key (List.head drawn.extras)
                )

        reminding =
            case Maybe.andThen (\_ -> drawn.chat) chatting of
                Nothing ->
                    List.head
                        (List.filter
                            (\item ->
                                case item.turn of
                                    Ui.Os.Asks _ ->
                                        session.extra /= Just item.key

                                    Ui.Os.Waits _ ->
                                        False
                            )
                            drawn.extras
                        )

                Just _ ->
                    Nothing

        island =
            if List.isEmpty agentsHere && needing == 0 && List.isEmpty drawn.extras then
                []

            else
                [ Ui.Os.pill
                    { toggle =
                        event
                            (Start.Islanded
                                (case session.island of
                                    Start.Folded ->
                                        Start.Unfolded

                                    Start.Unfolded ->
                                        Start.Folded
                                )
                            )
                    , agents = List.length agentsHere
                    , needing = needing
                    , extras = pillExtras
                    }
                    (case ( session.island, front, steered ) of
                        ( Start.Folded, _, _ ) ->
                            Maybe.withDefault Ui.Os.Folded
                                (Maybe.andThen (\item -> Maybe.map Ui.Os.Reminding (List.head (List.filter (\each -> each.app.key == item.key) pillExtras))) reminding)

                        ( Start.Unfolded, Just held, _ ) ->
                            Ui.Os.Unfolded (Ui.Os.Holding held steered)

                        ( Start.Unfolded, Nothing, lead :: rest ) ->
                            Ui.Os.Unfolded (Ui.Os.Steering lead rest)

                        ( Start.Unfolded, Nothing, [] ) ->
                            if List.isEmpty pillExtras then
                                Ui.Os.Folded

                            else
                                Ui.Os.Unfolded Ui.Os.Keeping
                    )
                ]

        banner =
            Maybe.map (\( notice, behind ) -> Ui.Os.banner notice behind) front

        sheetLayer found close =
            Maybe.withDefault (Ui.Os.widgetSheet { heading = found.heading, close = close, body = found.body })
                (Maybe.map (\asks -> Ui.Os.sheet { label = "▲ Needs you · system", heading = found.heading, close = asks.dismiss, body = found.body, presses = asks.answers }) found.asks)

        accountSheet =
            case ( drawn.app, session.account, drawn.account.sheet ) of
                ( Nothing, Start.Unfolded, Just found ) ->
                    [ sheetLayer found (event (Start.Accounted Start.Folded)) ]

                _ ->
                    []

        chatting =
            Maybe.andThen
                (\app ->
                    if app.key == "view:threads" then
                        Just app.key

                    else
                        Nothing
                )
                drawn.app

        shareOn tab =
            event (Start.Shared (Start.Sharing tab))

        unshare =
            event (Start.Shared Start.Unshared)

        switch title detail label choices current onPick =
            let
                at =
                    Maybe.withDefault 0 (List.head (List.filterMap (\( index, ( value, _ ) ) -> if value == current then Just index else Nothing) (List.indexedMap Tuple.pair choices)))

                choosable ( value, shown ) =
                    Ui.Os.Choosable { label = shown, onPick = onPick value }
            in
            Ui.Os.Switched
                { title = title
                , detail = detail
                , label = label
                , before = List.map choosable (List.take at choices)
                , picked = Maybe.withDefault { label = "", onPick = onPick current } (Maybe.map (\( value, shown ) -> { label = shown, onPick = onPick value }) (List.head (List.drop at choices)))
                , after = List.map choosable (List.drop (at + 1) choices)
                }

        tokensShown tokens =
            if modBy 1000 tokens == 0 then
                String.fromInt (tokens // 1000) ++ "k"

            else
                String.fromInt tokens

        tokensOf typed =
            case String.toLower (String.filter (\c -> c /= ' ' && c /= ',') typed) of
                "" ->
                    Nothing

                plain ->
                    if String.endsWith "k" plain then
                        Maybe.map ((*) 1000) (String.toInt (String.dropRight 1 plain))

                    else
                        String.toInt plain

        broughtRow you here =
            Maybe.map
                (\brought ->
                    let
                        owner =
                            Maybe.withDefault "" here.lane

                        mine =
                            Just owner == you
                    in
                    Ui.Os.Lined
                        { leader = Ui.Os.Pictured here.face
                        , title =
                            here.name
                                ++ " · "
                                ++ owner
                                ++ (if mine then
                                        " (you)"

                                    else
                                        ""
                                   )
                        , detail =
                            "Thinks on "
                                ++ brought.device
                                ++ " · "
                                ++ (if mine then
                                        "you pay"

                                    else
                                        owner ++ " pays"
                                   )
                                ++ " · "
                                ++ owner
                                ++ "’s lane"
                                ++ (case brought.skills of
                                        [] ->
                                            ""

                                        names ->
                                            " · skills: " ++ String.join ", " names
                                   )
                                ++ (case brought.state of
                                        Protocol.BroughtWorking ->
                                            ""

                                        Protocol.BroughtPaused ->
                                            " · paused"
                                   )
                        , presses =
                            (case brought.state of
                                Protocol.BroughtWorking ->
                                    { weight = Ui.Os.Light, label = "Pause", onPress = brought.onPause }

                                Protocol.BroughtPaused ->
                                    { weight = Ui.Os.Light, label = "Resume", onPress = brought.onResume }
                            )
                                :: [ { weight = Ui.Os.Destroys
                                     , label =
                                        if mine then
                                            "Take back"

                                        else
                                            "Remove"
                                     , onPress = brought.onRemove
                                     }
                                   ]
                        }
                )
                here.brought

        agentsBody adding =
            Maybe.withDefault [ Ui.Os.lede "Pick a chat to see who answers in it." ]
                (Maybe.map
                    (\roster ->
                        let
                            you =
                                Maybe.map .name session.here.you

                            rules =
                                Maybe.map .rules roster.bringing

                            ruled =
                                roster.onBring << Chats.Ruled

                            ownProgram runs =
                                case runs of
                                    Protocol.RunsAsYou { program } ->
                                        Just program

                                    Protocol.RunsWithKey ->
                                        Nothing

                            answersGuests programs =
                                case List.reverse programs of
                                    [] ->
                                        []

                                    last :: before ->
                                        [ Ui.Os.informed
                                            { lead =
                                                (if List.isEmpty before then last else String.join ", " (List.reverse before) ++ " and " ++ last)
                                                    ++ " will answer the room’s guests too."
                                            , said = "Connect only access whose terms allow that."
                                            }
                                        ]

                            ownHere =
                                List.filterMap (\here -> Maybe.withDefault (ownProgram here.runs) (Maybe.map (\_ -> Nothing) here.brought)) roster.here

                            only =
                                { label = "The room’s agent only"
                                , detail =
                                    case ownHere of
                                        program :: _ ->
                                            Maybe.withDefault ("Your " ++ program ++ " answers everyone. It runs as you, on this Mac.")
                                                (Maybe.map (\owner -> owner ++ "’s " ++ program ++ " answers everyone. It runs as " ++ owner ++ ", on this Mac.") you)

                                        [] ->
                                            "Your agent answers everyone; you pay."
                                , onPick = ruled Protocol.RoomAgentOnly
                                }

                            opened =
                                { running = Protocol.RunningAsksMe, projectSkills = Protocol.ProjectSkillsOn, ownSkills = Protocol.OwnSkillsAllowed, cap = Nothing }

                            bringOwn brought =
                                { label = "People may bring their own", detail = "Each brought agent thinks on its owner’s device, with their skills and memory; its owner pays.", onPick = ruled (Protocol.BringOwn { rules = brought }) }
                        in
                        Ui.Os.lede ("Who answers in this room, where each agent thinks, and who pays. An agent always works in " ++ roster.project ++ " here, in its own lane.")
                            :: List.map
                                (\agents ->
                                    case agents of
                                        Protocol.RoomAgentOnly ->
                                            Ui.Os.options { label = "Agents in this room", before = [], picked = only, after = [ bringOwn opened ] }

                                        Protocol.BringOwn brought ->
                                            Ui.Os.options { label = "Agents in this room", before = [ only ], picked = bringOwn brought.rules, after = [] }
                                )
                                (Maybe.withDefault [] (Maybe.map List.singleton rules))
                            ++ Ui.Os.section "Here now"
                                (Ui.Os.listing
                                    (List.map
                                        (\here ->
                                            Maybe.withDefault
                                                (Ui.Os.Lined
                                                    { leader = Ui.Os.Pictured here.face
                                                    , title =
                                                        Maybe.withDefault here.name (ownProgram here.runs)
                                                            ++ Maybe.withDefault ""
                                                                (Maybe.map
                                                                    (\owner ->
                                                                        " · "
                                                                            ++ owner
                                                                            ++ (if Just owner == you then
                                                                                    " (you)"

                                                                                else
                                                                                    ""
                                                                               )
                                                                    )
                                                                    here.lane
                                                                )
                                                    , detail =
                                                        "Thinks on this Mac · "
                                                            ++ Maybe.withDefault "you pay" (Maybe.map (\_ -> "your own agent") (ownProgram here.runs))
                                                            ++ Maybe.withDefault "" (Maybe.map (\owner -> " · " ++ owner ++ "’s lane") here.lane)
                                                    , presses = []
                                                    }
                                                )
                                                (broughtRow you here)
                                        )
                                        roster.here
                                    )
                                    :: answersGuests ownHere
                                    ++ (case adding of
                                            Start.Listing ->
                                                [ Ui.Os.presses [ { weight = Ui.Os.Light, label = "Add an agent…", onPress = shareOn (Start.AgentsTab Start.Adding) } ] ]

                                            Start.Adding ->
                                                [ Ui.Os.section "Add one of yours"
                                                    (case roster.callable of
                                                        [] ->
                                                            [ Ui.Os.helper "Every agent set up here is in this chat already. Add a key or a local model in Settings → Models for another." ]

                                                        first :: _ ->
                                                            [ Ui.Os.listing
                                                                (List.map
                                                                    (\callable ->
                                                                        Ui.Os.Lined
                                                                            { leader = Ui.Os.Pictured callable.face
                                                                            , title = callable.name ++ Maybe.withDefault "" (Maybe.map (\_ -> " · your own agent") (ownProgram callable.runs))
                                                                            , detail = Maybe.withDefault "On this Mac · works in its own lane · you pay" (Maybe.map (\_ -> "On this Mac · its own lane") (ownProgram callable.runs))
                                                                            , presses = [ { weight = Ui.Os.Lead, label = "Add to this chat", onPress = callable.onAdd } ]
                                                                            }
                                                                    )
                                                                    roster.callable
                                                                )
                                                            ]
                                                                ++ answersGuests (List.filterMap (ownProgram << .runs) roster.callable)
                                                                ++ [ Ui.Os.helper ("Or type @ in the chat: @" ++ first.name ++ " calls it in, and it joins in its own lane.") ]
                                                    )
                                                ]
                                       )
                                )
                            :: (case rules of
                                    Just (Protocol.BringOwn brought) ->
                                        let
                                            set change =
                                                ruled (Protocol.BringOwn { rules = change brought.rules })
                                        in
                                        [ Ui.Os.section "Rules for brought agents"
                                            [ Ui.Os.listing
                                                [ switch "Running code or leaving this computer"
                                                    "Tests, scripts, a push"
                                                    "Who answers"
                                                    [ ( Protocol.RunningAsksMe, "Asks me" ), ( Protocol.RunningAsksItsOwner, "Asks its owner" ), ( Protocol.RunningAllowedInLane, "Allowed in its lane" ) ]
                                                    brought.rules.running
                                                    (\running -> set (\r -> { r | running = running }))
                                                , switch (roster.project ++ "’s skills and AGENTS.md")
                                                    "From the repository; every agent here gets them"
                                                    "Project skills"
                                                    [ ( Protocol.ProjectSkillsOn, "On" ), ( Protocol.ProjectSkillsOff, "Off" ) ]
                                                    brought.rules.projectSkills
                                                    (\skills -> set (\r -> { r | projectSkills = skills }))
                                                , switch "People’s own skills"
                                                    "They travel with their agent and stay on their device"
                                                    "Own skills"
                                                    [ ( Protocol.OwnSkillsAllowed, "Allowed" ), ( Protocol.OwnSkillsNotHere, "Not here" ) ]
                                                    brought.rules.ownSkills
                                                    (\skills -> set (\r -> { r | ownSkills = skills }))
                                                , Ui.Os.Entered
                                                    { title = "Spend per person"
                                                    , detail = "Each owner’s account pays for its own agent, in tokens a day"
                                                    , label = "Spend per person"
                                                    , value = Maybe.withDefault "" (Maybe.map tokensShown brought.rules.cap)
                                                    , placeholder = "no cap"
                                                    , onInput = \typed -> set (\r -> { r | cap = tokensOf typed })
                                                    }
                                                ]
                                            , Ui.Os.helper "A brought agent always runs on its owner’s device, and its owner pays."
                                            ]
                                        ]

                                    Just Protocol.RoomAgentOnly ->
                                        []

                                    Nothing ->
                                        []
                               )
                    )
                    drawn.roster
                )

        sharing =
            case ( session.share, drawn.guest, drawn.people.sheet ) of
                ( Start.Unshared, _, _ ) ->
                    []

                ( Start.Sharing _, Just guest, _ ) ->
                    let
                        you =
                            Maybe.map .name session.here.you

                        lede =
                            Ui.Os.lede ("Bring your own agent into " ++ guest.host ++ "’s room. It thinks on this device, with your login, your skills and your memory, and your account pays. Its hands are in " ++ guest.project ++ " on " ++ guest.host ++ "’s computer, in its own lane.")

                        helperLine =
                            Ui.Os.helper ("Your login and keys never leave this device. Only the model’s tool calls go to " ++ guest.host ++ "’s computer, and their results come back. Pause or take your agent back at any time.")

                        runtimeName runtime =
                            case runtime of
                                Protocol.RuntimeCodex ->
                                    "Codex"

                                Protocol.RuntimeClaudeCode ->
                                    "Claude Code"

                        mine =
                            Maybe.andThen (\roster -> List.head (List.filterMap (\here -> if here.lane == you then broughtRow you here else Nothing) roster.here)) drawn.roster

                        terms bringing =
                            let
                                termed changed =
                                    Maybe.withDefault unshare (Maybe.map (\roster -> roster.onBring (Chats.Termed changed)) drawn.roster)

                                now =
                                    bringing.terms
                            in
                            Ui.Os.section "Your rules for your agent"
                                [ Ui.Os.listing
                                    [ switch "What it sees" "Never more than you can see" "What it sees" [ ( Protocol.SightThisChat, "This chat" ), ( Protocol.SightEveryChat, "Every chat you see" ) ] now.sight (\sight -> termed { now | sight = sight })
                                    , switch "When it joins"
                                        "A summary costs least; it reads any message it needs"
                                        "When it joins"
                                        [ ( Protocol.JoiningSummary, "A summary" ), ( Protocol.JoiningWholeChat, "The whole chat" ), ( Protocol.JoiningFromNow, "From now on" ) ]
                                        (Maybe.withDefault Protocol.JoiningSummary now.joining)
                                        (\joining -> termed { now | joining = Just joining })
                                    , switch "Requests from others"
                                        (guest.host ++ " or another agent asking yours for work")
                                        "Requests"
                                        [ ( Protocol.RequestsAskMe, "Ask me" ), ( Protocol.RequestsAllowed, "Allowed" ), ( Protocol.RequestsNotTaken, "Not taken" ) ]
                                        now.requests
                                        (\requests -> termed { now | requests = requests })
                                    , switch "Your skills"
                                        (case List.concatMap .skills (List.filter (\offer -> Just offer.runtime == Maybe.withDefault (Maybe.map .runtime (List.head bringing.offers)) (Maybe.map Just bringing.runtime)) bringing.offers) of
                                            [] ->
                                                "They stay on this device"

                                            names ->
                                                String.join ", " names
                                        )
                                        "Skills" [ ( Protocol.SkillsUsedNotShown, "Used, not shown" ), ( Protocol.SkillsShared, "Shared in the room" ), ( Protocol.SkillsOff, "Off" ) ] now.skills (\skills -> termed { now | skills = skills })
                                    , Ui.Os.Entered
                                        { title = "Spend on your account"
                                        , detail = "Tokens a day; it stops after the current call"
                                        , label = "Spend on your account"
                                        , value = tokensShown now.spend
                                        , placeholder = ""
                                        , onInput = \typed -> Maybe.withDefault (termed now) (Maybe.map (\spend -> termed { now | spend = spend }) (tokensOf typed))
                                        }
                                    ]
                                ]

                        offering bringing =
                            Ui.Os.section "On this device"
                                (case ( bringing.device, bringing.offers ) of
                                    ( Nothing, _ ) ->
                                        [ Ui.Os.paragraph [ Ui.Os.Prose "Your TeaIDE is not linked to this room yet. On your own computer, run ", Ui.Os.Mono "teaide bring", Ui.Os.Prose " with this room’s invite link, then come back here." ] ]

                                    ( Just device, [] ) ->
                                        [ Ui.Os.helper ("No agent is set up in your TeaIDE on " ++ device ++ ". Set up Codex or Claude Code there first.") ]

                                    ( Just device, offers ) ->
                                        let
                                            chosen =
                                                Maybe.withDefault (Maybe.map .runtime (List.head offers)) (Maybe.map Just bringing.runtime)
                                        in
                                        [ Ui.Os.listing
                                            (List.map
                                                (\offer ->
                                                    Ui.Os.Lined
                                                        { leader =
                                                            Ui.Os.Pictured
                                                                (Chats.markedOf
                                                                    { name = runtimeName offer.runtime
                                                                    , brand =
                                                                        case offer.runtime of
                                                                            Protocol.RuntimeCodex ->
                                                                                "openai"

                                                                            Protocol.RuntimeClaudeCode ->
                                                                                "claude"
                                                                    }
                                                                )
                                                        , title =
                                                            runtimeName offer.runtime
                                                                ++ (case offer.backing of
                                                                        Protocol.BackingClaudePlan ->
                                                                            " · your Claude plan · answers only you"

                                                                        Protocol.BackingChatgptPlan ->
                                                                            " · your ChatGPT plan · answers only you"

                                                                        Protocol.BackingProgramPlan ->
                                                                            " · your program’s own login · answers only you"

                                                                        Protocol.BackingApiKey ->
                                                                            " · your API key"
                                                                   )
                                                        , detail =
                                                            String.join " · "
                                                                ((if List.isEmpty offer.skills then
                                                                    []

                                                                  else
                                                                    [ "Skills: " ++ String.join ", " offer.skills ]
                                                                 )
                                                                    ++ Maybe.withDefault [] offer.instructions
                                                                    ++ [ "memory stays here" ]
                                                                )
                                                                ++ (if Just offer.runtime == chosen then
                                                                        " · chosen"

                                                                    else
                                                                        ""
                                                                   )
                                                        , presses =
                                                            if Just offer.runtime == chosen then
                                                                []

                                                            else
                                                                Maybe.withDefault [] (Maybe.map (\roster -> [ { weight = Ui.Os.Light, label = "Choose", onPress = roster.onBring (Chats.RuntimePicked offer.runtime) } ]) drawn.roster)
                                                        }
                                                )
                                                offers
                                            )
                                        ]
                                )

                        roomRules bringing =
                            Ui.Os.section (guest.host ++ "’s rules for this room")
                                [ Ui.Os.listing
                                    (case bringing.rules of
                                        Protocol.RoomAgentOnly ->
                                            [ Ui.Os.Lined { leader = Ui.Os.Unled, title = "This room takes only its own agent", detail = guest.host ++ " has not opened it to brought agents", presses = [] } ]

                                        Protocol.BringOwn brought ->
                                            [ Ui.Os.Lined
                                                { leader = Ui.Os.Unled
                                                , title =
                                                    case brought.rules.running of
                                                        Protocol.RunningAsksMe ->
                                                            "Running code or leaving " ++ guest.host ++ "’s computer asks " ++ guest.host

                                                        Protocol.RunningAsksItsOwner ->
                                                            "Running code or leaving " ++ guest.host ++ "’s computer asks you"

                                                        Protocol.RunningAllowedInLane ->
                                                            "Your agent may run code in its own lane"
                                                , detail = "Tests, scripts, a push"
                                                , presses = []
                                                }
                                            , Ui.Os.Lined
                                                { leader = Ui.Os.Unled
                                                , title =
                                                    case brought.rules.projectSkills of
                                                        Protocol.ProjectSkillsOn ->
                                                            guest.project ++ "’s skills and AGENTS.md apply to your agent"

                                                        Protocol.ProjectSkillsOff ->
                                                            guest.project ++ "’s skills are off for brought agents"
                                                , detail = "From the repository"
                                                , presses = []
                                                }
                                            ]
                                                ++ Maybe.withDefault [] (Maybe.map (\cap -> [ Ui.Os.Lined { leader = Ui.Os.Unled, title = "At most " ++ String.fromInt cap ++ " tokens a day per person", detail = "Your account pays; this caps it here", presses = [] } ]) brought.rules.cap)
                                    )
                                ]
                    in
                    [ Ui.Os.widgetSheet
                        { heading = "Your agent"
                        , close = unshare
                        , body =
                            case ( mine, Maybe.andThen .bringing drawn.roster ) of
                                ( Just row, _ ) ->
                                    [ lede, Ui.Os.section "Here now" [ Ui.Os.listing [ row ] ], helperLine ]

                                ( Nothing, Just bringing ) ->
                                    [ lede, offering bringing, roomRules bringing, terms bringing ]
                                        ++ (case ( bringing.rules, bringing.offers ) of
                                                ( Protocol.BringOwn _, _ :: _ ) ->
                                                    [ Ui.Os.presses
                                                        (Maybe.withDefault [ { weight = Ui.Os.Plain, label = "Not now", onPress = unshare } ]
                                                            (Maybe.map (\roster -> [ { weight = Ui.Os.Plain, label = "Not now", onPress = unshare }, { weight = Ui.Os.Lead, label = "Bring on these terms", onPress = roster.onBring Chats.Bring } ]) drawn.roster)
                                                        )
                                                    ]

                                                _ ->
                                                    [ Ui.Os.presses [ { weight = Ui.Os.Plain, label = "Not now", onPress = unshare } ] ]
                                           )
                                        ++ [ helperLine ]

                                ( Nothing, Nothing ) ->
                                    [ lede, helperLine ]
                        }
                    ]

                ( Start.Sharing tab, Nothing, Just found ) ->
                    let
                        people =
                            { label = "People", onPick = shareOn Start.PeopleTab }

                        agents =
                            { label = "Agents", onPick = shareOn (Start.AgentsTab Start.Listing) }
                    in
                    case ( tab, found.asks ) of
                        ( Start.PeopleTab, Just _ ) ->
                            [ sheetLayer found unshare ]

                        ( Start.PeopleTab, Nothing ) ->
                            [ Ui.Os.tabbedSheet { tabs = { label = "Share", before = [], picked = people, after = [ agents ] }, close = unshare, body = found.body } ]

                        ( Start.AgentsTab adding, _ ) ->
                            [ Ui.Os.tabbedSheet { tabs = { label = "Share", before = [ people ], picked = agents, after = [] }, close = unshare, body = agentsBody adding } ]

                ( Start.Sharing _, Nothing, Nothing ) ->
                    []

        peopleLayer =
            Maybe.withDefault [] (Maybe.map (\_ -> drawn.people.marker :: sharing) chatting)

        system =
            Ui.Os.system shown
                (Ui.Os.presence
                    { screen = Maybe.withDefault (Maybe.withDefault "home" (Maybe.map .key drawn.app)) (Maybe.map (\_ -> "chats") chatting)
                    , item = Maybe.andThen (\_ -> drawn.chat) chatting
                    , draft = drawn.chatDraft
                    , onGathered = \gathering -> event (Start.Gathered gathering)
                    }
                    :: peopleLayer
                    ++ accountSheet
                    ++ island
                    ++ Maybe.withDefault [] (Maybe.map (List.singleton << Ui.Os.extraBanner) reminding)
                    ++ (case ( drawn.app, session.island, steered ) of
                            ( Just _, Start.Unfolded, lead :: rest ) ->
                                [ Ui.Os.agents ( lead, rest ) ]

                            ( Just _, _, _ ) ->
                                []

                            ( Nothing, _, _ ) ->
                                Maybe.withDefault [] (Maybe.map List.singleton banner)
                       )
                )

        home =
            Ui.Os.top
                { place = drawn.place
                , extras = extrasOpen session.extra
                , mode = mode
                , looks =
                    List.map
                        (\( look, label ) ->
                            let
                                offered =
                                    { label = label, onPick = event (Start.Looked look) }
                            in
                            if look == drawn.look then
                                Ui.Os.Picked offered

                            else
                                Ui.Os.Other (Ui.Os.Choosable offered)
                        )
                        [ ( Look.Dark, "Dark" )
                        , ( Look.Light, "Light" )
                        , ( Look.Device
                          , case drawn.device of
                                Protocol.PhoneForm ->
                                    "Like this phone"

                                Protocol.TabletForm ->
                                    "Like this tablet"

                                Protocol.DesktopForm ->
                                    "Like this computer"
                          )
                        ]
                , search = { keys = drawn.searchKey, onPress = event Start.Search }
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
                , aside = drawn.account.marker :: Maybe.withDefault [] (Maybe.map (\found -> [ Ui.Os.account { badge = found.badge, onOpen = event (Start.Accounted Start.Unfolded) } ]) drawn.account.sheet)
                }
                :: [ Ui.Os.pages { page = current, onTurn = \index -> event (Start.Paged (Springboard.turned opening index)) } strip
                   , Ui.Os.dots { current = current, count = count, onPick = \index -> event (Start.Paged (Springboard.turned opening index)) }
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
                        , onSearch = event Start.Search
                        , home = { key = "home", note = "⌘Esc", name = "Home", onPick = event (Start.SwitchedTo "start") }
                        }
                    ]

                Start.Resting ->
                    []

        present =
            case session.here.others of
                [] ->
                    []

                others ->
                    let
                        ( owners, guests ) =
                            List.partition (\other -> other.seat == Ui.Os.Owner) others
                    in
                    List.map (Ui.Os.Lettered << .person) owners ++ Maybe.withDefault [] (Maybe.map (List.singleton << Ui.Os.Lettered) session.here.you) ++ List.map (Ui.Os.Lettered << .person) guests ++ drawn.agents

        appView app =
            [ Ui.Os.appBar
                { key = app.key
                , title = app.title
                , bar =
                    Maybe.withDefault
                        (if app.key == "tab:doc:store" then
                            Ui.Os.HomeOnly { search = { keys = drawn.searchKey, onPress = event Start.Search }, onHome = event Start.WentHome, extras = extrasOpen session.extra }

                         else
                            Ui.Os.Owned
                                { on = drawn.host
                                , extras = extrasOpen session.extra
                                , onBack = Maybe.map event app.back
                                , switchKey = drawn.switchKey
                                , search = { keys = drawn.searchKey, onPress = event Start.Search }
                                , working =
                                    case steered of
                                        [] ->
                                            Nothing

                                        _ :: _ ->
                                            Just
                                                { label =
                                                    case drawn.working of
                                                        0 ->
                                                            case List.length steered of
                                                                1 ->
                                                                    "1 agent"

                                                                many ->
                                                                    String.fromInt many ++ " agents"

                                                        1 ->
                                                            "1 agent working"

                                                        many ->
                                                            String.fromInt many ++ " agents working"
                                                , agents =
                                                    case session.island of
                                                        Start.Folded ->
                                                            Ui.Os.Tucked

                                                        Start.Unfolded ->
                                                            Ui.Os.Shown
                                                , onAgents =
                                                    event
                                                        (Start.Islanded
                                                            (case session.island of
                                                                Start.Folded ->
                                                                    Start.Unfolded

                                                                Start.Unfolded ->
                                                                    Start.Folded
                                                            )
                                                        )
                                                }
                                , share =
                                    Maybe.andThen
                                        (\_ ->
                                            Maybe.map
                                                (\_ ->
                                                    { people = present
                                                    , onShare = shareOn Start.PeopleTab
                                                    , onAdd = shareOn (Start.AgentsTab Start.Adding)
                                                    }
                                                )
                                                drawn.people.sheet
                                        )
                                        chatting
                                , history = drawn.history
                                , onHome = event Start.WentHome
                                , onSwitch = event (Start.Switched 1)
                                }
                        )
                        (Maybe.map (\guest -> Ui.Os.Visited { whose = guest.whose, people = present, onBring = shareOn (Start.AgentsTab Start.Adding), onLeave = guest.onLeave }) drawn.guest)
                }
            , Ui.Os.app
                { banner =
                    case ( session.island, steered ) of
                        ( Start.Unfolded, _ :: _ ) ->
                            Nothing

                        _ ->
                            banner
                , history = drawn.history
                , body = Maybe.withDefault (Ui.Os.Drawn drawn.chats) (Maybe.map Ui.Os.Slot app.surface)
                }
            ]
    in
    { screen =
    Ui.Os.screen
        { screen = shown
        , chords = drawn.chords
        , home = event Start.WentHome
        , next = event (Start.Switched 1)
        , previous = event (Start.Switched -1)
        , switched = event Start.SwitchEnded
        }
        (Maybe.withDefault home (Maybe.map appView drawn.app))
        :: switcher
        ++ Maybe.withDefault
            [ Ui.Os.indicator
                { label = Maybe.withDefault "Hold to switch apps" (Maybe.map (\_ -> "Home (hold to switch apps)") drawn.app)
                , onTap = event Start.IndicatorTapped
                , onHold = event (Start.Switched 1)
                }
            ]
            (Maybe.map (\_ -> []) drawn.guest)
    , system = system
    }
