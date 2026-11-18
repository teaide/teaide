module Explorer exposing (main)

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
type Action
    = Create Kind String
    | Rename String String
    | Delete String


{-| A refusal of the workspace: its code and text.
-}
type alias Problem =
    { code : String, text : String }


{-| The last action and how it ended.
-}
type Outcome
    = Quiet
    | Working Action
    | Declined Action Problem
    | Opening String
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
    | Draft Draft
    | AskDelete String
    | Confirmed
    | Dismissed
    | Reveal
    | CollapseAll
    | Ran Action (Result String Decode.Value)
    | Refreshed (Result String Decode.Value)
    | Answered String (Result String Decode.Value)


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
            \_ ->
                Sub.batch
                    [ Workspace.directoryTreeFeed (Encode.object []) GotTree
                    , Git.gitStatusFeed (Encode.object []) GotStatus
                    , Teaide.activeFileFeed GotActive
                    ]
        }


parent : String -> String
parent path =
    String.join "/" (List.reverse (List.drop 1 (List.reverse (String.split "/" path))))


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        entries =
            case model.tree of
                Listed listed ->
                    listed.entries

                _ ->
                    []

        kindOf path =
            Maybe.map .kind (List.head (List.filter (\entry -> entry.path == path) entries))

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
            Live.attempt (Answered path) (Teaide.openFile (Encode.object [ ( "path", Encode.string path ) ]))

        run action =
            let
                path =
                    Encode.string

                task =
                    case action of
                        Create File target ->
                            Workspace.createFile (Encode.object [ ( "path", path target ) ])

                        Create Directory target ->
                            Workspace.createDirectory (Encode.object [ ( "path", path target ) ])

                        Rename from to ->
                            Workspace.renamePath (Encode.object [ ( "from", path from ), ( "to", path to ) ])

                        Delete target ->
                            Workspace.deletePath (Encode.object [ ( "path", path target ) ])
            in
            ( { model | outcome = Working action, naming = Nothing, deleting = Nothing, dragging = Nothing }, Live.attempt (Ran action) task )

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
            case kindOf path of
                Just Directory ->
                    path

                _ ->
                    parent path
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
                    Decode.map2 (\root found -> Listed { root = root, entries = found })
                        (Decode.oneOf [ Decode.field "root" Decode.string, Decode.succeed "" ])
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
            case Decode.decodeValue (Decode.oneOf [ Decode.null Waiting, listed ]) value of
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
                ( Maybe.withDefault { model | active = active } (Maybe.map (\path -> { model | active = active, selected = Just path, expanded = opened path }) active), Cmd.none )

        Picked path ->
            case kindOf path of
                Just File ->
                    ( { model | selected = Just path, outcome = Opening path }, open path )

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

        Draft (Creating kind folder) ->
            ( { model
                | naming = Just (Creating kind folder)
                , expanded =
                    if String.isEmpty folder then
                        model.expanded

                    else
                        folder :: model.expanded
              }
            , Cmd.none
            )

        Draft draft ->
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
            case model.dragging of
                Just from ->
                    if from == folder || parent from == folder || String.startsWith (from ++ "/") folder then
                        ( { model | dragging = Nothing }, Cmd.none )

                    else
                        run (Rename from (inside folder (basename from)))

                Nothing ->
                    ( model, Cmd.none )

        AskDelete path ->
            ( { model | deleting = Just path }, Cmd.none )

        Confirmed ->
            Maybe.withDefault ( model, Cmd.none ) (Maybe.map (\path -> run (Delete path)) model.deleting)

        Dismissed ->
            ( { model | deleting = Nothing }, Cmd.none )

        Reveal ->
            ( Maybe.withDefault model (Maybe.map (\path -> { model | selected = Just path, expanded = opened path }) model.active), Cmd.none )

        CollapseAll ->
            ( { model | expanded = [] }, Cmd.none )

        Ran action (Ok _) ->
            let
                settled =
                    { model | outcome = Quiet }

                refresh =
                    Live.attempt Refreshed (Workspace.directoryTree (Encode.object []))
            in
            case action of
                Create File path ->
                    ( { settled | selected = Just path, expanded = opened path, outcome = Opening path }, Cmd.batch [ refresh, open path ] )

                Create Directory path ->
                    ( { settled | selected = Just path, expanded = opened path }, refresh )

                Rename from to ->
                    ( { settled
                        | selected = Just to
                        , expanded =
                            List.map
                                (\folder ->
                                    if folder == from then
                                        to

                                    else
                                        folder
                                )
                                (opened to)
                      }
                    , refresh
                    )

                Delete _ ->
                    ( { settled | selected = Nothing }, refresh )

        Ran action (Err why) ->
            ( { model | outcome = Declined action (problem why) }, Cmd.none )

        Refreshed result ->
            Result.withDefault ( model, Cmd.none ) (Result.map (\value -> update (GotTree value) model) result)

        Answered path (Ok _) ->
            ( { model
                | outcome =
                    if model.outcome == Opening path then
                        Quiet

                    else
                        model.outcome
              }
            , Cmd.none
            )

        Answered path (Err why) ->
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
                                        Widget.iconBranch Widget.FolderIcon (fold entry.path) entry.path entry.name (draft entry.path ++ children)

                                    File ->
                                        Widget.file entry.path entry.name
                        in
                        ( Widget.changed (changeOf entry) branch :: siblings, remaining )

                [] ->
                    ( [], [] )

        naming =
            Maybe.map
                (\draftNow ->
                    case draftNow of
                        Renaming path ->
                            path

                        Creating _ _ ->
                            ":new"
                )
                model.naming

        selectedKind =
            case model.tree of
                Listed listed ->
                    Maybe.andThen (\path -> Maybe.map .kind (List.head (List.filter (\entry -> entry.path == path) listed.entries))) model.selected

                _ ->
                    Nothing

        target =
            case ( model.selected, selectedKind ) of
                ( Just path, Just Directory ) ->
                    path

                ( Just path, Just File ) ->
                    parent path

                _ ->
                    ""

        actions =
            Widget.line
                ([ Widget.tonedButton Widget.Muted "New file" (Draft (Creating File target))
                 , Widget.tonedButton Widget.Muted "New folder" (Draft (Creating Directory target))
                 , Widget.menu
                    (Maybe.withDefault [] (Maybe.map (\path -> [ ( "Rename", Draft (Renaming path) ), ( "Delete", AskDelete path ) ]) model.selected)
                        ++ [ ( "Reveal active file", Reveal ), ( "Collapse all", CollapseAll ) ]
                    )
                 ]
                    ++ (case ( model.tree, model.selected ) of
                            ( Listed listed, Just path ) ->
                                [ Widget.copy "Copy path" (listed.root ++ "/" ++ path), Widget.copy "Copy relative path" path ]

                            _ ->
                                []
                       )
                )

        tree =
            case model.tree of
                Waiting ->
                    Widget.skeleton 6

                Listed listed ->
                    Widget.fileTree
                        { label = "Project"
                        , branches = draft "" ++ Tuple.first (nest 0 listed.entries)
                        , selected = model.selected
                        , naming = naming
                        , onSelect = Picked
                        , onFold = Folded
                        , onName = Named
                        , onCancel = Cancelled
                        , onDrag = Dragged
                        , onDrop = Dropped
                        }

                Unlisted reason ->
                    Widget.notification Widget.Error "Could not read the project tree" reason

        described action =
            case action of
                Create File path ->
                    "Create " ++ path

                Create Directory path ->
                    "Create the folder " ++ path

                Rename from to ->
                    "Move " ++ from ++ " to " ++ to

                Delete path ->
                    "Delete " ++ path

        status =
            case model.outcome of
                Quiet ->
                    Widget.muted "Pick a file to open it in Code; drag entries onto folders to move them"

                Working action ->
                    Widget.loading Widget.Active (described action)

                Declined action problem ->
                    Widget.notification Widget.Error
                        (if problem.code == "exists" then
                            "Already exists"

                         else
                            "Could not " ++ String.toLower (described action)
                        )
                        problem.text

                Opening path ->
                    Widget.loading Widget.Active ("Opening " ++ path)

                Unopened path problem ->
                    Widget.notification Widget.Error ("Could not open " ++ path) problem.text
    in
    Widget.panel "Explorer"
        [ actions
        , status
        , tree
        , Widget.dangerDialog
            { title = "Delete " ++ Maybe.withDefault "" model.deleting
            , open = Maybe.withDefault Widget.Off (Maybe.map (\_ -> Widget.On) model.deleting)
            , body = Widget.text "It moves to the trash in .teaide/trash, where you can take it back."
            , confirm = "Delete"
            , onConfirm = Confirmed
            , onClose = Dismissed
            }
        ]
