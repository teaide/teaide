module Incident exposing (main)

import Datadog
import Json.Decode as Decode
import Json.Encode as Encode
import Kubernetes
import Live
import Pagerduty
import Sentry
import Slack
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
    { id : String, title : String, status : Status, service : String, urgency : String, created : String, assignee : String }


type alias Oncall =
    { schedule : String, level : Int, user : String, until : String }


type alias Issue =
    { id : String, title : String, culprit : String, count : Int, users : Int, lastSeen : String }


type alias Pod =
    { name : String, status : String, ready : String, restarts : Int, age : String, node : String }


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
    , oncalls : Feed (List Oncall)
    , errors : Feed (List Widget.Point)
    , issues : Feed (List Issue)
    , pods : Feed (List Pod)
    , watched : Watched
    , tail : Feed Tail
    , messages : Feed (List Message)
    , outcome : Outcome
    }


type Msg
    = GotIncidents (Feed (List Incident))
    | GotOncalls (Feed (List Oncall))
    | GotErrors (Feed (List Widget.Point))
    | GotIssues (Feed (List Issue))
    | GotPods (Feed (List Pod))
    | GotTail (Feed Tail)
    | GotMessages (Feed (List Message))
    | Watch String
    | Run Action
    | Ran Action (Result String Decode.Value)


