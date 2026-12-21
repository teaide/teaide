module GitlabApp exposing (main)

import Feed
import Gitlab
import Json.Decode
import Json.Encode
import Live
import Widget


{-| Where a merge request stands.
-}
type Merge
    = Open
    | Merged
    | Shut


{-| Where a pipeline or a job stands.
-}
type Run
    = Queued
    | Active
    | Passed
    | Broken
    | Stopped
    | Skipped


type alias Request =
    { iid : Int, title : String, state : Merge, author : String, source : String, target : String, status : String, updated : String }


type alias Edit =
    { path : String, additions : Int, deletions : Int, patch : String }


type alias Note =
    { author : String, created : String, body : String }


type alias Review =
    { request : Request, description : String, sha : String, changes : List Edit, notes : List Note, approvers : List String, pipelines : List Pipeline }


type alias Pipeline =
    { id : Int, ref : String, run : Run, seconds : Int, author : String, created : String }


type alias Job =
    { id : Int, name : String, stage : String, run : Run, seconds : Int }


type alias Item =
    { iid : Int, title : String, state : String, author : String, assignees : List String, labels : List String, created : String }


type alias Ticket =
    { item : Item, description : String, notes : List Note }


{-| Which screen the page shows.
-}
type Place
    = Home
    | AtRequest Int
    | AtPipeline Int (Maybe Int)
    | AtItem Int
    | Filing


{-| What the person asks GitLab to change.
-}
type Change
    = Approve Int String
    | Merge Int String
    | CloseRequest Int
    | ReopenRequest Int
    | Remark Int String
    | Retry Int
    | Cancel Int
    | CloseItem Int
    | ReopenItem Int
    | Reply Int String


{-| The last change asked of GitLab and how it ended.
-}
type Outcome
    = Quiet
    | Pending String
    | Succeeded String
    | Failed String String


type alias Model =
    { projects : List String
    , filter : String
    , requests : Feed.Feed (List Request)
    , pipelines : Feed.Feed (List Pipeline)
    , items : Feed.Feed (List Item)
    , place : Place
    , review : Feed.Feed Review
    , jobs : Feed.Feed (List Job)
    , log : Feed.Feed String
    , ticket : Feed.Feed Ticket
    , title : String
    , outcome : Outcome
    }


