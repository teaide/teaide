module Build exposing (main)

import Bus
import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Ocaml
import Teaide
import Widget


{-| How bad a message of the compiler is.
-}
type Severity
    = Error
    | Warning
    | Alert


{-| One message of the build about a place in a file.
-}
type alias Problem =
    { path : String, line : Int, column : Int, severity : Severity, code : Maybe String, message : String }


{-| Where the latest build stands.
-}
type Phase
    = Building
    | Passed
    | Failed


{-| The latest build: its phase, how long it took and what it found; output only when it failed without a message to place.
-}
type alias Report =
    { phase : Phase, seconds : Maybe Float, problems : List Problem, output : String }


{-| A build the person asked for now, and how it went.
-}
type Asked
    = Idle
    | Asking
    | Declined String


type Model
    = Model { report : Feed Report, asked : Asked, unopened : Maybe String }


type Msg
    = GotReport Decode.Value
    | BuildNow
    | Built (Result String Decode.Value)
    | Open Problem
    | Opened (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { report = Waiting, asked = Idle, unopened = Nothing }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Ocaml.ocamlProblemsFeed (Encode.object []) GotReport
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    let
        severity =
            Decode.string
                |> Decode.andThen
                    (\word ->
                        case word of
                            "error" ->
                                Decode.succeed Error

                            "warning" ->
                                Decode.succeed Warning

                            "alert" ->
                                Decode.succeed Alert

                            other ->
                                Decode.fail other
                    )

        problem =
            Decode.map6 Problem
                (Decode.field "path" Decode.string)
                (Decode.field "line" Decode.int)
                (Decode.field "column" Decode.int)
                (Decode.field "severity" severity)
                (Decode.field "code" (Decode.nullable Decode.string))
                (Decode.field "message" Decode.string)

        phase =
            Decode.string
                |> Decode.andThen
                    (\word ->
                        case word of
                            "building" ->
                                Decode.succeed Building

                            "passed" ->
                                Decode.succeed Passed

                            "failed" ->
                                Decode.succeed Failed

                            other ->
                                Decode.fail other
                    )

        report =
            Decode.map4 Report
                (Decode.field "state" phase)
                (Decode.maybe (Decode.field "seconds" Decode.float))
                (Decode.field "problems" (Decode.list problem))
                (Decode.map (Maybe.withDefault "") (Decode.maybe (Decode.field "output" Decode.string)))
    in
    case msg of
        GotReport value ->
            ( Model { model | report = Feed.decode report value }, Cmd.none )

        BuildNow ->
            ( Model { model | asked = Asking }, Live.attempt Built (Ocaml.ocamlBuild (Encode.object [])) )

        Built (Ok value) ->
            ( Model { model | asked = Idle, report = Feed.decode report value }, Cmd.none )

        Built (Err why) ->
            ( Model { model | asked = Declined why }, Cmd.none )

        Open found ->
            ( Model model
            , Live.attempt Opened
                (Teaide.openFile (Encode.object [ ( "path", Encode.string found.path ), ( "line", Encode.int found.line ), ( "column", Encode.int found.column ) ]))
            )

        Opened (Ok _) ->
            ( Model { model | unopened = Nothing }, Cmd.none )

        Opened (Err why) ->
            ( Model { model | unopened = Just why }, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        count wanted problems =
            List.length (List.filter (\found -> found.severity == wanted) problems)

        rows problems =
            List.map
                (\found ->
                    [ Widget.link (found.path ++ ":" ++ String.fromInt found.line) (Open found)
                    , case found.severity of
                        Error ->
                            Widget.tag Widget.Red "error"

                        Warning ->
                            Widget.tag Widget.Magenta ("warning" ++ Maybe.withDefault "" (Maybe.map (\code -> " " ++ code) found.code))

                        Alert ->
                            Widget.tag Widget.Purple ("alert" ++ Maybe.withDefault "" (Maybe.map (\code -> " " ++ code) found.code))
                    , Widget.text found.message
                    ]
                )
                problems

        took report =
            Maybe.withDefault "" (Maybe.map (\seconds -> " in " ++ String.fromFloat seconds ++ " s") report.seconds)

        state =
            case model.report of
                Ready report ->
                    case report.phase of
                        Building ->
                            Widget.status Bus.Running "dune build @check"

                        Passed ->
                            Widget.status Bus.Done ("build passed" ++ took report)

                        Failed ->
                            Widget.status Bus.Failed ("build failed" ++ took report)

                Waiting ->
                    Widget.status Bus.Queued "the first build"

                Refused _ ->
                    Widget.status Bus.Failed "no build"

                Garbled _ ->
                    Widget.status Bus.Failed "unreadable answer"

        body =
            case model.report of
                Waiting ->
                    Widget.skeleton 6

                Refused error ->
                    Widget.notification Widget.Error "The build did not run" (Encode.encode 0 error)

                Garbled report ->
                    Widget.notification Widget.Error "The build answer did not read" report

                Ready report ->
                    case ( report.problems, report.phase ) of
                        ( [], Failed ) ->
                            Widget.column
                                [ Widget.notification Widget.Error "The build failed without a placed message" "dune printed this:"
                                , Widget.editor "dune build" "" report.output
                                ]

                        ( [], Building ) ->
                            Widget.loading Widget.Active "Type-checking the project with dune build @check"

                        ( [], Passed ) ->
                            Widget.emptyState Widget.NoData "The project builds" "dune build @check found no errors, warnings or alerts." []

                        ( problems, _ ) ->
                            Widget.column
                                [ Widget.line
                                    [ Widget.stat "Errors" (String.fromInt (count Error problems))
                                    , Widget.stat "Warnings" (String.fromInt (count Warning problems))
                                    , Widget.stat "Alerts" (String.fromInt (count Alert problems))
                                    ]
                                , Widget.table [ "Where", "Kind", "Message" ] (rows problems)
                                ]
    in
    Widget.panel "Build"
        [ Widget.line
            [ state
            , case model.asked of
                Asking ->
                    Widget.loading Widget.Active "Building now"

                _ ->
                    Widget.tonedButton Widget.Normal "Build now" BuildNow
            ]
        , case model.asked of
            Declined why ->
                Widget.notification Widget.Error "Build now did not run" why

            _ ->
                Widget.none
        , body
        , Maybe.withDefault Widget.none (Maybe.map (Widget.notification Widget.Error "The file did not open") model.unopened)
        ]
