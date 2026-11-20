module JiraApp exposing (main)

import Feed
import Jira
import Json.Decode
import Json.Encode
import Live
import Widget


{-| Jira's status categories, which order a board's columns.
-}
type Category
    = Fresh
    | Underway
    | Finished


type alias Status =
    { name : String, category : Category }


{-| Where a sprint stands.
-}
type Phase
    = Running
    | Planned
    | Completed


type alias Sprint =
    { id : Int, name : String, phase : Phase, goal : String }


type alias Person =
    { account : String, name : String }


type alias Issue =
    { key : String
    , summary : String
    , kind : String
    , status : Status
    , priority : String
    , assignee : Maybe Person
    , points : Maybe Float
    , sprint : Maybe Sprint
    }


type alias Detail =
    { issue : Issue, reporter : String, created : String, updated : String, labels : List String, description : String }


type alias Comment =
    { author : String, created : String, body : String }


type alias Transition =
    { id : String, name : String, to : Status }


type alias Site =
    { id : String, name : String, url : String }


type alias Project =
    { key : String, name : String }


{-| Which screen the page shows: the board, backlog and search tabs, one issue, or the create form.
-}
type Place
    = Home
    | Opened String
    | Creating


{-| The last change asked of Jira and how it ended.
-}
type Outcome
    = Quiet
    | Pending String
    | Succeeded String
    | Failed String String


type alias Draft =
    { project : String, kind : String, summary : String, description : String, assignee : String, sprint : String }


type alias Model =
    { sites : Feed.Feed (List Site)
    , board : Feed.Feed (List Issue)
    , backlog : Feed.Feed (List Issue)
    , projects : Feed.Feed (List Project)
    , query : String
    , found : Feed.Feed (List Issue)
    , place : Place
    , detail : Feed.Feed Detail
    , transitions : Feed.Feed (List Transition)
    , comments : Feed.Feed (List Comment)
    , outcome : Outcome
    , draft : Draft
    }


