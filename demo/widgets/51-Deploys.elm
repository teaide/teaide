module Deploys exposing (main)

import Actions
import Gitlab
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Vercel
import Widget


{-| A feed as it arrives: not yet, parsed, or unreadable.
-}
type Feed a
    = Waiting
    | Ready a
    | Broken String


{-| Where the event came from.
-}
type Origin
    = FromVercel
    | FromActions
    | FromGitlab


{-| How a failed event is started again.
-}
type Fix
    = Redeploy Rebuild
    | Rerun Int
    | Retry Int


{-| Where a deploy, run or pipeline stands; only a failure carries its fix.
-}
type Verdict
    = Pending
    | Running
    | Passed
    | Stopped
    | Failed Fix


type alias Rebuild =
    { team : String, id : String, project : String, target : String }


type alias Event =
    { time : String, origin : Origin, title : String, ref : String, author : String, verdict : Verdict }


type alias Job =
    { id : Int, name : String, failedAt : Maybe String }


{-| Which Actions run is explained: the latest failure, or one the person picked.
-}
type Focus
    = LatestFailure
    | Picked Int


{-| The last fix asked for and how it ended.
-}
type Outcome
    = Quiet
    | Asking Fix
    | Did Fix
    | Refused Fix String


type alias Model =
    { team : Maybe String
    , vercel : Feed (List Event)
    , actions : Feed (List Event)
    , gitlab : Feed (List Event)
    , projects : List String
    , focus : Focus
    , jobs : Feed (List Job)
    , log : Feed (List String)
    , outcome : Outcome
    }


type Msg
    = GotTeam (Maybe String)
    | GotVercel (Feed (List Event))
    | GotActions (Feed (List Event))
    | GotGitlab (Feed (List Event))
    | GotProjects (List String)
    | GotJobs (Feed (List Job))
    | GotLog (Feed (List String))
    | Inspect Int
    | Run Fix
    | Ran Fix (Result String Decode.Value)


