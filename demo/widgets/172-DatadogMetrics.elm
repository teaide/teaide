module DatadogMetrics exposing (main)

import Datadog
import Feed
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Series =
    { expression : String, unit : String, points : List ( String, Float ) }


{-| What the explorer plots: the first metric Datadog lists, or a query the person typed or picked.
-}
type Query
    = First
    | Asked String


type alias Model =
    { names : Feed.Feed (List String)
    , filter : String
    , query : Query
    , series : Feed.Feed (List Series)
    }


type Msg
    = GotNames Json.Decode.Value
    | GotSeries Json.Decode.Value
    | Filter String
    | Ask String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { names = Feed.Waiting, filter = "", query = First, series = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


asked : Model -> Maybe String
asked model =
    case model.query of
        Asked query ->
            Just query

        First ->
            Feed.withDefault [] model.names |> List.head


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        (Datadog.searchDatadogMetricsFeed (Json.Encode.object [ ( "name_filter", Json.Encode.string model.filter ) ]) GotNames
            :: (asked model
                    |> Maybe.map
                        (\query ->
                            [ Datadog.getDatadogMetricFeed
                                (Json.Encode.object [ ( "queries", Json.Encode.list Json.Encode.string [ query ] ), ( "from", Json.Encode.string "now-2h" ), ( "to", Json.Encode.string "now" ) ])
                                GotSeries
                            ]
                        )
                    |> Maybe.withDefault []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotNames value ->
            ( { model | names = Feed.decode (Json.Decode.field "metrics" (Json.Decode.list (Json.Decode.field "name" Json.Decode.string))) value }, Cmd.none )

        GotSeries value ->
            let
                one =
                    Json.Decode.map3 Series
                        (Json.Decode.oneOf [ Json.Decode.field "expression" Json.Decode.string, Json.Decode.field "query" Json.Decode.string ])
                        (Json.Decode.oneOf [ Json.Decode.field "unit" Json.Decode.string, Json.Decode.succeed "" ])
                        (Json.Decode.field "points"
                            (Json.Decode.list (Json.Decode.map2 Tuple.pair (Json.Decode.field "time" (Json.Decode.map (String.slice 11 16) Json.Decode.string)) (Json.Decode.field "value" Json.Decode.float)))
                        )
            in
            ( { model | series = Feed.decode (Json.Decode.map2 (::) one (Json.Decode.oneOf [ Json.Decode.field "more" (Json.Decode.list one), Json.Decode.succeed [] ])) value }, Cmd.none )

        Filter words ->
            ( { model | filter = words, names = Feed.Waiting }, Cmd.none )

        Ask query ->
            ( { model | query = Asked query, series = Feed.Waiting }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        failed feed draw =
            case feed of
                Feed.Waiting ->
                    Widget.skeleton 4

                Feed.Ready value ->
                    draw value

                Feed.Refused error ->
                    Widget.notification Widget.Error "Datadog refused" (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error "Datadog answered in a format this widget does not read" report
    in
    Widget.panel "Datadog metrics explorer"
        [ Widget.field "Metric query, e.g. avg:system.cpu.user{env:prod}" Ask
        , Widget.grid
            [ ( 5
              , Widget.card "Metrics"
                    (Widget.column
                        [ Widget.search "Filter metric names" Filter
                        , failed model.names (\names -> Widget.list "" (List.map (\name -> Widget.link name (Ask name)) names))
                        ]
                    )
                    []
              )
            , ( 11
              , failed model.series
                    (\series ->
                        Widget.column
                            (List.map
                                (\one ->
                                    Widget.card one.expression
                                        (Widget.column
                                            [ Widget.chart Widget.LineChart one.unit (List.map (\( time, value ) -> { group = one.unit, key = time, value = value }) one.points)
                                            , Widget.keyValue
                                                [ ( "Last", (one.points |> List.reverse |> List.head |> Maybe.map (Tuple.second >> String.fromFloat) |> Maybe.withDefault "") ++ " " ++ one.unit )
                                                , ( "Max", (one.points |> List.map Tuple.second |> List.maximum |> Maybe.map String.fromFloat |> Maybe.withDefault "") ++ " " ++ one.unit )
                                                ]
                                            ]
                                        )
                                        [ Widget.muted "Last 2 hours" ]
                                )
                                series
                            )
                    )
              )
            ]
        ]
