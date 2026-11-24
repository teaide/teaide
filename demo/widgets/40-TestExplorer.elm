module TestExplorer exposing (main)

import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Teaide
import Tests
import Widget exposing (Fold(..), Icon(..))


{-| A test as discovery names it, with where it lives when known.
-}
type alias Case =
    { id : String, name : String, path : Maybe String, line : Maybe Int }


{-| Tests one framework runs together.
-}
type alias Suite =
    { id : String, framework : String, path : String, tests : List Case }


{-| The two values a failed assertion compared.
-}
type alias Comparison =
    { expected : String, actual : String }


{-| How one test ended in the shown run.
-}
type Status
    = Passed
    | Failed String (Maybe Comparison)
    | Skipped


{-| One test's result in the shown run.
-}
type alias Outcome =
    { id : String, name : String, suite : String, status : Status, duration : Maybe Int, path : Maybe String, line : Maybe Int }


{-| A suite that ended without results, with its last output.
-}
type alias Breakage =
    { suite : String, code : String, output : List String }


{-| How the shown run stands.
-}
type Progress
    = Going
    | Watching
    | Ended String


{-| The run the explorer shows.
-}
type alias Run =
    { id : String, progress : Progress, passed : Int, failed : Int, skipped : Int, done : Int, total : Maybe Int, duration : Int, outcomes : List Outcome, breakages : List Breakage }


{-| Which run the explorer follows: the newest, or the one it started.
-}
type Following
    = Latest
    | Started String


{-| What the person asked the tests integration to do.
-}
type Action
    = RunAll
    | RunFailed (List String)
    | RunOne String String
    | WatchSuite String
    | Stop String


{-| The last action and how it ended.
-}
type Request
    = Quiet
    | Asking Action
    | Declined Action String


type Model
    = Model { suites : Feed (List Suite), run : Feed Run, following : Following, picked : Maybe String, request : Request }


