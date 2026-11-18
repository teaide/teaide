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
    | SbpLatency
    | ApiRps
    | Orders


type alias Model =
    { errorRate : Feed Series
    , sbpLatency : Feed Series
    , apiRps : Feed Series
    , orders : Feed Series
    , traffic : Feed Traffic
    , funnel : Feed Funnel
    }


type Msg
    = GotSeries Metric (Feed Series)
    | GotTraffic (Feed Traffic)
    | GotFunnel (Feed Funnel)


main =
    Live.program
        { init =
            ( { errorRate = Waiting, sbpLatency = Waiting, apiRps = Waiting, orders = Waiting, traffic = Waiting, funnel = Waiting }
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
subscriptions _ =
    let
        series named =
            Decode.map3 Series
                (Decode.field named Decode.string)
                (Decode.field "unit" Decode.string)
                (Decode.field "points" points)

        datadog metric query =
            Datadog.queryMetricsFeed (Encode.object [ ( "query", Encode.string query ) ]) (\value -> GotSeries metric (feed (series "query") value))
    in
    Sub.batch
        [ datadog ErrorRate "error checkout"
        , datadog SbpLatency "sbp latency p95"
        , datadog ApiRps "rps api"
        , Grafana.queryPrometheusFeed (Encode.object [ ( "expr", Encode.string "sum(rate(orders_created_total[5m])) * 60" ) ])
            (\value -> GotSeries Orders (feed (series "expr") value))
        , Cloudflare.getZoneAnalyticsFeed (Encode.object [ ( "zone", Encode.string "kaiten.ru" ) ])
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
        , Posthog.insightGetFeed (Encode.object [ ( "insightId", Encode.int 301 ) ])
            (\value ->
                GotFunnel
                    (feed
                        (Decode.map2 Funnel
                            (Decode.field "name" Decode.string)
                            (Decode.field "steps"
                                (Decode.list
                                    (Decode.map3 Step
                                        (Decode.field "name" Decode.string)
                                        (Decode.field "count" Decode.int)
                                        (Decode.field "conversion" Decode.float)
                                    )
                                )
                            )
                        )
                        value
                    )
            )
        ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotSeries ErrorRate data ->
            ( { model | errorRate = data }, Cmd.none )

        GotSeries SbpLatency data ->
            ( { model | sbpLatency = data }, Cmd.none )

        GotSeries ApiRps data ->
            ( { model | apiRps = data }, Cmd.none )

        GotSeries Orders data ->
            ( { model | orders = data }, Cmd.none )

        GotTraffic data ->
            ( { model | traffic = data }, Cmd.none )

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
            Widget.emptyState Widget.Unexpected "Не удалось прочитать" why []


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
                        |> Maybe.withDefault (Widget.emptyState Widget.NoData name "нет точек" [])
                )
                data

        line title data =
            Widget.card title
                (shown (\series -> Widget.chart Widget.LineChart series.unit (plotted series.unit series.points)) data)
                [ shown (\series -> Widget.code series.query) data ]
    in
    Widget.screen "Метрики"
        (Widget.page
            { title = "Метрики Кайтена"
            , subtitle = "Последние два часа: выкат 2.4-rc3 в 08:44, ошибки checkout с 08:50, СБП 504 с 09:00"
            , actions = []
            , body =
                Widget.column
                    [ Widget.dashboard
                        [ latest "Ошибки checkout" model.errorRate
                        , latest "СБП p95" model.sbpLatency
                        , latest "Темп" model.orders
                        , shown
                            (\funnel ->
                                funnel.steps
                                    |> List.reverse
                                    |> List.head
                                    |> Maybe.map (\last -> Widget.metric "Онбординг → заказ, %" last.conversion)
                                    |> Maybe.withDefault (Widget.emptyState Widget.NoData funnel.name "нет шагов" [])
                            )
                            model.funnel
                        ]
                    , Widget.grid
                        [ ( 8, line "Datadog: доля ошибок checkout" model.errorRate )
                        , ( 8, line "Datadog: задержка СБП p95" model.sbpLatency )
                        ]
                    , Widget.grid
                        [ ( 8, line "Grafana: заказы в минуту" model.orders )
                        , ( 8
                          , Widget.card "Cloudflare: запросы и 5xx"
                                (shown
                                    (\traffic ->
                                        Widget.chart Widget.AreaChart traffic.zone (plotted "запросы" traffic.requests ++ plotted "5xx" traffic.errors)
                                    )
                                    model.traffic
                                )
                                []
                          )
                        ]
                    , Widget.grid
                        [ ( 10
                          , Widget.card "PostHog: воронка онбординга"
                                (shown
                                    (\funnel -> Widget.chart Widget.BarChart funnel.name (List.map (\step -> { group = "пользователи", key = step.name, value = toFloat step.count }) funnel.steps))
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
                                                        ("Больше всего теряем между «"
                                                            ++ from.name
                                                            ++ "» и «"
                                                            ++ to.name
                                                            ++ "»: −"
                                                            ++ String.fromInt (round (100 - toFloat to.count * 100 / toFloat (max 1 from.count)))
                                                            ++ " %"
                                                        )
                                                )
                                            |> Maybe.withDefault (Widget.muted "")
                                    )
                                    model.funnel
                                ]
                          )
                        , ( 6, line "Datadog: RPS api" model.apiRps )
                        ]
                    ]
            }
        )
