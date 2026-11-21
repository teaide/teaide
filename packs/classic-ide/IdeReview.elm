module IdeReview exposing (main)

{-| The Classic IDE's review navigator: the goal under review, the changes its agents staged (each file with its lines added and removed, opening the change's review), and what else waits for the person in it.
-}

import Action exposing (Action(..), Ref(..))
import Bus
import Live
import Widget


type alias Model =
    { goals : List Bus.Goal, agents : List Bus.Agent, decisions : List Bus.Decision, staged : List Bus.Staged }


type Msg
    = GotGoals (List Bus.Goal)
    | GotAgents (List Bus.Agent)
    | GotDecisions (List Bus.Decision)
    | GotStaged (List Bus.Staged)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { goals = [], agents = [], decisions = [], staged = [] }, Cmd.none )
        , update =
            \msg model ->
                case msg of
                    GotGoals goals ->
                        ( { model | goals = goals }, Cmd.none )

                    GotAgents agents ->
                        ( { model | agents = agents }, Cmd.none )

                    GotDecisions decisions ->
                        ( { model | decisions = decisions }, Cmd.none )

                    GotStaged staged ->
                        ( { model | staged = staged }, Cmd.none )
        , view = view
        , subscriptions =
            \_ ->
                Sub.batch
                    [ Bus.on Bus.goals GotGoals
                    , Bus.on Bus.agents GotAgents
                    , Bus.on Bus.decisions GotDecisions
                    , Bus.on Bus.staged GotStaged
                    ]
        }


view : Model -> Widget.Widget Msg
view model =
    case List.head (List.reverse model.goals) of
        Nothing ->
            Widget.column [ Widget.label "Nothing to review", Widget.muted "When an agent stages a change it shows here, file by file." ]

        Just goal ->
            let
                mine =
                    List.map .id (List.filter (\agent -> agent.goal == goal.id) model.agents)

                changes =
                    List.filter (\change -> List.member change.agent mine && (change.verdict == Bus.Pending || change.verdict == Bus.Conflicted)) model.staged

                done =
                    List.filter (\change -> List.member change.agent mine && change.verdict /= Bus.Pending && change.verdict /= Bus.Conflicted) model.staged

                others =
                    List.filter (\decision -> List.member decision.agent mine && decision.waiting /= Bus.Review) model.decisions

                fileRow change file =
                    Widget.row
                        { icon = Just Widget.CodeIcon
                        , title = file.path
                        , detail = ""
                        , meta = "+" ++ String.fromInt file.added ++ " −" ++ String.fromInt file.removed
                        , pick = Widget.Unpicked
                        , run = Just (Open (Review change.id))
                        }

                changeRows change =
                    Widget.row
                        { icon = Just Widget.CompareIcon
                        , title = change.claim
                        , detail = ""
                        , meta = ""
                        , pick = Widget.Unpicked
                        , run = Just (Open (Review change.id))
                        }
                        :: List.map (fileRow change) change.files

                verdict change =
                    case change.verdict of
                        Bus.Accepted ->
                            "accepted"

                        Bus.Merged ->
                            "merged"

                        Bus.Returned _ ->
                            "returned"

                        Bus.Conflicted ->
                            "conflicted"

                        Bus.Pending ->
                            "waiting"

                agentTitle id =
                    Maybe.withDefault id (Maybe.map .task (List.head (List.filter (\agent -> agent.id == id) model.agents)))
            in
            Widget.column
                [ Widget.paneBar [ Widget.iconButton Widget.CodeIcon "Code layout" (Switch "Code") ]
                , Widget.column [ Widget.heading goal.text, Widget.muted (goal.branch ++ " · " ++ String.fromInt goal.agents ++ " agents") ]
                , Widget.label ("Changes · " ++ String.fromInt (List.length changes))
                , if List.isEmpty changes then
                    Widget.muted "No change waits for review."

                  else
                    Widget.column (List.concatMap changeRows changes)
                , Widget.label "Waiting in this goal"
                , if List.isEmpty others then
                    Widget.muted "Nothing else waits."

                  else
                    Widget.column
                        (List.map
                            (\decision ->
                                Widget.row
                                    { icon = Just Widget.AttentionIcon
                                    , title = decision.title
                                    , detail = agentTitle decision.agent
                                    , meta = ""
                                    , pick = Widget.Unpicked
                                    , run = Just (Show "agent")
                                    }
                            )
                            others
                        )
                , Widget.label "Decided"
                , Widget.column
                    (List.map
                        (\change -> Widget.row { icon = Just Widget.SuccessIcon, title = change.claim, detail = verdict change, meta = "", pick = Widget.Unpicked, run = Just (Open (Review change.id)) })
                        done
                    )
                ]
