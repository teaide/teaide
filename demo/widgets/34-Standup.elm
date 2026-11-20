module Standup exposing (main)

import Calendar
import Github
import Jira
import Json.Decode
import Json.Encode
import Live
import Miro
import Slack
import Widget


type Feed a
    = Waiting
    | Ready a
    | Broken String


type Outbox
    = Quiet
    | Posting
    | Posted
    | Rejected String


type alias Named =
    { id : String, name : String }


type alias Message =
    { ts : String, user : String, text : String }


type alias Issue =
    { key : String, kind : String, summary : String, status : String, assignee : String, priority : String }


type alias Sticky =
    { id : String, kind : String, text : String, parent : String }


type alias Event =
    { start : String, end : String, title : String, attendees : String, place : String }


type alias Pull =
    { number : Int, title : String, author : String, state : String }


type alias Model =
    { channels : Feed (List Named)
    , boards : Feed (List Named)
    , messages : Feed (List Message)
    , issues : Feed (List Issue)
    , sites : List String
    , stickies : Feed (List Sticky)
    , events : Feed (List Event)
    , pulls : Feed (List Pull)
    , failing : List Int
    , outbox : Outbox
    }


type Msg
    = GotChannels Json.Decode.Value
    | GotBoards Json.Decode.Value
    | GotMessages Json.Decode.Value
    | GotSites Json.Decode.Value
    | GotIssues Json.Decode.Value
    | GotStickies Json.Decode.Value
    | GotEvents Json.Decode.Value
    | GotPulls Json.Decode.Value
    | GotFailing Json.Decode.Value
    | Share String
    | Shared (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { channels = Waiting, boards = Waiting, messages = Waiting, issues = Waiting, sites = [], stickies = Waiting, events = Waiting, pulls = Waiting, failing = [], outbox = Quiet }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    ([ Slack.slackSearchChannelsFeed (Json.Encode.object [ ( "query", Json.Encode.string "" ) ]) GotChannels
                     , Miro.boardListFeed (Json.Encode.object []) GotBoards
                     , Jira.getAccessibleAtlassianResourcesFeed (Json.Encode.object []) GotSites
                     , Calendar.listEventsFeed (Json.Encode.object []) GotEvents
                     , Github.searchPullRequestsFeed (Json.Encode.object [ ( "query", Json.Encode.string "is:pr is:open" ) ]) GotPulls
                     , Github.searchPullRequestsFeed (Json.Encode.object [ ( "query", Json.Encode.string "is:pr is:open status:failure" ) ]) GotFailing
                     ]
                        ++ List.map (\channel -> Slack.slackReadChannelFeed (Json.Encode.object [ ( "channel_id", Json.Encode.string channel.id ) ]) GotMessages)
                            (List.filterMap identity [ development model ])
                        ++ List.map
                            (\cloud ->
                                Jira.searchJiraIssuesUsingJqlFeed
                                    (Json.Encode.object
                                        [ ( "cloudId", Json.Encode.string cloud )
                                        , ( "jql", Json.Encode.string "sprint in openSprints() AND sprint not in futureSprints() ORDER BY rank" )
                                        , ( "fields", Json.Encode.list Json.Encode.string [ "summary", "status", "issuetype", "priority", "assignee", "customfield_10016" ] )
                                        , ( "maxResults", Json.Encode.int 100 )
                                        ]
                                    )
                                    GotIssues
                            )
                            (List.take 1 model.sites)
                        ++ List.map (\board -> Miro.boardListItemsFeed (Json.Encode.object [ ( "board_id", Json.Encode.string board.id ) ]) GotStickies)
                            (List.filterMap identity [ retro model ])
                    )
        }


first : (Named -> Bool) -> Feed (List Named) -> Maybe Named
first wanted feed =
    case feed of
        Ready list ->
            List.head (List.filter wanted list ++ list)

        _ ->
            Nothing


development : Model -> Maybe Named
development model =
    first (\channel -> String.endsWith "-dev" channel.name) model.channels


