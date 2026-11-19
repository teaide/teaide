module PagerdutyApp exposing (main)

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


type alias Person =
    { id : String, name : String }


type alias Note =
    { author : String, time : String, text : String }


type alias Entry =
    { kind : String, time : String, text : String, incident : String }


type alias Row =
    { id : String, number : Int, title : String, status : String, service : String, assignee : String, created : String }


{-| What the Incidents tab shows: the list, or one incident picked from it.
-}
type Place
    = Listing
    | Inside String


{-| What the person asked PagerDuty to do with the incident.
-}
type Change
    = Acknowledge
    | Resolve
    | Reassign Person
    | Escalate Int
    | Annotate String


{-| The last change and how it ended.
-}
type Outcome
    = Quiet
    | Asking Change
    | Did Change
    | Refused Change String


type alias Model =
    { place : Place
    , rows : Feed.Feed (List Row)
    , state : String
    , incident : Feed.Feed Incident
    , users : Feed.Feed (List Person)
    , notes : Feed.Feed (List Note)
    , log : Feed.Feed (List Entry)
    , outcome : Outcome
    }


type Msg
    = GotRows Json.Decode.Value
    | State String
    | Pick String
    | Back
    | GotIncident Json.Decode.Value
    | GotUsers Json.Decode.Value
    | GotNotes Json.Decode.Value
    | GotLog Json.Decode.Value
    | Run Change
    | Ran Change (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { place = Listing, rows = Feed.Waiting, state = "Open", incident = Feed.Waiting, users = Feed.Waiting, notes = Feed.Waiting, log = Feed.Waiting, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


strings : List String -> Json.Encode.Value
strings values =
    Json.Encode.list Json.Encode.string values


summary : String -> Json.Decode.Decoder String
summary key =
    Json.Decode.field key (Json.Decode.oneOf [ Json.Decode.field "summary" Json.Decode.string, Json.Decode.field "id" Json.Decode.string ])


focused : Model -> Maybe String
focused model =
    case model.place of
        Inside id ->
            Just id

        Listing ->
            Nothing


states : List ( String, List String )
states =
    [ ( "Open", [ "triggered", "acknowledged" ] ), ( "Triggered", [ "triggered" ] ), ( "Acknowledged", [ "acknowledged" ] ), ( "Resolved", [ "resolved" ] ), ( "Any status", [ "triggered", "acknowledged", "resolved" ] ) ]


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        (Pagerduty.listIncidentsFeed (Json.Encode.object [ ( "statuses", strings (states |> List.filter (\( name, _ ) -> name == model.state) |> List.concatMap Tuple.second) ), ( "limit", Json.Encode.int 50 ) ]) GotRows
            :: Pagerduty.listUsersFeed (Json.Encode.object []) GotUsers
            :: (focused model
                    |> Maybe.map
                        (\id ->
                            [ Pagerduty.getIncidentFeed (Json.Encode.object [ ( "incident_id", Json.Encode.string id ) ]) GotIncident
                            , Pagerduty.listIncidentNotesFeed (Json.Encode.object [ ( "incident_id", Json.Encode.string id ) ]) GotNotes
                            , Pagerduty.listLogEntriesFeed (Json.Encode.object [ ( "query_model", Json.Encode.object [ ( "limit", Json.Encode.int 200 ) ] ) ]) GotLog
                            ]
                        )
                    |> Maybe.withDefault []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotRows value ->
            ( { model
                | rows =
                    Feed.decode
                        (Json.Decode.field "response"
                            (Json.Decode.list
                                (Json.Decode.map7 Row
                                    (Json.Decode.field "id" Json.Decode.string)
                                    (Json.Decode.field "incident_number" Json.Decode.int)
                                    (Json.Decode.field "title" Json.Decode.string)
                                    (Json.Decode.field "status" Json.Decode.string)
                                    (summary "service")
                                    (Json.Decode.oneOf [ Json.Decode.field "assignments" (Json.Decode.index 0 (summary "assignee")), Json.Decode.succeed "Nobody" ])
                                    (Json.Decode.field "created_at" Json.Decode.string)
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        State label ->
            ( { model | state = label, rows = Feed.Waiting }, Cmd.none )

        Pick id ->
            ( { model | place = Inside id, incident = Feed.Waiting, notes = Feed.Waiting, log = Feed.Waiting, outcome = Quiet }, Cmd.none )

        Back ->
            ( { model | place = Listing, outcome = Quiet }, Cmd.none )

        GotIncident value ->
            ( { model
                | incident =
                    Feed.decode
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
                        value
              }
            , Cmd.none
            )

        GotUsers value ->
            ( { model | users = Feed.decode (Json.Decode.field "response" (Json.Decode.list (Json.Decode.map2 Person (Json.Decode.field "id" Json.Decode.string) (Json.Decode.field "name" Json.Decode.string)))) value }, Cmd.none )

        GotNotes value ->
            ( { model
                | notes =
                    Feed.decode
                        (Json.Decode.field "response"
                            (Json.Decode.list (Json.Decode.map3 Note (summary "user") (Json.Decode.field "created_at" Json.Decode.string) (Json.Decode.field "content" Json.Decode.string)))
                        )
                        value
              }
            , Cmd.none
            )

        GotLog value ->
            ( { model
                | log =
                    Feed.decode
                        (Json.Decode.field "response"
                            (Json.Decode.list
                                (Json.Decode.map4 Entry
                                    (Json.Decode.field "type" Json.Decode.string)
                                    (Json.Decode.field "created_at" Json.Decode.string)
                                    (Json.Decode.oneOf [ Json.Decode.field "summary" Json.Decode.string, Json.Decode.succeed "" ])
                                    (Json.Decode.oneOf [ Json.Decode.at [ "incident", "id" ] Json.Decode.string, Json.Decode.succeed "" ])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Run change ->
            case focused model of
                Just id ->
                    let
                        manage fields =
                            Pagerduty.manageIncidents (Json.Encode.object [ ( "manage_request", Json.Encode.object (( "incident_ids", strings [ id ] ) :: fields) ) ])
                    in
                    ( { model | outcome = Asking change }
                    , Live.attempt (Ran change)
                        (case change of
                            Acknowledge ->
                                manage [ ( "status", Json.Encode.string "acknowledged" ) ]

                            Resolve ->
                                manage [ ( "status", Json.Encode.string "resolved" ) ]

                            Reassign person ->
                                manage [ ( "assignement", Json.Encode.object [ ( "id", Json.Encode.string person.id ) ] ) ]

                            Escalate level ->
                                manage [ ( "escalation_level", Json.Encode.int level ) ]

                            Annotate text ->
                                Pagerduty.addNoteToIncident (Json.Encode.object [ ( "incident_id", Json.Encode.string id ), ( "note", Json.Encode.string text ) ])
                        )
                    )

                Nothing ->
                    ( model, Cmd.none )

        Ran change (Ok _) ->
            ( { model | outcome = Did change }, Cmd.none )

        Ran change (Err why) ->
            ( { model | outcome = Refused change why }, Cmd.none )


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


when : String -> String
when iso =
    String.replace "T" " " (String.left 16 iso)


view : Model -> Widget.Widget Msg
view model =
    let
        page incident =
            let
                described change =
                    case change of
                        Acknowledge ->
                            "Acknowledge " ++ incident.id

                        Resolve ->
                            "Resolve " ++ incident.id

                        Reassign person ->
                            "Reassign " ++ incident.id ++ " to " ++ person.name

                        Escalate level ->
                            "Escalate " ++ incident.id ++ " to level " ++ String.fromInt level

                        Annotate _ ->
                            "Add a note to " ++ incident.id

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

                people =
                    Feed.withDefault [] model.users

                actions =
                    case incident.status of
                        Triggered ->
                            [ Widget.button "Acknowledge" (Run Acknowledge), Widget.tonedButton Widget.Danger "Resolve" (Run Resolve) ]

                        Acknowledged ->
                            [ Widget.tonedButton Widget.Danger "Resolve" (Run Resolve) ]

                        Resolved ->
                            []

                routing =
                    case incident.status of
                        Resolved ->
                            []

                        _ ->
                            [ Widget.dropdown "Reassign to"
                                (List.map .name people)
                                (incident.assignee |> Maybe.withDefault "")
                                (\name -> people |> List.filter (\one -> one.name == name) |> List.head |> Maybe.map (\one -> Run (Reassign one)) |> Maybe.withDefault (Run Acknowledge))
                            , Widget.menuButton "Escalate" [ ( "To level 2", Run (Escalate 2) ), ( "To level 3", Run (Escalate 3) ) ]
                            ]

                statusTag =
                    case incident.status of
                        Triggered ->
                            Widget.tag Widget.Red "Triggered"

                        Acknowledged ->
                            Widget.tag Widget.Purple "Acknowledged"

                        Resolved ->
                            Widget.tag Widget.Green "Resolved"

                step kind =
                    case kind of
                        "resolve_log_entry" ->
                            Widget.Complete

                        "trigger_log_entry" ->
                            Widget.Invalid

                        "acknowledge_log_entry" ->
                            Widget.Current

                        _ ->
                            Widget.Incomplete
            in
            Widget.column
                [ Widget.column banner
                , Widget.heading incident.title
                , Widget.line ([ statusTag ] ++ (incident.priority |> Maybe.map (\name -> [ Widget.tag Widget.Magenta name ]) |> Maybe.withDefault []) ++ [ Widget.muted (incident.id ++ " · " ++ incident.service ++ " · opened " ++ when incident.created) ])
                , Widget.toolbar (actions ++ routing)
                , Widget.grid
                    [ ( 10
                      , Widget.card "Timeline"
                            (shown
                                (\entries ->
                                    Widget.timeline
                                        (entries
                                            |> List.filter (\entry -> entry.incident == incident.id)
                                            |> List.map (\entry -> { label = when entry.time ++ " · " ++ String.replace "_log_entry" "" entry.kind, note = entry.text, step = step entry.kind })
                                        )
                                )
                                model.log
                            )
                            []
                      )
                    , ( 6
                      , Widget.column
                            [ Widget.card "Details"
                                (Widget.keyValue
                                    [ ( "Service", incident.service )
                                    , ( "Assigned to", incident.assignee |> Maybe.withDefault "Nobody" )
                                    , ( "Priority", incident.priority |> Maybe.withDefault "None" )
                                    , ( "Opened", when incident.created )
                                    ]
                                )
                                []
                            , Widget.card "Notes"
                                (Widget.column
                                    [ shown (\notes -> Widget.feed (List.map (\note -> { title = note.author, text = note.text, meta = when note.time }) notes)) model.notes
                                    , Widget.textArea "Add a note" (\text -> Run (Annotate text))
                                    , Widget.muted "⌘ Enter adds the note"
                                    ]
                                )
                                []
                            ]
                      )
                    ]
                ]
    in
    Widget.screen "PagerDuty"
        (Widget.page
            { title = "PagerDuty"
            , subtitle = "Incidents, who is on call, and the services they page for"
            , actions = []
            , body =
                Widget.tabs
                    [ ( "Incidents"
                      , case model.place of
                            Listing ->
                                Widget.column
                                    [ Widget.toolbar [ Widget.dropdown "Status" (List.map Tuple.first states) model.state State ]
                                    , shown
                                        (\rows ->
                                            if List.isEmpty rows then
                                                Widget.emptyState Widget.NoData "No incidents" "Nothing has this status." []

                                            else
                                                Widget.table [ "Incident", "Title", "Status", "Service", "Assigned to", "Created" ]
                                                    (List.map
                                                        (\row ->
                                                            [ Widget.link ("#" ++ String.fromInt row.number) (Pick row.id)
                                                            , Widget.text row.title
                                                            , case row.status of
                                                                "triggered" ->
                                                                    Widget.tag Widget.Red "Triggered"

                                                                "acknowledged" ->
                                                                    Widget.tag Widget.Purple "Acknowledged"

                                                                "resolved" ->
                                                                    Widget.tag Widget.Green "Resolved"

                                                                other ->
                                                                    Widget.tag Widget.Gray other
                                                            , Widget.text row.service
                                                            , Widget.muted row.assignee
                                                            , Widget.muted (when row.created)
                                                            ]
                                                        )
                                                        rows
                                                    )
                                        )
                                        model.rows
                                    ]

                            Inside id ->
                                Widget.column [ Widget.breadcrumb [ ( "Incidents", Back ), ( id, Pick id ) ], shown page model.incident ]
                      )
                    , ( "On-call", Widget.embed "PagerdutyOncall" )
                    , ( "Services", Widget.embed "PagerdutyServices" )
                    ]
            }
        )
