module JiraIssue exposing (main)

import Feed
import Jira
import Json.Decode
import Json.Encode
import Live
import Widget


{-| Jira's status categories.
-}
type Category
    = Fresh
    | Underway
    | Finished


type alias Status =
    { name : String, category : Category }


type alias Person =
    { account : String, name : String }


type alias Sprint =
    { id : Int, name : String }


type alias Pick =
    { key : String, summary : String, assignee : Maybe Person, sprint : Maybe Sprint }


type alias Detail =
    { key : String
    , summary : String
    , kind : String
    , status : Status
    , priority : String
    , assignee : Maybe Person
    , reporter : String
    , points : Maybe Float
    , sprint : Maybe Sprint
    , labels : List String
    , description : String
    }


type alias Note =
    { author : String, created : String, body : String }


type alias Transition =
    { id : String, name : String }


{-| Which issue the page shows: the most urgent open one of the sprint, or one the person picked.
-}
type Focus
    = Urgent
    | Picked String


{-| The last change asked of Jira and how it ended.
-}
type Outcome
    = Quiet
    | Pending String
    | Succeeded String
    | Failed String String


type alias Model =
    { sites : List String
    , open : Feed.Feed (List Pick)
    , focus : Focus
    , detail : Feed.Feed Detail
    , transitions : Feed.Feed (List Transition)
    , comments : Feed.Feed (List Note)
    , outcome : Outcome
    }