retro : Model -> Maybe Named
retro model =
    first (\board -> String.contains "retro" (String.toLower board.name)) model.boards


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


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotChannels value ->
            ( { model | channels = received "channels" (Json.Decode.map2 Named (text "id") (text "name")) value }, Cmd.none )

        GotBoards value ->
            ( { model | boards = received "boards" (Json.Decode.map2 Named (text "id") (text "name")) value }, Cmd.none )

        GotMessages value ->
            ( { model
                | messages =
                    received "messages"
                        (Json.Decode.map3 Message
                            (Json.Decode.map
                                (\ts ->
                                    let
                                        seconds =
                                            Maybe.withDefault 0 (String.toInt (Maybe.withDefault "" (List.head (String.split "." ts))))
                                    in
                                    String.padLeft 2 '0' (String.fromInt (modBy 24 (seconds // 3600))) ++ ":" ++ String.padLeft 2 '0' (String.fromInt (modBy 60 (seconds // 60)))
                                )
                                (text "ts")
                            )
                            (Json.Decode.map (\name -> Maybe.withDefault name (List.head (String.words name))) (text "user_name"))
                            (text "text")
                        )
                        value
              }
            , Cmd.none
            )

        GotSites value ->
            ( { model | sites = Result.withDefault [] (Json.Decode.decodeValue (Json.Decode.list (Json.Decode.field "id" Json.Decode.string)) value) }, Cmd.none )

        GotIssues value ->
            ( { model
                | issues =
                    received "issues"
                        (Json.Decode.map6 Issue (Json.Decode.field "key" Json.Decode.string) (Json.Decode.at [ "fields", "issuetype", "name" ] Json.Decode.string) (Json.Decode.at [ "fields", "summary" ] Json.Decode.string) (Json.Decode.at [ "fields", "status", "name" ] Json.Decode.string) (Json.Decode.at [ "fields", "assignee" ] (Json.Decode.nullable (Json.Decode.field "displayName" Json.Decode.string)) |> Json.Decode.map (Maybe.withDefault "Unassigned")) (Json.Decode.at [ "fields", "priority", "name" ] Json.Decode.string))
                        value
              }
            , Cmd.none
            )

        GotStickies value ->
            ( { model | stickies = received "items" (Json.Decode.map4 Sticky (text "id") (text "type") (text "text") (text "parent")) value }
            , Cmd.none
            )

        GotEvents value ->
            ( { model
                | events =
                    received "events"
                        (Json.Decode.map5 Event
                            (Json.Decode.map (String.slice 11 16) (Json.Decode.at [ "start", "dateTime" ] Json.Decode.string))
                            (Json.Decode.map (String.slice 11 16) (Json.Decode.at [ "end", "dateTime" ] Json.Decode.string))
                            (text "summary")
                            (Json.Decode.map (String.join ", ")
                                        (Json.Decode.field "attendees"
                                            (Json.Decode.list
                                                (Json.Decode.map (\name -> Maybe.withDefault name (List.head (String.words name))) (Json.Decode.field "displayName" Json.Decode.string))
                                            )
                                        )
                                    )
                            (text "location")
                        )
                        value
              }
            , Cmd.none
            )

        GotPulls value ->
            ( { model
                | pulls =
                    received "items"
                        (Json.Decode.map4 Pull
                            (Json.Decode.field "number" Json.Decode.int)
                            (text "title")
                            (Json.Decode.map (\name -> String.toUpper (String.left 1 name) ++ String.dropLeft 1 name) (Json.Decode.at [ "user", "login" ] Json.Decode.string))
                            (Json.Decode.map (\draft -> if draft then "draft" else "open") (Json.Decode.oneOf [ Json.Decode.field "draft" Json.Decode.bool, Json.Decode.succeed False ]))
                        )
                        value
              }
            , Cmd.none
            )

        GotFailing value ->
            ( { model | failing = Result.withDefault [] (Json.Decode.decodeValue (Json.Decode.field "items" (Json.Decode.list (Json.Decode.field "number" Json.Decode.int))) value) }, Cmd.none )

        Share summary ->
            Maybe.withDefault ( model, Cmd.none )
                (Maybe.map
                    (\channel ->
                        ( { model | outbox = Posting }
                        , Live.attempt Shared
                            (Slack.slackSendMessage
                                (Json.Encode.object [ ( "channel_id", Json.Encode.string channel.id ), ( "message", Json.Encode.string summary ) ])
                            )
                        )
                    )
                    (development model)
                )

        Shared (Ok _) ->
            ( { model | outbox = Posted }, Cmd.none )

        Shared (Err error) ->
            ( { model | outbox = Rejected error }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        listed feed =
            case feed of
                Ready list ->
                    list

                _ ->
                    []

        source name feed =
            case feed of
                Waiting ->
                    Widget.loading Widget.Active name

                Ready _ ->
                    Widget.loading Widget.Finished name

                Broken _ ->
                    Widget.loading Widget.Errored name

        messages =
            List.reverse (listed model.messages)

        channel =
            Maybe.withDefault "the team channel" (Maybe.map (\one -> "#" ++ one.name) (development model))

        board =
            Maybe.withDefault "retro" (Maybe.map .name (retro model))

        issues =
            listed model.issues

        pulls =
            listed model.pulls

        standup =
            List.head (List.filter (\event -> String.contains "standup" (String.toLower event.title)) (listed model.events))

        people =
            Maybe.withDefault
                (List.foldr
                    (\issue known ->
                        if List.member issue.assignee known then
                            known

                        else
                            issue.assignee :: known
                    )
                    []
                    issues
                )
                (Maybe.map (\event -> List.map String.trim (String.split "," event.attendees)) standup)

        actions =
            let
                stickies =
                    listed model.stickies

                frames =
                    List.map .id (List.filter (\one -> one.kind == "frame" && one.text == "Action items") stickies)
            in
            List.filter (\one -> one.kind == "sticky" && List.member one.parent frames) stickies

        working =
            List.filter (\issue -> List.member issue.status [ "In Progress", "In Review", "Testing" ]) issues

        blockers =
            List.filter (\issue -> issue.priority == "Critical" && issue.status /= "Done") issues

        reviewing =
            List.filter (\pull -> pull.state == "open") pulls

        failing =
            List.filter (\pull -> List.member pull.number model.failing) pulls

        owned name =
            List.filter (\sticky -> String.contains name sticky.text) actions

        unowned =
            List.filter (\sticky -> List.all (\name -> not (String.contains name sticky.text)) people) actions

        row color tag main_ note =
            Widget.line [ Widget.tag color tag, Widget.text main_, Widget.muted note ]

        issueRow issue =
            row Widget.Blue "Jira" (issue.key ++ " " ++ issue.summary) issue.status

        blockerRow issue =
            row Widget.Red "Jira" (issue.key ++ " " ++ issue.summary) (issue.status ++ " · " ++ issue.assignee)

        pullRow pull =
            row Widget.Purple "GitHub" ("#" ++ String.fromInt pull.number ++ " " ++ pull.title) (pull.author ++ " · " ++ pull.state)

        checkRow pull =
            row Widget.Red "CI" ("#" ++ String.fromInt pull.number ++ " checks failed") pull.title

        stickyRow sticky =
            row Widget.Teal "Miro" sticky.text board

        messageRow message =
            row Widget.Cyan "Slack" message.text message.ts

        section title rows =
            Widget.list title
                (if List.isEmpty rows then
                    [ Widget.muted "nothing" ]

                 else
                    rows
                )

        person name =
            let
                mine list =
                    List.filter (\issue -> issue.assignee == name) list

                theirs list =
                    List.filter (\pull -> pull.author == name) list
            in
            ( name
            , Widget.column
                [ Widget.line [ Widget.avatar name, Widget.heading name ]
                , Widget.grid
                    [ ( 8
                      , section "Doing"
                            (List.map issueRow (mine working) ++ List.map pullRow (List.filter (\pull -> pull.state == "open") (theirs pulls)))
                      )
                    , ( 8, section "Blocked by" (List.map blockerRow (mine blockers) ++ List.map checkRow (theirs failing)) )
                    , ( 8, section "Promised at retro" (List.map stickyRow (owned name)) )
                    , ( 8, section ("Wrote in " ++ channel) (List.map messageRow (List.filter (\message -> message.user == name) messages)) )
                    ]
                ]
            )

        summary =
            String.join "\n"
                ("Standup in brief:"
                    :: List.map
                        (\name ->
                            let
                                doing =
                                    List.map .key (List.filter (\issue -> issue.assignee == name) working)

                                stuck =
                                    List.map .key (List.filter (\issue -> issue.assignee == name) blockers)
                            in
                            "• "
                                ++ name
                                ++ ": "
                                ++ (if List.isEmpty doing then
                                        "nothing in progress"

                                    else
                                        String.join ", " doing
                                   )
                                ++ (if List.isEmpty stuck then
                                        ""

                                    else
                                        "; blocker " ++ String.join ", " stuck
                                   )
                        )
                        people
                )

        header =
            Maybe.withDefault (Widget.notification Widget.Warning "No standup in the calendar today" "")
                (Maybe.map
                    (\event ->
                        Widget.notification Widget.Info
                            (event.title ++ " · " ++ event.start ++ "–" ++ event.end)
                            (event.place ++ " · " ++ event.attendees)
                    )
                    standup
                )

        outbox =
            case model.outbox of
                Quiet ->
                    Widget.button ("Post summary to " ++ channel) (Share summary)

                Posting ->
                    Widget.loading Widget.Active "Posting summary…"

                Posted ->
                    Widget.loading Widget.Finished ("Summary posted to " ++ channel)

                Rejected error ->
                    Widget.notification Widget.Warning "Summary not posted" error

        team =
            ( "Team"
            , Widget.grid
                [ ( 8, section "Release blockers" (List.map blockerRow blockers ++ List.map checkRow failing) )
                , ( 8, section "PRs awaiting review" (List.map pullRow reviewing) )
                , ( 8, section "Retro action items for everyone" (List.map stickyRow unowned) )
                , ( 8, section ("Latest in " ++ channel) (List.map messageRow (List.reverse (List.take 3 (List.reverse messages)))) )
                ]
            )
    in
    Widget.panel "Standup"
        [ Widget.line
            [ source "Slack" model.messages
            , source "Jira" model.issues
            , source "Miro" model.stickies
            , source "Calendar" model.events
            , source "GitHub" model.pulls
            ]
        , header
        , Widget.columns
            [ Widget.stat "In progress" (String.fromInt (List.length working))
            , Widget.stat "Blockers" (String.fromInt (List.length blockers + List.length failing))
            , Widget.stat "PRs awaiting review" (String.fromInt (List.length reviewing))
            , Widget.stat "Retro action items" (String.fromInt (List.length actions))
            ]
        , Widget.tabs (team :: List.map person people)
        , outbox
        ]
