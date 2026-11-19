module GrafanaDashboards exposing (main)

import Feed
import Grafana
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Hit =
    { uid : String, title : String, folder : String, tags : List String, about : String }


type alias Model =
    { hits : Feed.Feed (List Hit)
    , folders : Feed.Feed (List String)
    , query : String
    , folder : String
    , picked : Maybe Hit
    , link : Feed.Feed String
    }


type Msg
    = GotHits Json.Decode.Value
    | GotFolders Json.Decode.Value
    | GotLink Json.Decode.Value
    | Search String
    | Folder String
    | Pick Hit


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { hits = Feed.Waiting, folders = Feed.Waiting, query = "", folder = everywhere, picked = Nothing, link = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


everywhere : String
everywhere =
    "All folders"


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        ([ Grafana.searchDashboardsFeed
            (Json.Encode.object
                (( "query", Json.Encode.string model.query )
                    :: (if model.folder == everywhere then
                            []

                        else
                            [ ( "folderPath", Json.Encode.string model.folder ) ]
                       )
                )
            )
            GotHits
         , Grafana.searchFoldersFeed (Json.Encode.object [ ( "query", Json.Encode.string "" ) ]) GotFolders
         ]
            ++ (model.picked
                    |> Maybe.map
                        (\hit -> [ Grafana.generateDeeplinkFeed (Json.Encode.object [ ( "resourceType", Json.Encode.string "dashboard" ), ( "dashboardUid", Json.Encode.string hit.uid ) ]) GotLink ])
                    |> Maybe.withDefault []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotHits value ->
            ( { model
                | hits =
                    Feed.decode
                        (Json.Decode.field "dashboards"
                            (Json.Decode.list
                                (Json.Decode.map5 Hit
                                    (Json.Decode.field "uid" Json.Decode.string)
                                    (Json.Decode.field "title" Json.Decode.string)
                                    (Json.Decode.oneOf [ Json.Decode.field "folderTitle" Json.Decode.string, Json.Decode.succeed "General" ])
                                    (Json.Decode.oneOf [ Json.Decode.field "tags" (Json.Decode.list Json.Decode.string), Json.Decode.succeed [] ])
                                    (Json.Decode.oneOf [ Json.Decode.field "description" Json.Decode.string, Json.Decode.succeed "" ])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotFolders value ->
            ( { model | folders = Feed.decode (Json.Decode.field "dashboards" (Json.Decode.list (Json.Decode.field "title" Json.Decode.string))) value }, Cmd.none )

        GotLink value ->
            ( { model | link = Feed.decode Json.Decode.string value }, Cmd.none )

        Search query ->
            ( { model | query = query, hits = Feed.Waiting }, Cmd.none )

        Folder name ->
            ( { model | folder = name, hits = Feed.Waiting }, Cmd.none )

        Pick hit ->
            ( { model | picked = Just hit, link = Feed.Waiting }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    Widget.panel "Grafana dashboards"
        [ Widget.toolbar
            [ Widget.search "Search dashboards" Search
            , Widget.dropdown "Folder" (everywhere :: Feed.withDefault [] model.folders) model.folder Folder
            ]
        , model.picked
            |> Maybe.map
                (\hit ->
                    Widget.tile
                        [ Widget.heading hit.title
                        , Widget.muted (hit.folder ++ " · " ++ hit.about)
                        , case model.link of
                            Feed.Ready url ->
                                Widget.externalLink "Open in Grafana" url

                            _ ->
                                Widget.none
                        ]
                )
            |> Maybe.withDefault Widget.none
        , case model.hits of
            Feed.Waiting ->
                Widget.skeleton 4

            Feed.Ready [] ->
                Widget.emptyState Widget.NotFound "No dashboards" "Nothing matches the search in this folder." []

            Feed.Ready hits ->
                Widget.table [ "Dashboard", "Folder", "Tags" ]
                    (List.map
                        (\hit ->
                            [ Widget.column [ Widget.link hit.title (Pick hit), Widget.muted hit.about ]
                            , Widget.text hit.folder
                            , Widget.line (List.map (Widget.tag Widget.Blue) hit.tags)
                            ]
                        )
                        hits
                    )

            Feed.Refused error ->
                Widget.notification Widget.Error "Grafana refused" (Json.Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "Grafana answered something unexpected" report
        ]
