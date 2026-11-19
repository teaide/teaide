module GitlabIssues exposing (main)

import Feed
import Gitlab
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Item =
    { iid : Int, title : String, state : String, author : String, labels : List String }


{-| The last change asked of GitLab and how it ended.
-}
type Outcome
    = Quiet
    | Pending String
    | Succeeded String
    | Failed String String


type alias Model =
    { projects : List String, filter : String, items : Feed.Feed (List Item), outcome : Outcome }


type Msg
    = GotProjects Json.Decode.Value
    | GotItems Json.Decode.Value
    | Filter String
    | Set Int String
    | Done String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { projects = [], filter = "opened", items = Feed.Waiting, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Gitlab.listProjectsFeed (Json.Encode.object []) GotProjects
                        :: List.map
                            (\project -> Gitlab.listWorkItemsFeed (Json.Encode.object [ ( "project_id", Json.Encode.string project ), ( "state", Json.Encode.string model.filter ) ]) GotItems)
                            model.projects
                    )
        }


rows : List String -> Json.Decode.Decoder a -> Json.Decode.Decoder (List a)
rows names decoder =
    Json.Decode.oneOf (List.map (\name -> Json.Decode.field name (Json.Decode.list decoder)) names ++ [ Json.Decode.list decoder ])


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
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

        GotItems value ->
            ( { model
                | items =
                    Feed.decode
                        (rows [ "work_items", "nodes" ]
                            (Json.Decode.map5 Item
                                (Json.Decode.field "iid" (Json.Decode.oneOf [ Json.Decode.int, Json.Decode.string |> Json.Decode.map (String.toInt >> Maybe.withDefault 0) ]))
                                (Json.Decode.field "title" Json.Decode.string)
                                (Json.Decode.field "state" Json.Decode.string |> Json.Decode.map String.toLower)
                                (Json.Decode.oneOf [ Json.Decode.at [ "author", "name" ] Json.Decode.string, Json.Decode.at [ "author", "username" ] Json.Decode.string, Json.Decode.succeed "" ])
                                (Json.Decode.oneOf
                                    [ Json.Decode.field "labels" (rows [ "nodes" ] (Json.Decode.oneOf [ Json.Decode.string, Json.Decode.field "title" Json.Decode.string ])), Json.Decode.succeed [] ]
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Filter state ->
            ( { model | filter = state, items = Feed.Waiting }, Cmd.none )

        Set iid state ->
            let
                label =
                    "#" ++ String.fromInt iid ++ " → " ++ state
            in
            ( { model | outcome = Pending label }
            , Live.attempt (Done label)
                (Gitlab.saveWorkItem
                    (Json.Encode.object
                        (List.map (\project -> ( "project_id", Json.Encode.string project )) model.projects
                            ++ [ ( "work_item_iid", Json.Encode.int iid ), ( "state", Json.Encode.string state ) ]
                        )
                    )
                )
            )

        Done label (Ok _) ->
            ( { model | outcome = Succeeded label }, Cmd.none )

        Done label (Err error) ->
            ( { model | outcome = Failed label error }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    Widget.panel "GitLab issues"
        ((case model.outcome of
            Quiet ->
                []

            Pending label ->
                [ Widget.loading Widget.Active label ]

            Succeeded label ->
                [ Widget.notification Widget.Success "Done" label ]

            Failed label error ->
                [ Widget.notification Widget.Error label error ]
         )
            ++ [ Widget.dropdown "State" [ "opened", "closed", "all" ] model.filter Filter
               , case model.items of
                    Feed.Waiting ->
                        Widget.skeleton 4

                    Feed.Ready [] ->
                        Widget.muted "No issues"

                    Feed.Ready list ->
                        Widget.table [ "", "Title", "Labels", "Author", "" ]
                            (List.map
                                (\one ->
                                    [ Widget.toned Widget.Accent ("#" ++ String.fromInt one.iid)
                                    , Widget.text one.title
                                    , Widget.line (List.map (Widget.tag Widget.Teal) one.labels)
                                    , Widget.text one.author
                                    , if one.state == "closed" then
                                        Widget.button "Reopen" (Set one.iid "opened")

                                      else
                                        Widget.button "Close" (Set one.iid "closed")
                                    ]
                                )
                                list
                            )

                    Feed.Refused error ->
                        Widget.notification Widget.Error "GitLab refused" (Json.Encode.encode 0 error)

                    Feed.Garbled report ->
                        Widget.notification Widget.Error "GitLab answered something unexpected" report
               ]
        )
