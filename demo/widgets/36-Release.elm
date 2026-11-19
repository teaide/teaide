module Release exposing (main)

import Actions
import Calendar
import Github
import Jira
import Json.Decode
import Json.Encode
import Launchdarkly
import Live
import Notion
import Set exposing (Set)
import Widget


type Feed a
    = Waiting
    | Ready a
    | Broken String


type Verdict
    = Clear String
    | Pending String
    | Blocked String
    | Unknown


type Outcome
    = Passed
    | Failed
    | Running
    | Queued
    | Cancelled


type Rollout
    = Serving Int
    | Dark


type Rerun
    = Idle
    | Restarting Int
    | Refused String


type alias Issue =
    { key : String, summary : String, status : String, assignee : String, priority : String }


type alias Pull =
    { number : Int, title : String, author : String, state : String, review : String }


type alias Run =
    { id : Int, name : String, branch : String, actor : String, started : String, outcome : Outcome }


type alias Flag =
    { key : String, name : String, maintainer : String, rollout : Rollout }


type alias Page =
    { id : String, title : String }


type alias Event =
    { start : String, title : String, place : String }


type alias Model =
    { issues : Feed (List Issue)
    , sites : List String
    , pulls : Feed (List Pull)
    , failing : List Int
    , passing : List Int
    , runs : Feed (List Run)
    , flags : Feed (List Flag)
    , projects : List String
    , environments : List String
    , flagKeys : List String
    , pages : Feed (List Page)
    , checklist : Feed String
    , events : Feed (List Event)
    , ticked : Set String
    , rerun : Rerun
    }


