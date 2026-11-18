module Explorer exposing (main)

import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Widget
import Workspace


type Kind
    = File
    | Directory


type alias Entry =
    { path : String, name : String, kind : Kind, depth : Int }


type alias Source =
    { path : String, language : String, text : String }


{-| The project tree as the feed last sent it.
-}
type Tree
    = Waiting
    | Listed (List Entry)
    | Unlisted String


{-| The file picked in the tree, from the click to its text.
-}
type Opened
    = Closed
    | Opening String
    | Showing Source
    | Unreadable String String


type alias Model =
    { tree : Tree, opened : Opened }


type Msg
    = GotTree Decode.Value
    | GotFile Decode.Value
    | Picked String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { tree = Waiting, opened = Closed }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


openedPath : Opened -> Maybe String
openedPath opened =
    case opened of
        Closed ->
            Nothing

        Opening path ->
            Just path

        Showing source ->
            Just source.path

        Unreadable path _ ->
            Just path


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        [ Workspace.directoryTreeFeed (Encode.object []) GotTree
        , Maybe.withDefault Sub.none
            (Maybe.map
                (\path -> Workspace.readFileFeed (Encode.object [ ( "path", Encode.string path ) ]) GotFile)
                (openedPath model.opened)
            )
        ]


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

        GotFile value ->
            let
                source =
                    Decode.map3 Source
                        (Decode.field "path" Decode.string)
                        (Decode.field "language" Decode.string)
                        (Decode.field "text" Decode.string)

                wanted =
                    Maybe.withDefault "" (openedPath model.opened)

                opened =
                    Decode.oneOf
                        [ Decode.null model.opened
                        , Decode.map
                            (\file ->
                                if file.path == wanted then
                                    Showing file

                                else
                                    model.opened
                            )
                            source
                        ]
            in
            case Decode.decodeValue opened value of
                Ok next ->
                    ( { model | opened = next }, Cmd.none )

                Err error ->
                    ( { model | opened = Unreadable wanted (Decode.errorToString error) }, Cmd.none )

        Picked path ->
            case model.tree of
                Listed entries ->
                    ( List.filter (\entry -> entry.path == path && entry.kind == File) entries
                        |> List.head
                        |> Maybe.map (\entry -> { model | opened = Opening entry.path })
                        |> Maybe.withDefault model
                    , Cmd.none
                    )

                _ ->
                    ( model, Cmd.none )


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
                        in
                        ( Widget.branch entry.path entry.name children :: siblings, remaining )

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

        file =
            case model.opened of
                Closed ->
                    Widget.muted "Pick a file in the tree"

                Opening path ->
                    Widget.loading Widget.Active ("Opening " ++ path)

                Showing source ->
                    Widget.editor source.path source.language source.text

                Unreadable path reason ->
                    Widget.notification Widget.Error ("Could not open " ++ path) reason
    in
    Widget.panel "Explorer" [ tree, file ]
