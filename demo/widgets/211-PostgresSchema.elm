module PostgresSchema exposing (main)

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
    { name : String, kind : String, nullability : Nullability, default : String, keys : List String }


type alias Table =
    { name : String, columns : List Column, indexes : List String }


type alias Model =
    { tables : Feed.Feed (List Table), search : String }


type Msg
    = Got Json.Decode.Value
    | Search String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { tables = Feed.Waiting, search = "" }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Postgres.listTablesFeed (Json.Encode.object [ ( "output_format", Json.Encode.string "detailed" ) ]) Got
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Search words ->
            ( { model | search = String.toLower words }, Cmd.none )

        Got value ->
            let
                strings =
                    Json.Decode.oneOf [ Json.Decode.list Json.Decode.string, Json.Decode.succeed [] ]

                constraint =
                    Json.Decode.map3
                        (\kind columns target ->
                            ( columns
                            , case kind of
                                "PRIMARY KEY" ->
                                    "PK"

                                "FOREIGN KEY" ->
                                    "FK → " ++ Maybe.withDefault "" target

                                "UNIQUE" ->
                                    "UNIQUE"

                                other ->
                                    other
                            )
                        )
                        (Json.Decode.field "constraint_type" Json.Decode.string)
                        (Json.Decode.oneOf [ Json.Decode.field "constraint_columns" strings, Json.Decode.succeed [] ])
                        (Json.Decode.oneOf [ Json.Decode.field "foreign_key_referenced_table" (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ])

                table =
                    Json.Decode.map4
                        (\name columns constraints indexes ->
                            { name = name
                            , columns =
                                List.map
                                    (\( column, kind, ( required, default ) ) ->
                                        { name = column
                                        , kind = kind
                                        , nullability = required
                                        , default = default
                                        , keys = constraints |> List.filter (\( covered, _ ) -> List.member column covered) |> List.map Tuple.second
                                        }
                                    )
                                    columns
                            , indexes = indexes
                            }
                        )
                        (Json.Decode.field "object_name" Json.Decode.string)
                        (Json.Decode.oneOf
                            [ Json.Decode.at [ "object_details", "columns" ]
                                (Json.Decode.list
                                    (Json.Decode.map3 (\name kind rest -> ( name, kind, rest ))
                                        (Json.Decode.field "column_name" Json.Decode.string)
                                        (Json.Decode.field "data_type" Json.Decode.string)
                                        (Json.Decode.map2 Tuple.pair
                                            (Json.Decode.oneOf [ Json.Decode.field "is_not_nullable" Json.Decode.bool, Json.Decode.succeed False ]
                                                |> Json.Decode.map
                                                    (\truth ->
                                                        if truth then
                                                            NotNull

                                                        else
                                                            Nullable
                                                    )
                                            )
                                            (Json.Decode.oneOf [ Json.Decode.field "column_default" Json.Decode.string, Json.Decode.succeed "" ])
                                        )
                                    )
                                )
                            , Json.Decode.succeed []
                            ]
                        )
                        (Json.Decode.oneOf [ Json.Decode.at [ "object_details", "constraints" ] (Json.Decode.list constraint), Json.Decode.succeed [] ])
                        (Json.Decode.oneOf [ Json.Decode.at [ "object_details", "indexes" ] (Json.Decode.list (Json.Decode.field "index_definition" Json.Decode.string)), Json.Decode.succeed [] ])
            in
            ( { model | tables = Feed.decode (Json.Decode.oneOf [ Json.Decode.list table, Json.Decode.map List.singleton table ]) value }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        tag key =
            if key == "PK" then
                Widget.tag Widget.Purple key

            else if String.startsWith "FK" key then
                Widget.tag Widget.Blue key

            else
                Widget.tag Widget.Teal key

        shown tables =
            tables
                |> List.filter (\table -> String.isEmpty model.search || String.contains model.search table.name || List.any (\column -> String.contains model.search (String.toLower column.name)) table.columns)
                |> List.map
                    (\table ->
                        { label = table.name
                        , aside = [ Widget.tag Widget.Gray (String.fromInt (List.length table.columns) ++ " columns") ]
                        , body =
                            Widget.column
                                [ Widget.table [ "Column", "Type", "Nullable", "Default", "Keys" ]
                                    (List.map
                                        (\column ->
                                            [ Widget.code column.name
                                            , Widget.text column.kind
                                            , Widget.muted
                                                (if column.nullability == NotNull then
                                                    "NOT NULL"

                                                 else
                                                    "NULL"
                                                )
                                            , Widget.muted column.default
                                            , Widget.line (List.map tag column.keys)
                                            ]
                                        )
                                        table.columns
                                    )
                                , Widget.list "Indexes" (List.map Widget.code table.indexes)
                                ]
                        }
                    )
    in
    Widget.panel "Database schema"
        [ Widget.search "Table or column" Search
        , case model.tables of
            Feed.Waiting ->
                Widget.skeleton 6

            Feed.Ready tables ->
                Widget.accordionWith (shown tables)

            Feed.Refused error ->
                Widget.notification Widget.Error "Postgres did not list tables" (Json.Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "Postgres's tables did not fit" report
        ]