main =
    Live.program
        { init =
            ( { team = Nothing
              , vercel = Waiting
              , actions = Waiting
              , gitlab = Waiting
              , projects = []
              , focus = LatestFailure
              , jobs = Waiting
              , log = Waiting
              , outcome = Quiet
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


feed : Decode.Decoder a -> Decode.Value -> Feed a
feed decoder value =
    case Decode.decodeValue decoder value of
        Ok data ->
            Ready data

        Err problem ->
            Broken (Decode.errorToString problem)


chosen : (String -> Maybe a) -> Decode.Decoder String -> Decode.Decoder a
chosen pick decoder =
    decoder
        |> Decode.andThen (\tag -> pick tag |> Maybe.map Decode.succeed |> Maybe.withDefault (Decode.fail ("unknown status " ++ tag)))


timeline : Model -> List Event
timeline model =
    let
        loaded data =
            case data of
                Ready items ->
                    items

                _ ->
                    []
    in
    (loaded model.vercel ++ loaded model.actions ++ loaded model.gitlab)
        |> List.sortBy (\event -> String.toInt (String.left 2 event.time) |> Maybe.map (\_ -> event.time) |> Maybe.withDefault "")
        |> List.reverse


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        none =
            Encode.object []

        run =
            case model.focus of
                Picked id ->
                    Just id

                LatestFailure ->
                    timeline model
                        |> List.filterMap
                            (\event ->
                                case event.verdict of
                                    Failed (Rerun id) ->
                                        Just id

                                    _ ->
                                        Nothing
                            )
                        |> List.head

        failedJob =
            case model.jobs of
                Ready jobs ->
                    jobs |> List.filter (\job -> job.failedAt /= Nothing) |> List.head |> Maybe.map .id

                _ ->
                    Nothing

        clock newest created =
            let
                minutes =
                    created // 60000

                pad n =
                    String.padLeft 2 '0' (String.fromInt n)

                hhmm =
                    pad (modBy 1440 minutes // 60) ++ ":" ++ pad (modBy 60 minutes)
            in
            if created // 86400000 == newest // 86400000 then
                hhmm

            else
                "earlier " ++ hhmm

        deployment team newest =
            Decode.map7
                (\id project state target branch commit ( author, created ) ->
                    { time = clock newest created
                    , origin = FromVercel
                    , title = project ++ ": " ++ commit
                    , ref = branch ++ " → " ++ Maybe.withDefault "preview" target
                    , author = author
                    , verdict = state { team = team, id = id, project = project, target = Maybe.withDefault "preview" target }
                    }
                )
                (Decode.field "uid" Decode.string)
                (Decode.field "name" Decode.string)
                (Decode.field "readyState"
                    (chosen
                        (\tag ->
                            case tag of
                                "QUEUED" ->
                                    Just (\_ -> Pending)

                                "INITIALIZING" ->
                                    Just (\_ -> Pending)

                                "BUILDING" ->
                                    Just (\_ -> Running)

                                "READY" ->
                                    Just (\_ -> Passed)

                                "CANCELED" ->
                                    Just (\_ -> Stopped)

                                "ERROR" ->
                                    Just (\id -> Failed (Redeploy id))

                                _ ->
                                    Nothing
                        )
                        Decode.string
                    )
                )
                (Decode.field "target" (Decode.nullable Decode.string))
                (Decode.oneOf [ Decode.at [ "meta", "githubCommitRef" ] Decode.string, Decode.succeed "" ])
                (Decode.oneOf [ Decode.at [ "meta", "githubCommitMessage" ] Decode.string, Decode.succeed "" ])
                (Decode.map2 Tuple.pair
                    (Decode.oneOf [ Decode.at [ "meta", "githubCommitAuthorName" ] Decode.string, Decode.at [ "creator", "username" ] Decode.string ])
                    (Decode.field "created" Decode.int)
                )

        vercelFeed value =
            GotVercel
                (feed
                    (Decode.field "deployments" (Decode.list (Decode.field "created" Decode.int))
                        |> Decode.map (List.foldl max 0)
                        |> Decode.andThen (\newest -> Decode.field "deployments" (Decode.list (deployment (Maybe.withDefault "" model.team) newest)))
                    )
                    value
                )

        workflowRun =
            Decode.map7
                (\id name branch pr verdict actor started ->
                    { time = started
                    , origin = FromActions
                    , title = name ++ (pr |> Maybe.map (\number -> " · PR #" ++ String.fromInt number) |> Maybe.withDefault "")
                    , ref = branch
                    , author = actor
                    , verdict = verdict id
                    }
                )
                (Decode.field "id" Decode.int)
                (Decode.field "name" Decode.string)
                (Decode.field "branch" Decode.string)
                (Decode.field "pr" (Decode.nullable Decode.int))
                (Decode.map2 Tuple.pair (Decode.field "status" Decode.string) (Decode.field "conclusion" (Decode.nullable Decode.string))
                    |> Decode.andThen
                        (\pair ->
                            case pair of
                                ( "queued", _ ) ->
                                    Decode.succeed (\_ -> Pending)

                                ( "in_progress", _ ) ->
                                    Decode.succeed (\_ -> Running)

                                ( "completed", Just "success" ) ->
                                    Decode.succeed (\_ -> Passed)

                                ( "completed", Just "cancelled" ) ->
                                    Decode.succeed (\_ -> Stopped)

                                ( "completed", Just "failure" ) ->
                                    Decode.succeed (\id -> Failed (Rerun id))

                                ( status, _ ) ->
                                    Decode.fail ("unknown status " ++ status)
                        )
                )
                (Decode.field "actor" Decode.string)
                (Decode.field "started" Decode.string)

        pipeline =
            Decode.map5
                (\id branch state author created ->
                    { time = created
                    , origin = FromGitlab
                    , title = "Pipeline #" ++ String.fromInt id
                    , ref = branch
                    , author = author
                    , verdict = state id
                    }
                )
                (Decode.field "id" Decode.int)
                (Decode.field "ref" Decode.string)
                (Decode.field "status"
                    (chosen
                        (\tag ->
                            case tag of
                                "created" ->
                                    Just (\_ -> Pending)

                                "pending" ->
                                    Just (\_ -> Pending)

                                "running" ->
                                    Just (\_ -> Running)

                                "success" ->
                                    Just (\_ -> Passed)

                                "canceled" ->
                                    Just (\_ -> Stopped)

                                "failed" ->
                                    Just (\id -> Failed (Retry id))

                                _ ->
                                    Nothing
                        )
                        Decode.string
                    )
                )
                (Decode.oneOf [ Decode.at [ "user", "name" ] Decode.string, Decode.succeed "" ])
                (Decode.field "created_at" Decode.string)

        job =
            Decode.map3 Job
                (Decode.field "id" Decode.int)
                (Decode.field "name" Decode.string)
                (Decode.field "failed_step" (Decode.nullable Decode.string))
    in
    Sub.batch
        ([ Vercel.listTeamsFeed none (\value -> GotTeam (Decode.decodeValue (Decode.field "teams" (Decode.index 0 (Decode.field "id" Decode.string))) value |> Result.toMaybe))
         , Actions.listWorkflowRunsFeed none (\value -> GotActions (feed (Decode.field "workflow_runs" (Decode.list workflowRun)) value))
         , Gitlab.listProjectsFeed none
            (\value ->
                GotProjects
                    (Result.withDefault []
                        (Decode.decodeValue
                            (Decode.field "projects" (Decode.list (Decode.oneOf [ Decode.field "fullPath" Decode.string, Decode.field "path_with_namespace" Decode.string ])))
                            value
                        )
                    )
            )
         ]
            ++ (model.team
                    |> Maybe.map (\team -> [ Vercel.listDeploymentsFeed (Encode.object [ ( "teamId", Encode.string team ), ( "limit", Encode.int 20 ) ]) vercelFeed ])
                    |> Maybe.withDefault []
               )
            ++ List.map
                (\project -> Gitlab.listPipelinesFeed (Encode.object [ ( "id", Encode.string project ) ]) (\value ->
                        GotGitlab
                            (feed
                                (Decode.list pipeline
                                    |> Decode.map
                                        (\events ->
                                            let
                                                today =
                                                    List.maximum (List.map (\event -> String.left 10 event.time) events)
                                            in
                                            List.map
                                                (\event ->
                                                    { event
                                                        | time =
                                                            if Just (String.left 10 event.time) == today then
                                                                String.slice 11 16 event.time

                                                            else
                                                                "earlier " ++ String.slice 11 16 event.time
                                                    }
                                                )
                                                events
                                        )
                                )
                                value
                            )
                    )
                )
                (List.take 1 model.projects)
            ++ (run
                    |> Maybe.map (\id -> [ Actions.listWorkflowJobsFeed (Encode.object [ ( "run_id", Encode.int id ) ]) (\value -> GotJobs (feed (Decode.field "jobs" (Decode.list job)) value)) ])
                    |> Maybe.withDefault []
               )
            ++ (failedJob
                    |> Maybe.map (\id -> [ Actions.getJobLogsFeed (Encode.object [ ( "job_id", Encode.int id ) ]) (\value -> GotLog (feed (Decode.field "lines" (Decode.list Decode.string)) value)) ])
                    |> Maybe.withDefault []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotTeam team ->
            ( { model | team = team }, Cmd.none )

        GotVercel events ->
            ( { model | vercel = events }, Cmd.none )

        GotActions events ->
            ( { model | actions = events }, Cmd.none )

        GotGitlab events ->
            ( { model | gitlab = events }, Cmd.none )

        GotProjects projects ->
            ( { model | projects = projects }, Cmd.none )

        GotJobs jobs ->
            ( { model | jobs = jobs }, Cmd.none )

        GotLog lines ->
            ( { model | log = lines }, Cmd.none )

        Inspect id ->
            ( { model | focus = Picked id, jobs = Waiting, log = Waiting }, Cmd.none )

        Run fix ->
            ( { model | outcome = Asking fix }
            , Live.attempt (Ran fix)
                (case fix of
                    Redeploy rebuild ->
                        Vercel.createDeployment
                            (Encode.object
                                [ ( "teamId", Encode.string rebuild.team )
                                , ( "requestBody"
                                  , Encode.object
                                        [ ( "name", Encode.string rebuild.project )
                                        , ( "deploymentId", Encode.string rebuild.id )
                                        , ( "target", Encode.string rebuild.target )
                                        ]
                                  )
                                ]
                            )

                    Rerun id ->
                        Actions.rerunFailedJobs (Encode.object [ ( "run_id", Encode.int id ) ])

                    Retry id ->
                        Gitlab.savePipeline
                            (Encode.object
                                (List.map (\project -> ( "project_id", Encode.string project )) (List.take 1 model.projects)
                                    ++ [ ( "pipeline_id", Encode.int id ), ( "action", Encode.string "retry" ) ]
                                )
                            )
                )
            )

        Ran fix (Ok _) ->
            ( { model | outcome = Did fix }, Cmd.none )

        Ran fix (Err why) ->
            ( { model | outcome = Refused fix why }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        events =
            timeline model

        described fix =
            case fix of
                Redeploy rebuild ->
                    "Vercel: redeploy " ++ rebuild.id

                Rerun id ->
                    "Actions: rerun the failed jobs of run " ++ String.fromInt id

                Retry id ->
                    "GitLab: retry pipeline " ++ String.fromInt id

        outcome =
            case model.outcome of
                Quiet ->
                    []

                Asking fix ->
                    [ Widget.loading Widget.Active (described fix ++ ": waiting for confirmation") ]

                Did fix ->
                    [ Widget.notification Widget.Success (described fix) "started" ]

                Refused fix why ->
                    [ Widget.notification Widget.Error (described fix) why ]

        broken =
            [ ( "Vercel", model.vercel ), ( "GitHub Actions", model.actions ), ( "GitLab", model.gitlab ) ]
                |> List.filterMap
                    (\( name, data ) ->
                        case data of
                            Broken why ->
                                Just { kind = Widget.Error, title = name, text = why }

                            _ ->
                                Nothing
                    )

        count pick =
            toFloat (List.length (List.filter (\event -> pick event.verdict) events))

        origin event =
            case event.origin of
                FromVercel ->
                    "Vercel"

                FromActions ->
                    "GitHub Actions"

                FromGitlab ->
                    "GitLab"

        verdict event =
            case event.verdict of
                Pending ->
                    Widget.tag Widget.CoolGray "queued"

                Running ->
                    Widget.tag Widget.Blue "running"

                Passed ->
                    Widget.tag Widget.Green "passed"

                Stopped ->
                    Widget.tag Widget.WarmGray "canceled"

                Failed _ ->
                    Widget.tag Widget.Red "failed"

        step event =
            case event.verdict of
                Pending ->
                    Widget.Incomplete

                Running ->
                    Widget.Current

                Passed ->
                    Widget.Complete

                Stopped ->
                    Widget.Incomplete

                Failed _ ->
                    Widget.Invalid

        action event =
            case event.verdict of
                Failed (Rerun id) ->
                    Widget.line
                        [ Widget.button "Rerun failed" (Run (Rerun id))
                        , Widget.link "Why" (Inspect id)
                        ]

                Failed (Retry id) ->
                    Widget.button "Retry" (Run (Retry id))

                Failed (Redeploy id) ->
                    Widget.button "Redeploy" (Run (Redeploy id))

                _ ->
                    Widget.muted ""

        explained =
            case ( model.jobs, model.log ) of
                ( Ready jobs, Ready lines ) ->
                    Widget.card
                        (jobs
                            |> List.filterMap (\job -> job.failedAt |> Maybe.map (\at -> job.name ++ " — " ++ at))
                            |> List.head
                            |> Maybe.withDefault "Failed job"
                        )
                        (Widget.code (String.join "\n" lines))
                        []

                ( Broken why, _ ) ->
                    Widget.emptyState Widget.Unexpected "Could not read jobs" why []

                ( _, Broken why ) ->
                    Widget.emptyState Widget.Unexpected "Could not read the log" why []

                _ ->
                    Widget.skeleton 4
    in
    Widget.screen "Deploys"
        (Widget.page
            { title = "Deploys and CI"
            , subtitle = "Vercel, GitHub Actions and GitLab in one feed"
            , actions = []
            , body =
                Widget.column
                    (outcome
                        ++ [ Widget.notifications broken
                           , Widget.dashboard
                                [ Widget.metric "Failed"
                                    (count
                                        (\state ->
                                            case state of
                                                Failed _ ->
                                                    True

                                                _ ->
                                                    False
                                        )
                                    )
                                , Widget.metric "Running" (count (\state -> state == Running))
                                , Widget.metric "Queued" (count (\state -> state == Pending))
                                , Widget.metric "Passed" (count (\state -> state == Passed))
                                ]
                           , Widget.tabs
                                [ ( "Feed"
                                  , if List.isEmpty events then
                                        Widget.skeleton 6

                                    else
                                        Widget.table [ "Time", "Where", "What", "Branch", "Author", "Status", "" ]
                                            (List.map
                                                (\event ->
                                                    [ Widget.muted event.time
                                                    , Widget.text (origin event)
                                                    , Widget.text event.title
                                                    , Widget.code event.ref
                                                    , Widget.muted event.author
                                                    , verdict event
                                                    , action event
                                                    ]
                                                )
                                                events
                                            )
                                  )
                                , ( "Timeline"
                                  , Widget.timeline
                                        (List.map
                                            (\event -> { label = event.time ++ " · " ++ event.title, note = origin event ++ " · " ++ event.ref ++ " · " ++ event.author, step = step event })
                                            events
                                        )
                                  )
                                , ( "Why CI failed", explained )
                                ]
                           ]
                    )
            }
        )
