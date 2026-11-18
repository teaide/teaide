module Health exposing (main)

import Bus
import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Telemetry
import Widget


{-| One of the series the dashboard plots.
-}
type Series
    = CallLatency
    | WidgetUpdate
    | WidgetView
    | GcPause
    | Heap
    | Trees
    | Patches
    | Frames


type alias Point =
    { time : String, value : Float, group : String }


type alias Problem =
    { time : String, name : String, message : String, service : String }


type alias Model =
    { callLatency : Feed (List Point)
    , widgetUpdate : Feed (List Point)
    , widgetView : Feed (List Point)
    , gcPause : Feed (List Point)
    , heap : Feed (List Point)
    , trees : Feed (List Point)
    , patches : Feed (List Point)
    , frames : Feed (List Point)
    , problems : Feed (List Problem)
    }


type Msg
    = Got Series Decode.Value
    | GotProblems Decode.Value


main =
    Live.program
        { init =
            ( { callLatency = Waiting
              , widgetUpdate = Waiting
              , widgetView = Waiting
              , gcPause = Waiting
              , heap = Waiting
              , trees = Waiting
              , patches = Waiting
              , frames = Waiting
              , problems = Waiting
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


points : Decode.Decoder (List Point)
points =
    Decode.field "points"
        (Decode.list
            (Decode.map3 Point
                (Decode.field "time" Decode.string)
                (Decode.field "value" Decode.float)
                (Decode.field "group" Decode.string)
            )
        )


subscriptions : Model -> Sub Msg
subscriptions _ =
    let
        query series name by =
            Telemetry.metricsQueryFeed
                (Encode.object
                    ([ ( "name", Encode.string name ), ( "window", Encode.int 1800 ) ]
                        ++ (if by == "" then
                                []

                            else
                                [ ( "by", Encode.string by ) ]
                           )
                    )
                )
                (Got series)
    in
    Sub.batch
        [ query CallLatency "teaide.integration.call.duration" "teaide.integration"
        , query WidgetUpdate "teaide.widget.update.duration" "teaide.widget"
        , query WidgetView "teaide.widget.view.duration" "teaide.widget"
        , query GcPause "process.runtime.ocaml.gc.pause" "phase"
        , query Heap "process.runtime.ocaml.gc.major_heap" "teaide.mcp.server"
        , query Trees "teaide.widget.trees" ""
        , query Patches "teaide.widget.patches" ""
        , query Frames "teaide.ws.frames" "teaide.direction"
        , Telemetry.errorsFeed (Encode.object [ ( "limit", Encode.int 6 ) ]) GotProblems
        ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Got CallLatency value ->
            ( { model | callLatency = Feed.decode points value }, Cmd.none )

        Got WidgetUpdate value ->
            ( { model | widgetUpdate = Feed.decode points value }, Cmd.none )

        Got WidgetView value ->
            ( { model | widgetView = Feed.decode points value }, Cmd.none )

        Got GcPause value ->
            ( { model | gcPause = Feed.decode points value }, Cmd.none )

        Got Heap value ->
            ( { model | heap = Feed.decode points value }, Cmd.none )

        Got Trees value ->
            ( { model | trees = Feed.decode points value }, Cmd.none )

        Got Patches value ->
            ( { model | patches = Feed.decode points value }, Cmd.none )

        Got Frames value ->
            ( { model | frames = Feed.decode points value }, Cmd.none )

        GotProblems value ->
            ( { model
                | problems =
                    Feed.decode
                        (Decode.field "errors"
                            (Decode.list
                                (Decode.map4 Problem
                                    (Decode.field "time" Decode.string)
                                    (Decode.field "name" Decode.string)
                                    (Decode.field "message" Decode.string)
                                    (Decode.field "service" Decode.string)
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )


shown : (a -> Widget.Widget Msg) -> Feed a -> Widget.Widget Msg
shown draw data =
    case data of
        Waiting ->
            Widget.skeleton 3

        Ready value ->
            draw value

        Refused error ->
            Widget.emptyState Widget.Unexpected "The telemetry integration refused" (Encode.encode 0 error) []

        Garbled report ->
            Widget.emptyState Widget.Unexpected "Unexpected telemetry data" report []


plotted : String -> List Point -> List Widget.Point
plotted fallback found =
    List.map
        (\point ->
            { group =
                if point.group == "" then
                    fallback

                else
                    point.group
            , key = String.slice 11 19 point.time
            , value = point.value
            }
        )
        found


sum : Feed (List Point) -> Float
sum data =
    Feed.withDefault [] data |> List.map .value |> List.sum


latest : Feed (List Point) -> Float
latest data =
    Feed.withDefault [] data |> List.reverse |> List.head |> Maybe.map .value |> Maybe.withDefault 0


mean : Feed (List Point) -> Float
mean data =
    let
        values =
            Feed.withDefault [] data |> List.map .value
    in
    if List.isEmpty values then
        0

    else
        toFloat (round (List.sum values / toFloat (List.length values) * 10)) / 10


view : Model -> Widget.Widget Msg
view model =
    let
        line title unit fallback data =
            Widget.card title
                (shown
                    (\found ->
                        if List.isEmpty found then
                            Widget.emptyState Widget.NoData title "No points in the last 30 minutes." []

                        else
                            Widget.chart Widget.LineChart unit (plotted fallback found)
                    )
                    data
                )
                []

        patchShare =
            let
                total =
                    sum model.trees + sum model.patches
            in
            if total == 0 then
                0

            else
                toFloat (round (sum model.patches / total * 1000)) / 10
    in
    Widget.screen "Health"
        (Widget.page
            { title = "IDE health"
            , subtitle = "Latency, widget work, GC and the socket over the last 30 minutes"
            , actions = []
            , body =
                Widget.column
                    [ Widget.dashboard
                        [ Widget.tonedMetric Widget.Normal "Call latency, mean" (mean model.callLatency) "ms"
                        , Widget.tonedMetric Widget.Normal "Widget update, mean" (mean model.widgetUpdate) "ms"
                        , Widget.tonedMetric
                            (if mean model.gcPause > 10 then
                                Widget.Attention

                             else
                                Widget.Good
                            )
                            "GC pause, mean"
                            (mean model.gcPause)
                            "ms"
                        , Widget.tonedMetric Widget.Normal "Heap" (toFloat (round (latest model.heap / 1048576))) "MB"
                        , Widget.tonedMetric Widget.Normal "Patches among redraws" patchShare "%"
                        ]
                    , Widget.grid
                        [ ( 8, line "Integration call latency" "ms" "all" model.callLatency )
                        , ( 8, line "Widget update time" "ms" "all" model.widgetUpdate )
                        ]
                    , Widget.grid
                        [ ( 8, line "Widget view time" "ms" "all" model.widgetView )
                        , ( 8, line "GC pauses" "ms" "all" model.gcPause )
                        ]
                    , Widget.grid
                        [ ( 8
                          , Widget.card "Patches and full trees"
                                (Widget.chart Widget.StackedBarChart
                                    "sent"
                                    (plotted "full trees" (Feed.withDefault [] model.trees) ++ plotted "patches" (Feed.withDefault [] model.patches))
                                )
                                []
                          )
                        , ( 8, line "WebSocket frames" "frames" "all" model.frames )
                        ]
                    , Widget.card "Recent errors"
                        (shown
                            (\found ->
                                if List.isEmpty found then
                                    Widget.emptyState Widget.NoData "No errors" "Nothing failed lately." []

                                else
                                    Widget.statusList
                                        (List.map
                                            (\problem ->
                                                { label =
                                                    if problem.name == "" then
                                                        problem.service

                                                    else
                                                        problem.name
                                                , state = Bus.Failed
                                                , note = problem.message
                                                }
                                            )
                                            found
                                        )
                            )
                            model.problems
                        )
                        []
                    ]
            }
        )
