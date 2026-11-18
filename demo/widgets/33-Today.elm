module Today exposing (main)

import Calendar
import Dict exposing (Dict)
import Json.Decode
import Json.Encode
import Live
import Widget
import Zoom


type Feed a
    = Waiting
    | Ready a
    | Broken String


type alias Event =
    { start : String, end : String, title : String, attendees : String, place : String }


type alias Meeting =
    { id : Int, topic : String, startTime : String, duration : Int, host : String, joinUrl : String }


type alias Model =
    { events : Feed (List Event)
    , meetings : Feed (List Meeting)
    , agendas : Dict Int String
    }


type Msg
    = GotEvents Json.Decode.Value
    | GotMeetings Json.Decode.Value
    | GotAgenda Int Json.Decode.Value


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { events = Waiting, meetings = Waiting, agendas = Dict.empty }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


received : Json.Decode.Decoder a -> Json.Decode.Value -> Feed a
received decoder value =
    case Json.Decode.decodeValue decoder value of
        Ok data ->
            Ready data

        Err error ->
            Broken (Json.Decode.errorToString error)


clock : Meeting -> String
clock meeting =
    String.slice 11 16 meeting.startTime


paired : List Event -> List Meeting -> List ( Event, Maybe Meeting )
paired events meetings =
    List.map
        (\event -> ( event, List.head (List.filter (\meeting -> meeting.topic == event.title && clock meeting == event.start) meetings) ))
        events


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        today =
            case ( model.events, model.meetings ) of
                ( Ready events, Ready meetings ) ->
                    List.filterMap Tuple.second (paired events meetings)

                _ ->
                    []
    in
    Sub.batch
        ([ Calendar.listEventsFeed (Json.Encode.object []) GotEvents
         , Zoom.listMeetingsFeed (Json.Encode.object []) GotMeetings
         ]
            ++ List.map
                (\meeting -> Zoom.getMeetingFeed (Json.Encode.object [ ( "meetingId", Json.Encode.int meeting.id ) ]) (GotAgenda meeting.id))
                today
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotEvents value ->
            ( { model
                | events =
                    received
                        (Json.Decode.field "events"
                            (Json.Decode.list
                                (Json.Decode.map5 Event
                                    (Json.Decode.field "start" Json.Decode.string)
                                    (Json.Decode.field "end" Json.Decode.string)
                                    (Json.Decode.field "title" Json.Decode.string)
                                    (Json.Decode.field "attendees" Json.Decode.string)
                                    (Json.Decode.field "place" Json.Decode.string)
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotMeetings value ->
            ( { model
                | meetings =
                    received
                        (Json.Decode.field "meetings"
                            (Json.Decode.list
                                (Json.Decode.map6 Meeting
                                    (Json.Decode.field "id" Json.Decode.int)
                                    (Json.Decode.field "topic" Json.Decode.string)
                                    (Json.Decode.field "start_time" Json.Decode.string)
                                    (Json.Decode.field "duration" Json.Decode.int)
                                    (Json.Decode.field "host" Json.Decode.string)
                                    (Json.Decode.field "join_url" Json.Decode.string)
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotAgenda id value ->
            ( Result.withDefault model
                (Result.map (\agenda -> { model | agendas = Dict.insert id agenda model.agendas })
                    (Json.Decode.decodeValue (Json.Decode.field "agenda" Json.Decode.string) value)
                )
            , Cmd.none
            )


view : Model -> Widget.Widget Msg
view model =
    case ( model.events, model.meetings ) of
        ( Broken error, _ ) ->
            Widget.panel "Сегодня" [ Widget.notification Widget.Error "Календарь не прочитать" error ]

        ( _, Broken error ) ->
            Widget.panel "Сегодня" [ Widget.notification Widget.Error "Zoom не прочитать" error ]

        ( Ready events, Ready meetings ) ->
            let
                pairs =
                    paired events meetings

                today =
                    List.filterMap Tuple.second pairs

                minutes event =
                    let
                        parsed text =
                            Maybe.map2 (\hours mins -> hours * 60 + mins)
                                (String.toInt (String.left 2 text))
                                (String.toInt (String.slice 3 5 text))
                    in
                    Maybe.withDefault 0 (Maybe.map2 (-) (parsed event.end) (parsed event.start))

                busy =
                    List.sum (List.map minutes events)

                where_ ( event, meeting ) =
                    Maybe.withDefault (Widget.tag Widget.WarmGray event.place)
                        (Maybe.map (\one -> Widget.tooltip "Zoom" one.joinUrl) meeting)

                row (( event, meeting ) as pair) =
                    [ Widget.text (event.start ++ "–" ++ event.end)
                    , Widget.column
                        [ Widget.text event.title
                        , Widget.muted
                            (Maybe.withDefault ""
                                (Maybe.andThen (\one -> Dict.get one.id model.agendas) meeting)
                            )
                        ]
                    , where_ pair
                    , Widget.muted event.attendees
                    ]

                day meeting =
                    String.left 10 meeting.startTime

                later =
                    List.filter (\meeting -> not (List.member meeting today) && Maybe.withDefault "" (Maybe.map day (List.head today)) < day meeting) meetings
            in
            Widget.panel "Сегодня"
                [ Widget.columns
                    [ Widget.stat "Встреч" (String.fromInt (List.length events))
                    , Widget.stat "Из них в Zoom" (String.fromInt (List.length today))
                    , Widget.stat "Занято" (String.fromInt (busy // 60) ++ " ч " ++ String.fromInt (modBy 60 busy) ++ " мин")
                    ]
                , Widget.structuredList [ "Когда", "Что", "Где", "Кто" ] (List.map row pairs)
                , Widget.list "Дальше в Zoom"
                    (List.map
                        (\meeting ->
                            Widget.line
                                [ Widget.tag Widget.Blue (String.slice 8 10 meeting.startTime ++ "." ++ String.slice 5 7 meeting.startTime ++ " " ++ clock meeting)
                                , Widget.text meeting.topic
                                , Widget.muted (String.fromInt meeting.duration ++ " мин · ведёт " ++ meeting.host)
                                ]
                        )
                        later
                    )
                ]

        _ ->
            Widget.panel "Сегодня" [ Widget.skeleton 5 ]
