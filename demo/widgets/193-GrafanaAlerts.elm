module GrafanaAlerts exposing (main)

import Feed
import Grafana
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Rule =
    { uid : String, title : String, state : String, group : String, wait : String, evaluated : String, labels : List ( String, String ), summary : String }


{-| An active silence and the alert rule it mutes.
-}
type alias Silence =
    { id : String, rule : String, comment : String }


{-| What the person asked Grafana to do with a rule's notifications.
-}
type Change
    = Mute Rule
    | Unmute Rule String


{-| The last change and how it ended.
-}
type Outcome
    = Quiet
    | Asking Change
    | Did Change
    | Refused Change String


type alias Model =
    { rules : Feed.Feed (List Rule)
    , silences : Feed.Feed (List Silence)
    , state : String
    , outcome : Outcome
    }


type Msg
    = GotRules Json.Decode.Value
    | GotSilences Json.Decode.Value
    | State String
    | Run Change
    | Ran Change (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { rules = Feed.Waiting, silences = Feed.Waiting, state = "All states", outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \_ ->
                Sub.batch
                    [ Grafana.alertingRulesReadFeed (Json.Encode.object [ ( "operation", Json.Encode.string "list" ) ]) GotRules
                    , Grafana.alertingSilencesReadFeed (Json.Encode.object [ ( "operation", Json.Encode.string "list" ) ]) GotSilences
                    ]
        }


text : String -> Json.Decode.Decoder String
text key =
    Json.Decode.oneOf [ Json.Decode.field key Json.Decode.string, Json.Decode.succeed "" ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotRules value ->
            ( { model
                | rules =
                    Feed.decode
                        (Json.Decode.field "rules"
                            (Json.Decode.list
                                (Json.Decode.map8 Rule
                                    (text "uid")
                                    (Json.Decode.field "title" Json.Decode.string)
                                    (text "state")
                                    (text "rule_group")
                                    (text "for")
                                    (text "last_evaluation")
                                    (Json.Decode.map2 (\severity service -> List.filterMap identity [ Maybe.map (Tuple.pair "severity") severity, Maybe.map (Tuple.pair "service") service ])
                                        (Json.Decode.maybe (Json.Decode.at [ "labels", "severity" ] Json.Decode.string))
                                        (Json.Decode.maybe (Json.Decode.at [ "labels", "service" ] Json.Decode.string))
                                    )
                                    (Json.Decode.oneOf [ Json.Decode.at [ "annotations", "summary" ] Json.Decode.string, Json.Decode.succeed "" ])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotSilences value ->
            ( { model
                | silences =
                    Feed.decode
                        (Json.Decode.map (List.filterMap identity)
                            (Json.Decode.list
                                (Json.Decode.map4
                                    (\id state comment matchers ->
                                        matchers
                                            |> List.filter (\( name, _ ) -> state == "active" && name == "__alert_rule_uid__")
                                            |> List.head
                                            |> Maybe.map (\( _, uid ) -> { id = id, rule = uid, comment = comment })
                                    )
                                    (Json.Decode.field "id" Json.Decode.string)
                                    (Json.Decode.at [ "status", "state" ] Json.Decode.string)
                                    (text "comment")
                                    (Json.Decode.field "matchers" (Json.Decode.list (Json.Decode.map2 Tuple.pair (Json.Decode.field "name" Json.Decode.string) (Json.Decode.field "value" Json.Decode.string))))
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        State label ->
            ( { model | state = label }, Cmd.none )

        Run change ->
            ( { model | outcome = Asking change }
            , Live.attempt (Ran change)
                (Grafana.alertingSilencesWrite
                    (Json.Encode.object
                        (case change of
                            Mute rule ->
                                [ ( "operation", Json.Encode.string "create" )
                                , ( "matchers", Json.Encode.list Json.Encode.object [ [ ( "name", Json.Encode.string "__alert_rule_uid__" ), ( "value", Json.Encode.string rule.uid ) ] ] )
                                , ( "starts_at", Json.Encode.string rule.evaluated )
                                , ( "ends_at"
                                  , Json.Encode.string
                                        ((String.left 4 rule.evaluated |> String.toInt |> Maybe.map (\year -> String.fromInt (year + 1)) |> Maybe.withDefault "9999")
                                            ++ String.dropLeft 4 rule.evaluated
                                        )
                                  )
                                , ( "comment", Json.Encode.string ("Silenced from TeaIDE: " ++ rule.title) )
                                , ( "created_by", Json.Encode.string "teaide" )
                                ]

                            Unmute _ id ->
                                [ ( "operation", Json.Encode.string "delete" ), ( "silence_id", Json.Encode.string id ) ]
                        )
                    )
                )
            )

        Ran change (Ok _) ->
            ( { model | outcome = Did change }, Cmd.none )

        Ran change (Err why) ->
            ( { model | outcome = Refused change why }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        described change =
            case change of
                Mute rule ->
                    "Silence " ++ rule.title

                Unmute rule _ ->
                    "Unsilence " ++ rule.title

        banner =
            case model.outcome of
                Quiet ->
                    []

                Asking change ->
                    [ Widget.loading Widget.Active (described change) ]

                Did change ->
                    [ Widget.notification Widget.Success "Grafana" (described change ++ ": done") ]

                Refused change why ->
                    [ Widget.notification Widget.Error (described change ++ " was refused") why ]

        silences =
            Feed.withDefault [] model.silences

        count state rules =
            toFloat (List.length (List.filter (\rule -> rule.state == state) rules))

        row rule =
            let
                silence =
                    silences |> List.filter (\one -> one.rule == rule.uid) |> List.head
            in
            [ Widget.line
                ((case rule.state of
                    "firing" ->
                        Widget.tag Widget.Red "Firing"

                    "pending" ->
                        Widget.tag Widget.Purple "Pending"

                    "normal" ->
                        Widget.tag Widget.Green "Normal"

                    other ->
                        Widget.tag Widget.Gray other
                 )
                    :: (silence |> Maybe.map (\_ -> [ Widget.tag Widget.CoolGray "Silenced" ]) |> Maybe.withDefault [])
                )
            , Widget.column [ Widget.text rule.title, Widget.muted rule.summary ]
            , Widget.muted rule.group
            , Widget.line (List.map (\( key, value ) -> Widget.tag Widget.Blue (key ++ "=" ++ value)) rule.labels)
            , Widget.muted rule.wait
            , silence
                |> Maybe.map (\one -> Widget.button "Unsilence" (Run (Unmute rule one.id)))
                |> Maybe.withDefault (Widget.button "Silence" (Run (Mute rule)))
            ]
    in
    Widget.panel "Grafana alert rules"
        [ Widget.column banner
        , case model.rules of
            Feed.Waiting ->
                Widget.skeleton 4

            Feed.Ready rules ->
                Widget.column
                    [ Widget.dashboard
                        [ Widget.tonedMetric Widget.Danger "Firing" (count "firing" rules) ""
                        , Widget.tonedMetric Widget.Attention "Pending" (count "pending" rules) ""
                        , Widget.tonedMetric Widget.Good "Normal" (count "normal" rules) ""
                        , Widget.metric "Silenced" (toFloat (List.length silences))
                        ]
                    , Widget.dropdown "State" [ "All states", "firing", "pending", "normal" ] model.state State
                    , Widget.table [ "State", "Rule", "Group", "Labels", "For", "" ]
                        (List.map row (List.filter (\rule -> model.state == "All states" || rule.state == model.state) rules))
                    ]

            Feed.Refused error ->
                Widget.notification Widget.Error "Grafana refused" (Json.Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "Grafana answered something unexpected" report
        ]
