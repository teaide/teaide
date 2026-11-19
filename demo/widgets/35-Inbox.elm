module Inbox exposing (main)

import Dict exposing (Dict)
import Gmail
import Intercom
import Json.Decode
import Json.Encode
import Live
import Telegram
import Widget
import Zendesk


type Feed a
    = Waiting
    | Ready a
    | Broken String


type Source
    = Mail
    | Support
    | AppChat
    | Messenger


type Attention
    = Fresh
    | Seen


type alias Item =
    { source : Source
    , day : String
    , time : String
    , who : String
    , title : String
    , detail : String
    , attention : Attention
    , note : String
    }


type alias Chat =
    { id : Int, title : String, unread : Int }


type alias Model =
    { mail : Feed (List Item)
    , tickets : Feed (List Item)
    , conversations : Feed (List Item)
    , chats : Feed (List Chat)
    , chatter : Dict Int (List Item)
    }


type Msg
    = GotMail Json.Decode.Value
    | GotTickets Json.Decode.Value
    | GotConversations Json.Decode.Value
    | GotChats Json.Decode.Value
    | GotChatter Chat Json.Decode.Value


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { mail = Waiting, tickets = Waiting, conversations = Waiting, chats = Waiting, chatter = Dict.empty }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    ([ Gmail.searchThreadsFeed (Json.Encode.object [ ( "query", Json.Encode.string "in:inbox" ) ]) GotMail
                     , Zendesk.getTicketsFeed (Json.Encode.object []) GotTickets
                     , Intercom.searchConversationsFeed (Json.Encode.object []) GotConversations
                     , Telegram.getChatsFeed (Json.Encode.object []) GotChats
                     ]
                        ++ List.map
                            (\chat ->
                                Telegram.getMessagesFeed
                                    (Json.Encode.object [ ( "chat_id", Json.Encode.int chat.id ), ( "limit", Json.Encode.int 2 ) ])
                                    (GotChatter chat)
                            )
                            (listed model.chats)
                    )
        }


listed : Feed (List a) -> List a
listed feed =
    case feed of
        Ready list ->
            list

        _ ->
            []


received : String -> Json.Decode.Decoder a -> Json.Decode.Value -> Feed (List a)
received name decoder value =
    case Json.Decode.decodeValue (Json.Decode.field name (Json.Decode.list decoder)) value of
        Ok data ->
            Ready data

        Err error ->
            Broken (Json.Decode.errorToString error)


text : String -> Json.Decode.Decoder String
text name =
    Json.Decode.field name Json.Decode.string


