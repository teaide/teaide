module RegressionBoard exposing (main)

import Feed exposing (Feed)
import Json.Encode as Encode
import Live
import Terminal
import Widget exposing (Widget)
import Workspace


type alias Model =
    { listed : Feed Workspace.DirectoryTree, run : Run, picked : String }


type Run
    = NotRun
    | Running
    | Ran (Feed Terminal.RunCommand)


type Msg
    = Listed (Feed Workspace.DirectoryTree)
    | Pressed
    | Answered (Feed Terminal.RunCommand)
    | Picked String


type Verdict
    = Passed
    | Failed { actual : String, expected : String }


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { listed = Feed.Waiting, run = Running, picked = "" }, runAll )
        , update = update
        , view = view
        , subscriptions = \_ -> Workspace.directoryTreeLive (Encode.object []) Listed
        }


folder : String
folder =
    "test/"


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Listed feed ->
            ( { model | listed = feed }, Cmd.none )

        Pressed ->
            ( { model | run = Running }, runAll )

        Answered feed ->
            ( { model | run = Ran feed }, Cmd.none )

        Picked name ->
            ( { model | picked = name }, Cmd.none )


runAll : Cmd Msg
runAll =
    Terminal.runCommandOnce
                (Encode.object
                    [ ( "command"
                      , Encode.string
                            ("for f in "
                                ++ folder
                                ++ "*.sql; do n=$(basename \"$f\" .sql); echo \"@@test $n\"; out=\"${TMPDIR:-/tmp}/board-$n.xml\"; "
                                ++ "_build/default/src/cli.exe -no-header -params named -gen xml \"$f\" > \"$out\" 2>&1; "
                                ++ "if cmp -s \"$out\" \""
                                ++ folder
                                ++ "out/$n.xml\"; then echo @@pass; else echo @@fail; cat \"$out\"; echo @@expected; cat \""
                                ++ folder
                                ++ "out/$n.xml\"; fi; done"
                            )
                      )
                    ]
                )
                Answered


verdicts : String -> List ( String, Verdict )
verdicts output =
    List.filterMap
        (\chunk ->
            case String.lines chunk of
                name :: "@@pass" :: _ ->
                    Just ( String.trim name, Passed )

                name :: "@@fail" :: rest ->
                    let
                        ( actual, expected ) =
                            case String.split "@@expected\n" (String.join "\n" rest) of
                                got :: wanted :: _ ->
                                    ( got, wanted )

                                _ ->
                                    ( String.join "\n" rest, "" )
                    in
                    Just ( String.trim name, Failed { actual = actual, expected = expected } )

                _ ->
                    Nothing
        )
        (List.drop 1 (String.split "@@test " output))


view : Model -> Widget Msg
view model =
    case model.listed of
        Feed.Waiting ->
            Widget.skeleton 4

        Feed.Refused error ->
            Widget.notification Widget.Error "The workspace refused" (Feed.reason error)

        Feed.Garbled report ->
            Widget.notification Widget.Error "The answer did not fit" report

        Feed.Ready tree ->
            case List.filter (\entry -> String.startsWith folder entry.path && not (String.contains "/" (String.dropLeft (String.length folder) entry.path)) && String.endsWith ".sql" entry.path && entry.kind == "file") tree.entries of
                [] ->
                    Widget.emptyState Widget.NoData "No tests" ("Nothing matches " ++ folder ++ "*.sql.") []

                tests ->
                    board model (List.map (\entry -> String.dropRight 4 entry.name) tests)


board : Model -> List String -> Widget Msg
board model tests =
    let
        found =
            case model.run of
                Ran (Feed.Ready answer) ->
                    verdicts answer.output

                _ ->
                    []

        failed =
            List.filter (\( _, verdict ) -> verdict /= Passed) found

        status name =
            case ( model.run, List.head (List.filter (\( known, _ ) -> known == name) found) ) of
                ( _, Just ( _, Passed ) ) ->
                    Widget.tag Widget.Green "pass"

                ( _, Just ( _, Failed _ ) ) ->
                    Widget.tag Widget.Red "fail"

                ( Running, Nothing ) ->
                    Widget.loading Widget.Active ""

                ( _, Nothing ) ->
                    Widget.tag Widget.Gray "not run"

        summary =
            case model.run of
                NotRun ->
                    Widget.muted (String.fromInt (List.length tests) ++ " tests in " ++ folder ++ ", compared with " ++ folder ++ "out/*.xml")

                Running ->
                    Widget.loading Widget.Active "Running cli.exe -gen xml…"

                Ran (Feed.Ready _) ->
                    Widget.muted (String.fromInt (List.length found - List.length failed) ++ " passed · " ++ String.fromInt (List.length failed) ++ " failed")

                Ran (Feed.Refused error) ->
                    Widget.notification Widget.Error "The terminal did not run it" (Feed.reason error)

                Ran (Feed.Garbled report) ->
                    Widget.notification Widget.Error "The answer did not fit" report

                Ran Feed.Waiting ->
                    Widget.loading Widget.Active "Running cli.exe -gen xml…"

        shown =
            case List.head (List.filter (\( name, _ ) -> name == model.picked) failed) of
                Just ( name, Failed difference ) ->
                    [ Widget.panel ("Diff of " ++ name ++ ".xml")
                        [ Widget.codeDiff (folder ++ "out/" ++ name ++ ".xml") "xml" difference.expected difference.actual ]
                    ]

                _ ->
                    []
    in
    Widget.column
        ([ Widget.line [ Widget.button "Run all" Pressed, summary ]
         , Widget.keyedTable [ "Test", "Status" ]
            (List.map
                (\name ->
                    ( name
                    , [ Widget.link name (Picked name)
                      , status name
                      ]
                    )
                )
                (List.filter (\name -> List.any (\( known, _ ) -> known == name) failed) tests
                    ++ List.filter (\name -> not (List.any (\( known, _ ) -> known == name) failed)) tests
                )
            )
         ]
            ++ shown
        )
