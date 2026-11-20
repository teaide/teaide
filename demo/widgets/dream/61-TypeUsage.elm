module TypeUsage exposing (main)

import Dict
import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Lsp
import Ocaml
import Teaide
import Widget
import Workspace


{-| A definition the workspace search found.
-}
type alias Symbol =
    { name : String, kind : String, path : String, line : Int }


{-| A place that uses the studied definition.
-}
type alias Use =
    { path : String, line : Int, column : Int, text : String }


{-| Whether dune has written the project's index, which ocamllsp needs to find uses across files.
-}
type Index
    = Indexing
    | Indexed
    | Unindexed String


{-| The definition under study and the places that use it.
-}
type Study
    = Idle
    | Studying { symbol : Symbol, uses : Feed (List Use) }


type Model
    = Model { index : Index, query : String, symbols : Feed (List Symbol), study : Study }


type Msg
    = GotIndex (Result String Decode.Value)
    | Reindex
    | Typed String
    | GotSymbols (Result String Decode.Value)
    | Pick Symbol
    | GotLine Symbol (Result String Decode.Value)
    | GotUses (Result String Decode.Value)
    | Open String Int
    | Opened (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { index = Indexing, query = "html", symbols = Waiting, study = Idle }, Cmd.batch [ index, search "html" ] )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


index : Cmd Msg
index =
    Live.attempt GotIndex (Ocaml.ocamlBuild (Encode.object [ ( "targets", Encode.string "@ocaml-index" ) ]))


search : String -> Cmd Msg
search query =
    Live.attempt GotSymbols (Lsp.lspWorkspaceSymbols (Encode.object [ ( "query", Encode.string query ) ]))


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    let
        remote decoder result =
            case result of
                Ok value ->
                    Feed.decode decoder value

                Err why ->
                    Refused (Encode.string why)
    in
    case msg of
        GotIndex (Ok value) ->
            ( Model
                { model
                    | index =
                        case Decode.decodeValue (Decode.field "state" Decode.string) value of
                            Ok "passed" ->
                                Indexed

                            _ ->
                                Unindexed (Result.withDefault "" (Decode.decodeValue (Decode.field "output" Decode.string) value))
                }
            , Cmd.none
            )

        GotIndex (Err why) ->
            ( Model { model | index = Unindexed why }, Cmd.none )

        Reindex ->
            ( Model { model | index = Indexing }, index )

        Typed query ->
            if String.length (String.trim query) < 2 then
                ( Model { model | query = query }, Cmd.none )

            else
                ( Model { model | query = query, symbols = Waiting }, search (String.trim query) )

        GotSymbols result ->
            let
                symbol =
                    Decode.map4 Symbol
                        (Decode.field "name" Decode.string)
                        (Decode.field "kind" Decode.string)
                        (Decode.field "path" Decode.string)
                        (Decode.field "line" Decode.int)
            in
            case ( remote (Decode.field "symbols" (Decode.list symbol)) result, model.study ) of
                ( Ready symbols, Idle ) ->
                    List.filter (\found -> found.name == String.trim model.query && not (String.startsWith "docs/" found.path)) symbols
                        |> List.head
                        |> Maybe.map (\found -> update (Pick found) (Model { model | symbols = Ready symbols }))
                        |> Maybe.withDefault ( Model { model | symbols = Ready symbols }, Cmd.none )

                ( symbols, _ ) ->
                    ( Model { model | symbols = symbols }, Cmd.none )

        Pick symbol ->
            ( Model { model | study = Studying { symbol = symbol, uses = Waiting } }
            , Live.attempt (GotLine symbol) (Workspace.readFile (Encode.object [ ( "path", Encode.string symbol.path ) ]))
            )

        GotLine symbol (Ok value) ->
            let
                line =
                    Decode.decodeValue (Decode.field "text" Decode.string) value
                        |> Result.toMaybe
                        |> Maybe.andThen (\text -> List.head (List.drop (symbol.line - 1) (String.lines text)))
                        |> Maybe.withDefault ""

                column =
                    Maybe.withDefault 0 (List.head (String.indexes symbol.name line))
            in
            ( Model model
            , Live.attempt GotUses
                (Lsp.lspReferences (Encode.object [ ( "path", Encode.string symbol.path ), ( "line", Encode.int symbol.line ), ( "column", Encode.int (column + 1) ) ]))
            )

        GotLine _ (Err why) ->
            ( Model { model | study = studied model.study (Refused (Encode.string why)) }, Cmd.none )

        GotUses result ->
            let
                use =
                    Decode.map4 Use
                        (Decode.field "path" Decode.string)
                        (Decode.field "line" Decode.int)
                        (Decode.field "column" Decode.int)
                        (Decode.map (Maybe.withDefault "") (Decode.maybe (Decode.field "text" Decode.string)))
            in
            ( Model { model | study = studied model.study (remote (Decode.field "locations" (Decode.list use)) result) }, Cmd.none )

        Open path line ->
            ( Model model, Live.attempt Opened (Teaide.openFile (Encode.object [ ( "path", Encode.string path ), ( "line", Encode.int line ) ])) )

        Opened _ ->
            ( Model model, Cmd.none )


