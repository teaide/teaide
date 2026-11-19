module DiscordChannels exposing (main)

import Discord
import Feed
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Named =
    { id : String, name : String }


type alias Channel =
    { id : String, name : String, topic : String }


type alias Server =
    { name : String, members : Int, channels : List Channel }


type alias Message =
    { id : String, author : String, content : String, timestamp : String, reactions : List ( String, Int ), channel : String }


{-| Which channel is open: the first one until the person picks another.
-}
type Choice
    = First
    | Picked String


{-| What the message list shows: the open channel, or a search across the server.
-}
type Listing
    = InChannel
    | Searching String


{-| A change the person asked Discord for.
-}
type Change
    = Send String
    | React String String
    | Remove Message


{-| The last change and how it ended.
-}
type Outcome
    = Quiet
    | Working
    | Refused String


type alias Model =
    { servers : Feed.Feed (List Named)
    , server : Feed.Feed Server
    , choice : Choice
    , listing : Listing
    , messages : Feed.Feed (List Message)
    , removing : Maybe Message
    , outcome : Outcome
    }


type Msg
    = GotServers Json.Decode.Value
    | GotServer Json.Decode.Value
    | GotMessages Json.Decode.Value
    | Pick String
    | Find String
    | Run Change
    | AskRemove Message
    | KeepIt
    | Ran (Result String Json.Decode.Value)
    | Reread (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { servers = Feed.Waiting, server = Feed.Waiting, choice = First, listing = InChannel, messages = Feed.Waiting, removing = Nothing, outcome = Quiet }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


guild : Model -> Maybe Named
guild model =
    case model.servers of
        Feed.Ready (server :: _) ->
            Just server

        _ ->
            Nothing


open : Model -> Maybe Channel
open model =
    case ( model.server, model.choice ) of
        ( Feed.Ready server, First ) ->
            List.head server.channels

        ( Feed.Ready server, Picked id ) ->
            List.head (List.filter (\channel -> channel.id == id) server.channels)

        _ ->
            Nothing


reading : Channel -> Json.Encode.Value
reading channel =
    Json.Encode.object [ ( "channelId", Json.Encode.string channel.id ), ( "limit", Json.Encode.int 50 ) ]


messages : Json.Decode.Decoder (List Message)
messages =
    Json.Decode.field "messages"
        (Json.Decode.list
            (Json.Decode.map6 Message
                (Json.Decode.field "id" Json.Decode.string)
                (Json.Decode.oneOf [ Json.Decode.at [ "author", "username" ] Json.Decode.string, Json.Decode.field "author" Json.Decode.string ])
                (Json.Decode.field "content" Json.Decode.string)
                (Json.Decode.oneOf [ Json.Decode.field "timestamp" Json.Decode.string, Json.Decode.succeed "" ])
                (Json.Decode.oneOf
                    [ Json.Decode.field "reactions"
                        (Json.Decode.list (Json.Decode.map2 Tuple.pair (Json.Decode.field "emoji" Json.Decode.string) (Json.Decode.field "count" Json.Decode.int)))
                    , Json.Decode.succeed []
                    ]
                )
                (Json.Decode.oneOf [ Json.Decode.field "channelName" Json.Decode.string, Json.Decode.succeed "" ])
            )
        )


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        (Discord.discordListServersFeed (Json.Encode.object []) GotServers
            :: List.concatMap
                (\server ->
                    Discord.discordGetServerInfoFeed (Json.Encode.object [ ( "guildId", Json.Encode.string server.id ) ]) GotServer
                        :: (case model.listing of
                                Searching words ->
                                    [ Discord.discordSearchMessagesFeed (Json.Encode.object [ ( "guildId", Json.Encode.string server.id ), ( "content", Json.Encode.string words ) ]) GotMessages ]

                                InChannel ->
                                    List.map (\channel -> Discord.discordReadMessagesFeed (reading channel) GotMessages) (List.filterMap identity [ open model ])
                           )
                )
                (List.filterMap identity [ guild model ])
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotServers value ->
            ( { model
                | servers =
                    Feed.decode
                        (Json.Decode.field "servers"
                            (Json.Decode.list (Json.Decode.map2 Named (Json.Decode.field "id" Json.Decode.string) (Json.Decode.field "name" Json.Decode.string)))
                        )
                        value
              }
            , Cmd.none
            )

        GotServer value ->
            ( { model
                | server =
                    Feed.decode
                        (Json.Decode.map3 Server
                            (Json.Decode.field "name" Json.Decode.string)
                            (Json.Decode.oneOf [ Json.Decode.field "memberCount" Json.Decode.int, Json.Decode.succeed 0 ])
                            (Json.Decode.field "channels"
                                (Json.Decode.list
                                    (Json.Decode.map3 Channel
                                        (Json.Decode.field "id" Json.Decode.string)
                                        (Json.Decode.field "name" Json.Decode.string)
                                        (Json.Decode.oneOf [ Json.Decode.field "topic" Json.Decode.string, Json.Decode.succeed "" ])
                                    )
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotMessages value ->
            ( { model | messages = Feed.decode messages value }, Cmd.none )

        Pick id ->
            ( { model | choice = Picked id, listing = InChannel, messages = Feed.Waiting }, Cmd.none )

        Find text ->
            case String.trim text of
                "" ->
                    ( { model | listing = InChannel, messages = Feed.Waiting }, Cmd.none )

                words ->
                    ( { model | listing = Searching words, messages = Feed.Waiting }, Cmd.none )

        AskRemove message ->
            ( { model | removing = Just message }, Cmd.none )

        KeepIt ->
            ( { model | removing = Nothing }, Cmd.none )

        Run change ->
            case ( open model, change ) of
                ( Nothing, _ ) ->
                    ( model, Cmd.none )

                ( Just channel, Send text ) ->
                    case String.trim text of
                        "" ->
                            ( model, Cmd.none )

                        body ->
                            ( { model | outcome = Working }
                            , Live.attempt Ran
                                (Discord.discordSend (Json.Encode.object [ ( "channelId", Json.Encode.string channel.id ), ( "message", Json.Encode.string body ) ]))
                            )

                ( Just channel, React id emoji ) ->
                    ( { model | outcome = Working }
                    , Live.attempt Ran
                        (Discord.discordAddReaction
                            (Json.Encode.object
                                [ ( "channelId", Json.Encode.string channel.id ), ( "messageId", Json.Encode.string id ), ( "emoji", Json.Encode.string emoji ) ]
                            )
                        )
                    )

                ( Just channel, Remove message ) ->
                    ( { model | outcome = Working, removing = Nothing }
                    , Live.attempt Ran
                        (Discord.discordDeleteMessage
                            (Json.Encode.object [ ( "channelId", Json.Encode.string channel.id ), ( "messageId", Json.Encode.string message.id ) ])
                        )
                    )

        Ran (Ok _) ->
            ( { model | outcome = Quiet }
            , Maybe.withDefault Cmd.none (Maybe.map (\channel -> Live.attempt Reread (Discord.discordReadMessages (reading channel))) (open model))
            )

        Ran (Err error) ->
            ( { model | outcome = Refused error }, Cmd.none )

        Reread (Ok value) ->
            case model.listing of
                InChannel ->
                    ( { model | messages = Feed.decode messages value }, Cmd.none )

                Searching _ ->
                    ( model, Cmd.none )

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
                    Widget.notification Widget.Error "Discord refused" (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error "Could not read Discord's answer" report

        channel =
            open model

        bubble message =
            Widget.line
                [ Widget.avatar message.author
                , Widget.column
                    [ Widget.line
                        ([ Widget.toned Widget.Accent message.author, Widget.muted (String.replace "T" " " (String.left 16 message.timestamp)) ]
                            ++ (if message.channel == "" then
                                    []

                                else
                                    [ Widget.tag Widget.Blue ("#" ++ message.channel) ]
                               )
                        )
                    , Widget.text message.content
                    , Widget.line
                        (List.map (\( emoji, count ) -> Widget.tag Widget.WarmGray (emoji ++ " " ++ String.fromInt count)) message.reactions
                            ++ (case model.listing of
                                    InChannel ->
                                        [ Widget.menu
                                            [ ( "React 👍", Run (React message.id "👍") )
                                            , ( "React 👀", Run (React message.id "👀") )
                                            , ( "React ✅", Run (React message.id "✅") )
                                            , ( "Delete message", AskRemove message )
                                            ]
                                        ]

                                    Searching _ ->
                                        []
                               )
                        )
                    ]
                ]
    in
    Widget.panel "Discord"
        [ shown
            (\server ->
                Widget.column
                    [ Widget.line [ Widget.heading server.name, Widget.tag Widget.Gray (String.fromInt server.members ++ " members") ]
                    , Widget.search "Search messages on the server" Find
                    , Widget.grid
                        [ ( 4
                          , Widget.structuredList []
                                (List.map (\one -> [ Widget.column [ Widget.link ("#" ++ one.name) (Pick one.id), Widget.muted one.topic ] ]) server.channels)
                          )
                        , ( 12
                          , Widget.column
                                ([ Widget.label
                                    (case ( model.listing, channel ) of
                                        ( Searching words, _ ) ->
                                            "Results for “" ++ words ++ "”"

                                        ( InChannel, Just one ) ->
                                            "#" ++ one.name

                                        ( InChannel, Nothing ) ->
                                            ""
                                    )
                                 , shown
                                    (\list ->
                                        case ( list, model.listing ) of
                                            ( [], _ ) ->
                                                Widget.emptyState Widget.NoData "No messages" "Nothing here yet, or nothing matches" []

                                            ( _, InChannel ) ->
                                                Widget.list "" (List.map bubble (List.reverse list))

                                            ( _, Searching _ ) ->
                                                Widget.list "" (List.map bubble list)
                                    )
                                    model.messages
                                 ]
                                    ++ (case model.outcome of
                                            Quiet ->
                                                []

                                            Working ->
                                                [ Widget.loading Widget.Active "Asking Discord" ]

                                            Refused error ->
                                                [ Widget.notification Widget.Error "Discord did not do it" error ]
                                       )
                                    ++ Maybe.withDefault [] (Maybe.map (\one -> [ Widget.field ("Message #" ++ one.name) (\text -> Run (Send text)) ]) channel)
                                )
                          )
                        ]
                    ]
            )
            model.server
        , Maybe.withDefault Widget.none
            (Maybe.map
                (\message ->
                    Widget.dangerDialog
                        { title = "Delete this message?"
                        , open = Widget.On
                        , body = Widget.text (message.author ++ ": " ++ message.content)
                        , confirm = "Delete"
                        , onConfirm = Run (Remove message)
                        , onClose = KeepIt
                        }
                )
                model.removing
            )
        ]
