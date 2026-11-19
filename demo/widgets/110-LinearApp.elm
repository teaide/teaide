module LinearApp exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Linear
import Live
import Widget


{-| Linear's status types, which order a team's columns.
-}
type Kind
    = Icebox
    | Unstarted
    | Started
    | Completed
    | Canceled


type alias Status =
    { name : String, kind : Kind }


type alias Team =
    { id : String, name : String }


type alias Issue =
    { id : String
    , title : String
    , status : Status
    , priority : Int
    , assignee : Maybe String
    , project : Maybe String
    , cycle : Maybe String
    , description : String
    }


{-| Whether a cycle is the one the team works in now.
-}
type Timing
    = Running
    | Elsewhen


type alias Cycle =
    { name : String, starts : String, ends : String, timing : Timing }


type alias Project =
    { name : String, state : String, lead : String, target : String, summary : String }


type alias Note =
    { author : String, created : String, body : String }


{-| Which screen the page shows: the tabs, one issue, or the new issue form.
-}
type Place
    = Home
    | Opened String
    | Creating


{-| The last change asked of Linear and how it ended.
-}
type Outcome
    = Quiet
    | Pending String
    | Succeeded String
    | Failed String String


type alias Draft =
    { title : String, description : String, priority : String }


type alias Model =
    { teams : Feed.Feed (List Team)
    , statuses : Feed.Feed (List Status)
    , issues : Feed.Feed (List Issue)
    , mine : Feed.Feed (List Issue)
    , cycles : Feed.Feed (List Cycle)
    , projects : Feed.Feed (List Project)
    , users : Feed.Feed (List String)
    , place : Place
    , detail : Feed.Feed Issue
    , notes : Feed.Feed (List Note)
    , outcome : Outcome
    , draft : Draft
    }