stamp : String -> Json.Decode.Decoder ( String, String )
stamp name =
    Json.Decode.map (\value -> ( String.left 10 value, String.slice 11 16 value )) (text name)


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotMail value ->
            ( { model
                | mail =
                    received "threads"
                        (Json.Decode.andThen
                            (\messages -> Maybe.withDefault (Json.Decode.fail "a thread without messages") (Maybe.map Json.Decode.succeed (List.head (List.reverse messages))))
                            (Json.Decode.field "messages" (Json.Decode.list (Json.Decode.map5
                            (\( day, time ) from subject snippet labels ->
                                { source = Mail
                                , day = day
                                , time = time
                                , who = Maybe.withDefault from (List.head (String.split " <" from))
                                , title = subject
                                , detail = snippet
                                , attention =
                                    if List.member "UNREAD" labels then
                                        Fresh

                                    else
                                        Seen
                                , note =
                                    if List.member "UNREAD" labels then
                                        "new"

                                    else
                                        "read"
                                }
                            )
                            (stamp "date")
                            (text "sender")
                            (text "subject")
                            (text "snippet")
                            (Json.Decode.field "labelIds" (Json.Decode.list Json.Decode.string))
                        )))
                        )
                        value
              }
            , Cmd.none
            )

        GotTickets value ->
            ( { model
                | tickets =
                    received "tickets"
                        (Json.Decode.map6
                            (\( day, time ) subject status priority requester jira ->
                                { source = Support
                                , day = day
                                , time = time
                                , who = requester
                                , title = subject
                                , detail =
                                    priority
                                        ++ (if String.isEmpty jira then
                                                ""

                                            else
                                                " · " ++ jira
                                           )
                                , attention =
                                    if List.member status [ "New", "Open" ] then
                                        Fresh

                                    else
                                        Seen
                                , note = status
                                }
                            )
                            (stamp "created_at")
                            (text "subject")
                            (text "status")
                            (text "priority")
                            (text "requester")
                            (text "jira")
                        )
                        value
              }
            , Cmd.none
            )

        GotConversations value ->
            ( { model
                | conversations =
                    received "conversations"
                        (Json.Decode.map5
                            (\( day, time ) contact title state last ->
                                { source = AppChat
                                , day = day
                                , time = time
                                , who = contact
                                , title = title
                                , detail = last
                                , attention =
                                    if state == "open" then
                                        Fresh

                                    else
                                        Seen
                                , note =
                                    case state of
                                        "open" ->
                                            "open"

                                        "snoozed" ->
                                            "snoozed"

                                        _ ->
                                            "closed"
                                }
                            )
                            (stamp "updated_at")
                            (text "contact")
                            (text "title")
                            (text "state")
                            (text "last_message")
                        )
                        value
              }
            , Cmd.none
            )

        GotChats value ->
            ( { model
                | chats =
                    received "chats"
                        (Json.Decode.map3 Chat (Json.Decode.field "id" Json.Decode.int) (text "title") (Json.Decode.field "unread" Json.Decode.int))
                        value
              }
            , Cmd.none
            )

        GotChatter chat value ->
            ( { model
                | chatter =
                    Dict.insert chat.id
                        (listed
                            (received "messages"
                                (Json.Decode.map3
                                    (\from body time ->
                                        { source = Messenger
                                        , day = ""
                                        , time = time
                                        , who = from
                                        , title = chat.title
                                        , detail = body
                                        , attention =
                                            if chat.unread > 0 then
                                                Fresh

                                            else
                                                Seen
                                        , note = String.fromInt chat.unread ++ " unread"
                                        }
                                    )
                                    (text "from")
                                    (text "text")
                                    (text "date")
                                )
                                value
                            )
                        )
                        model.chatter
              }
            , Cmd.none
            )


view : Model -> Widget.Widget Msg
view model =
    let
        dated =
            listed model.mail ++ listed model.tickets ++ listed model.conversations

        today =
            Maybe.withDefault "" (List.maximum (List.map .day dated))

        everything =
            List.reverse
                (List.sortBy (\item -> item.day ++ " " ++ item.time)
                    (dated ++ List.map (\item -> { item | day = today }) (List.concat (Dict.values model.chatter)))
                )

        badge source =
            case source of
                Mail ->
                    Widget.tag Widget.Red "Gmail"

                Support ->
                    Widget.tag Widget.Green "Zendesk"

                AppChat ->
                    Widget.tag Widget.Blue "Intercom"

                Messenger ->
                    Widget.tag Widget.Cyan "Telegram"

        when item =
            if item.day == today then
                item.time

            else
                String.slice 8 10 item.day ++ "." ++ String.slice 5 7 item.day ++ " " ++ item.time

        row item =
            [ badge item.source
            , Widget.muted (when item)
            , Widget.text item.who
            , Widget.column [ Widget.text item.title, Widget.muted item.detail ]
            , case item.attention of
                Fresh ->
                    Widget.tag Widget.Magenta item.note

                Seen ->
                    Widget.tag Widget.CoolGray item.note
            ]

        table items =
            if List.isEmpty items then
                Widget.muted "Empty"

            else
                Widget.table [ "", "When", "From", "Subject", "" ] (List.map row items)

        only source =
            List.filter (\item -> item.source == source) everything

        fresh =
            List.filter (\item -> item.attention == Fresh) everything

        state name feed =
            case feed of
                Waiting ->
                    [ Widget.loading Widget.Active name ]

                Ready _ ->
                    []

                Broken error ->
                    [ Widget.notification Widget.Error (name ++ " did not respond") error ]

        counted name items =
            ( name ++ " · " ++ String.fromInt (List.length items), table items )
    in
    Widget.panel "Inbox"
        (state "Gmail" model.mail
            ++ state "Zendesk" model.tickets
            ++ state "Intercom" model.conversations
            ++ state "Telegram" model.chats
            ++ [ Widget.tabs
                    [ counted "Needs reply" fresh
                    , counted "All" everything
                    , counted "Gmail" (only Mail)
                    , counted "Zendesk" (only Support)
                    , counted "Intercom" (only AppChat)
                    , counted "Telegram" (only Messenger)
                    ]
               ]
        )
