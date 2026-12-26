module Agents exposing (Event(..), canvas, grouped, modelFaultText, modelNotice)

import Board exposing (Agent, Course(..), Diff, Goal, Pending(..), Phase(..))
import Composer
import Dict exposing (Dict)
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Json.Encode as Encode
import Protocol exposing (AgentId, ConsentCall(..), ConsentId, DecisionId, DiffId, GoalId, Grant(..))
import Widget exposing (State(..))
import Ui.Content
import Ui.Products


{-| What the person did on the agents board.
-}
type Event
    = Answered DecisionId String
    | Opened Pending
    | Accepted DiffId
    | Consented ConsentId Grant
    | StoppedGoal GoalId
    | RaisedGoal GoalId
    | StoppedAgent AgentId
    | RetriedAgent AgentId


canvas : List Goal -> Dict String Agent -> Dict String Diff -> Dict String Board.Decision -> Dict String Board.Consent -> Dict String Board.Conflict -> List Pending -> Html Event
canvas goals agents diffs decisions consents conflicts order =
    let
        board =
            { last = 0, goals = goals, agents = agents, tokens = 0, diffs = diffs, decisions = decisions, consents = consents, conflicts = conflicts, proposals = Dict.empty, pulls = Dict.empty, reviews = Dict.empty, accesses = Dict.empty, owed = Dict.empty, order = order, hosted = Dict.empty, hostedOrder = [], packs = Dict.empty, shots = [], pins = [], wheels = Dict.empty, made = Dict.empty, appearing = Dict.empty, inChats = Dict.empty, outOfBar = [], openers = [] }

        courseOf goalId =
            List.head
                (List.filterMap
                    (\goal ->
                        if Protocol.goalIdToString goal.id == Protocol.goalIdToString goalId then
                            Just goal.course

                        else
                            Nothing
                    )
                    goals
                )

        stopAgent agent =
            case ( agent.phase, courseOf agent.goal ) of
                ( Spawned, Just (Launched _) ) ->
                    [ button "ghost" "Stop" (StoppedAgent agent.id) ]

                ( Working _, Just (Launched _) ) ->
                    [ button "ghost" "Stop" (StoppedAgent agent.id) ]

                _ ->
                    []

        goalKey goal =
            "g-" ++ Protocol.goalIdToString goal

        agentKey agent =
            "a-" ++ Protocol.agentIdToString agent

        tile key goal kind body =
            ( key
            , Html.div [ attribute "slot" ("node-" ++ key), attribute "data-goal" (Protocol.goalIdToString goal), class ("cds--tile node " ++ kind), id key ]
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-3" ] body ]
            )

        title text =
            Html.p [ class "cds--type-heading-compact-01" ] [ Html.text text ]

        detail tone text =
            Html.p [ class ("cds--type-body-compact-01 " ++ tone) ] [ Html.text text ]

        ruled agent =
            case List.filter (\rule -> rule.fit /= Protocol.LeftOut) agent.rules of
                [] ->
                    Html.text ""

                given ->
                    Ui.Content.tooltip Ui.Content.Above
                        { key = "rules-" ++ agentKey agent.id, label = "Project rules this agent was given" }
                        (\described ->
                            Html.div [ class "cds--stack-horizontal cds--stack-scale-2 tone-muted node-rules", described ]
                                [ Widget.icon "rule" [], Html.span [ class "cds--type-label-01" ] [ Html.text (String.join " · " (List.map .path given)) ] ]
                        )

        spent agent =
            Html.div [ class "cds--stack-vertical cds--stack-scale-2" ]
                [ ruled agent
                , footing agent
                ]

        footing agent =
            Html.div [ class "cds--stack-horizontal cds--stack-scale-3 node-foot" ]
                (Html.p [ class "cds--type-label-01 tone-muted" ]
                    [ Html.text
                        (grouped agent.tokens
                            ++ " tokens"
                            ++ (if List.isEmpty agent.touched then
                                    ""

                                else
                                    " · " ++ counting (List.length agent.touched) "file"
                               )
                        )
                    ]
                    :: stopAgent agent
                )

        button kind label event =
            Html.node "cds-button" [ attribute "kind" kind, attribute "size" "sm", Html.Events.onClick event ] [ Html.text label ]

        agentNode agent =
            case Board.pendingFor agent.id board of
                (Question decision) :: _ ->
                    tile (agentKey agent.id) agent.goal
                        "agent needs-you"
                        [ Widget.statusTag NeedsYou (Widget.stateWord NeedsYou)
                        , title agent.task
                        , detail "" decision.question
                        , Html.div [ class "cds--stack-vertical cds--stack-scale-2 node-choices" ]
                            (List.map (\option -> button "tertiary" option (Answered decision.id option)) decision.options)
                        , spent agent
                        ]

                (Review diff) :: _ ->
                    tile (agentKey agent.id) agent.goal
                        "agent needs-you"
                        [ Widget.statusTag NeedsYou (Widget.stateWord NeedsYou)
                        , title agent.task
                        , detail "" ("Diff: " ++ diff.claim)
                        , Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ]
                            [ button "tertiary" "Accept" (Accepted diff.id)
                            , button "ghost" "Review" (Opened (Review diff))
                            ]
                        , spent agent
                        ]

                (Permission consent) :: _ ->
                    tile (agentKey agent.id) agent.goal
                        "agent needs-you"
                        [ Widget.statusTag NeedsYou (Widget.stateWord NeedsYou)
                        , title agent.task
                        , detail ""
                            (case consent.call of
                                IntegrationCall call ->
                                    "Wants to call " ++ call.integration ++ "." ++ call.tool

                                CommandCall call ->
                                    "Wants to run " ++ call.title

                                TeagentQuestion asked ->
                                    asked.question

                                AppRights app ->
                                    app.title ++ " asks for its rights"

                                AppInstall app ->
                                    Board.installTitle app

                                ToolchainSwitch toolchain ->
                                    "Use opam switch " ++ toolchain.switch ++ "?"

                                MicrophoneCall _ ->
                                    "Use your microphone?"

                                CommandProposal proposal ->
                                    "Wants to add the command " ++ proposal.title
                            )
                        , Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ]
                            [ button "tertiary" "Allow once" (Consented consent.id Once)
                            , button "ghost" "Review" (Opened (Permission consent))
                            ]
                        , spent agent
                        ]

                (Clash conflict) :: _ ->
                    tile (agentKey agent.id) agent.goal
                        "agent needs-you"
                        [ Widget.statusTag NeedsYou (Widget.stateWord NeedsYou)
                        , title agent.task
                        , detail "" ("Merge conflict in " ++ String.join ", " conflict.files)
                        , button "ghost" "Review" (Opened (Clash conflict))
                        , spent agent
                        ]

                (Proposed proposal) :: _ ->
                    tile (agentKey agent.id) agent.goal
                        "agent needs-you"
                        [ Widget.statusTag NeedsYou (Widget.stateWord NeedsYou)
                        , title agent.task
                        , detail "" ("A workspace change to " ++ proposal.path)
                        , button "ghost" "Review" (Opened (Proposed proposal))
                        , spent agent
                        ]

                (Requested access) :: _ ->
                    tile (agentKey agent.id) agent.goal
                        "agent needs-you"
                        [ Widget.statusTag NeedsYou (Widget.stateWord NeedsYou)
                        , title agent.task
                        , detail "" (access.name ++ " asks for access to " ++ access.capability)
                        , button "ghost" "Review" (Opened (Requested access))
                        , spent agent
                        ]

                _ ->
                    case ( agent.silence, agent.phase ) of
                        ( Board.Unheard waiting, Spawned ) ->
                            unheard agent waiting

                        ( Board.Unheard waiting, Working _ ) ->
                            unheard agent waiting

                        _ ->
                            heard agent

        unheard agent waiting =
            tile (agentKey agent.id) agent.goal
                "agent needs-you"
                [ Widget.statusTag NeedsYou "Not responding"
                , title agent.task
                , detail ""
                    (case waiting of
                        Protocol.AwaitingModel ->
                            "It asked the model and no reply came."

                        Protocol.AwaitingTool called ->
                            "It called " ++ called.tool ++ " and no answer came."

                        Protocol.OwnWork ->
                            "No model call or tool of it is open, and it did nothing."
                    )
                , Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ]
                    [ button "tertiary" "Retry the turn" (RetriedAgent agent.id)
                    , button "ghost" "Stop" (StoppedAgent agent.id)
                    ]
                , spent agent
                ]

        heard agent =
                    tile (agentKey agent.id) agent.goal
                        "agent"
                        [ Widget.statusTag (phaseState agent.phase) (Widget.stateWord (phaseState agent.phase))
                        , title agent.task
                        , detail "tone-muted"
                            (case agent.phase of
                                Spawned ->
                                    "Waiting to start"

                                Working working ->
                                    "Step " ++ String.fromInt working.step ++ " · " ++ working.doing

                                Finished summary ->
                                    case String.split "```" summary of
                                        prose :: _ :: _ ->
                                            if String.isEmpty (String.trim prose) then
                                                summary

                                            else
                                                String.trim prose

                                        _ ->
                                            summary

                                Board.Failed reason ->
                                    reason

                                Faulted fault ->
                                    faultText fault

                                Board.Stopped cause ->
                                    stopText cause
                            )
                        , spent agent
                        ]

        nodes =
            List.concatMap
                (\goal ->
                    let
                        mine =
                            Board.agentsOf goal board
                    in
                    let
                        tokens =
                            List.foldl (\agent sum -> sum + agent.tokens) 0 mine

                        budget limit =
                            Widget.view (Widget.Gauge { label = grouped tokens ++ " of " ++ grouped limit ++ " tokens", value = toFloat tokens, max = toFloat limit })

                        branch name =
                            Html.div [ class "cds--stack-horizontal cds--stack-scale-2 tone-muted" ]
                                [ Widget.icon "branch" [], Html.span [ class "cds--type-label-01" ] [ Html.text (name ++ " · " ++ counting goal.merged "merge") ] ]
                    in
                    tile (goalKey goal.id) goal.id
                        "goal"
                        (Html.div [ class "cds--stack-horizontal cds--stack-scale-2 tone-muted" ]
                            [ Widget.icon "flag" [], Html.span [ class "cds--type-label-01" ] [ Html.text "Goal" ] ]
                            :: Html.p [ class "cds--type-heading-compact-02" ] [ Html.text goal.text ]
                            :: (if List.isEmpty goal.context then
                                    Html.text ""

                                else
                                    Ui.Content.tooltip Ui.Content.Above
                                        { key = "context-" ++ goalKey goal.id, label = "Context the goal was given" }
                                        (\described ->
                                            Html.div [ class "cds--stack-horizontal cds--stack-scale-2 tone-muted node-context", described ]
                                                [ Widget.icon "document" [], Html.span [ class "cds--type-label-01" ] [ Html.text (String.join " · " (List.map (\item -> Composer.sourceLabel item.source) goal.context)) ] ]
                                        )
                               )
                            :: (case goal.course of
                                    Written ->
                                        [ Html.p [ class "cds--type-label-01 tone-muted" ] [ Html.text (counting (List.length mine) "agent") ] ]

                                    Launched launched ->
                                        [ budget launched.budget
                                        , branch launched.branch
                                        , Html.node "cds-button"
                                            [ attribute "kind" "danger-tertiary", attribute "size" "sm", class "goal-stop", Html.Events.onClick (StoppedGoal goal.id) ]
                                            [ Html.text "Stop goal", Widget.icon "stop--filled" [ attribute "slot" "icon" ] ]
                                        ]

                                    Ended launched ending ->
                                        [ budget launched.budget
                                        , branch launched.branch
                                        , Widget.statusTag (endingState ending) (endingText ending)
                                        , case ending of
                                            Protocol.OverBudget _ ->
                                                Html.node "cds-button"
                                                    [ attribute "kind" "primary", attribute "size" "sm", class "goal-raise", Html.Events.onClick (RaisedGoal goal.id) ]
                                                    [ Html.text "Raise budget and continue" ]

                                            _ ->
                                                Html.text ""
                                        ]
                               )
                        )
                        :: List.map agentNode mine
                )
                goals

        edges =
            List.concatMap
                (\goal ->
                    List.map (\agent -> ( Maybe.withDefault (goalKey goal.id) (Maybe.map agentKey agent.parent), agentKey agent.id ))
                        (Board.agentsOf goal board)
                )
                goals
    in
    if List.isEmpty goals then
        Html.div [ class "board-empty" ]
            [ Html.node "clabs-empty-state"
                [ Ui.Products.emptyTitle "Give the agents a goal"
                , attribute "subtitle" "Type what you want done in the command bar above and press Enter. Agents plan it, work in parallel and bring their diffs and questions here for your review."
                , attribute "kind" "noData"
                , attribute "size" "lg"
                ]
                []
            ]

    else
        Html.Keyed.node "x-canvas"
            [ class "canvas"
            , id "canvas"
            , attribute "minimap" ""
            , property "scene"
                (Encode.object
                    [ ( "stamp", Encode.string (String.join " " (List.map Tuple.first nodes) ++ "/" ++ String.join " " (List.map (\( from, to ) -> from ++ ">" ++ to) edges)) )
                    , ( "nodes"
                      , Encode.list
                        (\( key, _ ) ->
                            Encode.object
                                [ ( "id", Encode.string key )
                                , ( "width", Encode.int 320 )
                                , ( "height"
                                  , Encode.int
                                        (if String.startsWith "g-" key then
                                            232

                                         else
                                            184
                                        )
                                  )
                                ]
                        )
                        nodes
                  )
                    , ( "edges", Encode.list (\( from, to ) -> Encode.object [ ( "source", Encode.string from ), ( "target", Encode.string to ) ]) edges )
                    ]
                )
            ]
            nodes


