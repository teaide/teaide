module Toolchain exposing (main)

import Bus
import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Lsp
import Ocaml
import Widget


{-| Where the project's toolchain comes from.
-}
type Source
    = Configured String
    | Local String
    | Inherited


{-| A tool of the toolchain: found with its version, or missing.
-}
type Tool
    = Found { name : String, version : String, path : String }
    | Missing String


{-| The project's toolchain and its tools.
-}
type alias Chain =
    { source : Source, prefix : Maybe String, tools : List Tool }


{-| Round trips of one LSP method.
-}
type alias Latency =
    { method : String, count : Int, median : Int, p95 : Int, last : Int }


{-| Where a language server is in its life.
-}
type Phase
    = Running String (List Latency)
    | Idle
    | Absent
    | Down


{-| A language server the lsp integration knows.
-}
type alias Server =
    { language : String, command : String, phase : Phase }


type Model
    = Model { chain : Feed Chain, servers : Feed (List Server) }


type Msg
    = GotChain (Result String Decode.Value)
    | GotServers Decode.Value
    | Refresh


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { chain = Waiting, servers = Waiting }, Live.attempt GotChain (Ocaml.ocamlToolchain (Encode.object [])) )
        , update = update
        , view = view
        , subscriptions = \_ -> Lsp.lspStatusFeed (Encode.object []) GotServers
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        GotChain (Ok value) ->
            let
                source =
                    Decode.field "kind" Decode.string
                        |> Decode.andThen
                            (\kind ->
                                case kind of
                                    "configured" ->
                                        Decode.map Configured (Decode.field "switch" Decode.string)

                                    "local" ->
                                        Decode.map Local (Decode.field "switch" Decode.string)

                                    _ ->
                                        Decode.succeed Inherited
                            )

                tool =
                    Decode.field "state" Decode.string
                        |> Decode.andThen
                            (\state ->
                                if state == "found" then
                                    Decode.map3 (\name version path -> Found { name = name, version = version, path = path })
                                        (Decode.field "name" Decode.string)
                                        (Decode.field "version" Decode.string)
                                        (Decode.field "path" Decode.string)

                                else
                                    Decode.map Missing (Decode.field "name" Decode.string)
                            )

                chain =
                    Decode.map3 Chain
                        (Decode.field "source" source)
                        (Decode.field "prefix" (Decode.nullable Decode.string))
                        (Decode.field "tools" (Decode.list tool))
            in
            ( Model { model | chain = Feed.decode chain value }, Cmd.none )

        GotChain (Err why) ->
            ( Model { model | chain = Refused (Encode.string why) }, Cmd.none )

        GotServers value ->
            let
                latency =
                    Decode.map5 Latency
                        (Decode.field "method" Decode.string)
                        (Decode.field "count" Decode.int)
                        (Decode.field "medianMs" Decode.int)
                        (Decode.field "p95Ms" Decode.int)
                        (Decode.field "lastMs" Decode.int)

                phase =
                    Decode.field "state" Decode.string
                        |> Decode.andThen
                            (\state ->
                                case state of
                                    "running" ->
                                        Decode.map2 Running
                                            (Decode.map (Maybe.withDefault "") (Decode.maybe (Decode.field "server" Decode.string)))
                                            (Decode.map (Maybe.withDefault []) (Decode.maybe (Decode.field "latency" (Decode.list latency))))

                                    "idle" ->
                                        Decode.succeed Idle

                                    "missing" ->
                                        Decode.succeed Absent

                                    _ ->
                                        Decode.succeed Down
                            )

                server =
                    Decode.map3 Server (Decode.field "language" Decode.string) (Decode.field "command" Decode.string) phase
            in
            ( Model { model | servers = Feed.decode (Decode.field "servers" (Decode.list server)) value }, Cmd.none )

        Refresh ->
            ( Model { model | chain = Waiting }, Live.attempt GotChain (Ocaml.ocamlToolchain (Encode.object [])) )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        failed title feed =
            case feed of
                Refused error ->
                    Widget.notification Widget.Error title (Decode.decodeValue Decode.string error |> Result.withDefault (Encode.encode 0 error))

                Garbled report ->
                    Widget.notification Widget.Error title report

                Waiting ->
                    Widget.skeleton 4

                Ready _ ->
                    Widget.none

        ocaml =
            Feed.withDefault [] model.servers |> List.filter (\server -> server.language == "ocaml") |> List.head

        chain =
            case model.chain of
                Ready found ->
                    Widget.column
                        [ Widget.keyValue
                            [ ( "Comes from"
                              , case found.source of
                                    Configured switch ->
                                        "opam switch " ++ switch ++ " (.teaide/toolchain.json)"

                                    Local folder ->
                                        "the project's own switch in " ++ folder ++ "/_opam"

                                    Inherited ->
                                        "the environment TeaIDE started in"
                              )
                            , ( "Folder", Maybe.withDefault "none" found.prefix )
                            ]
                        , Widget.table [ "Tool", "Version", "Path" ]
                            (List.map
                                (\tool ->
                                    case tool of
                                        Found present ->
                                            [ Widget.label present.name, Widget.text present.version, Widget.code present.path ]

                                        Missing name ->
                                            [ Widget.label name, Widget.status Bus.Failed "missing", Widget.muted "not on the toolchain's PATH" ]
                                )
                                found.tools
                            )
                        ]

                other ->
                    failed "The toolchain was not found" other

        servers =
            case model.servers of
                Ready found ->
                    Widget.table [ "Language", "State", "Command" ]
                        (List.map
                            (\server ->
                                [ Widget.label server.language
                                , case server.phase of
                                    Running version _ ->
                                        Widget.status Bus.Running version

                                    Idle ->
                                        Widget.status Bus.Queued "starts with the first file"

                                    Absent ->
                                        Widget.status Bus.Failed "not installed"

                                    Down ->
                                        Widget.status Bus.Stopped "the process ended"
                                , Widget.code server.command
                                ]
                            )
                            found
                        )

                other ->
                    failed "The language servers were not listed" other

        latency =
            case Maybe.map .phase ocaml of
                Just (Running _ ((_ :: _) as found)) ->
                    Widget.table [ "Method", "Calls", "Median", "p95", "Last" ]
                        (List.map
                            (\row ->
                                [ Widget.code row.method
                                , Widget.text (String.fromInt row.count)
                                , Widget.text (String.fromInt row.median ++ " ms")
                                , Widget.text (String.fromInt row.p95 ++ " ms")
                                , Widget.text (String.fromInt row.last ++ " ms")
                                ]
                            )
                            found
                        )

                _ ->
                    Widget.muted "ocamllsp has not answered yet: open an OCaml file in Code."

        version =
            case Maybe.map .phase ocaml of
                Just (Running named _) ->
                    named

                Just Idle ->
                    "idle"

                Just Absent ->
                    "missing"

                Just Down ->
                    "stopped"

                Nothing ->
                    "unknown"
    in
    Widget.panel "Toolchain"
        [ Widget.line
            [ Widget.stat "OCaml LSP" version
            , Widget.stat "Switch"
                (case Feed.map .source model.chain of
                    Ready (Configured switch) ->
                        switch

                    Ready (Local _) ->
                        "_opam"

                    Ready Inherited ->
                        "inherited"

                    _ ->
                        "…"
                )
            ]
        , chain
        , Widget.label "Language servers"
        , servers
        , Widget.label "OCaml LSP round trips"
        , latency
        , Widget.tonedButton Widget.Normal "Look again" Refresh
        ]
