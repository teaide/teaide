module IssueTrail exposing (main)

import Feed
import Jira
import Json.Decode
import Json.Encode
import Live
import Sentry
import Slack
import Teaide
import Widget


{-| Whether a stack frame is the project's own code or a library's.
-}
type Origin
    = Project
    | Library


type alias Frame =
    { file : String, line : Int, column : Int, function : String, origin : Origin }


{-| A Sentry issue, newest first, with the Jira ticket it links to when it has one.
-}
type alias Crash =
    { id : String, title : String, culprit : String, events : Int, users : Int, status : String, frames : List Frame, ticket : Maybe String }


type alias Ticket =
    { key : String, summary : String, status : String, assignee : String, priority : String, description : String }


type alias Transition =
    { id : String, name : String }


{-| The Slack message that names the ticket: its channel and the thread it starts.
-}
type alias Mention =
    { channel : String, channelName : String, thread : String }


type alias Post =
    { author : String, text : String }


{-| The last action across the three products and how it ended.
-}
type Outcome
    = Idle
    | Working String
    | Did String
    | Failed String String


type alias Model =
    { org : Feed.Feed String
    , recent : Feed.Feed (List String)
    , crashes : List Crash
    , cloud : Feed.Feed String
    , ticket : Feed.Feed Ticket
    , transitions : Feed.Feed (List Transition)
    , mention : Feed.Feed (Maybe Mention)
    , thread : Feed.Feed (List Post)
    , outcome : Outcome
    }