type Msg
    = GotSites Json.Decode.Value
    | GotBoard Json.Decode.Value
    | GotBacklog Json.Decode.Value
    | GotProjects Json.Decode.Value
    | GotFound Json.Decode.Value
    | GotDetail Json.Decode.Value
    | GotTransitions Json.Decode.Value
    | GotComments Json.Decode.Value
    | Go Place
    | Search String
    | Move String String
    | Offered String String (Result String Json.Decode.Value)
    | Transit String Transition
    | Edit String String (List ( String, Json.Encode.Value ))
    | Reply String String
    | Changed String (Result String Json.Decode.Value)
    | Draw Draft
    | Create
    | Created (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { sites = Feed.Waiting
              , board = Feed.Waiting
              , backlog = Feed.Waiting
              , projects = Feed.Waiting
              , query = ""
              , found = Feed.Waiting
              , place = Home
              , detail = Feed.Waiting
              , transitions = Feed.Waiting
              , comments = Feed.Waiting
              , outcome = Quiet
              , draft = { project = "", kind = "Task", summary = "", description = "", assignee = "Unassigned", sprint = "Backlog" }
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


cloudOf : Model -> List String
cloudOf model =
    List.map .id (List.take 1 (Feed.withDefault [] model.sites))


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        fields : Json.Encode.Value
        fields =
            Json.Encode.list Json.Encode.string [ "summary", "status", "issuetype", "priority", "assignee", "customfield_10020", "customfield_10016" ]

        about : String -> String -> Json.Encode.Value
        about cloud key =
            Json.Encode.object [ ( "cloudId", Json.Encode.string cloud ), ( "issueIdOrKey", Json.Encode.string key ) ]

        search : String -> String -> Json.Encode.Value
        search cloud jql =
            Json.Encode.object
                [ ( "cloudId", Json.Encode.string cloud )
                , ( "jql", Json.Encode.string jql )
                , ( "fields", fields )
                , ( "maxResults", Json.Encode.int 100 )
                ]
    in
    Sub.batch
        (Jira.getAccessibleAtlassianResourcesFeed (Json.Encode.object []) GotSites
            :: List.concatMap
                (\cloud ->
                    [ Jira.searchJiraIssuesUsingJqlFeed (search cloud "sprint in openSprints() AND sprint not in futureSprints() ORDER BY rank") GotBoard
                    , Jira.searchJiraIssuesUsingJqlFeed (search cloud "(sprint in futureSprints() OR sprint is EMPTY) AND statusCategory != Done ORDER BY rank") GotBacklog
                    , Jira.listJiraProjectsFeed (Json.Encode.object [ ( "cloudId", Json.Encode.string cloud ) ]) GotProjects
                    ]
                        ++ (if String.isEmpty model.query then
                                []

                            else
                                [ Jira.searchJiraIssuesUsingJqlFeed (search cloud model.query) GotFound ]
                           )
                        ++ (case model.place of
                                Opened key ->
                                    [ Jira.getJiraIssueFeed (about cloud key) GotDetail
                                    , Jira.listJiraIssueTransitionsFeed (about cloud key) GotTransitions
                                    , Jira.listJiraIssueCommentsFeed (about cloud key) GotComments
                                    ]

                                Home ->
                                    []

                                Creating ->
                                    []
                           )
                )
                (cloudOf model)
        )


text : List String -> Json.Decode.Decoder String
text path =
    Json.Decode.at path Json.Decode.string


status : Json.Decode.Decoder Status
status =
    Json.Decode.map2 Status
        (Json.Decode.field "name" Json.Decode.string)
        (Json.Decode.at [ "statusCategory", "key" ] Json.Decode.string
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


issue : Json.Decode.Decoder Issue
issue =
    let
        person : Json.Decode.Decoder Person
        person =
            Json.Decode.map2 Person (Json.Decode.field "accountId" Json.Decode.string) (Json.Decode.field "displayName" Json.Decode.string)

        sprint =
            Json.Decode.map4 Sprint
                (Json.Decode.field "id" Json.Decode.int)
                (Json.Decode.field "name" Json.Decode.string)
                (Json.Decode.field "state" Json.Decode.string
                    |> Json.Decode.map
                        (\state ->
                            case state of
                                "active" ->
                                    Running

                                "future" ->
                                    Planned

                                _ ->
                                    Completed
                        )
                )
                (Json.Decode.oneOf [ Json.Decode.field "goal" Json.Decode.string, Json.Decode.succeed "" ])
    in
    Json.Decode.map8 Issue
        (Json.Decode.field "key" Json.Decode.string)
        (text [ "fields", "summary" ])
        (text [ "fields", "issuetype", "name" ])
        (Json.Decode.at [ "fields", "status" ] status)
        (Json.Decode.oneOf [ text [ "fields", "priority", "name" ], Json.Decode.succeed "" ])
        (Json.Decode.oneOf [ Json.Decode.at [ "fields", "assignee" ] (Json.Decode.nullable person), Json.Decode.succeed Nothing ])
        (Json.Decode.oneOf [ Json.Decode.at [ "fields", "customfield_10016" ] (Json.Decode.nullable Json.Decode.float), Json.Decode.succeed Nothing ])
        (Json.Decode.oneOf
            [ Json.Decode.at [ "fields", "customfield_10020" ] (Json.Decode.nullable (Json.Decode.list sprint))
                |> Json.Decode.map (Maybe.withDefault [] >> List.filter (\one -> one.phase /= Completed) >> List.reverse >> List.head)
            , Json.Decode.succeed Nothing
            ]
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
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

        issues : Json.Decode.Value -> Feed.Feed (List Issue)
        issues value =
            Feed.decode (Json.Decode.field "issues" (Json.Decode.list issue)) value

        site =
            List.map (\cloud -> ( "cloudId", Json.Encode.string cloud )) (cloudOf model)

        keyed key =
            Json.Encode.object (site ++ [ ( "issueIdOrKey", Json.Encode.string key ) ])
    in
    case msg of
        GotSites value ->
            ( { model
                | sites =
                    Feed.decode
                        (Json.Decode.list (Json.Decode.map3 Site (Json.Decode.field "id" Json.Decode.string) (Json.Decode.field "name" Json.Decode.string) (Json.Decode.field "url" Json.Decode.string)))
                        value
              }
            , Cmd.none
            )

        GotBoard value ->
            ( { model | board = issues value }, Cmd.none )

        GotBacklog value ->
            ( { model | backlog = issues value }, Cmd.none )

        GotProjects value ->
            ( { model | projects = Feed.decode (Json.Decode.field "values" (Json.Decode.list (Json.Decode.map2 Project (Json.Decode.field "key" Json.Decode.string) (Json.Decode.field "name" Json.Decode.string)))) value }
            , Cmd.none
            )

        GotFound value ->
            ( { model | found = issues value }, Cmd.none )

        GotDetail value ->
            ( { model
                | detail =
                    Feed.decode
                        (Json.Decode.map6 Detail
                            issue
                            (Json.Decode.oneOf [ text [ "fields", "reporter", "displayName" ], Json.Decode.succeed "" ])
                            (text [ "fields", "created" ])
                            (text [ "fields", "updated" ])
                            (Json.Decode.oneOf [ Json.Decode.at [ "fields", "labels" ] (Json.Decode.list Json.Decode.string), Json.Decode.succeed [] ])
                            (Json.Decode.oneOf [ Json.Decode.at [ "fields", "description" ] prose, Json.Decode.succeed "" ])
                        )
                        value
              }
            , Cmd.none
            )

        GotTransitions value ->
            ( { model
                | transitions =
                    Feed.decode
                        (Json.Decode.field "transitions"
                            (Json.Decode.list (Json.Decode.map3 Transition (Json.Decode.field "id" Json.Decode.string) (Json.Decode.field "name" Json.Decode.string) (Json.Decode.field "to" status)))
                        )
                        value
              }
            , Cmd.none
            )

        GotComments value ->
            ( { model
                | comments =
                    Feed.decode
                        (Json.Decode.field "comments"
                            (Json.Decode.list (Json.Decode.map3 Comment (text [ "author", "displayName" ]) (Json.Decode.field "created" Json.Decode.string) (Json.Decode.field "body" prose)))
                        )
                        value
              }
            , Cmd.none
            )

        Go place ->
            ( { model | place = place, detail = Feed.Waiting, transitions = Feed.Waiting, comments = Feed.Waiting }, Cmd.none )

        Search query ->
            ( { model | query = query, found = Feed.Waiting }, Cmd.none )

        Move key target ->
            ( { model | outcome = Pending (key ++ " → " ++ target) }, Live.attempt (Offered key target) (Jira.listJiraIssueTransitions (keyed key)) )

        Offered key target (Ok value) ->
            case
                Json.Decode.decodeValue (Json.Decode.field "transitions" (Json.Decode.list (Json.Decode.map3 Transition (Json.Decode.field "id" Json.Decode.string) (Json.Decode.field "name" Json.Decode.string) (Json.Decode.field "to" status)))) value
                    |> Result.withDefault []
                    |> List.filter (\transition -> transition.to.name == target)
                    |> List.head
            of
                Just transition ->
                    update (Transit key transition) model

                Nothing ->
                    ( { model | outcome = Failed (key ++ " → " ++ target) "No transition leads there" }, Cmd.none )

        Offered key target (Err error) ->
            ( { model | outcome = Failed (key ++ " → " ++ target) error }, Cmd.none )

        Transit key transition ->
            ( { model | outcome = Pending (key ++ " → " ++ transition.to.name) }
            , Live.attempt (Changed (key ++ " → " ++ transition.to.name))
                (Jira.transitionJiraIssue (Json.Encode.object (site ++ [ ( "issueIdOrKey", Json.Encode.string key ), ( "transition", Json.Encode.object [ ( "id", Json.Encode.string transition.id ) ] ) ])))
            )

        Edit key label changes ->
            ( { model | outcome = Pending label }
            , Live.attempt (Changed label) (Jira.editJiraIssue (Json.Encode.object (site ++ [ ( "issueIdOrKey", Json.Encode.string key ), ( "fields", Json.Encode.object changes ) ])))
            )

        Reply key body ->
            ( { model | outcome = Pending ("Comment on " ++ key) }
            , Live.attempt (Changed ("Comment on " ++ key)) (Jira.addOrEditJiraIssueComment (Json.Encode.object (site ++ [ ( "issueIdOrKey", Json.Encode.string key ), ( "commentBody", Json.Encode.string body ) ])))
            )

        Changed label (Ok _) ->
            ( { model | outcome = Succeeded label }, Cmd.none )

        Changed label (Err error) ->
            ( { model | outcome = Failed label error }, Cmd.none )

        Draw draft ->
            ( { model | draft = draft }, Cmd.none )

        Create ->
            let
                draft =
                    model.draft

                project =
                    if String.isEmpty draft.project then
                        List.head (List.map .key (Feed.withDefault [] model.projects)) |> Maybe.withDefault ""

                    else
                        draft.project

                account =
                    people model |> List.filter (\one -> one.name == draft.assignee) |> List.map (\one -> ( "assignee_account_id", Json.Encode.string one.account ))

                planned =
                    sprints model |> List.filter (\one -> one.name == draft.sprint) |> List.map (\one -> ( "customfield_10020", Json.Encode.int one.id ))
            in
            if String.isEmpty (String.trim draft.summary) then
                ( { model | outcome = Failed "Not created" "An issue needs a summary" }, Cmd.none )

            else
                ( { model | outcome = Pending ("Create " ++ draft.summary) }
                , Live.attempt Created
                    (Jira.createJiraIssue
                        (Json.Encode.object
                            (site
                                ++ [ ( "projectKey", Json.Encode.string project )
                                   , ( "issueTypeName", Json.Encode.string draft.kind )
                                   , ( "summary", Json.Encode.string draft.summary )
                                   , ( "description", Json.Encode.string draft.description )
                                   , ( "additional_fields", Json.Encode.object planned )
                                   ]
                                ++ account
                            )
                        )
                    )
                )

        Created (Ok value) ->
            case Json.Decode.decodeValue (Json.Decode.field "key" Json.Decode.string) value of
                Ok key ->
                    ( { model
                        | outcome = Succeeded ("Created " ++ key)
                        , place = Opened key
                        , detail = Feed.Waiting
                        , transitions = Feed.Waiting
                        , comments = Feed.Waiting
                        , draft = { project = model.draft.project, kind = model.draft.kind, summary = "", description = "", assignee = "Unassigned", sprint = "Backlog" }
                      }
                    , Cmd.none
                    )

                Err error ->
                    ( { model | outcome = Failed "Create" (Json.Decode.errorToString error) }, Cmd.none )

        Created (Err error) ->
            ( { model | outcome = Failed ("Create " ++ model.draft.summary) error }, Cmd.none )


known : Model -> List Issue
known model =
    Feed.withDefault [] model.board ++ Feed.withDefault [] model.backlog


people : Model -> List Person
people model =
    List.foldl
        (\one seen ->
            if List.any (\other -> other.account == one.account) seen then
                seen

            else
                seen ++ [ one ]
        )
        []
        (List.filterMap .assignee (known model))


sprints : Model -> List Sprint
sprints model =
    List.foldl
        (\one seen ->
            if List.any (\other -> other.id == one.id) seen then
                seen

            else
                seen ++ [ one ]
        )
        []
        (List.filterMap .sprint (known model))


view : Model -> Widget.Widget Msg
view model =
    let
        shown : (a -> Widget.Widget Msg) -> Feed.Feed a -> Widget.Widget Msg
        shown draw feed =
            case feed of
                Feed.Waiting ->
                    Widget.skeleton 4

                Feed.Ready data ->
                    draw data

                Feed.Refused error ->
                    Widget.notification Widget.Error "Jira refused" (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error "Jira answered something unexpected" report

        assigneeName : Issue -> String
        assigneeName one =
            Maybe.withDefault "Unassigned" (Maybe.map .name one.assignee)

        points : Maybe Float -> String
        points estimate =
            Maybe.withDefault "–" (Maybe.map (\value -> String.fromInt (round value)) estimate)

        priorityTag : String -> Widget.Widget Msg
        priorityTag priority =
            case priority of
                "Critical" ->
                    Widget.tag Widget.Magenta priority

                "Highest" ->
                    Widget.tag Widget.Magenta priority

                "High" ->
                    Widget.tag Widget.Purple priority

                _ ->
                    Widget.tag Widget.Gray priority

        statusTag : Status -> Widget.Widget Msg
        statusTag one =
            case one.category of
                Fresh ->
                    Widget.tag Widget.CoolGray one.name

                Underway ->
                    Widget.tag Widget.Blue one.name

                Finished ->
                    Widget.tag Widget.Green one.name

        kindTag : String -> Widget.Widget Msg
        kindTag kind =
            case kind of
                "Bug" ->
                    Widget.tag Widget.Red kind

                "Story" ->
                    Widget.tag Widget.Green kind

                _ ->
                    Widget.tag Widget.Blue kind

        createView : Model -> Widget.Widget Msg
        createView model =
            let
                draft =
                    model.draft

                projects =
                    List.map .key (Feed.withDefault [] model.projects)

                project =
                    if String.isEmpty draft.project then
                        Maybe.withDefault "" (List.head projects)

                    else
                        draft.project
            in
            Widget.form
                [ Widget.dropdown "Project" projects project (\choice -> Draw { draft | project = choice })
                , Widget.dropdown "Issue type" [ "Story", "Task", "Bug" ] draft.kind (\choice -> Draw { draft | kind = choice })
                , Widget.textInput "Summary" "What needs doing" (\typed -> Draw { draft | summary = typed })
                , Widget.textInput "Description" "Details, steps, links" (\typed -> Draw { draft | description = typed })
                , Widget.dropdown "Assignee" ("Unassigned" :: List.map .name (people model)) draft.assignee (\choice -> Draw { draft | assignee = choice })
                , Widget.dropdown "Sprint" (List.map .name (sprints model) ++ [ "Backlog" ]) draft.sprint (\choice -> Draw { draft | sprint = choice })
                ]
                "Create"
                Create

        issueView : Model -> String -> Widget.Widget Msg
        issueView model key =
            shown
                (\detail ->
                    let
                        one =
                            detail.issue

                        assignees =
                            "Unassigned" :: List.map .name (people model)

                        assign choice =
                            Edit key
                                (key ++ " assignee → " ++ choice)
                                [ ( "assignee"
                                  , people model
                                        |> List.filter (\other -> other.name == choice)
                                        |> List.head
                                        |> Maybe.map (\other -> Json.Encode.object [ ( "accountId", Json.Encode.string other.account ) ])
                                        |> Maybe.withDefault Json.Encode.null
                                  )
                                ]

                        planned =
                            sprints model

                        plan choice =
                            Edit key
                                (key ++ " → " ++ choice)
                                [ ( "customfield_10020"
                                  , planned
                                        |> List.filter (\sprint -> sprint.name == choice)
                                        |> List.head
                                        |> Maybe.map (\sprint -> Json.Encode.int sprint.id)
                                        |> Maybe.withDefault Json.Encode.null
                                  )
                                ]

                        document body =
                            Json.Encode.object
                                [ ( "type", Json.Encode.string "doc" )
                                , ( "version", Json.Encode.int 1 )
                                , ( "content"
                                  , Json.Encode.list
                                        (\paragraph ->
                                            Json.Encode.object
                                                [ ( "type", Json.Encode.string "paragraph" )
                                                , ( "content", Json.Encode.list (\line -> Json.Encode.object [ ( "type", Json.Encode.string "text" ), ( "text", Json.Encode.string line ) ]) [ paragraph ] )
                                                ]
                                        )
                                        (List.filter (\line -> line /= "") (String.lines body))
                                  )
                                ]
                    in
                    Widget.column
                        [ Widget.line [ kindTag one.kind, Widget.heading (one.key ++ " · " ++ one.summary) ]
                        , Widget.line [ statusTag one.status, priorityTag one.priority ]
                        , Widget.grid
                            [ ( 10
                              , Widget.column
                                    [ Widget.card "Description"
                                        (if String.isEmpty detail.description then
                                            Widget.muted "No description"

                                         else
                                            Widget.column (List.map Widget.text (String.lines detail.description))
                                        )
                                        []
                                    , Widget.details "Edit summary and description"
                                        (Widget.column
                                            [ Widget.field ("Summary: " ++ one.summary) (\summary -> Edit key (key ++ " summary") [ ( "summary", Json.Encode.string summary ) ])
                                            , Widget.textArea "New description, ⌘↵ to save" (\body -> Edit key (key ++ " description") [ ( "description", document body ) ])
                                            ]
                                        )
                                    , Widget.card "Comments"
                                        (shown
                                            (\list ->
                                                if List.isEmpty list then
                                                    Widget.muted "No comments yet"

                                                else
                                                    Widget.feed (List.map (\comment -> { title = comment.author, text = comment.body, meta = String.left 16 (String.replace "T" " " comment.created) }) list)
                                            )
                                            model.comments
                                        )
                                        [ Widget.textArea "Add a comment, ⌘↵ to send" (Reply key) ]
                                    ]
                              )
                            , ( 6
                              , Widget.card "Details"
                                    (Widget.keyValueWith
                                        [ ( "Status", statusTag one.status )
                                        , ( "Assignee", Widget.dropdown "Assignee" assignees (assigneeName one) assign )
                                        , ( "Reporter", Widget.text detail.reporter )
                                        , ( "Priority"
                                          , Widget.dropdown "Priority"
                                                [ "Critical", "High", "Medium", "Low" ]
                                                one.priority
                                                (\priority -> Edit key (key ++ " priority → " ++ priority) [ ( "priority", Json.Encode.object [ ( "name", Json.Encode.string priority ) ] ) ])
                                          )
                                        , ( "Sprint", Widget.dropdown "Sprint" (List.map .name planned ++ [ "Backlog" ]) (Maybe.withDefault "Backlog" (Maybe.map .name one.sprint)) plan )
                                        , ( "Story points"
                                          , Widget.dropdown "Story points"
                                                [ "1", "2", "3", "5", "8", "13" ]
                                                (points one.points)
                                                (\estimate -> Edit key (key ++ " points → " ++ estimate) [ ( "customfield_10016", Json.Encode.float (Maybe.withDefault 0 (String.toFloat estimate)) ) ])
                                          )
                                        , ( "Labels", Widget.line (List.map (Widget.tag Widget.Teal) detail.labels) )
                                        , ( "Created", Widget.text (String.left 16 (String.replace "T" " " detail.created)) )
                                        , ( "Updated", Widget.text (String.left 16 (String.replace "T" " " detail.updated)) )
                                        ]
                                    )
                                    []
                              )
                            ]
                        ]
                )
                model.detail

        backlogView : Model -> Widget.Widget Msg
        backlogView model =
            let
                planned =
                    sprints model

                choices =
                    List.map .name planned ++ [ "Backlog" ]

                plan one choice =
                    Edit one.key
                        (one.key ++ " → " ++ choice)
                        [ ( "customfield_10020"
                          , planned
                                |> List.filter (\sprint -> sprint.name == choice)
                                |> List.head
                                |> Maybe.map (\sprint -> Json.Encode.int sprint.id)
                                |> Maybe.withDefault Json.Encode.null
                          )
                        ]

                rows list =
                    Widget.table [ "Key", "Type", "Summary", "Status", "Assignee", "Points", "Sprint" ]
                        (List.map
                            (\one ->
                                [ Widget.link one.key (Go (Opened one.key))
                                , kindTag one.kind
                                , Widget.text one.summary
                                , statusTag one.status
                                , Widget.text (assigneeName one)
                                , Widget.text (points one.points)
                                , Widget.dropdown "Sprint" choices (Maybe.withDefault "Backlog" (Maybe.map .name one.sprint)) (plan one)
                                ]
                            )
                            list
                        )

                section sprint =
                    let
                        inside =
                            List.filter (\one -> Maybe.map .id one.sprint == Just sprint.id) (known model)
                    in
                    { label =
                        sprint.name
                            ++ (case sprint.phase of
                                    Running ->
                                        " · active"

                                    Planned ->
                                        " · planned"

                                    Completed ->
                                        " · closed"
                               )
                    , aside = [ Widget.tag Widget.Gray (String.fromInt (List.length inside) ++ " issues · " ++ String.fromInt (round (List.sum (List.filterMap .points inside))) ++ " pts") ]
                    , body = Widget.column [ Widget.muted sprint.goal, rows inside ]
                    }

                unplanned =
                    List.filter (\one -> one.sprint == Nothing) (Feed.withDefault [] model.backlog)
            in
            Widget.accordionWith
                (List.map section planned
                    ++ [ { label = "Backlog"
                         , aside = [ Widget.tag Widget.Gray (String.fromInt (List.length unplanned) ++ " issues") ]
                         , body = rows unplanned
                         }
                       ]
                )

        boardView : Model -> List Issue -> Widget.Widget Msg
        boardView model list =
            let
                columns =
                    List.foldl
                        (\one seen ->
                            if List.any (\other -> other.name == one.status.name) seen then
                                seen

                            else
                                seen ++ [ one.status ]
                        )
                        []
                        list
                        |> List.sortBy
                            (\one ->
                                ( case one.category of
                                    Fresh ->
                                        0

                                    Underway ->
                                        1

                                    Finished ->
                                        2
                                , one.name
                                )
                            )

                total =
                    List.sum (List.filterMap .points list)

                done =
                    List.sum (List.filterMap .points (List.filter (\one -> one.status.category == Finished) list))

                card one =
                    Widget.tile
                        [ Widget.line [ kindTag one.kind, Widget.link one.key (Go (Opened one.key)), priorityTag one.priority ]
                        , Widget.text one.summary
                        , Widget.line [ Widget.avatar (assigneeName one), Widget.muted (assigneeName one ++ " · " ++ points one.points ++ " pts") ]
                        , Widget.dropdown "Status" (List.map .name columns) one.status.name (Move one.key)
                        ]
            in
            Widget.column
                [ Widget.progress "Story points done" (round done) (round total)
                , Widget.kanban
                    (List.map
                        (\column ->
                            { title = column.name
                            , cards = List.map card (List.filter (\one -> one.status.name == column.name) list)
                            }
                        )
                        columns
                    )
                ]

        issueTable : List Issue -> Widget.Widget Msg
        issueTable list =
            if List.isEmpty list then
                Widget.emptyState Widget.NoData "No issues" "Nothing matches here." []

            else
                Widget.table [ "Key", "Type", "Summary", "Status", "Assignee", "Priority", "Points" ]
                    (List.map
                        (\one ->
                            [ Widget.link one.key (Go (Opened one.key))
                            , kindTag one.kind
                            , Widget.text one.summary
                            , statusTag one.status
                            , Widget.text (assigneeName one)
                            , priorityTag one.priority
                            , Widget.text (points one.points)
                            ]
                        )
                        list
                    )

        siteName =
            Maybe.withDefault "Jira" (List.head (List.map .name (Feed.withDefault [] model.sites)))

        project =
            List.head (Feed.withDefault [] model.projects)

        projectName =
            Maybe.withDefault "Project" (Maybe.map .name project)

        active =
            List.head (List.filter (\sprint -> sprint.phase == Running) (sprints model))

        notice =
            case model.outcome of
                Quiet ->
                    []

                Pending label ->
                    [ Widget.loading Widget.Active label ]

                Succeeded label ->
                    [ Widget.notification Widget.Success "Done" label ]

                Failed label error ->
                    [ Widget.notification Widget.Error label error ]

        crumbs trail =
            Widget.breadcrumb (( siteName, Go Home ) :: ( projectName, Go Home ) :: trail)

        body =
            case model.place of
                Home ->
                    Widget.tabs
                        [ ( "Board", shown (boardView model) model.board )
                        , ( "Backlog", backlogView model )
                        , ( "Search"
                          , Widget.column
                                [ Widget.search "JQL, like assignee = currentUser() AND statusCategory != Done" Search
                                , if String.isEmpty model.query then
                                    Widget.muted "Type a JQL query to search issues."

                                  else
                                    shown issueTable model.found
                                ]
                          )
                        ]

                Opened key ->
                    Widget.column [ crumbs [ ( key, Go (Opened key) ) ], issueView model key ]

                Creating ->
                    Widget.column [ crumbs [ ( "Create issue", Go Creating ) ], createView model ]
    in
    Widget.screen "Jira"
        (Widget.page
            { title = projectName
            , subtitle =
                Maybe.withDefault siteName
                    (Maybe.map (\sprint -> sprint.name ++ " · " ++ sprint.goal) active)
            , actions =
                case model.place of
                    Opened key ->
                        List.map (\transition -> Widget.tonedButton Widget.Normal transition.name (Transit key transition)) (Feed.withDefault [] model.transitions)

                    Home ->
                        [ Widget.button "Create issue" (Go Creating) ]

                    Creating ->
                        []
            , body = Widget.column (notice ++ [ body ])
            }
        )
