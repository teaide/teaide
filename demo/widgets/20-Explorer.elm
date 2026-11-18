module Explorer exposing (main)

import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Teaide
import Widget
import Workspace


type Kind
    = File
    | Directory


type alias Entry =
    { path : String, name : String, kind : Kind, depth : Int }


{-| The project tree as the feed last sent it.
-}
type Tree
    = Waiting
    | Listed (List Entry)
    | Unlisted String


{-| The file picked last, from the click to the Code screen taking it.
-}
type Opened
    = Closed
    | Opening String
    | Opened String
    | Unopened String String


type alias Model =
    { tree : Tree, opened : Opened }


type Msg
    = GotTree Decode.Value
    | Picked String
    | Answered String (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { tree = Waiting, opened = Closed }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Workspace.directoryTreeFeed (Encode.object []) GotTree
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotTree value ->
            let
                kind =
                    Decode.string
                        |> Decode.andThen
                            (\tag ->
                                case tag of
                                    "file" ->
                                        Decode.succeed File

                                    "directory" ->
                                        Decode.succeed Directory

                                    _ ->
                                        Decode.fail tag
                            )

                entries =
                    Decode.field "entries"
                        (Decode.list
                            (Decode.map4 Entry
                                (Decode.field "path" Decode.string)
                                (Decode.field "name" Decode.string)
                                (Decode.field "kind" kind)
                                (Decode.field "depth" Decode.int)
                            )
                        )
            in
            case Decode.decodeValue (Decode.oneOf [ Decode.null Waiting, Decode.map Listed entries ]) value of
                Ok tree ->
                    ( { model | tree = tree }, Cmd.none )

                Err error ->
                    ( { model | tree = Unlisted (Decode.errorToString error) }, Cmd.none )

        Picked path ->
            case model.tree of
                Listed entries ->
                    if List.any (\entry -> entry.path == path && entry.kind == File) entries then
                        ( { model | opened = Opening path }
                        , Live.attempt (Answered path) (Teaide.openFile (Encode.object [ ( "path", Encode.string path ) ]))
                        )

                    else
                        ( model, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        Answered path result ->
            case result of
                Ok _ ->
                    ( { model | opened = Opened path }, Cmd.none )

                Err reason ->
                    ( { model | opened = Unopened path reason }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        nest depth entries =
            case entries of
                entry :: rest ->
                    if entry.depth < depth then
                        ( [], entries )

                    else
                        let
                            ( children, afterChildren ) =
                                nest (depth + 1) rest

                            ( siblings, remaining ) =
                                nest depth afterChildren

                            branch =
                                case entry.kind of
                                    Directory ->
                                        Widget.folder entry.path entry.name children

                                    File ->
                                        Widget.file entry.path entry.name
                        in
                        ( branch :: siblings, remaining )

                [] ->
                    ( [], [] )

        tree =
            case model.tree of
                Waiting ->
                    Widget.skeleton 6

                Listed entries ->
                    Widget.tree "Project" (Tuple.first (nest 0 entries)) Picked

                Unlisted reason ->
                    Widget.notification Widget.Error "Could not read the project tree" reason

        status =
            case model.opened of
                Closed ->
                    Widget.muted "Pick a file to open it in Code"

                Opening path ->
                    Widget.loading Widget.Active ("Opening " ++ path)

                Opened path ->
                    Widget.muted ("Opened " ++ path ++ " in Code")

                Unopened path reason ->
                    Widget.notification Widget.Error ("Could not open " ++ path) reason
    in
    Widget.panel "Explorer" [ status, tree ]
