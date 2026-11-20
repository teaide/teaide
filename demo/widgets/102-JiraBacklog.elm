module JiraBacklog exposing (main)

import Feed
import Jira
import Json.Decode
import Json.Encode
import Live
import Widget


{-| Where a sprint stands.
-}
type Phase
    = Running
    | Planned
    | Completed


type alias Sprint =
    { id : Int, name : String, phase : Phase, goal : String }


type alias Issue =
    { key : String, summary : String, kind : String, status : String, assignee : String, points : Maybe Float, sprint : Maybe Sprint }


{-| The last plan change asked of Jira and how it ended.
-}
type Outcome
    = Quiet
    | Pending String
    | Succeeded String
    | Failed String String


type alias Model =
    { sites : List String, sprint : Feed.Feed (List Issue), backlog : Feed.Feed (List Issue), outcome : Outcome }


type Msg
    = GotSites Json.Decode.Value
    | GotSprint Json.Decode.Value
    | GotBacklog Json.Decode.Value
    | Plan String String
    | Changed String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { sites = [], sprint = Feed.Waiting, backlog = Feed.Waiting, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                let
                    search cloud jql =
                        Json.Encode.object
                            [ ( "cloudId", Json.Encode.string cloud )
                            , ( "jql", Json.Encode.string jql )
                            , ( "fields", Json.Encode.list Json.Encode.string [ "summary", "status", "issuetype", "assignee", "customfield_10020", "customfield_10016" ] )
                            , ( "maxResults", Json.Encode.int 100 )
                            ]
                in
                Sub.batch
                    (Jira.getAccessibleAtlassianResourcesFeed (Json.Encode.object []) GotSites
                        :: List.concatMap
                            (\cloud ->
                                [ Jira.searchJiraIssuesUsingJqlFeed (search cloud "sprint in openSprints() AND sprint not in futureSprints() ORDER BY rank") GotSprint
                                , Jira.searchJiraIssuesUsingJqlFeed (search cloud "(sprint in futureSprints() OR sprint is EMPTY) AND statusCategory != Done ORDER BY rank") GotBacklog
                                ]
                            )
                            model.sites
                    )
        }