type Msg
    = GotProjects Json.Decode.Value
    | GotRequests Json.Decode.Value
    | GotPipelines Json.Decode.Value
    | GotItems Json.Decode.Value
    | GotReview Json.Decode.Value
    | GotJobs Json.Decode.Value
    | GotLog Json.Decode.Value
    | GotTicket Json.Decode.Value
    | Go Place
    | Filter String
    | Do Change
    | Done Change (Result String Json.Decode.Value)
    | Title String
    | File String
    | Filed (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { projects = []
              , filter = "opened"
              , requests = Feed.Waiting
              , pipelines = Feed.Waiting
              , items = Feed.Waiting
              , place = Home
              , review = Feed.Waiting
              , jobs = Feed.Waiting
              , log = Feed.Waiting
              , ticket = Feed.Waiting
              , title = ""
              , outcome = Quiet
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        text key value =
            ( key, Json.Encode.string value )

        facets names =
            ( "include", Json.Encode.list Json.Encode.string names )
    in
    Sub.batch
        (Gitlab.listProjectsFeed (Json.Encode.object []) GotProjects
            :: List.concatMap
                (\project ->
                    [ Gitlab.listMergeRequestsFeed (Json.Encode.object [ text "project_id" project, text "state" model.filter ]) GotRequests
                    , Gitlab.listPipelinesFeed (Json.Encode.object [ text "id" project ]) GotPipelines
                    , Gitlab.listWorkItemsFeed (Json.Encode.object [ text "project_id" project, text "state" "all" ]) GotItems
                    ]
                        ++ (case model.place of
                                AtRequest iid ->
                                    [ Gitlab.getMergeRequestFeed
                                        (Json.Encode.object
                                            [ text "project_id" project
                                            , ( "merge_request_iid", Json.Encode.int iid )
                                            , facets [ "diffs", "notes", "pipelines", "approvals" ]
                                            , text "detail" "full_patch"
                                            ]
                                        )
                                        GotReview
                                    ]

                                AtPipeline id job ->
                                    Gitlab.getPipelineFeed (Json.Encode.object [ text "id" project, ( "pipeline_id", Json.Encode.int id ), facets [ "jobs" ] ]) GotJobs
                                        :: List.map
                                            (\picked -> Gitlab.getJobFeed (Json.Encode.object [ text "id" project, ( "job_id", Json.Encode.int picked ), facets [ "log" ] ]) GotLog)
                                            (List.filterMap identity [ job ])

                                AtItem iid ->
                                    [ Gitlab.getWorkItemFeed (Json.Encode.object [ text "project_id" project, ( "work_item_iid", Json.Encode.int iid ), facets [ "notes" ] ]) GotTicket ]

                                Home ->
                                    []

                                Filing ->
                                    []
                           )
                )
                model.projects
        )


either : String -> String -> Json.Decode.Decoder String
either camel snake =
    Json.Decode.oneOf [ Json.Decode.field camel Json.Decode.string, Json.Decode.field snake Json.Decode.string, Json.Decode.succeed "" ]


rows : List String -> Json.Decode.Decoder a -> Json.Decode.Decoder (List a)
rows names decoder =
    Json.Decode.oneOf (List.map (\name -> Json.Decode.field name (Json.Decode.list decoder)) names ++ [ Json.Decode.list decoder ])


person : Json.Decode.Decoder String
person =
    Json.Decode.oneOf [ Json.Decode.field "name" Json.Decode.string, Json.Decode.field "username" Json.Decode.string, Json.Decode.string ]


run : Json.Decode.Decoder Run
run =
    Json.Decode.field "status" Json.Decode.string
        |> Json.Decode.map
            (\status ->
                case String.toLower status of
                    "running" ->
                        Active

                    "success" ->
                        Passed

                    "failed" ->
                        Broken

                    "canceled" ->
                        Stopped

                    "skipped" ->
                        Skipped

                    _ ->
                        Queued
            )


request : Json.Decode.Decoder Request
request =
    Json.Decode.map8 Request
        (Json.Decode.field "iid" (Json.Decode.oneOf [ Json.Decode.int, Json.Decode.string |> Json.Decode.map (String.toInt >> Maybe.withDefault 0) ]))
        (Json.Decode.field "title" Json.Decode.string)
        (Json.Decode.field "state" Json.Decode.string
            |> Json.Decode.map
                (\state ->
                    case String.toLower state of
                        "merged" ->
                            Merged

                        "closed" ->
                            Shut

                        _ ->
                            Open
                )
        )
        (Json.Decode.oneOf [ Json.Decode.field "author" person, Json.Decode.succeed "" ])
        (either "sourceBranch" "source_branch")
        (either "targetBranch" "target_branch")
        (either "detailedMergeStatus" "detailed_merge_status")
        (either "updatedAt" "updated_at")


pipeline : Json.Decode.Decoder Pipeline
pipeline =
    Json.Decode.map6 Pipeline
        (Json.Decode.field "id" Json.Decode.int)
        (Json.Decode.field "ref" Json.Decode.string)
        run
        (Json.Decode.oneOf [ Json.Decode.field "duration" Json.Decode.int, Json.Decode.succeed 0 ])
        (Json.Decode.oneOf [ Json.Decode.field "user" person, Json.Decode.succeed "" ])
        (either "createdAt" "created_at")


note : Json.Decode.Decoder Note
note =
    Json.Decode.map3 Note (Json.Decode.oneOf [ Json.Decode.field "author" person, Json.Decode.succeed "" ]) (either "createdAt" "created_at") (Json.Decode.field "body" Json.Decode.string)


item : Json.Decode.Decoder Item
item =
    Json.Decode.map7 Item
        (Json.Decode.field "iid" (Json.Decode.oneOf [ Json.Decode.int, Json.Decode.string |> Json.Decode.map (String.toInt >> Maybe.withDefault 0) ]))
        (Json.Decode.field "title" Json.Decode.string)
        (Json.Decode.field "state" Json.Decode.string |> Json.Decode.map String.toLower)
        (Json.Decode.oneOf [ Json.Decode.field "author" person, Json.Decode.succeed "" ])
        (Json.Decode.oneOf [ Json.Decode.field "assignees" (rows [ "nodes" ] person), Json.Decode.succeed [] ])
        (Json.Decode.oneOf [ Json.Decode.field "labels" (rows [ "nodes" ] (Json.Decode.oneOf [ Json.Decode.string, Json.Decode.field "title" Json.Decode.string ])), Json.Decode.succeed [] ])
        (either "createdAt" "created_at")


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        project =
            List.map (\path -> ( "project_id", Json.Encode.string path )) model.projects

        facet name decoder fallback =
            Json.Decode.oneOf [ Json.Decode.field name decoder, Json.Decode.succeed fallback ]
    in
    case msg of
        GotProjects value ->
            ( { model
                | projects =
                    List.take 1
                        (Result.withDefault []
                            (Json.Decode.decodeValue
                                (rows [ "projects", "nodes" ] (Json.Decode.oneOf [ Json.Decode.field "fullPath" Json.Decode.string, Json.Decode.field "path_with_namespace" Json.Decode.string ]))
                                value
                            )
                        )
              }
            , Cmd.none
            )

        GotRequests value ->
            ( { model | requests = Feed.decode (rows [ "merge_requests", "nodes" ] request) value }, Cmd.none )

        GotPipelines value ->
            ( { model | pipelines = Feed.decode (rows [ "pipelines" ] pipeline) value }, Cmd.none )

        GotItems value ->
            ( { model | items = Feed.decode (rows [ "work_items", "nodes" ] item) value }, Cmd.none )

        GotReview value ->
            ( { model
                | review =
                    Feed.decode
                        (Json.Decode.map7 Review
                            request
                            (facet "description" Json.Decode.string "")
                            (either "diffHeadSha" "diff_head_sha")
                            (facet "diffs"
                                (rows [ "nodes" ]
                                    (Json.Decode.map4 Edit
                                        (either "new_path" "newPath")
                                        (facet "additions" Json.Decode.int 0)
                                        (facet "deletions" Json.Decode.int 0)
                                        (facet "diff" Json.Decode.string "")
                                    )
                                )
                                []
                            )
                            (facet "notes" (rows [ "nodes" ] note) [])
                            (Json.Decode.oneOf [ Json.Decode.at [ "approvals", "approvedBy" ] (rows [ "nodes" ] person), Json.Decode.succeed [] ])
                            (facet "pipelines" (rows [ "nodes" ] pipeline) [])
                        )
                        value
              }
            , Cmd.none
            )

        GotJobs value ->
            ( { model
                | jobs =
                    Feed.decode
                        (Json.Decode.field "jobs"
                            (rows [ "nodes" ]
                                (Json.Decode.map5 Job
                                    (Json.Decode.field "id" Json.Decode.int)
                                    (Json.Decode.field "name" Json.Decode.string)
                                    (Json.Decode.field "stage" Json.Decode.string)
                                    run
                                    (facet "duration" Json.Decode.int 0)
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotLog value ->
            ( { model | log = Feed.decode (facet "log" Json.Decode.string "") value }, Cmd.none )

        GotTicket value ->
            ( { model | ticket = Feed.decode (Json.Decode.map3 Ticket item (facet "description" Json.Decode.string "") (facet "notes" (rows [ "nodes" ] note) [])) value }, Cmd.none )

        Go place ->
            ( case ( model.place, place ) of
                ( AtPipeline before _, AtPipeline after _ ) ->
                    if before == after then
                        { model | place = place, log = Feed.Waiting }

                    else
                        { model | place = place, jobs = Feed.Waiting, log = Feed.Waiting }

                _ ->
                    { model | place = place, review = Feed.Waiting, jobs = Feed.Waiting, log = Feed.Waiting, ticket = Feed.Waiting }
            , Cmd.none
            )

        Filter state ->
            ( { model | filter = state, requests = Feed.Waiting }, Cmd.none )

        Do change ->
            let
                about iid more =
                    Json.Encode.object (project ++ ( "merge_request_iid", Json.Encode.int iid ) :: more)

                rerun id action =
                    Gitlab.savePipeline (Json.Encode.object (project ++ [ ( "pipeline_id", Json.Encode.int id ), ( "action", Json.Encode.string action ) ]))

                on iid more =
                    Json.Encode.object (project ++ ( "work_item_iid", Json.Encode.int iid ) :: more)

                text key value =
                    ( key, Json.Encode.string value )
            in
            ( { model | outcome = Pending (label change) }
            , Live.attempt (Done change)
                (case change of
                    Approve iid sha ->
                        Gitlab.saveMergeRequestReview (about iid [ text "method" "approve", text "sha" sha ])

                    Merge iid sha ->
                        Gitlab.acceptMergeRequest (about iid [ text "sha" sha ])

                    CloseRequest iid ->
                        Gitlab.saveMergeRequest (about iid [ text "state_event" "close" ])

                    ReopenRequest iid ->
                        Gitlab.saveMergeRequest (about iid [ text "state_event" "reopen" ])

                    Remark iid body ->
                        Gitlab.saveMergeRequestReview (about iid [ text "method" "create_note", text "body" body ])

                    Retry id ->
                        rerun id "retry"

                    Cancel id ->
                        rerun id "cancel"

                    CloseItem iid ->
                        Gitlab.saveWorkItem (on iid [ text "state" "closed" ])

                    ReopenItem iid ->
                        Gitlab.saveWorkItem (on iid [ text "state" "opened" ])

                    Reply iid body ->
                        Gitlab.saveNote (on iid [ text "body" body ])
                )
            )

        Done change (Ok _) ->
            ( { model | outcome = Succeeded (label change) }, Cmd.none )

        Done change (Err error) ->
            ( { model | outcome = Failed (label change) error }, Cmd.none )

        Title typed ->
            ( { model | title = typed }, Cmd.none )

        File description ->
            if String.isEmpty (String.trim model.title) then
                ( { model | outcome = Failed "Not created" "An issue needs a title" }, Cmd.none )

            else
                ( { model | outcome = Pending ("Create " ++ model.title) }
                , Live.attempt Filed
                    (Gitlab.saveWorkItem
                        (Json.Encode.object
                            (project ++ [ ( "title", Json.Encode.string model.title ), ( "type_name", Json.Encode.string "Issue" ), ( "description", Json.Encode.string description ) ])
                        )
                    )
                )

        Filed (Ok value) ->
            case Json.Decode.decodeValue item value of
                Ok created ->
                    ( { model | outcome = Succeeded ("Created #" ++ String.fromInt created.iid), place = AtItem created.iid, ticket = Feed.Waiting, title = "" }, Cmd.none )

                Err error ->
                    ( { model | outcome = Failed "Create" (Json.Decode.errorToString error) }, Cmd.none )

        Filed (Err error) ->
            ( { model | outcome = Failed ("Create " ++ model.title) error }, Cmd.none )


label : Change -> String
label change =
    case change of
        Approve iid _ ->
            "Approve !" ++ String.fromInt iid

        Merge iid _ ->
            "Merge !" ++ String.fromInt iid

        CloseRequest iid ->
            "Close !" ++ String.fromInt iid

        ReopenRequest iid ->
            "Reopen !" ++ String.fromInt iid

        Remark iid _ ->
            "Comment on !" ++ String.fromInt iid

        Retry id ->
            "Retry pipeline #" ++ String.fromInt id

        Cancel id ->
            "Cancel pipeline #" ++ String.fromInt id

        CloseItem iid ->
            "Close #" ++ String.fromInt iid

        ReopenItem iid ->
            "Reopen #" ++ String.fromInt iid

        Reply iid _ ->
            "Comment on #" ++ String.fromInt iid


view : Model -> Widget.Widget Msg
view model =
    let
        projectName =
            Maybe.withDefault "GitLab" (List.head model.projects)

        when stamp =
            String.left 16 (String.replace "T" " " stamp)

        runTag state =
            case state of
                Queued ->
                    Widget.tag Widget.Gray "created"

                Active ->
                    Widget.tag Widget.Blue "running"

                Passed ->
                    Widget.tag Widget.Green "passed"

                Broken ->
                    Widget.tag Widget.Red "failed"

                Stopped ->
                    Widget.tag Widget.WarmGray "canceled"

                Skipped ->
                    Widget.tag Widget.CoolGray "skipped"

        mergeTag state =
            case state of
                Open ->
                    Widget.tag Widget.Green "open"

                Merged ->
                    Widget.tag Widget.Blue "merged"

                Shut ->
                    Widget.tag Widget.Red "closed"

        shown draw feed =
            case feed of
                Feed.Waiting ->
                    Widget.skeleton 4

                Feed.Ready data ->
                    draw data

                Feed.Refused error ->
                    Widget.notification Widget.Error "GitLab refused" (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error "GitLab answered something unexpected" report

        notes list =
            if List.isEmpty list then
                Widget.muted "No comments yet"

            else
                Widget.feed (List.map (\one -> { title = one.author, text = one.body, meta = when one.created }) list)

        pipelineTable list =
            Widget.table [ "Pipeline", "Status", "Branch", "Triggered by", "Created", "Duration" ]
                (List.map
                    (\one ->
                        [ Widget.link ("#" ++ String.fromInt one.id) (Go (AtPipeline one.id Nothing))
                        , runTag one.run
                        , Widget.code one.ref
                        , Widget.text one.author
                        , Widget.muted (when one.created)
                        , Widget.muted (String.fromInt one.seconds ++ " s")
                        ]
                    )
                    list
                )

        requestPage review =
            let
                one =
                    review.request

                mark =
                    "!" ++ String.fromInt one.iid
            in
            Widget.column
                [ Widget.heading (mark ++ " · " ++ one.title)
                , Widget.line [ mergeTag one.state, Widget.tag Widget.Purple one.status, Widget.muted (one.author ++ " wants to merge"), Widget.code one.source, Widget.muted "into", Widget.code one.target ]
                , case one.state of
                    Open ->
                        Widget.line
                            [ Widget.button "Approve" (Do (Approve one.iid review.sha))
                            , Widget.tonedButton Widget.Good "Merge" (Do (Merge one.iid review.sha))
                            , Widget.tonedButton Widget.Danger "Close" (Do (CloseRequest one.iid))
                            ]

                    Shut ->
                        Widget.line [ Widget.tonedButton Widget.Normal "Reopen" (Do (ReopenRequest one.iid)) ]

                    Merged ->
                        Widget.none
                , Widget.tabs
                    [ ( "Overview"
                      , Widget.column
                            [ Widget.column (List.map Widget.text (String.lines review.description))
                            , Widget.keyValue
                                [ ( "Approved by"
                                  , if List.isEmpty review.approvers then
                                        "Nobody yet"

                                    else
                                        String.join ", " review.approvers
                                  )
                                , ( "Updated", when one.updated )
                                ]
                            , Widget.label "Pipelines"
                            , pipelineTable review.pipelines
                            ]
                      )
                    , ( "Changes " ++ String.fromInt (List.length review.changes)
                      , Widget.column
                            (List.concatMap
                                (\change ->
                                    [ Widget.line
                                        [ Widget.label change.path
                                        , Widget.toned Widget.Good ("+" ++ String.fromInt change.additions)
                                        , Widget.toned Widget.Danger ("−" ++ String.fromInt change.deletions)
                                        ]
                                    , Widget.editor (change.path ++ ".diff") "diff" change.patch
                                    ]
                                )
                                review.changes
                            )
                      )
                    , ( "Discussion " ++ String.fromInt (List.length review.notes)
                      , Widget.column
                            [ notes review.notes
                            , Widget.textArea "Write a comment, ⌘↵ to send" (\body -> Do (Remark one.iid body))
                            ]
                      )
                    ]
                ]

        pipelinePage id picked jobs =
            let
                state =
                    Feed.withDefault [] model.pipelines |> List.filter (\one -> one.id == id) |> List.head |> Maybe.map .run |> Maybe.withDefault Queued
            in
            Widget.column
                [ Widget.line
                    (Widget.heading ("Pipeline #" ++ String.fromInt id)
                        :: runTag state
                        :: (case state of
                                Broken ->
                                    [ Widget.button "Retry" (Do (Retry id)) ]

                                Stopped ->
                                    [ Widget.button "Retry" (Do (Retry id)) ]

                                Active ->
                                    [ Widget.tonedButton Widget.Danger "Cancel" (Do (Cancel id)) ]

                                Queued ->
                                    [ Widget.tonedButton Widget.Danger "Cancel" (Do (Cancel id)) ]

                                Passed ->
                                    []

                                Skipped ->
                                    []
                           )
                    )
                , Widget.table [ "Job", "Status", "Duration", "" ]
                    (List.map
                        (\job -> [ Widget.column [ Widget.text job.name, Widget.muted job.stage ], runTag job.run, Widget.muted (String.fromInt job.seconds ++ " s"), Widget.link "Log" (Go (AtPipeline id (Just job.id))) ])
                        jobs
                    )
                , case picked of
                    Just job ->
                        shown (\log -> Widget.editor ("job-" ++ String.fromInt job ++ ".log") "text" log) model.log

                    Nothing ->
                        Widget.muted "Pick a job to read its log."
                ]

        itemPage ticket =
            let
                one =
                    ticket.item

                mark =
                    "#" ++ String.fromInt one.iid
            in
            Widget.column
                [ Widget.heading (mark ++ " · " ++ one.title)
                , Widget.line
                    (Widget.tag
                        (if one.state == "closed" then
                            Widget.Purple

                         else
                            Widget.Green
                        )
                        one.state
                        :: List.map (Widget.tag Widget.Teal) one.labels
                        ++ [ Widget.muted (one.author ++ " · " ++ when one.created) ]
                    )
                , if one.state == "closed" then
                    Widget.tonedButton Widget.Normal "Reopen issue" (Do (ReopenItem one.iid))

                  else
                    Widget.tonedButton Widget.Normal "Close issue" (Do (CloseItem one.iid))
                , Widget.column (List.map Widget.text (String.lines ticket.description))
                , Widget.keyValue [ ( "Assignees", String.join ", " one.assignees ) ]
                , Widget.label "Activity"
                , notes ticket.notes
                , Widget.textArea "Write a comment, ⌘↵ to send" (\body -> Do (Reply one.iid body))
                ]

        crumbs trail =
            Widget.breadcrumb (( projectName, Go Home ) :: trail)
    in
    Widget.screen "GitLab"
        (Widget.page
            { title = projectName
            , subtitle = "GitLab"
            , actions =
                case model.place of
                    Home ->
                        [ Widget.button "New issue" (Go Filing) ]

                    _ ->
                        []
            , body =
                Widget.column
                    ((case model.outcome of
                        Quiet ->
                            []

                        Pending label ->
                            [ Widget.loading Widget.Active label ]

                        Succeeded label ->
                            [ Widget.notification Widget.Success "Done" label ]

                        Failed label error ->
                            [ Widget.notification Widget.Error label error ]
                     )
                        ++ [ case model.place of
                                Home ->
                                    Widget.tabs
                                        [ ( "Merge requests"
                                          , Widget.column
                                                [ Widget.dropdown "State" [ "opened", "merged", "closed", "all" ] model.filter Filter
                                                , shown
                                                    (\list ->
                                                        Widget.table [ "", "Title", "State", "Merge status", "Author", "Branch", "Updated" ]
                                                            (List.map
                                                                (\one ->
                                                                    [ Widget.link ("!" ++ String.fromInt one.iid) (Go (AtRequest one.iid))
                                                                    , Widget.text one.title
                                                                    , mergeTag one.state
                                                                    , Widget.muted one.status
                                                                    , Widget.text one.author
                                                                    , Widget.code one.source
                                                                    , Widget.muted (when one.updated)
                                                                    ]
                                                                )
                                                                list
                                                            )
                                                    )
                                                    model.requests
                                                ]
                                          )
                                        , ( "Pipelines", shown pipelineTable model.pipelines )
                                        , ( "Issues"
                                          , shown
                                                (\list ->
                                                    Widget.table [ "", "Title", "State", "Labels", "Assignees", "Created" ]
                                                        (List.map
                                                            (\one ->
                                                                [ Widget.link ("#" ++ String.fromInt one.iid) (Go (AtItem one.iid))
                                                                , Widget.text one.title
                                                                , Widget.muted one.state
                                                                , Widget.line (List.map (Widget.tag Widget.Teal) one.labels)
                                                                , Widget.text (String.join ", " one.assignees)
                                                                , Widget.muted (when one.created)
                                                                ]
                                                            )
                                                            list
                                                        )
                                                )
                                                model.items
                                          )
                                        ]

                                AtRequest iid ->
                                    Widget.column [ crumbs [ ( "Merge requests", Go Home ), ( "!" ++ String.fromInt iid, Go (AtRequest iid) ) ], shown requestPage model.review ]

                                AtPipeline id job ->
                                    Widget.column [ crumbs [ ( "Pipelines", Go Home ), ( "#" ++ String.fromInt id, Go (AtPipeline id Nothing) ) ], shown (pipelinePage id job) model.jobs ]

                                AtItem iid ->
                                    Widget.column [ crumbs [ ( "Issues", Go Home ), ( "#" ++ String.fromInt iid, Go (AtItem iid) ) ], shown itemPage model.ticket ]

                                Filing ->
                                    Widget.column
                                        [ crumbs [ ( "New issue", Go Filing ) ]
                                        , Widget.textInput "Title" "Issue title" Title
                                        , Widget.textArea "Description in Markdown, ⌘↵ to create" File
                                        ]
                           ]
                    )
            }
        )
