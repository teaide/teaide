module GitlabPipelines exposing (main)

import Feed
import Gitlab
import Json.Decode
import Json.Encode
import Live
import Widget


{-| Where a pipeline or a job stands.
-}
type Run
    = Queued
    | Active
    | Passed
    | Broken
    | Stopped
    | Skipped


type alias Pipeline =
    { id : Int, ref : String, run : Run, author : String, created : String }


type alias Job =
    { id : Int, name : String, stage : String, run : Run, seconds : Int }


{-| Which pipeline's jobs are shown: the latest failed one, or one the person picked.
-}
type Focus
    = LatestFailure
    | Picked Int


{-| The last change asked of GitLab and how it ended.
-}
type Outcome
    = Quiet
    | Pending String
    | Succeeded String
    | Failed String String


type alias Model =
    { projects : List String
    , pipelines : Feed.Feed (List Pipeline)
    , focus : Focus
    , jobs : Feed.Feed (List Job)
    , job : Maybe Int
    , log : Feed.Feed String
    , outcome : Outcome
    }


type Msg
    = GotProjects Json.Decode.Value
    | GotPipelines Json.Decode.Value
    | GotJobs Json.Decode.Value
    | GotLog Json.Decode.Value
    | Inspect Int
    | Read Int
    | Act String Int
    | Done String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { projects = [], pipelines = Feed.Waiting, focus = LatestFailure, jobs = Feed.Waiting, job = Nothing, log = Feed.Waiting, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Gitlab.listProjectsFeed (Json.Encode.object []) GotProjects
                        :: List.concatMap
                            (\project ->
                                Gitlab.listPipelinesFeed (Json.Encode.object [ ( "id", Json.Encode.string project ) ]) GotPipelines
                                    :: List.map
                                        (\id ->
                                            Gitlab.getPipelineFeed
                                                (Json.Encode.object
                                                    [ ( "id", Json.Encode.string project ), ( "pipeline_id", Json.Encode.int id ), ( "include", Json.Encode.list Json.Encode.string [ "jobs" ] ) ]
                                                )
                                                GotJobs
                                        )
                                        (List.filterMap identity [ focused model ])
                                    ++ List.map
                                        (\id ->
                                            Gitlab.getJobFeed
                                                (Json.Encode.object [ ( "id", Json.Encode.string project ), ( "job_id", Json.Encode.int id ), ( "include", Json.Encode.list Json.Encode.string [ "log" ] ) ])
                                                GotLog
                                        )
                                        (List.filterMap identity [ model.job ])
                            )
                            model.projects
                    )
        }


focused : Model -> Maybe Int
focused model =
    case model.focus of
        Picked id ->
            Just id

        LatestFailure ->
            let
                all =
                    Feed.withDefault [] model.pipelines
            in
            List.head (List.map .id (List.filter (\one -> one.run == Broken) all ++ all))


rows : List String -> Json.Decode.Decoder a -> Json.Decode.Decoder (List a)
rows names decoder =
    Json.Decode.oneOf (List.map (\name -> Json.Decode.field name (Json.Decode.list decoder)) names ++ [ Json.Decode.list decoder ])


