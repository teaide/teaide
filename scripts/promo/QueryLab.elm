module QueryLab exposing (main)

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
        { init =
            ( { sql = "CREATE TABLE users (\n  id INT PRIMARY KEY,\n  name TEXT NOT NULL,\n  email TEXT\n);\n\n-- @user_by_email\nSELECT id, name\nFROM users\nWHERE email = @email;\n"
              , gen = "caml"
              , dialect = "mysql"
              , run = NotRun
              }
            , Cmd.none
            )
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
            again { model | gen = gen }

        PickedDialect dialect ->
            again { model | dialect = dialect }

        Pressed ->
            run model

        Answered feed ->
            ( { model | run = Ran feed }, Cmd.none )


again : Model -> ( Model, Cmd Msg )
again model =
    case model.run of
        NotRun ->
            ( model, Cmd.none )

        _ ->
            run model


run : Model -> ( Model, Cmd Msg )
run model =
    let
        cli generator =
            "_build/default/src/cli.exe -no-header -gen " ++ generator ++ " -dialect " ++ model.dialect ++ " - 2>&1 <<'SQL'\n" ++ model.sql ++ "\nSQL\n"
    in
    ( { model | run = Running }
    , Terminal.runCommandOnce (Encode.object [ ( "command", Encode.string (cli "xml" ++ "echo @@generated\n" ++ cli model.gen) ) ]) Answered
    )


view : Model -> Widget Msg
view model =
    Widget.split "query-lab"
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

        sqlLines =
            String.lines model.sql

        lineOf fragment =
            let
                first =
                    String.trim (Maybe.withDefault "" (List.head (String.lines fragment)))
            in
            Maybe.withDefault 1
                (List.head
                    (List.filterMap
                        (\( index, text ) ->
                            if first /= "" && String.contains first text then
                                Just (index + 1)

                            else
                                Nothing
                        )
                        (List.indexedMap Tuple.pair sqlLines)
                    )
                )

        errors =
            problems lineOf (String.lines described)

        statements =
            List.filterMap statement (List.drop 1 (String.split "<stmt " described))

        generatedLines =
            String.lines generated

        signature name =
            case model.gen of
                "caml" ->
                    found (\line -> String.startsWith ("  let " ++ name ++ " db") line) generatedLines
                        |> Maybe.map (\line -> String.trim (String.replace " =" "" (String.replace "  let " "" line)))

                "java" ->
                    found (\line -> String.contains (" " ++ name ++ "(") line && String.contains "public" line) generatedLines
                        |> Maybe.map (\line -> String.trim (String.replace " throws SQLException" "" line))

                "cxx" ->
                    List.head (List.drop 1 (String.split ("struct " ++ name ++ "\n") generated))
                        |> Maybe.andThen (\rest -> found (String.contains "bool operator()(") (String.lines rest))
                        |> Maybe.map (\line -> String.trim (String.replace "operator()" name line))

                _ ->
                    Nothing

        typed pairs =
            case pairs of
                [] ->
                    "none"

                _ ->
                    String.join ", " (List.map (\( name, kind ) -> name ++ " : " ++ kind) pairs)

        shown =
            List.filter (\each -> not (List.isEmpty each.params && List.isEmpty each.row)) statements
    in
    Widget.column
        (Widget.line
            [ Widget.tag
                (if List.isEmpty errors then
                    Widget.Green

                 else
                    Widget.Red
                )
                (if List.isEmpty errors then
                    "ok"

                 else if List.length errors == 1 then
                    "1 error"

                 else
                    String.fromInt (List.length errors) ++ " errors"
                )
            , Widget.muted (model.gen ++ " · " ++ model.dialect ++ " · " ++ String.fromInt answer.durationMs ++ " ms")
            ]
            :: (case errors of
                    [] ->
                        []

                    _ ->
                        [ Widget.panel "Errors"
                            [ Widget.keyedTable [ "Line", "Error" ] (List.map (\( line, message ) -> ( String.fromInt line ++ message, [ Widget.text ("Line " ++ String.fromInt line), Widget.text message ] )) errors) ]
                        ]
               )
            ++ List.map
                (\each ->
                    Widget.panel each.name
                        [ Widget.keyValueWith
                            [ ( "Signature", Widget.text (Maybe.withDefault "—" (signature each.name)) )
                            , ( "Params", Widget.text (typed each.params) )
                            , ( "Row", Widget.text (typed each.row) )
                            ]
                        ]
                )
                (if List.isEmpty errors then
                    shown

                 else
                    []
                )
            ++ (if List.isEmpty errors then
                    [ Widget.details ("Generated " ++ model.gen) (Widget.code generated) ]

                else
                    []
               )
        )


found : (String -> Bool) -> List String -> Maybe String
found matches lines =
    List.head (List.filter matches lines)


problems : (String -> Int) -> List String -> List ( Int, String )
problems lineOf lines =
    case lines of
        [] ->
            []

        first :: rest ->
            if String.startsWith "==> " first then
                let
                    start =
                        lineOf (String.dropLeft 4 first)

                    position =
                        found (String.startsWith "Position ") rest

                    at =
                        position
                            |> Maybe.andThen (\text -> List.head (String.split ":" (String.dropLeft 9 text)))
                            |> Maybe.andThen String.toInt
                            |> Maybe.withDefault 1

                    near =
                        position
                            |> Maybe.andThen (\text -> List.head (List.drop 1 (String.split "Tokens: " text)))
                            |> Maybe.map (\tokens -> "syntax error near “" ++ String.trim tokens ++ "”")
                            |> Maybe.withDefault "syntax error"
                in
                ( start + at - 1, near ) :: problems lineOf (List.drop 1 rest)

            else if String.startsWith "Feature " first then
                case String.split " at " first of
                    said :: fragment :: _ ->
                        ( lineOf fragment, String.replace "Feature " "" said ) :: problems lineOf rest

                    _ ->
                        ( 1, first ) :: problems lineOf rest

            else if String.startsWith "Failed : " first then
                let
                    reason =
                        found (String.startsWith "Fatal error") rest
                            |> Maybe.map (\text -> String.replace "\")" "" (String.replace "Fatal error: exception Failure(\"" "" text))
                            |> Maybe.withDefault "failed"
                in
                ( lineOf (String.dropLeft 9 first), reason ) :: problems lineOf rest

            else
                problems lineOf rest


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
    List.filterMap
        (\piece ->
            Maybe.map2
                (\name kind ->
                    ( name
                    , if String.contains "nullable=\"true\"" (Maybe.withDefault "" (List.head (String.split "/>" piece))) then
                        kind ++ "?"

                      else
                        kind
                    )
                )
                (attribute "name" piece)
                (attribute "type" piece)
        )
        (List.drop 1 (String.split "<value " text))


attribute : String -> String -> Maybe String
attribute key text =
    case String.split (key ++ "=\"") text of
        _ :: rest :: _ ->
            List.head (String.split "\"" rest)

        _ ->
            Nothing