studied : Study -> Feed (List Use) -> Study
studied study uses =
    case study of
        Studying found ->
            Studying { found | uses = uses }

        Idle ->
            Idle


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        moduleOf path =
            String.split "/" path
                |> List.reverse
                |> List.head
                |> Maybe.map (\file -> String.split "." file |> List.head |> Maybe.withDefault file)
                |> Maybe.map (\name -> String.toUpper (String.left 1 name) ++ String.dropLeft 1 name)
                |> Maybe.withDefault path

        grouped uses =
            List.foldl (\use found -> Dict.update use.path (\seen -> Just (use :: Maybe.withDefault [] seen)) found) Dict.empty uses
                |> Dict.toList
                |> List.sortBy (\( _, places ) -> negate (List.length places))

        usage =
            case model.study of
                Idle ->
                    Widget.emptyState Widget.NoData "Pick a definition" "Every module that uses it appears here, busiest first." []

                Studying study ->
                    Widget.column
                        [ Widget.line [ Widget.label study.symbol.name, Widget.tag Widget.CoolGray study.symbol.kind, Widget.link (study.symbol.path ++ ":" ++ String.fromInt study.symbol.line) (Open study.symbol.path study.symbol.line) ]
                        , case study.uses of
                            Waiting ->
                                Widget.skeleton 5

                            Refused error ->
                                Widget.notification Widget.Error "ocamllsp did not answer" (Encode.encode 0 error)

                            Garbled report ->
                                Widget.notification Widget.Error "The uses did not read" report

                            Ready uses ->
                                let
                                    modules =
                                        grouped uses
                                in
                                Widget.column
                                    [ Widget.line [ Widget.stat "Uses" (String.fromInt (List.length uses)), Widget.stat "Modules" (String.fromInt (List.length modules)) ]
                                    , Widget.chart Widget.BarChart "Uses per module" (List.map (\( path, places ) -> { group = moduleOf path, key = path, value = toFloat (List.length places) }) (List.take 10 modules))
                                    , Widget.table [ "Module", "File", "Uses", "First use" ]
                                        (List.map
                                            (\( path, places ) ->
                                                let
                                                    first =
                                                        List.head (List.sortBy .line places)
                                                in
                                                [ Widget.text (moduleOf path)
                                                , Widget.link path (Open path (Maybe.withDefault 1 (Maybe.map .line first)))
                                                , Widget.text (String.fromInt (List.length places))
                                                , Widget.muted (Maybe.withDefault "" (Maybe.map (\use -> String.trim use.text) first))
                                                ]
                                            )
                                            modules
                                        )
                                    ]
                        ]
    in
    Widget.panel "Where it is used"
        [ case model.index of
            Indexing ->
                Widget.loading Widget.Active "Indexing the project (dune build @ocaml-index)"

            Indexed ->
                Widget.loading Widget.Finished "Project indexed: uses are found across files"

            Unindexed why ->
                Widget.column [ Widget.notification Widget.Warning "Uses are found in the open file only" ("dune build @ocaml-index did not finish: " ++ why), Widget.button "Index again" Reindex ]
        , Widget.textInput "Definition" model.query Typed
        , case model.symbols of
            Waiting ->
                Widget.skeleton 3

            Refused error ->
                Widget.notification Widget.Error "ocamllsp did not answer" (Encode.encode 0 error)

            Garbled report ->
                Widget.notification Widget.Error "The definitions did not read" report

            Ready [] ->
                Widget.emptyState Widget.NotFound "No definition by that name" "Type part of a type, value or module name." []

            Ready symbols ->
                Widget.table [ "Definition", "Kind", "Where" ]
                    (List.map
                        (\symbol ->
                            [ Widget.link symbol.name (Pick symbol)
                            , Widget.tag Widget.CoolGray symbol.kind
                            , Widget.muted (symbol.path ++ ":" ++ String.fromInt symbol.line)
                            ]
                        )
                        (List.filter (\symbol -> not (String.startsWith "docs/" symbol.path)) symbols)
                    )
        , usage
        ]
