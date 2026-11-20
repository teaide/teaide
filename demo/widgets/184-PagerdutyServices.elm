module PagerdutyServices exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Live
import Pagerduty
import Widget


type alias Service =
    { id : String, name : String, about : String, status : String, policy : String, team : String }


type alias Open =
    { title : String, service : String, status : String }


type alias Model =
    { services : Feed.Feed (List Service)
    , policies : Feed.Feed (List ( String, String ))
    , incidents : Feed.Feed (List Open)
    , query : String
    }


type Msg
    = GotServices Json.Decode.Value
    | GotPolicies Json.Decode.Value
    | GotIncidents Json.Decode.Value
    | Search String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { services = Feed.Waiting, policies = Feed.Waiting, incidents = Feed.Waiting, query = "" }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    [ Pagerduty.listServicesFeed (Json.Encode.object [ ( "query", Json.Encode.string model.query ) ]) GotServices
                    , Pagerduty.listEscalationPoliciesFeed (Json.Encode.object []) GotPolicies
                    , Pagerduty.listIncidentsFeed (Json.Encode.object [ ( "statuses", Json.Encode.list Json.Encode.string [ "triggered", "acknowledged" ] ) ]) GotIncidents
                    ]
        }


text : String -> Json.Decode.Decoder String
text key =
    Json.Decode.oneOf [ Json.Decode.field key (Json.Decode.map (Maybe.withDefault "") (Json.Decode.nullable Json.Decode.string)), Json.Decode.succeed "" ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotServices value ->
            ( { model
                | services =
                    Feed.decode
                        (Json.Decode.field "response"
                            (Json.Decode.list
                                (Json.Decode.map6 Service
                                    (Json.Decode.field "id" Json.Decode.string)
                                    (text "name")
                                    (text "description")
                                    (text "status")
                                    (Json.Decode.at [ "escalation_policy", "id" ] Json.Decode.string)
                                    (Json.Decode.oneOf [ Json.Decode.field "teams" (Json.Decode.index 0 (text "summary")), Json.Decode.succeed "" ])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotPolicies value ->
            ( { model | policies = Feed.decode (Json.Decode.field "response" (Json.Decode.list (Json.Decode.map2 Tuple.pair (Json.Decode.field "id" Json.Decode.string) (Json.Decode.field "name" Json.Decode.string)))) value }, Cmd.none )

        GotIncidents value ->
            ( { model
                | incidents =
                    Feed.decode
                        (Json.Decode.field "response"
                            (Json.Decode.list (Json.Decode.map3 Open (Json.Decode.field "title" Json.Decode.string) (Json.Decode.at [ "service", "id" ] Json.Decode.string) (Json.Decode.field "status" Json.Decode.string)))
                        )
                        value
              }
            , Cmd.none
            )

        Search query ->
            ( { model | query = query, services = Feed.Waiting }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        open =
            Feed.withDefault [] model.incidents

        policies =
            Feed.withDefault [] model.policies

        row one =
            let
                mine =
                    List.filter (\incident -> incident.service == one.id) open
            in
            [ Widget.column [ Widget.text one.name, Widget.muted one.about ]
            , case one.status of
                "critical" ->
                    Widget.tag Widget.Red "Critical"

                "warning" ->
                    Widget.tag Widget.Purple "Warning"

                "active" ->
                    Widget.tag Widget.Green "Active"

                other ->
                    Widget.tag Widget.Gray other
            , Widget.column
                (if List.isEmpty mine then
                    [ Widget.muted "No open incidents" ]

                 else
                    List.map (\incident -> Widget.text incident.title) mine
                )
            , Widget.column
                [ Widget.muted (policies |> List.filter (\( id, _ ) -> id == one.policy) |> List.head |> Maybe.map Tuple.second |> Maybe.withDefault one.policy)
                , Widget.muted one.team
                ]
            ]
    in
    Widget.panel "PagerDuty services"
        [ Widget.search "Search services" Search
        , case model.services of
            Feed.Waiting ->
                Widget.skeleton 4

            Feed.Ready [] ->
                Widget.emptyState Widget.NotFound "No services" "No service matches the search." []

            Feed.Ready services ->
                Widget.table [ "Service", "Status", "Open incidents", "Escalation and team" ] (List.map row services)

            Feed.Refused error ->
                Widget.notification Widget.Error "PagerDuty refused" (Json.Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "PagerDuty answered something unexpected" report
        ]