phaseState : Phase -> State
phaseState phase =
    case phase of
        Spawned ->
            Queued

        Working _ ->
            Running

        Finished _ ->
            Done

        Board.Failed _ ->
            Widget.Failed

        Faulted _ ->
            Widget.Failed

        Board.Stopped _ ->
            Widget.Stopped


endingState : Protocol.GoalEnding -> State
endingState ending =
    case ending of
        Protocol.Completed _ ->
            Done

        Protocol.Stopped ->
            Widget.Stopped

        Protocol.OverBudget _ ->
            Widget.Stopped

        _ ->
            Widget.Failed


endingText : Protocol.GoalEnding -> String
endingText ending =
    case ending of
        Protocol.Completed done ->
            "Done, " ++ counting done.merged "diff" ++ " merged"

        Protocol.Stopped ->
            "Stopped"

        Protocol.OverBudget over ->
            "Stopped at the budget: "
                ++ grouped over.spent
                ++ " of "
                ++ grouped over.budget
                ++ " tokens"
                ++ Maybe.withDefault "" (Maybe.map (\past -> ", the last turn went " ++ grouped past ++ " past it") over.over)

        Protocol.PlanFailed ->
            "The planner did not make a plan"

        Protocol.PlanEmpty ->
            "The plan had no parts"

        Protocol.NoWork none ->
            "No work: " ++ none.reason

        Protocol.PlanUnreadable unread ->
            "The plan could not be read: " ++ unread.report

        Protocol.PlanUnanswered unanswered ->
            "The planner answered without a plan: " ++ unanswered.said

        Protocol.IsolationFailed failed ->
            "No worktree for the goal: " ++ failed.report

        Protocol.ToolchainMissing missing ->
            "No toolchain builds this project: the switch " ++ missing.switch ++ " lacks " ++ String.join ", " missing.missing