type Msg
    = GotSuites Decode.Value
    | GotRun Decode.Value
    | Pick String
    | Do Action
    | Did Action (Result String Decode.Value)
    | Open String (Maybe Int)
    | Opened (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { suites = Waiting, run = Waiting, following = Latest, picked = Nothing, request = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


subscriptions : Model -> Sub Msg
subscriptions (Model model) =
    Sub.batch
        [ Tests.testsDiscoverFeed (Encode.object []) GotSuites
        , Tests.testsResultsFeed
            (Encode.object
                [ ( "run"
                  , Encode.string
                        (case model.following of
                            Latest ->
                                "latest"

                            Started id ->
                                id
                        )
                  )
                ]
            )
            GotRun
        ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        Open path line ->
            ( Model model
            , Live.attempt Opened
                (Teaide.openFile
                    (Encode.object (( "path", Encode.string path ) :: Maybe.withDefault [] (Maybe.map (\at -> [ ( "line", Encode.int at ) ]) line)))
                )
            )

        Opened _ ->
            ( Model model, Cmd.none )

        GotSuites value ->
            let
                case_ =
                    Decode.map4 Case
                        (Decode.field "id" Decode.string)
                        (Decode.field "name" Decode.string)
                        (Decode.maybe (Decode.field "path" Decode.string))
                        (Decode.maybe (Decode.field "line" Decode.int))

                suite =
                    Decode.map4 Suite
                        (Decode.field "id" Decode.string)
                        (Decode.field "framework" Decode.string)
                        (Decode.field "path" Decode.string)
                        (Decode.field "tests" (Decode.list case_))
            in
            ( Model { model | suites = Feed.decode (Decode.field "suites" (Decode.list suite)) value }, Cmd.none )

        GotRun value ->
            let
                status =
                    Decode.field "status" Decode.string
                        |> Decode.andThen
                            (\tag ->
                                case tag of
                                    "passed" ->
                                        Decode.succeed Passed

                                    "skipped" ->
                                        Decode.succeed Skipped

                                    "failed" ->
                                        Decode.map2 Failed
                                            (Decode.map (Maybe.withDefault "") (Decode.maybe (Decode.field "message" Decode.string)))
                                            (Decode.maybe (Decode.map2 Comparison (Decode.field "expected" Decode.string) (Decode.field "actual" Decode.string)))

                                    _ ->
                                        Decode.fail tag
                            )

                outcome =
                    Decode.map7 Outcome
                        (Decode.field "id" Decode.string)
                        (Decode.field "name" Decode.string)
                        (Decode.field "suite" Decode.string)
                        status
                        (Decode.maybe (Decode.field "durationMs" Decode.int))
                        (Decode.maybe (Decode.field "path" Decode.string))
                        (Decode.maybe (Decode.field "line" Decode.int))

                breakage =
                    Decode.map3 Breakage
                        (Decode.field "suite" Decode.string)
                        (Decode.field "code" Decode.string)
                        (Decode.map (Maybe.withDefault []) (Decode.maybe (Decode.field "output" (Decode.list Decode.string))))

                progress =
                    Decode.field "state" Decode.string
                        |> Decode.map
                            (\state ->
                                case state of
                                    "running" ->
                                        Going

                                    "watching" ->
                                        Watching

                                    other ->
                                        Ended other
                            )

                run =
                    Decode.succeed Run
                        |> Decode.map2 (|>) (Decode.field "run" Decode.string)
                        |> Decode.map2 (|>) progress
                        |> Decode.map2 (|>) (Decode.field "passed" Decode.int)
                        |> Decode.map2 (|>) (Decode.field "failed" Decode.int)
                        |> Decode.map2 (|>) (Decode.field "skipped" Decode.int)
                        |> Decode.map2 (|>) (Decode.field "done" Decode.int)
                        |> Decode.map2 (|>) (Decode.maybe (Decode.field "total" Decode.int))
                        |> Decode.map2 (|>) (Decode.field "durationMs" Decode.int)
                        |> Decode.map2 (|>) (Decode.field "results" (Decode.list outcome))
                        |> Decode.map2 (|>) (Decode.map (Maybe.withDefault []) (Decode.maybe (Decode.field "errors" (Decode.list breakage))))
            in
            ( Model { model | run = Feed.decode run value }, Cmd.none )

        Pick id ->
            ( Model { model | picked = Just id }, Cmd.none )

        Do action ->
            ( Model { model | request = Asking action }
            , Live.attempt (Did action)
                (case action of
                    RunAll ->
                        Tests.testsRun (Encode.object [])

                    RunFailed ids ->
                        Tests.testsRun (Encode.object [ ( "ids", Encode.list Encode.string ids ) ])

                    RunOne id _ ->
                        Tests.testsRun (Encode.object [ ( "ids", Encode.list Encode.string [ id ] ) ])

                    WatchSuite id ->
                        Tests.testsRun (Encode.object [ ( "ids", Encode.list Encode.string [ id ] ), ( "watch", Encode.bool True ) ])

                    Stop run ->
                        Tests.testsStop (Encode.object [ ( "run", Encode.string run ) ])
                )
            )

        Did (Stop _) (Ok _) ->
            ( Model { model | request = Quiet }, Cmd.none )

        Did _ (Ok value) ->
            case Decode.decodeValue (Decode.field "run" Decode.string) value of
                Ok id ->
                    ( Model { model | request = Quiet, following = Started id }, Cmd.none )

                Err _ ->
                    ( Model { model | request = Quiet }, Cmd.none )

        Did action (Err why) ->
            ( Model { model | request = Declined action why }, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        duration ms =
            if ms < 1000 then
                String.fromInt ms ++ " ms"

            else
                String.fromFloat (toFloat (round (toFloat ms / 100)) / 10) ++ " s"

        run =
            case model.run of
                Ready shown ->
                    Just shown

                _ ->
                    Nothing

        outcomes =
            run |> Maybe.map .outcomes |> Maybe.withDefault []

        going =
            case run of
                Just shown ->
                    shown.progress == Going || shown.progress == Watching

                Nothing ->
                    False

        resultOf id =
            List.head (List.filter (\outcome -> outcome.id == id) outcomes)

        failedIds =
            List.filterMap
                (\outcome ->
                    case outcome.status of
                        Failed _ _ ->
                            Just outcome.id

                        _ ->
                            Nothing
                )
                outcomes

        icon status =
            case status of
                Just Passed ->
                    SuccessIcon

                Just (Failed _ _) ->
                    FailureIcon

                Just Skipped ->
                    SkippedIcon

                Nothing ->
                    if going then
                        RunningIcon

                    else
                        NotRunIcon

        suites =
            case model.suites of
                Ready all ->
                    List.map
                        (\suite ->
                            let
                                known =
                                    List.map .id suite.tests

                                extra =
                                    outcomes
                                        |> List.filter (\outcome -> outcome.suite == suite.id && not (List.member outcome.id known))
                                        |> List.map (\outcome -> { id = outcome.id, name = outcome.name, path = outcome.path, line = outcome.line })
                            in
                            { suite | tests = suite.tests ++ extra }
                        )
                        all

                _ ->
                    []

        caseBranch case_ =
            let
                found =
                    resultOf case_.id

                label =
                    case Maybe.andThen .duration found of
                        Just ms ->
                            case_.name ++ " · " ++ duration ms

                        Nothing ->
                            case_.name
            in
            Widget.iconBranch (icon (Maybe.map .status found)) Collapsed case_.id label []

        suiteStatus suite =
            let
                statuses =
                    List.filterMap (\case_ -> Maybe.map .status (resultOf case_.id)) suite.tests

                broken =
                    run |> Maybe.map (\shown -> List.any (\breakage -> breakage.suite == suite.id) shown.breakages) |> Maybe.withDefault False
            in
            if broken || List.any (\status -> status /= Passed && status /= Skipped) statuses then
                FailureIcon

            else if going && List.length statuses < List.length suite.tests then
                RunningIcon

            else if List.isEmpty statuses then
                NotRunIcon

            else
                SuccessIcon

        files suite =
            List.foldr
                (\case_ found ->
                    let
                        file =
                            Maybe.withDefault "" case_.path
                    in
                    if List.member file found then
                        found

                    else
                        file :: found
                )
                []
                suite.tests

        suiteBranch suite =
            let
                children =
                    case files suite of
                        _ :: _ :: _ ->
                            List.map
                                (\file ->
                                    Widget.iconBranch FolderIcon Expanded ("file:" ++ suite.id ++ "::" ++ file)
                                        file
                                        (List.map caseBranch (List.filter (\case_ -> Maybe.withDefault "" case_.path == file) suite.tests))
                                )
                                (files suite)

                        _ ->
                            List.map caseBranch suite.tests
            in
            Widget.iconBranch (suiteStatus suite) Expanded suite.id (suite.framework ++ " · " ++ String.dropLeft (String.length suite.framework + 1) suite.id) children

        tree =
            case model.suites of
                Ready [] ->
                    Widget.emptyState Widget.NoData "No tests found" "The project has no dune tests, Vitest, Jest, Playwright, pytest, Gradle or Maven tests." []

                Ready _ ->
                    Widget.tree "Tests" (List.map suiteBranch suites) Pick

                Refused error ->
                    Widget.notification Widget.Error "Could not discover the tests" (Encode.encode 0 error)

                Garbled report ->
                    Widget.notification Widget.Error "Could not read the tests" report

                Waiting ->
                    Widget.skeleton 8

        picked =
            case model.picked of
                Just id ->
                    Just id

                Nothing ->
                    List.head failedIds

        location path line =
            Maybe.map
                (\file -> Widget.link (file ++ Maybe.withDefault "" (Maybe.map (\at -> ":" ++ String.fromInt at) line)) (Open file line))
                path

        language path =
            case List.reverse (String.split "." (Maybe.withDefault "" path)) of
                extension :: _ :: _ ->
                    case extension of
                        "ml" ->
                            "ocaml"

                        "py" ->
                            "python"

                        "ts" ->
                            "typescript"

                        "tsx" ->
                            "typescript"

                        "java" ->
                            "java"

                        _ ->
                            "javascript"

                _ ->
                    ""

        caseDetails case_ =
            let
                found =
                    resultOf case_.id

                where_ =
                    location case_.path case_.line
            in
            Widget.column
                ([ Widget.heading case_.name
                 , Widget.line
                    [ case Maybe.map .status found of
                        Just Passed ->
                            Widget.tag Widget.Green "passed"

                        Just (Failed _ _) ->
                            Widget.tag Widget.Red "failed"

                        Just Skipped ->
                            Widget.tag Widget.Gray "skipped"

                        Nothing ->
                            Widget.tag Widget.CoolGray "not run"
                    , Widget.tonedButton Widget.Normal "Run test" (Do (RunOne case_.id case_.name))
                    ]
                 , Widget.line [ Widget.muted "Location", Maybe.withDefault (Widget.muted "unknown") where_ ]
                 , found |> Maybe.andThen .duration |> Maybe.map (\ms -> Widget.keyValue [ ( "Duration", duration ms ) ]) |> Maybe.withDefault Widget.none
                 ]
                    ++ (case Maybe.map .status found of
                            Just (Failed message comparison) ->
                                (if String.isEmpty message then
                                    []

                                 else
                                    [ Widget.label "Message", Widget.code message ]
                                )
                                    ++ (case comparison of
                                            Just compared ->
                                                [ Widget.label "Expected and actual", Widget.codeDiff (Maybe.withDefault case_.name case_.path) (language case_.path) compared.expected compared.actual ]

                                            Nothing ->
                                                []
                                       )

                            _ ->
                                []
                       )
                )

        suiteDetails suite =
            let
                inside =
                    List.filterMap (\case_ -> resultOf case_.id) suite.tests

                count wanted =
                    List.length (List.filter (\outcome -> wanted outcome.status) inside)

                broken =
                    run |> Maybe.map (\shown -> List.filter (\breakage -> breakage.suite == suite.id) shown.breakages) |> Maybe.withDefault []
            in
            Widget.column
                ([ Widget.heading suite.id
                 , Widget.line
                    ([ Widget.tonedButton Widget.Normal "Run suite" (Do (RunOne suite.id suite.id)) ]
                        ++ (if suite.framework == "dune" || suite.framework == "vitest" then
                                [ Widget.tonedButton Widget.Normal "Watch" (Do (WatchSuite suite.id)) ]

                            else
                                []
                           )
                    )
                 , Widget.keyValue
                    [ ( "Framework", suite.framework )
                    , ( "Folder", suite.path )
                    , ( "Tests", String.fromInt (List.length suite.tests) )
                    , ( "Passed", String.fromInt (count (\status -> status == Passed)) )
                    , ( "Failed", String.fromInt (count (\status -> status /= Passed && status /= Skipped)) )
                    , ( "Skipped", String.fromInt (count (\status -> status == Skipped)) )
                    ]
                 ]
                    ++ List.map (\breakage -> Widget.column [ Widget.notification Widget.Error ("No results: " ++ breakage.code) suite.id, Widget.code (String.join "\n" breakage.output) ]) broken
                )

        details =
            let
                cases =
                    List.concatMap .tests suites
            in
            case picked of
                Nothing ->
                    Widget.emptyState Widget.NoData "Pick a test" "Pick a suite or a test in the tree to see its result, failure message and diff." []

                Just id ->
                    case ( List.head (List.filter (\suite -> suite.id == id) suites), List.head (List.filter (\case_ -> case_.id == id) cases) ) of
                        ( Just suite, _ ) ->
                            suiteDetails suite

                        ( _, Just case_ ) ->
                            caseDetails case_

                        _ ->
                            Widget.muted id

        described action =
            case action of
                RunAll ->
                    "Run all tests"

                RunFailed ids ->
                    "Run " ++ String.fromInt (List.length ids) ++ " failed"

                RunOne _ name ->
                    "Run " ++ name

                WatchSuite id ->
                    "Watch " ++ id

                Stop id ->
                    "Stop " ++ id

        notice =
            case model.request of
                Quiet ->
                    []

                Asking action ->
                    [ Widget.loading Widget.Active (described action) ]

                Declined action why ->
                    [ Widget.notification Widget.Error (described action) why ]

        summary =
            case model.run of
                Ready shown ->
                    let
                        progress =
                            case ( shown.progress, shown.total ) of
                                ( Going, Just total ) ->
                                    [ Widget.progress ("Running " ++ shown.id ++ " · " ++ String.fromInt shown.done ++ " of " ++ String.fromInt total) shown.done total ]

                                ( Going, Nothing ) ->
                                    [ Widget.loading Widget.Active ("Running " ++ shown.id ++ " · " ++ String.fromInt shown.done ++ " done") ]

                                ( Watching, _ ) ->
                                    [ Widget.loading Widget.Active ("Watching " ++ shown.id ++ " for changes") ]

                                ( Ended _, _ ) ->
                                    []
                    in
                    progress
                        ++ [ Widget.dashboard
                                [ Widget.tonedMetric Widget.Good "Passed" (toFloat shown.passed) ""
                                , Widget.tonedMetric
                                    (if shown.failed > 0 then
                                        Widget.Danger

                                     else
                                        Widget.Normal
                                    )
                                    "Failed"
                                    (toFloat shown.failed)
                                    ""
                                , Widget.tonedMetric Widget.Muted "Skipped" (toFloat shown.skipped) ""
                                , Widget.tonedMetric Widget.Normal "Duration" (toFloat shown.duration / 1000) "s"
                                ]
                           ]
                        ++ List.map (\breakage -> Widget.notification Widget.Error ("No results from " ++ breakage.suite) (breakage.code ++ ": " ++ String.join " " (List.drop (List.length breakage.output - 3) breakage.output))) shown.breakages

                Refused _ ->
                    []

                Garbled report ->
                    [ Widget.notification Widget.Error "Could not read the run" report ]

                Waiting ->
                    []

        subtitle =
            case run of
                Just shown ->
                    shown.id
                        ++ " · "
                        ++ (case shown.progress of
                                Going ->
                                    "running"

                                Watching ->
                                    "watching"

                                Ended state ->
                                    state
                           )
                        ++ " · "
                        ++ String.fromInt shown.passed
                        ++ " passed, "
                        ++ String.fromInt shown.failed
                        ++ " failed, "
                        ++ String.fromInt shown.skipped
                        ++ " skipped"

                Nothing ->
                    "No runs yet"

        actions =
            (case run of
                Just shown ->
                    if going then
                        [ Widget.tonedButton Widget.Danger "Stop" (Do (Stop shown.id)) ]

                    else
                        []

                Nothing ->
                    []
            )
                ++ (if List.isEmpty failedIds then
                        []

                    else
                        [ Widget.tonedButton Widget.Normal ("Run failed (" ++ String.fromInt (List.length failedIds) ++ ")") (Do (RunFailed failedIds)) ]
                   )
                ++ [ Widget.button "Run all" (Do RunAll) ]

        tested =
            case run of
                Just shown ->
                    Widget.column
                        [ Widget.tonedStat
                            (if shown.failed > 0 then
                                Widget.Danger

                             else
                                Widget.Good
                            )
                            "failed"
                            (String.fromInt shown.failed)
                        , Widget.muted (String.fromInt shown.passed ++ " passed · " ++ duration shown.duration)
                        ]

                Nothing ->
                    Widget.column [ Widget.label "No run yet", Widget.muted "Run the tests from here" ]
    in
    Widget.liveTile
        { badge = Maybe.andThen (\shown -> if shown.failed > 0 then Just shown.failed else Nothing) run
        , faces = [ ( Widget.Small, [ tested ] ), ( Widget.Medium, [ tested ] ) ]
        }
    <|
    Widget.screen "Tests"
        (Widget.page
            { title = "Tests"
            , subtitle = subtitle
            , actions = actions
            , body = Widget.column (notice ++ summary ++ [ Widget.masterDetail tree details ])
            }
        )
