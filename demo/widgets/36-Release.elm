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
    { number : Int, title : String, author : String, state : String, checks : String, review : String }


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
    , pulls : Feed (List Pull)
    , runs : Feed (List Run)
    , flags : Feed (List Flag)
    , pages : Feed (List Page)
    , checklist : Feed String
    , events : Feed (List Event)
    , ticked : Set String
    , rerun : Rerun
    }


type Msg
    = GotIssues Json.Decode.Value
    | GotPulls Json.Decode.Value
    | GotRuns Json.Decode.Value
    | GotFlags Json.Decode.Value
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
              , pulls = Waiting
              , runs = Waiting
              , flags = Waiting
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
                    ([ Jira.searchJiraIssuesUsingJqlFeed (Json.Encode.object []) GotIssues
                     , Github.listPullRequestsFeed (Json.Encode.object [ ( "state", Json.Encode.string "open" ) ]) GotPulls
                     , Actions.listWorkflowRunsFeed (Json.Encode.object []) GotRuns
                     , Launchdarkly.listFeatureFlagsFeed (Json.Encode.object []) GotFlags
                     , Notion.searchFeed (Json.Encode.object [ ( "query", Json.Encode.string "Релиз 2.4" ) ]) GotPages
                     , Calendar.listEventsFeed (Json.Encode.object []) GotEvents
                     ]
                        ++ List.map (\page -> Notion.fetchFeed (Json.Encode.object [ ( "id", Json.Encode.string page.id ) ]) GotChecklist)
                            (List.take 1 (listed model.pages))
                    )
        }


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
        GotIssues value ->
            ( { model
                | issues =
                    received
                        (many "issues" (Json.Decode.map5 Issue (text "key") (text "summary") (text "status") (text "assignee") (text "priority")))
                        value
              }
            , Cmd.none
            )

        GotPulls value ->
            ( { model
                | pulls =
                    received
                        (many "pulls" (Json.Decode.map6 Pull (number "number") (text "title") (text "author") (text "state") (text "checks") (text "review")))
                        value
              }
            , Cmd.none
            )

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

        GotFlags value ->
            let
                rollout =
                    Json.Decode.map2
                        (\on percent ->
                            if on then
                                Serving percent

                            else
                                Dark
                        )
                        (Json.Decode.field "on" Json.Decode.bool)
                        (number "rollout")
            in
            ( { model | flags = received (many "flags" (Json.Decode.map4 Flag (text "key") (text "name") (text "maintainer") rollout)) value }
            , Cmd.none
            )

        GotPages value ->
            ( { model | pages = received (many "pages" (Json.Decode.map2 Page (text "id") (text "title"))) value }, Cmd.none )

        GotChecklist value ->
            ( { model | checklist = received (text "text") value }, Cmd.none )

        GotEvents value ->
            ( { model | events = received (many "events" (Json.Decode.map3 Event (text "start") (text "title") (text "place"))) value }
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
                    Blocked ("нет данных: " ++ error)

        issues =
            listed model.issues

        blockers =
            List.filter (\issue -> issue.priority == "Критичный" && issue.status /= "Готово") issues

        open =
            List.filter (\issue -> issue.status /= "Готово") issues

        keys list =
            String.join ", " (List.map .key list)

        pulls =
            List.filter (\pull -> pull.state == "open") (listed model.pulls)

        red =
            List.filter (\pull -> pull.checks == "failing") pulls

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
            List.head (List.filter (\one -> one.key == "new-onboarding") (listed model.flags))

        items =
            case model.checklist of
                Ready body ->
                    List.filter (\item -> not (String.isEmpty item))
                        (List.map
                            (\item ->
                                if String.endsWith "." item then
                                    String.dropRight 1 (String.trim item)

                                else
                                    String.trim item
                            )
                            (String.split ". " (String.trim body))
                        )

                _ ->
                    []

        meeting =
            List.head (List.filter (\event -> String.startsWith "Go/no-go" event.title) (listed model.events))

        checks =
            [ ( "Задачи спринта"
              , judged model.issues
                    (\_ ->
                        if not (List.isEmpty blockers) then
                            Blocked ("критичные: " ++ keys blockers)

                        else if not (List.isEmpty open) then
                            Pending ("не закрыты: " ++ keys open)

                        else
                            Clear "всё закрыто"
                    )
              )
            , ( "Pull request'ы"
              , judged model.pulls
                    (\_ ->
                        case ( red, pulls ) of
                            ( [], [] ) ->
                                Clear "всё влито"

                            ( [], waiting ) ->
                                Pending (String.join ", " (List.map (\pull -> "#" ++ String.fromInt pull.number ++ " " ++ pull.review) waiting))

                            ( failing, _ ) ->
                                Blocked ("проверки упали: " ++ String.join ", " (List.map (\pull -> "#" ++ String.fromInt pull.number) failing))
                    )
              )
            , ( "CI на main"
              , judged model.runs
                    (\_ ->
                        let
                            with outcome =
                                List.map .name (List.filter (\run -> run.outcome == outcome) mainline)
                        in
                        case ( with Failed, with Running ++ with Queued ) of
                            ( [], [] ) ->
                                Clear "зелёный"

                            ( [], busy ) ->
                                Pending ("идёт: " ++ String.join ", " busy)

                            ( failed, _ ) ->
                                Blocked ("упал: " ++ String.join ", " failed)
                    )
              )
            , ( "Флаг new-onboarding"
              , judged model.flags
                    (\_ ->
                        Maybe.withDefault (Blocked "флага нет")
                            (Maybe.map
                                (\one ->
                                    case one.rollout of
                                        Serving percent ->
                                            Clear ("включён на " ++ String.fromInt percent ++ "%")

                                        Dark ->
                                            Pending "выключен"
                                )
                                flag
                            )
                    )
              )
            , ( "Чеклист Notion"
              , judged model.checklist
                    (\_ ->
                        let
                            left =
                                List.filter (\item -> not (Set.member item model.ticked)) items
                        in
                        if List.isEmpty left then
                            Clear "всё отмечено"

                        else
                            Pending ("осталось " ++ String.fromInt (List.length left) ++ " из " ++ String.fromInt (List.length items))
                    )
              )
            , ( "Go/no-go"
              , judged model.events
                    (\_ ->
                        Maybe.withDefault (Pending "встреча не назначена")
                            (Maybe.map (\event -> Pending ("сегодня " ++ event.start ++ ", " ++ event.place)) meeting)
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
                    "жду данные"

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
                            Just (title ++ ": жду данные")

                        _ ->
                            Nothing
                )
                checks

        decision =
            case ( stopped, waiting ) of
                ( [], [] ) ->
                    Widget.notification Widget.Success "GO — релиз 2.4 можно выпускать" "Все проверки зелёные"

                ( [], _ ) ->
                    Widget.notification Widget.Warning "Пока рано — релиз 2.4 не готов" (String.join " · " waiting)

                _ ->
                    Widget.notification Widget.Error "NO-GO — релиз 2.4 нельзя выпускать" (String.join " · " stopped)

        outcomeTag outcome =
            case outcome of
                Passed ->
                    Widget.tag Widget.Green "успех"

                Failed ->
                    Widget.tag Widget.Red "упал"

                Running ->
                    Widget.tag Widget.Blue "идёт"

                Queued ->
                    Widget.tag Widget.Gray "в очереди"

                Cancelled ->
                    Widget.tag Widget.WarmGray "отменён"

        runRow run =
            [ Widget.text run.name
            , Widget.muted run.branch
            , outcomeTag run.outcome
            , Widget.muted (run.actor ++ " · " ++ run.started)
            , case ( run.outcome, model.rerun ) of
                ( Failed, Restarting id ) ->
                    if id == run.id then
                        Widget.loading Widget.Active "перезапуск"

                    else
                        Widget.tonedButton Widget.Danger "Перезапустить" (Restart run.id)

                ( Failed, _ ) ->
                    Widget.tonedButton Widget.Danger "Перезапустить" (Restart run.id)

                _ ->
                    Widget.muted ""
            ]

        done =
            List.length issues - List.length open
    in
    Widget.panel "Релиз 2.4"
        ([ decision
         , Widget.steps (List.map (\( title, verdict ) -> ( title, step verdict )) checks)
         , Widget.columns
            [ Widget.progress "Задачи закрыты" done (List.length issues)
            , Widget.progress "Чеклист" (List.length (List.filter (\item -> Set.member item model.ticked) items)) (List.length items)
            , Maybe.withDefault (Widget.muted "флаг не найден")
                (Maybe.map
                    (\one ->
                        case one.rollout of
                            Serving percent ->
                                Widget.progress ("new-onboarding · " ++ one.maintainer) percent 100

                            Dark ->
                                Widget.progress ("new-onboarding выключен · " ++ one.maintainer) 0 100
                    )
                    flag
                )
            ]
         ]
            ++ (case model.rerun of
                    Refused error ->
                        [ Widget.notification Widget.Warning "Перезапуск не удался" error ]

                    _ ->
                        []
               )
            ++ [ Widget.accordion
                    [ ( "Почему так", Widget.structuredList [ "Проверка", "Итог" ] (List.map (\( title, verdict ) -> [ Widget.text title, Widget.muted (reason verdict) ]) checks) )
                    , ( "Jira: блокеры и открытые задачи"
                      , Widget.table [ "Задача", "Статус", "Кто", "" ]
                            (List.map
                                (\issue ->
                                    [ Widget.text (issue.key ++ " " ++ issue.summary)
                                    , Widget.muted issue.status
                                    , Widget.muted issue.assignee
                                    , if issue.priority == "Критичный" then
                                        Widget.tag Widget.Red "блокер"

                                      else
                                        Widget.muted ""
                                    ]
                                )
                                open
                            )
                      )
                    , ( "GitHub: PR и проверки"
                      , Widget.table [ "PR", "Автор", "Проверки", "Ревью" ]
                            (List.map
                                (\pull ->
                                    [ Widget.text ("#" ++ String.fromInt pull.number ++ " " ++ pull.title)
                                    , Widget.muted pull.author
                                    , if pull.checks == "failing" then
                                        Widget.tag Widget.Red "упали"

                                      else if pull.checks == "passing" then
                                        Widget.tag Widget.Green "прошли"

                                      else
                                        Widget.tag Widget.Gray "идут"
                                    , Widget.muted pull.review
                                    ]
                                )
                                pulls
                            )
                      )
                    , ( "GitHub Actions"
                      , Widget.table [ "Workflow", "Ветка", "Итог", "Кто", "" ] (List.map runRow (listed model.runs))
                      )
                    , ( "Notion: «Релиз 2.4: чеклист»"
                      , Widget.column
                            (List.map
                                (\item ->
                                    Widget.checkbox item
                                        (if Set.member item model.ticked then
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
