module DatadogMonitors exposing (main)

import Datadog
import Feed
import Json.Decode
import Json.Encode
import Live
import Widget


{-| Whether a monitor notifies: live, muted, or a draft that was never published.
-}
type Sound
    = Notifying
    | Muted
    | Draft


type alias Monitor =
    { id : Int, name : String, kind : String, status : String, query : String, message : String, priority : Int, sound : Sound, triggered : Maybe String, tags : List String }


{-| The last draft the person asked Datadog to create, and how it ended.
-}
type Outcome
    = Quiet
    | Asking String
    | Did String
    | Refused String String


type alias Model =
    { monitors : Feed.Feed (List Monitor)
    , search : String
    , status : String
    , picked : Maybe Int
    , outcome : Outcome
    }


type Msg
    = GotMonitors Json.Decode.Value
    | Search String
    | Status String
    | Pick Int
    | Clone Monitor
    | Cloned String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { monitors = Feed.Waiting, search = "", status = "Any status", picked = Nothing, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Datadog.searchDatadogMonitorsFeed
                    (Json.Encode.object
                        [ ( "query"
                          , Json.Encode.string
                                (String.trim
                                    ((statuses |> List.filter (\( label, _ ) -> label == model.status) |> List.head |> Maybe.map Tuple.second |> Maybe.withDefault "")
                                        ++ " "
                                        ++ model.search
                                    )
                                )
                          )
                        , ( "include_tags", Json.Encode.bool True )
                        ]
                    )
                    GotMonitors
        }


