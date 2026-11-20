module LinearProjects exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Linear
import Live
import Widget


{-| Whether an issue's status counts as finished.
-}
type Progress
    = Open
    | Finished


type alias Issue =
    { id : String, title : String, status : String, progress : Progress, project : Maybe String }


type alias Project =
    { name : String, state : String, lead : String, target : String, summary : String }


type alias Model =
    { projects : Feed.Feed (List Project), issues : List Issue }


type Msg
    = GotProjects Json.Decode.Value
    | GotIssues Json.Decode.Value


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { projects = Feed.Waiting, issues = [] }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \_ ->
                Sub.batch
                    [ Linear.listProjectsFeed (Json.Encode.object []) GotProjects
                    , Linear.listIssuesFeed (Json.Encode.object [ ( "limit", Json.Encode.int 100 ) ]) GotIssues
                    ]
        }


many : String -> Json.Decode.Decoder a -> Json.Decode.Decoder (List a)
many name decoder =
    Json.Decode.oneOf [ Json.Decode.field name (Json.Decode.list decoder), Json.Decode.list decoder ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        text name =
            Json.Decode.field name Json.Decode.string
    in
    case msg of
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

        GotIssues value ->
            ( { model
                | issues =
                    Result.withDefault model.issues
                        (Json.Decode.decodeValue
                            (many "issues"
                                (Json.Decode.map5 Issue
                                    (Json.Decode.oneOf [ text "identifier", text "id" ])
                                    (text "title")
                                    (text "status")
                                    (Json.Decode.oneOf
                                        [ text "statusType"
                                            |> Json.Decode.map
                                                (\kind ->
                                                    if kind == "completed" then
                                                        Finished

                                                    else
                                                        Open
                                                )
                                        , Json.Decode.succeed Open
                                        ]
                                    )
                                    (Json.Decode.oneOf [ Json.Decode.field "project" (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ])
                                )
                            )
                            value
                        )
              }
            , Cmd.none
            )


view : Model -> Widget.Widget Msg
view model =
    Widget.panel "Linear projects"
        [ case model.projects of
            Feed.Waiting ->
                Widget.skeleton 4

            Feed.Ready projects ->
                Widget.column
                    (List.map
                        (\project ->
                            let
                                inside =
                                    List.filter (\one -> one.project == Just project.name) model.issues
                            in
                            Widget.card project.name
                                (Widget.column
                                    [ Widget.line [ Widget.tag Widget.Teal project.state, Widget.muted ("Lead " ++ project.lead ++ " · target " ++ project.target) ]
                                    , Widget.text project.summary
                                    , Widget.progress "Completed" (List.length (List.filter (\one -> one.progress == Finished) inside)) (List.length inside)
                                    , Widget.details (String.fromInt (List.length inside) ++ " issues")
                                        (Widget.table [ "Issue", "Title", "Status" ]
                                            (List.map (\one -> [ Widget.toned Widget.Accent one.id, Widget.text one.title, Widget.tag Widget.Blue one.status ]) inside)
                                        )
                                    ]
                                )
                                []
                        )
                        projects
                    )

            Feed.Refused error ->
                Widget.notification Widget.Error "Linear refused" (Json.Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "Linear answered something unexpected" report
        ]
