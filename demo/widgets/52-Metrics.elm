module Metrics exposing (main)

import Cloudflare
import Datadog
import Grafana
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Posthog
import Widget


{-| A feed as it arrives: not yet, parsed, or unreadable.
-}
type Feed a
    = Waiting
    | Ready a
    | Broken String


type alias Series =
    { query : String, unit : String, points : List ( String, Float ) }


type alias Traffic =
    { zone : String, requests : List ( String, Float ), errors : List ( String, Float ) }


type alias Step =
    { name : String, count : Int, conversion : Float }


type alias Funnel =
    { name : String, steps : List Step }


{-| One of the time series the dashboard reads.
-}
type Metric
    = ErrorRate
    | Latency
    | ApiRps
    | Business


{-| A panel's query in Grafana: the panel, its PromQL and the datasource that answers it.
-}
type alias Target =
    { title : String, expr : String, source : String }


type alias Insight =
    { id : Int, kind : String }


type alias Model =
    { errorRate : Feed Series
    , latency : Feed Series
    , apiRps : Feed Series
    , business : Feed Series
    , starred : Feed String
    , target : Feed Target
    , traffic : Feed Traffic
    , insights : Feed (List Insight)
    , funnel : Feed Funnel
    }


type Msg
    = GotSeries Metric (Feed Series)
    | GotStarred (Feed String)
    | GotTarget (Feed Target)
    | GotTraffic (Feed Traffic)
    | GotInsights (Feed (List Insight))
    | GotFunnel (Feed Funnel)


