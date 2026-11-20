module VercelApp exposing (main)

import Bus
import Feed
import Json.Decode
import Json.Encode
import Live
import Vercel
import Widget


type alias Team =
    { id : String, slug : String, name : String }


{-| Vercel's readyState.
-}
type State
    = Queued
    | Building
    | Ready
    | Failed
    | Canceled


type Target
    = Production
    | Preview


type alias Deployment =
    { id : String
    , project : String
    , projectId : String
    , url : String
    , created : Int
    , state : State
    , target : Target
    , branch : String
    , sha : String
    , message : String
    , author : String
    }


type alias Project =
    { id : String, name : String, framework : String, repo : String, updated : Int, production : Maybe Deployment, aliases : List String }


{-| A deployment as get_deployment tells it: the domains it serves, how long it built, and why it failed.
-}
type alias Detail =
    { deployment : Deployment, aliases : List String, took : Maybe Int, why : Maybe String }


type Stream
    = Command
    | Stdout
    | Stderr


type alias LogLine =
    { created : Int, stream : Stream, text : String }


type Serves
    = ProductionDomain
    | Branch String
    | Redirect String


type alias Domain =
    { name : String, serves : Serves }


type Secrecy
    = Sensitive
    | Encrypted
    | Plain
    | System


type alias Env =
    { key : String, secrecy : Secrecy, targets : List Target, updated : Int, value : Maybe String }


{-| Where the person is in Vercel's information architecture.
-}
type Place
    = Home
    | InProject String
    | AtDeployment String


{-| A change the person asks Vercel for.
-}
type Action
    = Redeploy Deployment
    | Promote Deployment
    | Rollback Deployment
    | Cancel Deployment
    | AddEnv String


{-| Where the last change stands: confirming in a dialog, running (perhaps on the consent card), done or refused.
-}
type Step
    = Idle
    | Confirming Action
    | Running Action
    | Done Action
    | Denied Action String


type alias Draft =
    { key : String, value : String, production : Widget.Switch, preview : Widget.Switch }


{-| Whether a deployment serves its project's production domains now.
-}
type Standing
    = Live
    | Standby


{-| Which deployments the list shows.
-}
type Shown
    = AllTargets
    | Only Target


type alias Model =
    { teams : Feed.Feed (List Team)
    , picked : Maybe String
    , place : Place
    , projects : Feed.Feed (List Project)
    , deployments : Feed.Feed (List Deployment)
    , detail : Feed.Feed Detail
    , logs : Feed.Feed (List LogLine)
    , domains : Feed.Feed (List Domain)
    , envs : Feed.Feed (List Env)
    , shown : Shown
    , search : String
    , step : Step
    , draft : Draft
    }


