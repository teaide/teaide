module Editor exposing (main)

import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Widget
import Workspace


type alias Source =
    { path : String, language : String, text : String }


{-| The project's files as the tree feed last sent them.
-}
type Files
    = Waiting
    | Listed (List String)
    | Unlisted String


{-| The file chosen in the box, from the pick to its text.
-}
type Opened
    = Closed
    | Opening String
    | Showing Source
    | Unreadable String String


type alias Model =
    { files : Files, opened : Opened }


type Msg
    = GotFiles Decode.Value
    | GotFile Decode.Value
    | Picked String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { files = Waiting, opened = Closed }, Cmd.none )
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
        [ Workspace.directoryTreeFeed (Encode.object []) GotFiles
        , Maybe.withDefault Sub.none
            (Maybe.map
                (\path -> Workspace.readFileFeed (Encode.object [ ( "path", Encode.string path ) ]) GotFile)
                (openedPath model.opened)
            )
        ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotFiles value ->
            let
                file =
                    Decode.map2 Tuple.pair (Decode.field "path" Decode.string) (Decode.field "kind" Decode.string)

                paths =
                    Decode.field "entries" (Decode.list file)
                        |> Decode.map
                            (List.filterMap
                                (\( path, kind ) ->
                                    if kind == "file" then
                                        Just path

                                    else
                                        Nothing
                                )
                            )
            in
            case Decode.decodeValue (Decode.oneOf [ Decode.null Waiting, Decode.map Listed paths ]) value of
                Ok files ->
                    ( { model | files = files }, Cmd.none )

                Err error ->
                    ( { model | files = Unlisted (Decode.errorToString error) }, Cmd.none )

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

        Picked "" ->
            ( { model | opened = Closed }, Cmd.none )

        Picked path ->
            ( { model | opened = Opening path }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        chooser =
            case model.files of
                Waiting ->
                    Widget.skeleton 1

                Listed paths ->
                    Widget.comboBox "File" paths (Maybe.withDefault "" (openedPath model.opened)) Picked

                Unlisted reason ->
                    Widget.notification Widget.Error "Could not read the file list" reason

        body =
            case model.opened of
                Closed ->
                    Widget.muted "Start typing a file name"

                Opening path ->
                    Widget.loading Widget.Active ("Opening " ++ path)

                Showing source ->
                    Widget.column
                        [ Widget.line [ Widget.code source.path, Widget.tag Widget.Blue source.language ]
                        , Widget.editor source.path source.language source.text
                        ]

                Unreadable path reason ->
                    Widget.notification Widget.Error ("Could not open " ++ path) reason
    in
    Widget.panel "Editor" [ chooser, body ]
