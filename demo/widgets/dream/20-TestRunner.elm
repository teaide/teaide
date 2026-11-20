module TestRunner exposing (main)

import Bus
import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Ocaml
import Teaide
import Tests
import Widget


{-| Tests one framework runs together, as discovery found them.
-}
type alias Suite =
    { id : String, framework : String, path : String, tests : Int }


{-| What an expect test printed against what its source expects.
-}
type alias Comparison =
    { expected : String, actual : String }


{-| How one test ended.
-}
type Verdict
    = Passed
    | Failed String (Maybe Comparison)
    | Skipped


{-| One test's result in the latest run.
-}
type alias Outcome =
    { name : String, verdict : Verdict, path : Maybe String, line : Maybe Int }


{-| Where the latest run stands.
-}
type Progress
    = Going
    | Ended


{-| The latest run of the project's tests.
-}
type alias Run =
    { progress : Progress, passed : Int, failed : Int, skipped : Int, outcomes : List Outcome }


{-| What the person asked for.
-}
type Action
    = RunAll
    | Promote (Maybe String)


{-| The last action and how it ended.
-}
type Request
    = Quiet
    | Asking Action
    | Promoted (List String)
    | Declined Action String


type Model
    = Model { suites : Feed (List Suite), run : Feed Run, request : Request }


