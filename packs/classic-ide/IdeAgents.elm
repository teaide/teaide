module IdeAgents exposing (main)

{-| The Classic IDE's agent pane, the session screen's Stage (docs/design/DESIGN.md §13, The session): a goal as a session to go on with, under it the people present and the goal's agents as one row of faces, the moment that waits (an agent's question with its answers, a call for consent, or the live line of the agent at work with its thinking as it streams, folded once the turn is over) drawn large under the faces; then its history, its turns (the goal's own words, then each follow-up the person sent) with the agents of each as rows; the picked agent's thread (its rules, its steps, what it says, and what waits for the person: a question with its options, a call for consent, a change to review, a merge conflict to settle); beside it, where the canvas has room, the sessions to go on with, goals and Ask threads, with search and pins; and the composer, which follows up the goal shown. Which goal and agent are picked is the person's choice, kept by the shell (Action.Choose, Widget.choice), so everyone looking picks their own.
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
    , people : List Bus.Present
    , thinking : List Bus.Thinking
    }


type Msg
    = GotGoals (List Bus.Goal)
    | GotAgents (List Bus.Agent)
    | GotDecisions (List Bus.Decision)
    | GotTrails (List Bus.Trail)
    | GotStaged (List Bus.Staged)
    | GotSessions (List Bus.Session)
    | Searched String
    | GotPeople (List Bus.Present)
    | GotThinking (List Bus.Thinking)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { goals = [], agents = [], decisions = [], trails = [], staged = [], sessions = [], query = "", people = [], thinking = [] }, Cmd.none )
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
                    , Bus.on Bus.people GotPeople
                    , Bus.on Bus.thinking GotThinking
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

        GotPeople people ->
            ( { model | people = people }, Cmd.none )

        GotThinking thinking ->
            ( { model | thinking = thinking }, Cmd.none )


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

                estimated =
                    List.any (\agent -> agent.counted == Bus.Estimated) mine

                tokensOf agent =
                    case agent.counted of
                        Bus.Estimated ->
                            "≈" ++ compact agent.tokens

                        Bus.Reported ->
                            compact agent.tokens

                standing =
                    if goal.ended == "no-toolchain" then
                        Widget.callout Widget.Error
                            "No toolchain builds this project"
                            [ Widget.markdown goal.why ]

                    else if goal.ended == "over-budget" then
                        Widget.callout Widget.Warning
                            (if goal.tokens < goal.budget then
                                "Stopped: the next turn would pass the " ++ compact goal.budget ++ " token budget"

                             else if goal.over > 0 then
                                "Stopped: the last turn went " ++ compact goal.over ++ " past the " ++ compact goal.budget ++ " token budget"

                             else
                                "Stopped: the " ++ compact goal.budget ++ " token budget is spent"
                            )
                            [ Widget.text ("It spent " ++ compact goal.tokens ++ " of " ++ compact goal.budget ++ " tokens. Its agents stopped where they were; raise the budget and they go on with their work and their conversation.")
                            , Widget.line [ Widget.ruling (Widget.Continue goal.id), Widget.act (Open (File ".teaide/agents.json")) "Open .teaide/agents.json" ]
                            ]

                    else if String.isEmpty goal.ended && goal.budget > 0 && goal.tokens * 5 >= goal.budget * 4 then
                        Widget.callout Widget.Info
                            (String.fromInt (goal.tokens * 100 // goal.budget) ++ "% of the budget is spent")
                            [ Widget.text ("It spent " ++ compact goal.tokens ++ " of " ++ compact goal.budget ++ " tokens. At the budget its agents stop, and you can raise it to let them go on.") ]

                    else
                        Widget.none

                waits agent decision =
                    case decision.waiting of
                        Bus.Question ->
                            Widget.agentCallout agent.title Widget.Warning
                                (agent.title ++ " asks you")
                                [ Widget.text decision.title
                                , Widget.line (List.map (\option -> Widget.ruling (Widget.Answer decision.id option)) decision.options)
                                ]

                        Bus.Consent ->
                            Widget.agentCallout agent.title Widget.Warning
                                (agent.title ++ " wants to call " ++ decision.title)
                                [ Widget.line [ Widget.ruling (Widget.Allow decision.id), Widget.ruling (Widget.Deny decision.id) ] ]

                        Bus.Review ->
                            Widget.agentCallout agent.title Widget.Info
                                (agent.title ++ ": a change waits for your review")
                                [ Widget.text decision.title
                                , Widget.line [ Widget.act (Open (Review decision.id)) "Review the change", Widget.ruling (Widget.Accept decision.id) ]
                                ]

                        Bus.Conflict ->
                            Widget.agentCallout agent.title Widget.Error
                                (agent.title ++ ": merge conflict")
                                [ Widget.text decision.title
                                , Widget.line [ Widget.ruling (Widget.KeepBranch decision.id), Widget.ruling (Widget.TakeChange decision.id) ]
                                ]

                waitingFor agent =
                    List.filter (\decision -> decision.agent == agent.id) model.decisions

                diffOf agent =
                    List.head (List.reverse (List.filter (\change -> change.agent == agent.id) model.staged))

                counted change =
                    List.foldl (\file ( added, removed ) -> ( added + file.added, removed + file.removed )) ( 0, 0 ) change.files

                quiet agent =
                    case agent.state of
                        Bus.NotResponding reason ->
                            Just reason

                        _ ->
                            Nothing

                chosen =
                    List.head
                        (List.filter (\agent -> agent.state == Bus.NeedsYou) mine
                            ++ List.filter (\agent -> quiet agent /= Nothing) mine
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

                        Bus.NotResponding _ ->
                            Widget.WarningIcon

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

                failure agent =
                    Maybe.map
                        (\fault ->
                            Widget.callout Widget.Error
                                (agent.title ++ " failed")
                                [ Widget.text fault.said
                                , Widget.line
                                    (case fault.next of
                                        Bus.Retry ->
                                            [ Widget.ruling (Widget.Retry agent.id), Widget.act (Show "timeline") "Open the log" ]

                                        Bus.SetUpModel ->
                                            [ Widget.act (Palette "Set up a model") "Set up a model", Widget.act (Show "timeline") "Open the log" ]

                                        Bus.OpenLog ->
                                            [ Widget.act (Show "timeline") "Open the log", Widget.ruling (Widget.Retry agent.id) ]
                                    )
                                ]
                        )
                        (if agent.state == Bus.Failed then
                            agent.fault

                         else
                            Nothing
                        )

                unheard agent =
                    Maybe.map
                        (\reason ->
                            Widget.callout Widget.Warning
                                (agent.title ++ " is not responding")
                                [ Widget.text reason
                                , Widget.since "Last sign of life" agent.since
                                , Widget.line [ Widget.ruling (Widget.Retry agent.id), Widget.ruling (Widget.StopAgent agent.id) ]
                                ]
                        )
                        (quiet agent)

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
                            Maybe.withDefault "Failed" (Maybe.map (\fault -> "Failed: " ++ fault.said) agent.fault)

                        ( Bus.Stopped, _ ) ->
                            "Stopped"

                        ( Bus.NotResponding _, _ ) ->
                            "Not responding"

                keyOf person =
                    String.join "-" (String.words (String.toLower person.name))

                hue agent =
                    Maybe.withDefault Widget.Cyan
                        (List.head
                            (List.drop
                                (modBy 4 (Maybe.withDefault 0 (List.head (List.filterMap (\( at, other ) -> if other.id == agent.id then Just at else Nothing) (List.indexedMap Tuple.pair mine)))))
                                [ Widget.Cyan, Widget.Teal, Widget.Blue, Widget.Purple ]
                            )
                        )

                face lit agent =
                    { name = agent.title, being = Widget.Agent (hue agent), state = Just (stateIcon agent.state), detail = word agent, lit = lit }

                spotlit =
                    List.head (List.concatMap (\agent -> List.map (\decision -> ( agent, decision )) (waitingFor agent)) mine)

                moment =
                    case spotlit of
                        Just ( agent, decision ) ->
                            Widget.spotlight
                                { face = face Widget.Picked agent
                                , label =
                                    case decision.waiting of
                                        Bus.Question ->
                                            "asks you"

                                        Bus.Consent ->
                                            "wants to call a tool"

                                        Bus.Review ->
                                            "has a change for your review"

                                        Bus.Conflict ->
                                            "ran into a merge conflict"
                                , words = decision.title
                                , body =
                                    [ Widget.line
                                        (case decision.waiting of
                                            Bus.Question ->
                                                List.map (\option -> Widget.ruling (Widget.Answer decision.id option)) decision.options

                                            Bus.Consent ->
                                                [ Widget.ruling (Widget.Allow decision.id), Widget.ruling (Widget.Deny decision.id) ]

                                            Bus.Review ->
                                                [ Widget.act (Open (Review decision.id)) "Review the change", Widget.ruling (Widget.Accept decision.id) ]

                                            Bus.Conflict ->
                                                [ Widget.ruling (Widget.KeepBranch decision.id), Widget.ruling (Widget.TakeChange decision.id) ]
                                        )
                                    ]
                                }

                        Nothing ->
                            Maybe.withDefault Widget.none
                                (Maybe.map
                                    (\agent ->
                                        Widget.spotlight
                                            { face = face Widget.Picked agent
                                            , label = "is at work"
                                            , words =
                                                if String.isEmpty (activity agent) then
                                                    "Starting"

                                                else
                                                    activity agent
                                            , body =
                                                case List.filter (\turn -> turn.agent == agent.id) model.thinking of
                                                    turn :: _ ->
                                                        [ Widget.thinking { thinking = turn.thinking, said = turn.said, since = turn.since } ]

                                                    [] ->
                                                        List.map Widget.thought
                                                            (List.take 1
                                                                (List.reverse
                                                                    (List.filter (\thought -> not (String.isEmpty thought.thinking))
                                                                        (List.concatMap .thoughts (List.filter (\trail -> trail.agent == agent.id) model.trails))
                                                                    )
                                                                )
                                                            )
                                            }
                                    )
                                    (if String.isEmpty goal.ended then
                                        List.head (List.filter (\agent -> agent.state == Bus.Running || List.any (\turn -> turn.agent == agent.id) model.thinking) mine)

                                     else
                                        Nothing
                                    )
                                )

                stage =
                    Widget.faces
                        (List.map
                            (\person ->
                                { name = person.name
                                , being = Widget.Person (Widget.warmth (List.map keyOf model.people) (keyOf person))
                                , state = Nothing
                                , detail = person.role
                                , lit = Widget.Unpicked
                                }
                            )
                            model.people
                            ++ List.map
                                (\agent ->
                                    face
                                        (if Maybe.map (Tuple.first >> .id) spotlit == Just agent.id then
                                            Widget.Picked

                                         else
                                            Widget.Unpicked
                                        )
                                        agent
                                )
                                mine
                        )

                row picked agent =
                    Widget.participant
                        { name = agent.title
                        , color = hue agent
                        , state = stateIcon agent.state
                        , detail = String.join " · " (List.filter (not << String.isEmpty) [ word agent, activity agent ])
                        , meta =
                            Maybe.withDefault (tokensOf agent)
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

                        thoughts =
                            List.map Widget.thought (Maybe.withDefault [] (Maybe.map .thoughts trail))
                                ++ List.filterMap
                                    (\turn ->
                                        if turn.agent == agent.id then
                                            Just (Widget.thinking { thinking = turn.thinking, said = turn.said, since = turn.since })

                                        else
                                            Nothing
                                    )
                                    model.thinking
                    in
                    Widget.column
                        ([ live agent ]
                            ++ thoughts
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
                            ++ (if goal.target == "workspace" && not (String.isEmpty goal.made) && agent.state == Bus.Done then
                                    [ Widget.line [ Widget.act (Open (Hosted goal.made)) ("Open " ++ goal.made), Widget.ruling (Widget.PlaceWidget goal.made), Widget.ruling (Widget.PinWidget goal.made) ] ]

                                else
                                    []
                               )
                            ++ Maybe.withDefault [] (Maybe.map List.singleton (failure agent))
                            ++ [ Widget.line
                                    (case Maybe.map .next agent.fault of
                                        Just Bus.SetUpModel ->
                                            [ Widget.ruling (Widget.StopAgent agent.id), Widget.muted "A hand-off would fail the same way until a model is set up.", Widget.ruling (Widget.Unarrange goal.id) ]

                                        _ ->
                                            [ Widget.ruling (Widget.StopAgent agent.id), Widget.ruling (Widget.HandOff agent.id), Widget.ruling (Widget.Unarrange goal.id) ]
                                    )
                               ]
                        )

                turns =
                    if List.isEmpty goal.turns then
                        [ { number = 0, text = goal.text, voice = "person", at = 0 } ]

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

                taker =
                    case ( goal.target, goal.made ) of
                        ( "workspace", "" ) ->
                            "TeaIDE"

                        ( "workspace", _ ) ->
                            "Widget maker"

                        _ ->
                            "Agents"

                turnView turn =
                    let
                        agents =
                            inTurn turn.number

                        count =
                            List.length agents
                    in
                    Widget.column
                        ((case turn.voice of
                            "handoff" ->
                                [ Widget.note "Handed off to a new agent" turn.at ]

                            _ ->
                                [ Widget.said turn.text turn.at ]
                         )
                            ++ (if List.isEmpty agents then
                                    []

                                else
                                    [ Widget.turn
                                        (taker
                                            ++ (if taker == "Agents" && count > 1 then
                                                    " · " ++ String.fromInt count

                                                else
                                                    ""
                                               )
                                        )
                                        (agentRows agents :: List.filterMap unheard agents ++ List.concatMap (\agent -> List.map (waits agent) (List.filter (\decision -> Maybe.map (Tuple.second >> .id) spotlit /= Just decision.id) (waitingFor agent))) agents)
                                    ]
                               )
                            ++ List.map (\noted -> Widget.note noted.text noted.at) (List.filter (\noted -> noted.after == turn.number) goal.notes)
                        )
            in
            Widget.column
                [ Widget.column
                    ([ Widget.line
                        [ Widget.heading goal.text
                        , Widget.ruling (Widget.Tune goal.id)
                        , Widget.ruling (Widget.Pin goal.id)
                        , Widget.ruling (Widget.Rewind goal.id)
                        , Widget.ruling (Widget.StopGoal goal.id)
                        ]
                    , Widget.line
                        ([ Widget.status
                            (case ( goal.ended, List.any (\agent -> agent.state == Bus.NeedsYou) mine ) of
                                ( "", True ) ->
                                    Bus.NeedsYou

                                ( "", False ) ->
                                    Bus.Running

                                ( "done", _ ) ->
                                    Bus.Done

                                ( "failed", _ ) ->
                                    Bus.Failed

                                ( "no-toolchain", _ ) ->
                                    Bus.Failed

                                _ ->
                                    Bus.Stopped
                            )
                            ""
                         , Widget.muted
                            (String.join " · "
                                (List.filter (not << String.isEmpty)
                                    [ if goal.target == "workspace" then
                                        ""

                                      else
                                        goal.branch
                                    , String.fromInt goal.agents
                                        ++ (if goal.agents == 1 then
                                                " agent"

                                            else
                                                " agents"
                                           )
                                    ]
                                )
                            )
                         ]
                            ++ (if goal.budget > 0 then
                                    [ Widget.progress
                                        (if estimated then
                                            "≈" ++ compact spentNow ++ " of " ++ compact goal.budget ++ " · estimated"

                                         else
                                            compact spentNow ++ " of " ++ compact goal.budget
                                        )
                                        spentNow
                                        goal.budget
                                    ]

                                else
                                    []
                               )
                        )
                     ]
                        ++ Maybe.withDefault []
                            (Maybe.map
                                (\measure ->
                                    [ Widget.muted
                                        (String.join "\u{00A0}· "
                                            (List.map (String.replace " " "\u{00A0}")
                                            [ String.fromInt measure.turns
                                                ++ (if measure.turns == 1 then
                                                        " turn"

                                                    else
                                                        " turns"
                                                   )
                                            , compact measure.input ++ " in"
                                            , compact measure.cached ++ " cached (1/10 charged)"
                                            , compact measure.output ++ " out"
                                            , String.fromInt (round measure.seconds) ++ " s"
                                            ]
                                            )
                                        )
                                    ]
                                )
                                goal.measured
                            )
                    )
                , stage
                , standing
                , moment
                , Widget.column
                    (case List.reverse turns of
                        latest :: earlier ->
                            (if List.isEmpty earlier then
                                []

                             else
                                [ Widget.accordion
                                    (List.map
                                        (\turn ->
                                            ( "Turn "
                                                ++ String.fromInt (turn.number + 1)
                                                ++ " · "
                                                ++ turn.text
                                                ++ " · "
                                                ++ String.fromInt (List.length (inTurn turn.number))
                                                ++ (if List.length (inTurn turn.number) == 1 then
                                                        " agent"

                                                    else
                                                        " agents"
                                                   )
                                            , turnView turn
                                            )
                                        )
                                        (List.reverse earlier)
                                    )
                                ]
                            )
                                ++ [ turnView latest ]

                        [] ->
                            []
                    )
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

                chatRow session =
                    Widget.chat
                        { icon = Just (standingIcon session.standing)
                        , title = session.title
                        , detail =
                            if session.kind == "goal" then
                                standingWord session.standing

                            else
                                "Question · " ++ standingWord session.standing
                        , at = session.since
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
                        Widget.label label :: List.map chatRow sessions
            in
            Widget.rail "Chats"
                (Widget.column
                    ([ Widget.heading "Chats"
                     , Widget.ruling Widget.NewGoal
                     , Widget.search "Find a chat" Searched
                     ]
                        ++ (case ( matching, List.filter .pinned matching ) of
                                ( [], _ ) ->
                                    [ Widget.muted "No chat has these words." ]

                                ( _, [] ) ->
                                    List.map chatRow matching

                                ( _, pinned ) ->
                                    group "Pinned" pinned ++ group "Recent" (List.filter (not << .pinned) matching)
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
                    , Widget.choice "IdeAgents/goal"
                        latest.id
                        (( "new", Widget.column [ rail "new", Widget.column [ Widget.heading "New chat", Widget.muted "Ask for one change, in a sentence. Agents make it on a branch of their own and bring the diff back for your review; asks about TeaIDE itself change it at once." ] ] )
                            :: List.map (\goal -> ( goal.id, Widget.column [ rail goal.id, goalView goal ] )) model.goals
                        )
                    , Widget.composer "Reply…"
                    ]
            )
        )