main =
    Live.program
        { init =
            ( { incidents = Waiting
              , oncalls = Waiting
              , errors = Waiting
              , issues = Waiting
              , pods = Waiting
              , watched = Crashing
              , tail = Waiting
              , messages = Waiting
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
    Decode.map7 Incident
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
        (Decode.field "service" Decode.string)
        (Decode.field "urgency" Decode.string)
        (Decode.field "created" Decode.string)
        (Decode.field "assignee" Decode.string)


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
                    case model.pods of
                        Ready pods ->
                            pods |> List.sortBy (\one -> negate one.restarts) |> List.head |> Maybe.map .name

                        _ ->
                            Nothing

        tail =
            Decode.map2 Tail
                (Decode.field "pod" Decode.string)
                (Decode.field "lines" (Decode.list Decode.string))
    in
    Sub.batch
        ([ Pagerduty.listIncidentsFeed none (\value -> GotIncidents (feed (Decode.field "incidents" (Decode.list incident)) value))
         , Pagerduty.listOncallsFeed none
            (\value ->
                GotOncalls
                    (feed
                        (Decode.field "oncalls"
                            (Decode.list
                                (Decode.map4 Oncall
                                    (Decode.field "schedule" Decode.string)
                                    (Decode.field "level" Decode.int)
                                    (Decode.field "user" Decode.string)
                                    (Decode.field "end" Decode.string)
                                )
                            )
                        )
                        value
                    )
            )
         , Datadog.queryMetricsFeed (Encode.object [ ( "query", Encode.string "error checkout" ) ])
            (\value ->
                GotErrors
                    (feed
                        (Decode.map2
                            (\unit points -> List.map (\( time, rate ) -> { group = "checkout, " ++ unit, key = time, value = rate }) points)
                            (Decode.field "unit" Decode.string)
                            (Decode.field "points"
                                (Decode.list (Decode.map2 Tuple.pair (Decode.field "time" Decode.string) (Decode.field "value" Decode.float)))
                            )
                        )
                        value
                    )
            )
         , Sentry.searchIssuesFeed none
            (\value ->
                GotIssues
                    (feed
                        (Decode.field "issues"
                            (Decode.list
                                (Decode.map6 Issue
                                    (Decode.field "id" Decode.string)
                                    (Decode.field "title" Decode.string)
                                    (Decode.field "culprit" Decode.string)
                                    (Decode.field "count" Decode.int)
                                    (Decode.field "users" Decode.int)
                                    (Decode.field "lastSeen" Decode.string)
                                )
                            )
                        )
                        value
                    )
            )
         , Kubernetes.podsListFeed (Encode.object [ ( "namespace", Encode.string "kaiten-prod" ) ])
            (\value ->
                GotPods
                    (feed
                        (Decode.field "pods"
                            (Decode.list
                                (Decode.map6 Pod
                                    (Decode.field "name" Decode.string)
                                    (Decode.field "status" Decode.string)
                                    (Decode.field "ready" Decode.string)
                                    (Decode.field "restarts" Decode.int)
                                    (Decode.field "age" Decode.string)
                                    (Decode.field "node" Decode.string)
                                )
                            )
                            |> Decode.map (List.filter (\one -> String.startsWith "checkout-" one.name))
                        )
                        value
                    )
            )
         , Slack.slackGetChannelHistoryFeed (Encode.object [ ( "channel_id", Encode.string "C03" ), ( "limit", Encode.int 20 ) ])
            (\value ->
                GotMessages
                    (feed
                        (Decode.field "messages"
                            (Decode.list
                                (Decode.map3 Message
                                    (Decode.field "ts" Decode.string)
                                    (Decode.field "user" Decode.string)
                                    (Decode.field "text" Decode.string)
                                )
                            )
                        )
                        value
                    )
            )
         ]
            ++ (pod
                    |> Maybe.map (\name -> [ Kubernetes.podsLogFeed (Encode.object [ ( "name", Encode.string name ) ]) (\value -> GotTail (feed tail value)) ])
                    |> Maybe.withDefault []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotIncidents incidents ->
            ( { model | incidents = incidents }, Cmd.none )

        GotOncalls oncalls ->
            ( { model | oncalls = oncalls }, Cmd.none )

        GotErrors errors ->
            ( { model | errors = errors }, Cmd.none )

        GotIssues issues ->
            ( { model | issues = issues }, Cmd.none )

        GotPods pods ->
            ( { model | pods = pods }, Cmd.none )

        GotTail tail ->
            ( { model | tail = tail }, Cmd.none )

        GotMessages messages ->
            ( { model | messages = messages }, Cmd.none )

        Watch name ->
            ( { model | watched = Picked name, tail = Waiting }, Cmd.none )

        Run action ->
            ( { model | outcome = Asking action }
            , Live.attempt (Ran action)
                (case action of
                    Acknowledge id ->
                        Pagerduty.acknowledgeIncident (Encode.object [ ( "incident_id", Encode.string id ) ])

                    Resolve id ->
                        Pagerduty.resolveIncident (Encode.object [ ( "incident_id", Encode.string id ) ])
                )
            )

        Ran action (Ok value) ->
            ( { model
                | outcome = Did action
                , incidents =
                    case ( model.incidents, Decode.decodeValue incident value ) of
                        ( Ready incidents, Ok changed ) ->
                            Ready
                                (List.map
                                    (\one ->
                                        if one.id == changed.id then
                                            changed

                                        else
                                            one
                                    )
                                    incidents
                                )

                        _ ->
                            model.incidents
              }
            , Cmd.none
            )

        Ran action (Err why) ->
            ( { model | outcome = Refused action why }, Cmd.none )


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
            issues |> List.filter (\one -> one.id == "S-881") |> List.head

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

        headline =
            case model.incidents of
                Ready incidents ->
                    incidents |> List.filter (\one -> one.service == "checkout" && one.status /= Resolved) |> List.head

                _ ->
                    Nothing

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
            { title = headline |> Maybe.map .title |> Maybe.withDefault "Incident: checkout"
            , subtitle = "08:44 rollout of 2.4-rc3 → checkout errors since 08:50 → S-881, checkout.ts:88 'street' (KAI-111)"
            , actions = headline |> Maybe.map buttons |> Maybe.withDefault []
            , body =
                Widget.column
                    (outcome
                        ++ [ Widget.dashboard
                                [ shown (\points -> points |> List.reverse |> List.head |> Maybe.map (\last -> Widget.metric "Checkout errors, %" last.value) |> Maybe.withDefault (Widget.muted "no data points")) model.errors
                                , shown (\issues -> culprit issues |> Maybe.map (\one -> Widget.metric "S-881, events" (toFloat one.count)) |> Maybe.withDefault (Widget.muted "No S-881")) model.issues
                                , shown (\pods -> Widget.metric "Checkout pod restarts" (toFloat (List.sum (List.map .restarts pods)))) model.pods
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
                                  , Widget.card "Datadog: checkout error rate"
                                        (shown (Widget.chart Widget.LineChart "error rate, checkout") model.errors)
                                        [ Widget.muted "08:44 rollout of 2.4-rc3 · 08:50 errors start rising" ]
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
                                                                , Widget.keyValue
                                                                    [ ( "Where", one.culprit )
                                                                    , ( "Events", String.fromInt one.count )
                                                                    , ( "Users", String.fromInt one.users )
                                                                    , ( "Last seen", one.lastSeen )
                                                                    ]
                                                                ]
                                                        )
                                                    |> Maybe.withDefault (Widget.emptyState Widget.NotFound "No S-881" "The error is not among the unresolved ones" [])
                                            )
                                            model.issues
                                        )
                                        []
                                  )
                                ]
                           , Widget.grid
                                [ ( 9
                                  , Widget.card "Kubernetes: checkout pods"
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
                                                model.pods
                                            , shown (\tail -> Widget.column [ Widget.label ("kubectl logs " ++ tail.pod), Widget.code (String.join "\n" tail.lines) ]) model.tail
                                            ]
                                        )
                                        []
                                  )
                                , ( 7
                                  , Widget.card "Slack #incidents"
                                        (shown (\messages -> Widget.feed (List.map (\one -> { title = one.user, text = one.text, meta = one.time }) messages)) model.messages)
                                        []
                                  )
                                ]
                           ]
                    )
            }
        )