type Msg
    = GotTeams Json.Decode.Value
    | GotStatuses Json.Decode.Value
    | GotIssues Json.Decode.Value
    | GotMine Json.Decode.Value
    | GotCycles Json.Decode.Value
    | GotProjects Json.Decode.Value
    | GotUsers Json.Decode.Value
    | GotDetail Json.Decode.Value
    | GotNotes Json.Decode.Value
    | Go Place
    | Save String String (List ( String, Json.Encode.Value ))
    | Reply String String
    | Changed String (Result String Json.Decode.Value)
    | Draw Draft
    | Create
    | Created (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { teams = Feed.Waiting
              , statuses = Feed.Waiting
              , issues = Feed.Waiting
              , mine = Feed.Waiting
              , cycles = Feed.Waiting
              , projects = Feed.Waiting
              , users = Feed.Waiting
              , place = Home
              , detail = Feed.Waiting
              , notes = Feed.Waiting
              , outcome = Quiet
              , draft = { title = "", description = "", priority = "No priority" }
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                let
                    text key value =
                        ( key, Json.Encode.string value )
                in
                Sub.batch
                    (Linear.listTeamsFeed (Json.Encode.object []) GotTeams
                        :: Linear.listIssuesFeed (Json.Encode.object [ text "assignee" "me", ( "limit", Json.Encode.int 100 ) ]) GotMine
                        :: Linear.listUsersFeed (Json.Encode.object []) GotUsers
                        :: List.concatMap
                            (\team ->
                                [ Linear.listIssueStatusesFeed (Json.Encode.object [ text "team" team.id ]) GotStatuses
                                , Linear.listIssuesFeed (Json.Encode.object [ text "team" team.id, ( "limit", Json.Encode.int 100 ) ]) GotIssues
                                , Linear.listCyclesFeed (Json.Encode.object [ text "teamId" team.id ]) GotCycles
                                , Linear.listProjectsFeed (Json.Encode.object [ text "team" team.id ]) GotProjects
                                ]
                            )
                            (List.take 1 (Feed.withDefault [] model.teams))
                        ++ (case model.place of
                                Opened id ->
                                    [ Linear.getIssueFeed (Json.Encode.object [ text "id" id ]) GotDetail
                                    , Linear.listCommentsFeed (Json.Encode.object [ text "issueId" id ]) GotNotes
                                    ]

                                Home ->
                                    []

                                Creating ->
                                    []
                           )
                    )
        }


many : String -> Json.Decode.Decoder a -> Json.Decode.Decoder (List a)
many name decoder =
    Json.Decode.oneOf [ Json.Decode.field name (Json.Decode.list decoder), Json.Decode.list decoder ]


kind : Json.Decode.Decoder Kind
kind =
    Json.Decode.string
        |> Json.Decode.map
            (\name ->
                case name of
                    "backlog" ->
                        Icebox

                    "triage" ->
                        Icebox

                    "started" ->
                        Started

                    "completed" ->
                        Completed

                    "canceled" ->
                        Canceled

                    _ ->
                        Unstarted
            )


issue : Json.Decode.Decoder Issue
issue =
    let
        optional name =
            Json.Decode.oneOf [ Json.Decode.field name (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ]
    in
    Json.Decode.map8 Issue
        (Json.Decode.oneOf [ Json.Decode.field "identifier" Json.Decode.string, Json.Decode.field "id" Json.Decode.string ])
        (Json.Decode.field "title" Json.Decode.string)
        (Json.Decode.map2 Status
            (Json.Decode.field "status" Json.Decode.string)
            (Json.Decode.oneOf [ Json.Decode.field "statusType" kind, Json.Decode.succeed Unstarted ])
        )
        (Json.Decode.oneOf [ Json.Decode.at [ "priority", "value" ] Json.Decode.int, Json.Decode.field "priority" Json.Decode.int, Json.Decode.succeed 0 ])
        (optional "assignee")
        (optional "project")
        (optional "cycle")
        (Json.Decode.oneOf [ Json.Decode.field "description" Json.Decode.string, Json.Decode.succeed "" ])


priorities : List String
priorities =
    [ "No priority", "Urgent", "High", "Medium", "Low" ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        text name =
            Json.Decode.field name Json.Decode.string
    in
    case msg of
        GotTeams value ->
            ( { model | teams = Feed.decode (many "teams" (Json.Decode.map2 Team (text "id") (text "name"))) value }, Cmd.none )

        GotStatuses value ->
            ( { model | statuses = Feed.decode (many "statuses" (Json.Decode.map2 Status (text "name") (Json.Decode.field "type" kind))) value }, Cmd.none )

        GotIssues value ->
            ( { model | issues = Feed.decode (many "issues" issue) value }, Cmd.none )

        GotMine value ->
            ( { model | mine = Feed.decode (many "issues" issue) value }, Cmd.none )

        GotCycles value ->
            ( { model
                | cycles =
                    Feed.decode
                        (many "cycles"
                            (Json.Decode.map4 Cycle
                                (Json.Decode.oneOf [ text "name", Json.Decode.map (\number -> "Cycle " ++ String.fromInt number) (Json.Decode.field "number" Json.Decode.int) ])
                                (text "startsAt")
                                (text "endsAt")
                                (Json.Decode.oneOf
                                    [ Json.Decode.field "isActive" Json.Decode.bool
                                        |> Json.Decode.map
                                            (\active ->
                                                if active then
                                                    Running

                                                else
                                                    Elsewhen
                                            )
                                    , Json.Decode.succeed Elsewhen
                                    ]
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotProjects value ->
            ( { model
                | projects =
                    Feed.decode
                        (many "projects"
                            (Json.Decode.map5 Project
                                (text "name")
                                (Json.Decode.oneOf [ text "state", text "status", Json.Decode.succeed "" ])
                                (Json.Decode.oneOf [ Json.Decode.at [ "lead", "name" ] Json.Decode.string, text "lead", Json.Decode.succeed "" ])
                                (Json.Decode.oneOf [ text "targetDate", Json.Decode.succeed "" ])
                                (Json.Decode.oneOf [ text "summary", text "description", Json.Decode.succeed "" ])
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotUsers value ->
            ( { model | users = Feed.decode (many "users" (text "name")) value }, Cmd.none )

        GotDetail value ->
            ( { model | detail = Feed.decode issue value }, Cmd.none )

        GotNotes value ->
            ( { model
                | notes =
                    Feed.decode
                        (many "comments"
                            (Json.Decode.map3 Note
                                (Json.Decode.oneOf [ Json.Decode.at [ "author", "name" ] Json.Decode.string, Json.Decode.at [ "user", "name" ] Json.Decode.string, text "author", Json.Decode.succeed "" ])
                                (text "createdAt")
                                (text "body")
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Go place ->
            ( { model | place = place, detail = Feed.Waiting, notes = Feed.Waiting }, Cmd.none )

        Save id label changes ->
            ( { model | outcome = Pending label }
            , Live.attempt (Changed label) (Linear.saveIssue (Json.Encode.object (( "id", Json.Encode.string id ) :: changes)))
            )

        Reply id body ->
            ( { model | outcome = Pending ("Comment on " ++ id) }
            , Live.attempt (Changed ("Comment on " ++ id)) (Linear.saveComment (Json.Encode.object [ ( "issueId", Json.Encode.string id ), ( "body", Json.Encode.string body ) ]))
            )

        Changed label (Ok _) ->
            ( { model | outcome = Succeeded label }, Cmd.none )

        Changed label (Err error) ->
            ( { model | outcome = Failed label error }, Cmd.none )

        Draw draft ->
            ( { model | draft = draft }, Cmd.none )

        Create ->
            if String.isEmpty (String.trim model.draft.title) then
                ( { model | outcome = Failed "Not created" "An issue needs a title" }, Cmd.none )

            else
                ( { model | outcome = Pending ("Create " ++ model.draft.title) }
                , Live.attempt Created
                    (Linear.saveIssue
                        (Json.Encode.object
                            (List.map (\team -> ( "team", Json.Encode.string team.id )) (List.take 1 (Feed.withDefault [] model.teams))
                                ++ [ ( "title", Json.Encode.string model.draft.title )
                                   , ( "description", Json.Encode.string model.draft.description )
                                   , ( "priority", Json.Encode.int (priorityValue model.draft.priority) )
                                   ]
                            )
                        )
                    )
                )

        Created (Ok value) ->
            case Json.Decode.decodeValue issue value of
                Ok created ->
                    ( { model
                        | outcome = Succeeded ("Created " ++ created.id)
                        , place = Opened created.id
                        , detail = Feed.Waiting
                        , notes = Feed.Waiting
                        , draft = { title = "", description = "", priority = "No priority" }
                      }
                    , Cmd.none
                    )

                Err error ->
                    ( { model | outcome = Failed "Create" (Json.Decode.errorToString error) }, Cmd.none )

        Created (Err error) ->
            ( { model | outcome = Failed ("Create " ++ model.draft.title) error }, Cmd.none )


priorityValue : String -> Int
priorityValue name =
    List.indexedMap Tuple.pair priorities |> List.filter (\( _, other ) -> other == name) |> List.map Tuple.first |> List.head |> Maybe.withDefault 0


view : Model -> Widget.Widget Msg
view model =
    let
        teamName =
            Maybe.withDefault "Linear" (Maybe.map .name (List.head (Feed.withDefault [] model.teams)))

        all =
            Feed.withDefault [] model.issues

        priorityName value =
            Maybe.withDefault "No priority" (List.head (List.drop value priorities))

        priorityTag value =
            case value of
                1 ->
                    Widget.tag Widget.Red "Urgent"

                2 ->
                    Widget.tag Widget.Magenta "High"

                3 ->
                    Widget.tag Widget.Purple "Medium"

                4 ->
                    Widget.tag Widget.Gray "Low"

                _ ->
                    Widget.tag Widget.CoolGray "No priority"

        statusTag status =
            Widget.tag
                (case status.kind of
                    Icebox ->
                        Widget.CoolGray

                    Unstarted ->
                        Widget.Gray

                    Started ->
                        Widget.Blue

                    Completed ->
                        Widget.Green

                    Canceled ->
                        Widget.WarmGray
                )
                status.name

        shown draw feed =
            case feed of
                Feed.Waiting ->
                    Widget.skeleton 4

                Feed.Ready data ->
                    draw data

                Feed.Refused error ->
                    Widget.notification Widget.Error "Linear refused" (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error "Linear answered something unexpected" report

        table list =
            if List.isEmpty list then
                Widget.muted "No issues"

            else
                Widget.table [ "Issue", "Title", "Status", "Priority", "Assignee", "Project", "Cycle" ]
                    (List.map
                        (\one ->
                            [ Widget.link one.id (Go (Opened one.id))
                            , Widget.text one.title
                            , statusTag one.status
                            , priorityTag one.priority
                            , Widget.text (Maybe.withDefault "Unassigned" one.assignee)
                            , Widget.text (Maybe.withDefault "–" one.project)
                            , Widget.text (Maybe.withDefault "–" one.cycle)
                            ]
                        )
                        list
                    )

        finished list =
            List.length (List.filter (\one -> one.status.kind == Completed) list)

        statusNames =
            List.map .name (Feed.withDefault [] model.statuses)

        board statuses =
            Widget.kanban
                (List.filterMap
                    (\status ->
                        let
                            inside =
                                List.filter (\one -> one.status.name == status.name) all
                        in
                        if status.kind == Canceled && List.isEmpty inside then
                            Nothing

                        else
                            Just
                                { title = status.name
                                , cards =
                                    List.map
                                        (\one ->
                                            Widget.tile
                                                [ Widget.line [ Widget.link one.id (Go (Opened one.id)), priorityTag one.priority ]
                                                , Widget.text one.title
                                                , Widget.line [ Widget.avatar (Maybe.withDefault "Unassigned" one.assignee), Widget.muted (Maybe.withDefault "Unassigned" one.assignee) ]
                                                , Widget.dropdown "Status" statusNames one.status.name (\choice -> Save one.id (one.id ++ " → " ++ choice) [ ( "state", Json.Encode.string choice ) ])
                                                ]
                                        )
                                        inside
                                }
                    )
                    statuses
                )

        cycles list =
            Widget.accordionWith
                (List.map
                    (\cycle ->
                        let
                            inside =
                                List.filter (\one -> one.cycle == Just cycle.name) all
                        in
                        { label =
                            cycle.name
                                ++ (case cycle.timing of
                                        Running ->
                                            " · current"

                                        Elsewhen ->
                                            ""
                                   )
                        , aside = [ Widget.tag Widget.Gray (String.fromInt (finished inside) ++ " of " ++ String.fromInt (List.length inside) ++ " done") ]
                        , body =
                            Widget.column
                                [ Widget.muted (String.left 10 cycle.starts ++ " – " ++ String.left 10 cycle.ends)
                                , Widget.progress "Completed" (finished inside) (List.length inside)
                                , table inside
                                ]
                        }
                    )
                    list
                )

        projects list =
            Widget.column
                (List.map
                    (\project ->
                        let
                            inside =
                                List.filter (\one -> one.project == Just project.name) all
                        in
                        Widget.card project.name
                            (Widget.column
                                [ Widget.line [ Widget.tag Widget.Teal project.state, Widget.muted ("Lead " ++ project.lead ++ " · target " ++ project.target) ]
                                , Widget.text project.summary
                                , Widget.progress "Completed" (finished inside) (List.length inside)
                                , Widget.details (String.fromInt (List.length inside) ++ " issues") (table inside)
                                ]
                            )
                            []
                    )
                    list
                )

        page one =
            let
                people =
                    "Unassigned" :: Feed.withDefault [] model.users

                cycleNames =
                    "No cycle" :: List.map .name (Feed.withDefault [] model.cycles)

                named none choice =
                    if choice == none then
                        Json.Encode.null

                    else
                        Json.Encode.string choice
            in
            Widget.grid
                [ ( 10
                  , Widget.column
                        [ Widget.heading (one.id ++ " · " ++ one.title)
                        , Widget.line [ statusTag one.status, priorityTag one.priority ]
                        , Widget.card "Description" (Widget.column (List.map Widget.text (String.lines one.description))) []
                        , Widget.card "Comments"
                            (shown
                                (\notes ->
                                    if List.isEmpty notes then
                                        Widget.muted "No comments yet"

                                    else
                                        Widget.feed (List.map (\note -> { title = note.author, text = note.body, meta = String.left 16 (String.replace "T" " " note.created) }) notes)
                                )
                                model.notes
                            )
                            [ Widget.textArea "Leave a comment, ⌘↵ to send" (Reply one.id) ]
                        ]
                  )
                , ( 6
                  , Widget.card "Properties"
                        (Widget.column
                            [ Widget.dropdown "Status" statusNames one.status.name (\choice -> Save one.id (one.id ++ " → " ++ choice) [ ( "state", Json.Encode.string choice ) ])
                            , Widget.dropdown "Priority" priorities (priorityName one.priority) (\choice -> Save one.id (one.id ++ " priority → " ++ choice) [ ( "priority", Json.Encode.int (priorityValue choice) ) ])
                            , Widget.dropdown "Assignee" people (Maybe.withDefault "Unassigned" one.assignee) (\choice -> Save one.id (one.id ++ " assignee → " ++ choice) [ ( "assignee", named "Unassigned" choice ) ])
                            , Widget.dropdown "Cycle" cycleNames (Maybe.withDefault "No cycle" one.cycle) (\choice -> Save one.id (one.id ++ " cycle → " ++ choice) [ ( "cycle", named "No cycle" choice ) ])
                            , Widget.keyValue [ ( "Project", Maybe.withDefault "–" one.project ) ]
                            ]
                        )
                        []
                  )
                ]

        draft =
            model.draft

        crumbs trail =
            Widget.breadcrumb (( teamName, Go Home ) :: trail)
    in
    Widget.screen "Linear"
        (Widget.page
            { title = teamName
            , subtitle =
                Feed.withDefault [] model.cycles
                    |> List.filter (\cycle -> cycle.timing == Running)
                    |> List.head
                    |> Maybe.map (\cycle -> cycle.name ++ " · until " ++ String.left 10 cycle.ends)
                    |> Maybe.withDefault "Linear"
            , actions =
                case model.place of
                    Home ->
                        [ Widget.button "New issue" (Go Creating) ]

                    Opened _ ->
                        []

                    Creating ->
                        []
            , body =
                Widget.column
                    ((case model.outcome of
                        Quiet ->
                            []

                        Pending label ->
                            [ Widget.loading Widget.Active label ]

                        Succeeded label ->
                            [ Widget.notification Widget.Success "Saved" label ]

                        Failed label error ->
                            [ Widget.notification Widget.Error label error ]
                     )
                        ++ [ case model.place of
                                Home ->
                                    Widget.tabs
                                        [ ( "My issues", shown table model.mine )
                                        , ( "Team issues", shown board model.statuses )
                                        , ( "Cycles", shown cycles model.cycles )
                                        , ( "Projects", shown projects model.projects )
                                        ]

                                Opened id ->
                                    Widget.column [ crumbs [ ( id, Go (Opened id) ) ], shown page model.detail ]

                                Creating ->
                                    Widget.column
                                        [ crumbs [ ( "New issue", Go Creating ) ]
                                        , Widget.form
                                            [ Widget.textInput "Title" "Issue title" (\typed -> Draw { draft | title = typed })
                                            , Widget.textInput "Description" "Add a description" (\typed -> Draw { draft | description = typed })
                                            , Widget.dropdown "Priority" priorities draft.priority (\choice -> Draw { draft | priority = choice })
                                            ]
                                            "Create issue"
                                            Create
                                        ]
                           ]
                    )
            }
        )
