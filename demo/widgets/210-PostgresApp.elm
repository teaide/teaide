module PostgresApp exposing (main)

import Auto
import Feed
import Json.Decode
import Json.Encode
import Live
import Postgres
import Widget


{-| Whether a column accepts NULL.
-}
type Nullability
    = Nullable
    | NotNull


type alias Column =
    { name : String, kind : String, nullability : Nullability, default : Maybe String }


{-| What a constraint enforces; a foreign key names the table and columns it points at.
-}
type Rule
    = PrimaryKey
    | UniqueKey
    | ForeignKey String (List String)
    | OtherRule String


type alias Constraint =
    { name : String, rule : Rule, columns : List String }


type alias Table =
    { name : String, columns : List Column, constraints : List Constraint }


{-| What an index enforces.
-}
type Uniqueness
    = PrimaryIndex
    | UniqueIndex
    | PlainIndex


type alias Index =
    { table : String, name : String, definition : String, uniqueness : Uniqueness, size : Int, scans : Int }


type alias Stat =
    { table : String, live : Int, dead : Int, size : Int, seqScan : Int, idxScan : Int }


type alias Overview =
    { version : String, current : Int, most : Int, active : Int, uptime : String }


{-| What a statement sent to execute_sql has given so far.
-}
type Answer
    = NotRun
    | Asking
    | Answered Json.Decode.Value
    | Refused String


{-| Where the person is: the database's tables, or one table.
-}
type Place
    = Home
    | AtTable String


type alias Model =
    { overview : Feed.Feed Overview
    , tables : Feed.Feed (List Table)
    , stats : Feed.Feed (List Stat)
    , indexes : Feed.Feed (List Index)
    , place : Place
    , page : Int
    , total : Answer
    , rows : Answer
    , sql : String
    , answer : Answer
    , history : List String
    , explained : Maybe String
    , plan : Feed.Feed (List ( String, String ))
    }


type Msg
    = GotOverview Json.Decode.Value
    | GotTables Json.Decode.Value
    | GotStats Json.Decode.Value
    | GotIndexes Json.Decode.Value
    | GotPlan Json.Decode.Value
    | Open String
    | Leave
    | Turn Int
    | Counted String (Result String Json.Decode.Value)
    | Paged String Int (Result String Json.Decode.Value)
    | Run String
    | Ran String (Result String Json.Decode.Value)
    | Explain


