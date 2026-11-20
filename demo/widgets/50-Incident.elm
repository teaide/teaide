module Incident exposing (main)

import Datadog
import Json.Decode as Decode
import Json.Encode as Encode
import Kubernetes
import Live
import Pagerduty
import Sentry
import Slack
import Teaide
import Widget


{-| A feed as it arrives: not yet, parsed, or unreadable.
-}
type Feed a
    = Waiting
    | Ready a
    | Broken String


{-| Where a PagerDuty incident stands.
-}
type Status
    = Triggered
    | Acknowledged
    | Resolved


type alias Incident =
    { id : String, title : String, status : Status, service : String, created : String, assignee : String }


type alias Oncall =
    { schedule : String, level : Int, user : String, until : String }


type alias Issue =
    { id : String, title : String, culprit : String, count : Int, users : Int, lastSeen : String }


{-| One frame of a Sentry stack trace: file, function, line, column.
-}
type alias Frame =
    { file : String, function : String, line : Int, column : Int }


type alias Channel =
    { id : String, name : String }


type alias Pod =
    { name : String, status : String, ready : String, restarts : Int, namespace : String, node : String }


type alias Tail =
    { pod : String, lines : List String }


type alias Message =
    { time : String, user : String, text : String }


{-| Which pod's log is tailed: the one restarting most, or one the person picked.
-}
type Watched
    = Crashing
    | Picked String


{-| What the person asked PagerDuty to do.
-}
type Action
    = Acknowledge String
    | Resolve String


{-| The last action and how it ended.
-}
type Outcome
    = Quiet
    | Asking Action
    | Did Action
    | Refused Action String


type alias Model =
    { incidents : Feed (List Incident)
    , urgent : Feed (List Incident)
    , oncalls : Feed (List Oncall)
    , errors : Feed (List Widget.Point)
    , sentryOrg : Feed String
    , issues : Feed (List Issue)
    , pods : Feed (List Pod)
    , watched : Watched
    , tail : Feed Tail
    , channels : Feed (List Channel)
    , messages : Feed (List Message)
    , outcome : Outcome
    , stack : Feed (List Frame)
    , jumped : Jump
    }


{-| Whether the last file the person opened from the incident reached the Code screen.
-}
type Jump
    = Steady
    | Unopened String String


type Msg
    = GotIncidents (Feed (List Incident))
    | GotUrgent (Feed (List Incident))
    | GotOncalls (Feed (List Oncall))
    | GotErrors (Feed (List Widget.Point))
    | GotSentryOrg (Feed String)
    | GotIssues (Feed (List Issue))
    | GotPods (Feed (List Pod))
    | GotTail (Feed Tail)
    | GotChannels (Feed (List Channel))
    | GotMessages (Feed (List Message))
    | Watch String
    | Run Action
    | Ran Action (Result String Decode.Value)
    | GotStack (Feed (List Frame))
    | Open String Int Int
    | Opened String (Result String Decode.Value)


