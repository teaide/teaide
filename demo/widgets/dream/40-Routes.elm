module Routes exposing (main)

import Feed exposing (Feed(..))
import HttpTools
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Teaide
import Widget


{-| A route a Dream router declares, with where its handler is.
-}
type alias Route =
    { method : String, path : String, file : String, line : Int, column : Int, handler : String }


type Model
    = Model { routes : Feed (List Route), query : String, unopened : Maybe String }


type Msg
    = GotRoutes Decode.Value
    | Search String
    | Open Route
    | Opened (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { routes = Waiting, query = "", unopened = Nothing }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> HttpTools.httpRoutesFeed (Encode.object []) GotRoutes
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        GotRoutes value ->
            let
                route =
                    Decode.map6 Route
                        (Decode.field "method" Decode.string)
                        (Decode.field "path" Decode.string)
                        (Decode.field "file" Decode.string)
                        (Decode.field "line" Decode.int)
                        (Decode.field "column" Decode.int)
                        (Decode.field "handler" Decode.string)
            in
            ( Model { model | routes = Feed.decode (Decode.field "routes" (Decode.list route)) value }, Cmd.none )

        Search query ->
            ( Model { model | query = query }, Cmd.none )

        Open route ->
            ( Model model
            , Live.attempt Opened
                (Teaide.openFile (Encode.object [ ( "path", Encode.string route.file ), ( "line", Encode.int route.line ), ( "column", Encode.int route.column ) ]))
            )

        Opened (Ok _) ->
            ( Model { model | unopened = Nothing }, Cmd.none )

        Opened (Err why) ->
            ( Model { model | unopened = Just why }, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        color method =
            case method of
                "GET" ->
                    Widget.Blue

                "POST" ->
                    Widget.Green

                "PUT" ->
                    Widget.Teal

                "PATCH" ->
                    Widget.Cyan

                "DELETE" ->
                    Widget.Red

                _ ->
                    Widget.Gray

        matching route =
            String.contains (String.toLower model.query) (String.toLower (route.method ++ " " ++ route.path ++ " " ++ route.file))

        files routes =
            List.foldr (\route found -> if List.member route.file found then found else route.file :: found) [] routes

        grouped routes =
            Widget.accordionWith
                (List.map
                    (\file ->
                        let
                            inside =
                                List.filter (\route -> route.file == file) routes
                        in
                        { label = file
                        , aside = [ Widget.tag Widget.Gray (String.fromInt (List.length inside)) ]
                        , body =
                            Widget.table [ "Method", "Path", "Handler" ]
                                (List.map
                                    (\route ->
                                        [ Widget.tag (color route.method) route.method
                                        , Widget.link route.path (Open route)
                                        , Widget.code route.handler
                                        ]
                                    )
                                    inside
                                )
                        }
                    )
                    (files routes)
                )
    in
    Widget.panel "Routes"
        [ Widget.search "Filter by method, path or file" Search
        , case model.routes of
            Waiting ->
                Widget.skeleton 6

            Refused error ->
                Widget.notification Widget.Error "The routes were not found" (Encode.encode 0 error)

            Garbled report ->
                Widget.notification Widget.Error "The routes did not read" report

            Ready [] ->
                Widget.emptyState Widget.NoData "No routes" "No Dream.get, post or other route inside a Dream.router in the project." []

            Ready routes ->
                case List.filter matching routes of
                    [] ->
                        Widget.emptyState Widget.NotFound "No route matches" "Clear the filter to see every route." []

                    shown ->
                        Widget.column
                            [ Widget.muted (String.fromInt (List.length shown) ++ " routes in " ++ String.fromInt (List.length (files shown)) ++ " files")
                            , grouped shown
                            ]
        , Maybe.withDefault Widget.none (Maybe.map (Widget.notification Widget.Error "The handler did not open") model.unopened)
        ]