stopText : Protocol.StopCause -> String
stopText cause =
    case cause of
        Protocol.PersonStopped ->
            "Stopped by you"

        Protocol.BudgetSpent ->
            "Stopped: the goal spent its token budget"

        Protocol.CoreRestarted ->
            "Stopped: the core restarted"


faultText : Protocol.AgentFault -> String
faultText fault =
    case fault of
        Protocol.ProgramNeverCompiled _ ->
            "Its program did not compile in 4 rounds"

        Protocol.ModelUnreachable reached ->
            "The model failed: " ++ modelFaultText reached.fault

        Protocol.ProgramsExhausted ->
            "Stopped after 8 programs without an answer"

        Protocol.ReplyMissing ->
            "The model sent no reply"

        Protocol.HoleOpen hole ->
            "Left a hole: " ++ hole.question

        Protocol.MergeFailed failed ->
            "Could not branch or merge: " ++ failed.report

        Protocol.ReturnedTooOften returned ->
            "You returned its diff " ++ String.fromInt returned.times ++ " times"

        Protocol.RunBroke broke ->
            "Its run broke: " ++ broke.report


modelFaultText : Protocol.ModelFault -> String
modelFaultText fault =
    let
        noticed =
            Maybe.withDefault "" (Maybe.map (\notice -> String.join ". " (notice.title :: notice.said) ++ ". " ++ notice.body) (modelNotice fault))
    in
    case fault of
        Protocol.CommandExited exited ->
            exited.command ++ " exited with " ++ String.fromInt exited.code ++ Maybe.withDefault "" (Maybe.map (\said -> ": " ++ said) exited.said)

        Protocol.CommandKilled killed ->
            killed.command ++ " was killed by signal " ++ String.fromInt killed.signal

        Protocol.RequestFailed failed ->
            failed.report

        Protocol.AnswerGarbled garbled ->
            "an unreadable answer: " ++ garbled.report

        Protocol.ApiRefused refused ->
            "the model refused the request: " ++ refused.message

        Protocol.Declined _ ->
            "the model declined to answer"

        Protocol.UsageLimit _ ->
            noticed

        Protocol.SignedOut _ ->
            noticed

        Protocol.RuntimeMissing _ ->
            noticed

        Protocol.RuntimeOutdated _ ->
            noticed

        Protocol.RuntimeClosed _ ->
            noticed

        Protocol.Overloaded ->
            "the model's servers are busy. Try again in a minute."

        Protocol.ProviderFailed failed ->
            Maybe.withDefault "the model failed and gave no reason" failed.message

        Protocol.ReplayUnmatched unmatched ->
            "the replay script has no turns for " ++ unmatched.cue

        Protocol.ReplayExhausted exhausted ->
            "the replay script ran out at turn " ++ String.fromInt exhausted.turn ++ " of " ++ exhausted.cue

        Protocol.ReplayForAgentsOnly ->
            "a replay script answers agents only"

        Protocol.HelperOnPlan ->
            "TeaIDE's own helpers, like the widget maker, need an API key or another model provider. With Claude Max, Ultra or Team, a key is already paid for: Claude Console → API Keys."


