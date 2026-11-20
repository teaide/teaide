module Modules exposing (main)

import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Lsp
import Ocaml
import Teaide
import Widget


{-| Where one module of a unit is written.
-}
type alias Source =
    { name : String, impl : Maybe String, intf : Maybe String }


{-| A library or executables stanza of the project, as dune describes it.
-}
type alias Stanza =
    { name : String, kind : String, dir : String, requires : List String, sources : List Source }


{-| A definition the module shows: in its .mli, or in its .ml when it has none.
-}
type alias Symbol =
    { name : String, kind : String, line : Int, depth : Int }


{-| The module under study and its outline.
-}
type Study
    = Idle
    | Studying { source : Source, file : String, symbols : Feed (List Symbol) }


type Model
    = Model { units : Feed (List Stanza), unit : String, study : Study }


type Msg
    = GotUnits (Result String Decode.Value)
    | PickUnit String
    | PickModule Source
    | GotSymbols (Result String Decode.Value)
    | Open String Int
    | Opened (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { units = Waiting, unit = "dream.server", study = Idle }, Live.attempt GotUnits (Ocaml.ocamlDescribe (Encode.object [])) )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    let
        opening units name changed =
            List.filter (\unit -> unit.name == name) units
                |> List.concatMap .sources
                |> List.filter (\source -> source.intf /= Nothing && not (String.contains "__" source.name))
                |> List.head
                |> Maybe.map (\source -> update (PickModule source) changed)
                |> Maybe.withDefault ( changed, Cmd.none )
    in
    case msg of
        GotUnits (Ok value) ->
            let
                source =
                    Decode.map3 Source
                        (Decode.field "module" Decode.string)
                        (Decode.field "impl" (Decode.nullable Decode.string))
                        (Decode.field "intf" (Decode.nullable Decode.string))

                unit =
                    Decode.map5 Stanza
                        (Decode.field "name" Decode.string)
                        (Decode.field "kind" Decode.string)
                        (Decode.field "dir" Decode.string)
                        (Decode.field "requires" (Decode.list Decode.string))
                        (Decode.field "sources" (Decode.list source))

                project =
                    Decode.map2 Tuple.pair (Decode.field "origin" Decode.string) unit
                        |> Decode.list
                        |> Decode.map (List.filterMap (\( origin, found ) -> if origin == "project" then Just found else Nothing))
            in
            case Feed.decode (Decode.field "units" project) value of
                Ready units ->
                    opening units model.unit (Model { model | units = Ready units })

                other ->
                    ( Model { model | units = other }, Cmd.none )

        GotUnits (Err why) ->
            ( Model { model | units = Refused (Encode.string why) }, Cmd.none )

        PickUnit name ->
            opening (Feed.withDefault [] model.units) name (Model { model | unit = name, study = Idle })

        PickModule source ->
            case Maybe.withDefault source.impl (Maybe.map Just source.intf) of
                Nothing ->
                    ( Model model, Cmd.none )

                Just file ->
                    ( Model { model | study = Studying { source = source, file = file, symbols = Waiting } }
                    , Live.attempt GotSymbols (Lsp.lspDocumentSymbols (Encode.object [ ( "path", Encode.string file ) ]))
                    )

        GotSymbols result ->
            let
                symbol =
                    Decode.map4 Symbol
                        (Decode.field "name" Decode.string)
                        (Decode.field "kind" Decode.string)
                        (Decode.field "line" Decode.int)
                        (Decode.field "depth" Decode.int)

                symbols =
                    case result of
                        Ok value ->
                            Feed.decode (Decode.field "symbols" (Decode.list symbol)) value

                        Err why ->
                            Refused (Encode.string why)
            in
            case model.study of
                Studying study ->
                    ( Model { model | study = Studying { study | symbols = symbols } }, Cmd.none )

                Idle ->
                    ( Model model, Cmd.none )

        Open path line ->
            ( Model model, Live.attempt Opened (Teaide.openFile (Encode.object [ ( "path", Encode.string path ), ( "line", Encode.int line ) ])) )

        Opened _ ->
            ( Model model, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    Widget.panel "Modules"
        [ case model.units of
            Waiting ->
                Widget.skeleton 6

            Refused error ->
                Widget.notification Widget.Error "dune describe did not answer" (Encode.encode 0 error)

            Garbled report ->
                Widget.notification Widget.Error "The answer did not read" report

            Ready units ->
                let
                    libraries =
                        List.filter (\unit -> unit.kind == "library") units

                    picked =
                        List.head (List.filter (\unit -> unit.name == model.unit) libraries)

                    dependents name =
                        List.filter (\unit -> List.member name unit.requires) units

                    visible source =
                        not (String.contains "__" source.name)

                    outline =
                        case model.study of
                            Idle ->
                                Widget.emptyState Widget.NoData "Pick a module" "Its public interface (the .mli outline, or the .ml when there is none) appears here." []

                            Studying study ->
                                Widget.column
                                    [ Widget.line
                                        [ Widget.label study.source.name
                                        , case study.source.intf of
                                            Just _ ->
                                                Widget.tag Widget.Green ".mli"

                                            Nothing ->
                                                Widget.tag Widget.WarmGray "no .mli: all of it is public"
                                        ]
                                    , case study.symbols of
                                        Waiting ->
                                            Widget.skeleton 5

                                        Refused error ->
                                            Widget.notification Widget.Error "ocamllsp did not answer" (Encode.encode 0 error)

                                        Garbled report ->
                                            Widget.notification Widget.Error "The outline did not read" report

                                        Ready [] ->
                                            Widget.emptyState Widget.NoData "Nothing exported" "The interface declares nothing." []

                                        Ready symbols ->
                                            Widget.table [ "Name", "Kind", "Line" ]
                                                (List.map
                                                    (\symbol ->
                                                        [ Widget.link (String.repeat symbol.depth "· " ++ symbol.name) (Open study.file symbol.line)
                                                        , Widget.tag Widget.CoolGray symbol.kind
                                                        , Widget.muted (String.fromInt symbol.line)
                                                        ]
                                                    )
                                                    (List.filter (\symbol -> not (String.startsWith "__" symbol.name)) symbols)
                                                )
                                    ]
                in
                Widget.column
                    [ Widget.comboBox "Library" (List.map .name libraries) model.unit PickUnit
                    , case picked of
                        Nothing ->
                            Widget.emptyState Widget.NotFound "No such library" "Pick one of the project's libraries." []

                        Just unit ->
                            Widget.column
                                [ Widget.line
                                    [ Widget.stat "Folder" unit.dir
                                    , Widget.stat "Modules" (String.fromInt (List.length (List.filter visible unit.sources)))
                                    , Widget.stat "Used by" (String.fromInt (List.length (dependents unit.name)))
                                    ]
                                , Widget.grid
                                    [ ( 6
                                      , Widget.table [ "Module", "Interface" ]
                                            (List.map
                                                (\source ->
                                                    [ Widget.link source.name (PickModule source)
                                                    , case source.intf of
                                                        Just _ ->
                                                            Widget.tag Widget.Green ".mli"

                                                        Nothing ->
                                                            Widget.muted "none"
                                                    ]
                                                )
                                                (List.filter visible unit.sources)
                                            )
                                      )
                                    , ( 10, outline )
                                    ]
                                , Widget.label "Used by"
                                , case dependents unit.name of
                                    [] ->
                                        Widget.muted "No unit of the project requires it."

                                    users ->
                                        Widget.table [ "Unit", "Kind", "Folder" ]
                                            (List.map (\user -> [ Widget.text user.name, Widget.tag (if user.kind == "library" then Widget.Blue else Widget.Teal) user.kind, Widget.code user.dir ]) users)
                                ]
                    ]
        ]
