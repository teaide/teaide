module Agents exposing (Event(..), Tally, canvas, header, tally)

import Board exposing (Agent, Diff, Goal, Pending(..), Phase(..))
import Dict exposing (Dict)
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Json.Encode as Encode
import Protocol exposing (DecisionId, DiffId)
import Widget exposing (State(..))


{-| What the person did on the agents board.
-}
type Event
    = Answered DecisionId String
    | Reviewed Int
    | Accepted DiffId


{-| How many agents stand in each state.
-}
type alias Tally =
    { running : Int, queued : Int, done : Int, failed : Int, agents : Int }


tally : Board.Board -> Tally
tally board =
    let
        agents =
            List.concatMap (\goal -> Board.agentsOf goal board) board.goals

        count state =
            List.length (List.filter (\agent -> phaseState agent.phase == state) agents)
    in
    { running = count Running, queued = count Queued, done = count Done, failed = count Widget.Failed, agents = List.length agents }


header : Board.Board -> Html Event
header board =
    let
        counted =
            tally board

        waiting =
            List.length (Board.queue board)
    in
    Widget.pageHeader
        { title = "Agents"
        , description =
            counting (List.length board.goals) "goal"
                ++ " · "
                ++ counting counted.agents "agent"
                ++ " · "
                ++ grouped board.tokens
                ++ " tokens"
        , aside =
            List.filterMap
                (\( state, count, word ) ->
                    if count == 0 then
                        Nothing

                    else
                        Just (Widget.statusTag state (String.fromInt count ++ " " ++ word))
                )
                [ ( NeedsYou, waiting, "waiting for you" )
                , ( Running, counted.running, "running" )
                , ( Queued, counted.queued, "queued" )
                , ( Done, counted.done, "done" )
                , ( Widget.Failed, counted.failed, "failed" )
                ]
        , actions =
            if waiting == 0 then
                []

            else
                [ Html.node "cds-button"
                    [ attribute "kind" "primary", attribute "size" "md", id "review-action", Html.Events.onClick (Reviewed 0) ]
                    [ Html.text ("Review " ++ String.fromInt waiting), Widget.icon "arrow--right" [ attribute "slot" "icon" ] ]
                ]
        }


canvas : List Goal -> Dict String Agent -> Dict String Diff -> Dict String Board.Decision -> List Pending -> Html Event
canvas goals agents diffs decisions order =
    let
        board =
            { last = 0, goals = goals, agents = agents, tokens = 0, diffs = diffs, decisions = decisions, order = order, hosted = Dict.empty, hostedOrder = [] }

        goalKey goal =
            "g-" ++ Protocol.goalIdToString goal

        agentKey agent =
            "a-" ++ Protocol.agentIdToString agent

        positionOf pending =
            Maybe.withDefault 0
                (List.head
                    (List.filterMap
                        (\( index, candidate ) ->
                            if candidate == pending then
                                Just index

                            else
                                Nothing
                        )
                        (List.indexedMap Tuple.pair (Board.queue board))
                    )
                )

        tile key kind body =
            ( key
            , Html.div [ attribute "slot" ("node-" ++ key), class ("cds--tile node " ++ kind), id key ]
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-3" ] body ]
            )

        title text =
            Html.p [ class "cds--type-heading-compact-01" ] [ Html.text text ]

        detail tone text =
            Html.p [ class ("cds--type-body-compact-01 " ++ tone) ] [ Html.text text ]

        spent agent =
            Html.p [ class "cds--type-label-01 tone-muted" ] [ Html.text (grouped agent.tokens ++ " tokens") ]

        button kind label event =
            Html.node "cds-button" [ attribute "kind" kind, attribute "size" "sm", Html.Events.onClick event ] [ Html.text label ]

        agentNode agent =
            case Board.pendingFor agent.id board of
                (Question decision) :: _ ->
                    tile (agentKey agent.id)
                        "agent needs-you"
                        [ Widget.statusTag NeedsYou (Widget.stateWord NeedsYou)
                        , title agent.task
                        , detail "" decision.question
                        , Html.div [ class "cds--stack-vertical cds--stack-scale-2 node-choices" ]
                            (List.map (\option -> button "tertiary" option (Answered decision.id option)) decision.options)
                        , spent agent
                        ]

                (Review diff) :: _ ->
                    tile (agentKey agent.id)
                        "agent needs-you"
                        [ Widget.statusTag NeedsYou (Widget.stateWord NeedsYou)
                        , title agent.task
                        , detail "" ("Diff: " ++ diff.claim)
                        , Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ]
                            [ button "tertiary" "Accept" (Accepted diff.id)
                            , button "ghost" "Review" (Reviewed (positionOf (Review diff)))
                            ]
                        , spent agent
                        ]

                [] ->
                    tile (agentKey agent.id)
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
                                    summary

                                Board.Failed reason ->
                                    reason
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
                    tile (goalKey goal.id)
                        "goal"
                        [ Html.div [ class "cds--stack-horizontal cds--stack-scale-2 tone-muted" ]
                            [ Widget.icon "flag" [], Html.span [ class "cds--type-label-01" ] [ Html.text "Goal" ] ]
                        , Html.p [ class "cds--type-heading-compact-02" ] [ Html.text goal.text ]
                        , Html.p [ class "cds--type-label-01 tone-muted" ] [ Html.text (counting (List.length mine) "agent") ]
                        ]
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
                [ attribute "title" "Give the agents a goal"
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
                    , ( "nodes", Encode.list (\( key, _ ) -> Encode.object [ ( "id", Encode.string key ), ( "width", Encode.int 320 ), ( "height", Encode.int 160 ) ]) nodes )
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
