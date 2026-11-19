module GmailInbox exposing (main)

import Feed
import Gmail
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Label =
    { id : String, name : String, total : Int, unread : Int }


type alias Message =
    { id : String, sender : String, to : List String, subject : String, date : String, body : String, labels : List String }


type alias Thread =
    { id : String, messages : List Message }


type alias Draft =
    { id : String, to : List String, subject : String, body : String }


{-| Which threads the list shows: a label's, a search's, or the saved drafts.
-}
type Listing
    = Labelled String
    | Searching String
    | Drafts


{-| What the reading pane shows.
-}
type Pane
    = Empty
    | Reading String
    | Composing { to : String, subject : String, body : String }


{-| A relabelling of a thread: Gmail stars, archives and marks read by labels.
-}
type Change
    = Add String String
    | Remove String String


{-| The last change or draft and how it ended.
-}
type Outcome
    = Quiet
    | Working String
    | Done String
    | Refused String String


type alias Model =
    { labels : Feed.Feed (List Label)
    , listing : Listing
    , threads : Feed.Feed (List Thread)
    , drafts : Feed.Feed (List Draft)
    , thread : Feed.Feed Thread
    , pane : Pane
    , outcome : Outcome
    }


type Msg
    = GotLabels Json.Decode.Value
    | GotThreads Json.Decode.Value
    | GotDrafts Json.Decode.Value
    | GotThread Json.Decode.Value
    | Pick String
    | ShowDrafts
    | Find String
    | Open String
    | Compose
    | To String
    | Subject String
    | Body String
    | SaveDraft
    | Reply String String
    | Relabel Change
    | Ran String (Result String Json.Decode.Value)
    | Reread (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { labels = Feed.Waiting, listing = Labelled "INBOX", threads = Feed.Waiting, drafts = Feed.Waiting, thread = Feed.Waiting, pane = Empty, outcome = Quiet }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


thread : Json.Decode.Decoder Thread
thread =
    Json.Decode.map2 Thread
        (Json.Decode.field "id" Json.Decode.string)
        (Json.Decode.field "messages"
            (Json.Decode.list
                (Json.Decode.map7 Message
                    (Json.Decode.field "id" Json.Decode.string)
                    (Json.Decode.oneOf [ Json.Decode.field "sender" Json.Decode.string, Json.Decode.succeed "" ])
                    (Json.Decode.oneOf [ Json.Decode.field "toRecipients" (Json.Decode.list Json.Decode.string), Json.Decode.succeed [] ])
                    (Json.Decode.oneOf [ Json.Decode.field "subject" Json.Decode.string, Json.Decode.succeed "" ])
                    (Json.Decode.oneOf [ Json.Decode.field "date" Json.Decode.string, Json.Decode.succeed "" ])
                    (Json.Decode.oneOf [ Json.Decode.field "plaintextBody" Json.Decode.string, Json.Decode.field "snippet" Json.Decode.string, Json.Decode.succeed "" ])
                    (Json.Decode.oneOf [ Json.Decode.field "labelIds" (Json.Decode.list Json.Decode.string), Json.Decode.succeed [] ])
                )
            )
        )


query : Listing -> Json.Encode.Value
query listing =
    Json.Encode.object
        [ ( "query"
          , Json.Encode.string
                (case listing of
                    Labelled id ->
                        "label:" ++ id

                    Searching words ->
                        words

                    Drafts ->
                        "in:drafts"
                )
          )
        ]


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        ([ Gmail.listLabelsFeed (Json.Encode.object []) GotLabels
         , case model.listing of
            Drafts ->
                Gmail.listDraftsFeed (Json.Encode.object []) GotDrafts

            listing ->
                Gmail.searchThreadsFeed (query listing) GotThreads
         ]
            ++ (case model.pane of
                    Reading id ->
                        [ Gmail.getThreadFeed (Json.Encode.object [ ( "threadId", Json.Encode.string id ) ]) GotThread ]

                    _ ->
                        []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        ran what task =
            ( { model | outcome = Working what }, Live.attempt (Ran what) task )
    in
    case msg of
        GotLabels value ->
            ( { model
                | labels =
                    Feed.decode
                        (Json.Decode.field "labels"
                            (Json.Decode.list
                                (Json.Decode.map4 Label
                                    (Json.Decode.field "labelId" Json.Decode.string)
                                    (Json.Decode.field "name" Json.Decode.string)
                                    (Json.Decode.oneOf [ Json.Decode.field "threadsTotal" Json.Decode.int, Json.Decode.succeed 0 ])
                                    (Json.Decode.oneOf [ Json.Decode.field "threadsUnread" Json.Decode.int, Json.Decode.succeed 0 ])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotThreads value ->
            ( { model | threads = Feed.decode (Json.Decode.field "threads" (Json.Decode.list thread)) value }, Cmd.none )

        GotDrafts value ->
            ( { model
                | drafts =
                    Feed.decode
                        (Json.Decode.field "drafts"
                            (Json.Decode.list
                                (Json.Decode.map4 Draft
                                    (Json.Decode.field "id" Json.Decode.string)
                                    (Json.Decode.oneOf [ Json.Decode.field "toRecipients" (Json.Decode.list Json.Decode.string), Json.Decode.succeed [] ])
                                    (Json.Decode.oneOf [ Json.Decode.field "subject" Json.Decode.string, Json.Decode.succeed "" ])
                                    (Json.Decode.oneOf [ Json.Decode.field "plaintextBody" Json.Decode.string, Json.Decode.succeed "" ])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotThread value ->
            ( { model | thread = Feed.decode thread value }, Cmd.none )

        Pick id ->
            ( { model | listing = Labelled id, threads = Feed.Waiting }, Cmd.none )

        ShowDrafts ->
            ( { model | listing = Drafts, drafts = Feed.Waiting }, Cmd.none )

        Find words ->
            case String.trim words of
                "" ->
                    ( { model | listing = Labelled "INBOX", threads = Feed.Waiting }, Cmd.none )

                text ->
                    ( { model | listing = Searching text, threads = Feed.Waiting }, Cmd.none )

        Open id ->
            ( { model | pane = Reading id, thread = Feed.Waiting }, Cmd.none )

        Compose ->
            ( { model | pane = Composing { to = "", subject = "", body = "" } }, Cmd.none )

        To to ->
            case model.pane of
                Composing draft ->
                    ( { model | pane = Composing { draft | to = to } }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        Subject subject ->
            case model.pane of
                Composing draft ->
                    ( { model | pane = Composing { draft | subject = subject } }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        Body body ->
            case model.pane of
                Composing draft ->
                    ( { model | pane = Composing { draft | body = body } }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        SaveDraft ->
            case model.pane of
                Composing draft ->
                    ran ("Draft to " ++ draft.to)
                        (Gmail.createDraft
                            (Json.Encode.object
                                [ ( "to", Json.Encode.list Json.Encode.string (List.filter (\one -> one /= "") (List.map String.trim (String.split "," draft.to))) )
                                , ( "subject", Json.Encode.string draft.subject )
                                , ( "body", Json.Encode.string draft.body )
                                ]
                            )
                        )

                _ ->
                    ( model, Cmd.none )

        Reply message body ->
            case String.trim body of
                "" ->
                    ( model, Cmd.none )

                text ->
                    ran "Reply draft"
                        (Gmail.createDraft (Json.Encode.object [ ( "replyToMessageId", Json.Encode.string message ), ( "body", Json.Encode.string text ) ]))

        Relabel change ->
            let
                arguments id label =
                    Json.Encode.object [ ( "threadId", Json.Encode.string id ), ( "labelIds", Json.Encode.list Json.Encode.string [ label ] ) ]
            in
            case change of
                Add id label ->
                    ran ("Add " ++ label) (Gmail.labelThread (arguments id label))

                Remove id label ->
                    ran ("Remove " ++ label) (Gmail.unlabelThread (arguments id label))

        Ran what (Ok _) ->
            case model.pane of
                Reading id ->
                    ( { model | outcome = Done what }, Live.attempt Reread (Gmail.getThread (Json.Encode.object [ ( "threadId", Json.Encode.string id ) ])) )

                Composing _ ->
                    ( { model | outcome = Done what, pane = Empty, listing = Drafts, drafts = Feed.Waiting }, Cmd.none )

                Empty ->
                    ( { model | outcome = Done what }, Cmd.none )

        Ran what (Err error) ->
            ( { model | outcome = Refused what error }, Cmd.none )

        Reread (Ok value) ->
            ( { model | thread = Feed.decode thread value }, Cmd.none )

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
                    Widget.notification Widget.Error "Gmail refused" (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error "Could not read Gmail's answer" report

        name sender =
            Maybe.withDefault sender (List.head (String.split " <" sender))

        has label one =
            List.any (\message -> List.member label message.labels) one.messages

        row one =
            Maybe.withDefault []
                (Maybe.map
                    (\last ->
                        [ Widget.column
                            [ Widget.line
                                ((if has "UNREAD" one then
                                    [ Widget.tag Widget.Blue "new" ]

                                  else
                                    []
                                 )
                                    ++ (if has "STARRED" one then
                                            [ Widget.tag Widget.Magenta "starred" ]

                                        else
                                            []
                                       )
                                    ++ [ Widget.text (name last.sender)
                                       , Widget.muted
                                            (if List.length one.messages > 1 then
                                                String.fromInt (List.length one.messages) ++ " messages"

                                             else
                                                ""
                                            )
                                       ]
                                )
                            , Widget.link last.subject (Open one.id)
                            ]
                        , Widget.muted (String.replace "T" " " (String.left 16 last.date))
                        ]
                    )
                    (List.head (List.reverse one.messages))
                )

        outcome =
            case model.outcome of
                Quiet ->
                    []

                Working what ->
                    [ Widget.loading Widget.Active what ]

                Done what ->
                    [ Widget.notification Widget.Success "Gmail" (what ++ ": done") ]

                Refused what error ->
                    [ Widget.notification Widget.Error (what ++ ": not done") error ]

        list =
            case model.listing of
                Drafts ->
                    shown
                        (\drafts ->
                            case drafts of
                                [] ->
                                    Widget.emptyState Widget.NoData "No drafts" "Compose a message or reply to a thread" []

                                _ ->
                                    Widget.structuredList [ "To", "Draft" ]
                                        (List.map
                                            (\draft -> [ Widget.text (String.join ", " (List.map name draft.to)), Widget.column [ Widget.label draft.subject, Widget.muted draft.body ] ])
                                            drafts
                                        )
                        )
                        model.drafts

                _ ->
                    shown
                        (\threads ->
                            case threads of
                                [] ->
                                    Widget.emptyState Widget.NoData "No conversations" "Nothing has this label or matches the search" []

                                _ ->
                                    Widget.structuredList [] (List.map row threads)
                        )
                        model.threads

        pane =
            case model.pane of
                Empty ->
                    Widget.emptyState Widget.NoData "Pick a conversation" "It opens here with its replies" []

                Composing _ ->
                    Widget.card "New message"
                        (Widget.form
                            [ Widget.textInput "To" "name@example.com, …" To
                            , Widget.textInput "Subject" "Subject" Subject
                            , Widget.textInput "Message" "Write the message" Body
                            ]
                            "Save draft"
                            SaveDraft
                        )
                        [ Widget.muted "Google's Gmail MCP server saves drafts; it has no tool that sends. Send the draft from Gmail." ]

                Reading id ->
                    shown
                        (\one ->
                            Widget.card (Maybe.withDefault "" (Maybe.map .subject (List.head one.messages)))
                            (Widget.column
                                [ Widget.toolbar
                                    [ if has "STARRED" one then
                                        Widget.tonedButton Widget.Normal "Unstar" (Relabel (Remove id "STARRED"))

                                      else
                                        Widget.tonedButton Widget.Normal "Star" (Relabel (Add id "STARRED"))
                                    , if has "UNREAD" one then
                                        Widget.tonedButton Widget.Normal "Mark read" (Relabel (Remove id "UNREAD"))

                                      else
                                        Widget.tonedButton Widget.Normal "Mark unread" (Relabel (Add id "UNREAD"))
                                    , if has "INBOX" one then
                                        Widget.tonedButton Widget.Normal "Archive" (Relabel (Remove id "INBOX"))

                                      else
                                        Widget.tonedButton Widget.Normal "Move to inbox" (Relabel (Add id "INBOX"))
                                    ]
                                , Widget.list ""
                                    (List.map
                                        (\message ->
                                            Widget.line
                                                [ Widget.avatar (name message.sender)
                                                , Widget.column
                                                    [ Widget.line [ Widget.toned Widget.Accent (name message.sender), Widget.muted (String.replace "T" " " (String.left 16 message.date)) ]
                                                    , Widget.muted ("to " ++ String.join ", " message.to)
                                                    , Widget.text message.body
                                                    ]
                                                ]
                                        )
                                        one.messages
                                    )
                                , Maybe.withDefault Widget.none
                                    (Maybe.map (\last -> Widget.field ("Reply to " ++ name last.sender ++ " (saved as a draft)") (Reply last.id)) (List.head (List.reverse one.messages)))
                                ]
                            )
                            []
                        )
                        model.thread
    in
    Widget.panel "Gmail"
        [ Widget.toolbar [ Widget.search "Search mail: words, from:, subject:, is:unread" Find, Widget.button "Compose" Compose ]
        , Widget.column outcome
        , Widget.grid
            [ ( 3
              , shown
                    (\labels ->
                        Widget.structuredList []
                            (List.map
                                (\label ->
                                    [ if label.id == "DRAFT" then
                                        Widget.link label.name ShowDrafts

                                      else
                                        Widget.link label.name (Pick label.id)
                                    , if label.unread > 0 then
                                        Widget.tag Widget.Blue (String.fromInt label.unread)

                                      else
                                        Widget.muted (String.fromInt label.total)
                                    ]
                                )
                                labels
                            )
                    )
                    model.labels
              )
            , ( 6, list )
            , ( 7, pane )
            ]
        ]
