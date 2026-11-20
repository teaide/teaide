module Status exposing (main)

import Bus exposing (State(..))
import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Lsp
import Ocaml
import Tests
import Widget


{-| Where the build watch stands, and what it found.
-}
type alias Build =
    { state : String, seconds : Float, errors : Int, warnings : Int }


{-| The latest test run, or none yet.
-}
type Run
    = NoRun
    | Ran { state : String, passed : Int, failed : Int, skipped : Int }


{-| What the OCaml language server is doing: running with its slowest method so far, or not.
-}
type Server
    = Serving { slowest : Maybe ( String, Int ), calls : Int }
    | NotServing String


type Model
    = Model { build : Feed Build, suites : Feed Int, run : Feed Run, server : Feed Server }


type Msg
    = GotBuild Decode.Value
    | GotSuites Decode.Value
    | GotRuns Decode.Value
    | GotServers Decode.Value


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { build = Waiting, suites = Waiting, run = Waiting, server = Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \_ ->
                Sub.batch
                    [ Ocaml.ocamlProblemsFeed (Encode.object []) GotBuild
                    , Tests.testsDiscoverFeed (Encode.object []) GotSuites
                    , Tests.testsRunsFeed (Encode.object []) GotRuns
                    , Lsp.lspStatusFeed (Encode.object []) GotServers
                    ]
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        GotBuild value ->
            let
                counted severity =
                    Decode.map (List.length << List.filter ((==) severity)) (Decode.list (Decode.field "severity" Decode.string))

                build =
                    Decode.map4 Build
                        (Decode.field "state" Decode.string)
                        (Decode.map (Maybe.withDefault 0) (Decode.maybe (Decode.field "seconds" Decode.float)))
                        (Decode.field "problems" (counted "error"))
                        (Decode.field "problems" (counted "warning"))
            in
            ( Model { model | build = Feed.decode build value }, Cmd.none )

        GotSuites value ->
            ( Model { model | suites = Feed.decode (Decode.field "suites" (Decode.map List.sum (Decode.list (Decode.field "tests" (Decode.map List.length (Decode.list Decode.value)))))) value }, Cmd.none )

        GotRuns value ->
            let
                run =
                    Decode.map4 (\state passed failed skipped -> Ran { state = state, passed = passed, failed = failed, skipped = skipped })
                        (Decode.field "state" Decode.string)
                        (Decode.field "passed" Decode.int)
                        (Decode.field "failed" Decode.int)
                        (Decode.field "skipped" Decode.int)
            in
            ( Model { model | run = Feed.decode (Decode.field "runs" (Decode.map (Maybe.withDefault NoRun << List.head) (Decode.list run))) value }, Cmd.none )

        GotServers value ->
            let
                latency =
                    Decode.map3 (\name p95 count -> ( ( name, p95 ), count ))
                        (Decode.field "method" Decode.string)
                        (Decode.field "p95Ms" Decode.int)
                        (Decode.field "count" Decode.int)

                server =
                    Decode.map2 Tuple.pair (Decode.field "state" Decode.string) (Decode.map (Maybe.withDefault []) (Decode.maybe (Decode.field "latency" (Decode.list latency))))
                        |> Decode.map
                            (\( state, latencies ) ->
                                if state == "running" then
                                    Serving
                                        { slowest = List.head (List.reverse (List.sortBy Tuple.second (List.map Tuple.first latencies)))
                                        , calls = List.sum (List.map Tuple.second latencies)
                                        }

                                else
                                    NotServing state
                            )

                ocaml =
                    Decode.list (Decode.map2 Tuple.pair (Decode.field "language" Decode.string) server)
                        |> Decode.map (List.filter (\( language, _ ) -> language == "ocaml") >> List.head >> Maybe.map Tuple.second >> Maybe.withDefault (NotServing "missing"))
            in
            ( Model { model | server = Feed.decode (Decode.field "servers" ocaml) value }, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        tile span title body =
            ( span, Widget.tile (Widget.label title :: body) )

        pending feed body =
            case feed of
                Waiting ->
                    [ Widget.skeleton 2 ]

                Ready data ->
                    body data

                Refused error ->
                    [ Widget.status Failed "no answer", Widget.muted (Encode.encode 0 error) ]

                Garbled report ->
                    [ Widget.status Failed "unreadable answer", Widget.muted report ]

        buildTile =
            tile 5 "Build"
                (pending model.build
                    (\build ->
                        [ case ( build.state, build.errors ) of
                            ( "building", _ ) ->
                                Widget.status Running "dune build @check"

                            ( _, 0 ) ->
                                Widget.status Done ("passed in " ++ String.fromFloat build.seconds ++ " s")

                            _ ->
                                Widget.status Failed "does not build"
                        , Widget.line [ Widget.stat "Errors" (String.fromInt build.errors), Widget.stat "Warnings" (String.fromInt build.warnings) ]
                        ]
                    )
                )

        testsTile =
            tile 5 "Tests"
                (pending model.run
                    (\run ->
                        case run of
                            NoRun ->
                                [ Widget.status Queued "not run yet", Widget.stat "Tests found" (String.fromInt (Feed.withDefault 0 model.suites)) ]

                            Ran found ->
                                [ case ( found.state, found.failed ) of
                                    ( "running", _ ) ->
                                        Widget.status Running "running"

                                    ( _, 0 ) ->
                                        Widget.status Done (String.fromInt found.passed ++ " passed")

                                    _ ->
                                        Widget.status Failed (String.fromInt found.failed ++ " failed")
                                , Widget.line [ Widget.stat "Passed" (String.fromInt found.passed), Widget.stat "Failed" (String.fromInt found.failed), Widget.stat "Skipped" (String.fromInt found.skipped) ]
                                ]
                    )
                )

        serverTile =
            tile 6 "OCaml LSP"
                (pending model.server
                    (\server ->
                        case server of
                            Serving serving ->
                                [ Widget.status Done "ocamllsp answers"
                                , Widget.line
                                    (Widget.stat "Calls" (String.fromInt serving.calls)
                                        :: Maybe.withDefault [] (Maybe.map (\( name, p95 ) -> [ Widget.stat ("Slowest p95 " ++ name) (String.fromInt p95 ++ " ms") ]) serving.slowest)
                                    )
                                ]

                            NotServing state ->
                                [ Widget.status Stopped ("ocamllsp is " ++ state), Widget.muted "It starts with the first OCaml file opened." ]
                    )
                )
    in
    Widget.panel "Project status" [ Widget.grid [ buildTile, testsTile, serverTile ] ]