run : Json.Decode.Decoder Run
run =
    Json.Decode.field "status" Json.Decode.string
        |> Json.Decode.map
            (\status ->
                case String.toLower status of
                    "running" ->
                        Active

                    "success" ->
                        Passed

                    "failed" ->
                        Broken

                    "canceled" ->
                        Stopped

                    "skipped" ->
                        Skipped

                    _ ->
                        Queued
            )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotProjects value ->
            ( { model
                | projects =
                    List.take 1
                        (Result.withDefault []
                            (Json.Decode.decodeValue
                                (rows [ "projects", "nodes" ] (Json.Decode.oneOf [ Json.Decode.field "fullPath" Json.Decode.string, Json.Decode.field "path_with_namespace" Json.Decode.string ]))
                                value
                            )
                        )
              }
            , Cmd.none
            )

        GotPipelines value ->
            ( { model
                | pipelines =
                    Feed.decode
                        (rows [ "pipelines" ]
                            (Json.Decode.map5 Pipeline
                                (Json.Decode.field "id" Json.Decode.int)
                                (Json.Decode.field "ref" Json.Decode.string)
                                run
                                (Json.Decode.oneOf [ Json.Decode.at [ "user", "name" ] Json.Decode.string, Json.Decode.succeed "" ])
                                (Json.Decode.oneOf [ Json.Decode.field "created_at" Json.Decode.string, Json.Decode.succeed "" ])
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotJobs value ->
            ( { model
                | jobs =
                    Feed.decode
                        (Json.Decode.field "jobs"
                            (rows [ "nodes" ]
                                (Json.Decode.map5 Job
                                    (Json.Decode.field "id" Json.Decode.int)
                                    (Json.Decode.field "name" Json.Decode.string)
                                    (Json.Decode.field "stage" Json.Decode.string)
                                    run
                                    (Json.Decode.oneOf [ Json.Decode.field "duration" Json.Decode.int, Json.Decode.succeed 0 ])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotLog value ->
            ( { model | log = Feed.decode (Json.Decode.oneOf [ Json.Decode.field "log" Json.Decode.string, Json.Decode.succeed "" ]) value }, Cmd.none )

        Inspect id ->
            ( { model | focus = Picked id, jobs = Feed.Waiting, job = Nothing, log = Feed.Waiting }, Cmd.none )

        Read id ->
            ( { model | job = Just id, log = Feed.Waiting }, Cmd.none )

        Act action id ->
            let
                label =
                    action ++ " pipeline #" ++ String.fromInt id
            in
            ( { model | outcome = Pending label }
            , Live.attempt (Done label)
                (Gitlab.savePipeline
                    (Json.Encode.object
                        (List.map (\project -> ( "project_id", Json.Encode.string project )) model.projects
                            ++ [ ( "pipeline_id", Json.Encode.int id ), ( "action", Json.Encode.string action ) ]
                        )
                    )
                )
            )

        Done label (Ok _) ->
            ( { model | outcome = Succeeded label }, Cmd.none )

        Done label (Err error) ->
            ( { model | outcome = Failed label error }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        runTag state =
            case state of
                Queued ->
                    Widget.tag Widget.Gray "created"

                Active ->
                    Widget.tag Widget.Blue "running"

                Passed ->
                    Widget.tag Widget.Green "passed"

                Broken ->
                    Widget.tag Widget.Red "failed"

                Stopped ->
                    Widget.tag Widget.WarmGray "canceled"

                Skipped ->
                    Widget.tag Widget.CoolGray "skipped"

        action one =
            case one.run of
                Broken ->
                    Widget.button "Retry" (Act "retry" one.id)

                Stopped ->
                    Widget.button "Retry" (Act "retry" one.id)

                Active ->
                    Widget.tonedButton Widget.Danger "Cancel" (Act "cancel" one.id)

                Queued ->
                    Widget.tonedButton Widget.Danger "Cancel" (Act "cancel" one.id)

                Passed ->
                    Widget.none

                Skipped ->
                    Widget.none

        shown draw feed =
            case feed of
                Feed.Waiting ->
                    Widget.skeleton 4

                Feed.Ready data ->
                    draw data

                Feed.Refused error ->
                    Widget.notification Widget.Error "GitLab refused" (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error "GitLab answered something unexpected" report
    in
    Widget.panel "Pipelines"
        ((case model.outcome of
            Quiet ->
                []

            Pending label ->
                [ Widget.loading Widget.Active label ]

            Succeeded label ->
                [ Widget.notification Widget.Success "Done" label ]

            Failed label error ->
                [ Widget.notification Widget.Error label error ]
         )
            ++ [ shown
                    (\list ->
                        Widget.table [ "Pipeline", "Status", "Branch", "By", "Created", "" ]
                            (List.map
                                (\one ->
                                    [ Widget.link ("#" ++ String.fromInt one.id) (Inspect one.id)
                                    , runTag one.run
                                    , Widget.code one.ref
                                    , Widget.text one.author
                                    , Widget.muted (String.left 16 (String.replace "T" " " one.created))
                                    , action one
                                    ]
                                )
                                list
                            )
                    )
                    model.pipelines
               , Widget.label ("Jobs" ++ Maybe.withDefault "" (Maybe.map (\id -> " of #" ++ String.fromInt id) (focused model)))
               , shown
                    (\jobs ->
                        Widget.table [ "Job", "Status", "Duration", "" ]
                            (List.map (\job -> [ Widget.column [ Widget.text job.name, Widget.muted job.stage ], runTag job.run, Widget.muted (String.fromInt job.seconds ++ " s"), Widget.link "Log" (Read job.id) ]) jobs)
                    )
                    model.jobs
               , case model.job of
                    Just id ->
                        shown (\log -> Widget.editor ("job-" ++ String.fromInt id ++ ".log") "text" log) model.log

                    Nothing ->
                        Widget.none
               ]
        )
