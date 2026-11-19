module SlackChannel exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Live
import Slack
import Widget


{-| What a reading tool answered: Slack objects, or the hosted server's markdown text.
-}
type Answer a
    = Structured a
    | Prose String


type alias Channel =
    { id : String, name : String, topic : String }


type alias Message =
    { ts : String, author : String, text : String, reactions : List String, replies : Int }


{-| Which channel is open: the team's `-dev` channel until the person picks one.
-}
type Choice
    = Team
    | Picked String


{-| The last message sent and how it ended.
-}
type Outbox
    = Idle
    | Sending String
    | Refused String


type alias Model =
    { channels : Feed.Feed (Answer (List Channel))
    , choice : Choice
    , messages : Feed.Feed (Answer (List Message))
    , outbox : Outbox
    }


type Msg
    = GotChannels Json.Decode.Value
    | GotMessages Json.Decode.Value
    | Pick String
    | Send String
    | Sent (Result String Json.Decode.Value)
    | Reread (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { channels = Feed.Waiting, choice = Team, messages = Feed.Waiting, outbox = Idle }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Slack.slackSearchChannelsFeed (Json.Encode.object [ ( "query", Json.Encode.string "" ) ]) GotChannels
                        :: List.map (\channel -> Slack.slackReadChannelFeed (Json.Encode.object [ ( "channel_id", Json.Encode.string channel.id ) ]) GotMessages)
                            (List.filterMap identity [ open model ])
                    )
        }


channels : Model -> List Channel
channels model =
    case model.channels of
        Feed.Ready (Structured list) ->
            list

        _ ->
            []


open : Model -> Maybe Channel
open model =
    case model.choice of
        Team ->
            List.head (List.filter (\channel -> String.endsWith "-dev" channel.name) (channels model) ++ channels model)

        Picked id ->
            List.head (List.filter (\channel -> channel.id == id) (channels model))


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotChannels value ->
            ( { model
                | channels =
                    Feed.decode
                        (Json.Decode.oneOf
                            [ Json.Decode.map Structured
                                (Json.Decode.field "channels"
                                    (Json.Decode.list
                                        (Json.Decode.map3 Channel
                                            (Json.Decode.field "id" Json.Decode.string)
                                            (Json.Decode.field "name" Json.Decode.string)
                                            (Json.Decode.oneOf [ Json.Decode.field "topic" Json.Decode.string, Json.Decode.succeed "" ])
                                        )
                                    )
                                )
                            , Json.Decode.map Prose Json.Decode.string
                            ]
                        )
                        value
              }
            , Cmd.none
            )

        GotMessages value ->
            ( { model
                | messages =
                    Feed.decode
                        (Json.Decode.oneOf
                            [ Json.Decode.map Structured
                                (Json.Decode.field "messages"
                                    (Json.Decode.map List.reverse
                                        (Json.Decode.list
                                            (Json.Decode.map5 Message
                                                (Json.Decode.field "ts" Json.Decode.string)
                                                (Json.Decode.oneOf [ Json.Decode.field "user_name" Json.Decode.string, Json.Decode.field "user" Json.Decode.string ])
                                                (Json.Decode.field "text" Json.Decode.string)
                                                (Json.Decode.oneOf
                                                    [ Json.Decode.field "reactions"
                                                        (Json.Decode.list
                                                            (Json.Decode.map2 (\name count -> ":" ++ name ++ ": " ++ String.fromInt count)
                                                                (Json.Decode.field "name" Json.Decode.string)
                                                                (Json.Decode.field "count" Json.Decode.int)
                                                            )
                                                        )
                                                    , Json.Decode.succeed []
                                                    ]
                                                )
                                                (Json.Decode.oneOf [ Json.Decode.field "reply_count" Json.Decode.int, Json.Decode.succeed 0 ])
                                            )
                                        )
                                    )
                                )
                            , Json.Decode.map Prose Json.Decode.string
                            , Json.Decode.map Prose (Json.Decode.field "messages" Json.Decode.string)
                            ]
                        )
                        value
              }
            , Cmd.none
            )

        Pick name ->
            ( Maybe.withDefault model
                (Maybe.map (\channel -> { model | choice = Picked channel.id, messages = Feed.Waiting })
                    (List.head (List.filter (\channel -> "#" ++ channel.name == name) (channels model)))
                )
            , Cmd.none
            )

        Send text ->
            case ( String.trim text, open model ) of
                ( "", _ ) ->
                    ( model, Cmd.none )

                ( _, Nothing ) ->
                    ( model, Cmd.none )

                ( body, Just channel ) ->
                    ( { model | outbox = Sending body }
                    , Live.attempt Sent
                        (Slack.slackSendMessage
                            (Json.Encode.object [ ( "channel_id", Json.Encode.string channel.id ), ( "message", Json.Encode.string body ) ])
                        )
                    )

        Sent (Ok _) ->
            ( { model | outbox = Idle }
            , Maybe.withDefault Cmd.none
                (Maybe.map
                    (\channel -> Live.attempt Reread (Slack.slackReadChannel (Json.Encode.object [ ( "channel_id", Json.Encode.string channel.id ) ])))
                    (open model)
                )
            )

        Sent (Err error) ->
            ( { model | outbox = Refused error }, Cmd.none )

        Reread (Ok value) ->
            update (GotMessages value) model

        Reread (Err _) ->
            ( model, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        clock ts =
            let
                seconds =
                    Maybe.withDefault 0 (String.toInt (Maybe.withDefault "" (List.head (String.split "." ts))))
            in
            String.padLeft 2 '0' (String.fromInt (modBy 24 (seconds // 3600))) ++ ":" ++ String.padLeft 2 '0' (String.fromInt (modBy 60 (seconds // 60)))

        shown draw feed =
            case feed of
                Feed.Waiting ->
                    Widget.skeleton 5

                Feed.Ready (Structured data) ->
                    draw data

                Feed.Ready (Prose text) ->
                    Widget.text text

                Feed.Refused error ->
                    Widget.notification Widget.Error "Slack refused" (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error "Could not read Slack's answer" report

        title =
            Maybe.withDefault "Slack" (Maybe.map (\channel -> "#" ++ channel.name) (open model))
    in
    Widget.panel "Slack channel"
        ([ Widget.dropdown "Channel" (List.map (\channel -> "#" ++ channel.name) (channels model)) title Pick
         , Widget.muted (Maybe.withDefault "" (Maybe.map .topic (open model)))
         , shown
            (\list ->
                case list of
                    [] ->
                        Widget.emptyState Widget.NoData "Nothing here yet" "Be the first to write in this channel" []

                    _ ->
                        Widget.list title
                            (List.map
                                (\message ->
                                    Widget.line
                                        [ Widget.avatar message.author
                                        , Widget.column
                                            [ Widget.line [ Widget.toned Widget.Accent message.author, Widget.muted (clock message.ts) ]
                                            , Widget.text message.text
                                            , Widget.line
                                                (List.map (Widget.tag Widget.WarmGray) message.reactions
                                                    ++ (if message.replies > 0 then
                                                            [ Widget.muted (String.fromInt message.replies ++ " in thread") ]

                                                        else
                                                            []
                                                       )
                                                )
                                            ]
                                        ]
                                )
                                list
                            )
            )
            model.messages
         ]
            ++ (case model.outbox of
                    Idle ->
                        []

                    Sending text ->
                        [ Widget.loading Widget.Active ("Sending: " ++ text) ]

                    Refused error ->
                        [ Widget.notification Widget.Error "Not sent" error ]
               )
            ++ [ Widget.field ("Message " ++ title) Send ]
        )
