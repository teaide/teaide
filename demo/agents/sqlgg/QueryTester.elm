module QueryTester exposing (main)

import Feed exposing (Feed)
import Json.Encode as Encode
import Live
import Terminal
import Widget exposing (Widget)


type alias Model =
    { sql : String, gen : String, dialect : String, run : Run }


type Run
    = NotRun
    | Running
    | Ran (Feed Terminal.RunCommand)


type Msg
    = Edited String
    | Saved String
    | PickedGen String
    | PickedDialect String
    | Pressed
    | Answered (Feed Terminal.RunCommand)


type alias Statement =
    { name : String, params : List ( String, String ), row : List ( String, String ) }


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { sql = "-- @user_by_email\nSELECT id, name FROM users WHERE email = @email;\n", gen = "caml", dialect = "mysql", run = NotRun }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Edited text ->
            ( { model | sql = text }, Cmd.none )

        Saved text ->
            run { model | sql = text }

        PickedGen gen ->
            ( { model | gen = gen }, Cmd.none )

        PickedDialect dialect ->
            ( { model | dialect = dialect }, Cmd.none )

        Pressed ->
            run model

        Answered feed ->
            ( { model | run = Ran feed }, Cmd.none )


run : Model -> ( Model, Cmd Msg )
run model =
    let
        cli generator =
            "_build/default/src/cli.exe -gen " ++ generator ++ " -dialect " ++ model.dialect ++ " - <<'SQL'\n" ++ model.sql ++ "\nSQL\n"
    in
    ( { model | run = Running }
    , Terminal.runCommandOnce (Encode.object [ ( "command", Encode.string (cli "xml" ++ "echo @@generated\n" ++ cli model.gen) ) ]) Answered
    )


view : Model -> Widget Msg
view model =
    Widget.split "query-tester"
        Widget.Across
        [ { key = "sql", extent = Widget.Share 1, least = 120, most = Nothing, body = query model }
        , { key = "result", extent = Widget.Share 1, least = 120, most = Nothing, body = Widget.column [ result model ] }
        ]


query : Model -> Widget Msg
query model =
    Widget.column
        [ Widget.line
            [ Widget.select "Generator" [ "caml", "cxx", "java", "xml" ] model.gen PickedGen
            , Widget.select "Dialect" [ "mysql", "postgresql", "sqlite", "tidb" ] model.dialect PickedDialect
            ]
        , Widget.editableEditor "query.sql" "sql" model.sql Edited Saved
        , Widget.line [ Widget.button "Run cli.exe" Pressed, Widget.muted "or ⌘S in the editor" ]
        ]


result : Model -> Widget Msg
result model =
    case model.run of
        NotRun ->
            Widget.emptyState Widget.NoData "Not run yet" "Run cli.exe to see the signature, parameters and row type of each query." []

        Running ->
            Widget.loading Widget.Active "Running cli.exe…"

        Ran Feed.Waiting ->
            Widget.loading Widget.Active "Running cli.exe…"

        Ran (Feed.Refused error) ->
            Widget.notification Widget.Error "The terminal did not run it" (Feed.reason error)

        Ran (Feed.Garbled report) ->
            Widget.notification Widget.Error "The answer did not fit" report

        Ran (Feed.Ready answer) ->
            ran model answer


ran : Model -> Terminal.RunCommand -> Widget Msg
ran model answer =
    let
        ( described, generated ) =
            case String.split "@@generated\n" answer.output of
                xml :: code :: _ ->
                    ( xml, code )

                _ ->
                    ( answer.output, "" )

        errors =
            List.filterMap errorLine (String.lines described)

        statements =
            List.filterMap statement (List.drop 1 (String.split "<stmt " described))

        signature name =
            Maybe.withDefault "" (List.head (List.filter (\line -> String.contains (name ++ " :") line || String.contains ("// " ++ name ++ "(") line) (String.lines generated)))

        typed pairs =
            case pairs of
                [] ->
                    "none"

                _ ->
                    String.join ", " (List.map (\( name, kind ) -> name ++ " : " ++ kind) pairs)
    in
    Widget.column
        (Widget.line
            [ Widget.tag
                (if answer.exitCode == 0 then
                    Widget.Green

                 else
                    Widget.Red
                )
                ("exit " ++ String.fromInt answer.exitCode)
            , Widget.muted (model.gen ++ " · " ++ model.dialect ++ " · " ++ String.fromInt answer.durationMs ++ " ms")
            ]
            :: (case errors of
                    [] ->
                        []

                    _ ->
                        [ Widget.panel
                            (String.fromInt (List.length errors) ++ " errors")
                            [ Widget.keyedTable [ "Line", "Error" ] (List.map (\( line, message ) -> ( String.fromInt line ++ message, [ Widget.text ("Line " ++ String.fromInt line), Widget.text message ] )) errors) ]
                        ]
               )
            ++ List.map
                (\found ->
                    Widget.panel found.name
                        [ Widget.keyValueWith
                            [ ( "Signature", Widget.code (signature found.name) )
                            , ( "Params", Widget.text (typed found.params) )
                            , ( "Row", Widget.text (typed found.row) )
                            ]
                        ]
                )
                statements
            ++ [ Widget.details ("Generated " ++ model.gen) (Widget.code generated) ]
        )


errorLine : String -> Maybe ( Int, String )
errorLine text =
    case String.split ": " text of
        "Error" :: at :: rest ->
            Maybe.map (\line -> ( line, String.join ": " rest )) (String.toInt (String.replace "line " "" at))

        _ ->
            Nothing


statement : String -> Maybe Statement
statement chunk =
    let
        between opening closing =
            case String.split opening chunk of
                _ :: rest :: _ ->
                    Maybe.withDefault "" (List.head (String.split closing rest))

                _ ->
                    ""
    in
    Maybe.map
        (\name -> { name = name, params = values (between "<in>" "</in>"), row = values (between "<out>" "</out>") })
        (attribute "name" chunk)


values : String -> List ( String, String )
values text =
    List.filterMap (\piece -> Maybe.map2 Tuple.pair (attribute "name" piece) (attribute "type" piece)) (List.drop 1 (String.split "<value " text))


attribute : String -> String -> Maybe String
attribute key text =
    case String.split (key ++ "=\"") text of
        _ :: rest :: _ ->
            List.head (String.split "\"" rest)

        _ ->
            Nothing