main =
    Live.program
        { init =
            ( { incidents = Waiting
              , urgent = Waiting
              , oncalls = Waiting
              , errors = Waiting
              , sentryOrg = Waiting
              , issues = Waiting
              , pods = Waiting
              , watched = Crashing
              , tail = Waiting
              , channels = Waiting
              , messages = Waiting
              , stack = Waiting
              , jumped = Steady
              , outcome = Quiet
              }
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


incident : Decode.Decoder Incident
incident =
    Decode.map6 Incident
        (Decode.field "id" Decode.string)
        (Decode.field "title" Decode.string)
        (Decode.field "status"
            (Decode.string
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "triggered" ->
                                Decode.succeed Triggered

                            "acknowledged" ->
                                Decode.succeed Acknowledged

                            "resolved" ->
                                Decode.succeed Resolved

                            _ ->
                                Decode.fail tag
                    )
            )
        )
        (Decode.at [ "service", "summary" ] Decode.string)
        (Decode.field "created_at" (Decode.map (String.slice 11 16) Decode.string))
        (Decode.oneOf [ Decode.field "assignments" (Decode.index 0 (Decode.at [ "assignee", "summary" ] Decode.string)), Decode.succeed "nobody" ])


headline : Model -> Maybe Incident
headline model =
    case model.urgent of
        Ready incidents ->
            incidents |> List.filter (\one -> one.status /= Resolved) |> List.head

        _ ->
            Nothing


incidentChannel : Model -> Maybe Channel
incidentChannel model =
    case model.channels of
        Ready channels ->
            List.head (List.filter (\channel -> String.contains "incident" channel.name) channels)

        _ ->
            Nothing


service : Model -> String
service model =
    headline model |> Maybe.map .service |> Maybe.withDefault ""


affected : Model -> Feed (List Pod)
affected model =
    case model.pods of
        Ready pods ->
            case List.filter (\one -> service model /= "" && String.startsWith (service model ++ "-") one.name) pods of
                [] ->
                    Ready pods

                matching ->
                    Ready matching

        other ->
            other


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        none =
            Encode.object []

        pod =
            case model.watched of
                Picked name ->
                    Just name

                Crashing ->
                    case affected model of
                        Ready pods ->
                            pods |> List.sortBy (\one -> negate one.restarts) |> List.head |> Maybe.map .name

                        _ ->
                            Nothing

        namespaceOf name =
            case model.pods of
                Ready pods ->
                    pods |> List.filter (\one -> one.name == name) |> List.head |> Maybe.map .namespace |> Maybe.withDefault ""

                _ ->
                    ""

        tail name =
            Decode.map (\log -> Tail name (String.lines log)) Decode.string

        cell key =
            Decode.oneOf [ Decode.field key Decode.string, Decode.field key Decode.int |> Decode.map String.fromInt, Decode.succeed "" ]

        podRow =
            Decode.map6 Pod
                (Decode.field "Name" Decode.string)
                (cell "Status")
                (cell "Ready")
                (cell "Restarts" |> Decode.map (\shown -> String.words shown |> List.head |> Maybe.andThen String.toInt |> Maybe.withDefault 0))
                (cell "Namespace")
                (cell "Node")
    in
    Sub.batch
        ([ Pagerduty.listIncidentsFeed none (\value -> GotIncidents (feed (Decode.field "response" (Decode.list incident)) value))
         , Pagerduty.listIncidentsFeed
            (Encode.object [ ( "urgencies", Encode.list Encode.string [ "high" ] ), ( "statuses", Encode.list Encode.string [ "triggered", "acknowledged" ] ) ])
            (\value -> GotUrgent (feed (Decode.field "response" (Decode.list incident)) value))
         , Pagerduty.listOncallsFeed none
            (\value ->
                GotOncalls
                    (feed
                        (Decode.field "response"
                            (Decode.list
                                (Decode.map4 Oncall
                                    (Decode.oneOf [ Decode.at [ "schedule", "summary" ] Decode.string, Decode.succeed "Always" ])
                                    (Decode.field "escalation_level" Decode.int)
                                    (Decode.at [ "user", "summary" ] Decode.string)
                                    (Decode.oneOf [ Decode.field "end" (Decode.map (String.left 10) Decode.string), Decode.succeed "further notice" ])
                                )
                            )
                        )
                        value
                    )
            )
         , Datadog.getDatadogMetricFeed (Encode.object [ ( "queries", Encode.list Encode.string [ "error " ++ service model ] ), ( "from", Encode.string "now-2h" ), ( "to", Encode.string "now" ) ])
            (\value ->
                GotErrors
                    (feed
                        (Decode.map2
                            (\unit points -> List.map (\( time, rate ) -> { group = unit, key = time, value = rate }) points)
                            (Decode.field "unit" Decode.string)
                            (Decode.field "points"
                                (Decode.list (Decode.map2 Tuple.pair (Decode.field "time" (Decode.map (String.slice 11 16) Decode.string)) (Decode.field "value" Decode.float)))
                            )
                        )
                        value
                    )
            )
         , Sentry.findOrganizationsFeed none (\value -> GotSentryOrg (feed (Decode.field "organizations" (Decode.index 0 (Decode.field "slug" Decode.string))) value))
         , Kubernetes.resourcesListFeed (Encode.object [ ( "apiVersion", Encode.string "v1" ), ( "kind", Encode.string "Pod" ) ])
            (\value -> GotPods (feed (Decode.oneOf [ Decode.field "items" (Decode.list podRow), Decode.list podRow ]) value))
         , Slack.slackSearchChannelsFeed (Encode.object [ ( "query", Encode.string "" ) ])
            (\value ->
                GotChannels
                    (feed
                        (Decode.field "channels" (Decode.list (Decode.map2 Channel (Decode.field "id" Decode.string) (Decode.field "name" Decode.string))))
                        value
                    )
            )
         ]
            ++ (incidentChannel model
                    |> Maybe.map
                        (\channel ->
                            [ Slack.slackReadChannelFeed (Encode.object [ ( "channel_id", Encode.string channel.id ), ( "limit", Encode.int 20 ) ])
                                (\value ->
                GotMessages
                    (feed
                        (Decode.field "messages"
                            (Decode.map List.reverse
                                (Decode.list
                                    (Decode.map3 Message
                                        (Decode.map
                                            (\ts ->
                                                let
                                                    seconds =
                                                        Maybe.withDefault 0 (String.toInt (Maybe.withDefault "" (List.head (String.split "." ts))))
                                                in
                                                String.padLeft 2 '0' (String.fromInt (modBy 24 (seconds // 3600))) ++ ":" ++ String.padLeft 2 '0' (String.fromInt (modBy 60 (seconds // 60)))
                                            )
                                            (Decode.field "ts" Decode.string)
                                        )
                                        (Decode.field "user_name" Decode.string)
                                        (Decode.field "text" Decode.string)
                                    )
                                )
                            )
                        )
                        value
                    )
                                )
                            ]
                        )
                    |> Maybe.withDefault []
               )
            ++ (pod
                    |> Maybe.map (\name -> [ Kubernetes.podsLogFeed (Encode.object [ ( "name", Encode.string name ), ( "namespace", Encode.string (namespaceOf name) ), ( "tail", Encode.int 50 ) ]) (\value -> GotTail (feed (tail name) value)) ])
                    |> Maybe.withDefault []
               )
            ++ (case model.sentryOrg of
                    Ready org ->
                        Sentry.searchIssuesFeed
                            (Encode.object
                                [ ( "organizationSlug", Encode.string org )
                                , ( "query", Encode.string "is:unresolved level:error" )
                                , ( "sort", Encode.string "freq" )
                                , ( "limit", Encode.int 5 )
                                ]
                            )
                            (\value ->
                                GotIssues
                                    (feed
                                        (Decode.field "issues"
                                            (Decode.list
                                                (Decode.map6 Issue
                                                    (Decode.field "shortId" Decode.string)
                                                    (Decode.field "title" Decode.string)
                                                    (Decode.oneOf [ Decode.field "culprit" Decode.string, Decode.succeed "" ])
                                                    (Decode.field "occurrences" Decode.int)
                                                    (Decode.field "usersImpacted" Decode.int)
                                                    (Decode.oneOf [ Decode.field "lastSeen" Decode.string, Decode.succeed "" ])
                                                )
                                            )
                                        )
                                        value
                                    )
                            )
                            :: (case model.issues of
                                    Ready issues ->
                                        issues
                                            |> List.head
                                            |> Maybe.map
                                                (\one ->
                                                    [ Sentry.getIssueDetailsFeed (Encode.object [ ( "organizationSlug", Encode.string org ), ( "issueId", Encode.string one.id ) ])
                                                        (\value ->
                                                            GotStack
                                                                (feed
                                                                    (Decode.at [ "event", "exceptions" ]
                                                                        (Decode.index 0
                                                                            (Decode.at [ "stacktrace", "frames" ]
                                                                                (Decode.map List.reverse
                                                                                    (Decode.list
                                                                                        (Decode.map4 Frame
                                                                                            (Decode.field "filename" Decode.string)
                                                                                            (Decode.field "function" Decode.string)
                                                                                            (Decode.field "lineNo" Decode.int)
                                                                                            (Decode.field "colNo" Decode.int)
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
                                                )
                                            |> Maybe.withDefault []

                                    _ ->
                                        []
                               )

                    _ ->
                        []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotIncidents incidents ->
            ( { model | incidents = incidents }, Cmd.none )

        GotUrgent urgent ->
            ( { model | urgent = urgent }, Cmd.none )

        GotOncalls oncalls ->
            ( { model | oncalls = oncalls }, Cmd.none )

        GotErrors errors ->
            ( { model | errors = errors }, Cmd.none )

        GotSentryOrg org ->
            ( { model | sentryOrg = org }, Cmd.none )

        GotIssues issues ->
            ( { model | issues = issues }, Cmd.none )

        GotPods pods ->
            ( { model | pods = pods }, Cmd.none )

        GotTail tail ->
            ( { model | tail = tail }, Cmd.none )

        GotChannels channels ->
            ( { model | channels = channels }, Cmd.none )

        GotMessages messages ->
            ( { model | messages = messages }, Cmd.none )

        Watch name ->
            ( { model | watched = Picked name, tail = Waiting }, Cmd.none )

        Run action ->
            ( { model | outcome = Asking action }
            , Live.attempt (Ran action)
                (Pagerduty.manageIncidents
                    (Encode.object
                        [ ( "manage_request"
                          , Encode.object
                                (case action of
                                    Acknowledge id ->
                                        [ ( "incident_ids", Encode.list Encode.string [ id ] ), ( "status", Encode.string "acknowledged" ) ]

                                    Resolve id ->
                                        [ ( "incident_ids", Encode.list Encode.string [ id ] ), ( "status", Encode.string "resolved" ) ]
                                )
                          )
                        ]
                    )
                )
            )

        Ran action (Ok _) ->
            ( { model | outcome = Did action }, Cmd.none )

        Ran action (Err why) ->
            ( { model | outcome = Refused action why }, Cmd.none )

        GotStack stack ->
            ( { model | stack = stack }, Cmd.none )

        Open path line column ->
            ( model
            , Live.attempt (Opened path)
                (Teaide.openFile (Encode.object [ ( "path", Encode.string path ), ( "line", Encode.int line ), ( "column", Encode.int column ) ]))
            )

        Opened _ (Ok _) ->
            ( { model | jumped = Steady }, Cmd.none )

        Opened path (Err why) ->
            ( { model | jumped = Unopened path why }, Cmd.none )


shown : (a -> Widget.Widget Msg) -> Feed a -> Widget.Widget Msg
shown draw data =
    case data of
        Waiting ->
            Widget.skeleton 3

        Ready value ->
            draw value

        Broken why ->
            Widget.emptyState Widget.Unexpected "Could not read" why []


view : Model -> Widget.Widget Msg
view model =
    let
        described action =
            case action of
                Acknowledge id ->
                    "Acknowledge " ++ id

                Resolve id ->
                    "Resolve " ++ id

        outcome =
            case model.outcome of
                Quiet ->
                    []

                Asking action ->
                    [ Widget.loading Widget.Active (described action ++ ": waiting for confirmation") ]

                Did action ->
                    [ Widget.notification Widget.Success "PagerDuty" (described action ++ ": done") ]

                Refused action why ->
                    [ Widget.notification Widget.Error (described action) why ]

        culprit issues =
            List.head issues

        frames =
            case model.stack of
                Ready stack ->
                    Widget.list "Stack trace"
                        (List.map
                            (\frame ->
                                if String.startsWith "node_modules/" frame.file then
                                    Widget.muted (frame.function ++ " · " ++ frame.file ++ ":" ++ String.fromInt frame.line)

                                else
                                    Widget.line [ Widget.link (frame.file ++ ":" ++ String.fromInt frame.line) (Open frame.file frame.line frame.column), Widget.muted frame.function ]
                            )
                            stack
                        )

                Waiting ->
                    Widget.none

                Broken why ->
                    Widget.muted ("No stack trace: " ++ why)

        buttons one =
            case one.status of
                Triggered ->
                    [ Widget.button "Acknowledge" (Run (Acknowledge one.id))
                    , Widget.tonedButton Widget.Danger "Resolve" (Run (Resolve one.id))
                    ]

                Acknowledged ->
                    [ Widget.tonedButton Widget.Danger "Resolve" (Run (Resolve one.id)) ]

                Resolved ->
                    []

        lead =
            headline model

        named =
            service model

        top =
            case model.issues of
                Ready issues ->
                    culprit issues

                _ ->
                    Nothing

        story =
            String.join " → "
                (List.filterMap identity
                    [ lead |> Maybe.map (\one -> "paged at " ++ one.created ++ " on " ++ one.service ++ ", assigned to " ++ one.assignee)
                    , top |> Maybe.map (\one -> one.id ++ " in " ++ one.culprit ++ ", " ++ String.fromInt one.count ++ " events")
                    ]
                )

        statusTag status =
            case status of
                Triggered ->
                    Widget.tag Widget.Red "triggered"

                Acknowledged ->
                    Widget.tag Widget.Purple "acknowledged"

                Resolved ->
                    Widget.tag Widget.Green "resolved"

        podTag status =
            case status of
                "Running" ->
                    Widget.tag Widget.Green status

                "CrashLoopBackOff" ->
                    Widget.tag Widget.Red status

                _ ->
                    Widget.tag Widget.Gray status
    in
    Widget.screen "Incident"
        (Widget.page
            { title = lead |> Maybe.map .title |> Maybe.withDefault "No open incident"
            , subtitle = story
            , actions = lead |> Maybe.map buttons |> Maybe.withDefault []
            , body =
                Widget.column
                    (outcome
                        ++ [ Widget.dashboard
                                [ shown (\points -> points |> List.reverse |> List.head |> Maybe.map (\last -> Widget.metric ("Error rate, " ++ named) last.value) |> Maybe.withDefault (Widget.muted "no data points")) model.errors
                                , shown (\issues -> culprit issues |> Maybe.map (\one -> Widget.metric (one.id ++ ", events") (toFloat one.count)) |> Maybe.withDefault (Widget.muted "No errors")) model.issues
                                , shown (\pods -> Widget.metric "Pod restarts" (toFloat (List.sum (List.map .restarts pods)))) (affected model)
                                , shown
                                    (\oncalls ->
                                        oncalls
                                            |> List.filter (\one -> one.level == 1)
                                            |> List.head
                                            |> Maybe.map (\one -> Widget.card "On call" (Widget.line [ Widget.avatar one.user, Widget.heading one.user ]) [ Widget.muted (one.schedule ++ " until " ++ one.until) ])
                                            |> Maybe.withDefault (Widget.muted "nobody on call")
                                    )
                                    model.oncalls
                                ]
                           , Widget.grid
                                [ ( 11
                                  , Widget.card "PagerDuty"
                                        (shown
                                            (\incidents ->
                                                Widget.table [ "Incident", "Service", "Status", "Created", "" ]
                                                    (List.map
                                                        (\one ->
                                                            [ Widget.text one.title
                                                            , Widget.muted one.service
                                                            , statusTag one.status
                                                            , Widget.muted one.created
                                                            , Widget.line (buttons one)
                                                            ]
                                                        )
                                                        incidents
                                                    )
                                            )
                                            model.incidents
                                        )
                                        []
                                  )
                                , ( 5
                                  , Widget.card "On-call rota"
                                        (shown (\oncalls -> Widget.keyValue (List.map (\one -> ( one.schedule ++ " · " ++ String.fromInt one.level, one.user ++ " until " ++ one.until )) oncalls)) model.oncalls)
                                        []
                                  )
                                ]
                           , Widget.grid
                                [ ( 11
                                  , Widget.card ("Datadog: error rate, " ++ named)
                                        (shown (Widget.chart Widget.LineChart ("error rate, " ++ named)) model.errors)
                                        [ Widget.muted (lead |> Maybe.map (\one -> "Paged at " ++ one.created) |> Maybe.withDefault "") ]
                                  )
                                , ( 5
                                  , Widget.card "Sentry"
                                        (shown
                                            (\issues ->
                                                culprit issues
                                                    |> Maybe.map
                                                        (\one ->
                                                            Widget.column
                                                                [ Widget.notification Widget.Error one.id one.title
                                                                , Widget.line [ Widget.muted "Where", Widget.text one.culprit ]
                                                                , frames
                                                                , case model.jumped of
                                                                    Steady ->
                                                                        Widget.none

                                                                    Unopened path why ->
                                                                        Widget.notification Widget.Error ("Could not open " ++ path) why
                                                                , Widget.keyValue
                                                                    [ ( "Events", String.fromInt one.count )
                                                                    , ( "Users", String.fromInt one.users )
                                                                    , ( "Last seen", one.lastSeen )
                                                                    ]
                                                                ]
                                                        )
                                                    |> Maybe.withDefault (Widget.emptyState Widget.NotFound "No errors" "Sentry has no unresolved errors" [])
                                            )
                                            model.issues
                                        )
                                        []
                                  )
                                ]
                           , Widget.grid
                                [ ( 9
                                  , Widget.card "Kubernetes: pods"
                                        (Widget.column
                                            [ shown
                                                (\pods ->
                                                    Widget.table [ "Pod", "Status", "Ready", "Restarts", "Node", "" ]
                                                        (List.map
                                                            (\one ->
                                                                [ Widget.text one.name
                                                                , podTag one.status
                                                                , Widget.muted one.ready
                                                                , Widget.text (String.fromInt one.restarts)
                                                                , Widget.muted one.node
                                                                , Widget.link "Log" (Watch one.name)
                                                                ]
                                                            )
                                                            pods
                                                        )
                                                )
                                                (affected model)
                                            , shown (\tail -> Widget.column [ Widget.label ("kubectl logs " ++ tail.pod), Widget.code (String.join "\n" tail.lines) ]) model.tail
                                            ]
                                        )
                                        []
                                  )
                                , ( 7
                                  , Widget.card ("Slack #" ++ (incidentChannel model |> Maybe.map .name |> Maybe.withDefault "incidents"))
                                        (shown (\messages -> Widget.feed (List.map (\one -> { title = one.user, text = one.text, meta = one.time }) messages)) model.messages)
                                        []
                                  )
                                ]
                           ]
                    )
            }
        )
