module VercelDeployment exposing (main)

import Bus
import Feed
import Json.Decode
import Json.Encode
import Live
import Vercel
import Widget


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
    { id : String, project : String, projectId : String, url : String, created : Int, state : State, target : Target, branch : String, sha : String, message : String, author : String }


type alias Detail =
    { deployment : Deployment, aliases : List String, took : Maybe Int, why : Maybe String }


type alias LogLine =
    { created : Int, failing : Stream, text : String }


type Stream
    = Ordinary
    | Stderr


{-| Which deployment the page shows: the latest failure Vercel lists, or one the person picked.
-}
type Focus
    = LatestFailure
    | Picked String


{-| A change the person asks Vercel for.
-}
type Action
    = Redeploy Deployment
    | Promote Deployment
    | Rollback Deployment
    | Cancel Deployment


type Step
    = Idle
    | Running Action
    | Done Action
    | Denied Action String


type alias Model =
    { team : Maybe String
    , deployments : Feed.Feed (List Deployment)
    , focus : Focus
    , detail : Feed.Feed Detail
    , logs : Feed.Feed (List LogLine)
    , step : Step
    }


type Msg
    = GotTeam Json.Decode.Value
    | GotDeployments Json.Decode.Value
    | GotDetail Json.Decode.Value
    | GotLogs Json.Decode.Value
    | Pick String
    | Run Action
    | Ran Action (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { team = Nothing, deployments = Feed.Waiting, focus = LatestFailure, detail = Feed.Waiting, logs = Feed.Waiting, step = Idle }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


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


chosen : Model -> Maybe String
chosen model =
    case model.focus of
        Picked id ->
            Just id

        LatestFailure ->
            let
                listed =
                    Feed.withDefault [] model.deployments

                failed =
                    List.filter (\found -> found.state == Failed) listed
            in
            List.filter (\found -> found.target == Production) failed
                ++ failed
                ++ listed
                |> List.head
                |> Maybe.map .id


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        reading team =
            let
                teamed pairs =
                    Json.Encode.object (( "teamId", Json.Encode.string team ) :: pairs)
            in
            Vercel.listDeploymentsFeed (teamed [ ( "limit", Json.Encode.int 20 ) ]) GotDeployments
                :: (chosen model
                        |> Maybe.map
                            (\id ->
                                [ Vercel.getDeploymentFeed (teamed [ ( "idOrUrl", Json.Encode.string id ) ]) GotDetail
                                , Vercel.getDeploymentBuildLogsFeed (teamed [ ( "idOrUrl", Json.Encode.string id ), ( "limit", Json.Encode.int 100 ) ]) GotLogs
                                ]
                            )
                        |> Maybe.withDefault []
                   )
    in
    Sub.batch (Vercel.listTeamsFeed (Json.Encode.object []) GotTeam :: (model.team |> Maybe.map reading |> Maybe.withDefault []))


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotTeam value ->
            ( { model | team = Json.Decode.decodeValue (Json.Decode.field "teams" (Json.Decode.index 0 (Json.Decode.field "id" Json.Decode.string))) value |> Result.toMaybe }, Cmd.none )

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
                                    if kind == "stderr" then
                                        Stderr

                                    else
                                        Ordinary
                                )
                        )
                        (Json.Decode.oneOf [ Json.Decode.field "text" Json.Decode.string, Json.Decode.at [ "payload", "text" ] Json.Decode.string ])
            in
            ( { model | logs = Feed.decode (Json.Decode.oneOf [ Json.Decode.field "logs" (Json.Decode.list line), Json.Decode.list line ]) value }, Cmd.none )

        Pick label ->
            ( { model
                | focus = Picked (String.split " " label |> List.head |> Maybe.withDefault label)
                , detail = Feed.Waiting
                , logs = Feed.Waiting
                , step = Idle
              }
            , Cmd.none
            )

        Run action ->
            let
                teamed pairs =
                    Json.Encode.object (( "teamId", Json.Encode.string (Maybe.withDefault "" model.team) ) :: pairs)
            in
            ( { model | step = Running action }
            , Live.attempt (Ran action)
                (case action of
                    Redeploy found ->
                        Vercel.createDeployment
                            (teamed
                                [ ( "requestBody"
                                  , Json.Encode.object
                                        [ ( "name", Json.Encode.string found.project )
                                        , ( "deploymentId", Json.Encode.string found.id )
                                        , ( "target"
                                          , Json.Encode.string
                                                (case found.target of
                                                    Production ->
                                                        "production"

                                                    Preview ->
                                                        "preview"
                                                )
                                          )
                                        ]
                                  )
                                ]
                            )

                    Promote found ->
                        Vercel.requestPromote (teamed [ ( "projectId", Json.Encode.string found.projectId ), ( "deploymentId", Json.Encode.string found.id ) ])

                    Rollback found ->
                        Vercel.requestRollback (teamed [ ( "projectId", Json.Encode.string found.projectId ), ( "deploymentId", Json.Encode.string found.id ) ])

                    Cancel found ->
                        Vercel.cancelDeployment (teamed [ ( "id", Json.Encode.string found.id ) ])
                )
            )

        Ran (Redeploy found) (Ok value) ->
            ( { model
                | step = Done (Redeploy found)
                , focus =
                    Json.Decode.decodeValue (Json.Decode.field "id" Json.Decode.string) value
                        |> Result.map Picked
                        |> Result.withDefault model.focus
                , detail = Feed.Waiting
                , logs = Feed.Waiting
              }
            , Cmd.none
            )

        Ran action (Ok _) ->
            ( { model | step = Done action }, Cmd.none )

        Ran action (Err why) ->
            ( { model | step = Denied action why }, Cmd.none )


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
    in
    if ms <= 0 then
        "—"

    else
        ([ "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" ] |> List.drop (month - 1) |> List.head |> Maybe.withDefault "")
            ++ " "
            ++ String.fromInt day
            ++ ", "
            ++ pad (clock // 60)
            ++ ":"
            ++ pad (modBy 60 clock)
            ++ " UTC"


view : Model -> Widget.Widget Msg
view model =
    let
        listed =
            Feed.withDefault [] model.deployments

        targetName target =
            case target of
                Production ->
                    "Production"

                Preview ->
                    "Preview"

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

        described action =
            case action of
                Redeploy found ->
                    "Redeploy " ++ found.id

                Promote found ->
                    "Promote " ++ found.id ++ " to production"

                Rollback found ->
                    "Roll back production to " ++ found.id

                Cancel found ->
                    "Cancel " ++ found.id

        outcome =
            case model.step of
                Idle ->
                    []

                Running action ->
                    [ Widget.loading Widget.Active (described action ++ ": waiting for confirmation") ]

                Done action ->
                    [ Widget.notification Widget.Success (described action) "Vercel accepted the change" ]

                Denied action why ->
                    [ Widget.notification Widget.Error (described action ++ " was refused") why ]

        label found =
            found.id ++ " · " ++ targetName found.target ++ " · " ++ found.branch

        picker =
            case listed of
                [] ->
                    Widget.none

                _ ->
                    Widget.dropdown "Deployment"
                        (List.map label listed)
                        (chosen model |> Maybe.andThen (\id -> List.head (List.filter (\found -> found.id == id) listed)) |> Maybe.map label |> Maybe.withDefault "")
                        Pick

        offers found aliases =
            let
                redeploy =
                    Widget.tonedButton Widget.Accent "Redeploy" (Run (Redeploy found))

                cancel =
                    Widget.tonedButton Widget.Danger "Cancel Deployment" (Run (Cancel found))
            in
            case ( found.state, found.target, aliases ) of
                ( Ready, Preview, _ ) ->
                    [ redeploy, Widget.button "Promote to Production" (Run (Promote found)) ]

                ( Ready, Production, [] ) ->
                    [ redeploy, Widget.button "Instant Rollback" (Run (Rollback found)) ]

                ( Ready, Production, _ ) ->
                    [ redeploy ]

                ( Failed, _, _ ) ->
                    [ redeploy ]

                ( Canceled, _, _ ) ->
                    [ redeploy ]

                ( Building, _, _ ) ->
                    [ cancel ]

                ( Queued, _, _ ) ->
                    [ cancel ]

        lines =
            Feed.withDefault [] model.logs

        written found =
            if List.isEmpty found then
                Widget.muted "No lines."

            else
                Widget.code (String.join "\n" (List.map (\line -> (moment line.created |> String.split ", " |> List.drop 1 |> List.head |> Maybe.withDefault "" |> String.replace " UTC" "") ++ "  " ++ line.text) found))

        errors =
            List.filter (\line -> line.failing == Stderr) lines

        body =
            case model.detail of
                Feed.Ready found ->
                    let
                        shown =
                            found.deployment
                    in
                    Widget.column
                        (outcome
                            ++ [ Widget.toolbar (picker :: offers shown found.aliases) ]
                            ++ (found.why |> Maybe.map (\why -> [ Widget.notification Widget.Error "Build failed" why ]) |> Maybe.withDefault [])
                            ++ [ Widget.keyValueWith
                                    [ ( "Status", stateTag shown.state )
                                    , ( "Project", Widget.text shown.project )
                                    , ( "Environment", Widget.text (targetName shown.target) )
                                    , ( "Domains"
                                      , if List.isEmpty found.aliases then
                                            Widget.muted "None"

                                        else
                                            Widget.column (List.map Widget.code found.aliases)
                                      )
                                    , ( "Source", Widget.code shown.branch )
                                    , ( "Commit", Widget.text (shown.sha ++ " " ++ shown.message) )
                                    , ( "Created", Widget.text (moment shown.created ++ " by " ++ shown.author) )
                                    , ( "Duration", Widget.text (found.took |> Maybe.map (\seconds -> String.fromInt seconds ++ "s") |> Maybe.withDefault "Running") )
                                    ]
                               , Widget.tabs
                                    [ ( "Build Logs", written lines )
                                    , ( "Errors (" ++ String.fromInt (List.length errors) ++ ")", written errors )
                                    ]
                               ]
                        )

                Feed.Waiting ->
                    case model.deployments of
                        Feed.Ready [] ->
                            Widget.emptyState Widget.NoData "No deployments" "The team has not deployed yet." []

                        _ ->
                            Widget.skeleton 6

                Feed.Refused error ->
                    Widget.notification Widget.Error "Vercel did not return the deployment" (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error "Vercel's deployment did not fit" report
    in
    Widget.panel "Vercel deployment" [ body ]
