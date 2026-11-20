module RouteTests exposing (main)

import Dict exposing (Dict)
import Feed exposing (Feed(..))
import Git
import HttpTools
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Teaide
import Widget


{-| How a test reaches a route: a test file named after the route's file or folder, or one that only mentions its path.
-}
type Reach
    = Named
    | Mentions


{-| A test file that reaches a route.
-}
type alias Reaching =
    { path : String, reach : Reach }


{-| A route with the tests that reach it.
-}
type alias Route =
    { method : String, path : String, file : String, line : Int, tests : List Reaching }


{-| Which routes the table shows.
-}
type Filter
    = Riskiest
    | Untested
    | Every


type Model
    = Model { routes : Feed (List Route), scores : Feed (Dict String Int), filter : Filter }


type Msg
    = GotRoutes Decode.Value
    | GotScores Decode.Value
    | Show String
    | Open String Int
    | Opened (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { routes = Waiting, scores = Waiting, filter = Riskiest }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \_ ->
                Sub.batch
                    [ HttpTools.httpRouteTestsFeed (Encode.object []) GotRoutes
                    , Git.gitHotspotsFeed (Encode.object [ ( "limit", Encode.int 2000 ) ]) GotScores
                    ]
        }


filters : List ( String, Filter )
filters =
    [ ( "Riskiest first", Riskiest ), ( "Untested only", Untested ), ( "Every route", Every ) ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        GotRoutes value ->
            let
                reaching =
                    Decode.map2 Reaching
                        (Decode.field "path" Decode.string)
                        (Decode.field "reach" Decode.string
                            |> Decode.map
                                (\reach ->
                                    if reach == "named" then
                                        Named

                                    else
                                        Mentions
                                )
                        )

                route =
                    Decode.map5 Route
                        (Decode.field "method" Decode.string)
                        (Decode.field "path" Decode.string)
                        (Decode.field "file" Decode.string)
                        (Decode.field "line" Decode.int)
                        (Decode.field "tests" (Decode.list reaching))
            in
            ( Model { model | routes = Feed.decode (Decode.field "routes" (Decode.list route)) value }, Cmd.none )

        GotScores value ->
            let
                score =
                    Decode.map2 Tuple.pair (Decode.field "path" Decode.string) (Decode.field "score" Decode.int)
            in
            ( Model { model | scores = Feed.decode (Decode.field "files" (Decode.map Dict.fromList (Decode.list score))) value }, Cmd.none )

        Show label ->
            ( Model { model | filter = Maybe.withDefault model.filter (Maybe.map Tuple.second (List.head (List.filter (\( name, _ ) -> name == label) filters))) }, Cmd.none )

        Open path line ->
            ( Model model, Live.attempt Opened (Teaide.openFile (Encode.object [ ( "path", Encode.string path ), ( "line", Encode.int line ) ])) )

        Opened _ ->
            ( Model model, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        scores =
            Feed.withDefault Dict.empty model.scores

        churn route =
            Maybe.withDefault 0 (Dict.get route.file scores)

        named route =
            List.filter (\test -> test.reach == Named) route.tests

        risk route =
            ( if List.isEmpty route.tests then
                0

              else if List.isEmpty (named route) then
                1

              else
                2
            , negate (churn route)
            )

        reached route =
            case ( named route, route.tests ) of
                ( [], [] ) ->
                    Widget.tag Widget.Red "no test"

                ( [], mentions ) ->
                    Widget.tag Widget.Gray (String.fromInt (List.length mentions) ++ " mention it")

                ( direct, _ ) ->
                    Widget.tag Widget.Green (String.fromInt (List.length direct) ++ " named")

        table routes =
            Widget.table [ "Method", "Path", "Handler", "Tests", "Churn" ]
                (List.map
                    (\route ->
                        [ Widget.tag Widget.Blue route.method
                        , Widget.code route.path
                        , Widget.link (route.file ++ ":" ++ String.fromInt route.line) (Open route.file route.line)
                        , reached route
                        , Widget.text (String.fromInt (churn route))
                        ]
                    )
                    routes
                )
    in
    Widget.panel "Route tests"
        [ case model.routes of
            Waiting ->
                Widget.skeleton 6

            Refused error ->
                Widget.notification Widget.Error "The routes were not read" (Encode.encode 0 error)

            Garbled report ->
                Widget.notification Widget.Error "The answer did not read" report

            Ready [] ->
                Widget.emptyState Widget.NoData "No Dream routes" "No Dream.router in the project's .ml files." []

            Ready routes ->
                let
                    untested =
                        List.filter (\route -> List.isEmpty route.tests) routes

                    shown =
                        case model.filter of
                            Riskiest ->
                                List.sortBy risk routes

                            Untested ->
                                List.sortBy (negate << churn) untested

                            Every ->
                                routes
                in
                Widget.column
                    [ Widget.muted "Each route with the tests that reach it (named after its file or folder, or mentioning its path) and how often its handler's file changed: untested and busy first."
                    , Widget.line
                        [ Widget.stat "Routes" (String.fromInt (List.length routes))
                        , Widget.tonedStat Widget.Danger "No test" (String.fromInt (List.length untested))
                        , Widget.stat "Only mentioned" (String.fromInt (List.length (List.filter (\route -> not (List.isEmpty route.tests) && List.isEmpty (named route)) routes)))
                        ]
                    , Widget.dropdown "Show" (List.map Tuple.first filters) (Maybe.withDefault "Riskiest first" (Maybe.map Tuple.first (List.head (List.filter (\( _, filter ) -> filter == model.filter) filters)))) Show
                    , case shown of
                        [] ->
                            Widget.emptyState Widget.NoData "Every route has a test" "Each route is reached by at least one test." []

                        _ ->
                            table shown
                    ]
        ]