pageSize : Int
pageSize =
    5


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { overview = Feed.Waiting
              , tables = Feed.Waiting
              , stats = Feed.Waiting
              , indexes = Feed.Waiting
              , place = Home
              , page = 1
              , total = NotRun
              , rows = NotRun
              , sql = ""
              , answer = NotRun
              , history = []
              , explained = Nothing
              , plan = Feed.Waiting
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


rows : Json.Decode.Decoder a -> Json.Decode.Decoder (List a)
rows decoder =
    Json.Decode.oneOf [ Json.Decode.list decoder, Json.Decode.map List.singleton decoder ]


number : String -> Json.Decode.Decoder Int
number key =
    Json.Decode.oneOf
        [ Json.Decode.field key Json.Decode.int
        , Json.Decode.field key Json.Decode.float |> Json.Decode.map round
        , Json.Decode.field key Json.Decode.string |> Json.Decode.map (\text -> String.toInt text |> Maybe.withDefault 0)
        , Json.Decode.succeed 0
        ]


cell : Json.Decode.Decoder String
cell =
    Json.Decode.oneOf
        [ Json.Decode.string
        , Json.Decode.int |> Json.Decode.map String.fromInt
        , Json.Decode.float |> Json.Decode.map String.fromFloat
        , Json.Decode.bool
            |> Json.Decode.map
                (\truth ->
                    if truth then
                        "true"

                    else
                        "false"
                )
        , Json.Decode.null "NULL"
        , Json.Decode.value |> Json.Decode.map (Json.Encode.encode 0)
        ]


primaryKey : Table -> List String
primaryKey table =
    table.constraints
        |> List.filter (\found -> found.rule == PrimaryKey)
        |> List.concatMap .columns


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        none =
            Json.Encode.object []
    in
    Sub.batch
        ([ Postgres.databaseOverviewFeed none GotOverview
         , Postgres.listTablesFeed (Json.Encode.object [ ( "output_format", Json.Encode.string "detailed" ) ]) GotTables
         , Postgres.listTableStatsFeed none GotStats
         , Postgres.listIndexesFeed none GotIndexes
         ]
            ++ (model.explained |> Maybe.map (\sql -> [ Postgres.getQueryPlanFeed (Json.Encode.object [ ( "query", Json.Encode.string sql ) ]) GotPlan ]) |> Maybe.withDefault [])
        )


fetch : Model -> String -> Int -> Cmd Msg
fetch model name page =
    let
        order =
            Feed.withDefault [] model.tables
                |> List.filter (\table -> table.name == name)
                |> List.head
                |> Maybe.map primaryKey
                |> Maybe.withDefault []
                |> List.head
                |> Maybe.map (\column -> " ORDER BY " ++ column)
                |> Maybe.withDefault ""

        sql =
            "SELECT * FROM " ++ name ++ order ++ " LIMIT " ++ String.fromInt pageSize ++ " OFFSET " ++ String.fromInt ((page - 1) * pageSize)
    in
    Live.attempt (Paged name page) (Postgres.executeSql (Json.Encode.object [ ( "sql", Json.Encode.string sql ) ]))


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotOverview value ->
            ( { model
                | overview =
                    Feed.decode
                        (rows
                            (Json.Decode.map5 Overview
                                (Json.Decode.oneOf [ Json.Decode.field "pg_version" Json.Decode.string, Json.Decode.succeed "PostgreSQL" ])
                                (number "current_connections")
                                (number "max_connections")
                                (number "active_connections")
                                (Json.Decode.oneOf [ Json.Decode.field "uptime" Json.Decode.string, Json.Decode.succeed "" ])
                            )
                            |> Json.Decode.andThen (\found -> List.head found |> Maybe.map Json.Decode.succeed |> Maybe.withDefault (Json.Decode.fail "no overview row"))
                        )
                        value
              }
            , Cmd.none
            )

        GotTables value ->
            let
                strings =
                    Json.Decode.oneOf [ Json.Decode.list Json.Decode.string, Json.Decode.null [], Json.Decode.succeed [] ]

                column =
                    Json.Decode.map4 Column
                        (Json.Decode.field "column_name" Json.Decode.string)
                        (Json.Decode.field "data_type" Json.Decode.string)
                        (Json.Decode.oneOf [ Json.Decode.field "is_not_nullable" Json.Decode.bool, Json.Decode.succeed False ]
                            |> Json.Decode.map
                                (\required ->
                                    if required then
                                        NotNull

                                    else
                                        Nullable
                                )
                        )
                        (Json.Decode.oneOf [ Json.Decode.field "column_default" (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ])

                constraint =
                    Json.Decode.map3 Constraint
                        (Json.Decode.field "constraint_name" Json.Decode.string)
                        (Json.Decode.map3
                            (\kind target targetColumns ->
                                case kind of
                                    "PRIMARY KEY" ->
                                        PrimaryKey

                                    "UNIQUE" ->
                                        UniqueKey

                                    "FOREIGN KEY" ->
                                        ForeignKey (Maybe.withDefault "" target) targetColumns

                                    other ->
                                        OtherRule other
                            )
                            (Json.Decode.field "constraint_type" Json.Decode.string)
                            (Json.Decode.oneOf [ Json.Decode.field "foreign_key_referenced_table" (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ])
                            (Json.Decode.oneOf [ Json.Decode.field "foreign_key_referenced_columns" strings, Json.Decode.succeed [] ])
                        )
                        (Json.Decode.oneOf [ Json.Decode.field "constraint_columns" strings, Json.Decode.succeed [] ])

                table =
                    Json.Decode.map3 Table
                        (Json.Decode.field "object_name" Json.Decode.string)
                        (Json.Decode.oneOf [ Json.Decode.at [ "object_details", "columns" ] (Json.Decode.list column), Json.Decode.succeed [] ])
                        (Json.Decode.oneOf [ Json.Decode.at [ "object_details", "constraints" ] (Json.Decode.list constraint), Json.Decode.succeed [] ])
            in
            ( { model | tables = Feed.decode (rows table) value }, Cmd.none )

        GotStats value ->
            ( { model
                | stats =
                    Feed.decode
                        (rows
                            (Json.Decode.map6 Stat
                                (Json.Decode.field "table_name" Json.Decode.string)
                                (number "live_rows")
                                (number "dead_rows")
                                (number "total_size_bytes")
                                (number "seq_scan")
                                (number "idx_scan")
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotIndexes value ->
            ( { model
                | indexes =
                    Feed.decode
                        (rows
                            (Json.Decode.map6 Index
                                (Json.Decode.field "table_name" Json.Decode.string)
                                (Json.Decode.field "index_name" Json.Decode.string)
                                (Json.Decode.oneOf [ Json.Decode.field "index_definition" Json.Decode.string, Json.Decode.succeed "" ])
                                (Json.Decode.map2
                                    (\unique primary ->
                                        case ( primary, unique ) of
                                            ( True, _ ) ->
                                                PrimaryIndex

                                            ( False, True ) ->
                                                UniqueIndex

                                            ( False, False ) ->
                                                PlainIndex
                                    )
                                    (Json.Decode.oneOf [ Json.Decode.field "is_unique" Json.Decode.bool, Json.Decode.succeed False ])
                                    (Json.Decode.oneOf [ Json.Decode.field "is_primary" Json.Decode.bool, Json.Decode.succeed False ])
                                )
                                (number "index_size_bytes")
                                (number "index_scans")
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotPlan value ->
            let
                field key =
                    Json.Decode.oneOf
                        [ Json.Decode.field key cell |> Json.Decode.map (\shown -> [ ( key, shown ) ])
                        , Json.Decode.succeed []
                        ]

                node =
                    Json.Decode.map7 (\a b c d e f g -> a ++ b ++ c ++ d ++ e ++ f ++ g)
                        (field "Node Type")
                        (field "Relation Name")
                        (field "Index Name")
                        (field "Index Cond")
                        (field "Filter")
                        (field "Total Cost")
                        (field "Plan Rows")
            in
            ( { model | plan = Feed.decode (rows (Json.Decode.field "QUERY PLAN" (Json.Decode.index 0 (Json.Decode.field "Plan" node))) |> Json.Decode.map List.concat) value }, Cmd.none )

        Open name ->
            let
                opened =
                    { model | place = AtTable name, page = 1, total = Asking, rows = Asking }
            in
            ( opened
            , Cmd.batch
                [ Live.attempt (Counted name) (Postgres.executeSql (Json.Encode.object [ ( "sql", Json.Encode.string ("SELECT count(*) FROM " ++ name) ) ]))
                , fetch opened name 1
                ]
            )

        Leave ->
            ( { model | place = Home }, Cmd.none )

        Turn page ->
            case model.place of
                AtTable name ->
                    ( { model | page = page, rows = Asking }, fetch model name page )

                Home ->
                    ( model, Cmd.none )

        Counted name result ->
            if model.place == AtTable name then
                ( { model
                    | total =
                        case result of
                            Ok value ->
                                Answered value

                            Err why ->
                                Refused why
                  }
                , Cmd.none
                )

            else
                ( model, Cmd.none )

        Paged name page result ->
            if model.place == AtTable name && model.page == page then
                ( { model
                    | rows =
                        case result of
                            Ok value ->
                                Answered value

                            Err why ->
                                Refused why
                  }
                , Cmd.none
                )

            else
                ( model, Cmd.none )

        Run sql ->
            if String.isEmpty (String.trim sql) then
                ( model, Cmd.none )

            else
                ( { model | sql = sql, answer = Asking, explained = Nothing, plan = Feed.Waiting }
                , Live.attempt (Ran sql) (Postgres.executeSql (Json.Encode.object [ ( "sql", Json.Encode.string sql ) ]))
                )

        Ran sql result ->
            ( { model
                | answer =
                    case result of
                        Ok value ->
                            Answered value

                        Err why ->
                            Refused why
                , history = sql :: List.filter (\earlier -> earlier /= sql) model.history |> List.take 8
              }
            , Cmd.none
            )

        Explain ->
            ( { model | explained = Just model.sql, plan = Feed.Waiting }, Cmd.none )


bytes : Int -> String
bytes size =
    if size >= 1048576 then
        String.fromInt (size // 1048576) ++ " MB"

    else
        String.fromInt (size // 1024) ++ " kB"


broken : String -> Feed.Feed a -> (a -> Widget.Widget Msg) -> Widget.Widget Msg
broken what data draw =
    case data of
        Feed.Waiting ->
            Widget.skeleton 4

        Feed.Ready value ->
            draw value

        Feed.Refused error ->
            Widget.notification Widget.Error ("Postgres did not return " ++ what) (Json.Encode.encode 0 error)

        Feed.Garbled report ->
            Widget.notification Widget.Error ("Postgres's " ++ what ++ " did not fit") report


view : Model -> Widget.Widget Msg
view model =
    let
        tables =
            Feed.withDefault [] model.tables

        stats =
            Feed.withDefault [] model.stats

        statOf name =
            List.head (List.filter (\stat -> stat.table == name) stats)

        database =
            model.overview |> Feed.map .version |> Feed.withDefault "PostgreSQL"

        overviewMetrics =
            case model.overview of
                Feed.Ready found ->
                    [ Widget.dashboard
                        [ Widget.metric "Tables" (toFloat (List.length tables))
                        , Widget.metric "Rows" (toFloat (List.sum (List.map .live stats)))
                        , Widget.tonedMetric
                            (if found.current * 10 >= found.most * 9 then
                                Widget.Danger

                             else
                                Widget.Normal
                            )
                            "Connections"
                            (toFloat found.current)
                            ("of " ++ String.fromInt found.most)
                        , Widget.metric "Active queries" (toFloat found.active)
                        ]
                    ]

                _ ->
                    []

        tableList =
            broken "tables" model.tables
                (\found ->
                    Widget.table [ "Table", "Columns", "Rows", "Size", "Index scans" ]
                        (List.map
                            (\table ->
                                let
                                    stat =
                                        statOf table.name
                                in
                                [ Widget.link table.name (Open table.name)
                                , Widget.muted (String.fromInt (List.length table.columns))
                                , Widget.text (stat |> Maybe.map (\s -> String.fromInt s.live) |> Maybe.withDefault "—")
                                , Widget.muted (stat |> Maybe.map (\s -> bytes s.size) |> Maybe.withDefault "—")
                                , Widget.muted
                                    (stat
                                        |> Maybe.map
                                            (\s ->
                                                if s.seqScan + s.idxScan == 0 then
                                                    "—"

                                                else
                                                    String.fromInt (s.idxScan * 100 // (s.seqScan + s.idxScan)) ++ "%"
                                            )
                                        |> Maybe.withDefault "—"
                                    )
                                ]
                            )
                            found
                        )
                )

        answered answer =
            case answer of
                NotRun ->
                    Widget.muted "Write a statement and press ⌘↵ to run it."

                Asking ->
                    Widget.loading Widget.Active "Running: waiting for the database (or your confirmation)"

                Refused why ->
                    Widget.notification Widget.Error "The statement failed" why

                Answered value ->
                    case Json.Decode.decodeValue (Json.Decode.oneOf [ Json.Decode.null [], rows (Json.Decode.succeed ()) ]) value of
                        Ok [] ->
                            Widget.notification Widget.Success "Done" "The statement returned no rows"

                        _ ->
                            Auto.view value

        editor =
            Widget.column
                ([ Widget.textArea "SELECT * FROM posts WHERE author_id = 'clp1maya00001' — ⌘↵ runs" Run
                 , Widget.toolbar
                    (if String.isEmpty model.sql then
                        []

                     else
                        [ Widget.code model.sql, Widget.button "Run again" (Run model.sql), Widget.button "Explain" Explain ]
                    )
                 , answered model.answer
                 ]
                    ++ (case model.explained of
                            Just _ ->
                                [ Widget.card "Query plan" (broken "a plan" model.plan Widget.keyValue) [] ]

                            Nothing ->
                                []
                       )
                    ++ (if List.isEmpty model.history then
                            []

                        else
                            [ Widget.list "Recent statements" (List.map (\sql -> Widget.link sql (Run sql)) model.history) ]
                       )
                )

        home =
            { title = database
            , subtitle =
                model.overview
                    |> Feed.map (\found -> "Up " ++ found.uptime ++ " · " ++ String.fromInt found.current ++ " of " ++ String.fromInt found.most ++ " connections")
                    |> Feed.withDefault "Schema, data and SQL"
            , body =
                Widget.column
                    (overviewMetrics
                        ++ [ Widget.tabs
                                [ ( "Tables", tableList )
                                , ( "SQL Editor", editor )
                                ]
                           ]
                    )
            }

        tablePage name =
            let
                table =
                    tables |> List.filter (\found -> found.name == name) |> List.head

                columns =
                    table |> Maybe.map .columns |> Maybe.withDefault []

                constraints =
                    table |> Maybe.map .constraints |> Maybe.withDefault []

                keys column =
                    constraints
                        |> List.filter (\found -> List.member column found.columns)
                        |> List.map
                            (\found ->
                                case found.rule of
                                    PrimaryKey ->
                                        Widget.tag Widget.Purple "PK"

                                    UniqueKey ->
                                        Widget.tag Widget.Teal "UNIQUE"

                                    ForeignKey target _ ->
                                        Widget.tag Widget.Blue ("FK → " ++ target)

                                    OtherRule kind ->
                                        Widget.tag Widget.Gray kind
                            )

                total =
                    case model.total of
                        Answered value ->
                            Json.Decode.decodeValue (rows (number "count")) value |> Result.toMaybe |> Maybe.andThen List.head

                        _ ->
                            Nothing

                grid =
                    case model.rows of
                        Answered value ->
                            Widget.column
                                [ Widget.table (List.map .name columns)
                                    (Json.Decode.decodeValue
                                        (rows
                                            (List.foldr
                                                (\column kept -> Json.Decode.map2 (::) (Json.Decode.oneOf [ Json.Decode.field column.name cell, Json.Decode.succeed "" ]) kept)
                                                (Json.Decode.succeed [])
                                                columns
                                            )
                                        )
                                        value
                                        |> Result.withDefault []
                                        |> List.map
                                            (List.map
                                                (\shown ->
                                                    if shown == "NULL" then
                                                        Widget.muted "NULL"

                                                    else
                                                        Widget.text (String.left 80 shown)
                                                )
                                            )
                                    )
                                , Widget.pagination { page = model.page, size = pageSize, total = Maybe.withDefault 0 total } Turn
                                ]

                        Asking ->
                            Widget.skeleton 5

                        Refused why ->
                            Widget.notification Widget.Error ("Reading " ++ name ++ " failed") why

                        NotRun ->
                            Widget.none

                incoming =
                    tables
                        |> List.concatMap
                            (\other ->
                                other.constraints
                                    |> List.filterMap
                                        (\found ->
                                            case found.rule of
                                                ForeignKey target targetColumns ->
                                                    if target == name then
                                                        Just [ Widget.code (other.name ++ "." ++ String.join ", " found.columns), Widget.text ("→ " ++ name ++ "." ++ String.join ", " targetColumns), Widget.muted found.name ]

                                                    else
                                                        Nothing

                                                _ ->
                                                    Nothing
                                        )
                            )

                outgoing =
                    constraints
                        |> List.filterMap
                            (\found ->
                                case found.rule of
                                    ForeignKey target targetColumns ->
                                        Just [ Widget.code (name ++ "." ++ String.join ", " found.columns), Widget.text ("→ " ++ target ++ "." ++ String.join ", " targetColumns), Widget.muted found.name ]

                                    _ ->
                                        Nothing
                            )
            in
            { title = name
            , subtitle =
                String.fromInt (List.length columns)
                    ++ " columns"
                    ++ (total |> Maybe.map (\count -> " · " ++ String.fromInt count ++ " rows") |> Maybe.withDefault "")
            , body =
                Widget.column
                    [ Widget.breadcrumb [ ( database, Leave ), ( name, Open name ) ]
                    , Widget.tabs
                        [ ( "Data", grid )
                        , ( "Structure"
                          , Widget.table [ "Column", "Type", "Nullable", "Default", "Keys" ]
                                (List.map
                                    (\column ->
                                        [ Widget.code column.name
                                        , Widget.text column.kind
                                        , Widget.muted
                                            (case column.nullability of
                                                Nullable ->
                                                    "NULL"

                                                NotNull ->
                                                    "NOT NULL"
                                            )
                                        , Widget.muted (Maybe.withDefault "" column.default)
                                        , Widget.line (keys column.name)
                                        ]
                                    )
                                    columns
                                )
                          )
                        , ( "Indexes"
                          , broken "indexes" model.indexes
                                (\found ->
                                    Widget.table [ "Index", "Kind", "Definition", "Size", "Scans" ]
                                        (found
                                            |> List.filter (\index -> index.table == name)
                                            |> List.map
                                                (\index ->
                                                    [ Widget.code index.name
                                                    , case index.uniqueness of
                                                        PrimaryIndex ->
                                                            Widget.tag Widget.Purple "Primary"

                                                        UniqueIndex ->
                                                            Widget.tag Widget.Teal "Unique"

                                                        PlainIndex ->
                                                            Widget.tag Widget.Gray "Index"
                                                    , Widget.muted index.definition
                                                    , Widget.muted (bytes index.size)
                                                    , Widget.text (String.fromInt index.scans)
                                                    ]
                                                )
                                        )
                                )
                          )
                        , ( "Relations"
                          , if List.isEmpty (outgoing ++ incoming) then
                                Widget.emptyState Widget.NoData "No foreign keys" "No foreign key points from or to this table." []

                            else
                                Widget.table [ "From", "To", "Constraint" ] (outgoing ++ incoming)
                          )
                        ]
                    ]
            }

        chosen =
            case model.place of
                Home ->
                    home

                AtTable name ->
                    tablePage name
    in
    Widget.screen "Postgres" (Widget.page { title = chosen.title, subtitle = chosen.subtitle, actions = [], body = chosen.body })
