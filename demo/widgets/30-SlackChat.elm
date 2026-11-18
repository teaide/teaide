module SlackChat exposing (main)

import Json.Decode
import Json.Encode
import Live
import Slack
import Widget


type Feed a
    = Waiting
    | Ready a
    | Broken String


type Outbox
    = Quiet
    | Posting String
    | Rejected String


type alias Channel =
    { id : String, name : String, topic : String }


type alias Message =
    { ts : String, user : String, text : String, replies : Int, reactions : List String }


type alias Model =
    { channels : Feed (List Channel)
    , chosen : Maybe String
    , messages : Feed (List Message)
    , outbox : Outbox
    }


type Msg
    = GotChannels Json.Decode.Value
    | GotMessages Json.Decode.Value
    | Picked String
    | Post String
    | Posted (Result String Json.Decode.Value)
    | Reread (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { channels = Waiting, chosen = Nothing, messages = Waiting, outbox = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Slack.slackListChannelsFeed (Json.Encode.object []) GotChannels
                        :: List.map (\id -> Slack.slackGetChannelHistoryFeed (history id) GotMessages) (List.filterMap identity [ shown model ])
                    )
        }


shown : Model -> Maybe String
shown model =
    case ( model.chosen, model.channels ) of
        ( Just id, _ ) ->
            Just id

        ( Nothing, Ready channels ) ->
            Maybe.map .id (List.head (List.filter (\channel -> String.endsWith "-dev" channel.name) channels ++ channels))

        _ ->
            Nothing


history : String -> Json.Encode.Value
history channel =
    Json.Encode.object [ ( "channel_id", Json.Encode.string channel ) ]


received : Json.Decode.Decoder a -> Json.Decode.Value -> Feed a
received decoder value =
    case Json.Decode.decodeValue decoder value of
        Ok data ->
            Ready data

        Err error ->
            Broken (Json.Decode.errorToString error)


messages : Json.Decode.Decoder (List Message)
messages =
    Json.Decode.field "messages"
        (Json.Decode.list
            (Json.Decode.map5 Message
                (Json.Decode.field "ts" Json.Decode.string)
                (Json.Decode.field "user" Json.Decode.string)
                (Json.Decode.field "text" Json.Decode.string)
                (Json.Decode.field "replies" Json.Decode.int)
                (Json.Decode.field "reactions" (Json.Decode.list Json.Decode.string))
            )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotChannels value ->
            ( { model
                | channels =
                    received
                        (Json.Decode.field "channels"
                            (Json.Decode.list
                                (Json.Decode.map3 Channel
                                    (Json.Decode.field "id" Json.Decode.string)
                                    (Json.Decode.field "name" Json.Decode.string)
                                    (Json.Decode.field "topic" Json.Decode.string)
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotMessages value ->
            ( { model | messages = received messages value }, Cmd.none )

        Picked name ->
            let
                found =
                    case model.channels of
                        Ready channels ->
                            List.head (List.filter (\channel -> "#" ++ channel.name == name) channels)

                        _ ->
                            Nothing
            in
            Maybe.withDefault ( model, Cmd.none )
                (Maybe.map (\channel -> ( { model | chosen = Just channel.id, messages = Waiting }, Cmd.none )) found)

        Post text ->
            case ( String.trim text, shown model ) of
                ( "", _ ) ->
                    ( model, Cmd.none )

                ( _, Nothing ) ->
                    ( model, Cmd.none )

                ( _, Just id ) ->
                    ( { model | outbox = Posting text }
                    , Live.attempt Posted
                        (Slack.slackPostMessage
                            (Json.Encode.object
                                [ ( "channel_id", Json.Encode.string id )
                                , ( "text", Json.Encode.string text )
                                ]
                            )
                        )
                    )

        Posted (Ok _) ->
            ( { model | outbox = Quiet }
            , Maybe.withDefault Cmd.none (Maybe.map (\id -> Live.attempt Reread (Slack.slackGetChannelHistory (history id))) (shown model))
            )

        Posted (Err error) ->
            ( { model | outbox = Rejected error }, Cmd.none )

        Reread (Ok value) ->
            ( { model | messages = received messages value }, Cmd.none )

        Reread (Err error) ->
            ( { model | messages = Broken error }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    case model.channels of
        Waiting ->
            Widget.panel "Slack" [ Widget.skeleton 4 ]

        Broken error ->
            Widget.panel "Slack" [ Widget.notification Widget.Error "Could not read channels" error ]

        Ready channels ->
            let
                current =
                    List.head (List.filter (\channel -> Just channel.id == shown model) channels)

                title =
                    Maybe.withDefault "" (Maybe.map (\channel -> "#" ++ channel.name) current)

                bubble message =
                    Widget.line
                        [ Widget.avatar message.user
                        , Widget.column
                            [ Widget.line [ Widget.toned Widget.Accent message.user, Widget.muted message.ts ]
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

                feed =
                    case model.messages of
                        Waiting ->
                            Widget.skeleton 6

                        Broken error ->
                            Widget.notification Widget.Error "Could not read messages" error

                        Ready [] ->
                            Widget.muted "Nothing in this channel yet"

                        Ready list ->
                            Widget.list title (List.map bubble list)

                outbox =
                    case model.outbox of
                        Quiet ->
                            []

                        Posting text ->
                            [ Widget.loading Widget.Active ("Sending: " ++ text) ]

                        Rejected error ->
                            [ Widget.notification Widget.Warning "Not sent" error ]
            in
            Widget.panel "Slack"
                ([ Widget.dropdown "Channel" (List.map (\channel -> "#" ++ channel.name) channels) title Picked
                 , Widget.muted (Maybe.withDefault "" (Maybe.map .topic current))
                 , feed
                 ]
                    ++ outbox
                    ++ [ Widget.field ("Message " ++ title) Post ]
                )
