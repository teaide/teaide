module GoogleCalendarEvent exposing (main)

import Calendar
import Feed
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Guest =
    { name : String, response : String, who : Who }


{-| Whether an attendee is the person whose calendar this is.
-}
type Who
    = Me
    | Other


type alias Event =
    { id : String, summary : String, description : String, location : String, start : String, end : String, guests : List Guest, conference : String }


{-| The last answer to the invitation and how it ended.
-}
type Outcome
    = Quiet
    | Answering String
    | Refused String


type alias Model =
    { next : Feed.Feed (List Event), outcome : Outcome }


type Msg
    = GotEvents Json.Decode.Value
    | Respond String String
    | Responded (Result String Json.Decode.Value)
    | Reread (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { next = Feed.Waiting, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Calendar.listEventsFeed listing GotEvents
        }


listing : Json.Encode.Value
listing =
    Json.Encode.object [ ( "orderBy", Json.Encode.string "startTime" ) ]


events : Json.Decode.Decoder (List Event)
events =
    let
        optional name =
            Json.Decode.oneOf [ Json.Decode.field name Json.Decode.string, Json.Decode.succeed "" ]

        moment name =
            Json.Decode.field name (Json.Decode.oneOf [ Json.Decode.field "dateTime" Json.Decode.string, Json.Decode.field "date" Json.Decode.string ])
    in
    Json.Decode.field "events"
        (Json.Decode.list
            (Json.Decode.map8 Event
                (Json.Decode.field "id" Json.Decode.string)
                (optional "summary")
                (optional "description")
                (optional "location")
                (moment "start")
                (moment "end")
                (Json.Decode.oneOf
                    [ Json.Decode.field "attendees"
                        (Json.Decode.list
                            (Json.Decode.map3 Guest
                                (Json.Decode.oneOf [ Json.Decode.field "displayName" Json.Decode.string, Json.Decode.field "email" Json.Decode.string ])
                                (optional "responseStatus")
                                (Json.Decode.oneOf
                                    [ Json.Decode.field "self"
                                        (Json.Decode.map
                                            (\self ->
                                                if self then
                                                    Me

                                                else
                                                    Other
                                            )
                                            Json.Decode.bool
                                        )
                                    , Json.Decode.succeed Other
                                    ]
                                )
                            )
                        )
                    , Json.Decode.succeed []
                    ]
                )
                (optional "conferenceUrl")
            )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotEvents value ->
            ( { model | next = Feed.decode events value }, Cmd.none )

        Respond id status ->
            ( { model | outcome = Answering status }
            , Live.attempt Responded (Calendar.respondToEvent (Json.Encode.object [ ( "eventId", Json.Encode.string id ), ( "responseStatus", Json.Encode.string status ) ]))
            )

        Responded (Ok _) ->
            ( { model | outcome = Quiet }, Live.attempt Reread (Calendar.listEvents listing) )

        Responded (Err error) ->
            ( { model | outcome = Refused error }, Cmd.none )

        Reread (Ok value) ->
            ( { model | next = Feed.decode events value }, Cmd.none )

        Reread (Err _) ->
            ( model, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        waiting event =
            List.any (\guest -> guest.who == Me && guest.response == "needsAction") event.guests

        answered status =
            case status of
                "accepted" ->
                    Widget.tag Widget.Green "accepted"

                "declined" ->
                    Widget.tag Widget.Red "declined"

                "tentative" ->
                    Widget.tag Widget.Purple "maybe"

                _ ->
                    Widget.tag Widget.Gray "no answer"
    in
    Widget.panel "Calendar: next invitation"
        (case model.next of
            Feed.Waiting ->
                [ Widget.skeleton 4 ]

            Feed.Ready list ->
                case List.head (List.filter waiting list ++ list) of
                    Nothing ->
                        [ Widget.emptyState Widget.NoData "No events" "Nothing is planned" [] ]

                    Just event ->
                        [ Widget.heading event.summary
                        , Widget.keyValue
                            [ ( "When", String.left 10 event.start ++ " " ++ String.slice 11 16 event.start ++ "–" ++ String.slice 11 16 event.end )
                            , ( "Where", event.location )
                            ]
                        , Widget.text event.description
                        , if event.conference == "" then
                            Widget.none

                          else
                            Widget.externalLink "Join the call" event.conference
                        , Widget.structuredList [] (List.map (\guest -> [ Widget.avatar guest.name, Widget.text guest.name, answered guest.response ]) event.guests)
                        , case model.outcome of
                            Quiet ->
                                Widget.none

                            Answering status ->
                                Widget.loading Widget.Active ("Answering " ++ status)

                            Refused error ->
                                Widget.notification Widget.Error "Answer not sent" error
                        , Widget.toolbar
                            [ Widget.button "Yes" (Respond event.id "accepted")
                            , Widget.tonedButton Widget.Normal "Maybe" (Respond event.id "tentative")
                            , Widget.tonedButton Widget.Normal "No" (Respond event.id "declined")
                            ]
                        ]

            Feed.Refused error ->
                [ Widget.notification Widget.Error "Calendar refused" (Json.Encode.encode 0 error) ]

            Feed.Garbled report ->
                [ Widget.notification Widget.Error "Could not read Calendar's answer" report ]
        )
