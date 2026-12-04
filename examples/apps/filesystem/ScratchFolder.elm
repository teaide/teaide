module ScratchFolder exposing (main, server)

{-| Scratch folder: a filesystem kept in memory, served as the `scratch:` scheme, with a view to browse, write and
remove its files.
-}

import Dict exposing (Dict)
import Live
import Scheme
import Widget exposing (Widget)


type alias Files =
    Dict String String


server : Scheme.Server Files
server =
    { scheme = "scratch", answer = answer }


answer : Scheme.Request -> Files -> ( Scheme.Response, Files )
answer request files =
    case request of
        Scheme.List folder ->
            case ( children folder files, folder ) of
                ( [], "" ) ->
                    ( Scheme.Listing [], files )

                ( [], _ ) ->
                    ( Scheme.Missing folder, files )

                ( entries, _ ) ->
                    ( Scheme.Listing entries, files )

        Scheme.Read path ->
            ( Maybe.withDefault (Scheme.Missing path) (Maybe.map Scheme.Contents (Dict.get path files)), files )

        Scheme.Write path text ->
            if String.isEmpty path || String.endsWith "/" path then
                ( Scheme.Refused "a file needs a name", files )

            else
                ( Scheme.Done, Dict.insert path text files )

        Scheme.Remove path ->
            if Dict.member path files then
                ( Scheme.Done, Dict.remove path files )

            else
                ( Scheme.Missing path, files )


children : String -> Files -> List Scheme.Entry
children folder files =
    let
        entry ( path, text ) =
            if String.startsWith (within folder) path then
                case String.split "/" (String.dropLeft (String.length (within folder)) path) of
                    [ name ] ->
                        Just { name = name, kind = Scheme.File, size = String.length text }

                    name :: _ ->
                        Just { name = name, kind = Scheme.Folder, size = 0 }

                    [] ->
                        Nothing

            else
                Nothing
    in
    List.foldr
        (\found kept ->
            if List.any (\known -> known.name == found.name) kept then
                kept

            else
                found :: kept
        )
        []
        (List.filterMap entry (Dict.toList files))


within : String -> String
within folder =
    if folder == "" then
        ""

    else
        folder ++ "/"


type alias Model =
    { files : Files, folder : String, opened : Maybe String, said : String }


type Msg
    = Enter String
    | Up
    | Open String
    | Wrote String
    | Removed String


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init =
            ( { files = Dict.fromList [ ( "hello.txt", "Hello from memory." ), ( "notes/todo.txt", "Buy tea." ) ]
              , folder = ""
              , opened = Nothing
              , said = ""
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        asked request =
            let
                ( response, files ) =
                    server.answer request model.files
            in
            ( response, { model | files = files } )
    in
    case msg of
        Enter name ->
            ( { model | folder = within model.folder ++ name, opened = Nothing, said = "" }, Cmd.none )

        Up ->
            ( { model | folder = String.join "/" (List.reverse (List.drop 1 (List.reverse (String.split "/" model.folder)))), opened = Nothing, said = "" }, Cmd.none )

        Open path ->
            ( { model | opened = Just path, said = "" }, Cmd.none )

        Wrote line ->
            case String.split ": " line of
                name :: rest ->
                    case asked (Scheme.Write (within model.folder ++ String.trim name) (String.join ": " rest)) of
                        ( Scheme.Refused why, next ) ->
                            ( { next | said = why }, Cmd.none )

                        ( _, next ) ->
                            ( { next | said = "Wrote " ++ String.trim name ++ "." }, Cmd.none )

                [] ->
                    ( model, Cmd.none )

        Removed path ->
            let
                ( _, next ) =
                    asked (Scheme.Remove path)
            in
            ( { next | opened = Nothing, said = "Removed it." }, Cmd.none )


view : Model -> Widget Msg
view model =
    Widget.panel (server.scheme ++ ":/" ++ model.folder)
        [ case Tuple.first (server.answer (Scheme.List model.folder) model.files) of
            Scheme.Listing entries ->
                Widget.line
                    ((if model.folder == "" then
                        []

                      else
                        [ Widget.button "Up" Up ]
                     )
                        ++ List.map
                            (\entry ->
                                case entry.kind of
                                    Scheme.Folder ->
                                        Widget.button (entry.name ++ "/") (Enter entry.name)

                                    Scheme.File ->
                                        Widget.button entry.name (Open (within model.folder ++ entry.name))
                            )
                            entries
                    )

            _ ->
                Widget.muted "This folder is empty."
        , Widget.field "name.txt: text" Wrote
        , case Maybe.map (\path -> ( path, Tuple.first (server.answer (Scheme.Read path) model.files) )) model.opened of
            Just ( path, Scheme.Contents text ) ->
                Widget.column [ Widget.heading path, Widget.text text, Widget.button ("Remove " ++ path) (Removed path) ]

            _ ->
                Widget.muted model.said
        ]