main =
    Live.program
        { init =
            ( { errorRate = Waiting, latency = Waiting, apiRps = Waiting, business = Waiting, starred = Waiting, target = Waiting, traffic = Waiting, insights = Waiting, funnel = Waiting }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


feed : Decode.Decoder a -> Decode.Value -> Feed a
feed decoder value =
    case Decode.decodeValue decoder value of
        Ok data ->
            Ready data

        Err problem ->
            Broken (Decode.errorToString problem)


points : Decode.Decoder (List ( String, Float ))
points =
    Decode.list (Decode.map2 Tuple.pair (Decode.field "time" Decode.string) (Decode.field "value" Decode.float))


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        datadog metric query =
            Datadog.getDatadogMetricFeed (Encode.object [ ( "queries", Encode.list Encode.string [ query ] ), ( "from", Encode.string "now-2h" ), ( "to", Encode.string "now" ) ])
                (\value ->
                    GotSeries metric
                        (feed
                            (Decode.map3 Series
                                (Decode.field "expression" Decode.string)
                                (Decode.field "unit" Decode.string)
                                (Decode.field "points"
                                    (Decode.list (Decode.map2 Tuple.pair (Decode.field "time" (Decode.map (String.slice 11 16) Decode.string)) (Decode.field "value" Decode.float)))
                                )
                            )
                            value
                        )
                )

        funnels =
            case model.insights of
                Ready insights ->
                    List.take 1 (List.filter (\insight -> insight.kind == "funnel") insights)

                _ ->
                    []
    in
    Sub.batch
        ([ datadog ErrorRate "error"
         , datadog Latency "latency p95"
         , datadog ApiRps "rps"
         , Grafana.searchDashboardsFeed (Encode.object [ ( "starred", Encode.bool True ), ( "limit", Encode.int 1 ) ])
            (\value -> GotStarred (feed (Decode.field "dashboards" (Decode.index 0 (Decode.field "uid" Decode.string))) value))
         , Posthog.insightsListFeed (Encode.object [])
            (\value ->
                GotInsights
                    (feed
                        (Decode.field "results"
                            (Decode.list
                                (Decode.map2 Insight
                                    (Decode.field "id" Decode.int)
                                    (Decode.at [ "query", "source", "kind" ] Decode.string
                                        |> Decode.map
                                            (\kind ->
                                                if kind == "FunnelsQuery" then
                                                    "funnel"

                                                else
                                                    "trend"
                                            )
                                    )
                                )
                            )
                        )
                        value
                    )
            )
         , Cloudflare.getZoneAnalyticsFeed (Encode.object [])
            (\value ->
                GotTraffic
                    (feed
                        (Decode.map3 Traffic
                            (Decode.field "zone" Decode.string)
                            (Decode.field "requests" points)
                            (Decode.field "errors" points)
                        )
                        value
                    )
            )
         ]
            ++ (case model.starred of
                    Ready uid ->
                        [ Grafana.getDashboardPanelQueriesFeed (Encode.object [ ( "uid", Encode.string uid ) ])
                            (\value ->
                                GotTarget
                                    (feed
                                        (Decode.index 0
                                            (Decode.map3 Target
                                                (Decode.field "title" Decode.string)
                                                (Decode.field "query" Decode.string)
                                                (Decode.at [ "datasource", "uid" ] Decode.string)
                                            )
                                        )
                                        value
                                    )
                            )
                        ]

                    _ ->
                        []
               )
            ++ (case model.target of
                    Ready target ->
                        [ Grafana.queryPrometheusFeed
                            (Encode.object
                                [ ( "datasourceUid", Encode.string target.source )
                                , ( "expr", Encode.string target.expr )
                                , ( "startTime", Encode.string "now-2h" )
                                , ( "endTime", Encode.string "now" )
                                , ( "stepSeconds", Encode.int 600 )
                                ]
                            )
                            (\value ->
                                GotSeries Business
                                    (feed
                                        (Decode.map (Series target.expr target.title)
                                            (Decode.field "data"
                                                (Decode.index 0
                                                    (Decode.field "values"
                                                        (Decode.list
                                                            (Decode.map2
                                                                (\seconds written ->
                                                                    let
                                                                        minutes =
                                                                            modBy 1440 (floor seconds // 60)
                                                                    in
                                                                    ( String.padLeft 2 '0' (String.fromInt (minutes // 60)) ++ ":" ++ String.padLeft 2 '0' (String.fromInt (modBy 60 minutes))
                                                                    , String.toFloat written |> Maybe.withDefault 0
                                                                    )
                                                                )
                                                                (Decode.index 0 Decode.float)
                                                                (Decode.index 1 Decode.string)
                                                            )
                                                        )
                                                    )
                                                )
                                            )
                                        )
                                        value
                                    )
                            )
                        ]

                    _ ->
                        []
               )
            ++ List.map
                (\insight ->
                    Posthog.insightQueryFeed (Encode.object [ ( "insightId", Encode.string (String.fromInt insight.id) ), ( "output_format", Encode.string "json" ) ])
                        (\value ->
                            GotFunnel
                                (feed
                                    (Decode.map2
                                        (\name counted ->
                                            let
                                                first =
                                                    Maybe.withDefault 1 (Maybe.map Tuple.second (List.head counted))
                                            in
                                            Funnel name (List.map (\( step, count ) -> Step step count (toFloat (round (toFloat count * 1000 / toFloat (max 1 first))) / 10)) counted)
                                        )
                                        (Decode.at [ "insight", "name" ] Decode.string)
                                        (Decode.field "results" (Decode.list (Decode.map2 Tuple.pair (Decode.field "name" Decode.string) (Decode.field "count" Decode.int))))
                                    )
                                    value
                                )
                        )
                )
                funnels
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotSeries ErrorRate data ->
            ( { model | errorRate = data }, Cmd.none )

        GotSeries Latency data ->
            ( { model | latency = data }, Cmd.none )

        GotSeries ApiRps data ->
            ( { model | apiRps = data }, Cmd.none )

        GotSeries Business data ->
            ( { model | business = data }, Cmd.none )

        GotStarred data ->
            ( { model | starred = data }, Cmd.none )

        GotTarget data ->
            ( { model | target = data }, Cmd.none )

        GotTraffic data ->
            ( { model | traffic = data }, Cmd.none )

        GotInsights data ->
            ( { model | insights = data }, Cmd.none )

        GotFunnel data ->
            ( { model | funnel = data }, Cmd.none )


shown : (a -> Widget.Widget Msg) -> Feed a -> Widget.Widget Msg
shown draw data =
    case data of
        Waiting ->
            Widget.skeleton 4

        Ready value ->
            draw value

        Broken why ->
            Widget.emptyState Widget.Unexpected "Could not read" why []


plotted : String -> List ( String, Float ) -> List Widget.Point
plotted group pairs =
    List.map (\( time, value ) -> { group = group, key = time, value = value }) pairs


view : Model -> Widget.Widget Msg
view model =
    let
        latest name data =
            shown
                (\series ->
                    series.points
                        |> List.reverse
                        |> List.head
                        |> Maybe.map (\( _, value ) -> Widget.metric (name ++ ", " ++ series.unit) value)
                        |> Maybe.withDefault (Widget.emptyState Widget.NoData name "no data points" [])
                )
                data

        unit =
            case model.business of
                Ready series ->
                    series.unit

                _ ->
                    "rate"

        funnelName =
            case model.funnel of
                Ready funnel ->
                    funnel.name

                _ ->
                    "funnel"

        line title data =
            Widget.card title
                (shown (\series -> Widget.chart Widget.LineChart series.unit (plotted series.unit series.points)) data)
                [ shown (\series -> Widget.code series.query) data ]
    in
    Widget.screen "Metrics"
        (Widget.page
            { title = "Metrics"
            , subtitle = "Datadog, Grafana, Cloudflare and PostHog over the last two hours"
            , actions = []
            , body =
                Widget.column
                    [ Widget.dashboard
                        [ latest "Error rate" model.errorRate
                        , latest "p95 latency" model.latency
                        , latest "Rate" model.business
                        , shown
                            (\funnel ->
                                funnel.steps
                                    |> List.reverse
                                    |> List.head
                                    |> Maybe.map (\last -> Widget.metric (funnel.name ++ ", %") last.conversion)
                                    |> Maybe.withDefault (Widget.emptyState Widget.NoData funnel.name "no steps" [])
                            )
                            model.funnel
                        ]
                    , Widget.grid
                        [ ( 8, line "Datadog: error rate" model.errorRate )
                        , ( 8, line "Datadog: p95 latency" model.latency )
                        ]
                    , Widget.grid
                        [ ( 8, line ("Grafana: " ++ unit) model.business )
                        , ( 8
                          , Widget.card "Cloudflare: requests and 5xx"
                                (shown
                                    (\traffic ->
                                        Widget.chart Widget.AreaChart traffic.zone (plotted "requests" traffic.requests ++ plotted "5xx" traffic.errors)
                                    )
                                    model.traffic
                                )
                                []
                          )
                        ]
                    , Widget.grid
                        [ ( 10
                          , Widget.card ("PostHog: " ++ funnelName)
                                (shown
                                    (\funnel -> Widget.chart Widget.BarChart funnel.name (List.map (\step -> { group = "users", key = step.name, value = toFloat step.count }) funnel.steps))
                                    model.funnel
                                )
                                [ shown
                                    (\funnel ->
                                        List.map2 Tuple.pair funnel.steps (List.drop 1 funnel.steps)
                                            |> List.sortBy (\( from, to ) -> toFloat to.count / toFloat (max 1 from.count))
                                            |> List.head
                                            |> Maybe.map
                                                (\( from, to ) ->
                                                    Widget.muted
                                                        ("Biggest drop-off between \""
                                                            ++ from.name
                                                            ++ "\" and \""
                                                            ++ to.name
                                                            ++ "\": −"
                                                            ++ String.fromInt (round (100 - toFloat to.count * 100 / toFloat (max 1 from.count)))
                                                            ++ " %"
                                                        )
                                                )
                                            |> Maybe.withDefault (Widget.muted "")
                                    )
                                    model.funnel
                                ]
                          )
                        , ( 6, line "Datadog: requests per second" model.apiRps )
                        ]
                    ]
            }
        )
