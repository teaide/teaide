module SlackApp exposing (main)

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


type alias Reaction =
    { name : String, count : Int }


type alias Message =
    { ts : String, user : String, author : String, text : String, reactions : List Reaction, replies : Int }


type alias Channel =
    { id : String, name : String, topic : String, visibility : Visibility, unread : Int }


{-| Whether everyone in the workspace can find a channel.
-}
type Visibility
    = Public
    | Private


type alias Person =
    { id : String, handle : String, name : String, title : String, email : String, tz : String, status : String, kind : Kind }


{-| A human member or an app.
-}
type Kind
    = Human
    | App


type alias Hit =
    { channel : String, channelName : String, ts : String, thread : Maybe String, author : String, text : String }


{-| Which search tool a query goes to.
-}
type Scope
    = Everywhere
    | PublicOnly


{-| What the main pane shows: a channel's history, or search results.
-}
type Main
    = Team
    | InChannel String
    | Found Scope String


{-| What the side pane shows next to the main one.
-}
type Side
    = Closed
    | Thread String String
    | Profile String


{-| Where a message goes: a channel, or a thread in it (also sent to the channel when broadcast).
-}
type Target
    = ToChannel String
    | ToThread String String Broadcast


type Broadcast
    = ThreadOnly
    | AlsoChannel


{-| The last message sent and how it ended.
-}
type Outbox
    = Idle
    | Sending Target String
    | Refused Target String


type alias Model =
    { channels : Feed.Feed (Answer (List Channel))
    , filter : String
    , main : Main
    , side : Side
    , history : Feed.Feed (Answer (List Message))
    , thread : Feed.Feed (Answer (List Message))
    , hits : Feed.Feed (Answer (List Hit))
    , people : Feed.Feed (Answer (List Person))
    , profile : Feed.Feed (Answer Person)
    , seen : List String
    , broadcast : Broadcast
    , outbox : Outbox
    }


