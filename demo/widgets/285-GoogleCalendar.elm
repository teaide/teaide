module GoogleCalendar exposing (main)

import Calendar
import Feed
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Named =
    { id : String, summary : String }


type alias Guest =
    { name : String, email : String, response : String, who : Who }


{-| Whether an attendee is the person whose calendar this is.
-}
type Who
    = Me
    | Other


type alias Event =
    { id : String
    , summary : String
    , description : String
    , location : String
    , start : String
    , end : String
    , organizer : String
    , guests : List Guest
    , conference : String
    }


{-| How much of the agenda shows: one day (the first with events until one is picked) or every day listed.
-}
type Span
    = FirstDay
    | Day String
    | Week


{-| Which calendar is listed.
-}
type Shown
    = Primary
    | Of String


{-| What the side pane holds.
-}
type Pane
    = Idle
    | Viewing String
    | Creating { title : String, day : String, from : String, to : String, guests : String, place : String }
    | Deleting Event


{-| The last change and how it ended.
-}
type Outcome
    = Quiet
    | Working String
    | Done String
    | Refused String String


type alias Model =
    { calendars : Feed.Feed (List Named), shown : Shown, events : Feed.Feed (List Event), span : Span, pane : Pane, outcome : Outcome }


type Msg
    = GotCalendars Json.Decode.Value
    | GotEvents Json.Decode.Value
    | PickCalendar String
    | Spanned String
    | PickDay String
    | Open String
    | Respond String String
    | New
    | Typed Field String
    | Create
    | AskDelete Event
    | Delete String
    | Close
    | Ran String (Result String Json.Decode.Value)
    | Reread (Result String Json.Decode.Value)


{-| A field of the new event form.
-}
type Field
    = Title
    | OnDay
    | From
    | To
    | Guests
    | Place


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { calendars = Feed.Waiting, shown = Primary, events = Feed.Waiting, span = FirstDay, pane = Idle, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    [ Calendar.listCalendarsFeed (Json.Encode.object []) GotCalendars
                    , Calendar.listEventsFeed (listing model) GotEvents
                    ]
        }


