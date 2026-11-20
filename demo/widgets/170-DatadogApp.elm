module DatadogApp exposing (main)

import Datadog
import Feed
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Model =
    { alerting : Feed.Feed (List String) }


main : Live.Program Model Json.Decode.Value (Widget.Widget Json.Decode.Value)
main =
    Live.program
        { init = ( { alerting = Feed.Waiting }, Cmd.none )
        , update = \value _ -> ( { alerting = Feed.decode (Json.Decode.field "monitors" (Json.Decode.list (Json.Decode.field "name" Json.Decode.string))) value }, Cmd.none )
        , view =
            \model ->
                Widget.screen "Datadog"
                    (Widget.page
                        { title = "Datadog"
                        , subtitle =
                            case model.alerting of
                                Feed.Ready [] ->
                                    "No monitor is alerting"

                                Feed.Ready names ->
                                    String.fromInt (List.length names) ++ " monitors alerting: " ++ String.join " · " names

                                _ ->
                                    "Monitors, metrics, logs and dashboards"
                        , actions = []
                        , body =
                            Widget.tabs
                                [ ( "Monitors", Widget.embed "DatadogMonitors" )
                                , ( "Metrics", Widget.embed "DatadogMetrics" )
                                , ( "Logs", Widget.embed "DatadogLogs" )
                                , ( "Dashboards", Widget.embed "DatadogDashboard" )
                                ]
                        }
                    )
        , subscriptions = \_ -> Datadog.searchDatadogMonitorsFeed (Json.Encode.object [ ( "query", Json.Encode.string "status:alert muted:false" ) ]) identity
        }
