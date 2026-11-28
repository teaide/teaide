module IdeProblems exposing (main)

import Dict exposing (Dict)
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Lsp
import Teaide
import Widget
import Workspace


type alias Problem =
    { line : Int, column : Int, severity : String, message : String }


{-| What the language server said about one file: nothing yet, its problems, or why it could not tell.
-}
type Report
    = Waiting
    | Found (List Problem)
    | Unchecked String


type alias Model =
    { sources : List String, reports : Dict String Report, unopened : Maybe ( String, String ) }


type Msg
    = GotTree Decode.Value
    | GotProblems String Decode.Value
    | Open String Problem
    | Opened String (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { sources = [], reports = Dict.empty, unopened = Nothing }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        (Workspace.directoryTreeFeed (Encode.object []) GotTree
            :: List.map (\path -> Lsp.lspDiagnosticsFeed (Encode.object [ ( "path", Encode.string path ) ]) (GotProblems path)) model.sources
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotTree value ->
            let
                source path =
                    List.any (\suffix -> String.endsWith suffix path) [ ".ts", ".tsx", ".ml", ".mli", ".py" ]
                        && not (String.endsWith ".d.ts" path)

                paths =
                    Decode.field "entries"
                        (Decode.list (Decode.map2 Tuple.pair (Decode.field "path" Decode.string) (Decode.field "kind" Decode.string)))
                        |> Decode.map (List.filterMap (\( path, kind ) -> if kind == "file" && source path then Just path else Nothing))
            in
            case Decode.decodeValue paths value of
                Ok found ->
                    ( { model | sources = List.take 6 found }, Cmd.none )

                Err _ ->
                    ( model, Cmd.none )

        GotProblems path value ->
            let
                problems =
                    Decode.field "diagnostics"
                        (Decode.list
                            (Decode.map4 Problem
                                (Decode.field "line" Decode.int)
                                (Decode.field "column" Decode.int)
                                (Decode.field "severity" Decode.string)
                                (Decode.field "message" Decode.string)
                            )
                        )

                report =
                    case Decode.decodeValue (Decode.oneOf [ Decode.map Found problems, Decode.map (\error -> Unchecked (Encode.encode 0 error)) (Decode.field "error" Decode.value) ]) value of
                        Ok decoded ->
                            decoded

                        Err error ->
                            Unchecked (Decode.errorToString error)
            in
            ( { model | reports = Dict.insert path report model.reports }, Cmd.none )

        Open path problem ->
            ( model
            , Live.attempt (Opened path)
                (Teaide.openFile (Encode.object [ ( "path", Encode.string path ), ( "line", Encode.int problem.line ), ( "column", Encode.int problem.column ) ]))
            )

        Opened _ (Ok _) ->
            ( { model | unopened = Nothing }, Cmd.none )

        Opened path (Err why) ->
            ( { model | unopened = Just ( path, why ) }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        rows =
            List.concatMap
                (\path ->
                    case Dict.get path model.reports of
                        Just (Found problems) ->
                            List.map
                                (\problem ->
                                    [ Widget.link (path ++ ":" ++ String.fromInt problem.line) (Open path problem)
                                    , case problem.severity of
                                        "error" ->
                                            Widget.tag Widget.Red "error"

                                        "warning" ->
                                            Widget.tag Widget.Magenta "warning"

                                        other ->
                                            Widget.tag Widget.Gray other
                                    , Widget.text problem.message
                                    ]
                                )
                                problems

                        Just (Unchecked why) ->
                            [ [ Widget.text path, Widget.tag Widget.Gray "unchecked", Widget.muted why ] ]

                        Just Waiting ->
                            []

                        Nothing ->
                            []
                )
                model.sources

        checked =
            List.length (List.filter (\path -> Dict.member path model.reports) model.sources)

        body =
            if List.isEmpty model.sources then
                Widget.muted "No source files to check"

            else if checked < List.length model.sources && List.isEmpty rows then
                Widget.loading Widget.Active ("Checking " ++ String.fromInt (List.length model.sources) ++ " files")

            else if List.isEmpty rows then
                Widget.notification Widget.Success "No problems" (String.fromInt checked ++ " files checked")

            else
                Widget.table [ "Where", "Severity", "Problem" ] rows
    in
    Widget.panel "Problems"
        [ body
        , Maybe.withDefault Widget.none (Maybe.map (\( path, why ) -> Widget.notification Widget.Error ("Could not open " ++ path) why) model.unopened)
        ]
