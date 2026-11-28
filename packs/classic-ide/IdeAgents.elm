module IdeAgents exposing (main)

{-| The Classic IDE's agent pane: a goal as a session to go on with, its turns (the goal's own words, then each follow-up the person sent) with the agents of each as rows; the picked agent's thread (its rules, its steps, what it says, and what waits for the person: a question with its options, a call for consent, a change to review, a merge conflict to settle); beside it, where the canvas has room, the sessions to go on with, goals and Ask threads, with search and pins; and the composer, which follows up the goal shown. Which goal and agent are picked is the person's choice, kept by the shell (Action.Choose, Widget.choice), so everyone looking picks their own.
-}

import Action exposing (Action(..), Ref(..))
import Bus
import Live
import Widget


type alias Model =
    { goals : List Bus.Goal
    , agents : List Bus.Agent
    , decisions : List Bus.Decision
    , trails : List Bus.Trail
    , staged : List Bus.Staged
    , sessions : List Bus.Session
    , query : String
    }


type Msg
    = GotGoals (List Bus.Goal)
    | GotAgents (List Bus.Agent)
    | GotDecisions (List Bus.Decision)
    | GotTrails (List Bus.Trail)
    | GotStaged (List Bus.Staged)
    | GotSessions (List Bus.Session)
    | Searched String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { goals = [], agents = [], decisions = [], trails = [], staged = [], sessions = [], query = "" }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \_ ->
                Sub.batch
                    [ Bus.on Bus.goals GotGoals
                    , Bus.on Bus.agents GotAgents
                    , Bus.on Bus.decisions GotDecisions
                    , Bus.on Bus.trails GotTrails
                    , Bus.on Bus.staged GotStaged
                    , Bus.on Bus.sessions GotSessions
                    ]
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotGoals goals ->
            ( { model | goals = goals }, Cmd.none )

        GotAgents agents ->
            ( { model | agents = agents }, Cmd.none )

        GotDecisions decisions ->
            ( { model | decisions = decisions }, Cmd.none )

        GotTrails trails ->
            ( { model | trails = trails }, Cmd.none )

        GotStaged staged ->
            ( { model | staged = staged }, Cmd.none )

        GotSessions sessions ->
            ( { model | sessions = sessions }, Cmd.none )

        Searched query ->
            ( { model | query = query }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        goalView goal =
            let
                mine =
                    List.filter (\agent -> agent.goal == goal.id) model.agents

                compact count =
                    if count >= 1000000 then
                        String.fromInt (count // 1000000) ++ "." ++ String.fromInt (modBy 10 (count // 100000)) ++ "M"

                    else if count >= 100000 then
                        String.fromInt (count // 1000) ++ "k"

                    else if count >= 1000 then
                        String.fromInt (count // 1000) ++ "." ++ String.fromInt (modBy 10 (count // 100)) ++ "k"

                    else
                        String.fromInt count

                standing =
                    if goal.ended == "over-budget" then
                        Widget.callout Widget.Warning
                            ("Stopped: the " ++ compact goal.budget ++ " token budget is spent")
                            [ Widget.text ("It spent " ++ compact goal.tokens ++ " tokens. Its agents stopped where they were; raise the budget and they go on with their work and their conversation.")
                            , Widget.line [ Widget.ruling (Widget.Continue goal.id), Widget.act (Open (File ".teaide/agents.json")) "Open .teaide/agents.json" ]
                            ]

                    else if String.isEmpty goal.ended && goal.budget > 0 && goal.tokens * 5 >= goal.budget * 4 then
                        Widget.callout Widget.Info
                            (String.fromInt (goal.tokens * 100 // goal.budget) ++ "% of the budget is spent")
                            [ Widget.text ("It spent " ++ compact goal.tokens ++ " of " ++ compact goal.budget ++ " tokens. At the budget its agents stop, and you can raise it to let them go on.") ]

                    else
                        Widget.none

                waitingFor agent =
                    List.filter (\decision -> decision.agent == agent.id) model.decisions

                diffOf agent =
                    List.head (List.reverse (List.filter (\change -> change.agent == agent.id) model.staged))

                counted change =
                    List.foldl (\file ( added, removed ) -> ( added + file.added, removed + file.removed )) ( 0, 0 ) change.files

                chosen =
                    List.head
                        (List.filter (\agent -> agent.state == Bus.NeedsYou) mine
                            ++ List.filter (\agent -> agent.state == Bus.Running) mine
                            ++ List.reverse mine
                        )

                stateIcon state =
                    case state of
                        Bus.Running ->
                            Widget.RunningIcon

                        Bus.Queued ->
                            Widget.NotRunIcon

                        Bus.Done ->
                            Widget.SuccessIcon

                        Bus.NeedsYou ->
                            Widget.AttentionIcon

                        Bus.Failed ->
                            Widget.FailureIcon

                        Bus.Stopped ->
                            Widget.SkippedIcon

                activity agent =
                    if agent.state == Bus.Running || agent.state == Bus.Queued then
                        String.join " · "
                            (List.filter (not << String.isEmpty)
                                [ case agent.reading of
                                    first :: rest ->
                                        "Reading "
                                            ++ first
                                            ++ (if List.isEmpty rest then
                                                    ""

                                                else
                                                    " and " ++ String.fromInt (List.length rest) ++ " more"
                                               )

                                    [] ->
                                        agent.doing
                                , if agent.turns > 0 then
                                    "turn " ++ String.fromInt (agent.turns + 1)

                                  else
                                    ""
                                ]
                            )

                    else
                        ""

                live agent =
                    if agent.state == Bus.Running || agent.state == Bus.Queued then
                        Widget.since
                            (let
                                said =
                                    activity agent
                             in
                             if String.isEmpty said then
                                "Starting"

                             else
                                said
                            )
                            agent.since

                    else
                        Widget.none

                word agent =
                    case ( agent.state, diffOf agent ) of
                        ( Bus.NeedsYou, Just _ ) ->
                            "To review"

                        ( Bus.Running, _ ) ->
                            "Running"

                        ( Bus.Queued, _ ) ->
                            "Queued"

                        ( Bus.Done, _ ) ->
                            "Done"

                        ( Bus.NeedsYou, Nothing ) ->
                            "Needs you"

                        ( Bus.Failed, _ ) ->
                            "Failed"

                        ( Bus.Stopped, _ ) ->
                            "Stopped"

                row picked agent =
                    Widget.row
                        { icon = Just (stateIcon agent.state)
                        , title = agent.title
                        , detail = String.join " · " (List.filter (not << String.isEmpty) [ word agent, activity agent ])
                        , meta =
                            Maybe.withDefault (compact agent.tokens)
                                (Maybe.map
                                    (\change ->
                                        let
                                            ( added, removed ) =
                                                counted change
                                        in
                                        "+" ++ String.fromInt added ++ " −" ++ String.fromInt removed
                                    )
                                    (diffOf agent)
                                )
                        , pick = picked
                        , run = Just (Choose "IdeAgents/agent" agent.id)
                        }

                thread agent =
                    let
                        trail =
                            List.head (List.filter (\found -> found.agent == agent.id) model.trails)

                        steps =
                            Maybe.withDefault [] (Maybe.map .steps trail)

                        said =
                            case Maybe.map .summary trail of
                                Just summary ->
                                    if String.isEmpty summary then
                                        Maybe.withDefault "" (List.head (List.reverse steps))

                                    else
                                        summary

                                Nothing ->
                                    agent.doing

                        rules =
                            Maybe.withDefault [] (Maybe.map .rules trail)

                        needed =
                            let
                                prefix =
                                    "This widget needs an integration first: "
                            in
                            if String.startsWith prefix said then
                                List.head (String.split ". Add one" (String.dropLeft (String.length prefix) said))

                            else
                                Nothing

                        waits decision =
                            case decision.waiting of
                                Bus.Question ->
                                    Widget.callout Widget.Warning
                                        "Waiting for your answer"
                                        [ Widget.text decision.title
                                        , Widget.line (List.map (\option -> Widget.ruling (Widget.Answer decision.id option)) decision.options)
                                        ]

                                Bus.Consent ->
                                    Widget.callout Widget.Warning
                                        ("Wants to call " ++ decision.title)
                                        [ Widget.line [ Widget.ruling (Widget.Allow decision.id), Widget.ruling (Widget.Deny decision.id) ] ]

                                Bus.Review ->
                                    Widget.callout Widget.Info
                                        "A change waits for your review"
                                        [ Widget.text decision.title
                                        , Widget.line [ Widget.act (Open (Review decision.id)) "Review the change", Widget.ruling (Widget.Accept decision.id) ]
                                        ]

                                Bus.Conflict ->
                                    Widget.callout Widget.Error
                                        "Merge conflict"
                                        [ Widget.text decision.title
                                        , Widget.line [ Widget.ruling (Widget.KeepBranch decision.id), Widget.ruling (Widget.TakeChange decision.id) ]
                                        ]
                    in
                    Widget.column
                        ([ live agent ]
                            ++ (if List.isEmpty rules then
                                    []

                                else
                                    [ Widget.row { icon = Just Widget.RuleIcon, title = String.join " · " rules, detail = "", meta = "", pick = Widget.Unpicked, run = Nothing } ]
                               )
                            ++ List.map (\step -> Widget.row { icon = Just Widget.CheckIcon, title = step, detail = "", meta = "", pick = Widget.Unpicked, run = Nothing }) (List.take 6 steps)
                            ++ (case ( needed, String.isEmpty said || List.member said (List.take 6 steps ++ List.map .title (waitingFor agent)) ) of
                                    ( Just integration, _ ) ->
                                        [ Widget.callout Widget.Info
                                            ("This widget needs " ++ integration)
                                            [ Widget.text "Nothing was written to the project. Turn the integration on, then ask for the widget again."
                                            , Widget.line [ Widget.act (Show "integrations") "Open Integrations" ]
                                            ]
                                        ]

                                    ( Nothing, True ) ->
                                        []

                                    ( Nothing, False ) ->
                                        [ Widget.markdown said ]
                               )
                            ++ List.map waits (waitingFor agent)
                            ++ (case ( goal.target, String.indexes " is in " said ) of
                                    ( "workspace", at :: _ ) ->
                                        [ Widget.line [ Widget.act (Open (Hosted (String.left at said))) ("Open " ++ String.left at said) ] ]

                                    _ ->
                                        []
                               )
                            ++ [ Widget.line [ Widget.ruling (Widget.StopAgent agent.id), Widget.ruling (Widget.HandOff agent.id) ] ]
                        )

                turns =
                    if List.isEmpty goal.turns then
                        [ { number = 0, text = goal.text } ]

                    else
                        goal.turns

                latestTurn =
                    List.foldl (\turn _ -> turn.number) 0 turns

                inTurn number =
                    List.filter (\agent -> agent.turn == number) mine

                spentNow =
                    List.foldl (\agent sum -> sum + agent.tokens) 0 (inTurn latestTurn)

                agentRows agents =
                    Widget.column
                        (List.map
                            (\agent ->
                                Widget.choice "IdeAgents/agent"
                                    (Maybe.withDefault "" (Maybe.map .id chosen))
                                    (List.map
                                        (\other ->
                                            ( other.id
                                            , if other.id == agent.id then
                                                Widget.column [ row Widget.Picked agent, thread agent ]

                                              else
                                                row Widget.Unpicked agent
                                            )
                                        )
                                        mine
                                    )
                            )
                            agents
                        )

                turnView turn =
                    if turn.number == 0 then
                        agentRows (inTurn 0)

                    else
                        Widget.column
                            [ Widget.column [ Widget.muted "You followed up", Widget.markdown turn.text ]
                            , agentRows (inTurn turn.number)
                            ]
            in
            Widget.column
                [ Widget.column
                    [ Widget.line
                        [ Widget.heading goal.text
                        , Widget.status
                            (case ( goal.ended, List.any (\agent -> agent.state == Bus.NeedsYou) mine ) of
                                ( "", True ) ->
                                    Bus.NeedsYou

                                ( "", False ) ->
                                    Bus.Running

                                ( "done", _ ) ->
                                    Bus.Done

                                ( "failed", _ ) ->
                                    Bus.Failed

                                _ ->
                                    Bus.Stopped
                            )
                            ""
                        , Widget.ruling (Widget.Tune goal.id)
                        , Widget.ruling (Widget.Pin goal.id)
                        , Widget.ruling (Widget.Rewind goal.id)
                        , Widget.ruling (Widget.StopGoal goal.id)
                        ]
                    , Widget.muted
                        (String.join " · "
                            (List.filter (not << String.isEmpty)
                                [ goal.branch
                                , if List.length turns > 1 then
                                    String.fromInt (List.length turns - 1)
                                        ++ (if List.length turns == 2 then
                                                " follow-up"

                                            else
                                                " follow-ups"
                                           )

                                  else
                                    ""
                                , String.fromInt goal.agents
                                    ++ (if goal.agents == 1 then
                                            " agent"

                                        else
                                            " agents"
                                       )
                                ]
                            )
                        )
                    , if goal.budget > 0 then
                        Widget.progress (compact spentNow ++ " of " ++ compact goal.budget ++ " tokens") spentNow goal.budget

                      else
                        Widget.muted (compact spentNow ++ " tokens")
                    ]
                , standing
                , Widget.column (List.map turnView turns)
                ]

        rail current =
            let
                words =
                    String.words (String.toLower model.query)

                matching =
                    List.filter (\session -> List.all (\word -> String.contains word (String.toLower session.title)) words) model.sessions

                standingIcon standing =
                    case standing of
                        "running" ->
                            Widget.RunningIcon

                        "needs-you" ->
                            Widget.AttentionIcon

                        "done" ->
                            Widget.SuccessIcon

                        "failed" ->
                            Widget.FailureIcon

                        _ ->
                            Widget.SkippedIcon

                standingWord standing =
                    case standing of
                        "running" ->
                            "Running"

                        "needs-you" ->
                            "Needs you"

                        "done" ->
                            "Done"

                        "failed" ->
                            "Failed"

                        _ ->
                            "Stopped"

                sessionRow session =
                    Widget.row
                        { icon = Just (standingIcon session.standing)
                        , title = session.title
                        , detail =
                            String.join " · "
                                (if session.kind == "goal" then
                                    [ "Goal"
                                    , standingWord session.standing
                                    ]
                                        ++ (if session.turns > 2 then
                                                [ String.fromInt (session.turns - 1) ++ " follow-ups" ]

                                            else if session.turns == 2 then
                                                [ "1 follow-up" ]

                                            else
                                                []
                                           )

                                 else
                                    [ "Ask", standingWord session.standing ]
                                )
                        , meta = ""
                        , pick =
                            if session.kind == "goal" && session.id == current then
                                Widget.Picked

                            else
                                Widget.Unpicked
                        , run =
                            Just
                                (if session.kind == "goal" then
                                    Choose "IdeAgents/goal" session.id

                                 else
                                    Open (Thread session.id)
                                )
                        }

                group label sessions =
                    if List.isEmpty sessions then
                        []

                    else
                        Widget.label label :: List.map sessionRow sessions
            in
            Widget.rail "Sessions"
                (Widget.column
                    ([ Widget.label "Sessions"
                     , Widget.search "Find a session" Searched
                     ]
                        ++ (if List.isEmpty matching then
                                [ Widget.muted "No session has these words." ]

                            else
                                group "Pinned" (List.filter .pinned matching) ++ group "Recent" (List.filter (not << .pinned) matching)
                           )
                    )
                )

        running =
            List.filter (\agent -> agent.state == Bus.Running) model.agents

        asking =
            List.filter (\decision -> decision.waiting /= Bus.Review) model.decisions

        summary =
            case model.goals of
                [] ->
                    Widget.column [ Widget.label "No goal yet", Widget.muted "Write a goal" ]

                _ ->
                    Widget.column
                        [ Widget.tonedStat Widget.Normal "running" (String.fromInt (List.length running))
                        , Widget.tonedStat (if List.isEmpty asking then Widget.Normal else Widget.Attention) "need you" (String.fromInt (List.length asking))
                        ]

        latestFrames =
            List.map (\goal -> Widget.column [ Widget.label goal.text, Widget.muted (goal.branch ++ " · " ++ String.fromInt goal.agents ++ " agents") ]) (List.take 2 (List.reverse model.goals))
                ++ List.map (\decision -> Widget.column [ Widget.label "Needs you", Widget.text decision.title ]) (List.take 2 asking)

        doing =
            Widget.column (List.map (\agent -> Widget.muted agent.doing) (List.take 3 (List.filter (\agent -> not (String.isEmpty agent.doing)) running)))

        tiled body =
            Widget.liveTile
                { badge =
                    if List.isEmpty asking then
                        Nothing

                    else
                        Just (List.length asking)
                , faces =
                    [ ( Widget.Medium, summary :: latestFrames )
                    , ( Widget.Wide, summary :: latestFrames )
                    , ( Widget.Large, [ Widget.column (summary :: latestFrames ++ [ doing ]) ] )
                    ]
                }
                body
    in
    tiled
        (Widget.column
            (case List.head (List.reverse model.goals) of
                Nothing ->
                    [ Widget.paneBar [ Widget.iconButton Widget.ChartIcon "Open the agents board" (Show "board"), Widget.iconButton Widget.HistoryIcon "Ask threads" (Show "threads") ]
                    , Widget.column [ Widget.label "Give the agents a goal", Widget.muted "Agents work on branches of their own and bring their questions and changes back to you; nothing lands without your review." ]
                    , Widget.composer "What should change?"
                    ]

                Just latest ->
                    [ Widget.paneBar
                        [ Widget.iconButton Widget.ChartIcon "Open the agents board" (Show "board")
                        , Widget.iconButton Widget.HistoryIcon "Ask threads" (Show "threads")
                        , Widget.iconButton Widget.CompareIcon "Review layout" (Switch "Review")
                        ]
                    , Widget.choice "IdeAgents/goal" latest.id (List.map (\goal -> ( goal.id, Widget.column [ rail goal.id, goalView goal ] )) model.goals)
                    , Widget.composer "Follow up on this goal, or start with @name for one agent; ⌘N starts a new goal"
                    ]
            )
        )
