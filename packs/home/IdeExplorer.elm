module IdeExplorer exposing (main)

{-| Home's Explorer: the project's files as an xs tree with git's letters, the active file revealed, a file opened in the editor area on a pick; new files and folders typed in place, rename, delete to the project's trash, and entries dragged onto folders.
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


{-| The project tree as the workspace last sent it, with the project's absolute root.
-}
type Tree
    = Waiting
    | Listed { root : String, entries : List Entry }
    | Unlisted String


{-| The entry whose name the person types: an existing one to rename, or a new file or folder inside a folder ("" is the root).
-}
type Draft
    = Renaming String
    | Creating Kind String


{-| A change to the project the person asked for.
-}
type Change
    = Create Kind String
    | Rename String String
    | Delete String


{-| A refusal of the workspace: its code and text.
-}
type alias Problem =
    { code : String, text : String }


{-| The last change or open and how it ended.
-}
type Outcome
    = Quiet
    | Working Change
    | Declined Change Problem
    | Unopened String Problem


type alias Model =
    { tree : Tree
    , changes : Dict String Widget.Change
    , expanded : List String
    , selected : Maybe String
    , active : Maybe String
    , naming : Maybe Draft
    , dragging : Maybe String
    , deleting : Maybe String
    , outcome : Outcome
    }


type Msg
    = GotTree Decode.Value
    | GotStatus Decode.Value
    | GotActive Decode.Value
    | Picked String
    | Folded Widget.Fold String
    | Named String
    | Cancelled
    | Dragged String
    | Dropped String
    | Drafted Draft
    | AskedDelete String
    | Confirmed
    | Dismissed
    | Revealed
    | CollapsedAll
    | Ran Change (Result String Decode.Value)
    | Refreshed (Result String Decode.Value)
    | Opened String (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { tree = Waiting
              , changes = Dict.empty
              , expanded = []
              , selected = Nothing
              , active = Nothing
              , naming = Nothing
              , dragging = Nothing
              , deleting = Nothing
              , outcome = Quiet
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    [ Workspace.directoryTreeFeed (openIn model) GotTree
                    , Git.gitStatusFeed (Encode.object []) GotStatus
                    , Teaide.activeFileFeed GotActive
                    ]
        }


openIn : Model -> Encode.Value
openIn model =
    Encode.object [ ( "open", Encode.list Encode.string (List.sort model.expanded) ) ]


parent : String -> String
parent path =
    String.join "/" (List.reverse (List.drop 1 (List.reverse (String.split "/" path))))


kindOf : Model -> String -> Maybe Kind
kindOf model path =
    case model.tree of
        Listed listed ->
            Maybe.map .kind (List.head (List.filter (\entry -> entry.path == path) listed.entries))

        _ ->
            Nothing


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        inside folder name =
            if String.isEmpty folder then
                name

            else
                folder ++ "/" ++ name

        basename path =
            List.foldl (\part _ -> part) path (String.split "/" path)

        ancestors path =
            let
                folders =
                    List.reverse (List.drop 1 (List.reverse (String.split "/" path)))
            in
            List.indexedMap (\at _ -> String.join "/" (List.take (at + 1) folders)) folders

        opened path =
            List.foldl (\folder known -> folder :: List.filter (\other -> other /= folder) known) model.expanded (ancestors path)

        open path =
            Live.attempt (Opened path) (Teaide.openFile (Encode.object [ ( "path", Encode.string path ) ]))

        run change =
            let
                path =
                    Encode.string

                task =
                    case change of
                        Create File target ->
                            Workspace.createFile (Encode.object [ ( "path", path target ) ])

                        Create Directory target ->
                            Workspace.createDirectory (Encode.object [ ( "path", path target ) ])

                        Rename from to ->
                            Workspace.renamePath (Encode.object [ ( "from", path from ), ( "to", path to ) ])

                        Delete target ->
                            Workspace.deletePath (Encode.object [ ( "path", path target ) ])
            in
            ( { model | outcome = Working change, naming = Nothing, deleting = Nothing, dragging = Nothing }, Live.attempt (Ran change) task )

        problem why =
            Result.withDefault { code = "refused", text = why }
                (Decode.decodeString
                    (Decode.map2 Problem
                        (Decode.at [ "detail", "code" ] Decode.string)
                        (Decode.oneOf [ Decode.field "text" Decode.string, Decode.succeed "" ])
                    )
                    why
                )

        folderOf path =
            Maybe.withDefault (parent path)
                (Maybe.andThen
                    (\kind ->
                        case kind of
                            Directory ->
                                Just path

                            File ->
                                Nothing
                    )
                    (kindOf model path)
                )
    in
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

                listed =
                    Decode.map2 (\root entries -> Listed { root = root, entries = entries })
                        (Decode.field "root" Decode.string)
                        (Decode.field "entries"
                            (Decode.list
                                (Decode.map4 Entry
                                    (Decode.field "path" Decode.string)
                                    (Decode.field "name" Decode.string)
                                    (Decode.field "kind" kind)
                                    (Decode.field "depth" Decode.int)
                                )
                            )
                        )
            in
            case Decode.decodeValue (Decode.oneOf [ Decode.null model.tree, listed ]) value of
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
                inProject path =
                    if String.startsWith "/" path || String.startsWith "~" path then
                        Nothing

                    else
                        Just path

                active =
                    Maybe.andThen inProject (Result.withDefault Nothing (Decode.decodeValue (Decode.field "path" (Decode.nullable Decode.string)) value))
            in
            if active == model.active then
                ( model, Cmd.none )

            else
                ( Maybe.withDefault { model | active = active } (Maybe.map (\path -> { model | active = active, selected = Just path, expanded = opened path }) active), Cmd.none )

        Picked path ->
            case kindOf model path of
                Just File ->
                    ( { model | selected = Just path }, open path )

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

        Drafted (Creating kind folder) ->
            ( { model
                | naming = Just (Creating kind folder)
                , expanded =
                    if String.isEmpty folder then
                        model.expanded

                    else
                        folder :: List.filter (\known -> known /= folder) model.expanded
              }
            , Cmd.none
            )

        Drafted draft ->
            ( { model | naming = Just draft }, Cmd.none )

        Named text ->
            let
                name =
                    String.trim text
            in
            case model.naming of
                Just (Renaming path) ->
                    if String.isEmpty name || name == basename path then
                        ( { model | naming = Nothing }, Cmd.none )

                    else
                        run (Rename path (inside (parent path) name))

                Just (Creating kind folder) ->
                    if String.isEmpty name then
                        ( { model | naming = Nothing }, Cmd.none )

                    else
                        run (Create kind (inside folder name))

                Nothing ->
                    ( model, Cmd.none )

        Cancelled ->
            ( { model | naming = Nothing }, Cmd.none )

        Dragged path ->
            ( { model | dragging = Just path, selected = Just path }, Cmd.none )

        Dropped target ->
            let
                folder =
                    if String.isEmpty target then
                        ""

                    else
                        folderOf target
            in
            Maybe.withDefault ( model, Cmd.none )
                (Maybe.map
                    (\from ->
                        if from == folder || parent from == folder || String.startsWith (from ++ "/") folder then
                            ( { model | dragging = Nothing }, Cmd.none )

                        else
                            run (Rename from (inside folder (basename from)))
                    )
                    model.dragging
                )

        AskedDelete path ->
            ( { model | deleting = Just path }, Cmd.none )

        Confirmed ->
            Maybe.withDefault ( model, Cmd.none ) (Maybe.map (\path -> run (Delete path)) model.deleting)

        Dismissed ->
            ( { model | deleting = Nothing }, Cmd.none )

        Revealed ->
            ( Maybe.withDefault model (Maybe.map (\path -> { model | selected = Just path, expanded = opened path }) model.active), Cmd.none )

        CollapsedAll ->
            ( { model | expanded = [] }, Cmd.none )

        Ran change (Ok _) ->
            let
                settled =
                    { model | outcome = Quiet }

                refreshed changed =
                    ( changed, Live.attempt Refreshed (Workspace.directoryTree (openIn changed)) )
            in
            case change of
                Create File path ->
                    let
                        ( changed, refresh ) =
                            refreshed { settled | selected = Just path, expanded = opened path }
                    in
                    ( changed, Cmd.batch [ refresh, open path ] )

                Create Directory path ->
                    refreshed { settled | selected = Just path, expanded = opened path }

                Rename from to ->
                    refreshed
                      { settled
                        | selected = Just to
                        , expanded =
                            List.map
                                (\folder ->
                                    if folder == from then
                                        to

                                    else if String.startsWith (from ++ "/") folder then
                                        to ++ String.dropLeft (String.length from) folder

                                    else
                                        folder
                                )
                                (opened to)
                      }

                Delete path ->
                    refreshed
                      { settled
                        | selected = Nothing
                        , expanded = List.filter (\folder -> folder /= path && not (String.startsWith (path ++ "/") folder)) settled.expanded
                      }

        Ran change (Err why) ->
            ( { model | outcome = Declined change (problem why) }, Cmd.none )

        Refreshed result ->
            Result.withDefault ( model, Cmd.none ) (Result.map (\value -> update (GotTree value) model) result)

        Opened _ (Ok _) ->
            ( model, Cmd.none )

        Opened path (Err why) ->
            ( { model | outcome = Unopened path (problem why) }, Cmd.none )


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

        draft folder =
            case model.naming of
                Just (Creating kind into) ->
                    if into == folder then
                        [ Widget.iconBranch
                            (case kind of
                                File ->
                                    Widget.DocumentIcon

                                Directory ->
                                    Widget.FolderIcon
                            )
                            Widget.Collapsed
                            ":new"
                            ""
                            []
                        ]

                    else
                        []

                _ ->
                    []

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
                                        Widget.iconBranch Widget.FolderIcon (fold entry.path) entry.path entry.name (draft entry.path ++ children)

                                    File ->
                                        Widget.iconBranch (iconOf entry.name) Widget.Collapsed entry.path entry.name []
                        in
                        ( Widget.changed (changeOf entry) branch :: siblings, remaining )

                [] ->
                    ( [], [] )

        target =
            Maybe.withDefault ""
                (Maybe.map
                    (\path ->
                        case kindOf model path of
                            Just Directory ->
                                path

                            _ ->
                                parent path
                    )
                    model.selected
                )

        described change =
            case change of
                Create File path ->
                    "Create " ++ path

                Create Directory path ->
                    "Create the folder " ++ path

                Rename from to ->
                    "Move " ++ from ++ " to " ++ to

                Delete path ->
                    "Delete " ++ path

        outcome =
            case model.outcome of
                Quiet ->
                    Widget.none

                Working change ->
                    Widget.calling (described change)

                Declined change problem ->
                    Widget.notification Widget.Error
                        (if problem.code == "exists" then
                            "Already exists"

                         else
                            "Could not " ++ String.toLower (described change)
                        )
                        problem.text

                Unopened path problem ->
                    Widget.notification Widget.Error ("Could not open " ++ path) problem.text

        lastFile =
            Widget.column
                (Maybe.withDefault [ Widget.label "No file open", Widget.muted "Browse files" ]
                    (Maybe.map
                        (\active ->
                            case List.reverse (String.split "/" active) of
                                name :: (_ :: _ as folders) ->
                                    [ Widget.label name, Widget.muted (String.join "/" (List.reverse folders)) ]

                                _ ->
                                    [ Widget.label active, Widget.muted "Project root" ]
                        )
                        model.active
                    )
                )
    in
    Widget.liveTile
        { badge = Nothing
        , faces = [ ( Widget.Medium, [ lastFile ] ), ( Widget.Wide, [ lastFile ] ), ( Widget.Large, [ lastFile ] ) ]
        }
    <|
    Widget.column
        [ Widget.paneBar
            [ Widget.iconButton Widget.NewFileIcon "New file" (Action.Tell (Drafted (Creating File target)))
            , Widget.iconButton Widget.NewFolderIcon "New folder" (Action.Tell (Drafted (Creating Directory target)))
            , Widget.iconButton Widget.CollapseIcon "Collapse folders" (Action.Tell CollapsedAll)
            , Widget.menuOf
                (Maybe.withDefault []
                    (Maybe.map
                        (\path ->
                            [ Widget.menuItem "Rename" (Drafted (Renaming path))
                            , Widget.menuItem "Delete" (AskedDelete path)
                            ]
                                ++ (case model.tree of
                                        Listed listed ->
                                            [ Widget.menuCopy "Copy path" (listed.root ++ "/" ++ path), Widget.menuCopy "Copy relative path" path ]

                                        _ ->
                                            []
                                   )
                        )
                        model.selected
                    )
                    ++ [ Widget.menuItem "Reveal the active file" Revealed ]
                )
            ]
        , outcome
        , case model.tree of
            Waiting ->
                Widget.skeleton 8

            Listed listed ->
                Widget.fileTree
                    { label = "Project"
                    , branches = draft "" ++ Tuple.first (nest 0 listed.entries)
                    , selected = model.selected
                    , naming =
                        Maybe.map
                            (\naming ->
                                case naming of
                                    Renaming path ->
                                        path

                                    Creating _ _ ->
                                        ":new"
                            )
                            model.naming
                    , onSelect = Picked
                    , onFold = Folded
                    , onName = Named
                    , onCancel = Cancelled
                    , onDrag = Dragged
                    , onDrop = Dropped
                    }

            Unlisted reason ->
                Widget.notification Widget.Error "Could not read the project tree" reason
        , Widget.dangerDialog
            { title = "Delete " ++ Maybe.withDefault "" model.deleting
            , open = Maybe.withDefault Widget.Off (Maybe.map (\_ -> Widget.On) model.deleting)
            , body = Widget.text "It moves to the trash in .teaide/trash, where you can take it back."
            , confirm = "Delete"
            , onConfirm = Confirmed
            , onClose = Dismissed
            }
        ]