listing : Model -> Json.Encode.Value
listing model =
    Json.Encode.object
        (( "orderBy", Json.Encode.string "startTime" )
            :: (case model.shown of
                    Primary ->
                        []

                    Of id ->
                        [ ( "calendarId", Json.Encode.string id ) ]
               )
        )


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
                    [ Json.Decode.at [ "organizer", "displayName" ] Json.Decode.string, Json.Decode.at [ "organizer", "email" ] Json.Decode.string, Json.Decode.succeed "" ]
                )
                (Json.Decode.oneOf
                    [ Json.Decode.field "attendees"
                        (Json.Decode.list
                            (Json.Decode.map4 Guest
                                (Json.Decode.oneOf [ Json.Decode.field "displayName" Json.Decode.string, Json.Decode.field "email" Json.Decode.string ])
                                (Json.Decode.field "email" Json.Decode.string)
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
                |> Json.Decode.andThen (\event -> Json.Decode.map event (optional "conferenceUrl"))
            )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        ran what task =
            ( { model | outcome = Working what }, Live.attempt (Ran what) task )

        days =
            case model.events of
                Feed.Ready list ->
                    List.map (\event -> String.left 10 event.start) list

                _ ->
                    []
    in
    case msg of
        GotCalendars value ->
            ( { model
                | calendars =
                    Feed.decode
                        (Json.Decode.field "calendars"
                            (Json.Decode.list (Json.Decode.map2 Named (Json.Decode.field "id" Json.Decode.string) (Json.Decode.field "summary" Json.Decode.string)))
                        )
                        value
              }
            , Cmd.none
            )

        GotEvents value ->
            ( { model | events = Feed.decode events value }, Cmd.none )

        PickCalendar summary ->
            ( { model
                | shown =
                    case model.calendars of
                        Feed.Ready list ->
                            Maybe.withDefault Primary (Maybe.map (\one -> Of one.id) (List.head (List.filter (\one -> one.summary == summary) list)))

                        _ ->
                            Primary
                , events = Feed.Waiting
                , span = FirstDay
              }
            , Cmd.none
            )

        Spanned "Week" ->
            ( { model | span = Week }, Cmd.none )

        Spanned _ ->
            ( { model | span = FirstDay }, Cmd.none )

        PickDay day ->
            ( { model | span = Day day }, Cmd.none )

        Open id ->
            ( { model | pane = Viewing id }, Cmd.none )

        Respond id status ->
            ran ("Answer " ++ status) (Calendar.respondToEvent (Json.Encode.object [ ( "eventId", Json.Encode.string id ), ( "responseStatus", Json.Encode.string status ) ]))

        New ->
            ( { model | pane = Creating { title = "", day = Maybe.withDefault "" (List.head days), from = "12:00", to = "12:30", guests = "", place = "" } }, Cmd.none )

        Typed field value ->
            case model.pane of
                Creating draft ->
                    ( { model
                        | pane =
                            Creating
                                (case field of
                                    Title ->
                                        { draft | title = value }

                                    OnDay ->
                                        { draft | day = value }

                                    From ->
                                        { draft | from = value }

                                    To ->
                                        { draft | to = value }

                                    Guests ->
                                        { draft | guests = value }

                                    Place ->
                                        { draft | place = value }
                                )
                      }
                    , Cmd.none
                    )

                _ ->
                    ( model, Cmd.none )

        Create ->
            case model.pane of
                Creating draft ->
                    if String.trim draft.title == "" then
                        ( model, Cmd.none )

                    else
                        ran ("Create " ++ draft.title)
                            (Calendar.createEvent
                                (Json.Encode.object
                                    ([ ( "summary", Json.Encode.string (String.trim draft.title) )
                                     , ( "startTime", Json.Encode.string (String.trim draft.day ++ "T" ++ String.trim draft.from ++ ":00") )
                                     , ( "endTime", Json.Encode.string (String.trim draft.day ++ "T" ++ String.trim draft.to ++ ":00") )
                                     , ( "location", Json.Encode.string draft.place )
                                     , ( "attendees"
                                       , Json.Encode.list (\email -> Json.Encode.object [ ( "email", Json.Encode.string email ) ])
                                            (List.filter (\one -> one /= "") (List.map String.trim (String.split "," draft.guests)))
                                       )
                                     ]
                                        ++ (case model.shown of
                                                Primary ->
                                                    []

                                                Of id ->
                                                    [ ( "calendarId", Json.Encode.string id ) ]
                                           )
                                    )
                                )
                            )

                _ ->
                    ( model, Cmd.none )

        AskDelete event ->
            ( { model | pane = Deleting event }, Cmd.none )

        Delete id ->
            ran "Delete the event" (Calendar.deleteEvent (Json.Encode.object [ ( "eventId", Json.Encode.string id ) ]))

        Close ->
            ( { model | pane = Idle }, Cmd.none )

        Ran what (Ok value) ->
            ( { model
                | outcome = Done what
                , pane =
                    case model.pane of
                        Viewing id ->
                            Viewing id

                        Creating draft ->
                            Result.withDefault Idle (Result.map Viewing (Json.Decode.decodeValue (Json.Decode.field "id" Json.Decode.string) value))

                        _ ->
                            Idle
                , span =
                    case model.pane of
                        Creating draft ->
                            Day (String.trim draft.day)

                        _ ->
                            model.span
              }
            , Live.attempt Reread (Calendar.listEvents (listing model))
            )

        Ran what (Err error) ->
            ( { model
                | outcome = Refused what error
                , pane =
                    case model.pane of
                        Deleting event ->
                            Viewing event.id

                        other ->
                            other
              }
            , Cmd.none
            )

        Reread (Ok value) ->
            ( { model | events = Feed.decode events value }, Cmd.none )

        Reread (Err _) ->
            ( model, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        shown draw feed =
            case feed of
                Feed.Waiting ->
                    Widget.skeleton 4

                Feed.Ready data ->
                    draw data

                Feed.Refused error ->
                    Widget.notification Widget.Error "Calendar refused" (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error "Could not read Calendar's answer" report

        clock at =
            String.slice 11 16 at

        day event =
            String.left 10 event.start

        unique list =
            List.foldl
                (\one seen ->
                    if List.member one seen then
                        seen

                    else
                        seen ++ [ one ]
                )
                []
                list

        mine event =
            List.head (List.filter (\guest -> guest.who == Me) event.guests)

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

        row event =
            [ Widget.text (clock event.start ++ "–" ++ clock event.end)
            , Widget.column [ Widget.link event.summary (Open event.id), Widget.muted event.location ]
            , Maybe.withDefault Widget.none (Maybe.map (\guest -> answered guest.response) (mine event))
            ]

        agenda list =
            let
                days =
                    unique (List.map day list)

                chosen =
                    case model.span of
                        Day picked ->
                            Just picked

                        FirstDay ->
                            List.head days

                        Week ->
                            Nothing

                on one =
                    Widget.column [ Widget.label one, Widget.structuredList [] (List.map row (List.filter (\event -> day event == one) list)) ]
            in
            case ( list, chosen ) of
                ( [], _ ) ->
                    Widget.emptyState Widget.NoData "No events" "Nothing is planned on this calendar" []

                ( _, Just one ) ->
                    Widget.column [ Widget.select "Day" days one PickDay, on one ]

                ( _, Nothing ) ->
                    Widget.column (List.map on days)

        outcome =
            case model.outcome of
                Quiet ->
                    []

                Working what ->
                    [ Widget.loading Widget.Active what ]

                Done what ->
                    [ Widget.notification Widget.Success "Calendar" (what ++ ": done") ]

                Refused what error ->
                    [ Widget.notification Widget.Error (what ++ ": not done") error ]

        page event =
            Widget.card event.summary
                (Widget.column
                    [ Widget.keyValue
                        ([ ( "When", day event ++ " " ++ clock event.start ++ "–" ++ clock event.end ), ( "Organizer", event.organizer ) ]
                            ++ (if event.location == "" then
                                    []

                                else
                                    [ ( "Where", event.location ) ]
                               )
                        )
                    , Widget.text event.description
                    , if event.conference == "" then
                        Widget.none

                      else
                        Widget.externalLink "Join the call" event.conference
                    , Widget.label (String.fromInt (List.length event.guests) ++ " guests")
                    , Widget.structuredList [] (List.map (\guest -> [ Widget.avatar guest.name, Widget.text guest.name, answered guest.response ]) event.guests)
                    ]
                )
                (Maybe.withDefault []
                    (Maybe.map
                        (\_ ->
                            [ Widget.tonedButton Widget.Normal "Yes" (Respond event.id "accepted")
                            , Widget.tonedButton Widget.Normal "Maybe" (Respond event.id "tentative")
                            , Widget.tonedButton Widget.Normal "No" (Respond event.id "declined")
                            ]
                        )
                        (mine event)
                    )
                    ++ [ Widget.tonedButton Widget.Danger "Delete" (AskDelete event) ]
                )

        pane =
            case ( model.pane, model.events ) of
                ( Creating draft, _ ) ->
                    Widget.card "New event"
                        (Widget.form
                            [ Widget.textInput "Title" "What it is about" (Typed Title)
                            , Widget.textInput ("Date (" ++ draft.day ++ ")") "yyyy-mm-dd" (Typed OnDay)
                            , Widget.textInput ("From (" ++ draft.from ++ ")") "hh:mm" (Typed From)
                            , Widget.textInput ("To (" ++ draft.to ++ ")") "hh:mm" (Typed To)
                            , Widget.textInput "Guests" "emails, comma separated" (Typed Guests)
                            , Widget.textInput "Where" "Room or link" (Typed Place)
                            ]
                            "Create event"
                            Create
                        )
                        [ Widget.link "Cancel" Close ]

                ( Viewing id, Feed.Ready list ) ->
                    Maybe.withDefault (Widget.emptyState Widget.NotFound "Event not found" "It may have been deleted" [])
                        (Maybe.map page (List.head (List.filter (\event -> event.id == id) list)))

                ( Deleting event, _ ) ->
                    page event

                _ ->
                    Widget.emptyState Widget.NoData "Pick an event" "Its guests and answers show here" []
    in
    Widget.panel "Google Calendar"
        [ Widget.toolbar
            [ shown
                (\calendars ->
                    Widget.select "Calendar"
                        (List.map .summary calendars)
                        (case model.shown of
                            Primary ->
                                Maybe.withDefault "" (Maybe.map .summary (List.head calendars))

                            Of id ->
                                Maybe.withDefault "" (Maybe.map .summary (List.head (List.filter (\one -> one.id == id) calendars)))
                        )
                        PickCalendar
                )
                model.calendars
            , Widget.switcherOn [ ( "Day", Widget.none ), ( "Week", Widget.none ) ] Spanned
            , Widget.button "New event" New
            ]
        , Widget.column outcome
        , Widget.masterDetail (shown agenda model.events) pane
        , case model.pane of
            Deleting event ->
                Widget.dangerDialog
                    { title = "Delete “" ++ event.summary ++ "”?"
                    , open = Widget.On
                    , body = Widget.text "The event is removed for every guest."
                    , confirm = "Delete"
                    , onConfirm = Delete event.id
                    , onClose = Close
                    }

            _ ->
                Widget.none
        ]