statuses : List ( String, String )
statuses =
    [ ( "Any status", "" ), ( "Alert", "status:alert" ), ( "Warn", "status:warn" ), ( "OK", "status:ok" ), ( "No Data", "status:nodata" ), ( "Muted", "muted:true" ) ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotMonitors value ->
            ( { model
                | monitors =
                    Feed.decode
                        (Json.Decode.field "monitors"
                            (Json.Decode.list
                                (Json.Decode.map8 (\id name kind status query message priority rest -> { id = id, name = name, kind = kind, status = status, query = query, message = message, priority = priority, sound = rest.sound, triggered = rest.triggered, tags = rest.tags })
                                    (Json.Decode.field "id" Json.Decode.int)
                                    (Json.Decode.field "name" Json.Decode.string)
                                    (Json.Decode.oneOf [ Json.Decode.field "type" Json.Decode.string, Json.Decode.succeed "" ])
                                    (Json.Decode.field "status" Json.Decode.string)
                                    (Json.Decode.oneOf [ Json.Decode.field "query" Json.Decode.string, Json.Decode.succeed "" ])
                                    (Json.Decode.oneOf [ Json.Decode.field "message" Json.Decode.string, Json.Decode.succeed "" ])
                                    (Json.Decode.oneOf [ Json.Decode.field "priority" Json.Decode.int, Json.Decode.succeed 5 ])
                                    (Json.Decode.map4
                                        (\muted draft triggered tags ->
                                            { sound =
                                                case ( draft, muted ) of
                                                    ( Just True, _ ) ->
                                                        Draft

                                                    ( _, Just True ) ->
                                                        Muted

                                                    _ ->
                                                        Notifying
                                            , triggered = triggered
                                            , tags = tags
                                            }
                                        )
                                        (Json.Decode.maybe (Json.Decode.field "muted" Json.Decode.bool))
                                        (Json.Decode.maybe (Json.Decode.field "draft" Json.Decode.bool))
                                        (Json.Decode.maybe (Json.Decode.field "last_triggered" Json.Decode.string))
                                        (Json.Decode.oneOf [ Json.Decode.field "tags" (Json.Decode.list Json.Decode.string), Json.Decode.succeed [] ])
                                    )
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Search words ->
            ( { model | search = words, monitors = Feed.Waiting }, Cmd.none )

        Status label ->
            ( { model | status = label, monitors = Feed.Waiting }, Cmd.none )

        Pick id ->
            ( { model | picked = Just id }, Cmd.none )

        Clone monitor ->
            let
                name =
                    "Copy of " ++ monitor.name
            in
            ( { model | outcome = Asking name }
            , Live.attempt (Cloned name)
                (Datadog.createDatadogMonitor
                    (Json.Encode.object
                        [ ( "name", Json.Encode.string name )
                        , ( "type", Json.Encode.string monitor.kind )
                        , ( "query", Json.Encode.string monitor.query )
                        , ( "message", Json.Encode.string monitor.message )
                        , ( "tags", Json.Encode.list Json.Encode.string monitor.tags )
                        ]
                    )
                )
            )

        Cloned name (Ok _) ->
            ( { model | outcome = Did name }, Cmd.none )

        Cloned name (Err why) ->
            ( { model | outcome = Refused name why }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        banner =
            case model.outcome of
                Quiet ->
                    []

                Asking name ->
                    [ Widget.loading Widget.Active ("Create the draft monitor " ++ name) ]

                Did name ->
                    [ Widget.notification Widget.Success "Datadog" ("Draft monitor created: " ++ name ++ ". Publish it in Datadog to make it notify.") ]

                Refused name why ->
                    [ Widget.notification Widget.Error ("Creating " ++ name ++ " was refused") why ]

        statusTag status =
            case status of
                "Alert" ->
                    Widget.tag Widget.Red status

                "Warn" ->
                    Widget.tag Widget.Purple status

                "OK" ->
                    Widget.tag Widget.Green status

                _ ->
                    Widget.tag Widget.Gray status

        count status monitors =
            toFloat (List.length (List.filter (\monitor -> monitor.status == status) monitors))

        row monitor =
            [ Widget.line
                (statusTag monitor.status
                    :: (case monitor.sound of
                            Muted ->
                                [ Widget.tag Widget.CoolGray "Muted" ]

                            Draft ->
                                [ Widget.tag Widget.Cyan "Draft" ]

                            Notifying ->
                                []
                       )
                )
            , Widget.tag Widget.Blue ("P" ++ String.fromInt monitor.priority)
            , Widget.column [ Widget.link monitor.name (Pick monitor.id), Widget.muted (String.join " " monitor.tags) ]
            , Widget.muted monitor.kind
            , Widget.muted (monitor.triggered |> Maybe.map (\time -> String.replace "T" " " (String.left 16 time)) |> Maybe.withDefault "never")
            , Widget.button "Clone as draft" (Clone monitor)
            ]

        detail monitors =
            monitors
                |> List.filter (\monitor -> Just monitor.id == model.picked)
                |> List.head
                |> Maybe.map
                    (\monitor ->
                        Widget.tile
                            [ Widget.line [ statusTag monitor.status, Widget.heading monitor.name ]
                            , Widget.code monitor.query
                            , Widget.text monitor.message
                            ]
                    )
                |> Maybe.withDefault Widget.none
    in
    Widget.panel "Datadog monitors"
        [ Widget.column banner
        , Widget.toolbar
            [ Widget.search "Search monitors, e.g. service:api priority:p1" Search
            , Widget.dropdown "Status" (List.map Tuple.first statuses) model.status Status
            ]
        , case model.monitors of
            Feed.Waiting ->
                Widget.skeleton 4

            Feed.Ready [] ->
                Widget.emptyState Widget.NotFound "No monitors" "Nothing matches this search and status." []

            Feed.Ready monitors ->
                Widget.column
                    [ Widget.dashboard
                        [ Widget.tonedMetric Widget.Danger "Alert" (count "Alert" monitors) ""
                        , Widget.tonedMetric Widget.Attention "Warn" (count "Warn" monitors) ""
                        , Widget.tonedMetric Widget.Good "OK" (count "OK" monitors) ""
                        , Widget.metric "No Data" (count "No Data" monitors)
                        ]
                    , detail monitors
                    , Widget.table [ "Status", "Priority", "Monitor", "Type", "Last triggered", "" ] (List.map row monitors)
                    ]

            Feed.Refused error ->
                Widget.notification Widget.Error "Datadog refused" (Json.Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "Datadog answered in a format this widget does not read" report
        ]
