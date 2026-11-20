module PostgresTable exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Live
import Postgres
import Widget


type alias Table =
    { name : String, columns : List String, key : Maybe String }


{-| What a statement sent to execute_sql has given so far.
-}
type Answer
    = Asking
    | Answered Json.Decode.Value
    | Refused String


{-| Which table the grid shows: the largest one, or one the person picked.
-}
type Focus
    = Largest
    | Picked String


type alias Model =
    { tables : Feed.Feed (List Table)
    , sizes : Feed.Feed (List ( String, Int ))
    , focus : Focus
    , loaded : Maybe String
    , page : Int
    , total : Int
    , rows : Answer
    }


type Msg
    = GotTables Json.Decode.Value
    | GotSizes Json.Decode.Value
    | Pick String
    | Turn Int
    | Counted String (Result String Json.Decode.Value)
    | Paged String Int (Result String Json.Decode.Value)


pageSize : Int
pageSize =
    5


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { tables = Feed.Waiting, sizes = Feed.Waiting, focus = Largest, loaded = Nothing, page = 1, total = 0, rows = Asking }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \_ ->
                Sub.batch
                    [ Postgres.listTablesFeed (Json.Encode.object [ ( "output_format", Json.Encode.string "detailed" ) ]) GotTables
                    , Postgres.listTableStatsFeed (Json.Encode.object []) GotSizes
                    ]
        }


rows : Json.Decode.Decoder a -> Json.Decode.Decoder (List a)
rows decoder =
    Json.Decode.oneOf [ Json.Decode.list decoder, Json.Decode.map List.singleton decoder ]


chosen : Model -> Maybe Table
chosen model =
    let
        tables =
            Feed.withDefault [] model.tables

        named name =
            List.head (List.filter (\table -> table.name == name) tables)
    in
    case model.focus of
        Picked name ->
            named name

        Largest ->
            Feed.withDefault [] model.sizes
                |> List.sortBy (\( _, live ) -> negate live)
                |> List.filterMap (\( name, _ ) -> named name)
                |> List.head


load : Model -> ( Model, Cmd Msg )
load model =
    case ( chosen model, model.loaded ) of
        ( Just table, Just loaded ) ->
            if table.name == loaded then
                ( model, Cmd.none )

            else
                start model table

        ( Just table, Nothing ) ->
            start model table

        ( Nothing, _ ) ->
            ( model, Cmd.none )


start : Model -> Table -> ( Model, Cmd Msg )
start model table =
    ( { model | loaded = Just table.name, page = 1, rows = Asking, total = 0 }
    , Cmd.batch
        [ Live.attempt (Counted table.name) (Postgres.executeSql (Json.Encode.object [ ( "sql", Json.Encode.string ("SELECT count(*) FROM " ++ table.name) ) ]))
        , page table 1
        ]
    )


page : Table -> Int -> Cmd Msg
page table at =
    Live.attempt (Paged table.name at)
        (Postgres.executeSql
            (Json.Encode.object
                [ ( "sql"
                  , Json.Encode.string
                        ("SELECT * FROM "
                            ++ table.name
                            ++ (table.key |> Maybe.map (\key -> " ORDER BY " ++ key) |> Maybe.withDefault "")
                            ++ " LIMIT "
                            ++ String.fromInt pageSize
                            ++ " OFFSET "
                            ++ String.fromInt ((at - 1) * pageSize)
                        )
                  )
                ]
            )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotTables value ->
            let
                table =
                    Json.Decode.map3 Table
                        (Json.Decode.field "object_name" Json.Decode.string)
                        (Json.Decode.oneOf [ Json.Decode.at [ "object_details", "columns" ] (Json.Decode.list (Json.Decode.field "column_name" Json.Decode.string)), Json.Decode.succeed [] ])
                        (Json.Decode.oneOf
                            [ Json.Decode.at [ "object_details", "constraints" ]
                                (Json.Decode.list
                                    (Json.Decode.map2 Tuple.pair
                                        (Json.Decode.field "constraint_type" Json.Decode.string)
                                        (Json.Decode.oneOf [ Json.Decode.field "constraint_columns" (Json.Decode.list Json.Decode.string), Json.Decode.succeed [] ])
                                    )
                                )
                                |> Json.Decode.map (List.filter (\( kind, _ ) -> kind == "PRIMARY KEY") >> List.concatMap Tuple.second >> List.head)
                            , Json.Decode.succeed Nothing
                            ]
                        )
            in
            load { model | tables = Feed.decode (rows table) value }

        GotSizes value ->
            load
                { model
                    | sizes =
                        Feed.decode
                            (rows
                                (Json.Decode.map2 Tuple.pair
                                    (Json.Decode.field "table_name" Json.Decode.string)
                                    (Json.Decode.oneOf [ Json.Decode.field "live_rows" Json.Decode.int, Json.Decode.succeed 0 ])
                                )
                            )
                            value
                }

        Pick name ->
            load { model | focus = Picked name }

        Turn at ->
            case chosen model of
                Just table ->
                    ( { model | page = at, rows = Asking }, page table at )

                Nothing ->
                    ( model, Cmd.none )

        Counted name (Ok value) ->
            if model.loaded == Just name then
                ( { model
                    | total =
                        Json.Decode.decodeValue
                            (rows (Json.Decode.field "count" (Json.Decode.oneOf [ Json.Decode.int, Json.Decode.string |> Json.Decode.map (\text -> String.toInt text |> Maybe.withDefault 0) ])))
                            value
                            |> Result.toMaybe
                            |> Maybe.andThen List.head
                            |> Maybe.withDefault 0
                  }
                , Cmd.none
                )

            else
                ( model, Cmd.none )

        Counted _ (Err _) ->
            ( model, Cmd.none )

        Paged name at result ->
            if model.loaded == Just name && model.page == at then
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


view : Model -> Widget.Widget Msg
view model =
    let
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

        names =
            Feed.withDefault [] model.tables |> List.map .name
    in
    Widget.panel "Table data"
        (case chosen model of
            Nothing ->
                [ Widget.skeleton 5 ]

            Just table ->
                [ Widget.dropdown "Table" names table.name Pick
                , case model.rows of
                    Asking ->
                        Widget.skeleton 5

                    Refused why ->
                        Widget.notification Widget.Error ("Reading " ++ table.name ++ " failed") why

                    Answered value ->
                        Widget.column
                            [ Widget.table table.columns
                                (Json.Decode.decodeValue
                                    (rows
                                        (List.foldr
                                            (\column kept -> Json.Decode.map2 (::) (Json.Decode.oneOf [ Json.Decode.field column cell, Json.Decode.succeed "" ]) kept)
                                            (Json.Decode.succeed [])
                                            table.columns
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
                                                    Widget.text (String.left 60 shown)
                                            )
                                        )
                                )
                            , Widget.pagination { page = model.page, size = pageSize, total = model.total } Turn
                            ]
                ]
        )
