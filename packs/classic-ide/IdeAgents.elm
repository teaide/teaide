module IdeAgents exposing (main)

{-| The Classic IDE's agent pane: the goal with its branch, agents and budget; its agents as rows; the picked agent's thread (its rules, its steps, what it says, and what waits for the person: a question with its options, a call for consent, a change to review, a merge conflict to settle); and the composer. Which agent is picked is the person's choice, kept by the shell (Action.Choose, Widget.choice), so everyone looking picks their own.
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
    }


type Msg
    = GotGoals (List Bus.Goal)
    | GotAgents (List Bus.Agent)
    | GotDecisions (List Bus.Decision)
    | GotTrails (List Bus.Trail)
    | GotStaged (List Bus.Staged)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { goals = [], agents = [], decisions = [], trails = [], staged = [] }, Cmd.none )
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

                row agent =
                    Widget.row
                        { icon = Just (stateIcon agent.state)
                        , title = agent.title
                        , detail = activity agent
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
                        , pick =
                            if Maybe.map .id chosen == Just agent.id then
                                Widget.Picked

                            else
                                Widget.Unpicked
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
                        ([ Widget.label agent.title, live agent ]
                            ++ (if List.isEmpty rules then
                                    []

                                else
                                    [ Widget.row { icon = Just Widget.RuleIcon, title = String.join " · " rules, detail = "", meta = "", pick = Widget.Unpicked, run = Nothing } ]
                               )
                            ++ List.map (\step -> Widget.row { icon = Just Widget.CheckIcon, title = step, detail = "", meta = "", pick = Widget.Unpicked, run = Nothing }) (List.take 6 steps)
                            ++ (if String.isEmpty said || List.member said (List.take 6 steps ++ List.map .title (waitingFor agent)) then
                                    []

                                else
                                    [ Widget.text said ]
                               )
                            ++ List.map waits (waitingFor agent)
                            ++ [ Widget.line [ Widget.ruling (Widget.StopAgent agent.id) ] ]
                        )
            in
            Widget.column
                [ Widget.column
                    [ Widget.label goal.text
                    , Widget.muted
                        (String.join " · "
                            (List.filter (not << String.isEmpty)
                                [ goal.branch
                                , String.fromInt goal.agents
                                    ++ (if goal.agents == 1 then
                                            " agent"

                                        else
                                            " agents"
                                       )
                                , compact goal.tokens
                                    ++ (if goal.budget > 0 then
                                            " of " ++ compact goal.budget ++ " tokens"

                                        else
                                            " tokens"
                                       )
                                ]
                            )
                        )
                    , if goal.budget > 0 then
                        Widget.gauge goal.tokens goal.budget

                      else
                        Widget.none
                    , Widget.line [ Widget.ruling (Widget.StopGoal goal.id) ]
                    ]
                , standing
                , Widget.column (List.map row mine)
                , Widget.choice "IdeAgents/agent" (Maybe.withDefault "" (Maybe.map .id chosen)) (List.map (\agent -> ( agent.id, thread agent )) mine)
                ]

        running =
            List.filter (\agent -> agent.state == Bus.Running) model.agents

        asking =
            List.filter (\decision -> decision.waiting /= Bus.Review) model.decisions

        summary =
            Widget.column
                [ Widget.tonedStat Widget.Normal "running" (String.fromInt (List.length running))
                , Widget.tonedStat (if List.isEmpty asking then Widget.Normal else Widget.Attention) "need you" (String.fromInt (List.length asking))
                , if List.isEmpty model.goals then
                    Widget.muted "No goal yet: give the agents one"

                  else
                    Widget.none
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
                    , Widget.column [ Widget.label "Give the agents a goal", Widget.muted "Say what should change; a planner splits it and agents work on it in their own worktrees. Their questions and diffs come here and to the review queue." ]
                    , Widget.composer "Ask, or give the agents a goal. @ adds context."
                    ]

                Just latest ->
                    [ Widget.paneBar
                        [ Widget.iconButton Widget.ChartIcon "Open the agents board" (Show "board")
                        , Widget.iconButton Widget.HistoryIcon "Ask threads" (Show "threads")
                        , Widget.iconButton Widget.CompareIcon "Review layout" (Switch "Review")
                        ]
                    , Widget.choice "IdeAgents/goal" latest.id (List.map (\goal -> ( goal.id, goalView goal )) model.goals)
                    , Widget.composer "Ask, or give the agents a goal. @ adds context."
                    ]
            )
        )