type Msg
    = GotChannels Json.Decode.Value
    | GotHistory Json.Decode.Value
    | GotThread Json.Decode.Value
    | GotHits Json.Decode.Value
    | GotPeople Json.Decode.Value
    | GotProfile Json.Decode.Value
    | Filter String
    | Open String
    | OpenThread String String
    | OpenProfile String
    | CloseSide
    | Search String
    | Scoped String
    | Broadcasting Widget.Switch
    | Send Target String
    | Sent Target (Result String Json.Decode.Value)
    | Reread Target (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { channels = Feed.Waiting
              , filter = ""
              , main = Team
              , side = Closed
              , history = Feed.Waiting
              , thread = Feed.Waiting
              , hits = Feed.Waiting
              , people = Feed.Waiting
              , profile = Feed.Waiting
              , seen = []
              , broadcast = ThreadOnly
              , outbox = Idle
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


answer : Json.Decode.Decoder a -> Json.Decode.Decoder (Answer a)
answer decoder =
    Json.Decode.oneOf
        [ Json.Decode.map Structured decoder
        , Json.Decode.map Prose Json.Decode.string
        , Json.Decode.map Prose (Json.Decode.field "messages" Json.Decode.string)
        , Json.Decode.map Prose (Json.Decode.field "results" Json.Decode.string)
        ]


messages : Json.Decode.Decoder (List Message)
messages =
    Json.Decode.field "messages"
        (Json.Decode.list
            (Json.Decode.map6 Message
                (Json.Decode.field "ts" Json.Decode.string)
                (Json.Decode.field "user" Json.Decode.string)
                (Json.Decode.oneOf [ Json.Decode.field "user_name" Json.Decode.string, Json.Decode.field "user" Json.Decode.string ])
                (Json.Decode.field "text" Json.Decode.string)
                (Json.Decode.oneOf
                    [ Json.Decode.field "reactions"
                        (Json.Decode.list (Json.Decode.map2 Reaction (Json.Decode.field "name" Json.Decode.string) (Json.Decode.field "count" Json.Decode.int)))
                    , Json.Decode.succeed []
                    ]
                )
                (Json.Decode.oneOf [ Json.Decode.field "reply_count" Json.Decode.int, Json.Decode.succeed 0 ])
            )
        )


person : Json.Decode.Decoder Person
person =
    Json.Decode.map8 Person
        (Json.Decode.field "id" Json.Decode.string)
        (Json.Decode.field "name" Json.Decode.string)
        (Json.Decode.field "real_name" Json.Decode.string)
        (Json.Decode.at [ "profile", "title" ] Json.Decode.string)
        (Json.Decode.at [ "profile", "email" ] Json.Decode.string)
        (Json.Decode.field "tz" Json.Decode.string)
        (Json.Decode.at [ "profile", "status_text" ] Json.Decode.string)
        (Json.Decode.field "is_bot"
            (Json.Decode.map
                (\bot ->
                    if bot then
                        App

                    else
                        Human
                )
                Json.Decode.bool
            )
        )


history : String -> Json.Encode.Value
history channel =
    Json.Encode.object [ ( "channel_id", Json.Encode.string channel ) ]


thread : String -> String -> Json.Encode.Value
thread channel ts =
    Json.Encode.object [ ( "channel_id", Json.Encode.string channel ), ( "message_ts", Json.Encode.string ts ) ]


listed : Model -> List Channel
listed model =
    case model.channels of
        Feed.Ready (Structured channels) ->
            channels

        _ ->
            []


current : Model -> Maybe Channel
current model =
    case model.main of
        InChannel id ->
            List.head (List.filter (\channel -> channel.id == id) (listed model))

        Team ->
            List.head (List.filter (\channel -> String.endsWith "-dev" channel.name) (listed model) ++ listed model)

        Found _ _ ->
            Nothing


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        ([ Slack.slackSearchChannelsFeed (Json.Encode.object [ ( "query", Json.Encode.string model.filter ) ]) GotChannels
         , Slack.slackSearchUsersFeed (Json.Encode.object [ ( "query", Json.Encode.string "" ) ]) GotPeople
         ]
            ++ (case model.main of
                    Found Everywhere query ->
                        [ Slack.slackSearchPublicAndPrivateFeed (Json.Encode.object [ ( "query", Json.Encode.string query ) ]) GotHits ]

                    Found PublicOnly query ->
                        [ Slack.slackSearchPublicFeed (Json.Encode.object [ ( "query", Json.Encode.string query ) ]) GotHits ]

                    _ ->
                        List.map (\channel -> Slack.slackReadChannelFeed (history channel.id) GotHistory) (List.filterMap identity [ current model ])
               )
            ++ (case model.side of
                    Thread channel ts ->
                        [ Slack.slackReadThreadFeed (thread channel ts) GotThread ]

                    Profile user ->
                        [ Slack.slackReadUserProfileFeed (Json.Encode.object [ ( "user_id", Json.Encode.string user ) ]) GotProfile ]

                    Closed ->
                        []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotChannels value ->
            ( { model
                | channels =
                    Feed.decode
                        (answer
                            (Json.Decode.field "channels"
                                (Json.Decode.list
                                    (Json.Decode.map5 Channel
                                        (Json.Decode.field "id" Json.Decode.string)
                                        (Json.Decode.field "name" Json.Decode.string)
                                        (Json.Decode.oneOf [ Json.Decode.field "topic" Json.Decode.string, Json.Decode.succeed "" ])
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
                        )
                        value
              }
            , Cmd.none
            )

        GotHistory value ->
            ( { model | history = Feed.decode (answer messages) value }, Cmd.none )

        GotThread value ->
            ( { model | thread = Feed.decode (answer messages) value }, Cmd.none )

        GotHits value ->
            ( { model
                | hits =
                    Feed.decode
                        (answer
                            (Json.Decode.field "messages"
                                (Json.Decode.list
                                    (Json.Decode.map6 Hit
                                        (Json.Decode.at [ "channel", "id" ] Json.Decode.string)
                                        (Json.Decode.at [ "channel", "name" ] Json.Decode.string)
                                        (Json.Decode.field "ts" Json.Decode.string)
                                        (Json.Decode.maybe (Json.Decode.field "thread_ts" Json.Decode.string))
                                        (Json.Decode.oneOf [ Json.Decode.field "user_name" Json.Decode.string, Json.Decode.field "user" Json.Decode.string ])
                                        (Json.Decode.field "text" Json.Decode.string)
                                    )
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotPeople value ->
            ( { model | people = Feed.decode (answer (Json.Decode.field "users" (Json.Decode.list person))) value }, Cmd.none )

        GotProfile value ->
            ( { model | profile = Feed.decode (answer (Json.Decode.field "user" person)) value }, Cmd.none )

        Filter text ->
            ( { model | filter = String.trim text }, Cmd.none )

        Open id ->
            ( { model | main = InChannel id, history = Feed.Waiting, seen = id :: model.seen }, Cmd.none )

        OpenThread channel ts ->
            ( { model | side = Thread channel ts, thread = Feed.Waiting }, Cmd.none )

        OpenProfile user ->
            ( { model | side = Profile user, profile = Feed.Waiting }, Cmd.none )

        CloseSide ->
            ( { model | side = Closed }, Cmd.none )

        Search query ->
            case String.trim query of
                "" ->
                    ( { model | main = Team }, Cmd.none )

                text ->
                    ( { model
                        | main =
                            Found
                                (case model.main of
                                    Found scope _ ->
                                        scope

                                    _ ->
                                        Everywhere
                                )
                                text
                        , hits = Feed.Waiting
                      }
                    , Cmd.none
                    )

        Scoped label ->
            case model.main of
                Found _ query ->
                    ( { model
                        | main =
                            Found
                                (if label == "Public channels" then
                                    PublicOnly

                                 else
                                    Everywhere
                                )
                                query
                        , hits = Feed.Waiting
                      }
                    , Cmd.none
                    )

                _ ->
                    ( model, Cmd.none )

        Broadcasting switch ->
            ( { model
                | broadcast =
                    case switch of
                        Widget.On ->
                            AlsoChannel

                        Widget.Off ->
                            ThreadOnly
              }
            , Cmd.none
            )

        Send target text ->
            case String.trim text of
                "" ->
                    ( model, Cmd.none )

                body ->
                    ( { model | outbox = Sending target body }
                    , Live.attempt (Sent target)
                        (Slack.slackSendMessage
                            (Json.Encode.object
                                (case target of
                                    ToChannel channel ->
                                        [ ( "channel_id", Json.Encode.string channel ), ( "message", Json.Encode.string body ) ]

                                    ToThread channel ts ThreadOnly ->
                                        [ ( "channel_id", Json.Encode.string channel ), ( "message", Json.Encode.string body ), ( "thread_ts", Json.Encode.string ts ) ]

                                    ToThread channel ts AlsoChannel ->
                                        [ ( "channel_id", Json.Encode.string channel )
                                        , ( "message", Json.Encode.string body )
                                        , ( "thread_ts", Json.Encode.string ts )
                                        , ( "reply_broadcast", Json.Encode.bool True )
                                        ]
                                )
                            )
                        )
                    )

        Sent target (Ok _) ->
            ( { model | outbox = Idle }
            , case target of
                ToChannel channel ->
                    Live.attempt (Reread target) (Slack.slackReadChannel (history channel))

                ToThread channel ts _ ->
                    Live.attempt (Reread target) (Slack.slackReadThread (thread channel ts))
            )

        Sent target (Err error) ->
            ( { model | outbox = Refused target error }, Cmd.none )

        Reread (ToChannel _) (Ok value) ->
            ( { model | history = Feed.decode (answer messages) value }, Cmd.none )

        Reread (ToThread _ _ _) (Ok value) ->
            ( { model | thread = Feed.decode (answer messages) value }, Cmd.none )

        Reread _ (Err _) ->
            ( model, Cmd.none )


clock : String -> String
clock ts =
    let
        seconds =
            Maybe.withDefault 0 (String.toInt (Maybe.withDefault "" (List.head (String.split "." ts))))

        two n =
            String.padLeft 2 '0' (String.fromInt n)
    in
    two (modBy 24 (seconds // 3600)) ++ ":" ++ two (modBy 60 (seconds // 60))


emoji : String -> String
emoji name =
    case name of
        "+1" ->
            "👍"

        "eyes" ->
            "👀"

        "pray" ->
            "🙏"

        "fire" ->
            "🔥"

        "grimacing" ->
            "😬"

        "ok_hand" ->
            "👌"

        "white_check_mark" ->
            "✅"

        "tada" ->
            "🎉"

        "heart" ->
            "❤️"

        other ->
            ":" ++ other ++ ":"


view : Model -> Widget.Widget Msg
view model =
    let
        shown draw feed =
            case feed of
                Feed.Waiting ->
                    Widget.skeleton 4

                Feed.Ready (Structured data) ->
                    draw data

                Feed.Ready (Prose text) ->
                    Widget.text text

                Feed.Refused error ->
                    Widget.notification Widget.Error "Slack refused" (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error "Could not read Slack's answer" report

        channel =
            current model

        refusal target =
            case model.outbox of
                Sending sent body ->
                    if sent == target then
                        [ Widget.loading Widget.Active ("Sending: " ++ body) ]

                    else
                        []

                Refused sent error ->
                    if sent == target then
                        [ Widget.notification Widget.Error "Not sent" error ]

                    else
                        []

                Idle ->
                    []

        bubble inThread one =
            Widget.line
                [ Widget.avatar one.author
                , Widget.column
                    [ Widget.line [ Widget.link one.author (OpenProfile one.user), Widget.muted (clock one.ts) ]
                    , Widget.text one.text
                    , Widget.line
                        (List.map (\reaction -> Widget.tag Widget.WarmGray (emoji reaction.name ++ " " ++ String.fromInt reaction.count)) one.reactions
                            ++ (case ( inThread, channel, one.replies ) of
                                    ( Nothing, Just here, count ) ->
                                        if count > 0 then
                                            [ Widget.link
                                                (String.fromInt count
                                                    ++ (if count == 1 then
                                                            " reply"

                                                        else
                                                            " replies"
                                                       )
                                                )
                                                (OpenThread here.id one.ts)
                                            ]

                                        else
                                            [ Widget.link "Reply in thread" (OpenThread here.id one.ts) ]

                                    _ ->
                                        []
                               )
                        )
                    ]
                ]

        sidebar =
            Widget.card "Channels"
                (Widget.column
                    [ Widget.search "Find a channel" Filter
                    , shown
                        (\channels ->
                            Widget.structuredList []
                                (List.map
                                    (\one ->
                                        [ Widget.link ("#" ++ one.name) (Open one.id)
                                        , Widget.line
                                            ((case one.visibility of
                                                Private ->
                                                    [ Widget.tag Widget.Gray "private" ]

                                                Public ->
                                                    []
                                             )
                                                ++ (if one.unread > 0 && not (List.member one.id model.seen) then
                                                        [ Widget.tag Widget.Magenta (String.fromInt one.unread ++ " new") ]

                                                    else
                                                        []
                                                   )
                                            )
                                        ]
                                    )
                                    channels
                                )
                        )
                        model.channels
                    , Widget.label "People"
                    , shown
                        (\people ->
                            Widget.structuredList []
                                (List.map
                                    (\one ->
                                        [ Widget.link one.name (OpenProfile one.id)
                                        , case one.kind of
                                            App ->
                                                Widget.tag Widget.CoolGray "app"

                                            Human ->
                                                Widget.muted one.title
                                        ]
                                    )
                                    people
                                )
                        )
                        model.people
                    ]
                )
                []

        conversation =
            case ( model.main, channel ) of
                ( Found scope query, _ ) ->
                    Widget.card ("Results for “" ++ query ++ "”")
                        (Widget.column
                            [ Widget.radio "Search in"
                                [ "All conversations", "Public channels" ]
                                (case scope of
                                    Everywhere ->
                                        "All conversations"

                                    PublicOnly ->
                                        "Public channels"
                                )
                                Scoped
                            , shown
                                (\hits ->
                                    case hits of
                                        [] ->
                                            Widget.emptyState Widget.NotFound "No messages match" "Try other words, in:#channel or from:@person" []

                                        _ ->
                                            Widget.structuredList [ "Channel", "From", "Message", "" ]
                                                (List.map
                                                    (\hit ->
                                                        [ Widget.link ("#" ++ hit.channelName) (Open hit.channel)
                                                        , Widget.column [ Widget.text hit.author, Widget.muted (clock hit.ts) ]
                                                        , Widget.text hit.text
                                                        , Widget.link "View in thread" (OpenThread hit.channel (Maybe.withDefault hit.ts hit.thread))
                                                        ]
                                                    )
                                                    hits
                                                )
                                )
                                model.hits
                            ]
                        )
                        [ Widget.link "Back to channels" (Search "") ]

                ( _, Just here ) ->
                    Widget.card ("#" ++ here.name)
                        (Widget.column
                            ([ Widget.muted here.topic
                             , shown
                                (\list ->
                                    case list of
                                        [] ->
                                            Widget.emptyState Widget.NoData "Nothing here yet" "Be the first to write in this channel" []

                                        _ ->
                                            Widget.list "" (List.map (bubble Nothing) (List.reverse list))
                                )
                                model.history
                             ]
                                ++ refusal (ToChannel here.id)
                                ++ [ Widget.field ("Message #" ++ here.name) (Send (ToChannel here.id)) ]
                            )
                        )
                        []

                ( _, Nothing ) ->
                    Widget.card "Slack" (shown (\_ -> Widget.emptyState Widget.NoData "No channels" "Join a channel in Slack to see it here" []) model.channels) []

        side =
            case model.side of
                Closed ->
                    Nothing

                Thread channelId ts ->
                    let
                        name =
                            Maybe.withDefault channelId (Maybe.map (\one -> "#" ++ one.name) (List.head (List.filter (\one -> one.id == channelId) (listed model))))

                        target =
                            ToThread channelId ts model.broadcast
                    in
                    Just
                        (Widget.card ("Thread · " ++ name)
                            (Widget.column
                                ([ shown
                                    (\list ->
                                        case list of
                                            parent :: replies ->
                                                Widget.column
                                                    [ bubble (Just ts) parent
                                                    , Widget.label
                                                        (String.fromInt (List.length replies)
                                                            ++ (if List.length replies == 1 then
                                                                    " reply"

                                                                else
                                                                    " replies"
                                                               )
                                                        )
                                                    , Widget.list "" (List.map (bubble (Just ts)) replies)
                                                    ]

                                            [] ->
                                                Widget.emptyState Widget.NotFound "Thread not found" "The message may have been deleted" []
                                    )
                                    model.thread
                                 ]
                                    ++ refusal (ToThread channelId ts ThreadOnly)
                                    ++ refusal (ToThread channelId ts AlsoChannel)
                                    ++ [ Widget.field "Reply…" (Send target)
                                       , Widget.checkbox ("Also send to " ++ name)
                                            (case model.broadcast of
                                                AlsoChannel ->
                                                    Widget.On

                                                ThreadOnly ->
                                                    Widget.Off
                                            )
                                            Broadcasting
                                       , Widget.muted "Reactions are shown as Slack sends them: Slack's MCP server has no tool to add one."
                                       ]
                                )
                            )
                            [ Widget.link "Close" CloseSide ]
                        )

                Profile _ ->
                    Just
                        (Widget.card "Profile"
                            (shown
                                (\one ->
                                    Widget.column
                                        [ Widget.line [ Widget.avatar one.name, Widget.column [ Widget.heading one.name, Widget.muted one.title ] ]
                                        , Widget.keyValue
                                            ([ ( "Handle", "@" ++ one.handle ), ( "Time zone", one.tz ) ]
                                                ++ (if one.email == "" then
                                                        []

                                                    else
                                                        [ ( "Email", one.email ) ]
                                                   )
                                                ++ (if one.status == "" then
                                                        []

                                                    else
                                                        [ ( "Status", one.status ) ]
                                                   )
                                            )
                                        , Widget.link ("Messages from @" ++ one.handle) (Search ("from:@" ++ one.handle))
                                        ]
                                )
                                model.profile
                            )
                            [ Widget.link "Close" CloseSide ]
                        )

        unread =
            List.sum (List.map .unread (List.filter (\one -> not (List.member one.id model.seen)) (listed model)))
    in
    Widget.screen "Slack"
        (Widget.page
            { title = "Slack"
            , subtitle =
                Maybe.withDefault "Channels, threads and people"
                    (Maybe.map (\here -> "#" ++ here.name ++ " · " ++ here.topic) channel)
            , actions = []
            , body =
                Widget.column
                    [ Widget.toolbar
                        [ Widget.search "Search messages: words, in:#channel, from:@person" Search
                        , Widget.tag Widget.Magenta (String.fromInt unread ++ " unread")
                        ]
                    , Widget.grid
                        (case side of
                            Nothing ->
                                [ ( 4, sidebar ), ( 12, conversation ) ]

                            Just pane ->
                                [ ( 4, sidebar ), ( 7, conversation ), ( 5, pane ) ]
                        )
                    ]
            }
        )