type Msg
    = GotTeams Json.Decode.Value
    | PickTeam String
    | GotProjects Json.Decode.Value
    | GotDeployments Json.Decode.Value
    | GotDetail Json.Decode.Value
    | GotLogs Json.Decode.Value
    | GotDomains Json.Decode.Value
    | GotEnvs Json.Decode.Value
    | Go Place
    | Show String
    | Search String
    | Ask Action
    | Dismiss
    | Confirm
    | Ran Action (Result String Json.Decode.Value)
    | TypeKey String
    | TypeValue String
    | Toggle Target Widget.Switch


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { teams = Feed.Waiting
              , picked = Nothing
              , place = Home
              , projects = Feed.Waiting
              , deployments = Feed.Waiting
              , detail = Feed.Waiting
              , logs = Feed.Waiting
              , domains = Feed.Waiting
              , envs = Feed.Waiting
              , shown = AllTargets
              , search = ""
              , step = Idle
              , draft = blank
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


blank : Draft
blank =
    { key = "", value = "", production = Widget.On, preview = Widget.On }


with : Json.Decode.Decoder a -> Json.Decode.Decoder (a -> b) -> Json.Decode.Decoder b
with decoder apply =
    Json.Decode.map2 (\value function -> function value) decoder apply


optional : List String -> Json.Decode.Decoder a -> a -> Json.Decode.Decoder a
optional path decoder fallback =
    Json.Decode.map (Maybe.withDefault fallback) (Json.Decode.maybe (Json.Decode.at path decoder))


deployment : String -> String -> Json.Decode.Decoder Deployment
deployment idField createdField =
    Json.Decode.succeed Deployment
        |> with (Json.Decode.field idField Json.Decode.string)
        |> with (Json.Decode.field "name" Json.Decode.string)
        |> with (optional [ "projectId" ] Json.Decode.string "")
        |> with (optional [ "url" ] Json.Decode.string "")
        |> with (optional [ createdField ] Json.Decode.int 0)
        |> with
            (Json.Decode.oneOf [ Json.Decode.field "readyState" Json.Decode.string, Json.Decode.field "state" Json.Decode.string ]
                |> Json.Decode.andThen
                    (\state ->
                        case state of
                            "READY" ->
                                Json.Decode.succeed Ready

                            "ERROR" ->
                                Json.Decode.succeed Failed

                            "BUILDING" ->
                                Json.Decode.succeed Building

                            "INITIALIZING" ->
                                Json.Decode.succeed Building

                            "QUEUED" ->
                                Json.Decode.succeed Queued

                            "CANCELED" ->
                                Json.Decode.succeed Canceled

                            other ->
                                Json.Decode.fail ("unknown readyState " ++ other)
                    )
            )
        |> with
            (optional [ "target" ]
                (Json.Decode.nullable Json.Decode.string
                    |> Json.Decode.map
                        (\target ->
                            if target == Just "production" then
                                Production

                            else
                                Preview
                        )
                )
                Preview
            )
        |> with (optional [ "meta", "githubCommitRef" ] Json.Decode.string "")
        |> with (optional [ "meta", "githubCommitSha" ] Json.Decode.string "")
        |> with (optional [ "meta", "githubCommitMessage" ] Json.Decode.string "")
        |> with (Json.Decode.oneOf [ Json.Decode.at [ "meta", "githubCommitAuthorName" ] Json.Decode.string, Json.Decode.at [ "creator", "username" ] Json.Decode.string, Json.Decode.succeed "" ])


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        reading team =
            let
                teamed pairs =
                    Json.Encode.object (( "teamId", Json.Encode.string team.id ) :: pairs)

                placed =
                    case model.place of
                        Home ->
                            [ Vercel.listDeploymentsFeed (teamed [ ( "limit", Json.Encode.int 40 ) ]) GotDeployments ]

                        InProject name ->
                            [ Vercel.listDeploymentsFeed (teamed [ ( "projectId", Json.Encode.string name ), ( "limit", Json.Encode.int 40 ) ]) GotDeployments
                            , Vercel.listProjectDomainsFeed (teamed [ ( "idOrName", Json.Encode.string name ) ]) GotDomains
                            , Vercel.filterProjectEnvsFeed (teamed [ ( "idOrName", Json.Encode.string name ) ]) GotEnvs
                            ]

                        AtDeployment id ->
                            [ Vercel.getDeploymentFeed (teamed [ ( "idOrUrl", Json.Encode.string id ) ]) GotDetail
                            , Vercel.getDeploymentBuildLogsFeed (teamed [ ( "idOrUrl", Json.Encode.string id ), ( "limit", Json.Encode.int 100 ) ]) GotLogs
                            ]
            in
            Vercel.listProjectsFeed (teamed []) GotProjects :: placed
    in
    Sub.batch (Vercel.listTeamsFeed (Json.Encode.object []) GotTeams :: (current model |> Maybe.map reading |> Maybe.withDefault []))


current : Model -> Maybe Team
current model =
    let
        teams =
            Feed.withDefault [] model.teams
    in
    model.picked
        |> Maybe.andThen (\slug -> List.head (List.filter (\team -> team.slug == slug) teams))
        |> Maybe.map Just
        |> Maybe.withDefault (List.head teams)


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotTeams value ->
            ( { model
                | teams =
                    Feed.decode
                        (Json.Decode.field "teams"
                            (Json.Decode.list
                                (Json.Decode.map3 Team
                                    (Json.Decode.field "id" Json.Decode.string)
                                    (Json.Decode.field "slug" Json.Decode.string)
                                    (optional [ "name" ] Json.Decode.string "")
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        PickTeam name ->
            ( { model
                | picked = Feed.withDefault [] model.teams |> List.filter (\team -> team.name == name) |> List.head |> Maybe.map .slug
                , place = Home
                , projects = Feed.Waiting
                , deployments = Feed.Waiting
              }
            , Cmd.none
            )

        GotProjects value ->
            ( { model
                | projects =
                    Feed.decode
                        (Json.Decode.field "projects"
                            (Json.Decode.list
                                (Json.Decode.succeed Project
                                    |> with (Json.Decode.field "id" Json.Decode.string)
                                    |> with (Json.Decode.field "name" Json.Decode.string)
                                    |> with (optional [ "framework" ] (Json.Decode.nullable Json.Decode.string |> Json.Decode.map (Maybe.withDefault "other")) "other")
                                    |> with
                                        (Json.Decode.oneOf
                                            [ Json.Decode.map2 (\org repo -> org ++ "/" ++ repo) (Json.Decode.at [ "link", "org" ] Json.Decode.string) (Json.Decode.at [ "link", "repo" ] Json.Decode.string)
                                            , Json.Decode.succeed ""
                                            ]
                                        )
                                    |> with (optional [ "updatedAt" ] Json.Decode.int 0)
                                    |> with (Json.Decode.maybe (Json.Decode.at [ "targets", "production" ] (deployment "id" "createdAt")))
                                    |> with (optional [ "targets", "production", "alias" ] (Json.Decode.list Json.Decode.string) [])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotDeployments value ->
            ( { model | deployments = Feed.decode (Json.Decode.field "deployments" (Json.Decode.list (deployment "uid" "created"))) value }, Cmd.none )

        GotDetail value ->
            ( { model
                | detail =
                    Feed.decode
                        (Json.Decode.map4 Detail
                            (deployment "id" "createdAt")
                            (optional [ "alias" ] (Json.Decode.list Json.Decode.string) [])
                            (Json.Decode.maybe (Json.Decode.map2 (\start end -> (end - start) // 1000) (Json.Decode.field "buildingAt" Json.Decode.int) (Json.Decode.field "ready" Json.Decode.int)))
                            (Json.Decode.maybe (Json.Decode.field "errorMessage" Json.Decode.string))
                        )
                        value
              }
            , Cmd.none
            )

        GotLogs value ->
            let
                line =
                    Json.Decode.map3 LogLine
                        (optional [ "created" ] Json.Decode.int 0)
                        (optional [ "type" ] Json.Decode.string "stdout"
                            |> Json.Decode.map
                                (\kind ->
                                    case kind of
                                        "command" ->
                                            Command

                                        "stderr" ->
                                            Stderr

                                        _ ->
                                            Stdout
                                )
                        )
                        (Json.Decode.oneOf [ Json.Decode.field "text" Json.Decode.string, Json.Decode.at [ "payload", "text" ] Json.Decode.string ])
            in
            ( { model | logs = Feed.decode (Json.Decode.oneOf [ Json.Decode.field "logs" (Json.Decode.list line), Json.Decode.list line ]) value }, Cmd.none )

        GotDomains value ->
            ( { model
                | domains =
                    Feed.decode
                        (Json.Decode.field "domains"
                            (Json.Decode.list
                                (Json.Decode.map3
                                    (\name redirect branch ->
                                        { name = name
                                        , serves =
                                            redirect
                                                |> Maybe.map Redirect
                                                |> Maybe.withDefault (branch |> Maybe.map Branch |> Maybe.withDefault ProductionDomain)
                                        }
                                    )
                                    (Json.Decode.field "name" Json.Decode.string)
                                    (optional [ "redirect" ] (Json.Decode.nullable Json.Decode.string) Nothing)
                                    (optional [ "gitBranch" ] (Json.Decode.nullable Json.Decode.string) Nothing)
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotEnvs value ->
            ( { model
                | envs =
                    Feed.decode
                        (Json.Decode.field "envs"
                            (Json.Decode.list
                                (Json.Decode.map5 Env
                                    (Json.Decode.field "key" Json.Decode.string)
                                    (optional [ "type" ] Json.Decode.string "encrypted"
                                        |> Json.Decode.map
                                            (\kind ->
                                                case kind of
                                                    "sensitive" ->
                                                        Sensitive

                                                    "plain" ->
                                                        Plain

                                                    "system" ->
                                                        System

                                                    _ ->
                                                        Encrypted
                                            )
                                    )
                                    (optional [ "target" ]
                                        (Json.Decode.list Json.Decode.string
                                            |> Json.Decode.map
                                                (List.filterMap
                                                    (\target ->
                                                        case target of
                                                            "production" ->
                                                                Just Production

                                                            "preview" ->
                                                                Just Preview

                                                            _ ->
                                                                Nothing
                                                    )
                                                )
                                        )
                                        []
                                    )
                                    (optional [ "updatedAt" ] Json.Decode.int 0)
                                    (Json.Decode.maybe (Json.Decode.field "value" Json.Decode.string))
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Go place ->
            ( { model
                | place = place
                , deployments = Feed.Waiting
                , detail = Feed.Waiting
                , logs = Feed.Waiting
                , domains = Feed.Waiting
                , envs = Feed.Waiting
                , search = ""
                , step =
                    case model.step of
                        Running action ->
                            Running action

                        _ ->
                            Idle
              }
            , Cmd.none
            )

        Show label ->
            ( { model
                | shown =
                    case label of
                        "Production" ->
                            Only Production

                        "Preview" ->
                            Only Preview

                        _ ->
                            AllTargets
              }
            , Cmd.none
            )

        Search words ->
            ( { model | search = words }, Cmd.none )

        Ask action ->
            ( { model | step = Confirming action, draft = blank }, Cmd.none )

        Dismiss ->
            ( { model | step = Idle }, Cmd.none )

        Confirm ->
            case model.step of
                Confirming action ->
                    let
                        team =
                            current model |> Maybe.map .id |> Maybe.withDefault ""

                        teamed pairs =
                            Json.Encode.object (( "teamId", Json.Encode.string team ) :: pairs)

                        target place =
                            case place of
                                Production ->
                                    "production"

                                Preview ->
                                    "preview"

                        call =
                            case action of
                                Redeploy chosen ->
                                    Vercel.createDeployment
                                        (teamed
                                            [ ( "requestBody"
                                              , Json.Encode.object
                                                    [ ( "name", Json.Encode.string chosen.project )
                                                    , ( "deploymentId", Json.Encode.string chosen.id )
                                                    , ( "target", Json.Encode.string (target chosen.target) )
                                                    ]
                                              )
                                            ]
                                        )

                                Promote chosen ->
                                    Vercel.requestPromote (teamed [ ( "projectId", Json.Encode.string chosen.projectId ), ( "deploymentId", Json.Encode.string chosen.id ) ])

                                Rollback chosen ->
                                    Vercel.requestRollback (teamed [ ( "projectId", Json.Encode.string chosen.projectId ), ( "deploymentId", Json.Encode.string chosen.id ) ])

                                Cancel chosen ->
                                    Vercel.cancelDeployment (teamed [ ( "id", Json.Encode.string chosen.id ) ])

                                AddEnv project ->
                                    Vercel.createProjectEnv
                                        (teamed
                                            [ ( "idOrName", Json.Encode.string project ), ( "upsert", Json.Encode.string "true" )
                                            , ( "requestBody"
                                              , Json.Encode.object
                                                    [ ( "key", Json.Encode.string (String.trim model.draft.key) )
                                                    , ( "value", Json.Encode.string model.draft.value )
                                                    , ( "type", Json.Encode.string "encrypted" )
                                                    , ( "target"
                                                      , Json.Encode.list Json.Encode.string
                                                            (List.filterMap identity
                                                                [ if model.draft.production == Widget.On then
                                                                    Just "production"

                                                                  else
                                                                    Nothing
                                                                , if model.draft.preview == Widget.On then
                                                                    Just "preview"

                                                                  else
                                                                    Nothing
                                                                ]
                                                            )
                                                      )
                                                    ]
                                              )
                                            ]
                                        )
                    in
                    ( { model | step = Running action }, Live.attempt (Ran action) call )

                _ ->
                    ( model, Cmd.none )

        Ran (Redeploy chosen) (Ok value) ->
            case Json.Decode.decodeValue (Json.Decode.oneOf [ Json.Decode.field "id" Json.Decode.string, Json.Decode.field "uid" Json.Decode.string ]) value of
                Ok fresh ->
                    update (Go (AtDeployment fresh)) model
                        |> Tuple.mapFirst (\moved -> { moved | step = Done (Redeploy chosen) })

                Err _ ->
                    ( { model | step = Done (Redeploy chosen) }, Cmd.none )

        Ran action (Ok _) ->
            ( { model | step = Done action }, Cmd.none )

        Ran action (Err why) ->
            ( { model | step = Denied action why }, Cmd.none )

        TypeKey key ->
            ( { model | draft = { key = key, value = model.draft.value, production = model.draft.production, preview = model.draft.preview } }, Cmd.none )

        TypeValue value ->
            ( { model | draft = { key = model.draft.key, value = value, production = model.draft.production, preview = model.draft.preview } }, Cmd.none )

        Toggle Production state ->
            ( { model | draft = { key = model.draft.key, value = model.draft.value, production = state, preview = model.draft.preview } }, Cmd.none )

        Toggle Preview state ->
            ( { model | draft = { key = model.draft.key, value = model.draft.value, production = model.draft.production, preview = state } }, Cmd.none )


moment : Int -> String
moment ms =
    let
        minutes =
            ms // 60000

        days =
            minutes // 1440 + 719468

        clock =
            modBy 1440 minutes

        era =
            days // 146097

        ofEra =
            days - era * 146097

        ofYear =
            (ofEra - ofEra // 1460 + ofEra // 36524 - ofEra // 146096) // 365

        dayOfYear =
            ofEra - (365 * ofYear + ofYear // 4 - ofYear // 100)

        shifted =
            (5 * dayOfYear + 2) // 153

        day =
            dayOfYear - (153 * shifted + 2) // 5 + 1

        month =
            if shifted < 10 then
                shifted + 3

            else
                shifted - 9

        pad n =
            String.padLeft 2 '0' (String.fromInt n)

        names =
            [ "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" ]
    in
    if ms <= 0 then
        "—"

    else
        (List.drop (month - 1) names |> List.head |> Maybe.withDefault "") ++ " " ++ String.fromInt day ++ ", " ++ pad (clock // 60) ++ ":" ++ pad (modBy 60 clock) ++ " UTC"


stateTag : State -> Widget.Widget Msg
stateTag state =
    case state of
        Ready ->
            Widget.status Bus.Done "Ready"

        Failed ->
            Widget.status Bus.Failed "Error"

        Building ->
            Widget.status Bus.Running "Building"

        Queued ->
            Widget.status Bus.Queued "Queued"

        Canceled ->
            Widget.status Bus.Stopped "Canceled"


targetName : Target -> String
targetName target =
    case target of
        Production ->
            "Production"

        Preview ->
            "Preview"


described : Action -> String
described action =
    case action of
        Redeploy chosen ->
            "Redeploy " ++ chosen.id

        Promote chosen ->
            "Promote " ++ chosen.id ++ " to production"

        Rollback chosen ->
            "Roll back production to " ++ chosen.id

        Cancel chosen ->
            "Cancel " ++ chosen.id

        AddEnv project ->
            "Add an environment variable to " ++ project


broken : String -> Feed.Feed a -> (a -> Widget.Widget Msg) -> Widget.Widget Msg
broken what data draw =
    case data of
        Feed.Waiting ->
            Widget.skeleton 4

        Feed.Ready value ->
            draw value

        Feed.Refused error ->
            Widget.notification Widget.Error ("Vercel did not return " ++ what) (Json.Encode.encode 0 error)

        Feed.Garbled report ->
            Widget.notification Widget.Error ("Vercel's " ++ what ++ " did not fit") report


view : Model -> Widget.Widget Msg
view model =
    let
        team =
            current model

        projects =
            Feed.withDefault [] model.projects

        serving =
            projects |> List.filterMap .production |> List.map .id

        standing chosen =
            if List.member chosen.id serving then
                Live

            else
                Standby

        crumbs trail =
            Widget.breadcrumb
                (( team |> Maybe.map .name |> Maybe.withDefault "Vercel", Go Home ) :: trail)

        outcome =
            case model.step of
                Idle ->
                    []

                Confirming _ ->
                    []

                Running action ->
                    [ Widget.loading Widget.Active (described action ++ ": waiting for confirmation") ]

                Done action ->
                    [ Widget.notification Widget.Success (described action) "Vercel accepted the change" ]

                Denied action why ->
                    [ Widget.notification Widget.Error (described action ++ " was refused") why ]

        dialog =
            case model.step of
                Confirming (Cancel chosen) ->
                    [ Widget.dangerDialog
                        { title = "Cancel deployment"
                        , open = Widget.On
                        , body = Widget.text ("The build of " ++ chosen.id ++ " (" ++ chosen.branch ++ ") stops and the deployment will not go live.")
                        , confirm = "Cancel deployment"
                        , onConfirm = Confirm
                        , onClose = Dismiss
                        }
                    ]

                Confirming (AddEnv project) ->
                    [ Widget.dialog
                        { title = "Add environment variable to " ++ project
                        , open = Widget.On
                        , body =
                            Widget.column
                                [ Widget.textInput "Key" "STRIPE_PRO_PRICE_ID" TypeKey
                                , Widget.textInput "Value" "price_…" TypeValue
                                , Widget.checkbox "Production" model.draft.production (Toggle Production)
                                , Widget.checkbox "Preview" model.draft.preview (Toggle Preview)
                                , Widget.muted "The value is stored encrypted. Redeploy for the change to take effect."
                                ]
                        , confirm = "Save"
                        , onConfirm = Confirm
                        , onClose = Dismiss
                        }
                    ]

                Confirming action ->
                    [ Widget.dialog
                        { title = described action
                        , open = Widget.On
                        , body =
                            Widget.text
                                (case action of
                                    Redeploy chosen ->
                                        "Vercel builds commit " ++ chosen.sha ++ " of " ++ chosen.branch ++ " again for " ++ targetName chosen.target ++ ", with the project's current environment variables."

                                    Promote chosen ->
                                        "Production domains of " ++ chosen.project ++ " will serve " ++ chosen.url ++ "."

                                    Rollback chosen ->
                                        "Production domains of " ++ chosen.project ++ " will serve " ++ chosen.id ++ " again, built from " ++ chosen.sha ++ "."

                                    _ ->
                                        ""
                                )
                        , confirm = "Continue"
                        , onConfirm = Confirm
                        , onClose = Dismiss
                        }
                    ]

                _ ->
                    []


        offers chosen =
            let
                redeploy =
                    ( "Redeploy", Redeploy chosen, Widget.Accent )

                cancel =
                    ( "Cancel Deployment", Cancel chosen, Widget.Danger )
            in
            case ( chosen.state, chosen.target, standing chosen ) of
                ( Ready, Preview, _ ) ->
                    [ redeploy, ( "Promote to Production", Promote chosen, Widget.Normal ) ]

                ( Ready, Production, Standby ) ->
                    [ redeploy, ( "Instant Rollback", Rollback chosen, Widget.Normal ) ]

                ( Ready, Production, Live ) ->
                    [ redeploy ]

                ( Failed, _, _ ) ->
                    [ redeploy ]

                ( Canceled, _, _ ) ->
                    [ redeploy ]

                ( Building, _, _ ) ->
                    [ cancel ]

                ( Queued, _, _ ) ->
                    [ cancel ]

        currentTag chosen =
            case standing chosen of
                Live ->
                    [ Widget.tag Widget.Blue "Current" ]

                Standby ->
                    []

        deploymentsTable rows =
            let
                kept =
                    rows
                        |> List.filter
                            (\row ->
                                case model.shown of
                                    AllTargets ->
                                        True

                                    Only target ->
                                        row.target == target
                            )
                        |> List.filter
                            (\row ->
                                String.isEmpty model.search
                                    || List.any (String.contains (String.toLower model.search)) [ String.toLower row.branch, String.toLower row.message, String.toLower row.id ]
                            )
            in
            Widget.column
                [ Widget.toolbar
                    [ Widget.search "Branch, commit or deployment" Search
                    , Widget.dropdown "Environment"
                        [ "All Environments", "Production", "Preview" ]
                        (case model.shown of
                            AllTargets ->
                                "All Environments"

                            Only target ->
                                targetName target
                        )
                        Show
                    ]
                , if List.isEmpty kept then
                    Widget.emptyState Widget.NotFound "No deployments" "No deployment matches the filters." []

                  else
                    Widget.table [ "Deployment", "Status", "Environment", "Branch", "Commit", "Created", "" ]
                        (List.map
                            (\row ->
                                [ Widget.link row.id (Go (AtDeployment row.id))
                                , stateTag row.state
                                , Widget.line (Widget.text (targetName row.target) :: currentTag row)
                                , Widget.code row.branch
                                , Widget.column [ Widget.text row.message, Widget.muted (row.sha ++ " · " ++ row.author) ]
                                , Widget.muted (moment row.created)
                                , Widget.menu (( "Inspect", Go (AtDeployment row.id) ) :: List.map (\( label, action, _ ) -> ( label, Ask action )) (offers row))
                                ]
                            )
                            kept
                        )
                ]

        projectTile project =
            Widget.clickableTile (Go (InProject project.name))
                (Widget.heading project.name
                    :: Widget.muted (project.repo ++ " · " ++ project.framework)
                    :: (project.production
                            |> Maybe.map
                                (\live ->
                                    [ Widget.line [ stateTag live.state, Widget.code (List.head project.aliases |> Maybe.withDefault live.url) ]
                                    , Widget.text live.message
                                    , Widget.muted (live.branch ++ " · " ++ moment live.created)
                                    ]
                                )
                            |> Maybe.withDefault [ Widget.muted "No production deployment" ]
                       )
                )

        home =
            { title = team |> Maybe.map .name |> Maybe.withDefault "Vercel"
            , subtitle = "Projects and deployments of the team"
            , actions = []
            , body =
                Widget.column
                    (outcome
                        ++ (case Feed.withDefault [] model.teams of
                                _ :: _ :: _ ->
                                    [ Widget.dropdown "Team" (List.map .name (Feed.withDefault [] model.teams)) (team |> Maybe.map .name |> Maybe.withDefault "") PickTeam ]

                                _ ->
                                    []
                           )
                        ++ [ Widget.tabs
                                [ ( "Projects"
                                  , broken "projects" model.projects
                                        (\found ->
                                            if List.isEmpty found then
                                                Widget.emptyState Widget.NoData "No projects yet" "Import a Git repository to create the team's first project." []

                                            else
                                                Widget.grid (List.map (\project -> ( 8, projectTile project )) found)
                                        )
                                  )
                                , ( "Deployments", broken "deployments" model.deployments deploymentsTable )
                                ]
                           ]
                    )
            }

        projectPage name =
            let
                project =
                    projects |> List.filter (\found -> found.name == name) |> List.head
            in
            { title = name
            , subtitle = project |> Maybe.map (\found -> found.repo ++ " · " ++ found.framework) |> Maybe.withDefault "Project"
            , actions = [ Widget.button "Add Environment Variable" (Ask (AddEnv name)) ]
            , body =
                Widget.column
                    (crumbs [ ( name, Go (InProject name) ) ]
                        :: outcome
                        ++ [ Widget.tabs
                                [ ( "Project"
                                  , project
                                        |> Maybe.andThen .production
                                        |> Maybe.map
                                            (\live ->
                                                Widget.card "Production Deployment"
                                                    (Widget.keyValueWith
                                                        [ ( "Deployment", Widget.link live.id (Go (AtDeployment live.id)) )
                                                        , ( "Status", stateTag live.state )
                                                        , ( "Domains", Widget.column (List.map Widget.code (project |> Maybe.map .aliases |> Maybe.withDefault [])) )
                                                        , ( "Source", Widget.code live.branch )
                                                        , ( "Commit", Widget.text (live.sha ++ " " ++ live.message) )
                                                        , ( "Created", Widget.text (moment live.created ++ " by " ++ live.author) )
                                                        ]
                                                    )
                                                    [ Widget.link "Inspect deployment" (Go (AtDeployment live.id)) ]
                                            )
                                        |> Maybe.withDefault (Widget.emptyState Widget.NoData "No production deployment" "Push to the production branch or promote a preview." [])
                                  )
                                , ( "Deployments", broken "deployments" model.deployments deploymentsTable )
                                , ( "Domains"
                                  , broken "domains" model.domains
                                        (\domains ->
                                            Widget.table [ "Domain", "Serves" ]
                                                (List.map
                                                    (\domain ->
                                                        [ Widget.code domain.name
                                                        , case domain.serves of
                                                            ProductionDomain ->
                                                                Widget.tag Widget.Blue "Production"

                                                            Branch branch ->
                                                                Widget.line [ Widget.tag Widget.Teal "Preview", Widget.muted ("branch " ++ branch) ]

                                                            Redirect to ->
                                                                Widget.line [ Widget.tag Widget.Gray "308", Widget.muted ("redirects to " ++ to) ]
                                                        ]
                                                    )
                                                    domains
                                                )
                                        )
                                  )
                                , ( "Environment Variables"
                                  , broken "environment variables" model.envs
                                        (\envs ->
                                            Widget.table [ "Key", "Environments", "Type", "Updated" ]
                                                (List.map
                                                    (\env ->
                                                        [ Widget.code env.key
                                                        , Widget.line
                                                            (List.map
                                                                (\target ->
                                                                    if List.member target env.targets then
                                                                        Widget.tag Widget.Blue (targetName target)

                                                                    else
                                                                        Widget.tag Widget.WarmGray ("No " ++ targetName target)
                                                                )
                                                                [ Production, Preview ]
                                                            )
                                                        , Widget.muted
                                                            (case env.secrecy of
                                                                Sensitive ->
                                                                    "Sensitive"

                                                                Encrypted ->
                                                                    "Encrypted"

                                                                Plain ->
                                                                    "Plain: " ++ Maybe.withDefault "" env.value

                                                                System ->
                                                                    "System"
                                                            )
                                                        , Widget.muted (moment env.updated)
                                                        ]
                                                    )
                                                    envs
                                                )
                                        )
                                  )
                                ]
                           ]
                    )
            }

        deploymentPage id =
            let
                lines =
                    Feed.withDefault [] model.logs

                errors =
                    List.filter (\line -> line.stream == Stderr) lines

                written found =
                    if List.isEmpty found then
                        Widget.muted "No lines."

                    else
                        Widget.code
                            (String.join "\n"
                                (List.map
                                    (\line -> (moment line.created |> String.split ", " |> List.drop 1 |> List.head |> Maybe.withDefault "" |> String.replace " UTC" "") ++ "  " ++ line.text)
                                    found
                                )
                            )

                logs =
                    broken "build logs" model.logs
                        (\_ ->
                            Widget.tabs
                                [ ( "All Logs", written lines )
                                , ( "Errors (" ++ String.fromInt (List.length errors) ++ ")", written errors )
                                ]
                        )
            in
            case model.detail of
                Feed.Ready found ->
                    let
                        chosen =
                            found.deployment
                    in
                    { title = chosen.id
                    , subtitle = chosen.message
                    , actions = List.map (\( label, action, tone ) -> Widget.tonedButton tone label (Ask action)) (offers chosen)
                    , body =
                        Widget.column
                            (crumbs [ ( chosen.project, Go (InProject chosen.project) ), ( chosen.id, Go (AtDeployment chosen.id) ) ]
                                :: outcome
                                ++ (found.why |> Maybe.map (\why -> [ Widget.notification Widget.Error "Build failed" why ]) |> Maybe.withDefault [])
                                ++ [ Widget.grid
                                        [ ( 6
                                          , Widget.card "Deployment"
                                                (Widget.keyValueWith
                                                    [ ( "Status", stateTag chosen.state )
                                                    , ( "Environment", Widget.line (Widget.text (targetName chosen.target) :: currentTag chosen) )
                                                    , ( "Domains"
                                                      , if List.isEmpty found.aliases then
                                                            Widget.muted "None"

                                                        else
                                                            Widget.column (List.map Widget.code found.aliases)
                                                      )
                                                    , ( "URL", Widget.text chosen.url )
                                                    , ( "Source", Widget.code chosen.branch )
                                                    , ( "Commit", Widget.text (chosen.sha ++ " " ++ chosen.message) )
                                                    , ( "Created", Widget.text (moment chosen.created ++ " by " ++ chosen.author) )
                                                    , ( "Duration", Widget.text (found.took |> Maybe.map (\seconds -> String.fromInt seconds ++ "s") |> Maybe.withDefault "Running") )
                                                    ]
                                                )
                                                []
                                          )
                                        , ( 10, Widget.card "Build Logs" logs [] )
                                        ]
                                   ]
                            )
                    }

                _ ->
                    { title = id
                    , subtitle = "Deployment"
                    , actions = []
                    , body = Widget.column [ crumbs [ ( id, Go (AtDeployment id) ) ], broken "the deployment" model.detail (\_ -> Widget.none) ]
                    }

        chosenPage =
            case model.place of
                Home ->
                    home

                InProject name ->
                    projectPage name

                AtDeployment id ->
                    deploymentPage id
    in
    Widget.screen "Vercel"
        (Widget.page
            { title = chosenPage.title
            , subtitle = chosenPage.subtitle
            , actions = chosenPage.actions
            , body = Widget.column (chosenPage.body :: dialog)
            }
        )
