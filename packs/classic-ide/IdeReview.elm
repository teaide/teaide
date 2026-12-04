module IdeReview exposing (main)

{-| The Classic IDE's review navigator: the goal under review, the changes its agents staged (each file with its lines added and removed, opening the change's review), what else waits for the person in it, and the pull requests from GitHub that wait for review, whatever agent or person wrote them, filtered by agent (each person picks their own filter).
-}

import Action exposing (Action(..), Ref(..))
import Bus
import Live
import Widget


type alias Model =
    { goals : List Bus.Goal, agents : List Bus.Agent, decisions : List Bus.Decision, staged : List Bus.Staged, pulls : List Bus.Pull }


type Msg
    = GotGoals (List Bus.Goal)
    | GotAgents (List Bus.Agent)
    | GotDecisions (List Bus.Decision)
    | GotStaged (List Bus.Staged)
    | GotPulls (List Bus.Pull)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { goals = [], agents = [], decisions = [], staged = [], pulls = [] }, Cmd.none )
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

                    GotPulls pulls ->
                        ( { model | pulls = pulls }, Cmd.none )
        , view = view
        , subscriptions =
            \_ ->
                Sub.batch
                    [ Bus.on Bus.goals GotGoals
                    , Bus.on Bus.agents GotAgents
                    , Bus.on Bus.decisions GotDecisions
                    , Bus.on Bus.staged GotStaged
                    , Bus.on Bus.pulls GotPulls
                    ]
        }


view : Model -> Widget.Widget Msg
view model =
    let
        fromGitHub pulls =
            let
                waiting =
                    List.filter (\pull -> pull.standing == "waiting") pulls

                decided =
                    List.filter (\pull -> pull.standing /= "waiting") pulls

                pullRow pull =
                    Widget.row
                        { icon =
                            Just
                                (if pull.vendor == "human" then
                                    Widget.UserIcon

                                 else
                                    Widget.BotIcon
                                )
                        , title = "#" ++ String.fromInt pull.number ++ " " ++ pull.title
                        , detail =
                            pull.agent
                                ++ (if String.isEmpty pull.askedBy then
                                        ""

                                    else
                                        " · asked by " ++ pull.askedBy
                                   )
                                ++ (if pull.failed > 0 then
                                        " · " ++ String.fromInt pull.failed ++ " failed"

                                    else
                                        ""
                                   )
                        , meta = "+" ++ String.fromInt pull.additions ++ " −" ++ String.fromInt pull.deletions
                        , pick = Widget.Unpicked
                        , run = Just (Open (Review pull.pull))
                        }

                agents =
                    List.foldl
                        (\pull found ->
                            if List.member ( pull.vendor, pull.agent ) found then
                                found

                            else
                                found ++ [ ( pull.vendor, pull.agent ) ]
                        )
                        []
                        waiting

                panel ( vendor, agent ) =
                    let
                        theirs =
                            List.filter (\pull -> pull.vendor == vendor) waiting
                    in
                    ( agent ++ " " ++ String.fromInt (List.length theirs), Widget.column (List.map pullRow theirs) )
            in
            if List.isEmpty pulls then
                []

            else
                [ Widget.label ("From GitHub · " ++ String.fromInt (List.length waiting))
                , if List.isEmpty waiting then
                    Widget.muted "No pull request waits for review."

                  else
                    Widget.switcher (( "All " ++ String.fromInt (List.length waiting), Widget.column (List.map pullRow waiting) ) :: List.map panel agents)
                ]
                    ++ (if List.isEmpty decided then
                            []

                        else
                            [ Widget.label "Decided on GitHub"
                            , Widget.column
                                (List.map
                                    (\pull ->
                                        Widget.row
                                            { icon = Just Widget.SuccessIcon
                                            , title = "#" ++ String.fromInt pull.number ++ " " ++ pull.title
                                            , detail = pull.agent ++ " · " ++ String.replace "_" " " pull.standing
                                            , meta = ""
                                            , pick = Widget.Unpicked
                                            , run = Just (Open (Review pull.pull))
                                            }
                                    )
                                    decided
                                )
                            ]
                       )

        ours goal =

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

                                Bus.Rejected ->
                                    "rejected"

                                Bus.Conflicted ->
                                    "conflicted"

                                Bus.Pending ->
                                    "waiting"

                        agentTitle id =
                            Maybe.withDefault id (Maybe.map .title (List.head (List.filter (\agent -> agent.id == id) model.agents)))
                    in
                    [ Widget.paneBar [ Widget.iconButton Widget.CodeIcon "Code layout" (Switch "Code") ]
                        , Widget.column [ Widget.label goal.text, Widget.muted (goal.branch ++ " · " ++ String.fromInt goal.agents ++ " agents") ]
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

        pending =
            List.filter (\change -> change.verdict == Bus.Pending || change.verdict == Bus.Conflicted) model.staged

        waitingPulls =
            List.filter (\pull -> pull.standing == "waiting") model.pulls

        vendors =
            List.foldl
                (\pull found ->
                    if List.any (\( agent, _ ) -> agent == pull.agent) found then
                        List.map (\( agent, count ) -> if agent == pull.agent then ( agent, count + 1 ) else ( agent, count )) found

                    else
                        found ++ [ ( pull.agent, 1 ) ]
                )
                (if List.isEmpty pending then
                    []

                 else
                    [ ( "TeaIDE agents", List.length pending ) ]
                )
                waitingPulls

        total =
            List.length pending + List.length waitingPulls

        items =
            List.map .claim pending ++ List.map (\pull -> "#" ++ String.fromInt pull.number ++ " " ++ pull.title) waitingPulls

        byVendor =
            case vendors of
                [] ->
                    Widget.column [ Widget.label "Nothing to review yet", Widget.muted "Agents' changes wait here." ]

                _ ->
                    Widget.column
                        (Widget.tonedStat Widget.Normal "to review" (String.fromInt total)
                            :: List.map (\( agent, count ) -> Widget.muted (agent ++ " · " ++ String.fromInt count)) (List.take 3 vendors)
                        )

        itemFrames per =
            List.filter (not << List.isEmpty) (List.map (\at -> List.take per (List.drop (per * at) items)) [ 0, 1, 2 ])
                |> List.map (\chunk -> Widget.column (List.map Widget.label chunk))

        tiled body =
            Widget.liveTile
                { badge =
                    if total > 0 then
                        Just total

                    else
                        Nothing
                , faces =
                    [ ( Widget.Medium, byVendor :: itemFrames 1 )
                    , ( Widget.Wide, byVendor :: itemFrames 2 )
                    , ( Widget.Large, [ Widget.column (byVendor :: List.map Widget.text (List.take 8 items)) ] )
                    ]
                }
                body
    in
    tiled
        (case ( List.head (List.reverse model.goals), fromGitHub model.pulls ) of
            ( Nothing, [] ) ->
                Widget.column
                    [ Widget.label "Nothing to review yet"
                    , Widget.muted "When agents finish a change, it waits here as a diff, file by file, with what they claim and what was checked. You accept it, or return it with a note; nothing reaches your branch without you."
                    , Widget.muted "Pull requests other agents open on GitHub land here too."
                    , Widget.line [ Widget.act (Show "agent") "Give the agents a goal" ]
                    ]

            ( Nothing, external ) ->
                Widget.column external

            ( Just goal, external ) ->
                Widget.column (ours goal ++ external)
        )