type Msg
    = GotOrg Json.Decode.Value
    | GotIssues Json.Decode.Value
    | GotCrash Json.Decode.Value
    | GotCloud Json.Decode.Value
    | GotTicket Json.Decode.Value
    | GotTransitions Json.Decode.Value
    | GotMention Json.Decode.Value
    | GotThread Json.Decode.Value
    | Open Frame
    | Resolve String
    | Move String
    | Reply String
    | Answered String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { org = Feed.Waiting
              , recent = Feed.Waiting
              , crashes = []
              , cloud = Feed.Waiting
              , ticket = Feed.Waiting
              , transitions = Feed.Waiting
              , mention = Feed.Waiting
              , thread = Feed.Waiting
              , outcome = Idle
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


ready : Feed.Feed a -> List a
ready feed =
    case feed of
        Feed.Ready a ->
            [ a ]

        _ ->
            []


tracked : Model -> List Crash
tracked model =
    List.take 1
        (List.concatMap
            (\id ->
                List.filterMap
                    (\known ->
                        if known.id == id then
                            Maybe.map (\_ -> known) known.ticket

                        else
                            Nothing
                    )
                    model.crashes
            )
            (List.concat (ready model.recent))
        )


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        org =
            ready model.org

        key =
            List.filterMap .ticket (tracked model)

        located fields =
            List.map (\slug -> Json.Encode.object (( "organizationSlug", Json.Encode.string slug ) :: fields)) org

        withCloud fields =
            List.concatMap (\cloud -> List.map (\ticket -> Json.Encode.object (( "cloudId", Json.Encode.string cloud ) :: ( "issueIdOrKey", Json.Encode.string ticket ) :: fields)) key) (ready model.cloud)
    in
    Sub.batch
        ([ Sentry.findOrganizationsFeed (Json.Encode.object []) GotOrg
         , Jira.getAccessibleAtlassianResourcesFeed (Json.Encode.object []) GotCloud
         ]
            ++ List.map (\arguments -> Sentry.searchIssuesFeed arguments GotIssues) (located [ ( "query", Json.Encode.string "is:unresolved" ), ( "sort", Json.Encode.string "new" ) ])
            ++ List.concatMap (\id -> List.map (\arguments -> Sentry.getIssueDetailsFeed arguments GotCrash) (located [ ( "issueId", Json.Encode.string id ) ])) (List.concat (ready model.recent))
            ++ List.map (\arguments -> Jira.getJiraIssueFeed arguments GotTicket) (withCloud [])
            ++ List.map (\arguments -> Jira.listJiraIssueTransitionsFeed arguments GotTransitions) (withCloud [])
            ++ List.map (\ticket -> Slack.slackSearchPublicFeed (Json.Encode.object [ ( "query", Json.Encode.string ticket ) ]) GotMention) key
            ++ List.map
                (\mention -> Slack.slackReadThreadFeed (Json.Encode.object [ ( "channel_id", Json.Encode.string mention.channel ), ( "message_ts", Json.Encode.string mention.thread ) ]) GotThread)
                (List.filterMap identity (ready model.mention))
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        prose =
            Json.Decode.oneOf
                [ Json.Decode.string
                , Json.Decode.field "content"
                    (Json.Decode.list
                        (Json.Decode.oneOf
                            [ Json.Decode.field "content" (Json.Decode.list (Json.Decode.oneOf [ Json.Decode.field "text" Json.Decode.string, Json.Decode.succeed "" ]))
                                |> Json.Decode.map String.concat
                            , Json.Decode.succeed ""
                            ]
                        )
                    )
                    |> Json.Decode.map (String.join "\n")
                , Json.Decode.succeed ""
                ]

        frame =
            Json.Decode.map5 Frame
                (Json.Decode.field "filename" Json.Decode.string)
                (Json.Decode.oneOf [ Json.Decode.field "lineNo" Json.Decode.int, Json.Decode.succeed 1 ])
                (Json.Decode.oneOf [ Json.Decode.field "colNo" Json.Decode.int, Json.Decode.succeed 1 ])
                (Json.Decode.oneOf [ Json.Decode.field "function" Json.Decode.string, Json.Decode.succeed "" ])
                (Json.Decode.oneOf
                    [ Json.Decode.field "inApp" Json.Decode.bool
                        |> Json.Decode.map
                            (\inApp ->
                                if inApp then
                                    Project

                                else
                                    Library
                            )
                    , Json.Decode.succeed Library
                    ]
                )

        crash =
            Json.Decode.map8 Crash
                (Json.Decode.at [ "issue", "shortId" ] Json.Decode.string)
                (Json.Decode.at [ "issue", "title" ] Json.Decode.string)
                (Json.Decode.oneOf [ Json.Decode.at [ "issue", "culprit" ] Json.Decode.string, Json.Decode.succeed "" ])
                (Json.Decode.oneOf [ Json.Decode.at [ "issue", "occurrences" ] Json.Decode.int, Json.Decode.succeed 0 ])
                (Json.Decode.oneOf [ Json.Decode.at [ "issue", "usersImpacted" ] Json.Decode.int, Json.Decode.succeed 0 ])
                (Json.Decode.oneOf [ Json.Decode.at [ "issue", "status" ] Json.Decode.string, Json.Decode.succeed "" ])
                (Json.Decode.oneOf
                    [ Json.Decode.at [ "event", "exceptions" ] (Json.Decode.index 0 (Json.Decode.at [ "stacktrace", "frames" ] (Json.Decode.list frame)))
                    , Json.Decode.succeed []
                    ]
                )
                (Json.Decode.oneOf
                    [ Json.Decode.field "externalIssues"
                        (Json.Decode.list
                            (Json.Decode.map2 (\service name -> ( service, name ))
                                (Json.Decode.field "serviceType" Json.Decode.string)
                                (Json.Decode.field "displayName" Json.Decode.string)
                            )
                        )
                        |> Json.Decode.map
                            (\links ->
                                List.head
                                    (List.filterMap
                                        (\( service, name ) ->
                                            if service == "jira" then
                                                Just name

                                            else
                                                Nothing
                                        )
                                        links
                                    )
                            )
                    , Json.Decode.succeed Nothing
                    ]
                )

        ticket =
            Json.Decode.map6 Ticket
                (Json.Decode.field "key" Json.Decode.string)
                (Json.Decode.at [ "fields", "summary" ] Json.Decode.string)
                (Json.Decode.at [ "fields", "status", "name" ] Json.Decode.string)
                (Json.Decode.oneOf [ Json.Decode.at [ "fields", "assignee", "displayName" ] Json.Decode.string, Json.Decode.succeed "Unassigned" ])
                (Json.Decode.oneOf [ Json.Decode.at [ "fields", "priority", "name" ] Json.Decode.string, Json.Decode.succeed "" ])
                (Json.Decode.oneOf [ Json.Decode.at [ "fields", "description" ] prose, Json.Decode.succeed "" ])

        recent =
            Json.Decode.field "issues" (Json.Decode.list (Json.Decode.field "shortId" Json.Decode.string))
                |> Json.Decode.map (List.take 5)

        mention =
            Json.Decode.field "messages"
                (Json.Decode.list
                    (Json.Decode.map3 Mention
                        (Json.Decode.at [ "channel", "id" ] Json.Decode.string)
                        (Json.Decode.oneOf [ Json.Decode.at [ "channel", "name" ] Json.Decode.string, Json.Decode.succeed "" ])
                        (Json.Decode.oneOf [ Json.Decode.field "thread_ts" Json.Decode.string, Json.Decode.field "ts" Json.Decode.string ])
                    )
                )
                |> Json.Decode.map List.head

        posts =
            Json.Decode.field "messages"
                (Json.Decode.list
                    (Json.Decode.map2 Post
                        (Json.Decode.oneOf [ Json.Decode.field "user_name" Json.Decode.string, Json.Decode.field "user" Json.Decode.string ])
                        (Json.Decode.field "text" Json.Decode.string)
                    )
                )

        act label task =
            ( { model | outcome = Working label }, Live.attempt (Answered label) task )
    in
    case msg of
        GotOrg value ->
            ( { model | org = Feed.decode (Json.Decode.field "organizations" (Json.Decode.index 0 (Json.Decode.field "slug" Json.Decode.string))) value }, Cmd.none )

        GotIssues value ->
            ( { model | recent = Feed.decode recent value }, Cmd.none )

        GotCrash value ->
            ( { model | crashes = List.concatMap (\fresh -> fresh :: List.filter (\known -> known.id /= fresh.id) model.crashes) (ready (Feed.decode crash value)) }, Cmd.none )

        GotCloud value ->
            ( { model | cloud = Feed.decode (Json.Decode.index 0 (Json.Decode.field "id" Json.Decode.string)) value }, Cmd.none )

        GotTicket value ->
            ( { model | ticket = Feed.decode ticket value }, Cmd.none )

        GotTransitions value ->
            ( { model | transitions = Feed.decode (Json.Decode.field "transitions" (Json.Decode.list (Json.Decode.map2 Transition (Json.Decode.field "id" Json.Decode.string) (Json.Decode.field "name" Json.Decode.string)))) value }, Cmd.none )

        GotMention value ->
            ( { model | mention = Feed.decode mention value }, Cmd.none )

        GotThread value ->
            ( { model | thread = Feed.decode posts value }, Cmd.none )

        Open place ->
            ( model
            , Live.attempt (Answered ("Open " ++ place.file))
                (Teaide.openFile (Json.Encode.object [ ( "path", Json.Encode.string place.file ), ( "line", Json.Encode.int place.line ), ( "column", Json.Encode.int place.column ) ]))
            )

        Resolve id ->
            Maybe.withDefault ( model, Cmd.none )
                (Maybe.map
                    (\slug ->
                        act ("Resolve " ++ id)
                            (Sentry.updateIssue (Json.Encode.object [ ( "organizationSlug", Json.Encode.string slug ), ( "issueId", Json.Encode.string id ), ( "status", Json.Encode.string "resolved" ) ]))
                    )
                    (List.head (ready model.org))
                )

        Move name ->
            Maybe.withDefault ( model, Cmd.none )
                (Maybe.map3
                    (\cloud picked chosen ->
                        act (picked.key ++ " → " ++ chosen.name)
                            (Jira.transitionJiraIssue
                                (Json.Encode.object
                                    [ ( "cloudId", Json.Encode.string cloud )
                                    , ( "issueIdOrKey", Json.Encode.string picked.key )
                                    , ( "transition", Json.Encode.object [ ( "id", Json.Encode.string chosen.id ) ] )
                                    ]
                                )
                            )
                    )
                    (List.head (ready model.cloud))
                    (List.head (ready model.ticket))
                    (List.head (List.filter (\transition -> transition.name == name) (Feed.withDefault [] model.transitions)))
                )

        Reply text ->
            Maybe.withDefault ( model, Cmd.none )
                (Maybe.map
                    (\place ->
                        act ("Reply in #" ++ place.channelName)
                            (Slack.slackSendMessage
                                (Json.Encode.object [ ( "channel_id", Json.Encode.string place.channel ), ( "message", Json.Encode.string text ), ( "thread_ts", Json.Encode.string place.thread ) ])
                            )
                    )
                    (Maybe.andThen identity (List.head (ready model.mention)))
                )

        Answered label (Ok _) ->
            ( { model | outcome = Did label }, Cmd.none )

        Answered label (Err error) ->
            ( { model | outcome = Failed label error }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        current =
            case ( tracked model, model.recent ) of
                ( found :: _, _ ) ->
                    Feed.Ready (Just found)

                ( [], Feed.Ready ids ) ->
                    if List.length model.crashes >= List.length ids then
                        Feed.Ready Nothing

                    else
                        Feed.Waiting

                ( [], other ) ->
                    Feed.map (\_ -> Nothing) other

        waiting feed name body =
            case feed of
                Feed.Waiting ->
                    [ Widget.skeleton 3 ]

                Feed.Ready a ->
                    body a

                Feed.Refused _ ->
                    [ Widget.notification Widget.Error (name ++ " refused") "The integration answered with an error." ]

                Feed.Garbled report ->
                    [ Widget.notification Widget.Error (name ++ " answered in a shape this widget does not read") report ]

        sentry =
            Widget.tile
                (Widget.heading "Sentry"
                    :: waiting current
                        "Sentry"
                        (\found ->
                            Maybe.withDefault [ Widget.muted "No recent Sentry issue links a Jira ticket." ] (Maybe.map (\issue ->
                            [ Widget.line [ Widget.toned Widget.Accent issue.id, Widget.tag Widget.Red issue.status ]
                            , Widget.text issue.title
                            , Widget.muted (issue.culprit ++ " · " ++ String.fromInt issue.events ++ " events · " ++ String.fromInt issue.users ++ " users")
                            ]
                                ++ List.map (\place -> Widget.link (place.file ++ ":" ++ String.fromInt place.line) (Open place))
                                    (List.take 1 (List.reverse (List.filter (\place -> place.origin == Project) issue.frames)))
                                ++ [ Widget.toolbar [ Widget.button "Resolve" (Resolve issue.id) ] ]
                            ) found)
                        )
                )

        jira =
            Widget.tile
                (Widget.heading "Jira"
                    :: (case current of
                            Feed.Ready Nothing ->
                                [ Widget.muted "No ticket to show." ]

                            Feed.Ready (Just _) ->
                                        waiting model.ticket
                                            "Jira"
                                            (\picked ->
                                                [ Widget.line [ Widget.toned Widget.Accent picked.key, Widget.tag Widget.Blue picked.status, Widget.tag Widget.Magenta picked.priority ]
                                                , Widget.text picked.summary
                                                , Widget.line [ Widget.avatar picked.assignee, Widget.muted picked.assignee ]
                                                , Widget.muted picked.description
                                                , Widget.dropdown "Transition" (List.map .name (Feed.withDefault [] model.transitions)) picked.status Move
                                                ]
                                            )

                            _ ->
                                [ Widget.skeleton 3 ]
                       )
                )

        slack =
            Widget.tile
                (Widget.heading "Slack"
                    :: (case model.mention of
                            Feed.Ready Nothing ->
                                [ Widget.muted "No Slack message names the ticket." ]

                            Feed.Ready (Just place) ->
                                Widget.label ("Thread in #" ++ place.channelName)
                                    :: waiting model.thread
                                        "Slack"
                                        (\all ->
                                            [ Widget.feed (List.map (\post -> { title = post.author, text = post.text, meta = "" }) all)
                                            , Widget.textArea "Reply in the thread" Reply
                                            ]
                                        )

                            _ ->
                                [ Widget.skeleton 3 ]
                       )
                )

        banner =
            case model.outcome of
                Idle ->
                    []

                Working label ->
                    [ Widget.loading Widget.Active label ]

                Did label ->
                    [ Widget.notification Widget.Success label "Done." ]

                Failed label error ->
                    [ Widget.notification Widget.Error (label ++ " was not done") error ]
    in
    Widget.panel "Issue trail"
        (banner ++ [ Widget.grid [ ( 5, sentry ), ( 5, jira ), ( 6, slack ) ] ])
