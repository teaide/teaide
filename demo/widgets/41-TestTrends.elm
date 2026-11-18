module TestTrends exposing (main)

import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Tests
import Widget


{-| One finished or running test run, as tests_runs lists it.
-}
type alias Run =
    { id : String, state : String, started : String, duration : Int, passed : Int, failed : Int, skipped : Int }


type Msg
    = GotRuns Decode.Value


main : Live.Program (Feed (List Run)) Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Waiting, Cmd.none )
        , update =
            \(GotRuns value) _ ->
                ( Feed.decode
                    (Decode.field "runs"
                        (Decode.list
                            (Decode.map7 Run
                                (Decode.field "id" Decode.string)
                                (Decode.field "state" Decode.string)
                                (Decode.field "startedAt" Decode.string)
                                (Decode.field "durationMs" Decode.int)
                                (Decode.field "passed" Decode.int)
                                (Decode.field "failed" Decode.int)
                                (Decode.field "skipped" Decode.int)
                            )
                        )
                    )
                    value
                , Cmd.none
                )
        , view = view
        , subscriptions = \_ -> Tests.testsRunsFeed (Encode.object []) GotRuns
        }


view : Feed (List Run) -> Widget.Widget Msg
view feed =
    case feed of
        Waiting ->
            Widget.panel "Test trends" [ Widget.skeleton 6 ]

        Refused error ->
            Widget.panel "Test trends" [ Widget.notification Widget.Error "Could not list the test runs" (Encode.encode 0 error) ]

        Garbled report ->
            Widget.panel "Test trends" [ Widget.notification Widget.Error "Could not read the test runs" report ]

        Ready all ->
            let
                finished =
                    List.reverse (List.take 20 (List.filter (\run -> run.state /= "running" && run.state /= "watching" && run.passed + run.failed > 0) all))

                rate run =
                    toFloat (round (toFloat run.passed * 1000 / toFloat (max 1 (run.passed + run.failed)))) / 10

                seconds ms =
                    toFloat (round (toFloat ms / 100)) / 10

                average =
                    if List.isEmpty finished then
                        0

                    else
                        List.sum (List.map .duration finished) // List.length finished

                tag state =
                    case state of
                        "passed" ->
                            Widget.tag Widget.Green state

                        "failed" ->
                            Widget.tag Widget.Red state

                        "errored" ->
                            Widget.tag Widget.Magenta state

                        "running" ->
                            Widget.tag Widget.Blue state

                        "watching" ->
                            Widget.tag Widget.Blue state

                        _ ->
                            Widget.tag Widget.Gray state
            in
            case finished of
                [] ->
                    Widget.panel "Test trends" [ Widget.emptyState Widget.NoData "No finished runs" "Run the tests to see their pass rate and duration over time." [] ]

                _ ->
                    Widget.panel "Test trends"
                        [ Widget.dashboard
                            [ Widget.tonedMetric Widget.Good "Pass rate, last run" (List.reverse finished |> List.head |> Maybe.map rate |> Maybe.withDefault 0) "%"
                            , Widget.tonedMetric Widget.Normal "Average duration" (seconds average) "s"
                            , Widget.tonedMetric Widget.Danger "Failing runs" (toFloat (List.length (List.filter (\run -> run.failed > 0) finished))) ""
                            , Widget.metric "Runs" (toFloat (List.length finished))
                            ]
                        , Widget.grid
                            [ ( 8, Widget.card "Pass rate, %" (Widget.chart Widget.LineChart "pass rate" (List.map (\run -> { group = "pass rate", key = run.id, value = rate run }) finished)) [] )
                            , ( 8, Widget.card "Duration, s" (Widget.chart Widget.StackedBarChart "duration" (List.map (\run -> { group = "duration", key = run.id, value = seconds run.duration }) finished)) [] )
                            ]
                        , Widget.table [ "Run", "State", "Passed", "Failed", "Skipped", "Duration", "Started" ]
                            (List.map
                                (\run ->
                                    [ Widget.text run.id
                                    , tag run.state
                                    , Widget.text (String.fromInt run.passed)
                                    , Widget.text (String.fromInt run.failed)
                                    , Widget.text (String.fromInt run.skipped)
                                    , Widget.text (String.fromFloat (seconds run.duration) ++ " s")
                                    , Widget.muted (String.replace "T" " " (String.dropRight 1 run.started) ++ " UTC")
                                    ]
                                )
                                (List.take 10 all)
                            )
                        ]
