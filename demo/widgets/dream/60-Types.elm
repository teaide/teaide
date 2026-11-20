module Types exposing (main)

import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Lsp
import Teaide
import Widget


{-| A definition of the file's outline.
-}
type alias Symbol =
    { name : String, kind : String, line : Int, column : Int, depth : Int }


{-| An expression around the picked place and its type.
-}
type alias Enclosing =
    { kind : String, line : Int, column : Int, endLine : Int, endColumn : Int }


{-| The symbol under study, with what the language server said about it.
-}
type Study
    = Idle
    | Studying { symbol : Symbol, hover : Feed String, enclosings : Feed (List Enclosing) }


type Model
    = Model { path : String, symbols : Feed (List Symbol), study : Study }


type Msg
    = Load String
    | GotSymbols (Result String Decode.Value)
    | Pick Symbol
    | GotHover (Result String Decode.Value)
    | GotEnclosings (Result String Decode.Value)
    | Open
    | Opened (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { path = "example/5-promise/promise.ml", symbols = Waiting, study = Idle }, outline "example/5-promise/promise.ml" )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


outline : String -> Cmd Msg
outline path =
    Live.attempt GotSymbols (Lsp.lspDocumentSymbols (Encode.object [ ( "path", Encode.string path ) ]))


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    let
        remote decoder result =
            case result of
                Ok value ->
                    Feed.decode decoder value

                Err why ->
                    Refused (Encode.string why)

        studied change =
            case model.study of
                Studying study ->
                    Studying (change study)

                Idle ->
                    Idle
    in
    case msg of
        Load typed ->
            let
                path =
                    if String.isEmpty (String.trim typed) then
                        model.path

                    else
                        String.trim typed
            in
            ( Model { model | path = path, symbols = Waiting, study = Idle }, outline path )

        GotSymbols result ->
            let
                symbol =
                    Decode.map5 Symbol
                        (Decode.field "name" Decode.string)
                        (Decode.field "kind" Decode.string)
                        (Decode.field "line" Decode.int)
                        (Decode.field "column" Decode.int)
                        (Decode.field "depth" Decode.int)
            in
            ( Model { model | symbols = remote (Decode.field "symbols" (Decode.list symbol)) result }, Cmd.none )

        Pick symbol ->
            let
                at =
                    Encode.object [ ( "path", Encode.string model.path ), ( "line", Encode.int symbol.line ), ( "column", Encode.int (symbol.column + 1) ) ]
            in
            ( Model { model | study = Studying { symbol = symbol, hover = Waiting, enclosings = Waiting } }
            , Cmd.batch [ Live.attempt GotHover (Lsp.lspHover at), Live.attempt GotEnclosings (Lsp.lspTypeEnclosing at) ]
            )

        GotHover result ->
            ( Model { model | study = studied (\study -> { study | hover = remote (Decode.field "contents" Decode.string) result }) }, Cmd.none )

        GotEnclosings result ->
            let
                enclosing =
                    Decode.map5 Enclosing
                        (Decode.field "type" Decode.string)
                        (Decode.field "line" Decode.int)
                        (Decode.field "column" Decode.int)
                        (Decode.field "endLine" Decode.int)
                        (Decode.field "endColumn" Decode.int)
            in
            ( Model { model | study = studied (\study -> { study | enclosings = remote (Decode.field "enclosings" (Decode.list enclosing)) result }) }, Cmd.none )

        Open ->
            case model.study of
                Studying study ->
                    ( Model model
                    , Live.attempt Opened
                        (Teaide.openFile (Encode.object [ ( "path", Encode.string model.path ), ( "line", Encode.int study.symbol.line ), ( "column", Encode.int study.symbol.column ) ]))
                    )

                Idle ->
                    ( Model model, Cmd.none )

        Opened _ ->
            ( Model model, Cmd.none )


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
                    Widget.skeleton 3

                Ready _ ->
                    Widget.none

        symbols =
            case model.symbols of
                Ready [] ->
                    Widget.emptyState Widget.NoData "No definitions" "The language server found no definitions in this file." []

                Ready found ->
                    let
                        key symbol =
                            String.fromInt symbol.line ++ ":" ++ String.fromInt symbol.column

                        nest depth items =
                            case items of
                                symbol :: rest ->
                                    if symbol.depth < depth then
                                        ( [], items )

                                    else
                                        let
                                            ( children, after ) =
                                                nest (symbol.depth + 1) rest

                                            ( siblings, remaining ) =
                                                nest depth after
                                        in
                                        ( Widget.branch (key symbol) (symbol.name ++ " · " ++ symbol.kind) children :: siblings, remaining )

                                [] ->
                                    ( [], [] )
                    in
                    Widget.tree "Outline"
                        (Tuple.first (nest 0 found))
                        (\id -> Maybe.withDefault (Load model.path) (Maybe.map Pick (List.head (List.filter (\symbol -> key symbol == id) found))))

                other ->
                    failed "The outline did not come" other

        detail =
            case model.study of
                Idle ->
                    Widget.emptyState Widget.NoData "Pick a definition" "Its type, documentation and the types of the expressions around it appear here." []

                Studying study ->
                    Widget.column
                        [ Widget.line [ Widget.heading study.symbol.name, Widget.link ("Open " ++ model.path ++ ":" ++ String.fromInt study.symbol.line) Open ]
                        , case study.hover of
                            Ready contents ->
                                Widget.markdown contents

                            other ->
                                failed "No hover" other
                        , Widget.label "Around it, innermost first"
                        , case study.enclosings of
                            Ready [] ->
                                Widget.muted "No enclosing expressions."

                            Ready found ->
                                Widget.table [ "Type", "Span" ]
                                    (List.map
                                        (\enclosing ->
                                            [ Widget.code enclosing.kind
                                            , Widget.muted (String.fromInt enclosing.line ++ ":" ++ String.fromInt enclosing.column ++ "–" ++ String.fromInt enclosing.endLine ++ ":" ++ String.fromInt enclosing.endColumn)
                                            ]
                                        )
                                        found
                                    )

                            other ->
                                failed "No enclosing types" other
                        ]
    in
    Widget.panel "Types"
        [ Widget.field model.path Load
        , Widget.masterDetail symbols detail
        ]
