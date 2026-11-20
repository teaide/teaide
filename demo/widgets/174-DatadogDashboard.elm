module DatadogDashboard exposing (main)

import Datadog
import Feed
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Listed =
    { id : String, title : String }


type alias Tile =
    { title : String, query : String }


type alias Board =
    { title : String, about : String, url : String, tiles : List Tile }


type alias Series =
    { query : String, unit : String, points : List ( String, Float ) }


type alias Model =
    { boards : Feed.Feed (List Listed)
    , picked : Maybe String
    , board : Feed.Feed Board
    , series : Feed.Feed (List Series)
    }


type Msg
    = GotBoards Json.Decode.Value
    | GotBoard Json.Decode.Value
    | GotSeries Json.Decode.Value
    | Pick String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { boards = Feed.Waiting, picked = Nothing, board = Feed.Waiting, series = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


chosen : Model -> Maybe Listed
chosen model =
    let
        boards =
            Feed.withDefault [] model.boards
    in
    model.picked
        |> Maybe.andThen (\title -> boards |> List.filter (\one -> one.title == title) |> List.head)
        |> Maybe.map Just
        |> Maybe.withDefault (List.head boards)


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        (Datadog.searchDatadogDashboardsFeed (Json.Encode.object []) GotBoards
            :: (chosen model
                    |> Maybe.map
                        (\one ->
                            Datadog.getDatadogDashboardFeed (Json.Encode.object [ ( "dashboard_id", Json.Encode.string one.id ), ( "include_widgets", Json.Encode.bool True ) ]) GotBoard
                                :: (case model.board of
                                        Feed.Ready board ->
                                            [ Datadog.getDatadogMetricFeed
                                                (Json.Encode.object
                                                    [ ( "queries", Json.Encode.list Json.Encode.string (List.map .query board.tiles) ), ( "from", Json.Encode.string "now-2h" ), ( "to", Json.Encode.string "now" ) ]
                                                )
                                                GotSeries
                                            ]

                                        _ ->
                                            []
                                   )
                        )
                    |> Maybe.withDefault []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotBoards value ->
            ( { model | boards = Feed.decode (Json.Decode.field "dashboards" (Json.Decode.list (Json.Decode.map2 Listed (Json.Decode.field "id" Json.Decode.string) (Json.Decode.field "title" Json.Decode.string)))) value }, Cmd.none )

        GotBoard value ->
            ( { model
                | board =
                    Feed.decode
                        (Json.Decode.map4 Board
                            (Json.Decode.field "title" Json.Decode.string)
                            (Json.Decode.oneOf [ Json.Decode.field "description" Json.Decode.string, Json.Decode.succeed "" ])
                            (Json.Decode.oneOf [ Json.Decode.field "url" Json.Decode.string, Json.Decode.succeed "" ])
                            (Json.Decode.field "widgets"
                                (Json.Decode.list
                                    (Json.Decode.field "definition"
                                        (Json.Decode.map2 Tile
                                            (Json.Decode.oneOf [ Json.Decode.field "title" Json.Decode.string, Json.Decode.succeed "" ])
                                            (Json.Decode.field "requests" (Json.Decode.index 0 (Json.Decode.field "queries" (Json.Decode.index 0 (Json.Decode.field "query" Json.Decode.string)))))
                                        )
                                    )
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotSeries value ->
            let
                one =
                    Json.Decode.map3 Series
                        (Json.Decode.field "query" Json.Decode.string)
                        (Json.Decode.oneOf [ Json.Decode.field "unit" Json.Decode.string, Json.Decode.succeed "" ])
                        (Json.Decode.field "points"
                            (Json.Decode.list (Json.Decode.map2 Tuple.pair (Json.Decode.field "time" (Json.Decode.map (String.slice 11 16) Json.Decode.string)) (Json.Decode.field "value" Json.Decode.float)))
                        )
            in
            ( { model | series = Feed.decode (Json.Decode.map2 (::) one (Json.Decode.oneOf [ Json.Decode.field "more" (Json.Decode.list one), Json.Decode.succeed [] ])) value }, Cmd.none )

        Pick title ->
            ( { model | picked = Just title, board = Feed.Waiting, series = Feed.Waiting }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        shown draw feed =
            case feed of
                Feed.Waiting ->
                    Widget.skeleton 4

                Feed.Ready value ->
                    draw value

                Feed.Refused error ->
                    Widget.notification Widget.Error "Datadog refused" (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error "Datadog answered in a format this widget does not read" report

        series =
            Feed.withDefault [] model.series
    in
    Widget.panel "Datadog dashboard"
        [ Widget.dropdown "Dashboard" (List.map .title (Feed.withDefault [] model.boards)) (chosen model |> Maybe.map .title |> Maybe.withDefault "") Pick
        , shown
            (\board ->
                Widget.column
                    [ Widget.line [ Widget.heading board.title, Widget.muted board.about, Widget.externalLink "Open in Datadog" board.url ]
                    , Widget.grid
                        (List.map
                            (\tile ->
                                ( 8
                                , Widget.card tile.title
                                    (series
                                        |> List.filter (\one -> one.query == tile.query)
                                        |> List.head
                                        |> Maybe.map (\one -> Widget.chart Widget.LineChart (tile.title ++ ", " ++ one.unit) (List.map (\( time, value ) -> { group = one.unit, key = time, value = value }) one.points))
                                        |> Maybe.withDefault (Widget.skeleton 3)
                                    )
                                    [ Widget.code tile.query ]
                                )
                            )
                            board.tiles
                        )
                    ]
            )
            model.board
        ]
