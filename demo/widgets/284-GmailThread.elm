module GmailThread exposing (main)

import Feed
import Gmail
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Message =
    { id : String, sender : String, subject : String, date : String, body : String }


type alias Thread =
    { id : String, messages : List Message }


{-| The last reply draft and how saving it ended.
-}
type Outcome
    = Quiet
    | Saving
    | Saved String
    | Refused String


type alias Model =
    { unread : Feed.Feed (List Thread), outcome : Outcome }


type Msg
    = GotUnread Json.Decode.Value
    | Reply String String
    | Drafted (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { unread = Feed.Waiting, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \_ ->
                Gmail.searchThreadsFeed (Json.Encode.object [ ( "query", Json.Encode.string "in:inbox is:starred" ), ( "pageSize", Json.Encode.int 1 ) ]) GotUnread
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotUnread value ->
            ( { model
                | unread =
                    Feed.decode
                        (Json.Decode.field "threads"
                            (Json.Decode.list
                                (Json.Decode.map2 Thread
                                    (Json.Decode.field "id" Json.Decode.string)
                                    (Json.Decode.field "messages"
                                        (Json.Decode.list
                                            (Json.Decode.map5 Message
                                                (Json.Decode.field "id" Json.Decode.string)
                                                (Json.Decode.oneOf [ Json.Decode.field "sender" Json.Decode.string, Json.Decode.succeed "" ])
                                                (Json.Decode.oneOf [ Json.Decode.field "subject" Json.Decode.string, Json.Decode.succeed "" ])
                                                (Json.Decode.oneOf [ Json.Decode.field "date" Json.Decode.string, Json.Decode.succeed "" ])
                                                (Json.Decode.oneOf [ Json.Decode.field "plaintextBody" Json.Decode.string, Json.Decode.field "snippet" Json.Decode.string, Json.Decode.succeed "" ])
                                            )
                                        )
                                    )
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Reply message body ->
            case String.trim body of
                "" ->
                    ( model, Cmd.none )

                text ->
                    ( { model | outcome = Saving }
                    , Live.attempt Drafted (Gmail.createDraft (Json.Encode.object [ ( "replyToMessageId", Json.Encode.string message ), ( "body", Json.Encode.string text ) ]))
                    )

        Drafted (Ok value) ->
            ( { model | outcome = Saved (Result.withDefault "" (Json.Decode.decodeValue (Json.Decode.field "subject" Json.Decode.string) value)) }, Cmd.none )

        Drafted (Err error) ->
            ( { model | outcome = Refused error }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        name sender =
            Maybe.withDefault sender (List.head (String.split " <" sender))
    in
    Widget.panel "Gmail: starred conversation"
        (case model.unread of
            Feed.Waiting ->
                [ Widget.skeleton 4 ]

            Feed.Ready [] ->
                [ Widget.emptyState Widget.NoData "Nothing starred" "Star a conversation in the inbox to keep it here" [] ]

            Feed.Ready (one :: _) ->
                [ Widget.heading (Maybe.withDefault "" (Maybe.map .subject (List.head one.messages)))
                , Widget.list ""
                    (List.map
                        (\message ->
                            Widget.line
                                [ Widget.avatar (name message.sender)
                                , Widget.column
                                    [ Widget.line [ Widget.toned Widget.Accent (name message.sender), Widget.muted (String.replace "T" " " (String.left 16 message.date)) ]
                                    , Widget.text message.body
                                    ]
                                ]
                        )
                        one.messages
                    )
                , case model.outcome of
                    Quiet ->
                        Widget.none

                    Saving ->
                        Widget.loading Widget.Active "Saving the draft"

                    Saved subject ->
                        Widget.notification Widget.Success "Draft saved" (subject ++ ": send it from Gmail")

                    Refused error ->
                        Widget.notification Widget.Error "Draft not saved" error
                , Maybe.withDefault Widget.none
                    (Maybe.map (\last -> Widget.field ("Reply to " ++ name last.sender ++ " (saved as a draft)") (Reply last.id)) (List.head (List.reverse one.messages)))
                ]

            Feed.Refused error ->
                [ Widget.notification Widget.Error "Gmail refused" (Json.Encode.encode 0 error) ]

            Feed.Garbled report ->
                [ Widget.notification Widget.Error "Could not read Gmail's answer" report ]
        )
