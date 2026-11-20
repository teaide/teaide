module LspLatency exposing (main)

import Dict exposing (Dict)
import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Lsp
import Widget


{-| ocamllsp's round trips of one method so far, as lsp_status counts them.
-}
type alias Latency =
    { method : String, count : Int, median : Int, p95 : Int, last : Int }


{-| A round trip seen since the widget started: when (the status reading it came with) and how long it took.
-}
type alias Sample =
    { reading : Int, ms : Int }


type Model
    = Model { latest : Feed (List Latency), readings : Int, samples : Dict String (List Sample) }


type Msg
    = GotStatus Decode.Value


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { latest = Waiting, readings = 0, samples = Dict.empty }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Lsp.lspStatusFeed (Encode.object []) GotStatus
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update (GotStatus value) (Model model) =
    let
        latency =
            Decode.map5 Latency
                (Decode.field "method" Decode.string)
                (Decode.field "count" Decode.int)
                (Decode.field "medianMs" Decode.int)
                (Decode.field "p95Ms" Decode.int)
                (Decode.field "lastMs" Decode.int)

        ocaml =
            Decode.field "servers"
                (Decode.list (Decode.map2 Tuple.pair (Decode.field "language" Decode.string) (Decode.map (Maybe.withDefault []) (Decode.maybe (Decode.field "latency" (Decode.list latency))))))
                |> Decode.map (List.filter (\( language, _ ) -> language == "ocaml") >> List.concatMap Tuple.second)

        latest =
            Feed.decode ocaml value

        previous =
            Dict.fromList (List.map (\found -> ( found.method, found.count )) (Feed.withDefault [] model.latest))

        reading =
            model.readings + 1

        samples =
            List.foldl
                (\found kept ->
                    if Maybe.withDefault 0 (Dict.get found.method previous) < found.count then
                        Dict.update found.method (\seen -> Just (List.take 40 ({ reading = reading, ms = found.last } :: Maybe.withDefault [] seen))) kept

                    else
                        kept
                )
                model.samples
                (Feed.withDefault [] latest)
    in
    ( Model { latest = latest, readings = reading, samples = samples }, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    Widget.panel "LSP latency"
        [ case model.latest of
            Waiting ->
                Widget.skeleton 5

            Refused error ->
                Widget.notification Widget.Error "lsp_status did not answer" (Encode.encode 0 error)

            Garbled report ->
                Widget.notification Widget.Error "The status did not read" report

            Ready [] ->
                Widget.emptyState Widget.NoData "No round trips yet" "Open an OCaml file in Code: hover, completion and go to definition show up here as they happen." []

            Ready latencies ->
                let
                    busiest =
                        List.take 5 (List.reverse (List.sortBy .count latencies))
                in
                Widget.column
                    [ Widget.muted "ocamllsp's round trips as they happen (page → core → lsp server → ocamllsp and back), for the five busiest methods."
                    , if Dict.isEmpty model.samples then
                        Widget.muted "The line starts with the next request."

                      else
                        Widget.chart Widget.LineChart
                            "Round trip (ms)"
                            (List.concatMap
                                (\found ->
                                    List.reverse (Maybe.withDefault [] (Dict.get found.method model.samples))
                                        |> List.map (\sample -> { group = found.method, key = String.fromInt sample.reading, value = toFloat sample.ms })
                                )
                                busiest
                            )
                    , Widget.table [ "Method", "Calls", "Median", "p95", "Last" ]
                        (List.map
                            (\found ->
                                [ Widget.code found.method
                                , Widget.text (String.fromInt found.count)
                                , Widget.text (String.fromInt found.median ++ " ms")
                                , Widget.toned
                                    (if found.p95 > 500 then
                                        Widget.Attention

                                     else
                                        Widget.Normal
                                    )
                                    (String.fromInt found.p95 ++ " ms")
                                , Widget.text (String.fromInt found.last ++ " ms")
                                ]
                            )
                            (List.reverse (List.sortBy .count latencies))
                        )
                    ]
        ]
