module Playground exposing (main)

import Bus
import Feed exposing (Feed(..))
import HttpTools
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Terminal
import Widget


{-| An example app the playground can start: its folder and the executable dune builds there.
-}
type alias App =
    { dir : String, executable : String }


{-| A route of the chosen app.
-}
type alias Route =
    { method : String, path : String }


{-| How the app's process stands in the terminal integration.
-}
type Life
    = NotStarted
    | Running (Maybe String)
    | Ended String


{-| An answer of the app.
-}
type alias Answer =
    { status : Int, reason : String, headers : List ( String, String ), body : String, bytes : Int, ms : Int }


{-| The request the person sent last and how it went.
-}
type Exchange
    = Unsent
    | Sending
    | Answered Answer
    | Unanswered String


{-| What the person asked the terminal to do and how it went.
-}
type Control
    = Steady
    | Starting
    | Stopping
    | Refused String


type alias Request =
    { method : String, url : String, header : String, body : String }


type Model
    = Model
        { routes : Feed (List ( App, Route ))
        , app : App
        , life : Life
        , request : Request
        , exchange : Exchange
        , control : Control
        }


type Msg
    = GotRoutes Decode.Value
    | GotProcesses Decode.Value
    | Choose String
    | Start
    | Stop
    | Controlled (Result String Decode.Value)
    | Method String
    | Url String
    | Header String
    | Body String
    | Pick Route
    | Send
    | Got (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( Model
                { routes = Waiting
                , app = { dir = "example/3-router", executable = "router.exe" }
                , life = NotStarted
                , request = { method = "GET", url = "http://localhost:8080/", header = "", body = "" }
                , exchange = Unsent
                , control = Steady
                }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions =
            \_ ->
                Sub.batch
                    [ HttpTools.httpRoutesFeed (Encode.object [ ( "path", Encode.string "example" ) ]) GotRoutes
                    , Terminal.listProcessesFeed (Encode.object []) GotProcesses
                    ]
        }


processName : App -> String
processName app =
    "dream: " ++ app.dir


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    let
        request =
            model.request
    in
    case msg of
        GotRoutes value ->
            let
                app file =
                    let
                        parts =
                            String.split "/" file

                        name =
                            Maybe.withDefault file (List.head (List.reverse parts))

                        stem =
                            if String.endsWith ".eml.ml" name then
                                String.dropRight 7 name

                            else
                                String.dropRight 3 name
                    in
                    { dir = String.join "/" (List.take (List.length parts - 1) parts), executable = stem ++ ".exe" }

                route =
                    Decode.map3 (\method path file -> ( app file, { method = method, path = path } ))
                        (Decode.field "method" Decode.string)
                        (Decode.field "path" Decode.string)
                        (Decode.field "file" Decode.string)
            in
            ( Model { model | routes = Feed.decode (Decode.field "routes" (Decode.list route)) value }, Cmd.none )

        GotProcesses value ->
            let
                process =
                    Decode.map3
                        (\name state url ->
                            if name == processName model.app then
                                Just
                                    (if state == "running" then
                                        Running url

                                     else
                                        Ended state
                                    )

                            else
                                Nothing
                        )
                        (Decode.field "name" Decode.string)
                        (Decode.field "state" Decode.string)
                        (Decode.maybe (Decode.field "url" Decode.string))

                life =
                    Decode.decodeValue (Decode.field "processes" (Decode.list process)) value
                        |> Result.map (\found -> Maybe.withDefault NotStarted (List.head (List.filterMap identity found)))
                        |> Result.withDefault model.life
            in
            ( Model { model | life = life }, Cmd.none )

        Choose dir ->
            let
                chosen =
                    Feed.withDefault [] model.routes
                        |> List.map Tuple.first
                        |> List.filter (\app -> app.dir == dir)
                        |> List.head
            in
            ( Model { model | app = Maybe.withDefault model.app chosen, life = NotStarted }, Cmd.none )

        Start ->
            ( Model { model | control = Starting }
            , Live.attempt Controlled
                (Terminal.startProcess
                    (Encode.object
                        [ ( "name", Encode.string (processName model.app) )
                        , ( "command"
                          , Encode.string
                                ("dune build --root . --display=quiet ./"
                                    ++ model.app.dir
                                    ++ "/"
                                    ++ model.app.executable
                                    ++ "; exec ./_build/default/"
                                    ++ model.app.dir
                                    ++ "/"
                                    ++ model.app.executable
                                )
                          )
                        , ( "port", Encode.int 8080 )
                        ]
                    )
                )
            )

        Stop ->
            ( Model { model | control = Stopping }, Live.attempt Controlled (Terminal.stopProcess (Encode.object [ ( "name", Encode.string (processName model.app) ) ])) )

        Controlled (Ok _) ->
            ( Model { model | control = Steady }, Cmd.none )

        Controlled (Err why) ->
            ( Model { model | control = Refused why }, Cmd.none )

        Method method ->
            ( Model { model | request = { request | method = method } }, Cmd.none )

        Url url ->
            ( Model { model | request = { request | url = url } }, Cmd.none )

        Header header ->
            ( Model { model | request = { request | header = header } }, Cmd.none )

        Body body ->
            ( Model { model | request = { request | body = body } }, Cmd.none )

        Pick route ->
            ( Model { model | request = { request | method = route.method, url = "http://localhost:8080" ++ String.replace ":" "" route.path } }, Cmd.none )

        Send ->
            ( Model { model | exchange = Sending }
            , Live.attempt Got
                (HttpTools.httpRequest
                    (Encode.object
                        ([ ( "url", Encode.string request.url ), ( "method", Encode.string request.method ) ]
                            ++ (if String.isEmpty (String.trim request.header) then
                                    []

                                else
                                    [ ( "headers", Encode.string request.header ) ]
                               )
                            ++ (if String.isEmpty request.body then
                                    []

                                else
                                    [ ( "body", Encode.string request.body ) ]
                               )
                        )
                    )
                )
            )

        Got (Ok value) ->
            let
                answer =
                    Decode.map6 Answer
                        (Decode.field "status" Decode.int)
                        (Decode.field "reason" Decode.string)
                        (Decode.field "headers" (Decode.list (Decode.map2 Tuple.pair (Decode.field "name" Decode.string) (Decode.field "value" Decode.string))))
                        (Decode.field "body" Decode.string)
                        (Decode.field "bytes" Decode.int)
                        (Decode.field "ms" Decode.int)
            in
            ( Model
                { model
                    | exchange =
                        case Decode.decodeValue answer value of
                            Ok found ->
                                Answered found

                            Err error ->
                                Unanswered (Decode.errorToString error)
                }
            , Cmd.none
            )

        Got (Err why) ->
            ( Model { model | exchange = Unanswered why }, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        apps =
            Feed.withDefault [] model.routes
                |> List.map Tuple.first
                |> List.foldr (\app found -> if List.member app found then found else app :: found) []

        routes =
            Feed.withDefault [] model.routes
                |> List.filter (\( app, _ ) -> app == model.app)
                |> List.map Tuple.second

        life =
            case model.life of
                NotStarted ->
                    Widget.status Bus.Queued "not started"

                Running url ->
                    Widget.status Bus.Running (Maybe.withDefault "starting" (Maybe.map (\at -> "at " ++ at) url))

                Ended state ->
                    Widget.status Bus.Failed ("the process " ++ state)

        control =
            case ( model.life, model.control ) of
                ( _, Starting ) ->
                    Widget.loading Widget.Active "Starting"

                ( _, Stopping ) ->
                    Widget.loading Widget.Active "Stopping"

                ( Running _, _ ) ->
                    Widget.tonedButton Widget.Danger "Stop" Stop

                ( _, _ ) ->
                    Widget.button "Start" Start

        response =
            case model.exchange of
                Unsent ->
                    Widget.emptyState Widget.NoData "No request yet" "Start the app, pick a route or type a URL, then Send." []

                Sending ->
                    Widget.loading Widget.Active ("Sending " ++ model.request.method ++ " " ++ model.request.url)

                Unanswered why ->
                    Widget.notification Widget.Error "No answer" why

                Answered answer ->
                    Widget.column
                        [ Widget.line
                            [ Widget.tag
                                (if answer.status < 300 then
                                    Widget.Green

                                 else if answer.status < 400 then
                                    Widget.Blue

                                 else if answer.status < 500 then
                                    Widget.Magenta

                                 else
                                    Widget.Red
                                )
                                (String.fromInt answer.status ++ " " ++ answer.reason)
                            , Widget.stat "Time" (String.fromInt answer.ms ++ " ms")
                            , Widget.stat "Size" (String.fromInt answer.bytes ++ " B")
                            ]
                        , Widget.details "Headers" (Widget.keyValue answer.headers)
                        , Widget.editor "response" "" answer.body
                        ]
    in
    Widget.screen "Playground"
        (Widget.page
            { title = "HTTP playground"
            , subtitle = "Run one of the project's example apps through the terminal integration and send it requests."
            , actions = [ control ]
            , body =
                Widget.grid
                    [ ( 6
                      , Widget.column
                            [ Widget.panel "App"
                                [ case apps of
                                    [] ->
                                        Widget.code model.app.dir

                                    _ ->
                                        Widget.dropdown "Example" (List.map .dir apps) model.app.dir Choose
                                , life
                                , case model.control of
                                    Refused why ->
                                        Widget.notification Widget.Error "The terminal refused" why

                                    _ ->
                                        Widget.none
                                ]
                            , Widget.panel "Routes"
                                [ case routes of
                                    [] ->
                                        Widget.muted "No routes found in this example."

                                    _ ->
                                        Widget.table [ "Method", "Path" ] (List.map (\route -> [ Widget.tag Widget.Blue route.method, Widget.link route.path (Pick route) ]) routes)
                                ]
                            ]
                      )
                    , ( 10
                      , Widget.column
                            [ Widget.panel "Request"
                                [ Widget.code (model.request.method ++ " " ++ model.request.url)
                                , Widget.form
                                    [ Widget.dropdown "Method" [ "GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS" ] model.request.method Method
                                    , Widget.textInput "URL" model.request.url Url
                                    , Widget.textInput "Header" "Name: value" Header
                                    , Widget.textInput "Body" "Request body" Body
                                    ]
                                    "Send"
                                    Send
                                ]
                            , Widget.panel "Response" [ response ]
                            ]
                      )
                    ]
            }
        )
