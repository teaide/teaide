module SlackThread exposing (main)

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
    { id : String, name : String }


type alias Message =
    { ts : String, author : String, text : String, reactions : List String, replies : Int }


{-| Which thread is open: the busiest one of the team channel until the person picks another.
-}
type Choice
    = Busiest
    | Picked String


type Broadcast
    = ThreadOnly
    | AlsoChannel


{-| The last reply sent and how it ended.
-}
type Outbox
    = Idle
    | Sending String
    | Refused String


type alias Model =
    { channels : Feed.Feed (Answer (List Channel))
    , history : Feed.Feed (Answer (List Message))
    , choice : Choice
    , thread : Feed.Feed (Answer (List Message))
    , broadcast : Broadcast
    , outbox : Outbox
    }


type Msg
    = GotChannels Json.Decode.Value
    | GotHistory Json.Decode.Value
    | GotThread Json.Decode.Value
    | Pick String
    | Broadcasting Widget.Switch
    | Reply String
    | Replied (Result String Json.Decode.Value)
    | Reread (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { channels = Feed.Waiting, history = Feed.Waiting, choice = Busiest, thread = Feed.Waiting, broadcast = ThreadOnly, outbox = Idle }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Slack.slackSearchChannelsFeed (Json.Encode.object [ ( "query", Json.Encode.string "-dev" ) ]) GotChannels
                        :: List.map (\channel -> Slack.slackReadChannelFeed (Json.Encode.object [ ( "channel_id", Json.Encode.string channel.id ) ]) GotHistory)
                            (List.filterMap identity [ team model ])
                        ++ List.map (\( channel, ts ) -> Slack.slackReadThreadFeed (thread channel ts) GotThread) (List.filterMap identity [ opened model ])
                    )
        }


answer : Json.Decode.Decoder a -> Json.Decode.Decoder (Answer a)
answer decoder =
    Json.Decode.oneOf
        [ Json.Decode.map Structured decoder
        , Json.Decode.map Prose Json.Decode.string
        , Json.Decode.map Prose (Json.Decode.field "messages" Json.Decode.string)
        ]


messages : Json.Decode.Decoder (List Message)
messages =
    Json.Decode.field "messages"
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


thread : String -> String -> Json.Encode.Value
thread channel ts =
    Json.Encode.object [ ( "channel_id", Json.Encode.string channel ), ( "message_ts", Json.Encode.string ts ) ]


team : Model -> Maybe Channel
team model =
    case model.channels of
        Feed.Ready (Structured channels) ->
            List.head channels

        _ ->
            Nothing


threads : Model -> List Message
threads model =
    case model.history of
        Feed.Ready (Structured list) ->
            List.filter (\message -> message.replies > 0) list

        _ ->
            []


opened : Model -> Maybe ( String, String )
opened model =
    Maybe.andThen
        (\channel ->
            case model.choice of
                Picked ts ->
                    Just ( channel.id, ts )

                Busiest ->
                    Maybe.map (\message -> ( channel.id, message.ts ))
                        (List.head (List.reverse (List.sortBy .replies (List.reverse (threads model)))))
        )
        (team model)


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotChannels value ->
            ( { model
                | channels =
                    Feed.decode
                        (answer
                            (Json.Decode.field "channels"
                                (Json.Decode.list (Json.Decode.map2 Channel (Json.Decode.field "id" Json.Decode.string) (Json.Decode.field "name" Json.Decode.string)))
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotHistory value ->
            ( { model | history = Feed.decode (answer messages) value }, Cmd.none )

        GotThread value ->
            ( { model | thread = Feed.decode (answer messages) value }, Cmd.none )

        Pick label ->
            ( Maybe.withDefault model
                (Maybe.map (\message -> { model | choice = Picked message.ts, thread = Feed.Waiting })
                    (List.head (List.filter (\message -> String.left 60 message.text == label) (threads model)))
                )
            , Cmd.none
            )

        Broadcasting Widget.On ->
            ( { model | broadcast = AlsoChannel }, Cmd.none )

        Broadcasting Widget.Off ->
            ( { model | broadcast = ThreadOnly }, Cmd.none )

        Reply text ->
            case ( String.trim text, opened model ) of
                ( "", _ ) ->
                    ( model, Cmd.none )

                ( _, Nothing ) ->
                    ( model, Cmd.none )

                ( body, Just ( channel, ts ) ) ->
                    ( { model | outbox = Sending body }
                    , Live.attempt Replied
                        (Slack.slackSendMessage
                            (Json.Encode.object
                                ([ ( "channel_id", Json.Encode.string channel ), ( "message", Json.Encode.string body ), ( "thread_ts", Json.Encode.string ts ) ]
                                    ++ (case model.broadcast of
                                            AlsoChannel ->
                                                [ ( "reply_broadcast", Json.Encode.bool True ) ]

                                            ThreadOnly ->
                                                []
                                       )
                                )
                            )
                        )
                    )

        Replied (Ok _) ->
            ( { model | outbox = Idle }
            , Maybe.withDefault Cmd.none (Maybe.map (\( channel, ts ) -> Live.attempt Reread (Slack.slackReadThread (thread channel ts))) (opened model))
            )

        Replied (Err error) ->
            ( { model | outbox = Refused error }, Cmd.none )

        Reread (Ok value) ->
            update (GotThread value) model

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

        post message =
            Widget.line
                [ Widget.avatar message.author
                , Widget.column
                    [ Widget.line [ Widget.toned Widget.Accent message.author, Widget.muted (clock message.ts) ]
                    , Widget.text message.text
                    , Widget.line (List.map (Widget.tag Widget.WarmGray) message.reactions)
                    ]
                ]

        name =
            Maybe.withDefault "the channel" (Maybe.map (\channel -> "#" ++ channel.name) (team model))

        selected =
            Maybe.withDefault ""
                (Maybe.andThen (\( _, ts ) -> Maybe.map (\message -> String.left 60 message.text) (List.head (List.filter (\message -> message.ts == ts) (threads model))))
                    (opened model)
                )
    in
    Widget.panel ("Slack thread · " ++ name)
        ([ Widget.dropdown "Thread" (List.map (\message -> String.left 60 message.text) (threads model)) selected Pick
         , case model.thread of
            Feed.Waiting ->
                Widget.skeleton 5

            Feed.Ready (Structured (parent :: replies)) ->
                Widget.column
                    [ post parent
                    , Widget.label (String.fromInt (List.length replies) ++ " replies")
                    , Widget.list "" (List.map post replies)
                    ]

            Feed.Ready (Structured []) ->
                Widget.emptyState Widget.NotFound "Thread not found" "The message may have been deleted" []

            Feed.Ready (Prose text) ->
                Widget.text text

            Feed.Refused error ->
                Widget.notification Widget.Error "Slack refused" (Json.Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "Could not read the thread" report
         ]
            ++ (case model.outbox of
                    Idle ->
                        []

                    Sending text ->
                        [ Widget.loading Widget.Active ("Replying: " ++ text) ]

                    Refused error ->
                        [ Widget.notification Widget.Error "Reply not sent" error ]
               )
            ++ [ Widget.field "Reply…" Reply
               , Widget.checkbox ("Also send to " ++ name)
                    (case model.broadcast of
                        AlsoChannel ->
                            Widget.On

                        ThreadOnly ->
                            Widget.Off
                    )
                    Broadcasting
               , Widget.muted "Reactions are read-only: Slack's MCP server has no tool to add one."
               ]
        )
