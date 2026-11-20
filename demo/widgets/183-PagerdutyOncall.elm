module PagerdutyOncall exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Live
import Pagerduty
import Widget


type alias Oncall =
    { policy : String, level : Int, schedule : Maybe String, user : String, until : Maybe String }


type alias Policy =
    { id : String, name : String, levels : List Level }


{-| One level of an escalation policy: who it pages and how long before the next level.
-}
type alias Level =
    { minutes : Int, targets : List String }


type alias Schedule =
    { id : String, name : String, zone : String }


type alias Rotation =
    { name : String, about : String, zone : String, days : Int, users : List String }


{-| Which schedule's rotation is shown: the first, or one the person picked.
-}
type Focus
    = First
    | Picked String


type alias Model =
    { oncalls : Feed.Feed (List Oncall)
    , policies : Feed.Feed (List Policy)
    , schedules : Feed.Feed (List Schedule)
    , focus : Focus
    , rotation : Feed.Feed Rotation
    }


type Msg
    = GotOncalls Json.Decode.Value
    | GotPolicies Json.Decode.Value
    | GotSchedules Json.Decode.Value
    | GotRotation Json.Decode.Value
    | Pick String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { oncalls = Feed.Waiting, policies = Feed.Waiting, schedules = Feed.Waiting, focus = First, rotation = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


text : String -> Json.Decode.Decoder String
text key =
    Json.Decode.oneOf [ Json.Decode.field key (Json.Decode.map (Maybe.withDefault "") (Json.Decode.nullable Json.Decode.string)), Json.Decode.succeed "" ]


summary : Json.Decode.Decoder String
summary =
    Json.Decode.oneOf [ Json.Decode.field "summary" Json.Decode.string, Json.Decode.field "id" Json.Decode.string ]


focused : Model -> Maybe String
focused model =
    case model.focus of
        Picked id ->
            Just id

        First ->
            Feed.withDefault [] model.schedules |> List.head |> Maybe.map .id


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        ([ Pagerduty.listOncallsFeed (Json.Encode.object []) GotOncalls
         , Pagerduty.listEscalationPoliciesFeed (Json.Encode.object []) GotPolicies
         , Pagerduty.listSchedulesFeed (Json.Encode.object [ ( "query_model", Json.Encode.object [] ) ]) GotSchedules
         ]
            ++ (focused model
                    |> Maybe.map (\id -> [ Pagerduty.getScheduleFeed (Json.Encode.object [ ( "schedule_id", Json.Encode.string id ) ]) GotRotation ])
                    |> Maybe.withDefault []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotOncalls value ->
            ( { model
                | oncalls =
                    Feed.decode
                        (Json.Decode.field "response"
                            (Json.Decode.list
                                (Json.Decode.map5 Oncall
                                    (Json.Decode.at [ "escalation_policy", "id" ] Json.Decode.string)
                                    (Json.Decode.oneOf [ Json.Decode.field "escalation_level" Json.Decode.int, Json.Decode.succeed 1 ])
                                    (Json.Decode.oneOf [ Json.Decode.field "schedule" (Json.Decode.nullable summary), Json.Decode.succeed Nothing ])
                                    (Json.Decode.field "user" summary)
                                    (Json.Decode.oneOf [ Json.Decode.field "end" (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotPolicies value ->
            ( { model
                | policies =
                    Feed.decode
                        (Json.Decode.field "response"
                            (Json.Decode.list
                                (Json.Decode.map3 Policy
                                    (Json.Decode.field "id" Json.Decode.string)
                                    (Json.Decode.field "name" Json.Decode.string)
                                    (Json.Decode.field "escalation_rules"
                                        (Json.Decode.list (Json.Decode.map2 Level (Json.Decode.field "escalation_delay_in_minutes" Json.Decode.int) (Json.Decode.field "targets" (Json.Decode.list summary))))
                                    )
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotSchedules value ->
            ( { model | schedules = Feed.decode (Json.Decode.field "response" (Json.Decode.list (Json.Decode.map3 Schedule (Json.Decode.field "id" Json.Decode.string) (text "name") (text "time_zone")))) value }, Cmd.none )

        GotRotation value ->
            let
                schedule =
                    Json.Decode.map5 Rotation
                        (Json.Decode.field "name" Json.Decode.string)
                        (text "description")
                        (text "time_zone")
                        (Json.Decode.oneOf
                            [ Json.Decode.field "schedule_layers" (Json.Decode.index 0 (Json.Decode.field "rotation_turn_length_seconds" Json.Decode.int)) |> Json.Decode.map (\seconds -> seconds // 86400)
                            , Json.Decode.succeed 0
                            ]
                        )
                        (Json.Decode.oneOf [ Json.Decode.field "users" (Json.Decode.list summary), Json.Decode.succeed [] ])
            in
            ( { model | rotation = Feed.decode (Json.Decode.oneOf [ Json.Decode.field "result" schedule, schedule ]) value }, Cmd.none )

        Pick id ->
            ( { model | focus = Picked id, rotation = Feed.Waiting }, Cmd.none )


shown : (a -> Widget.Widget Msg) -> Feed.Feed a -> Widget.Widget Msg
shown draw feed =
    case feed of
        Feed.Waiting ->
            Widget.skeleton 3

        Feed.Ready value ->
            draw value

        Feed.Refused error ->
            Widget.notification Widget.Error "PagerDuty refused" (Json.Encode.encode 0 error)

        Feed.Garbled report ->
            Widget.notification Widget.Error "PagerDuty answered something unexpected" report


view : Model -> Widget.Widget Msg
view model =
    let
        oncalls =
            Feed.withDefault [] model.oncalls

        policy one =
            Widget.card one.name
                (Widget.structuredList [ "Level", "On call", "Through", "Escalates after" ]
                    (List.indexedMap
                        (\index level ->
                            let
                                now =
                                    oncalls |> List.filter (\oncall -> oncall.policy == one.id && oncall.level == index + 1)
                            in
                            [ Widget.tag Widget.Blue ("Level " ++ String.fromInt (index + 1))
                            , Widget.column (List.map (\oncall -> Widget.line [ Widget.avatar oncall.user, Widget.text oncall.user ]) now)
                            , Widget.muted (String.join ", " level.targets)
                            , Widget.muted (String.fromInt level.minutes ++ " min")
                            ]
                        )
                        one.levels
                    )
                )
                []
    in
    Widget.panel "PagerDuty on-call"
        [ Widget.grid
            [ ( 10, Widget.column [ Widget.label "Escalation policies", shown (\policies -> Widget.column (List.map policy policies)) model.policies ] )
            , ( 6
              , Widget.column
                    [ Widget.label "Schedules"
                    , shown
                        (\schedules ->
                            Widget.structuredList [ "Schedule", "On call now", "Until" ]
                                (List.map
                                    (\one ->
                                        let
                                            now =
                                                oncalls |> List.filter (\oncall -> oncall.schedule == Just one.name) |> List.head
                                        in
                                        [ Widget.link one.name (Pick one.id)
                                        , Widget.text (now |> Maybe.map .user |> Maybe.withDefault "Nobody")
                                        , Widget.muted (now |> Maybe.andThen .until |> Maybe.map (\time -> String.replace "T" " " (String.left 16 time)) |> Maybe.withDefault "")
                                        ]
                                    )
                                    schedules
                                )
                        )
                        model.schedules
                    , Widget.card "Rotation"
                        (shown
                            (\rotation ->
                                Widget.column
                                    [ Widget.heading rotation.name
                                    , Widget.muted (rotation.about ++ " · " ++ rotation.zone ++ " · " ++ String.fromInt rotation.days ++ " days a turn")
                                    , Widget.numbered (List.map (\user -> Widget.line [ Widget.avatar user, Widget.text user ]) rotation.users)
                                    ]
                            )
                            model.rotation
                        )
                        []
                    ]
              )
            ]
        ]
