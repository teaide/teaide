module Board exposing
    ( Agent
    , Board
    , Decision
    , Diff
    , Goal
    , Pending(..)
    , Phase(..)
    , Hosted
    , Resolution(..)
    , Shown(..)
    , agentsOf
    , apply
    , empty
    , pendingFor
    , queue
    , widgets
    )

import Dict exposing (Dict)
import Json.Decode as Decode
import Protocol exposing (AgentId, Author(..), Body(..), DecisionId, DiffId, Event, GoalId, Hunk, WidgetFailure, WidgetId, agentIdToString, decisionIdToString, diffIdToString, goalIdToString, widgetIdToString)


type Phase
    = Spawned
    | Working { step : Int, doing : String }
    | Finished String
    | Failed String


type alias Agent =
    { id : AgentId, goal : GoalId, parent : Maybe AgentId, task : String, phase : Phase, tokens : Int }


type alias Goal =
    { id : GoalId, text : String, agents : List AgentId }


type Resolution
    = Open
    | Accepted
    | Returned String
    | Answered String


type alias Diff =
    { id : DiffId, author : Author, claim : String, hunks : List Hunk, resolution : Resolution }


type alias Decision =
    { id : DecisionId, agent : AgentId, question : String, options : List String, resolution : Resolution }


type Pending
    = Question Decision
    | Review Diff


type Shown
    = Building
    | Drawn Decode.Value
    | Broken WidgetFailure


type alias Hosted =
    { id : WidgetId, title : String, source : String, shown : Shown }


type alias Board =
    { last : Int
    , goals : List Goal
    , agents : Dict String Agent
    , tokens : Int
    , diffs : Dict String Diff
    , decisions : Dict String Decision
    , order : List Pending
    , hosted : Dict String Hosted
    , hostedOrder : List WidgetId
    }


empty : Board
empty =
    { last = 0, goals = [], agents = Dict.empty, tokens = 0, diffs = Dict.empty, decisions = Dict.empty, order = [], hosted = Dict.empty, hostedOrder = [] }


apply : Event -> Board -> Board
apply event board =
    if event.seq <= board.last then
        board

    else
        settle event.body { board | last = event.seq }


settle : Body -> Board -> Board
settle body board =
    let
        agent id change =
            { board | agents = Dict.update (agentIdToString id) (Maybe.map change) board.agents }

        resolveDiff id resolution =
            { board | diffs = Dict.update (diffIdToString id) (Maybe.map (\d -> { d | resolution = resolution })) board.diffs }
    in
    case body of
        GoalCreated goal ->
            { board | goals = board.goals ++ [ { id = goal.goal, text = goal.text, agents = [] } ] }

        AgentSpawned spawned ->
            let
                joined goal =
                    if goalIdToString goal.id == goalIdToString spawned.goal then
                        { goal | agents = goal.agents ++ [ spawned.agent ] }

                    else
                        goal
            in
            { board
                | goals = List.map joined board.goals
                , agents =
                    Dict.insert (agentIdToString spawned.agent)
                        { id = spawned.agent
                        , goal = spawned.goal
                        , parent = spawned.parent
                        , task = spawned.task
                        , phase = Spawned
                        , tokens = 0
                        }
                        board.agents
            }

        AgentStep step ->
            agent step.agent (\a -> { a | phase = Working { step = step.step, doing = step.description } })

        AgentFinished finished ->
            agent finished.agent (\a -> { a | phase = Finished finished.summary })

        AgentFailed failed ->
            agent failed.agent (\a -> { a | phase = Failed failed.reason })

        BudgetTick tick ->
            let
                spent =
                    tick.inputTokens + tick.outputTokens

                charged =
                    agent tick.agent (\a -> { a | tokens = a.tokens + spent })
            in
            { charged | tokens = board.tokens + spent }

        DiffStaged staged ->
            let
                diff =
                    { id = staged.diff, author = staged.author, claim = staged.claim, hunks = staged.hunks, resolution = Open }
            in
            { board | diffs = Dict.insert (diffIdToString staged.diff) diff board.diffs, order = board.order ++ [ Review diff ] }

        DiffAccepted accepted ->
            resolveDiff accepted.diff Accepted

        DiffReturned returned ->
            resolveDiff returned.diff (Returned returned.note)

        DecisionAsked asked ->
            let
                decision =
                    { id = asked.decision, agent = asked.agent, question = asked.question, options = asked.options, resolution = Open }
            in
            { board
                | decisions = Dict.insert (decisionIdToString asked.decision) decision board.decisions
                , order = board.order ++ [ Question decision ]
            }

        DecisionAnswered answered ->
            { board
                | decisions =
                    Dict.update (decisionIdToString answered.decision)
                        (Maybe.map (\d -> { d | resolution = Answered answered.choice }))
                        board.decisions
            }

        WidgetInstalled installed ->
            let
                key =
                    widgetIdToString installed.widget

                kept =
                    case Maybe.map .shown (Dict.get key board.hosted) of
                        Just (Drawn tree) ->
                            Drawn tree

                        _ ->
                            Building
            in
            { board
                | hosted = Dict.insert key { id = installed.widget, title = installed.title, source = installed.source, shown = kept } board.hosted
                , hostedOrder =
                    if Dict.member key board.hosted then
                        board.hostedOrder

                    else
                        board.hostedOrder ++ [ installed.widget ]
            }

        WidgetFailed failed ->
            let
                key =
                    widgetIdToString failed.widget

                previous =
                    Maybe.withDefault { id = failed.widget, title = key, source = "", shown = Building } (Dict.get key board.hosted)
            in
            { board
                | hosted = Dict.insert key { previous | shown = Broken failed.failure } board.hosted
                , hostedOrder =
                    if Dict.member key board.hosted then
                        board.hostedOrder

                    else
                        board.hostedOrder ++ [ failed.widget ]
            }

        WidgetTree drawn ->
            { board | hosted = Dict.update (widgetIdToString drawn.widget) (Maybe.map (\w -> { w | shown = Drawn drawn.tree })) board.hosted }

        WidgetPatch _ ->
            board

        PersonInvited _ ->
            board

        CommentAdded _ ->
            board

        ThreadResolved _ ->
            board

        Unknown _ ->
            board


widgets : Board -> List Hosted
widgets board =
    List.filterMap (\id -> Dict.get (widgetIdToString id) board.hosted) board.hostedOrder


agentsOf : Goal -> Board -> List Agent
agentsOf goal board =
    List.filterMap (\id -> Dict.get (agentIdToString id) board.agents) goal.agents


queue : Board -> List Pending
queue board =
    List.filterMap
        (\pending ->
            case pending of
                Question decision ->
                    Dict.get (decisionIdToString decision.id) board.decisions
                        |> Maybe.andThen (\current -> openOnly current.resolution (Question current))

                Review diff ->
                    Dict.get (diffIdToString diff.id) board.diffs
                        |> Maybe.andThen (\current -> openOnly current.resolution (Review current))
        )
        board.order


openOnly : Resolution -> Pending -> Maybe Pending
openOnly resolution pending =
    case resolution of
        Open ->
            Just pending

        _ ->
            Nothing


pendingFor : AgentId -> Board -> List Pending
pendingFor id board =
    List.filter
        (\pending ->
            case pending of
                Question decision ->
                    agentIdToString decision.agent == agentIdToString id

                Review diff ->
                    case diff.author of
                        ByAgent agent ->
                            agentIdToString agent == agentIdToString id

                        ByPerson ->
                            False
        )
        (queue board)