planned : Model -> List Sprint
planned model =
    List.foldl
        (\one seen ->
            if List.any (\other -> other.id == one.id) seen then
                seen

            else
                seen ++ [ one ]
        )
        []
        (List.filterMap .sprint (Feed.withDefault [] model.sprint ++ Feed.withDefault [] model.backlog))


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        issues value =
            Feed.decode
                (Json.Decode.field "issues"
                    (Json.Decode.list
                        (Json.Decode.map7 Issue
                            (Json.Decode.field "key" Json.Decode.string)
                            (Json.Decode.at [ "fields", "summary" ] Json.Decode.string)
                            (Json.Decode.at [ "fields", "issuetype", "name" ] Json.Decode.string)
                            (Json.Decode.at [ "fields", "status", "name" ] Json.Decode.string)
                            (Json.Decode.oneOf
                                [ Json.Decode.at [ "fields", "assignee" ] (Json.Decode.nullable (Json.Decode.field "displayName" Json.Decode.string))
                                    |> Json.Decode.map (Maybe.withDefault "Unassigned")
                                , Json.Decode.succeed "Unassigned"
                                ]
                            )
                            (Json.Decode.oneOf [ Json.Decode.at [ "fields", "customfield_10016" ] (Json.Decode.nullable Json.Decode.float), Json.Decode.succeed Nothing ])
                            (Json.Decode.oneOf
                                [ Json.Decode.at [ "fields", "customfield_10020" ]
                                    (Json.Decode.nullable
                                        (Json.Decode.list
                                            (Json.Decode.map4 Sprint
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
                                            )
                                        )
                                    )
                                    |> Json.Decode.map (Maybe.withDefault [] >> List.filter (\one -> one.phase /= Completed) >> List.reverse >> List.head)
                                , Json.Decode.succeed Nothing
                                ]
                            )
                        )
                    )
                )
                value
    in
    case msg of
        GotSites value ->
            ( { model | sites = List.take 1 (Result.withDefault [] (Json.Decode.decodeValue (Json.Decode.list (Json.Decode.field "id" Json.Decode.string)) value)) }, Cmd.none )

        GotSprint value ->
            ( { model | sprint = issues value }, Cmd.none )

        GotBacklog value ->
            ( { model | backlog = issues value }, Cmd.none )

        Plan key choice ->
            ( { model | outcome = Pending (key ++ " → " ++ choice) }
            , Live.attempt (Changed (key ++ " → " ++ choice))
                (Jira.editJiraIssue
                    (Json.Encode.object
                        (List.map (\cloud -> ( "cloudId", Json.Encode.string cloud )) model.sites
                            ++ [ ( "issueIdOrKey", Json.Encode.string key )
                               , ( "fields"
                                 , Json.Encode.object
                                    [ ( "customfield_10020"
                                      , planned model
                                            |> List.filter (\sprint -> sprint.name == choice)
                                            |> List.head
                                            |> Maybe.map (\sprint -> Json.Encode.int sprint.id)
                                            |> Maybe.withDefault Json.Encode.null
                                      )
                                    ]
                                 )
                               ]
                        )
                    )
                )
            )

        Changed label (Ok _) ->
            ( { model | outcome = Succeeded label }, Cmd.none )

        Changed label (Err error) ->
            ( { model | outcome = Failed label error }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        sprints =
            planned model

        choices =
            List.map .name sprints ++ [ "Backlog" ]

        all =
            Feed.withDefault [] model.sprint ++ Feed.withDefault [] model.backlog

        estimate list =
            String.fromInt (round (List.sum (List.filterMap .points list))) ++ " pts"

        rows list =
            if List.isEmpty list then
                Widget.muted "No issues"

            else
                Widget.table [ "Key", "Type", "Summary", "Status", "Assignee", "Points", "Sprint" ]
                    (List.map
                        (\one ->
                            [ Widget.toned Widget.Accent one.key
                            , Widget.tag
                                (case one.kind of
                                    "Bug" ->
                                        Widget.Red

                                    "Story" ->
                                        Widget.Green

                                    _ ->
                                        Widget.Blue
                                )
                                one.kind
                            , Widget.text one.summary
                            , Widget.tag Widget.CoolGray one.status
                            , Widget.text one.assignee
                            , Widget.text (Maybe.withDefault "–" (Maybe.map (\value -> String.fromInt (round value)) one.points))
                            , Widget.dropdown "Sprint" choices (Maybe.withDefault "Backlog" (Maybe.map .name one.sprint)) (Plan one.key)
                            ]
                        )
                        list
                    )

        section sprint =
            let
                inside =
                    List.filter (\one -> Maybe.map .id one.sprint == Just sprint.id) all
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
            , aside = [ Widget.tag Widget.Gray (String.fromInt (List.length inside) ++ " issues · " ++ estimate inside) ]
            , body = Widget.column [ Widget.muted sprint.goal, rows inside ]
            }

        unplanned =
            List.filter (\one -> one.sprint == Nothing) (Feed.withDefault [] model.backlog)

        notice =
            case model.outcome of
                Quiet ->
                    []

                Pending label ->
                    [ Widget.loading Widget.Active label ]

                Succeeded label ->
                    [ Widget.notification Widget.Success "Planned" label ]

                Failed label error ->
                    [ Widget.notification Widget.Error label error ]
    in
    Widget.panel "Jira backlog"
        (notice
            ++ [ case ( model.sprint, model.backlog ) of
                    ( Feed.Ready _, Feed.Ready _ ) ->
                        Widget.accordionWith
                            (List.map section sprints
                                ++ [ { label = "Backlog", aside = [ Widget.tag Widget.Gray (String.fromInt (List.length unplanned) ++ " issues · " ++ estimate unplanned) ], body = rows unplanned } ]
                            )

                    ( Feed.Refused error, _ ) ->
                        Widget.notification Widget.Error "Jira refused" (Json.Encode.encode 0 error)

                    ( _, Feed.Refused error ) ->
                        Widget.notification Widget.Error "Jira refused" (Json.Encode.encode 0 error)

                    ( Feed.Garbled report, _ ) ->
                        Widget.notification Widget.Error "Jira answered something unexpected" report

                    ( _, Feed.Garbled report ) ->
                        Widget.notification Widget.Error "Jira answered something unexpected" report

                    _ ->
                        Widget.skeleton 6
               ]
        )
