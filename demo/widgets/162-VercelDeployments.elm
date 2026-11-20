module VercelDeployments exposing (main)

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
    { id : String, project : String, created : Int, state : State, target : Target, branch : String, sha : String, message : String, author : String }


{-| Which deployments the table keeps.
-}
type Shown
    = Everything
    | Only Target


{-| A redeploy the person asked for and how it ended.
-}
type Step
    = Idle
    | Running String
    | Done String String
    | Denied String String


type alias Model =
    { team : Maybe String, deployments : Feed.Feed (List Deployment), shown : Shown, search : String, step : Step }


type Msg
    = GotTeam Json.Decode.Value
    | GotDeployments Json.Decode.Value
    | Show String
    | Search String
    | Redeploy Deployment
    | Ran String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { team = Nothing, deployments = Feed.Waiting, shown = Everything, search = "", step = Idle }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        (Vercel.listTeamsFeed (Json.Encode.object []) GotTeam
            :: (model.team
                    |> Maybe.map (\team -> [ Vercel.listDeploymentsFeed (Json.Encode.object [ ( "teamId", Json.Encode.string team ), ( "limit", Json.Encode.int 40 ) ]) GotDeployments ])
                    |> Maybe.withDefault []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotTeam value ->
            ( { model | team = Json.Decode.decodeValue (Json.Decode.field "teams" (Json.Decode.index 0 (Json.Decode.field "id" Json.Decode.string))) value |> Result.toMaybe }, Cmd.none )

        GotDeployments value ->
            let
                optional path decoder fallback =
                    Json.Decode.map (Maybe.withDefault fallback) (Json.Decode.maybe (Json.Decode.at path decoder))

                with decoder apply =
                    Json.Decode.map2 (\value function -> function value) decoder apply
            in
            ( { model
                | deployments =
                    Feed.decode
                        (Json.Decode.field "deployments"
                            (Json.Decode.list
                                (Json.Decode.succeed Deployment
                                    |> with (Json.Decode.field "uid" Json.Decode.string)
                                    |> with (Json.Decode.field "name" Json.Decode.string)
                                    |> with (optional [ "created" ] Json.Decode.int 0)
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
                                )
                            )
                        )
                        value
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
                            Everything
              }
            , Cmd.none
            )

        Search words ->
            ( { model | search = words }, Cmd.none )

        Redeploy chosen ->
            ( { model | step = Running chosen.id }
            , Live.attempt (Ran chosen.id)
                (Vercel.createDeployment
                    (Json.Encode.object
                        [ ( "teamId", Json.Encode.string (Maybe.withDefault "" model.team) )
                        , ( "requestBody"
                          , Json.Encode.object
                                [ ( "name", Json.Encode.string chosen.project )
                                , ( "deploymentId", Json.Encode.string chosen.id )
                                , ( "target"
                                  , Json.Encode.string
                                        (case chosen.target of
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
                )
            )

        Ran id (Ok value) ->
            ( { model | step = Done id (Json.Decode.decodeValue (Json.Decode.field "id" Json.Decode.string) value |> Result.withDefault "") }, Cmd.none )

        Ran id (Err why) ->
            ( { model | step = Denied id why }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        pad n =
            String.padLeft 2 '0' (String.fromInt n)

        clock ms =
            pad (modBy 1440 (ms // 60000) // 60) ++ ":" ++ pad (modBy 60 (ms // 60000))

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

        outcome =
            case model.step of
                Idle ->
                    []

                Running id ->
                    [ Widget.loading Widget.Active ("Redeploy " ++ id ++ ": waiting for confirmation") ]

                Done id fresh ->
                    [ Widget.notification Widget.Success ("Redeploy " ++ id) ("Vercel is building " ++ fresh) ]

                Denied id why ->
                    [ Widget.notification Widget.Error ("Redeploy " ++ id ++ " was refused") why ]

        table rows =
            let
                kept =
                    rows
                        |> List.filter
                            (\row ->
                                case model.shown of
                                    Everything ->
                                        True

                                    Only target ->
                                        row.target == target
                            )
                        |> List.filter (\row -> String.isEmpty model.search || List.any (String.contains (String.toLower model.search)) [ String.toLower row.branch, String.toLower row.message, String.toLower row.project ])

                count state =
                    toFloat (List.length (List.filter (\row -> row.state == state) rows))
            in
            Widget.column
                (outcome
                    ++ [ Widget.dashboard
                            [ Widget.tonedMetric Widget.Danger "Errors" (count Failed) ""
                            , Widget.metric "Building" (count Building)
                            , Widget.metric "Ready" (count Ready)
                            , Widget.metric "Canceled" (count Canceled)
                            ]
                       , Widget.toolbar
                            [ Widget.search "Branch, commit or project" Search
                            , Widget.dropdown "Environment"
                                [ "All Environments", "Production", "Preview" ]
                                (case model.shown of
                                    Everything ->
                                        "All Environments"

                                    Only target ->
                                        targetName target
                                )
                                Show
                            ]
                       , if List.isEmpty kept then
                            Widget.emptyState Widget.NotFound "No deployments" "No deployment matches the filters." []

                         else
                            Widget.table [ "Deployment", "Project", "Status", "Environment", "Branch", "Commit", "Created", "" ]
                                (List.map
                                    (\row ->
                                        [ Widget.code row.id
                                        , Widget.text row.project
                                        , stateTag row.state
                                        , Widget.text (targetName row.target)
                                        , Widget.code row.branch
                                        , Widget.column [ Widget.text row.message, Widget.muted (row.sha ++ " · " ++ row.author) ]
                                        , Widget.muted (clock row.created)
                                        , case row.state of
                                            Building ->
                                                Widget.none

                                            Queued ->
                                                Widget.none

                                            _ ->
                                                Widget.button "Redeploy" (Redeploy row)
                                        ]
                                    )
                                    kept
                                )
                       ]
                )
    in
    Widget.panel "Vercel deployments"
        [ case model.deployments of
            Feed.Waiting ->
                Widget.skeleton 6

            Feed.Ready rows ->
                table rows

            Feed.Refused error ->
                Widget.notification Widget.Error "Vercel did not list deployments" (Json.Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "Vercel's deployments did not fit" report
        ]