type Msg
    = GotSuites Decode.Value
    | GotRun Decode.Value
    | Do Action
    | Did Action (Result String Decode.Value)
    | Open String (Maybe Int)
    | Opened (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { suites = Waiting, run = Waiting, request = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \_ ->
                Sub.batch
                    [ Tests.testsDiscoverFeed (Encode.object []) GotSuites
                    , Tests.testsResultsFeed (Encode.object [ ( "run", Encode.string "latest" ) ]) GotRun
                    ]
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        GotSuites value ->
            let
                suite =
                    Decode.map4 Suite
                        (Decode.field "id" Decode.string)
                        (Decode.field "framework" Decode.string)
                        (Decode.field "path" Decode.string)
                        (Decode.field "tests" (Decode.map List.length (Decode.list Decode.value)))
            in
            ( Model { model | suites = Feed.decode (Decode.field "suites" (Decode.list suite)) value }, Cmd.none )

        GotRun value ->
            let
                verdict =
                    Decode.field "status" Decode.string
                        |> Decode.andThen
                            (\word ->
                                case word of
                                    "passed" ->
                                        Decode.succeed Passed

                                    "skipped" ->
                                        Decode.succeed Skipped

                                    "failed" ->
                                        Decode.map2 Failed
                                            (Decode.map (Maybe.withDefault "") (Decode.maybe (Decode.field "message" Decode.string)))
                                            (Decode.maybe (Decode.map2 Comparison (Decode.field "expected" Decode.string) (Decode.field "actual" Decode.string)))

                                    other ->
                                        Decode.fail other
                            )

                outcome =
                    Decode.map4 Outcome
                        (Decode.field "name" Decode.string)
                        verdict
                        (Decode.maybe (Decode.field "path" Decode.string))
                        (Decode.maybe (Decode.field "line" Decode.int))

                progress =
                    Decode.field "state" Decode.string
                        |> Decode.map
                            (\state ->
                                if state == "running" || state == "watching" then
                                    Going

                                else
                                    Ended
                            )

                run =
                    Decode.map5 Run
                        progress
                        (Decode.field "passed" Decode.int)
                        (Decode.field "failed" Decode.int)
                        (Decode.field "skipped" Decode.int)
                        (Decode.field "results" (Decode.list outcome))
            in
            ( Model { model | run = Feed.decode run value }, Cmd.none )

        Do action ->
            ( Model { model | request = Asking action }
            , Live.attempt (Did action)
                (case action of
                    RunAll ->
                        Tests.testsRun (Encode.object [])

                    Promote path ->
                        Ocaml.ocamlPromote (Encode.object (Maybe.withDefault [] (Maybe.map (\file -> [ ( "path", Encode.string file ) ]) path)))
                )
            )

        Did (Promote _) (Ok value) ->
            ( Model { model | request = Promoted (Result.withDefault [] (Decode.decodeValue (Decode.field "promoted" (Decode.list Decode.string)) value)) }, Cmd.none )

        Did RunAll (Ok _) ->
            ( Model { model | request = Quiet }, Cmd.none )

        Did action (Err why) ->
            ( Model { model | request = Declined action why }, Cmd.none )

        Open path line ->
            ( Model model
            , Live.attempt Opened
                (Teaide.openFile (Encode.object (( "path", Encode.string path ) :: Maybe.withDefault [] (Maybe.map (\at -> [ ( "line", Encode.int at ) ]) line))))
            )

        Opened _ ->
            ( Model model, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        failure outcome =
            case outcome.verdict of
                Failed message comparison ->
                    Just ( outcome, message, comparison )

                Passed ->
                    Nothing

                Skipped ->
                    Nothing

        place outcome =
            Maybe.map
                (\path -> Widget.link (path ++ Maybe.withDefault "" (Maybe.map (\at -> ":" ++ String.fromInt at) outcome.line)) (Open path outcome.line))
                outcome.path

        failed ( outcome, message, comparison ) =
            Widget.column
                [ Widget.line
                    (Widget.tag Widget.Red "failed"
                        :: Widget.label outcome.name
                        :: Maybe.withDefault [] (Maybe.map List.singleton (place outcome))
                    )
                , case comparison of
                    Just compared ->
                        Widget.codeDiff (Maybe.withDefault outcome.name outcome.path) "ocaml" compared.expected compared.actual

                    Nothing ->
                        Widget.editor (Maybe.withDefault outcome.name outcome.path) "" message
                , Maybe.withDefault Widget.none
                    (Maybe.map (\path -> Widget.tonedButton Widget.Normal ("Promote " ++ path) (Do (Promote (Just path)))) outcome.path)
                ]

        results =
            case model.run of
                Waiting ->
                    Widget.skeleton 4

                Refused _ ->
                    Widget.emptyState Widget.NoData "No run yet" "Run the tests to see their results and expect-test diffs here." []

                Garbled report ->
                    Widget.notification Widget.Error "The results did not read" report

                Ready run ->
                    Widget.column
                        [ Widget.line
                            [ case ( run.progress, run.failed ) of
                                ( Going, _ ) ->
                                    Widget.status Bus.Running "tests"

                                ( Ended, 0 ) ->
                                    Widget.status Bus.Done "all passed"

                                ( Ended, _ ) ->
                                    Widget.status Bus.Failed (String.fromInt run.failed ++ " failed")
                            , Widget.stat "Passed" (String.fromInt run.passed)
                            , Widget.stat "Failed" (String.fromInt run.failed)
                            , Widget.stat "Skipped" (String.fromInt run.skipped)
                            ]
                        , case List.filterMap failure run.outcomes of
                            [] ->
                                Widget.none

                            failures ->
                                Widget.column (List.map failed failures)
                        ]

        suites =
            case model.suites of
                Ready found ->
                    Widget.table [ "Suite", "Framework", "Tests" ]
                        (List.map (\suite -> [ Widget.code suite.path, Widget.tag Widget.Gray suite.framework, Widget.text (String.fromInt suite.tests) ]) found)

                Waiting ->
                    Widget.skeleton 3

                Refused error ->
                    Widget.notification Widget.Error "The tests were not found" (Encode.encode 0 error)

                Garbled report ->
                    Widget.notification Widget.Error "The suites did not read" report
    in
    Widget.panel "Tests"
        [ Widget.line
            [ case model.request of
                Asking RunAll ->
                    Widget.loading Widget.Active "Starting the run"

                _ ->
                    Widget.button "Run all" (Do RunAll)
            , case model.request of
                Asking (Promote _) ->
                    Widget.loading Widget.Active "Promoting"

                _ ->
                    Widget.tonedButton Widget.Normal "Promote all" (Do (Promote Nothing))
            ]
        , case model.request of
            Promoted [] ->
                Widget.notification Widget.Info "Nothing to promote" "dune promote found no corrected files."

            Promoted paths ->
                Widget.notification Widget.Success "Promoted" (String.join ", " paths)

            Declined RunAll why ->
                Widget.notification Widget.Error "The run did not start" why

            Declined (Promote _) why ->
                Widget.notification Widget.Error "dune promote failed" why

            _ ->
                Widget.none
        , results
        , Widget.details "Suites" suites
        ]
