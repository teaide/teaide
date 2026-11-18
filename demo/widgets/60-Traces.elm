module Traces exposing (main)

import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Telemetry
import Widget


{-| How a trace or a span ended.
-}
type Status
    = Fine
    | Failed


type alias Trace =
    { id : String, root : String, service : String, start : String, durationMs : Float, spans : Int, status : Status }


type alias Span =
    { id : String, parent : Maybe String, name : String, service : String, offsetMs : Float, durationMs : Float, status : Status, message : String }


type alias Slow =
    { trace : String, name : String, service : String, durationMs : Float }


type alias Problem =
    { time : String, source : String, name : String, message : String, service : String }


{-| Which traces the list shows.
-}
type Show
    = Everything
    | OnlyFailed


{-| Which trace the waterfall opens: the newest, or one the person picked.
-}
type Focus
    = Newest
    | Picked String


type alias Model =
    { show : Show
    , focus : Focus
    , traces : Feed (List Trace)
    , spans : Feed (List Span)
    , slowest : Feed (List Slow)
    , problems : Feed (List Problem)
    }


type Msg
    = GotTraces Decode.Value
    | GotSpans Decode.Value
    | GotSlowest Decode.Value
    | GotProblems Decode.Value
    | Pick String
    | Showing String


main =
    Live.program
        { init = ( { show = Everything, focus = Newest, traces = Waiting, spans = Waiting, slowest = Waiting, problems = Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


status : Decode.Decoder Status
status =
    Decode.map
        (\text ->
            if text == "error" then
                Failed

            else
                Fine
        )
        Decode.string


traces : Decode.Decoder (List Trace)
traces =
    Decode.field "traces"
        (Decode.list
            (Decode.map7 Trace
                (Decode.field "traceId" Decode.string)
                (Decode.field "root" Decode.string)
                (Decode.field "service" Decode.string)
                (Decode.field "start" Decode.string)
                (Decode.field "durationMs" Decode.float)
                (Decode.field "spans" Decode.int)
                (Decode.field "status" status)
            )
        )


spans : Decode.Decoder (List Span)
spans =
    Decode.field "spans"
        (Decode.list
            (Decode.map8 Span
                (Decode.field "spanId" Decode.string)
                (Decode.field "parent" (Decode.nullable Decode.string))
                (Decode.field "name" Decode.string)
                (Decode.field "service" Decode.string)
                (Decode.field "offsetMs" Decode.float)
                (Decode.field "durationMs" Decode.float)
                (Decode.field "status" status)
                (Decode.field "message" Decode.string)
            )
        )


slowest : Decode.Decoder (List Slow)
slowest =
    Decode.field "spans"
        (Decode.list
            (Decode.map4 Slow
                (Decode.field "traceId" Decode.string)
                (Decode.field "name" Decode.string)
                (Decode.field "service" Decode.string)
                (Decode.field "durationMs" Decode.float)
            )
        )


problems : Decode.Decoder (List Problem)
problems =
    Decode.field "errors"
        (Decode.list
            (Decode.map5 Problem
                (Decode.field "time" Decode.string)
                (Decode.field "source" Decode.string)
                (Decode.field "name" Decode.string)
                (Decode.field "message" Decode.string)
                (Decode.field "service" Decode.string)
            )
        )


focused : Model -> Maybe String
focused model =
    case model.focus of
        Picked id ->
            Just id

        Newest ->
            Feed.withDefault [] model.traces |> List.head |> Maybe.map .id


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        filter =
            case model.show of
                Everything ->
                    []

                OnlyFailed ->
                    [ ( "status", Encode.string "error" ) ]
    in
    Sub.batch
        ([ Telemetry.tracesSearchFeed (Encode.object (( "limit", Encode.int 25 ) :: filter)) GotTraces
         , Telemetry.slowestFeed (Encode.object [ ( "limit", Encode.int 8 ) ]) GotSlowest
         , Telemetry.errorsFeed (Encode.object [ ( "limit", Encode.int 8 ) ]) GotProblems
         ]
            ++ (focused model
                    |> Maybe.map (\id -> [ Telemetry.traceGetFeed (Encode.object [ ( "traceId", Encode.string id ) ]) GotSpans ])
                    |> Maybe.withDefault []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotTraces value ->
            ( { model | traces = Feed.decode traces value }, Cmd.none )

        GotSpans value ->
            ( { model | spans = Feed.decode spans value }, Cmd.none )

        GotSlowest value ->
            ( { model | slowest = Feed.decode slowest value }, Cmd.none )

        GotProblems value ->
            ( { model | problems = Feed.decode problems value }, Cmd.none )

        Pick id ->
            ( { model | focus = Picked id, spans = Waiting }, Cmd.none )

        Showing label ->
            ( { model
                | show =
                    if label == "Failed" then
                        OnlyFailed

                    else
                        Everything
                , focus = Newest
              }
            , Cmd.none
            )


shown : (a -> Widget.Widget Msg) -> Feed a -> Widget.Widget Msg
shown draw data =
    case data of
        Waiting ->
            Widget.skeleton 4

        Ready value ->
            draw value

        Refused error ->
            Widget.emptyState Widget.Unexpected "The telemetry integration refused" (Encode.encode 0 error) []

        Garbled report ->
            Widget.emptyState Widget.Unexpected "Unexpected telemetry data" report []


milliseconds : Float -> String
milliseconds value =
    if value >= 1000 then
        String.fromFloat (toFloat (round (value / 100)) / 10) ++ " s"

    else
        String.fromFloat value ++ " ms"


badge : Status -> Widget.Widget Msg
badge given =
    case given of
        Fine ->
            Widget.tag Widget.Green "ok"

        Failed ->
            Widget.tag Widget.Red "error"


depth : List Span -> Span -> Int
depth all span =
    let
        climb parent steps =
            if steps > 32 then
                steps

            else
                case parent of
                    Nothing ->
                        steps

                    Just id ->
                        case List.head (List.filter (\other -> other.id == id) all) of
                            Nothing ->
                                steps

                            Just found ->
                                climb found.parent (steps + 1)
    in
    climb span.parent 0


waterfall : List Span -> Widget.Widget Msg
waterfall all =
    let
        total =
            all |> List.map (\span -> span.offsetMs + span.durationMs) |> List.maximum |> Maybe.withDefault 1
    in
    Widget.table [ "Span", "Service", "Starts at", "Took", "", "Status" ]
        (List.map
            (\span ->
                [ Widget.text (String.repeat (depth all span) "· " ++ span.name)
                , Widget.muted span.service
                , Widget.muted ("+" ++ milliseconds span.offsetMs)
                , Widget.text (milliseconds span.durationMs)
                , Widget.progress "" (round span.durationMs) (max 1 (round total))
                , case span.status of
                    Fine ->
                        badge Fine

                    Failed ->
                        Widget.tooltip "error" span.message
                ]
            )
            all
        )


view : Model -> Widget.Widget Msg
view model =
    let
        list =
            shown
                (\found ->
                    if List.isEmpty found then
                        Widget.emptyState Widget.NoData "No traces yet" "Work in the IDE and its traces show up here." []

                    else
                        Widget.table [ "Trace", "Service", "Started", "Took", "Spans", "Status" ]
                            (List.map
                                (\trace ->
                                    [ Widget.link trace.root (Pick trace.id)
                                    , Widget.muted trace.service
                                    , Widget.muted (String.slice 11 19 trace.start)
                                    , Widget.text (milliseconds trace.durationMs)
                                    , Widget.text (String.fromInt trace.spans)
                                    , badge trace.status
                                    ]
                                )
                                found
                            )
                )
                model.traces

        detail =
            case focused model of
                Nothing ->
                    Widget.emptyState Widget.NoData "Pick a trace" "Its spans open here as a waterfall." []

                Just id ->
                    Widget.card ("Trace " ++ String.left 8 id) (shown waterfall model.spans) []
    in
    Widget.screen "Traces"
        (Widget.page
            { title = "Traces"
            , subtitle = "Spans of the core, the MCP servers and the shell, from .teaide/telemetry"
            , actions = [ Widget.switcherOn [ ( "All", Widget.none ), ( "Failed", Widget.none ) ] Showing ]
            , body =
                Widget.column
                    [ Widget.masterDetail list detail
                    , Widget.grid
                        [ ( 8
                          , Widget.card "Slowest spans"
                                (shown
                                    (\found ->
                                        Widget.table [ "Span", "Service", "Took" ]
                                            (List.map
                                                (\slow -> [ Widget.link slow.name (Pick slow.trace), Widget.muted slow.service, Widget.text (milliseconds slow.durationMs) ])
                                                found
                                            )
                                    )
                                    model.slowest
                                )
                                []
                          )
                        , ( 8
                          , Widget.card "Recent errors"
                                (shown
                                    (\found ->
                                        if List.isEmpty found then
                                            Widget.emptyState Widget.NoData "No errors" "Nothing failed lately." []

                                        else
                                            Widget.feed
                                                (List.map
                                                    (\problem ->
                                                        { title =
                                                            if problem.name == "" then
                                                                problem.service

                                                            else
                                                                problem.name
                                                        , text = problem.message
                                                        , meta = String.slice 11 19 problem.time ++ " · " ++ problem.source
                                                        }
                                                    )
                                                    found
                                                )
                                    )
                                    model.problems
                                )
                                []
                          )
                        ]
                    ]
            }
        )
