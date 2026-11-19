module ZoomMeetings exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Live
import Widget
import Zoom


{-| Whether Zoom holds a recording of a meeting.
-}
type Kept
    = Recorded
    | NotRecorded


type alias Meeting =
    { id : Int, topic : String, start : String, minutes : Int, host : String, agenda : String, join : String, kept : Kept }


type alias Assets =
    { overview : String, nextSteps : List String, recordings : List String }


type alias Model =
    { query : String, meetings : Feed.Feed (List Meeting), opened : Maybe Int, assets : Feed.Feed Assets }


type Msg
    = GotMeetings Json.Decode.Value
    | GotAssets Json.Decode.Value
    | Find String
    | Open Int


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { query = "", meetings = Feed.Waiting, opened = Nothing, assets = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Zoom.searchMeetingsFeed (Json.Encode.object [ ( "q", Json.Encode.string model.query ) ]) GotMeetings
                        :: List.map (\id -> Zoom.getMeetingAssetsFeed (Json.Encode.object [ ( "meetingId", Json.Encode.string (String.fromInt id) ) ]) GotAssets)
                            (List.filterMap identity [ model.opened ])
                    )
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        optional name =
            Json.Decode.oneOf [ Json.Decode.field name Json.Decode.string, Json.Decode.succeed "" ]
    in
    case msg of
        GotMeetings value ->
            ( { model
                | meetings =
                    Feed.decode
                        (Json.Decode.field "meetings"
                            (Json.Decode.list
                                (Json.Decode.map8 Meeting
                                    (Json.Decode.field "id" Json.Decode.int)
                                    (Json.Decode.field "topic" Json.Decode.string)
                                    (optional "start_time")
                                    (Json.Decode.oneOf [ Json.Decode.field "duration" Json.Decode.int, Json.Decode.succeed 0 ])
                                    (optional "host")
                                    (optional "agenda")
                                    (optional "join_url")
                                    (Json.Decode.oneOf
                                        [ Json.Decode.field "has_recording"
                                            (Json.Decode.map
                                                (\has ->
                                                    if has then
                                                        Recorded

                                                    else
                                                        NotRecorded
                                                )
                                                Json.Decode.bool
                                            )
                                        , Json.Decode.succeed NotRecorded
                                        ]
                                    )
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotAssets value ->
            ( { model
                | assets =
                    Feed.decode
                        (Json.Decode.map3 Assets
                            (Json.Decode.oneOf [ Json.Decode.at [ "summary", "overview" ] Json.Decode.string, Json.Decode.succeed "" ])
                            (Json.Decode.oneOf [ Json.Decode.at [ "summary", "next_steps" ] (Json.Decode.list Json.Decode.string), Json.Decode.succeed [] ])
                            (Json.Decode.oneOf [ Json.Decode.field "recordings" (Json.Decode.list (Json.Decode.field "play_url" Json.Decode.string)), Json.Decode.succeed [] ])
                        )
                        value
              }
            , Cmd.none
            )

        Find text ->
            ( { model | query = String.trim text, meetings = Feed.Waiting }, Cmd.none )

        Open id ->
            ( { model | opened = Just id, assets = Feed.Waiting }, Cmd.none )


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
                    Widget.notification Widget.Error "Zoom refused" (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error "Could not read Zoom's answer" report

        when meeting =
            String.replace "T" " " (String.left 16 meeting.start)

        row meeting =
            [ Widget.muted (when meeting)
            , Widget.column [ Widget.link meeting.topic (Open meeting.id), Widget.muted (String.fromInt meeting.minutes ++ " min · " ++ meeting.host) ]
            , case meeting.kept of
                Recorded ->
                    Widget.tag Widget.Purple "recorded"

                NotRecorded ->
                    Widget.tag Widget.Blue "upcoming"
            ]

        page meeting =
            Widget.card meeting.topic
                (Widget.column
                    [ Widget.keyValue
                        [ ( "When", when meeting ++ ", " ++ String.fromInt meeting.minutes ++ " min" )
                        , ( "Host", meeting.host )
                        , ( "Meeting ID", String.fromInt meeting.id )
                        ]
                    , if meeting.agenda == "" then
                        Widget.none

                      else
                        Widget.column [ Widget.label "Agenda", Widget.text meeting.agenda ]
                    , shown
                        (\assets ->
                            if assets.overview == "" then
                                Widget.muted "No summary yet: the meeting has not been recorded"

                            else
                                Widget.column
                                    ([ Widget.label "AI summary", Widget.text assets.overview, Widget.bullets (List.map Widget.text assets.nextSteps) ]
                                        ++ List.map (Widget.externalLink "Play the recording") assets.recordings
                                    )
                        )
                        model.assets
                    ]
                )
                (if meeting.join == "" then
                    []

                 else
                    [ Widget.externalLink "Join" meeting.join ]
                )
    in
    Widget.panel "Zoom meetings"
        [ Widget.search "Search meetings by topic, agenda or summary" Find
        , Widget.notification Widget.Info "Scheduling" "Zoom's MCP servers only read meetings; schedule one as a Calendar event or in Zoom."
        , shown
            (\meetings ->
                Widget.masterDetail
                    (case meetings of
                        [] ->
                            Widget.emptyState Widget.NotFound "No meetings match" "Try other words" []

                        _ ->
                            Widget.structuredList [] (List.map row (List.reverse meetings))
                    )
                    (Maybe.withDefault (Widget.emptyState Widget.NoData "Pick a meeting" "Its agenda, summary and recording show here" [])
                        (Maybe.map page (List.head (List.filter (\meeting -> Just meeting.id == model.opened) meetings)))
                    )
            )
            model.meetings
        ]