counting : Int -> String -> String
counting count noun =
    String.fromInt count
        ++ " "
        ++ noun
        ++ (if count == 1 then
                ""

            else
                "s"
           )


grouped : Int -> String
grouped value =
    let
        digits =
            String.fromInt (abs value)

        groups text =
            if String.length text <= 3 then
                [ text ]

            else
                groups (String.dropRight 3 text) ++ [ String.right 3 text ]
    in
    (if value < 0 then
        "-"

     else
        ""
    )
        ++ String.join "," (groups digits)


{-| A provider's failure the person can act on by choosing another model: a usage limit or a sign-in gone, as a title and the line under it.
-}
modelNotice : Protocol.ModelFault -> Maybe { title : String, body : String, said : List String }
modelNotice fault =
    let
        named runtime =
            case runtime of
                Protocol.RuntimeClaudeCode ->
                    "Claude Code"

                Protocol.RuntimeCodex ->
                    "Codex"
    in
    case fault of
        Protocol.UsageLimit limit ->
            Just
                { title = named limit.runtime ++ "'s usage limit is reached"
                , body = Maybe.withDefault "Choose another model to keep going." (Maybe.map (\at -> "It resets at " ++ at ++ ".") limit.resets)
                , said = []
                }

        Protocol.SignedOut out ->
            Just { title = named out.runtime ++ " is signed out", body = "Sign in to " ++ named out.runtime ++ " again, then send your message again.", said = [] }

        Protocol.RuntimeMissing missing ->
            Just { title = named missing.runtime ++ " is not installed", body = "The machine this chat runs on has no " ++ named missing.runtime ++ ". Install it there, or choose another model.", said = [] }

        Protocol.RuntimeOutdated old ->
            Just
                { title = named old.runtime ++ " " ++ old.version ++ " is too old for this model"
                , body = "This model needs " ++ named old.runtime ++ " " ++ old.needed ++ " or newer. Update it on the machine this chat runs on, or choose another model."
                , said = []
                }

        Protocol.RuntimeClosed closed ->
            Just
                { title = String.join " " (named closed.runtime :: List.filterMap identity [ closed.version ]) ++ " closed before it answered"
                , body =
                    case ( closed.said, closed.code ) of
                        ( [], Just code ) ->
                            "It gave no reason, only exit code " ++ String.fromInt code ++ ". Send your message again, or choose another model."

                        ( [], Nothing ) ->
                            "The machine this chat runs on stopped it, often for lack of memory. Send your message again, or choose another model."

                        _ ->
                            "This is what it said on the machine this chat runs on. If that version is old, update it there, or choose another model."
                , said = List.filter (List.isEmpty >> not) [ closed.said ] |> List.map (String.join "\n")
                }

        _ ->
            Nothing
