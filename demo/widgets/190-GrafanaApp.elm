module GrafanaApp exposing (main)

import Feed
import Grafana
import Json.Decode
import Json.Encode
import Live
import Widget


{-| How a panel draws its query.
-}
type Drawing
    = Timeseries
    | Stat
    | Other String


type alias Panel =
    { id : Int, title : String, drawing : Drawing }


type alias Summary =
    { title : String, about : String, tags : List String, folder : String, panels : List Panel }


type alias Target =
    { title : String, expr : String, source : String }


type alias Hit =
    { uid : String, title : String, folder : String, tags : List String }


{-| What the Dashboards tab shows: the browser, or one dashboard picked from it.
-}
type Place
    = Browsing
    | Inside String


type alias Model =
    { place : Place
    , hits : Feed.Feed (List Hit)
    , starred : Feed.Feed (List String)
    , query : String
    , summary : Feed.Feed Summary
    , targets : Feed.Feed (List Target)
    , data : List ( String, Feed.Feed (List Widget.Point) )
    , link : Feed.Feed String
    }


type Msg
    = GotHits Json.Decode.Value
    | GotStarred Json.Decode.Value
    | Search String
    | Pick String
    | Back
    | GotSummary Json.Decode.Value
    | GotTargets Json.Decode.Value
    | GotData String Json.Decode.Value
    | GotLink Json.Decode.Value


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { place = Browsing, hits = Feed.Waiting, starred = Feed.Waiting, query = "", summary = Feed.Waiting, targets = Feed.Waiting, data = [], link = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


focused : Model -> Maybe String
focused model =
    case model.place of
        Inside uid ->
            Just uid

        Browsing ->
            Nothing


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        (Grafana.searchDashboardsFeed (Json.Encode.object [ ( "query", Json.Encode.string model.query ) ]) GotHits
            :: Grafana.searchDashboardsFeed (Json.Encode.object [ ( "starred", Json.Encode.bool True ) ]) GotStarred
            :: (focused model
                    |> Maybe.map
                        (\uid ->
                            [ Grafana.getDashboardSummaryFeed (Json.Encode.object [ ( "uid", Json.Encode.string uid ) ]) GotSummary
                            , Grafana.getDashboardPanelQueriesFeed (Json.Encode.object [ ( "uid", Json.Encode.string uid ) ]) GotTargets
                            , Grafana.generateDeeplinkFeed (Json.Encode.object [ ( "resourceType", Json.Encode.string "dashboard" ), ( "dashboardUid", Json.Encode.string uid ) ]) GotLink
                            ]
                                ++ List.map
                                    (\target ->
                                        Grafana.queryPrometheusFeed
                                            (Json.Encode.object
                                                [ ( "datasourceUid", Json.Encode.string target.source )
                                                , ( "expr", Json.Encode.string target.expr )
                                                , ( "startTime", Json.Encode.string "now-2h" )
                                                , ( "endTime", Json.Encode.string "now" )
                                                , ( "stepSeconds", Json.Encode.int 600 )
                                                , ( "queryType", Json.Encode.string "range" )
                                                ]
                                            )
                                            (GotData target.title)
                                    )
                                    (Feed.withDefault [] model.targets)
                        )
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
                                (Json.Decode.map4 Hit
                                    (Json.Decode.field "uid" Json.Decode.string)
                                    (Json.Decode.field "title" Json.Decode.string)
                                    (Json.Decode.oneOf [ Json.Decode.field "folderTitle" Json.Decode.string, Json.Decode.succeed "General" ])
                                    (Json.Decode.oneOf [ Json.Decode.field "tags" (Json.Decode.list Json.Decode.string), Json.Decode.succeed [] ])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotStarred value ->
            ( { model | starred = Feed.decode (Json.Decode.field "dashboards" (Json.Decode.list (Json.Decode.field "uid" Json.Decode.string))) value }, Cmd.none )

        Search query ->
            ( { model | query = query, hits = Feed.Waiting }, Cmd.none )

        Pick uid ->
            ( { model | place = Inside uid, summary = Feed.Waiting, targets = Feed.Waiting, data = [], link = Feed.Waiting }, Cmd.none )

        Back ->
            ( { model | place = Browsing }, Cmd.none )

        GotSummary value ->
            ( { model
                | summary =
                    Feed.decode
                        (Json.Decode.map5 Summary
                            (Json.Decode.field "title" Json.Decode.string)
                            (Json.Decode.oneOf [ Json.Decode.field "description" Json.Decode.string, Json.Decode.succeed "" ])
                            (Json.Decode.oneOf [ Json.Decode.field "tags" (Json.Decode.list Json.Decode.string), Json.Decode.succeed [] ])
                            (Json.Decode.oneOf [ Json.Decode.at [ "meta", "folderTitle" ] Json.Decode.string, Json.Decode.succeed "" ])
                            (Json.Decode.field "panels"
                                (Json.Decode.list
                                    (Json.Decode.map3 Panel
                                        (Json.Decode.field "id" Json.Decode.int)
                                        (Json.Decode.field "title" Json.Decode.string)
                                        (Json.Decode.field "type"
                                            (Json.Decode.map
                                                (\kind ->
                                                    case kind of
                                                        "timeseries" ->
                                                            Timeseries

                                                        "graph" ->
                                                            Timeseries

                                                        "stat" ->
                                                            Stat

                                                        "gauge" ->
                                                            Stat

                                                        other ->
                                                            Other other
                                                )
                                                Json.Decode.string
                                            )
                                        )
                                    )
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotTargets value ->
            ( { model
                | targets =
                    Feed.decode
                        (Json.Decode.list
                            (Json.Decode.map3 Target
                                (Json.Decode.field "title" Json.Decode.string)
                                (Json.Decode.field "query" Json.Decode.string)
                                (Json.Decode.at [ "datasource", "uid" ] Json.Decode.string)
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotData title value ->
            ( { model
                | data =
                    ( title
                    , Feed.decode
                        (Json.Decode.field "data"
                            (Json.Decode.map List.concat
                                (Json.Decode.list
                                    (Json.Decode.field "values"
                                        (Json.Decode.list
                                            (Json.Decode.map2
                                                (\seconds written ->
                                                    let
                                                        minutes =
                                                            modBy 1440 (floor seconds // 60)
                                                    in
                                                    { group = title
                                                    , key = String.padLeft 2 '0' (String.fromInt (minutes // 60)) ++ ":" ++ String.padLeft 2 '0' (String.fromInt (modBy 60 minutes))
                                                    , value = String.toFloat written |> Maybe.withDefault 0
                                                    }
                                                )
                                                (Json.Decode.index 0 Json.Decode.float)
                                                (Json.Decode.index 1 Json.Decode.string)
                                            )
                                        )
                                    )
                                )
                            )
                        )
                        value
                    )
                        :: List.filter (\( known, _ ) -> known /= title) model.data
              }
            , Cmd.none
            )

        GotLink value ->
            ( { model | link = Feed.decode Json.Decode.string value }, Cmd.none )


shown : (a -> Widget.Widget Msg) -> Feed.Feed a -> Widget.Widget Msg
shown draw feed =
    case feed of
        Feed.Waiting ->
            Widget.skeleton 3

        Feed.Ready value ->
            draw value

        Feed.Refused error ->
            Widget.notification Widget.Error "Grafana refused" (Json.Encode.encode 0 error)

        Feed.Garbled report ->
            Widget.notification Widget.Error "Grafana answered something unexpected" report


view : Model -> Widget.Widget Msg
view model =
    let
        board summary =
            let
                data panel =
                    model.data |> List.filter (\( title, _ ) -> title == panel.title) |> List.head |> Maybe.map Tuple.second |> Maybe.withDefault Feed.Waiting

                expr panel =
                    Feed.withDefault [] model.targets |> List.filter (\target -> target.title == panel.title) |> List.head |> Maybe.map .expr |> Maybe.withDefault ""

                drawn panel =
                    ( case panel.drawing of
                        Stat ->
                            4

                        _ ->
                            8
                    , Widget.card panel.title
                        (shown
                            (\points ->
                                case panel.drawing of
                                    Stat ->
                                        points |> List.reverse |> List.head |> Maybe.map (\last -> Widget.metric panel.title last.value) |> Maybe.withDefault (Widget.muted "No data")

                                    Timeseries ->
                                        Widget.chart Widget.LineChart panel.title points

                                    Other kind ->
                                        Widget.muted ("A " ++ kind ++ " panel is not drawn here")
                            )
                            (data panel)
                        )
                        [ Widget.code (expr panel) ]
                    )
            in
            Widget.column
                [ Widget.heading summary.title
                , Widget.line
                    ([ Widget.muted (summary.folder ++ " · " ++ summary.about) ]
                        ++ List.map (Widget.tag Widget.Blue) summary.tags
                        ++ (case model.link of
                                Feed.Ready url ->
                                    [ Widget.externalLink "Open in Grafana" url ]

                                _ ->
                                    []
                           )
                    )
                , Widget.grid (List.map drawn summary.panels)
                ]
    in
    Widget.screen "Grafana"
        (Widget.page
            { title = "Grafana"
            , subtitle = "Dashboards, alert rules and Explore"
            , actions = []
            , body =
                Widget.tabs
                    [ ( "Dashboards"
                      , case model.place of
                            Browsing ->
                                let
                                    starred =
                                        Feed.withDefault [] model.starred

                                    folders hits =
                                        List.foldl
                                            (\hit known ->
                                                if List.member hit.folder known then
                                                    known

                                                else
                                                    known ++ [ hit.folder ]
                                            )
                                            []
                                            hits
                                in
                                Widget.column
                                    [ Widget.search "Search dashboards" Search
                                    , shown
                                        (\hits ->
                                            if List.isEmpty hits then
                                                Widget.emptyState Widget.NotFound "No dashboards" "Nothing matches the search." []

                                            else
                                                Widget.column
                                                    (List.map
                                                        (\folder ->
                                                            Widget.card folder
                                                                (Widget.structuredList [ "Dashboard", "Tags", "" ]
                                                                    (hits
                                                                        |> List.filter (\hit -> hit.folder == folder)
                                                                        |> List.map
                                                                            (\hit ->
                                                                                [ Widget.link hit.title (Pick hit.uid)
                                                                                , Widget.line (List.map (Widget.tag Widget.Blue) hit.tags)
                                                                                , if List.member hit.uid starred then
                                                                                    Widget.tag Widget.Magenta "Starred"

                                                                                  else
                                                                                    Widget.none
                                                                                ]
                                                                            )
                                                                    )
                                                                )
                                                                []
                                                        )
                                                        (folders hits)
                                                    )
                                        )
                                        model.hits
                                    ]

                            Inside uid ->
                                Widget.column [ Widget.breadcrumb [ ( "Dashboards", Back ), ( uid, Pick uid ) ], shown board model.summary ]
                      )
                    , ( "Alerting", Widget.embed "GrafanaAlerts" )
                    , ( "Explore", Widget.embed "GrafanaExplore" )
                    ]
            }
        )
