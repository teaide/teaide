module GrafanaExplore exposing (main)

import Feed
import Grafana
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Source =
    { uid : String, name : String }


{-| One series of a query's answer: its labels and points.
-}
type alias Series =
    { name : String, points : List ( Int, Float ) }


{-| What Explore runs: nothing yet, or an expression the person typed or picked.
-}
type Query
    = Blank
    | Asked String


type alias Model =
    { sources : Feed.Feed (List Source)
    , picked : Maybe String
    , metrics : Feed.Feed (List String)
    , query : Query
    , answer : Feed.Feed (List Series)
    }


type Msg
    = GotSources Json.Decode.Value
    | GotMetrics Json.Decode.Value
    | GotAnswer Json.Decode.Value
    | Use String
    | Ask String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { sources = Feed.Waiting, picked = Nothing, metrics = Feed.Waiting, query = Blank, answer = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


source : Model -> Maybe Source
source model =
    let
        known =
            Feed.withDefault [] model.sources
    in
    model.picked
        |> Maybe.andThen (\name -> known |> List.filter (\one -> one.name == name) |> List.head)
        |> Maybe.map Just
        |> Maybe.withDefault (List.head known)


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        (Grafana.listDatasourcesFeed (Json.Encode.object [ ( "type", Json.Encode.string "prometheus" ) ]) GotSources
            :: (source model
                    |> Maybe.map
                        (\one ->
                            Grafana.listPrometheusMetricNamesFeed (Json.Encode.object [ ( "datasourceUid", Json.Encode.string one.uid ), ( "limit", Json.Encode.int 50 ) ]) GotMetrics
                                :: (case model.query of
                                        Asked expr ->
                                            [ Grafana.queryPrometheusFeed
                                                (Json.Encode.object
                                                    [ ( "datasourceUid", Json.Encode.string one.uid )
                                                    , ( "expr", Json.Encode.string expr )
                                                    , ( "startTime", Json.Encode.string "now-2h" )
                                                    , ( "endTime", Json.Encode.string "now" )
                                                    , ( "stepSeconds", Json.Encode.int 600 )
                                                    , ( "queryType", Json.Encode.string "range" )
                                                    ]
                                                )
                                                GotAnswer
                                            ]

                                        Blank ->
                                            []
                                   )
                        )
                    |> Maybe.withDefault []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotSources value ->
            ( { model | sources = Feed.decode (Json.Decode.field "datasources" (Json.Decode.list (Json.Decode.map2 Source (Json.Decode.field "uid" Json.Decode.string) (Json.Decode.field "name" Json.Decode.string)))) value }, Cmd.none )

        GotMetrics value ->
            ( { model | metrics = Feed.decode (Json.Decode.list Json.Decode.string) value }, Cmd.none )

        GotAnswer value ->
            ( { model
                | answer =
                    Feed.decode
                        (Json.Decode.field "data"
                            (Json.Decode.list
                                (Json.Decode.map3 (\name job points -> { name = Maybe.withDefault "value" name ++ (job |> Maybe.map (\label -> " " ++ label) |> Maybe.withDefault ""), points = points })
                                    (Json.Decode.maybe (Json.Decode.at [ "metric", "__name__" ] Json.Decode.string))
                                    (Json.Decode.maybe (Json.Decode.at [ "metric", "service" ] Json.Decode.string))
                                    (Json.Decode.field "values"
                                        (Json.Decode.list
                                            (Json.Decode.map2 Tuple.pair
                                                (Json.Decode.index 0 (Json.Decode.map floor Json.Decode.float))
                                                (Json.Decode.index 1 (Json.Decode.string |> Json.Decode.andThen (\written -> String.toFloat written |> Maybe.map Json.Decode.succeed |> Maybe.withDefault (Json.Decode.fail written))))
                                            )
                                        )
                                    )
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Use name ->
            ( { model | picked = Just name, metrics = Feed.Waiting, answer = Feed.Waiting }, Cmd.none )

        Ask expr ->
            ( { model | query = Asked expr, answer = Feed.Waiting }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        clock seconds =
            let
                minutes =
                    modBy 1440 (seconds // 60)
            in
            String.padLeft 2 '0' (String.fromInt (minutes // 60)) ++ ":" ++ String.padLeft 2 '0' (String.fromInt (modBy 60 minutes))

        failed title detail =
            Widget.notification Widget.Error title detail
    in
    Widget.panel "Grafana Explore"
        [ Widget.toolbar
            [ Widget.dropdown "Datasource" (List.map .name (Feed.withDefault [] model.sources)) (source model |> Maybe.map .name |> Maybe.withDefault "") Use
            , Widget.field "PromQL, e.g. sum(rate(http_requests_total[5m]))" Ask
            ]
        , Widget.grid
            [ ( 5
              , Widget.card "Metrics"
                    (case model.metrics of
                        Feed.Ready names ->
                            Widget.table [ "Metric" ] (List.map (\name -> [ Widget.link name (Ask name) ]) names)

                        Feed.Waiting ->
                            Widget.skeleton 4

                        Feed.Refused error ->
                            failed "Grafana refused" (Json.Encode.encode 0 error)

                        Feed.Garbled report ->
                            failed "Grafana answered something unexpected" report
                    )
                    []
              )
            , ( 11
              , case model.query of
                    Blank ->
                        Widget.emptyState Widget.NoData "Nothing queried yet" "Type a PromQL expression or pick a metric." []

                    Asked expr ->
                        Widget.card expr
                            (case model.answer of
                                Feed.Ready [] ->
                                    Widget.emptyState Widget.NotFound "No data" "The query returned no series for the last two hours." []

                                Feed.Ready series ->
                                    Widget.column
                                        [ Widget.chart Widget.LineChart expr
                                            (List.concatMap (\one -> List.map (\( time, value ) -> { group = one.name, key = clock time, value = value }) one.points) series)
                                        , Widget.table [ "Series", "Last", "Max" ]
                                            (List.map
                                                (\one ->
                                                    [ Widget.code one.name
                                                    , Widget.text (one.points |> List.reverse |> List.head |> Maybe.map (Tuple.second >> String.fromFloat) |> Maybe.withDefault "")
                                                    , Widget.text (one.points |> List.map Tuple.second |> List.maximum |> Maybe.map String.fromFloat |> Maybe.withDefault "")
                                                    ]
                                                )
                                                series
                                            )
                                        ]

                                Feed.Waiting ->
                                    Widget.skeleton 4

                                Feed.Refused error ->
                                    failed "Grafana refused the query" (Json.Encode.encode 0 error)

                                Feed.Garbled report ->
                                    failed "Grafana answered something unexpected" report
                            )
                            [ Widget.muted "Last 2 hours, 10-minute step" ]
              )
            ]
        ]