type Msg
    = GotSites Json.Decode.Value
    | GotOpen Json.Decode.Value
    | GotDetail Json.Decode.Value
    | GotTransitions Json.Decode.Value
    | GotComments Json.Decode.Value
    | Focus String
    | Transit String Transition
    | Edit String String (List ( String, Json.Encode.Value ))
    | Reply String String
    | Changed String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { sites = [], open = Feed.Waiting, focus = Urgent, detail = Feed.Waiting, transitions = Feed.Waiting, comments = Feed.Waiting, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


focused : Model -> Maybe String
focused model =
    case model.focus of
        Picked key ->
            Just key

        Urgent ->
            List.head (List.map .key (Feed.withDefault [] model.open))


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        about cloud key =
            Json.Encode.object [ ( "cloudId", Json.Encode.string cloud ), ( "issueIdOrKey", Json.Encode.string key ) ]
    in
    Sub.batch
        (Jira.getAccessibleAtlassianResourcesFeed (Json.Encode.object []) GotSites
            :: List.concatMap
                (\cloud ->
                    Jira.searchJiraIssuesUsingJqlFeed
                        (Json.Encode.object
                            [ ( "cloudId", Json.Encode.string cloud )
                            , ( "jql", Json.Encode.string "sprint in openSprints() AND statusCategory != Done ORDER BY priority DESC" )
                            , ( "fields", Json.Encode.list Json.Encode.string [ "summary", "assignee", "customfield_10020" ] )
                            , ( "maxResults", Json.Encode.int 100 )
                            ]
                        )
                        GotOpen
                        :: List.concatMap
                            (\key ->
                                [ Jira.getJiraIssueFeed (about cloud key) GotDetail
                                , Jira.listJiraIssueTransitionsFeed (about cloud key) GotTransitions
                                , Jira.listJiraIssueCommentsFeed (about cloud key) GotComments
                                ]
                            )
                            (List.filterMap identity [ focused model ])
                )
                model.sites
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        person : Json.Decode.Decoder (Maybe Person)
        person =
            Json.Decode.oneOf
                [ Json.Decode.nullable (Json.Decode.map2 Person (Json.Decode.field "accountId" Json.Decode.string) (Json.Decode.field "displayName" Json.Decode.string))
                , Json.Decode.succeed Nothing
                ]

        sprint : Json.Decode.Decoder (Maybe Sprint)
        sprint =
            Json.Decode.oneOf
                [ Json.Decode.nullable
                    (Json.Decode.list
                        (Json.Decode.map3 (\id name state -> ( Sprint id name, state ))
                            (Json.Decode.field "id" Json.Decode.int)
                            (Json.Decode.field "name" Json.Decode.string)
                            (Json.Decode.field "state" Json.Decode.string)
                        )
                    )
                    |> Json.Decode.map (Maybe.withDefault [] >> List.filter (\( _, state ) -> state /= "closed") >> List.reverse >> List.head >> Maybe.map Tuple.first)
                , Json.Decode.succeed Nothing
                ]

        prose : Json.Decode.Decoder String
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

        keyed key =
            List.map (\cloud -> ( "cloudId", Json.Encode.string cloud )) model.sites ++ [ ( "issueIdOrKey", Json.Encode.string key ) ]

        text path =
            Json.Decode.at path Json.Decode.string
    in
    case msg of
        GotSites value ->
            ( { model | sites = List.take 1 (Result.withDefault [] (Json.Decode.decodeValue (Json.Decode.list (Json.Decode.field "id" Json.Decode.string)) value)) }, Cmd.none )

        GotOpen value ->
            ( { model
                | open =
                    Feed.decode
                        (Json.Decode.field "issues"
                            (Json.Decode.list
                                (Json.Decode.map4 Pick
                                    (Json.Decode.field "key" Json.Decode.string)
                                    (text [ "fields", "summary" ])
                                    (Json.Decode.at [ "fields", "assignee" ] person)
                                    (Json.Decode.at [ "fields", "customfield_10020" ] sprint)
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotDetail value ->
            ( { model
                | detail =
                    Feed.decode
                        (Json.Decode.map8 (\key summary kind status priority assignee reporter rest -> rest key summary kind status priority assignee reporter)
                            (Json.Decode.field "key" Json.Decode.string)
                            (text [ "fields", "summary" ])
                            (text [ "fields", "issuetype", "name" ])
                            (Json.Decode.map2 Status
                                (text [ "fields", "status", "name" ])
                                (text [ "fields", "status", "statusCategory", "key" ]
                                    |> Json.Decode.map
                                        (\key ->
                                            case key of
                                                "done" ->
                                                    Finished

                                                "indeterminate" ->
                                                    Underway

                                                _ ->
                                                    Fresh
                                        )
                                )
                            )
                            (Json.Decode.oneOf [ text [ "fields", "priority", "name" ], Json.Decode.succeed "" ])
                            (Json.Decode.oneOf [ Json.Decode.at [ "fields", "assignee" ] person, Json.Decode.succeed Nothing ])
                            (Json.Decode.oneOf [ text [ "fields", "reporter", "displayName" ], Json.Decode.succeed "" ])
                            (Json.Decode.map4
                                (\points planned labels description key summary kind status priority assignee reporter ->
                                    Detail key summary kind status priority assignee reporter points planned labels description
                                )
                                (Json.Decode.oneOf [ Json.Decode.at [ "fields", "customfield_10016" ] (Json.Decode.nullable Json.Decode.float), Json.Decode.succeed Nothing ])
                                (Json.Decode.oneOf [ Json.Decode.at [ "fields", "customfield_10020" ] sprint, Json.Decode.succeed Nothing ])
                                (Json.Decode.oneOf [ Json.Decode.at [ "fields", "labels" ] (Json.Decode.list Json.Decode.string), Json.Decode.succeed [] ])
                                (Json.Decode.oneOf [ Json.Decode.at [ "fields", "description" ] prose, Json.Decode.succeed "" ])
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotTransitions value ->
            ( { model | transitions = Feed.decode (Json.Decode.field "transitions" (Json.Decode.list (Json.Decode.map2 Transition (Json.Decode.field "id" Json.Decode.string) (text [ "to", "name" ])))) value }
            , Cmd.none
            )

        GotComments value ->
            ( { model | comments = Feed.decode (Json.Decode.field "comments" (Json.Decode.list (Json.Decode.map3 Note (text [ "author", "displayName" ]) (Json.Decode.field "created" Json.Decode.string) (Json.Decode.field "body" prose)))) value }
            , Cmd.none
            )

        Focus key ->
            ( { model | focus = Picked key, detail = Feed.Waiting, transitions = Feed.Waiting, comments = Feed.Waiting }, Cmd.none )

        Transit key transition ->
            ( { model | outcome = Pending (key ++ " → " ++ transition.name) }
            , Live.attempt (Changed (key ++ " → " ++ transition.name))
                (Jira.transitionJiraIssue (Json.Encode.object (keyed key ++ [ ( "transition", Json.Encode.object [ ( "id", Json.Encode.string transition.id ) ] ) ])))
            )

        Edit key label changes ->
            ( { model | outcome = Pending label }
            , Live.attempt (Changed label) (Jira.editJiraIssue (Json.Encode.object (keyed key ++ [ ( "fields", Json.Encode.object changes ) ])))
            )

        Reply key body ->
            ( { model | outcome = Pending ("Comment on " ++ key) }
            , Live.attempt (Changed ("Comment on " ++ key)) (Jira.addOrEditJiraIssueComment (Json.Encode.object (keyed key ++ [ ( "commentBody", Json.Encode.string body ) ])))
            )

        Changed label (Ok _) ->
            ( { model | outcome = Succeeded label }, Cmd.none )

        Changed label (Err error) ->
            ( { model | outcome = Failed label error }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        open =
            Feed.withDefault [] model.open

        people =
            List.foldl
                (\one seen ->
                    if List.any (\other -> other.account == one.account) seen then
                        seen

                    else
                        seen ++ [ one ]
                )
                []
                (List.filterMap .assignee open)

        sprints =
            List.foldl
                (\one seen ->
                    if List.any (\other -> other.id == one.id) seen then
                        seen

                    else
                        seen ++ [ one ]
                )
                []
                (List.filterMap .sprint open)

        label one =
            one.key ++ " · " ++ one.summary

        when stamp =
            String.left 16 (String.replace "T" " " stamp)

        statusTag one =
            case one.category of
                Fresh ->
                    Widget.tag Widget.CoolGray one.name

                Underway ->
                    Widget.tag Widget.Blue one.name

                Finished ->
                    Widget.tag Widget.Green one.name

        notice =
            case model.outcome of
                Quiet ->
                    []

                Pending text ->
                    [ Widget.loading Widget.Active text ]

                Succeeded text ->
                    [ Widget.notification Widget.Success "Saved" text ]

                Failed text error ->
                    [ Widget.notification Widget.Error text error ]

        page detail =
            let
                key =
                    detail.key

                assignee =
                    Maybe.withDefault "Unassigned" (Maybe.map .name detail.assignee)

                assign choice =
                    Edit key
                        (key ++ " assignee → " ++ choice)
                        [ ( "assignee"
                          , people
                                |> List.filter (\other -> other.name == choice)
                                |> List.head
                                |> Maybe.map (\other -> Json.Encode.object [ ( "accountId", Json.Encode.string other.account ) ])
                                |> Maybe.withDefault Json.Encode.null
                          )
                        ]

                plan choice =
                    Edit key
                        (key ++ " → " ++ choice)
                        [ ( "customfield_10020"
                          , sprints
                                |> List.filter (\one -> one.name == choice)
                                |> List.head
                                |> Maybe.map (\one -> Json.Encode.int one.id)
                                |> Maybe.withDefault Json.Encode.null
                          )
                        ]
            in
            Widget.column
                [ Widget.heading (key ++ " · " ++ detail.summary)
                , Widget.line [ Widget.tag Widget.Blue detail.kind, statusTag detail.status, Widget.tag Widget.Purple detail.priority ]
                , case model.transitions of
                    Feed.Ready offered ->
                        Widget.line (List.map (\transition -> Widget.tonedButton Widget.Normal transition.name (Transit key transition)) offered)

                    _ ->
                        Widget.none
                , Widget.keyValueWith
                    [ ( "Assignee", Widget.dropdown "Assignee" ("Unassigned" :: List.map .name people) assignee assign )
                    , ( "Reporter", Widget.text detail.reporter )
                    , ( "Priority"
                      , Widget.dropdown "Priority"
                            [ "Critical", "High", "Medium", "Low" ]
                            detail.priority
                            (\priority -> Edit key (key ++ " priority → " ++ priority) [ ( "priority", Json.Encode.object [ ( "name", Json.Encode.string priority ) ] ) ])
                      )
                    , ( "Sprint", Widget.dropdown "Sprint" (List.map .name sprints ++ [ "Backlog" ]) (Maybe.withDefault "Backlog" (Maybe.map .name detail.sprint)) plan )
                    , ( "Story points", Widget.text (Maybe.withDefault "–" (Maybe.map (\value -> String.fromInt (round value)) detail.points)) )
                    , ( "Labels", Widget.line (List.map (Widget.tag Widget.Teal) detail.labels) )
                    ]
                , Widget.details "Description" (Widget.column (List.map Widget.text (String.lines detail.description)))
                , Widget.label "Comments"
                , case model.comments of
                    Feed.Ready notes ->
                        Widget.feed (List.map (\note -> { title = note.author, text = note.body, meta = when note.created }) notes)

                    _ ->
                        Widget.skeleton 2
                , Widget.textArea "Add a comment, ⌘↵ to send" (Reply key)
                ]
    in
    Widget.panel "Jira issue"
        (notice
            ++ [ Widget.comboBox "Issue" (List.map label open) (Maybe.withDefault "" (Maybe.map (\key -> List.head (List.map label (List.filter (\one -> one.key == key) open)) |> Maybe.withDefault key) (focused model))) (\choice -> Focus (Maybe.withDefault choice (List.head (String.split " · " choice))))
               , case model.detail of
                    Feed.Waiting ->
                        Widget.skeleton 6

                    Feed.Ready detail ->
                        page detail

                    Feed.Refused error ->
                        Widget.notification Widget.Error "Jira refused" (Json.Encode.encode 0 error)

                    Feed.Garbled report ->
                        Widget.notification Widget.Error "Jira answered something unexpected" report
               ]
        )
