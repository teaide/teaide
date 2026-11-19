module SlackChannels exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Live
import Slack
import Widget


{-| What the tool answered: Slack channels, or the hosted server's markdown text.
-}
type Answer
    = Structured (List Channel)
    | Prose String


{-| Whether everyone in the workspace can find a channel.
-}
type Visibility
    = Public
    | Private


type alias Channel =
    { id : String, name : String, topic : String, purpose : String, visibility : Visibility, unread : Int }


type alias Model =
    { query : String, channels : Feed.Feed Answer }


type Msg
    = Got Json.Decode.Value
    | Find String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { query = "", channels = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \model -> Slack.slackSearchChannelsFeed (Json.Encode.object [ ( "query", Json.Encode.string model.query ) ]) Got
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Got value ->
            ( { model
                | channels =
                    Feed.decode
                        (Json.Decode.oneOf
                            [ Json.Decode.map Structured
                                (Json.Decode.field "channels"
                                    (Json.Decode.list
                                        (Json.Decode.map6 Channel
                                            (Json.Decode.field "id" Json.Decode.string)
                                            (Json.Decode.field "name" Json.Decode.string)
                                            (Json.Decode.oneOf [ Json.Decode.field "topic" Json.Decode.string, Json.Decode.succeed "" ])
                                            (Json.Decode.oneOf [ Json.Decode.field "purpose" Json.Decode.string, Json.Decode.succeed "" ])
                                            (Json.Decode.oneOf
                                                [ Json.Decode.field "is_private"
                                                    (Json.Decode.map
                                                        (\private ->
                                                            if private then
                                                                Private

                                                            else
                                                                Public
                                                        )
                                                        Json.Decode.bool
                                                    )
                                                , Json.Decode.succeed Public
                                                ]
                                            )
                                            (Json.Decode.oneOf [ Json.Decode.field "unread_count" Json.Decode.int, Json.Decode.succeed 0 ])
                                        )
                                    )
                                )
                            , Json.Decode.map Prose Json.Decode.string
                            , Json.Decode.map Prose (Json.Decode.field "results" Json.Decode.string)
                            ]
                        )
                        value
              }
            , Cmd.none
            )

        Find text ->
            ( { model | query = String.trim text, channels = Feed.Waiting }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    Widget.panel "Slack channels"
        [ Widget.search "Find a channel by name or topic" Find
        , case model.channels of
            Feed.Waiting ->
                Widget.skeleton 4

            Feed.Ready (Prose text) ->
                Widget.text text

            Feed.Ready (Structured []) ->
                Widget.emptyState Widget.NotFound "No channel matches" "Try part of its name or topic" []

            Feed.Ready (Structured channels) ->
                Widget.column
                    [ Widget.dashboard
                        [ Widget.metric "Channels" (toFloat (List.length channels))
                        , Widget.metric "Unread messages" (toFloat (List.sum (List.map .unread channels)))
                        ]
                    , Widget.structuredList [ "Channel", "Topic", "" ]
                        (List.map
                            (\one ->
                                [ Widget.column [ Widget.label ("#" ++ one.name), Widget.muted one.purpose ]
                                , Widget.text one.topic
                                , Widget.line
                                    ((case one.visibility of
                                        Private ->
                                            [ Widget.tag Widget.Gray "private" ]

                                        Public ->
                                            []
                                     )
                                        ++ (if one.unread > 0 then
                                                [ Widget.tag Widget.Magenta (String.fromInt one.unread ++ " new") ]

                                            else
                                                []
                                           )
                                    )
                                ]
                            )
                            channels
                        )
                    ]

            Feed.Refused error ->
                Widget.notification Widget.Error "Slack refused" (Json.Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "Could not read the channels" report
        ]
