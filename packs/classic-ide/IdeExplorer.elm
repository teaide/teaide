module IdeExplorer exposing (main)

{-| The Classic IDE's Explorer: the project's files as an xs tree with git's letters, the active file revealed, a file opened in the editor area on a pick.
-}

import Action
import Dict exposing (Dict)
import Git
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


{-| The project tree as the workspace last sent it.
-}
type Tree
    = Waiting
    | Listed (List Entry)
    | Unlisted String


type alias Model =
    { tree : Tree, changes : Dict String Widget.Change, expanded : List String, selected : Maybe String, active : Maybe String }


type Msg
    = GotTree Decode.Value
    | GotStatus Decode.Value
    | GotActive Decode.Value
    | Picked String
    | Folded Widget.Fold String
    | CollapseAll
    | Opened (Result String Decode.Value)
    | Ignored


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { tree = Waiting, changes = Dict.empty, expanded = [], selected = Nothing, active = Nothing }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \_ ->
                Sub.batch
                    [ Workspace.directoryTreeFeed (Encode.object []) GotTree
                    , Git.gitStatusFeed (Encode.object []) GotStatus
                    , Teaide.activeFileFeed GotActive
                    ]
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        entries =
            case model.tree of
                Listed listed ->
                    listed

                _ ->
                    []

        ancestors path =
            let
                folders =
                    List.reverse (List.drop 1 (List.reverse (String.split "/" path)))
            in
            List.indexedMap (\at _ -> String.join "/" (List.take (at + 1) folders)) folders
    in
    case msg of
        GotTree value ->
            let
                kind =
                    Decode.map
                        (\tag ->
                            if tag == "directory" then
                                Directory

                            else
                                File
                        )
                        Decode.string

                listed =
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
            case Decode.decodeValue (Decode.oneOf [ Decode.null Waiting, Decode.map Listed listed ]) value of
                Ok tree ->
                    ( { model | tree = tree }, Cmd.none )

                Err error ->
                    ( { model | tree = Unlisted (Decode.errorToString error) }, Cmd.none )

        GotStatus value ->
            let
                change status =
                    case status of
                        "modified" ->
                            Widget.Modified

                        "added" ->
                            Widget.Added

                        "untracked" ->
                            Widget.Untracked

                        "deleted" ->
                            Widget.Deleted

                        "renamed" ->
                            Widget.Renamed

                        "conflicted" ->
                            Widget.Conflicted

                        _ ->
                            Widget.Unchanged

                files =
                    Decode.field "files" (Decode.list (Decode.map2 (\path status -> ( path, change status )) (Decode.field "path" Decode.string) (Decode.field "status" Decode.string)))
            in
            ( { model | changes = Result.withDefault model.changes (Result.map Dict.fromList (Decode.decodeValue files value)) }, Cmd.none )

        GotActive value ->
            let
                active =
                    Result.withDefault Nothing (Decode.decodeValue (Decode.field "path" (Decode.nullable Decode.string)) value)
            in
            if active == model.active then
                ( model, Cmd.none )

            else
                ( Maybe.withDefault { model | active = active }
                    (Maybe.map
                        (\path -> { model | active = active, selected = Just path, expanded = List.foldl (\folder known -> folder :: List.filter (\other -> other /= folder) known) model.expanded (ancestors path) })
                        active
                    )
                , Cmd.none
                )

        Picked path ->
            case Maybe.map .kind (List.head (List.filter (\entry -> entry.path == path) entries)) of
                Just File ->
                    ( { model | selected = Just path }, Live.attempt Opened (Teaide.openFile (Encode.object [ ( "path", Encode.string path ) ])) )

                Just Directory ->
                    ( { model
                        | selected = Just path
                        , expanded =
                            if List.member path model.expanded then
                                List.filter (\folder -> folder /= path) model.expanded

                            else
                                path :: model.expanded
                      }
                    , Cmd.none
                    )

                Nothing ->
                    ( model, Cmd.none )

        Folded Widget.Expanded path ->
            ( { model | expanded = path :: List.filter (\folder -> folder /= path) model.expanded }, Cmd.none )

        Folded Widget.Collapsed path ->
            ( { model | expanded = List.filter (\folder -> folder /= path) model.expanded }, Cmd.none )

        CollapseAll ->
            ( { model | expanded = [] }, Cmd.none )

        Opened _ ->
            ( model, Cmd.none )

        Ignored ->
            ( model, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        changeOf entry =
            case entry.kind of
                File ->
                    Maybe.withDefault Widget.Unchanged (Dict.get entry.path model.changes)

                Directory ->
                    if List.any (\path -> String.startsWith (entry.path ++ "/") path) (Dict.keys model.changes) then
                        Widget.Inside

                    else
                        Widget.Unchanged

        fold path =
            if List.member path model.expanded then
                Widget.Expanded

            else
                Widget.Collapsed

        iconOf name =
            if String.endsWith ".ts" name || String.endsWith ".tsx" name || String.endsWith ".js" name then
                Widget.ScriptIcon

            else if String.endsWith ".ml" name || String.endsWith ".mli" name || String.endsWith ".elm" name then
                Widget.CodeIcon

            else if String.endsWith ".prisma" name || String.endsWith ".sql" name then
                Widget.DataIcon

            else if name == "dune" || name == "dune-project" || String.endsWith ".json" name then
                Widget.SettingsIcon

            else
                Widget.DocumentIcon

        nest depth items =
            case items of
                entry :: rest ->
                    if entry.depth < depth then
                        ( [], items )

                    else
                        let
                            ( children, afterChildren ) =
                                nest (depth + 1) rest

                            ( siblings, remaining ) =
                                nest depth afterChildren

                            branch =
                                case entry.kind of
                                    Directory ->
                                        Widget.iconBranch Widget.FolderIcon (fold entry.path) entry.path entry.name children

                                    File ->
                                        Widget.iconBranch (iconOf entry.name) Widget.Collapsed entry.path entry.name []
                        in
                        ( Widget.changed (changeOf entry) branch :: siblings, remaining )

                [] ->
                    ( [], [] )
    in
    Widget.column
        [ Widget.paneBar
            [ Widget.iconButton Widget.CollapseIcon "Collapse folders" (Action.Tell CollapseAll)
            , Widget.iconButton Widget.SearchIcon "Find a file (Space)" (Action.Palette "")
            ]
        , case model.tree of
            Waiting ->
                Widget.skeleton 8

            Listed listed ->
                Widget.fileTree
                    { label = "Project"
                    , branches = Tuple.first (nest 0 listed)
                    , selected = model.selected
                    , naming = Nothing
                    , onSelect = Picked
                    , onFold = Folded
                    , onName = \_ -> Ignored
                    , onCancel = Ignored
                    , onDrag = \_ -> Ignored
                    , onDrop = \_ -> Ignored
                    }

            Unlisted reason ->
                Widget.notification Widget.Error "Could not read the project tree" reason
        ]
