module VercelProjects exposing (main)

import Bus
import Feed
import Json.Decode
import Json.Encode
import Live
import Vercel
import Widget


{-| What a project's production deployment shows.
-}
type Production
    = Serving { state : String, domain : String, message : String, branch : String }
    | NotDeployed


type alias Project =
    { name : String, framework : String, repo : String, production : Production }


type alias Model =
    { team : Maybe String, projects : Feed.Feed (List Project) }


type Msg
    = GotTeam Json.Decode.Value
    | GotProjects Json.Decode.Value


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { team = Nothing, projects = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Vercel.listTeamsFeed (Json.Encode.object []) GotTeam
                        :: (model.team |> Maybe.map (\team -> [ Vercel.listProjectsFeed (Json.Encode.object [ ( "teamId", Json.Encode.string team ) ]) GotProjects ]) |> Maybe.withDefault [])
                    )
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotTeam value ->
            ( { model | team = Json.Decode.decodeValue (Json.Decode.field "teams" (Json.Decode.index 0 (Json.Decode.field "id" Json.Decode.string))) value |> Result.toMaybe }, Cmd.none )

        GotProjects value ->
            let
                text path =
                    Json.Decode.oneOf [ Json.Decode.at path Json.Decode.string, Json.Decode.succeed "" ]
            in
            ( { model
                | projects =
                    Feed.decode
                        (Json.Decode.field "projects"
                            (Json.Decode.list
                                (Json.Decode.map4 Project
                                    (Json.Decode.field "name" Json.Decode.string)
                                    (Json.Decode.oneOf [ Json.Decode.field "framework" Json.Decode.string, Json.Decode.succeed "other" ])
                                    (Json.Decode.map2 (\org repo -> org ++ "/" ++ repo) (text [ "link", "org" ]) (text [ "link", "repo" ]))
                                    (Json.Decode.oneOf
                                        [ Json.Decode.at [ "targets", "production" ]
                                            (Json.Decode.map4 (\state domain message branch -> Serving { state = state, domain = domain, message = message, branch = branch })
                                                (text [ "readyState" ])
                                                (Json.Decode.oneOf [ Json.Decode.field "alias" (Json.Decode.index 0 Json.Decode.string), text [ "url" ] ])
                                                (text [ "meta", "githubCommitMessage" ])
                                                (text [ "meta", "githubCommitRef" ])
                                            )
                                        , Json.Decode.succeed NotDeployed
                                        ]
                                    )
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )


view : Model -> Widget.Widget Msg
view model =
    let
        tile project =
            Widget.tile
                (Widget.heading project.name
                    :: Widget.muted (project.repo ++ " · " ++ project.framework)
                    :: (case project.production of
                            Serving live ->
                                [ Widget.line
                                    [ if live.state == "READY" then
                                        Widget.status Bus.Done "Ready"

                                      else
                                        Widget.status Bus.Failed live.state
                                    , Widget.code live.domain
                                    ]
                                , Widget.text live.message
                                , Widget.muted live.branch
                                ]

                            NotDeployed ->
                                [ Widget.muted "No production deployment" ]
                       )
                )
    in
    Widget.panel "Vercel projects"
        [ case model.projects of
            Feed.Waiting ->
                Widget.skeleton 4

            Feed.Ready [] ->
                Widget.emptyState Widget.NoData "No projects yet" "Import a Git repository to create the team's first project." []

            Feed.Ready projects ->
                Widget.grid (List.map (\project -> ( 8, tile project )) projects)

            Feed.Refused error ->
                Widget.notification Widget.Error "Vercel did not list projects" (Json.Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "Vercel's projects did not fit" report
        ]