type Msg
    = GotSites Json.Decode.Value
    | GotIssues Json.Decode.Value
    | GotPulls Json.Decode.Value
    | GotFailing Json.Decode.Value
    | GotPassing Json.Decode.Value
    | GotRuns Json.Decode.Value
    | GotFlags Json.Decode.Value
    | GotProjects Json.Decode.Value
    | GotEnvironments Json.Decode.Value
    | GotFlag Json.Decode.Value
    | GotPages Json.Decode.Value
    | GotChecklist Json.Decode.Value
    | GotEvents Json.Decode.Value
    | Tick String Widget.Switch
    | Restart Int
    | Restarted (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { issues = Waiting
              , sites = []
              , pulls = Waiting
              , failing = []
              , passing = []
              , runs = Waiting
              , flags = Waiting
              , projects = []
              , environments = []
              , flagKeys = []
              , pages = Waiting
              , checklist = Waiting
              , events = Waiting
              , ticked = Set.empty
              , rerun = Idle
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    ([ Jira.getAccessibleAtlassianResourcesFeed (Json.Encode.object []) GotSites
                     , Github.searchPullRequestsFeed (Json.Encode.object [ ( "query", Json.Encode.string "is:pr is:open" ) ]) GotPulls
                     , Github.searchPullRequestsFeed (Json.Encode.object [ ( "query", Json.Encode.string "is:pr is:open status:failure" ) ]) GotFailing
                     , Github.searchPullRequestsFeed (Json.Encode.object [ ( "query", Json.Encode.string "is:pr is:open status:success" ) ]) GotPassing
                     , Actions.listWorkflowRunsFeed (Json.Encode.object []) GotRuns
                     , Launchdarkly.getProjectsFeed (Json.Encode.object []) GotProjects
                     , Notion.notionSearchFeed (Json.Encode.object [ ( "query", Json.Encode.string "Release" ) ]) GotPages
                     , Calendar.listEventsFeed (Json.Encode.object []) GotEvents
                     ]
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
                        ++ List.map (\page -> Notion.notionFetchFeed (Json.Encode.object [ ( "id", Json.Encode.string page.id ) ]) GotChecklist)
                            (List.take 1 (checklists model))
                        ++ List.map (\project -> Launchdarkly.getProjectsFeed (Json.Encode.object [ ( "projectKey", Json.Encode.string project ) ]) GotEnvironments) (List.take 1 model.projects)
                        ++ List.concatMap
                            (\project ->
                                List.concatMap
                                    (\environment ->
                                        let
                                            scope =
                                                [ ( "projectKey", Json.Encode.string project ), ( "env", Json.Encode.string environment ) ]
                                        in
                                        Launchdarkly.getFlagsFeed (Json.Encode.object scope) GotFlags
                                            :: List.map (\key -> Launchdarkly.getFlagsFeed (Json.Encode.object (( "flagKey", Json.Encode.string key ) :: scope)) GotFlag) model.flagKeys
                                    )
                                    (List.take 1 model.environments)
                            )
                            (List.take 1 model.projects)
                    )
        }


checklists : Model -> List Page
checklists model =
    List.filter (\page -> String.startsWith "Release " page.title && String.endsWith " checklist" page.title) (listed model.pages)


release : Model -> String
release model =
    Maybe.withDefault "Release" (Maybe.map (\page -> String.dropRight (String.length " checklist") page.title) (List.head (checklists model)))


listed : Feed (List a) -> List a
listed feed =
    case feed of
        Ready list ->
            list

        _ ->
            []


received : Json.Decode.Decoder a -> Json.Decode.Value -> Feed a
received decoder value =
    case Json.Decode.decodeValue decoder value of
        Ok data ->
            Ready data

        Err error ->
            Broken (Json.Decode.errorToString error)


text : String -> Json.Decode.Decoder String
text name =
    Json.Decode.field name Json.Decode.string


number : String -> Json.Decode.Decoder Int
number name =
    Json.Decode.field name Json.Decode.int


many : String -> Json.Decode.Decoder a -> Json.Decode.Decoder (List a)
many name decoder =
    Json.Decode.field name (Json.Decode.list decoder)


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotSites value ->
            ( { model | sites = Result.withDefault [] (Json.Decode.decodeValue (Json.Decode.list (Json.Decode.field "id" Json.Decode.string)) value) }, Cmd.none )

        GotIssues value ->
            ( { model
                | issues =
                    received
                        (many "issues" (Json.Decode.map5 Issue (Json.Decode.field "key" Json.Decode.string) (Json.Decode.at [ "fields", "summary" ] Json.Decode.string) (Json.Decode.at [ "fields", "status", "name" ] Json.Decode.string) (Json.Decode.at [ "fields", "assignee" ] (Json.Decode.nullable (Json.Decode.field "displayName" Json.Decode.string)) |> Json.Decode.map (Maybe.withDefault "Unassigned")) (Json.Decode.at [ "fields", "priority", "name" ] Json.Decode.string)))
                        value
              }
            , Cmd.none
            )

        GotPulls value ->
            ( { model
                | pulls =
                    received
                        (many "items" (Json.Decode.map5 Pull (number "number") (text "title") (Json.Decode.map (\name -> String.toUpper (String.left 1 name) ++ String.dropLeft 1 name) (Json.Decode.at [ "user", "login" ] Json.Decode.string)) (Json.Decode.map (\draft -> if draft then "draft" else "open") (Json.Decode.oneOf [ Json.Decode.field "draft" Json.Decode.bool, Json.Decode.succeed False ])) (Json.Decode.map (\draft -> if draft then "draft" else "in review") (Json.Decode.oneOf [ Json.Decode.field "draft" Json.Decode.bool, Json.Decode.succeed False ]))))
                        value
              }
            , Cmd.none
            )

        GotFailing value ->
            ( { model | failing = Result.withDefault [] (Json.Decode.decodeValue (Json.Decode.field "items" (Json.Decode.list (Json.Decode.field "number" Json.Decode.int))) value) }, Cmd.none )

        GotPassing value ->
            ( { model | passing = Result.withDefault [] (Json.Decode.decodeValue (Json.Decode.field "items" (Json.Decode.list (Json.Decode.field "number" Json.Decode.int))) value) }, Cmd.none )

        GotRuns value ->
            let
                outcome =
                    Json.Decode.map2
                        (\status conclusion ->
                            case ( status, conclusion ) of
                                ( "queued", _ ) ->
                                    Queued

                                ( "in_progress", _ ) ->
                                    Running

                                ( _, Just "success" ) ->
                                    Passed

                                ( _, Just "failure" ) ->
                                    Failed

                                _ ->
                                    Cancelled
                        )
                        (text "status")
                        (Json.Decode.field "conclusion" (Json.Decode.nullable Json.Decode.string))
            in
            ( { model
                | runs =
                    received
                        (many "workflow_runs" (Json.Decode.map6 Run (number "id") (text "name") (text "branch") (text "actor") (text "started") outcome))
                        value
              }
            , Cmd.none
            )

        GotProjects value ->
            ( { model | projects = Result.withDefault [] (Json.Decode.decodeValue (many "items" (text "key")) value) }, Cmd.none )

        GotEnvironments value ->
            ( { model | environments = Result.withDefault [] (Json.Decode.decodeValue (many "environments" (text "key")) value) }, Cmd.none )

        GotFlags value ->
            ( { model | flagKeys = Result.withDefault model.flagKeys (Json.Decode.decodeValue (many "items" (text "key")) value) }, Cmd.none )

        GotFlag value ->
            let
                share =
                    Json.Decode.oneOf
                        [ Json.Decode.at [ "fallthrough", "rollout", "variations" ]
                            (Json.Decode.map
                                (\weights ->
                                    List.sum
                                        (List.map
                                            (\( variation, weight ) ->
                                                if variation == 0 then
                                                    weight // 1000

                                                else
                                                    0
                                            )
                                            weights
                                        )
                                )
                                (Json.Decode.list (Json.Decode.map2 Tuple.pair (number "variation") (number "weight")))
                            )
                        , Json.Decode.map
                            (\variation ->
                                if variation == 0 then
                                    100

                                else
                                    0
                            )
                            (Json.Decode.at [ "fallthrough", "variation" ] Json.Decode.int)
                        ]

                rollout =
                    Json.Decode.map2
                        (\on percent ->
                            if on then
                                Serving percent

                            else
                                Dark
                        )
                        (Json.Decode.field "on" Json.Decode.bool)
                        share
            in
            case Json.Decode.decodeValue (Json.Decode.map4 Flag (text "key") (text "name") (Json.Decode.at [ "maintainer", "name" ] Json.Decode.string) rollout) value of
                Ok flag ->
                    ( { model | flags = Ready (List.filter (\one -> one.key /= flag.key) (listed model.flags) ++ [ flag ]) }, Cmd.none )

                Err _ ->
                    ( model, Cmd.none )

        GotPages value ->
            ( { model | pages = received (many "results" (Json.Decode.map2 Page (text "url") (text "title"))) value }, Cmd.none )

        GotChecklist value ->
            ( { model | checklist = received (text "text") value }, Cmd.none )

        GotEvents value ->
            ( { model | events = received (many "events" (Json.Decode.map3 Event (Json.Decode.map (String.slice 11 16) (Json.Decode.at [ "start", "dateTime" ] Json.Decode.string)) (text "summary") (text "location"))) value }
            , Cmd.none
            )

        Tick item Widget.On ->
            ( { model | ticked = Set.insert item model.ticked }, Cmd.none )

        Tick item Widget.Off ->
            ( { model | ticked = Set.remove item model.ticked }, Cmd.none )

        Restart id ->
            ( { model | rerun = Restarting id }
            , Live.attempt Restarted (Actions.rerunFailedJobs (Json.Encode.object [ ( "run_id", Json.Encode.int id ) ]))
            )

        Restarted (Ok _) ->
            ( { model | rerun = Idle }, Cmd.none )

        Restarted (Err error) ->
            ( { model | rerun = Refused error }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        judged feed judge =
            case feed of
                Ready data ->
                    judge data

                Waiting ->
                    Unknown

                Broken error ->
                    Blocked ("no data: " ++ error)

        issues =
            listed model.issues

        blockers =
            List.filter (\issue -> issue.priority == "Critical" && issue.status /= "Done") issues

        open =
            List.filter (\issue -> issue.status /= "Done") issues

        keys list =
            String.join ", " (List.map .key list)

        pulls =
            List.filter (\pull -> pull.state == "open") (listed model.pulls)

        red =
            List.filter (\pull -> List.member pull.number model.failing) pulls

        mainline =
            List.foldl
                (\run kept ->
                    if List.any (\one -> one.name == run.name) kept then
                        kept

                    else
                        kept ++ [ run ]
                )
                []
                (List.filter (\run -> run.branch == "main") (listed model.runs))

        flag =
            List.head
                (List.filter
                    (\one ->
                        case one.rollout of
                            Serving percent ->
                                percent < 100

                            Dark ->
                                False
                    )
                    (listed model.flags)
                )

        named =
            release model

        todos =
            case model.checklist of
                Ready body ->
                    List.filterMap
                        (\line ->
                            if String.startsWith "- [x] " (String.trim line) then
                                Just ( String.dropLeft 6 (String.trim line), Widget.On )

                            else if String.startsWith "- [ ] " (String.trim line) then
                                Just ( String.dropLeft 6 (String.trim line), Widget.Off )

                            else
                                Nothing
                        )
                        (String.lines body)

                _ ->
                    []

        items =
            List.map Tuple.first todos

        ticked item =
            Set.member item model.ticked || List.member ( item, Widget.On ) todos

        meeting =
            List.head (List.filter (\event -> String.contains "go/no-go" event.title) (listed model.events))

        checks =
            [ ( "Sprint issues"
              , judged model.issues
                    (\_ ->
                        if not (List.isEmpty blockers) then
                            Blocked ("critical: " ++ keys blockers)

                        else if not (List.isEmpty open) then
                            Pending ("not done: " ++ keys open)

                        else
                            Clear "all done"
                    )
              )
            , ( "Pull requests"
              , judged model.pulls
                    (\_ ->
                        case ( red, pulls ) of
                            ( [], [] ) ->
                                Clear "all merged"

                            ( [], waiting ) ->
                                Pending (String.join ", " (List.map (\pull -> "#" ++ String.fromInt pull.number ++ " " ++ pull.review) waiting))

                            ( failing, _ ) ->
                                Blocked ("checks failed: " ++ String.join ", " (List.map (\pull -> "#" ++ String.fromInt pull.number) failing))
                    )
              )
            , ( "CI on main"
              , judged model.runs
                    (\_ ->
                        let
                            with outcome =
                                List.map .name (List.filter (\run -> run.outcome == outcome) mainline)
                        in
                        case ( with Failed, with Running ++ with Queued ) of
                            ( [], [] ) ->
                                Clear "green"

                            ( [], busy ) ->
                                Pending ("running: " ++ String.join ", " busy)

                            ( failed, _ ) ->
                                Blocked ("failed: " ++ String.join ", " failed)
                    )
              )
            , ( "Rollout flag"
              , judged model.flags
                    (\_ ->
                        Maybe.withDefault (Pending "no flag in a partial rollout")
                            (Maybe.map
                                (\one ->
                                    case one.rollout of
                                        Serving percent ->
                                            Clear (one.key ++ " on for " ++ String.fromInt percent ++ "%")

                                        Dark ->
                                            Pending "off"
                                )
                                flag
                            )
                    )
              )
            , ( "Notion checklist"
              , judged model.checklist
                    (\_ ->
                        let
                            left =
                                List.filter (\item -> not (ticked item)) items
                        in
                        if List.isEmpty left then
                            Clear "all checked"

                        else
                            Pending (String.fromInt (List.length left) ++ " of " ++ String.fromInt (List.length items) ++ " left")
                    )
              )
            , ( "Go/no-go"
              , judged model.events
                    (\_ ->
                        Maybe.withDefault (Pending "meeting not scheduled")
                            (Maybe.map (\event -> Pending ("today " ++ event.start ++ ", " ++ event.place)) meeting)
                    )
              )
            ]

        reason verdict =
            case verdict of
                Clear why ->
                    why

                Pending why ->
                    why

                Blocked why ->
                    why

                Unknown ->
                    "waiting for data"

        step verdict =
            case verdict of
                Clear _ ->
                    Widget.Complete

                Pending _ ->
                    Widget.Current

                Blocked _ ->
                    Widget.Invalid

                Unknown ->
                    Widget.Incomplete

        stopped =
            List.filterMap
                (\( title, verdict ) ->
                    case verdict of
                        Blocked why ->
                            Just (title ++ ": " ++ why)

                        _ ->
                            Nothing
                )
                checks

        waiting =
            List.filterMap
                (\( title, verdict ) ->
                    case verdict of
                        Pending why ->
                            Just (title ++ ": " ++ why)

                        Unknown ->
                            Just (title ++ ": waiting for data")

                        _ ->
                            Nothing
                )
                checks

        decision =
            case ( stopped, waiting ) of
                ( [], [] ) ->
                    Widget.notification Widget.Success ("GO: " ++ named ++ " can ship") "All checks are green"

                ( [], _ ) ->
                    Widget.notification Widget.Warning ("Not yet: " ++ named ++ " is not ready") (String.join " · " waiting)

                _ ->
                    Widget.notification Widget.Error ("NO-GO: " ++ named ++ " cannot ship") (String.join " · " stopped)

        outcomeTag outcome =
            case outcome of
                Passed ->
                    Widget.tag Widget.Green "success"

                Failed ->
                    Widget.tag Widget.Red "failed"

                Running ->
                    Widget.tag Widget.Blue "running"

                Queued ->
                    Widget.tag Widget.Gray "queued"

                Cancelled ->
                    Widget.tag Widget.WarmGray "cancelled"

        runRow run =
            [ Widget.text run.name
            , Widget.muted run.branch
            , outcomeTag run.outcome
            , Widget.muted (run.actor ++ " · " ++ run.started)
            , case ( run.outcome, model.rerun ) of
                ( Failed, Restarting id ) ->
                    if id == run.id then
                        Widget.loading Widget.Active "restarting"

                    else
                        Widget.tonedButton Widget.Danger "Restart" (Restart run.id)

                ( Failed, _ ) ->
                    Widget.tonedButton Widget.Danger "Restart" (Restart run.id)

                _ ->
                    Widget.muted ""
            ]

        done =
            List.length issues - List.length open
    in
    Widget.panel named
        ([ decision
         , Widget.steps (List.map (\( title, verdict ) -> ( title, step verdict )) checks)
         , Widget.columns
            [ Widget.progress "Issues done" done (List.length issues)
            , Widget.progress "Checklist" (List.length (List.filter ticked items)) (List.length items)
            , Maybe.withDefault (Widget.muted "flag not found")
                (Maybe.map
                    (\one ->
                        case one.rollout of
                            Serving percent ->
                                Widget.progress (one.key ++ " · " ++ one.maintainer) percent 100

                            Dark ->
                                Widget.progress (one.key ++ " off · " ++ one.maintainer) 0 100
                    )
                    flag
                )
            ]
         ]
            ++ (case model.rerun of
                    Refused error ->
                        [ Widget.notification Widget.Warning "Restart failed" error ]

                    _ ->
                        []
               )
            ++ [ Widget.accordion
                    [ ( "Why", Widget.structuredList [ "Check", "Result" ] (List.map (\( title, verdict ) -> [ Widget.text title, Widget.muted (reason verdict) ]) checks) )
                    , ( "Jira: blockers and open issues"
                      , Widget.table [ "Issue", "Status", "Who", "" ]
                            (List.map
                                (\issue ->
                                    [ Widget.text (issue.key ++ " " ++ issue.summary)
                                    , Widget.muted issue.status
                                    , Widget.muted issue.assignee
                                    , if issue.priority == "Critical" then
                                        Widget.tag Widget.Red "blocker"

                                      else
                                        Widget.muted ""
                                    ]
                                )
                                open
                            )
                      )
                    , ( "GitHub: PRs and checks"
                      , Widget.table [ "PR", "Author", "Checks", "Review" ]
                            (List.map
                                (\pull ->
                                    [ Widget.text ("#" ++ String.fromInt pull.number ++ " " ++ pull.title)
                                    , Widget.muted pull.author
                                    , if List.member pull.number model.failing then
                                        Widget.tag Widget.Red "failed"

                                      else if List.member pull.number model.passing then
                                        Widget.tag Widget.Green "passed"

                                      else
                                        Widget.tag Widget.Gray "running"
                                    , Widget.muted pull.review
                                    ]
                                )
                                pulls
                            )
                      )
                    , ( "GitHub Actions"
                      , Widget.table [ "Workflow", "Branch", "Result", "Who", "" ] (List.map runRow (listed model.runs))
                      )
                    , ( "Notion: " ++ named ++ " checklist"
                      , Widget.column
                            (List.map
                                (\item ->
                                    Widget.checkbox item
                                        (if ticked item then
                                            Widget.On

                                         else
                                            Widget.Off
                                        )
                                        (Tick item)
                                )
                                items
                            )
                      )
                    ]
               ]
        )
