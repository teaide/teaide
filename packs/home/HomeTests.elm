module HomeTests exposing (main)

{-| The Home screen's tests tile: the project's last test run. It is its own widget so that a project whose Tests integration is off still has a home screen.
-}

import Action
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Tests
import Widget exposing (TileSize(..))


{-| The project's last test run, if any: still running, or finished with its counts.
-}
type Testing
    = Unlisted
    | NeverRan
    | Running { passed : Int, failed : Int }
    | Finished { passed : Int, failed : Int, skipped : Int }


type Msg
    = GotRuns Decode.Value


main : Live.Program Testing Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Unlisted, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Tests.testsRunsFeed (Encode.object []) GotRuns
        }


update : Msg -> Testing -> ( Testing, Cmd Msg )
update msg testing =
    case msg of
        GotRuns value ->
            let
                run =
                    Decode.map4
                        (\state passed failed skipped ->
                            if state == "running" || state == "watching" then
                                Running { passed = passed, failed = failed }

                            else
                                Finished { passed = passed, failed = failed, skipped = skipped }
                        )
                        (Decode.field "state" Decode.string)
                        (Decode.field "passed" Decode.int)
                        (Decode.field "failed" Decode.int)
                        (Decode.oneOf [ Decode.field "skipped" Decode.int, Decode.succeed 0 ])

                read =
                    Decode.field "runs" (Decode.map (Maybe.withDefault NeverRan << List.head) (Decode.list run))
            in
            ( Result.withDefault testing (Decode.decodeValue read value), Cmd.none )


view : Testing -> Widget.Widget Msg
view testing =
    let
        counts passed failed =
            [ Widget.tonedStat
                (if failed > 0 then
                    Widget.Danger

                 else
                    Widget.Normal
                )
                "failed"
                (String.fromInt failed)
            , Widget.stat "passed" (String.fromInt passed)
            ]

        said =
            case testing of
                Unlisted ->
                    [ Widget.label "Tests", Widget.skeleton 1 ]

                NeverRan ->
                    [ Widget.label "No test run yet", Widget.muted "Runs from the terminal show here" ]

                Running run ->
                    counts run.passed run.failed ++ [ Widget.muted "Running…" ]

                Finished run ->
                    counts run.passed run.failed
                        ++ [ Widget.muted
                                (if run.failed > 0 then
                                    "Last run failed"

                                 else if run.skipped > 0 then
                                    "Last run passed · " ++ String.fromInt run.skipped ++ " skipped"

                                 else
                                    "Last run passed"
                                )
                           ]
    in
    Widget.liveTile
        { badge = Nothing
        , faces = [ ( Medium, [ Widget.column said ] ), ( Wide, [ Widget.column said ] ), ( Large, [ Widget.column said ] ) ]
        }
        (Widget.column (Widget.paneBar [ Widget.iconButton Widget.TerminalIcon "Open the terminal" (Action.Show "terminal") ] :: said))
