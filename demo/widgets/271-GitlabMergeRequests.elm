module GitlabMergeRequests exposing (main)

import Feed
import Gitlab
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Request =
    { iid : Int, title : String, state : String, author : String, source : String, status : String }


type alias Model =
    { projects : List String, filter : String, requests : Feed.Feed (List Request) }


type Msg
    = GotProjects Json.Decode.Value
    | GotRequests Json.Decode.Value
    | Filter String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { projects = [], filter = "opened", requests = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Gitlab.listProjectsFeed (Json.Encode.object []) GotProjects
                        :: List.map
                            (\project -> Gitlab.listMergeRequestsFeed (Json.Encode.object [ ( "project_id", Json.Encode.string project ), ( "state", Json.Encode.string model.filter ) ]) GotRequests)
                            model.projects
                    )
        }


rows : List String -> Json.Decode.Decoder a -> Json.Decode.Decoder (List a)
rows names decoder =
    Json.Decode.oneOf (List.map (\name -> Json.Decode.field name (Json.Decode.list decoder)) names ++ [ Json.Decode.list decoder ])


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        either camel snake =
            Json.Decode.oneOf [ Json.Decode.field camel Json.Decode.string, Json.Decode.field snake Json.Decode.string, Json.Decode.succeed "" ]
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
            ( { model
                | requests =
                    Feed.decode
                        (rows [ "merge_requests", "nodes" ]
                            (Json.Decode.map6 Request
                                (Json.Decode.field "iid" (Json.Decode.oneOf [ Json.Decode.int, Json.Decode.string |> Json.Decode.map (String.toInt >> Maybe.withDefault 0) ]))
                                (Json.Decode.field "title" Json.Decode.string)
                                (Json.Decode.field "state" Json.Decode.string)
                                (Json.Decode.oneOf [ Json.Decode.at [ "author", "name" ] Json.Decode.string, Json.Decode.at [ "author", "username" ] Json.Decode.string, Json.Decode.succeed "" ])
                                (either "sourceBranch" "source_branch")
                                (either "detailedMergeStatus" "detailed_merge_status")
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Filter state ->
            ( { model | filter = state, requests = Feed.Waiting }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    Widget.panel ("Merge requests" ++ Maybe.withDefault "" (Maybe.map (\project -> " · " ++ project) (List.head model.projects)))
        [ Widget.dropdown "State" [ "opened", "merged", "closed", "all" ] model.filter Filter
        , case model.requests of
            Feed.Waiting ->
                Widget.skeleton 4

            Feed.Ready [] ->
                Widget.muted "No merge requests"

            Feed.Ready list ->
                Widget.table [ "", "Title", "State", "Merge status", "Author", "Branch" ]
                    (List.map
                        (\one ->
                            [ Widget.toned Widget.Accent ("!" ++ String.fromInt one.iid)
                            , Widget.text one.title
                            , Widget.tag
                                (case one.state of
                                    "merged" ->
                                        Widget.Blue

                                    "closed" ->
                                        Widget.Red

                                    _ ->
                                        Widget.Green
                                )
                                one.state
                            , Widget.muted one.status
                            , Widget.text one.author
                            , Widget.code one.source
                            ]
                        )
                        list
                    )

            Feed.Refused error ->
                Widget.notification Widget.Error "GitLab refused" (Json.Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "GitLab answered something unexpected" report
        ]
