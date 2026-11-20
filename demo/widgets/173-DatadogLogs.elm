module DatadogLogs exposing (main)

import Datadog
import Feed
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Log =
    { time : String, service : String, status : String, host : String, message : String }


type alias Model =
    { logs : Feed.Feed (List Log)
    , counts : Feed.Feed (List Widget.Point)
    , search : String
    , status : String
    }


type Msg
    = GotLogs Json.Decode.Value
    | GotCounts Json.Decode.Value
    | Search String
    | Status String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { logs = Feed.Waiting, counts = Feed.Waiting, search = "", status = everything }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                let
                    query =
                        String.trim
                            ((if model.status == everything then
                                ""

                              else
                                "status:" ++ model.status
                             )
                                ++ " "
                                ++ model.search
                            )
                in
                Sub.batch
                    [ Datadog.searchDatadogLogsFeed (Json.Encode.object [ ( "query", Json.Encode.string query ), ( "from", Json.Encode.string "now-2h" ), ( "to", Json.Encode.string "now" ), ( "sort", Json.Encode.string "-timestamp" ) ]) GotLogs
                    , Datadog.analyzeDatadogLogsFeed
                        (Json.Encode.object
                            [ ( "sql_query", Json.Encode.string "SELECT service, COUNT(*) FROM logs GROUP BY service ORDER BY COUNT(*) DESC" )
                            , ( "filter", Json.Encode.string query )
                            , ( "from", Json.Encode.string "now-2h" )
                            , ( "to", Json.Encode.string "now" )
                            ]
                        )
                        GotCounts
                    ]
        }


everything : String
everything =
    "Any status"


text : String -> Json.Decode.Decoder String
text key =
    Json.Decode.oneOf [ Json.Decode.field key Json.Decode.string, Json.Decode.succeed "" ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotLogs value ->
            ( { model | logs = Feed.decode (Json.Decode.field "logs" (Json.Decode.list (Json.Decode.map5 Log (text "timestamp") (text "service") (text "status") (text "host") (text "message")))) value }, Cmd.none )

        GotCounts value ->
            ( { model
                | counts =
                    Feed.decode
                        (Json.Decode.field "rows"
                            (Json.Decode.list (Json.Decode.map2 (\name count -> { group = "logs", key = name, value = count }) (Json.Decode.index 0 Json.Decode.string) (Json.Decode.index 1 Json.Decode.float)))
                        )
                        value
              }
            , Cmd.none
            )

        Search words ->
            ( { model | search = words, logs = Feed.Waiting, counts = Feed.Waiting }, Cmd.none )

        Status label ->
            ( { model | status = label, logs = Feed.Waiting, counts = Feed.Waiting }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        shown draw feed =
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
    Widget.panel "Datadog logs"
        [ Widget.toolbar
            [ Widget.search "Search logs, e.g. service:api P2022" Search
            , Widget.dropdown "Status" [ everything, "error", "warn", "info" ] model.status Status
            ]
        , Widget.card "Logs by service, last 2 hours" (shown (Widget.chart Widget.BarChart "logs by service") model.counts) []
        , shown
            (\logs ->
                if List.isEmpty logs then
                    Widget.emptyState Widget.NotFound "No logs" "Nothing matches this search in the last two hours." []

                else
                    Widget.table [ "Time", "Status", "Service", "Host", "Message" ]
                        (List.map
                            (\log ->
                                [ Widget.muted (String.slice 11 19 log.time)
                                , case log.status of
                                    "error" ->
                                        Widget.tag Widget.Red "error"

                                    "warn" ->
                                        Widget.tag Widget.Purple "warn"

                                    other ->
                                        Widget.tag Widget.Gray other
                                , Widget.text log.service
                                , Widget.muted log.host
                                , Widget.text log.message
                                ]
                            )
                            logs
                        )
            )
            model.logs
        ]
