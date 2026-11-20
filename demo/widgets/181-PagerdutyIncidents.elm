module PagerdutyIncidents exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Live
import Pagerduty
import Widget


{-| Where a PagerDuty incident stands.
-}
type Status
    = Triggered
    | Acknowledged
    | Resolved


type alias Incident =
    { id : String, number : Int, title : String, status : Status, created : String, service : String, assignee : Maybe String, priority : Maybe String }


{-| What the person asked PagerDuty to do with one incident of the list.
-}
type Change
    = Acknowledge String
    | Resolve String


{-| The last change and how it ended.
-}
type Outcome
    = Quiet
    | Asking Change
    | Did Change
    | Refused Change String


type alias Model =
    { incidents : Feed.Feed (List Incident)
    , urgent : Feed.Feed (List String)
    , state : String
    , urgency : String
    , outcome : Outcome
    }


type Msg
    = GotIncidents Json.Decode.Value
    | GotUrgent Json.Decode.Value
    | State String
    | Urgency String
    | Run Change
    | Ran Change (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { incidents = Feed.Waiting, urgent = Feed.Waiting, state = "Open", urgency = "Any urgency", outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


strings : List String -> Json.Encode.Value
strings values =
    Json.Encode.list Json.Encode.string values


states : List ( String, List String )
states =
    [ ( "Open", [ "triggered", "acknowledged" ] ), ( "Triggered", [ "triggered" ] ), ( "Acknowledged", [ "acknowledged" ] ), ( "Resolved", [ "resolved" ] ), ( "Any status", [ "triggered", "acknowledged", "resolved" ] ) ]


urgencies : List ( String, List String )
urgencies =
    [ ( "Any urgency", [ "high", "low" ] ), ( "High", [ "high" ] ), ( "Low", [ "low" ] ) ]


chosen : List ( String, List String ) -> String -> List String
chosen options label =
    options |> List.filter (\( name, _ ) -> name == label) |> List.head |> Maybe.map Tuple.second |> Maybe.withDefault []


summary : String -> Json.Decode.Decoder String
summary key =
    Json.Decode.field key (Json.Decode.oneOf [ Json.Decode.field "summary" Json.Decode.string, Json.Decode.field "id" Json.Decode.string ])


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        [ Pagerduty.listIncidentsFeed
            (Json.Encode.object [ ( "statuses", strings (chosen states model.state) ), ( "urgencies", strings (chosen urgencies model.urgency) ), ( "limit", Json.Encode.int 50 ) ])
            GotIncidents
        , Pagerduty.listIncidentsFeed (Json.Encode.object [ ( "urgencies", strings [ "high" ] ), ( "limit", Json.Encode.int 100 ) ]) GotUrgent
        ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotIncidents value ->
            ( { model
                | incidents =
                    Feed.decode
                        (Json.Decode.field "response"
                            (Json.Decode.list
                                (Json.Decode.map8 Incident
                                    (Json.Decode.field "id" Json.Decode.string)
                                    (Json.Decode.field "incident_number" Json.Decode.int)
                                    (Json.Decode.field "title" Json.Decode.string)
                                    (Json.Decode.field "status"
                                        (Json.Decode.string
                                            |> Json.Decode.andThen
                                                (\name ->
                                                    case name of
                                                        "triggered" ->
                                                            Json.Decode.succeed Triggered

                                                        "acknowledged" ->
                                                            Json.Decode.succeed Acknowledged

                                                        "resolved" ->
                                                            Json.Decode.succeed Resolved

                                                        other ->
                                                            Json.Decode.fail other
                                                )
                                        )
                                    )
                                    (Json.Decode.field "created_at" Json.Decode.string)
                                    (summary "service")
                                    (Json.Decode.oneOf [ Json.Decode.field "assignments" (Json.Decode.index 0 (Json.Decode.map Just (summary "assignee"))), Json.Decode.succeed Nothing ])
                                    (Json.Decode.oneOf [ Json.Decode.map Just (summary "priority"), Json.Decode.succeed Nothing ])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotUrgent value ->
            ( { model | urgent = Feed.decode (Json.Decode.field "response" (Json.Decode.list (Json.Decode.field "id" Json.Decode.string))) value }, Cmd.none )

        State label ->
            ( { model | state = label, incidents = Feed.Waiting }, Cmd.none )

        Urgency label ->
            ( { model | urgency = label, incidents = Feed.Waiting }, Cmd.none )

        Run change ->
            let
                ( id, status ) =
                    case change of
                        Acknowledge one ->
                            ( one, "acknowledged" )

                        Resolve one ->
                            ( one, "resolved" )
            in
            ( { model | outcome = Asking change }
            , Live.attempt (Ran change)
                (Pagerduty.manageIncidents (Json.Encode.object [ ( "manage_request", Json.Encode.object [ ( "incident_ids", strings [ id ] ), ( "status", Json.Encode.string status ) ] ) ]))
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
                Acknowledge id ->
                    "Acknowledge " ++ id

                Resolve id ->
                    "Resolve " ++ id

        banner =
            case model.outcome of
                Quiet ->
                    []

                Asking change ->
                    [ Widget.loading Widget.Active (described change) ]

                Did change ->
                    [ Widget.notification Widget.Success "PagerDuty" (described change ++ ": done") ]

                Refused change why ->
                    [ Widget.notification Widget.Error (described change ++ " was refused") why ]

        urgent =
            Feed.withDefault [] model.urgent

        row one =
            let
                ( tag, actions ) =
                    case one.status of
                        Triggered ->
                            ( Widget.tag Widget.Red "Triggered", [ Widget.button "Acknowledge" (Run (Acknowledge one.id)), Widget.tonedButton Widget.Danger "Resolve" (Run (Resolve one.id)) ] )

                        Acknowledged ->
                            ( Widget.tag Widget.Purple "Acknowledged", [ Widget.tonedButton Widget.Danger "Resolve" (Run (Resolve one.id)) ] )

                        Resolved ->
                            ( Widget.tag Widget.Green "Resolved", [] )
            in
            [ tag
            , Widget.tag
                (if List.member one.id urgent then
                    Widget.Magenta

                 else
                    Widget.Gray
                )
                (if List.member one.id urgent then
                    "High"

                 else
                    "Low"
                )
            , Widget.column [ Widget.text one.title, Widget.muted ("#" ++ String.fromInt one.number ++ " · " ++ one.id) ]
            , Widget.text one.service
            , Widget.muted (one.assignee |> Maybe.withDefault "Nobody")
            , Widget.muted (String.replace "T" " " (String.left 16 one.created))
            , Widget.line actions
            ]
    in
    Widget.panel "PagerDuty incidents"
        [ Widget.column banner
        , Widget.toolbar
            [ Widget.dropdown "Status" (List.map Tuple.first states) model.state State
            , Widget.dropdown "Urgency" (List.map Tuple.first urgencies) model.urgency Urgency
            ]
        , case model.incidents of
            Feed.Waiting ->
                Widget.skeleton 4

            Feed.Ready [] ->
                Widget.emptyState Widget.NoData "No incidents" "Nothing matches this status and urgency." []

            Feed.Ready incidents ->
                Widget.table [ "Status", "Urgency", "Incident", "Service", "Assigned to", "Created", "" ] (List.map row incidents)

            Feed.Refused error ->
                Widget.notification Widget.Error "PagerDuty refused" (Json.Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "PagerDuty answered something unexpected" report
        ]
