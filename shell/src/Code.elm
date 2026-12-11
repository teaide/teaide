module Code exposing (Against(..), Document, Effect(..), Grouping(..), Model, Msg, Order(..), Position, Shown(..), activeDocument, activePath, cursorLine, diagnoses, documentKeys, openPaths, tabCount, answered, closing, empty, grouped, open, openChanges, openCommit, openDocument, opened, ordered, outline, paused, placed, refused, restore, revealed, select, showProblems, step, tabGroups, Groups, docked, tally, tiled, toggleBlame, toggleLayout, unopenable, update, view, workbench)

import Dict exposing (Dict)
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Html.Lazy
import Json.Decode as Decode
import Json.Encode as Encode
import Debugging
import Modal
import Protocol exposing (Command(..))
import Widget
import Ui.Content
import Ui.Notification
import Ui.Products


{-| A line and a column, from 1, the column in characters.
-}
type alias Position =
    { line : Int, column : Int }


{-| A change to a range of a file, as the language server describes it.
-}
type alias Edit =
    { path : String, line : Int, column : Int, endLine : Int, endColumn : Int, newText : String }


{-| A place in a file another one refers to, with the text of its line.
-}
type alias Location =
    { path : String, line : Int, column : Int, text : String }


{-| How bad a problem is, as the language server ranks it.
-}
type Severity
    = Error
    | Warning
    | Note


type alias Problem =
    { line : Int, column : Int, severity : Severity, message : String }


{-| A definition of the outline and the lines it spans.
-}
type alias Symbol =
    { name : String, kind : String, line : Int, column : Int, endLine : Int, depth : Int }


{-| A symbol of the outline with the symbols inside it.
-}
type Nest
    = Nest Symbol (List Nest)


{-| A quick fix or refactoring and the edits it makes, none when only the server could run it.
-}
type alias Action =
    { title : String, kind : String, edits : List Edit }


{-| Where a file's text stands against the disk.
-}
type Saving
    = Clean
    | Dirty
    | Writing
    | Conflicted { version : String, text : String }
    | Reloading


{-| An open file, shared by every tab that shows it: the text it was opened with (the editors' document), the version writes go against, whether it may be edited (a library source of the toolchain may not), and the debugger's marks in it.
-}
type alias Contents =
    { doc : Encode.Value
    , base : String
    , saving : Saving
    , access : Protocol.FileAccess
    , marks : Encode.Value
    }


type Buffer
    = Opening
    | Unopenable String
    | Open Contents


{-| Something the person asked of the focused editor from the command palette.
-}
type Order
    = Save
    | Format
    | ToggleBreakpoint
    | NextOccurrence
    | AllOccurrences
    | CursorAbove
    | CursorBelow
    | MatchingBracket
    | FoldAll
    | AskSelection
    | UnfoldAll
    | TypeDefinition
    | Implementation
    | PeekDefinition
    | PeekReferences
    | ShowCallers
    | ShowCallees
    | ShowSupertypes
    | ShowSubtypes
    | InlayHints
    | SwitchFile


{-| A change to the editor groups.
-}
type Grouping
    = SplitRight
    | SplitDown
    | FocusGroup Int
    | MoveToNext
    | MoveToPrevious


{-| Whether editors show who last changed the current line.
-}
type Blame
    = Shown
    | Hidden


{-| The version of a file a changes tab compares it with.
-}
type Against
    = Head
    | Index


{-| How a changes tab draws the comparison.
-}
type Presentation
    = SideBySide
    | Inline


{-| How the editor drew a comparison: as asked, in one column for a file with one side, or inline in a pane too narrow for two.
-}
type Fit
    = Fits
    | OneSided
    | Narrow


{-| What a tab shows of its file.
-}
type Showing
    = AsText
    | AsChanges Against Presentation Fit
    | AsCommit String
    | AsDocument


{-| What a commit changed in a file, as git_compare reads it for a commit tab.
-}
type Comparison
    = Comparing
    | Compared Encode.Value
    | Uncompared String


{-| A tab of a group, and the requests its editor takes once.
-}
type alias Tab =
    { path : String
    , showing : Showing
    , reveal : Encode.Value
    , command : Encode.Value
    , edits : Encode.Value
    }


{-| A group's tabs and the one it shows.
-}
type Tabs
    = Tabs (List Tab) Tab (List Tab)


type alias Group =
    { id : Int, tabs : Tabs }


{-| How editor groups share the screen.
-}
type Arrangement
    = Beside
    | Below


{-| The editor groups and the focused one, in screen order.
-}
type Workbench
    = Blank
    | Laid { arrangement : Arrangement, before : List Group, focused : Group, after : List Group }


{-| Whether a group is the focused one, or an editor the one its group shows.
-}
type Visibility
    = Visible
    | Concealed


{-| What the side pane shows.
-}
type Pane
    = Outline
    | References
    | Problems
    | Hierarchy


{-| Which way a hierarchy goes from its root.
-}
type Direction
    = Incoming
    | Outgoing
    | Supertypes
    | Subtypes


type alias Item =
    { name : String, kind : String, detail : String, path : String, line : Int, column : Int }


{-| A hierarchy entry and what is known of the entries under it.
-}
type Node
    = Node Item Branches


type Branches
    = Unasked
    | Asking
    | Grown (List Node)


{-| The call or type hierarchy of the side pane; a serial tells a fresh one from answers about an older one.
-}
type Tree
    = Unrooted
    | Unavailable { direction : Direction, problem : String }
    | Rooted { serial : Int, direction : Direction, root : Node }


{-| A modal the Code screen asks something in.
-}
type Dialog
    = Quiet
    | Renaming { from : String, to : String, edits : List Edit }
    | Acting { actions : List Action }


{-| A tool call the Code screen waits for.
-}
type Call
    = Saved { path : String, text : String }
    | Edited String
    | Stepped
    | Expanded Int (List Int)
    | Fetched String


type alias Model =
    { workbench : Workbench
    , buffers : Dict String Buffer
    , comparisons : Dict String Comparison
    , cursors : Dict String Int
    , pane : Pane
    , problems : Dict String (List Problem)
    , symbols : Dict String (List Symbol)
    , references : Maybe { symbol : String, locations : List Location }
    , tree : Tree
    , dialog : Dialog
    , calls : Dict String Call
    , stamp : Int
    , debugging : Debugging.State
    , breakpoints : List Debugging.Breakpoint
    , blame : Blame
    , grabbed : Maybe { group : Int, key : String }
    , revealed : Revealed
    }


{-| The last tab something asked the editor area to show (an open, a jump, a document), by a serial that grows with each ask; a tiled centre places it.
-}
type Revealed
    = Unrevealed
    | Revealed Int String


{-| How a tile of a tiled centre marks its document: nothing, unsaved changes, or read only.
-}
type Shown
    = Plain
    | Unsaved
    | Locked


type Msg
    = Selected Int String
    | Closed Int String
    | Focused Int
    | Dirtied String Saving
    | SaveAsked String String
    | Went String (Maybe Position)
    | Moved Int String Int
    | Diagnosed String (List Problem)
    | Outlined String (List Symbol)
    | Referred String (List Location)
    | Planted Tree
    | Unfolded (List Int)
    | RenameAsked String String (List Edit)
    | ActionsAsked (List Action)
    | Applied (List Edit)
    | Dismissed
    | Switched Pane
    | Presented Int String Presentation
    | Fitted Int String Fit
    | Browsed String
    | Overwrite String
    | Reload String
    | AskedSymbols
    | Stepping Debugging.Move
    | Blaming
    | Arranging Grouping
    | Grabbed Int String
    | Dropped Int (Maybe String)


{-| What the Code screen asks of the rest of the shell.
-}
type Effect
    = Commands (List Command)
    | FindSymbols
    | FindFiles String


empty : Model
empty =
    { workbench = Blank
    , buffers = Dict.empty
    , comparisons = Dict.empty
    , cursors = Dict.empty
    , pane = Outline
    , problems = Dict.empty
    , symbols = Dict.empty
    , references = Nothing
    , tree = Unrooted
    , dialog = Quiet
    , calls = Dict.empty
    , stamp = 0
    , debugging = Debugging.Idle
    , breakpoints = []
    , blame = Hidden
    , grabbed = Nothing
    , revealed = Unrevealed
    }


tabKey : Tab -> String
tabKey tab =
    case tab.showing of
        AsText ->
            tab.path

        AsChanges Head _ _ ->
            "head:" ++ tab.path

        AsChanges Index _ _ ->
            "index:" ++ tab.path

        AsCommit hash ->
            "commit:" ++ hash ++ ":" ++ tab.path

        AsDocument ->
            "doc:" ++ tab.path


tabList : Tabs -> List Tab
tabList (Tabs before current after) =
    before ++ current :: after


groupList : Model -> List Group
groupList model =
    case model.workbench of
        Blank ->
            []

        Laid laid ->
            laid.before ++ laid.focused :: laid.after


tabCount : Model -> Int
tabCount model =
    List.length (List.concatMap (\group -> tabList group.tabs) (groupList model))


openPaths : Model -> List String
openPaths model =
    List.filterMap
        (\tab ->
            case tab.showing of
                AsText ->
                    Just tab.path

                _ ->
                    Nothing
        )
        (List.concatMap (\group -> tabList group.tabs) (groupList model))


activePath : Model -> Maybe String
activePath model =
    case model.workbench of
        Blank ->
            Nothing

        Laid laid ->
            let
                (Tabs _ now _) =
                    laid.focused.tabs
            in
            case now.showing of
                AsDocument ->
                    Nothing

                _ ->
                    Just now.path


activeDocument : Model -> Maybe String
activeDocument model =
    case model.workbench of
        Blank ->
            Nothing

        Laid laid ->
            let
                (Tabs _ now _) =
                    laid.focused.tabs
            in
            case now.showing of
                AsDocument ->
                    Just now.path

                _ ->
                    Nothing


cursorLine : Model -> Maybe Int
cursorLine model =
    case model.workbench of
        Blank ->
            Nothing

        Laid laid ->
            let
                (Tabs _ now _) =
                    laid.focused.tabs
            in
            Dict.get (String.fromInt laid.focused.id ++ "/" ++ tabKey now) model.cursors


documentKeys : Model -> List String
documentKeys model =
    List.filterMap
        (\tab ->
            case tab.showing of
                AsDocument ->
                    Just tab.path

                _ ->
                    Nothing
        )
        (List.concatMap (\group -> tabList group.tabs) (groupList model))


openDocument : String -> Model -> Model
openDocument key model =
    shown (fresh key AsDocument) identity model


{-| The groups of tabs as the person left them: each group's tab keys and the shown one, and the focused group.
-}
type alias Groups =
    { groups : List { tabs : List String, active : String }, focused : Int }


tabGroups : Model -> Groups
tabGroups model =
    case model.workbench of
        Blank ->
            { groups = [], focused = 0 }

        Laid laid ->
            { groups =
                List.map
                    (\group ->
                        let
                            (Tabs _ now _) =
                                group.tabs
                        in
                        { tabs = List.map tabKey (tabList group.tabs), active = tabKey now }
                    )
                    (laid.before ++ laid.focused :: laid.after)
            , focused = List.length laid.before
            }


restore : Groups -> Model -> ( Model, List Command )
restore arranged model =
    let
        tabOf key =
            if String.startsWith "doc:" key then
                Just (fresh (String.dropLeft 4 key) AsDocument)

            else if String.startsWith "head:" key then
                Just (fresh (String.dropLeft 5 key) (AsChanges Head SideBySide Fits))

            else if String.startsWith "index:" key then
                Just (fresh (String.dropLeft 6 key) (AsChanges Index SideBySide Fits))

            else if String.startsWith "commit:" key then
                Nothing

            else
                Just (fresh key AsText)

        groups =
            List.filterMap identity
                (List.indexedMap
                    (\index group ->
                        case List.filterMap tabOf group.tabs of
                            first :: rest ->
                                let
                                    start =
                                        Tabs [] first rest
                                in
                                Just { id = model.stamp + index, tabs = Maybe.withDefault start (picked group.active start) }

                            [] ->
                                Nothing
                    )
                    arranged.groups
                )

        stamped =
            { model | stamp = model.stamp + List.length arranged.groups + 1 }

        laid =
            case ( List.take arranged.focused groups, List.drop arranged.focused groups ) of
                ( before, focused :: after ) ->
                    { stamped | workbench = Laid { arrangement = Beside, before = before, focused = focused, after = after } }

                ( before, [] ) ->
                    case List.reverse before of
                        focused :: earlier ->
                            { stamped | workbench = Laid { arrangement = Beside, before = List.reverse earlier, focused = focused, after = [] } }

                        [] ->
                            stamped

        paths =
            List.foldl
                (\tab found ->
                    case tab.showing of
                        AsDocument ->
                            found

                        _ ->
                            if List.member tab.path found then
                                found

                            else
                                found ++ [ tab.path ]
                )
                []
                (List.concatMap (\group -> tabList group.tabs) groups)
    in
    List.foldl
        (\path ( done, commands ) ->
            let
                ( next, more ) =
                    buffered path done
            in
            ( next, commands ++ more )
        )
        ( laid, [] )
        paths


mapGroups : (Group -> Group) -> Model -> Model
mapGroups change model =
    case model.workbench of
        Blank ->
            model

        Laid laid ->
            { model | workbench = Laid { laid | before = List.map change laid.before, focused = change laid.focused, after = List.map change laid.after } }


mapTabs : (Tab -> Tab) -> Tabs -> Tabs
mapTabs change (Tabs before current after) =
    Tabs (List.map change before) (change current) (List.map change after)


picked : String -> Tabs -> Maybe Tabs
picked key tabs =
    let
        split before rest =
            case rest of
                [] ->
                    Nothing

                tab :: after ->
                    if tabKey tab == key then
                        Just (Tabs (List.reverse before) tab after)

                    else
                        split (tab :: before) after
    in
    split [] (tabList tabs)


dropped : String -> Tabs -> Maybe Tabs
dropped key (Tabs before shown after) =
    if tabKey shown == key then
        case ( after, List.reverse before ) of
            ( next :: rest, _ ) ->
                Just (Tabs before next rest)

            ( [], previous :: earlier ) ->
                Just (Tabs (List.reverse earlier) previous [])

            ( [], [] ) ->
                Nothing

    else
        Just (Tabs (List.filter (\tab -> tabKey tab /= key) before) shown (List.filter (\tab -> tabKey tab /= key) after))


fresh : String -> Showing -> Tab
fresh path showing =
    { path = path, showing = showing, reveal = Encode.null, command = Encode.null, edits = Encode.null }


shown : Tab -> (Tab -> Tab) -> Model -> Model
shown tab change unrevealed =
    let
        key =
            tabKey tab

        model =
            { unrevealed
                | revealed =
                    case unrevealed.revealed of
                        Unrevealed ->
                            Revealed 1 key

                        Revealed serial _ ->
                            Revealed (serial + 1) key
            }
    in
    case model.workbench of
        Blank ->
            { model | workbench = Laid { arrangement = Beside, before = [], focused = { id = model.stamp, tabs = Tabs [] (change tab) [] }, after = [] }, stamp = model.stamp + 1 }

        Laid laid ->
            let
                focused =
                    laid.focused

                tabs =
                    case picked key focused.tabs of
                        Just (Tabs before found after) ->
                            Tabs before (change found) after

                        Nothing ->
                            let
                                (Tabs before now after) =
                                    focused.tabs
                            in
                            Tabs (before ++ [ now ]) (change tab) after
            in
            { model | workbench = Laid { laid | focused = { focused | tabs = tabs } } }


buffered : String -> Model -> ( Model, List Command )
buffered path model =
    if Dict.member path model.buffers then
        ( model, [] )

    else
        ( { model | buffers = Dict.insert path Opening model.buffers }, [ FileOpen { path = path } ] )


open : String -> Maybe Position -> Model -> ( Model, List Command )
open path position model =
    let
        stamped =
            { model | stamp = model.stamp + 1 }

        reveal tab =
            Maybe.withDefault tab
                (Maybe.map
                    (\at -> { tab | reveal = Encode.object [ ( "stamp", Encode.int stamped.stamp ), ( "line", Encode.int at.line ), ( "column", Encode.int at.column ) ] })
                    position
                )
    in
    buffered path (shown (fresh path AsText) reveal stamped)


openChanges : String -> Against -> Model -> ( Model, List Command )
openChanges path against model =
    buffered path (shown (fresh path (AsChanges against SideBySide Fits)) identity model)


openCommit : String -> String -> Model -> ( Model, List Command )
openCommit path hash model =
    let
        tab =
            fresh path (AsCommit hash)

        key =
            tabKey tab

        call =
            "code:commit:" ++ String.fromInt model.stamp

        laid =
            shown tab identity { model | stamp = model.stamp + 1 }
    in
    case Dict.get key model.comparisons of
        Just (Compared _) ->
            ( laid, [] )

        _ ->
            ( { laid | comparisons = Dict.insert key Comparing laid.comparisons, calls = Dict.insert call (Fetched key) laid.calls }
            , [ ToolCall
                    { call = call
                    , integration = "git"
                    , tool = "git_compare"
                    , arguments = Encode.object [ ( "from", Encode.string (hash ++ "^") ), ( "to", Encode.string hash ), ( "path", Encode.string path ) ]
                    }
              ]
            )


opened : { path : String, text : String, version : String, access : Protocol.FileAccess } -> Model -> Model
opened file model =
    let
        contents =
            Open
                { doc = Encode.object [ ( "path", Encode.string file.path ), ( "text", Encode.string file.text ), ( "version", Encode.string file.version ), ( "language", Encode.string "" ) ]
                , base = file.version
                , saving = Clean
                , access = file.access
                , marks = Debugging.marks file.path model.debugging model.breakpoints
                }
    in
    case Dict.get file.path model.buffers of
        Just Opening ->
            { model | buffers = Dict.insert file.path contents model.buffers }

        Just (Open { saving }) ->
            case saving of
                Reloading ->
                    { model | buffers = Dict.insert file.path contents model.buffers }

                _ ->
                    model

        _ ->
            model


unopenable : String -> String -> Model -> Model
unopenable path reason model =
    case Dict.get path model.buffers of
        Just Opening ->
            { model | buffers = Dict.insert path (Unopenable reason) model.buffers }

        _ ->
            model


paused : Debugging.State -> Model -> ( Model, List Command )
paused now model =
    let
        marked =
            remarked { model | debugging = now }

        reached stopped =
            if String.isEmpty stopped.path || String.startsWith "/" stopped.path || String.startsWith "<" stopped.path then
                ( marked, [] )

            else
                open stopped.path (Just { line = stopped.line, column = 1 }) marked
    in
    case ( now, model.debugging ) of
        ( Debugging.Stopped stopped, Debugging.Stopped before ) ->
            if stopped.stop == before.stop && stopped.session == before.session then
                ( marked, [] )

            else
                reached stopped

        ( Debugging.Stopped stopped, _ ) ->
            reached stopped

        _ ->
            ( marked, [] )


placed : List Debugging.Breakpoint -> Model -> Model
placed breakpoints model =
    remarked { model | breakpoints = breakpoints }


remarked : Model -> Model
remarked model =
    { model
        | buffers =
            Dict.map
                (\path buffer ->
                    case buffer of
                        Open contents ->
                            let
                                marks =
                                    Debugging.marks path model.debugging model.breakpoints
                            in
                            if Encode.encode 0 marks == Encode.encode 0 contents.marks then
                                buffer

                            else
                                Open { contents | marks = marks }

                        _ ->
                            buffer
                )
                model.buffers
    }


ordered : Order -> Model -> Model
ordered order model =
    let
        stamped =
            { model | stamp = model.stamp + 1 }

        name =
            case order of
                Save ->
                    "save"

                Format ->
                    "format"

                ToggleBreakpoint ->
                    "breakpoint"

                NextOccurrence ->
                    "nextOccurrence"

                AllOccurrences ->
                    "allOccurrences"

                CursorAbove ->
                    "cursorAbove"

                CursorBelow ->
                    "cursorBelow"

                MatchingBracket ->
                    "matchingBracket"

                FoldAll ->
                    "foldAll"

                AskSelection ->
                    "ask"

                UnfoldAll ->
                    "unfoldAll"

                TypeDefinition ->
                    "typeDefinition"

                Implementation ->
                    "implementation"

                PeekDefinition ->
                    "peekDefinition"

                PeekReferences ->
                    "peekReferences"

                ShowCallers ->
                    "callers"

                ShowCallees ->
                    "callees"

                ShowSupertypes ->
                    "supertypes"

                ShowSubtypes ->
                    "subtypes"

                InlayHints ->
                    "inlayHints"

                SwitchFile ->
                    "switchFile"
    in
    case stamped.workbench of
        Blank ->
            model

        Laid laid ->
            let
                focused =
                    laid.focused

                (Tabs before now after) =
                    focused.tabs
            in
            { stamped | workbench = Laid { laid | focused = { focused | tabs = Tabs before { now | command = Encode.object [ ( "stamp", Encode.int stamped.stamp ), ( "name", Encode.string name ) ] } after } } }


grouped : Grouping -> Model -> Model
grouped grouping model =
    case model.workbench of
        Blank ->
            model

        Laid laid ->
            let
                (Tabs _ now _) =
                    laid.focused.tabs

                copy =
                    fresh now.path now.showing

                split arrangement =
                    { model
                        | workbench = Laid { arrangement = arrangement, before = laid.before ++ [ laid.focused ], focused = { id = model.stamp, tabs = Tabs [] copy [] }, after = laid.after }
                        , stamp = model.stamp + 1
                    }

                source =
                    Maybe.withDefault [] (Maybe.map (\tabs -> [ { id = laid.focused.id, tabs = tabs } ]) (dropped (tabKey now) laid.focused.tabs))

                withTab tab tabs =
                    case picked (tabKey tab) tabs of
                        Just found ->
                            found

                        Nothing ->
                            let
                                (Tabs before shownTab after) =
                                    tabs
                            in
                            Tabs (before ++ [ shownTab ]) tab after
            in
            case grouping of
                SplitRight ->
                    split Beside

                SplitDown ->
                    split Below

                FocusGroup number ->
                    let
                        all =
                            groupList model
                    in
                    if number == List.length all + 1 then
                        split laid.arrangement

                    else
                        case List.drop (number - 1) all of
                            target :: later ->
                                { model | workbench = Laid { laid | before = List.take (number - 1) all, focused = target, after = later } }

                            [] ->
                                model

                MoveToNext ->
                    case ( laid.after, source ) of
                        ( target :: later, _ ) ->
                            { model | workbench = Laid { laid | before = laid.before ++ source, focused = { target | tabs = withTab now target.tabs }, after = later } }

                        ( [], [] ) ->
                            model

                        ( [], _ :: _ ) ->
                            { model
                                | workbench = Laid { laid | before = laid.before ++ source, focused = { id = model.stamp, tabs = Tabs [] now [] }, after = [] }
                                , stamp = model.stamp + 1
                            }

                MoveToPrevious ->
                    case List.reverse laid.before of
                        target :: earlier ->
                            { model | workbench = Laid { laid | before = List.reverse earlier, focused = { target | tabs = withTab now target.tabs }, after = source ++ laid.after } }

                        [] ->
                            model


toggleBlame : Model -> Model
toggleBlame model =
    { model
        | blame =
            case model.blame of
                Shown ->
                    Hidden

                Hidden ->
                    Shown
    }


toggleLayout : Model -> Model
toggleLayout model =
    case model.workbench of
        Blank ->
            model

        Laid laid ->
            let
                focused =
                    laid.focused

                (Tabs before now after) =
                    focused.tabs

                toggled =
                    case now.showing of
                        AsChanges against SideBySide fit ->
                            { now | showing = AsChanges against Inline fit }

                        AsChanges against Inline fit ->
                            { now | showing = AsChanges against SideBySide fit }

                        AsText ->
                            now

                        AsCommit _ ->
                            now

                        AsDocument ->
                            now
            in
            { model | workbench = Laid { laid | focused = { focused | tabs = Tabs before toggled after } } }


showProblems : Model -> Model
showProblems model =
    { model | pane = Problems }


step : Debugging.Move -> Model -> ( Model, List Command )
step move model =
    let
        call =
            "code:step:" ++ String.fromInt model.stamp
    in
    Maybe.withDefault ( model, [] )
        (Maybe.map (\command -> ( { model | stamp = model.stamp + 1, calls = Dict.insert call Stepped model.calls }, [ command ] ))
            (Debugging.move call move model.debugging)
        )


tally : Model -> { errors : Int, warnings : Int, first : Maybe { path : String, line : Int, message : String } }
tally model =
    let
        problems =
            List.concatMap (\( path, found ) -> List.map (Tuple.pair path) found) (Dict.toList model.problems)

        count severity =
            List.length (List.filter (\( _, problem ) -> problem.severity == severity) problems)
    in
    { errors = count Error
    , warnings = count Warning
    , first =
        Maybe.map (\( path, problem ) -> { path = path, line = problem.line, message = problem.message })
            (List.head (List.filter (\( _, problem ) -> problem.severity == Error) problems ++ List.filter (\( _, problem ) -> problem.severity == Warning) problems))
    }


diagnoses : Model -> List { path : String, line : Int, message : String }
diagnoses model =
    List.concatMap (\( path, found ) -> List.map (\problem -> { path = path, line = problem.line, message = problem.message }) found) (Dict.toList model.problems)


outline : Model -> List { name : String, kind : String, path : String, line : Int, column : Int }
outline model =
    Maybe.withDefault []
        (Maybe.map
            (\path -> List.map (\symbol -> { name = symbol.name, kind = symbol.kind, path = path, line = symbol.line, column = symbol.column }) (Maybe.withDefault [] (Dict.get path model.symbols)))
            (activePath model)
        )


item : Decode.Decoder Item
item =
    Decode.map6 Item
        (Decode.field "name" Decode.string)
        (Decode.oneOf [ Decode.field "kind" Decode.string, Decode.succeed "" ])
        (Decode.oneOf [ Decode.field "detail" Decode.string, Decode.succeed "" ])
        (Decode.field "path" Decode.string)
        (Decode.field "line" Decode.int)
        (Decode.field "column" Decode.int)


branches : Direction -> Decode.Decoder (List Node)
branches direction =
    Decode.field
        (case direction of
            Incoming ->
                "calls"

            Outgoing ->
                "calls"

            Supertypes ->
                "types"

            Subtypes ->
                "types"
        )
        (Decode.list (Decode.map (\found -> Node found Unasked) item))


grafted : List Int -> Branches -> Node -> Node
grafted trail grown (Node at below) =
    case ( trail, below ) of
        ( [], _ ) ->
            Node at grown

        ( index :: rest, Grown nodes ) ->
            Node at (Grown (List.indexedMap (\position node -> if position == index then grafted rest grown node else node) nodes))

        ( _ :: _, _ ) ->
            Node at below


answered : String -> Decode.Value -> Model -> Maybe Model
answered call result model =
    Maybe.map
        (\waited ->
            let
                settled =
                    { model | calls = Dict.remove call model.calls }
            in
            case waited of
                Saved saved ->
                    case Decode.decodeValue (Decode.field "version" Decode.string) result of
                        Ok version ->
                            revised saved.path (\contents -> { contents | base = version, saving = Clean }) settled

                        Err _ ->
                            settled

                Edited _ ->
                    settled

                Stepped ->
                    settled

                Fetched key ->
                    { settled | comparisons = Dict.insert key (Compared result) settled.comparisons }

                Expanded serial trail ->
                    case settled.tree of
                        Rooted rooted ->
                            if rooted.serial == serial then
                                { settled | tree = Rooted { rooted | root = grafted trail (Grown (Result.withDefault [] (Decode.decodeValue (branches rooted.direction) result))) rooted.root } }

                            else
                                settled

                        _ ->
                            settled
        )
        (Dict.get call model.calls)


refused : String -> Protocol.Problem -> Model -> Maybe Model
refused call problem model =
    Maybe.map
        (\waited ->
            let
                settled =
                    { model | calls = Dict.remove call model.calls }
            in
            case ( waited, problem ) of
                ( Saved saved, Protocol.VersionConflict conflict ) ->
                    revised saved.path (\contents -> { contents | saving = Conflicted { version = conflict.version, text = saved.text } }) settled

                ( Saved saved, _ ) ->
                    revised saved.path (\contents -> { contents | saving = Dirty }) settled

                ( Edited _, _ ) ->
                    settled

                ( Stepped, _ ) ->
                    settled

                ( Fetched key, _ ) ->
                    { settled | comparisons = Dict.insert key (Uncompared
                                (case problem of
                                    Protocol.ToolFailed failed ->
                                        failed.report

                                    _ ->
                                        "unreadable"
                                )
                            ) settled.comparisons }

                ( Expanded serial trail, _ ) ->
                    case settled.tree of
                        Rooted rooted ->
                            if rooted.serial == serial then
                                { settled | tree = Rooted { rooted | root = grafted trail (Grown []) rooted.root } }

                            else
                                settled

                        _ ->
                            settled
        )
        (Dict.get call model.calls)


reshown : Int -> String -> (Against -> Presentation -> Fit -> Showing) -> Model -> Model
reshown group key showing =
    mapGroups
        (\found ->
            if found.id == group then
                { found
                    | tabs =
                        mapTabs
                            (\tab ->
                                case ( tabKey tab == key, tab.showing ) of
                                    ( True, AsChanges against presentation fit ) ->
                                        { tab | showing = showing against presentation fit }

                                    _ ->
                                        tab
                            )
                            found.tabs
                }

            else
                found
        )


update : Msg -> Model -> ( Model, Effect )
update msg model =
    case msg of
        Selected group key ->
            ( focus group (mapGroups (\found -> if found.id == group then { found | tabs = Maybe.withDefault found.tabs (picked key found.tabs) } else found) model), Commands [] )

        Closed group key ->
            let
                closed =
                    case model.workbench of
                        Blank ->
                            model

                        Laid laid ->
                            let
                                after found =
                                    Maybe.map (\tabs -> { found | tabs = tabs }) (if found.id == group then dropped key found.tabs else Just found.tabs)

                                before =
                                    List.filterMap after laid.before

                                later =
                                    List.filterMap after laid.after
                            in
                            case ( after laid.focused, List.reverse before, later ) of
                                ( Just focused, _, _ ) ->
                                    { model | workbench = Laid { laid | before = before, focused = focused, after = later } }

                                ( Nothing, _, next :: rest ) ->
                                    { model | workbench = Laid { laid | before = before, focused = next, after = rest } }

                                ( Nothing, previous :: earlier, [] ) ->
                                    { model | workbench = Laid { laid | before = List.reverse earlier, focused = previous, after = [] } }

                                ( Nothing, [], [] ) ->
                                    { model | workbench = Blank }

                kept =
                    List.map .path (List.concatMap (\found -> tabList found.tabs) (groupList closed))

                keys =
                    List.map tabKey (List.concatMap (\found -> tabList found.tabs) (groupList closed))

                still path _ =
                    List.member path kept
            in
            ( { closed | comparisons = Dict.filter (\key _ -> List.member key keys) closed.comparisons, buffers = Dict.filter still closed.buffers, problems = Dict.filter still closed.problems, symbols = Dict.filter still closed.symbols }, Commands [] )

        Focused group ->
            ( focus group model, Commands [] )

        Grabbed group key ->
            ( { model | grabbed = Just { group = group, key = key } }, Commands [] )

        Dropped target before ->
            ( Maybe.withDefault { model | grabbed = Nothing } (Maybe.map (\grabbed -> moved grabbed target before { model | grabbed = Nothing }) model.grabbed), Commands [] )

        Dirtied path saving ->
            ( revised path
                (\contents ->
                    case ( contents.saving, saving ) of
                        ( Writing, Dirty ) ->
                            contents

                        ( Conflicted _, Dirty ) ->
                            contents

                        ( Dirty, Dirty ) ->
                            contents

                        ( Clean, Clean ) ->
                            contents

                        _ ->
                            { contents | saving = saving }
                )
                model
            , Commands []
            )

        SaveAsked path text ->
            case Dict.get path model.buffers of
                Just (Open contents) ->
                    write path text contents.base { model | stamp = model.stamp + 1 }

                _ ->
                    ( model, Commands [] )

        Went path position ->
            Tuple.mapSecond Commands (open path position model)

        Moved group key line ->
            ( { model | cursors = Dict.insert (String.fromInt group ++ "/" ++ key) line model.cursors }, Commands [] )

        Diagnosed path problems ->
            ( { model | problems = Dict.insert path problems model.problems }, Commands [] )

        Outlined path symbols ->
            ( { model | symbols = Dict.insert path symbols model.symbols }, Commands [] )

        Referred symbol locations ->
            ( { model | references = Just { symbol = symbol, locations = locations }, pane = References }, Commands [] )

        Planted tree ->
            ( { model
                | tree =
                    case tree of
                        Rooted rooted ->
                            Rooted { rooted | serial = model.stamp }

                        _ ->
                            tree
                , stamp = model.stamp + 1
                , pane = Hierarchy
              }
            , Commands []
            )

        Unfolded trail ->
            let
                nodeAt path ((Node _ below) as node) =
                    case ( path, below ) of
                        ( [], _ ) ->
                            Just node

                        ( index :: rest, Grown nodes ) ->
                            Maybe.andThen (nodeAt rest) (List.head (List.drop index nodes))

                        ( _ :: _, _ ) ->
                            Nothing
            in
            case model.tree of
                Rooted rooted ->
                    case nodeAt trail rooted.root of
                        Just (Node at Unasked) ->
                            let
                                call =
                                    "code:tree:" ++ String.fromInt model.stamp
                            in
                            ( { model
                                | tree = Rooted { rooted | root = grafted trail Asking rooted.root }
                                , calls = Dict.insert call (Expanded rooted.serial trail) model.calls
                                , stamp = model.stamp + 1
                              }
                            , Commands
                                [ ToolCall
                                    { call = call
                                    , integration = "lsp"
                                    , tool =
                                        case rooted.direction of
                                            Incoming ->
                                                "lsp_call_hierarchy"

                                            Outgoing ->
                                                "lsp_call_hierarchy"

                                            Supertypes ->
                                                "lsp_type_hierarchy"

                                            Subtypes ->
                                                "lsp_type_hierarchy"
                                    , arguments =
                                        Encode.object
                                            [ ( "path", Encode.string at.path )
                                            , ( "line", Encode.int at.line )
                                            , ( "column", Encode.int at.column )
                                            , ( "direction"
                                              , Encode.string
                                                    (case rooted.direction of
                                                        Incoming ->
                                                            "incoming"

                                                        Outgoing ->
                                                            "outgoing"

                                                        Supertypes ->
                                                            "supertypes"

                                                        Subtypes ->
                                                            "subtypes"
                                                    )
                                              )
                                            ]
                                    }
                                ]
                            )

                        _ ->
                            ( model, Commands [] )

                _ ->
                    ( model, Commands [] )

        RenameAsked from to edits ->
            ( { model | dialog = Renaming { from = from, to = to, edits = edits } }, Commands [] )

        ActionsAsked actions ->
            ( { model | dialog = Acting { actions = actions } }, Commands [] )

        Applied edits ->
            let
                paths =
                    List.foldr
                        (\edit found ->
                            if List.member edit.path found then
                                found

                            else
                                edit.path :: found
                        )
                        []
                        edits

                start =
                    { model | dialog = Quiet, stamp = model.stamp + 1 }

                encoded edit =
                    Encode.object
                        [ ( "line", Encode.int edit.line )
                        , ( "column", Encode.int edit.column )
                        , ( "endLine", Encode.int edit.endLine )
                        , ( "endColumn", Encode.int edit.endColumn )
                        , ( "newText", Encode.string edit.newText )
                        ]

                owner path =
                    List.head
                        (List.filter
                            (\found ->
                                case found.showing of
                                    AsCommit _ ->
                                        False

                                    AsDocument ->
                                        False

                                    _ ->
                                        found.path == path
                            )
                            (List.concatMap (\group -> tabList group.tabs) (groupList model))
                        )
            in
            Tuple.mapSecond Commands
                (List.foldl
                    (\path ( now, sent ) ->
                        let
                            mine =
                                Encode.list encoded (List.filter (\edit -> edit.path == path) edits)
                        in
                        case ( Dict.get path now.buffers, owner path ) of
                            ( Just (Open _), Just tab ) ->
                                ( mapGroups (\group -> { group | tabs = mapTabs (\found -> if tabKey found == tabKey tab then { found | edits = Encode.object [ ( "stamp", Encode.int now.stamp ), ( "edits", mine ) ] } else found) group.tabs }) now, sent )

                            _ ->
                                let
                                    call =
                                        "code:" ++ String.fromInt now.stamp ++ ":" ++ path
                                in
                                ( { now | calls = Dict.insert call (Edited path) now.calls }
                                , sent ++ [ ToolCall { call = call, integration = "workspace", tool = "edit_file", arguments = Encode.object [ ( "path", Encode.string path ), ( "edits", mine ) ] } ]
                                )
                    )
                    ( start, [] )
                    paths
                )

        Dismissed ->
            ( { model | dialog = Quiet }, Commands [] )

        Switched pane ->
            ( { model | pane = pane }, Commands [] )

        Presented group key presentation ->
            ( reshown group key (\against _ fit -> AsChanges against presentation fit) model, Commands [] )

        Fitted group key fit ->
            ( reshown group key (\against presentation _ -> AsChanges against presentation fit) model, Commands [] )

        Browsed folder ->
            ( model, FindFiles folder )

        Overwrite path ->
            case Dict.get path model.buffers of
                Just (Open contents) ->
                    case contents.saving of
                        Conflicted conflict ->
                            write path conflict.text conflict.version { model | stamp = model.stamp + 1 }

                        _ ->
                            ( model, Commands [] )

                _ ->
                    ( model, Commands [] )

        Reload path ->
            ( revised path (\contents -> { contents | saving = Reloading }) model, Commands [ FileOpen { path = path } ] )

        AskedSymbols ->
            ( model, FindSymbols )

        Stepping move ->
            Tuple.mapSecond Commands (step move model)

        Blaming ->
            ( toggleBlame model, Commands [] )

        Arranging grouping ->
            ( grouped grouping model, Commands [] )


moved : { group : Int, key : String } -> Int -> Maybe String -> Model -> Model
moved grabbed target before model =
    case model.workbench of
        Blank ->
            model

        Laid laid ->
            let
                all =
                    laid.before ++ laid.focused :: laid.after

                carried =
                    List.head (List.filter (\tab -> tabKey tab == grabbed.key) (List.concatMap (\group -> if group.id == grabbed.group then tabList group.tabs else []) all))

                placed tab group =
                    let
                        rest =
                            List.filter (\other -> tabKey other /= grabbed.key) (tabList group.tabs)

                        ( earlier, later ) =
                            case before of
                                Just key ->
                                    let
                                        index =
                                            Maybe.withDefault (List.length rest) (List.head (List.filterMap (\( at, other ) -> if tabKey other == key then Just at else Nothing) (List.indexedMap Tuple.pair rest)))
                                    in
                                    ( List.take index rest, List.drop index rest )

                                Nothing ->
                                    ( rest, [] )
                    in
                    { group | tabs = Tabs earlier tab later }

                lifted group =
                    if group.id == grabbed.group && group.id /= target then
                        Maybe.map (\tabs -> { group | tabs = tabs }) (dropped grabbed.key group.tabs)

                    else
                        Just group

                regrouped tab =
                    List.filterMap
                        (\group ->
                            Maybe.map
                                (\kept ->
                                    if kept.id == target then
                                        placed tab kept

                                    else
                                        kept
                                )
                                (lifted group)
                        )
                        all
            in
            case ( carried, List.any (\group -> group.id == target) all ) of
                ( Just tab, True ) ->
                    let
                        after =
                            regrouped tab

                        index =
                            Maybe.withDefault 0 (List.head (List.filterMap (\( at, group ) -> if group.id == target then Just at else Nothing) (List.indexedMap Tuple.pair after)))
                    in
                    case List.drop index after of
                        focused :: later ->
                            { model | workbench = Laid { laid | before = List.take index after, focused = focused, after = later } }

                        [] ->
                            model

                _ ->
                    model


focus : Int -> Model -> Model
focus group model =
    case model.workbench of
        Blank ->
            model

        Laid laid ->
            let
                split before rest =
                    case rest of
                        [] ->
                            model

                        found :: after ->
                            if found.id == group then
                                { model | workbench = Laid { laid | before = List.reverse before, focused = found, after = after } }

                            else
                                split (found :: before) after
            in
            if laid.focused.id == group then
                model

            else
                split [] (laid.before ++ laid.focused :: laid.after)


write : String -> String -> String -> Model -> ( Model, Effect )
write path text base model =
    let
        call =
            "code:" ++ String.fromInt model.stamp ++ ":" ++ path
    in
    ( revised path (\contents -> { contents | saving = Writing }) { model | calls = Dict.insert call (Saved { path = path, text = text }) model.calls }
    , Commands
        [ ToolCall
            { call = call
            , integration = "workspace"
            , tool = "write_file"
            , arguments = Encode.object [ ( "path", Encode.string path ), ( "text", Encode.string text ), ( "base", Encode.string base ) ]
            }
        ]
    )


revised : String -> (Contents -> Contents) -> Model -> Model
revised path change model =
    case Dict.get path model.buffers of
        Just (Open contents) ->
            { model | buffers = Dict.insert path (Open (change contents)) model.buffers }

        _ ->
            model


lastPart : String -> String
lastPart path =
    Maybe.withDefault path (List.head (List.reverse (String.split "/" path)))


{-| A tab a program contributes beside the files: its title, its icon, and what it shows.
-}
type alias Document msg =
    { title : String, icon : String, body : Html msg }


counted : Int -> String -> String
counted number word =
    String.fromInt number
        ++ " "
        ++ word
        ++ (if number == 1 then
                ""

            else
                "s"
           )


view : Model -> Html Msg
view model =
    let
        counts =
            tally model

        tags =
            List.filterMap
                (\( state, number, word ) ->
                    if number == 0 then
                        Nothing

                    else
                        Just (Widget.statusTag state (counted number word))
                )
                [ ( Widget.Failed, counts.errors, "error" ), ( Widget.NeedsYou, counts.warnings, "warning" ) ]
                ++ (case model.debugging of
                        Debugging.Stopped stopped ->
                            [ Widget.statusTag Widget.NeedsYou ("Paused at " ++ stopped.path ++ ":" ++ String.fromInt stopped.line) ]

                        Debugging.Running _ ->
                            [ Widget.statusTag Widget.Running "Debugging" ]

                        Debugging.Idle ->
                            []
                   )

        action name label msg =
            Html.node "cds-button" [ attribute "kind" "ghost", attribute "size" "md", id name, Html.Events.onClick msg ] [ Html.text label ]

        debugActions =
            case model.debugging of
                Debugging.Stopped _ ->
                    [ action "code-continue" "Continue" (Stepping Debugging.Continue)
                    , action "code-step-over" "Step over" (Stepping Debugging.StepOver)
                    , action "code-step-in" "Step into" (Stepping Debugging.StepIn)
                    , action "code-step-out" "Step out" (Stepping Debugging.StepOut)
                    , action "code-stop" "Stop" (Stepping Debugging.Stop)
                    ]

                Debugging.Running _ ->
                    [ action "code-pause" "Pause" (Stepping Debugging.Pause), action "code-stop" "Stop" (Stepping Debugging.Stop) ]

                Debugging.Idle ->
                    []
    in
    Html.div [ class "code" ]
        [ Widget.pageHeader
            { title = "Code"
            , description = Maybe.withDefault "Files you open from the finder (Space), widgets and the language server." (activePath model)
            , aside = tags
            , actions =
                debugActions
                    ++ [ action "code-blame"
                            (case model.blame of
                                Shown ->
                                    "Hide blame"

                                Hidden ->
                                    "Show blame"
                            )
                            Blaming
                       , action "code-symbols" "Go to symbol" AskedSymbols
                       ]
            }
        , case model.workbench of
            Blank ->
                Html.div [ class "board-empty" ]
                    [ Html.node "clabs-empty-state"
                        [ Ui.Products.emptyTitle "Open a file"
                        , attribute "subtitle" "Press Space to find a file, pick one in the Explorer widget, or follow a link from a widget. ⌘T finds a symbol."
                        , attribute "kind" "noData"
                        , attribute "size" "lg"
                        ]
                        []
                    ]

            Laid laid ->
                Html.div [ class "code-main" ]
                    [ Html.div [ class "code-body" ]
                        [ Tuple.first (groups identity Dict.empty model InPlace laid)
                        , Html.Lazy.lazy7 side EveryPane model.pane (activePath model) model.symbols model.references model.problems model.tree
                        ]
                    ]
        , dialogs model
        ]


workbench : (Msg -> msg) -> Dict String (Document msg) -> Model -> { area : Html msg, surfaces : List ( String, Html msg ) }
workbench wrap documents model =
    let
        laidOut =
            case model.workbench of
                Blank ->
                    Nothing

                Laid laid ->
                    Just ( laid, groups wrap documents model Slotted laid )
    in
    { area =
        Html.div [ class "code wb-editors" ]
            [ case laidOut of
                Nothing ->
                    Html.div [ class "wb-watermark" ]
                        [ Html.div [ class "wb-watermark-list" ]
                            (List.map
                                (\( name, keys ) ->
                                    Html.div [ class "wb-watermark-row" ]
                                        [ Html.span [ class "cds--type-body-compact-01" ] [ Html.text name ]
                                        , Html.span [ class "wb-keys" ] (List.map (\key -> Html.kbd [ class "wb-key cds--type-label-01" ] [ Html.text key ]) keys)
                                        ]
                                )
                                [ ( "Give the agents a goal", [ "⌘", "I" ] ), ( "Find a file", [ "⌘", "P" ] ), ( "Run a command", [ "⇧", "⌘", "P" ] ), ( "Find in files", [ "⇧", "⌘", "F" ] ), ( "Go to a symbol", [ "⌘", "T" ] ) ]
                            )
                        ]

                Just ( _, ( area, _ ) ) ->
                    Html.div [ class "code-body wb-code-body" ]
                        (area
                            :: (case model.pane of
                                    References ->
                                        [ Html.map wrap (Html.Lazy.lazy7 side LookupPanes model.pane (activePath model) model.symbols model.references model.problems model.tree) ]

                                    Hierarchy ->
                                        [ Html.map wrap (Html.Lazy.lazy7 side LookupPanes model.pane (activePath model) model.symbols model.references model.problems model.tree) ]

                                    _ ->
                                        []
                               )
                        )
            , Html.map wrap (dialogs model)
            ]
    , surfaces = Maybe.withDefault [] (Maybe.map (\( _, ( _, surfaces ) ) -> surfaces) laidOut)
    }


{-| Whether a group draws its editors in place (the Code screen) or leaves slots for the compositor's surface layer (a workspace pack), where each tab's editor is a surface keyed by its tab (the first group that shows a tab owns its plain key), so a tab moved to another group keeps its editor; in a tiled centre every tab is a surface a tile may show, none hidden by its group.
-}
type Editing
    = InPlace
    | Slotted
    | Tiling


groups : (Msg -> msg) -> Dict String (Document msg) -> Model -> Editing -> { arrangement : Arrangement, before : List Group, focused : Group, after : List Group } -> ( Html msg, List ( String, Html msg ) )
groups wrap documents model editing laid =
    let
        all =
            laid.before ++ laid.focused :: laid.after

        surfaceOf group tab =
            if List.any (\other -> other.id < group.id && List.any (\found -> tabKey found == tabKey tab) (tabList other.tabs)) all then
                "tab:" ++ tabKey tab ++ "@" ++ String.fromInt group.id

            else
                "tab:" ++ tabKey tab

        tabBody group now tab =
            let
                visible =
                    case ( editing, tabKey tab == tabKey now ) of
                        ( Tiling, _ ) ->
                            Visible

                        ( _, True ) ->
                            Visible

                        ( _, False ) ->
                            Concealed

                hiding =
                    case visible of
                        Visible ->
                            []

                        Concealed ->
                            [ attribute "hidden" "" ]
            in
            case tab.showing of
                AsDocument ->
                    Html.div ([ class "code-editor wb-document", attribute "data-key" (tabKey tab) ] ++ hiding)
                        [ Maybe.withDefault (Widget.view (Widget.Skeleton 6)) (Maybe.map .body (Dict.get tab.path documents)) ]

                AsCommit hash ->
                    Html.map wrap
                        (Html.div
                            ([ class "code-editor", attribute "data-path" tab.path, attribute "data-key" (tabKey tab) ] ++ hiding)
                            [ Html.div [ class "code-diff-bar" ]
                                [ Html.span [ class "cds--type-label-01 tone-muted" ] [ Html.text ("What commit " ++ String.left 7 hash ++ " changed in this file (its parent ↔ the commit).") ]
                                , Html.node "cds-button" [ attribute "kind" "ghost", attribute "size" "sm", class "code-diff-open", Html.Events.onClick (Went tab.path Nothing) ] [ Html.text "Open file" ]
                                ]
                            , case Dict.get (tabKey tab) model.comparisons of
                                Just (Compared doc) ->
                                    Html.node "x-diff" [ class "code-editor-surface code-commit", property "doc" doc ] []

                                Just (Uncompared reason) ->
                                    Html.node "cds-inline-notification"
                                        [ attribute "kind" "error", attribute "low-contrast" "", attribute "hide-close-button" "", attribute "subtitle" reason ]
                                        [ Ui.Notification.title "The commit could not be read" ]

                                _ ->
                                    Widget.view (Widget.Skeleton 12)
                            ]
                        )

                _ ->
                    Html.map wrap (Html.Lazy.lazy5 editor model.blame visible group.id tab (Maybe.withDefault Opening (Dict.get tab.path model.buffers)))

        surfaces =
            List.concat
                (List.indexedMap
                    (\index group ->
                        let
                            (Tabs _ now _) =
                                group.tabs
                        in
                        List.map
                            (\tab ->
                                ( surfaceOf group tab
                                , Html.div
                                    [ class "wb-surface wb-editor-surface"
                                    , attribute "data-surface" (surfaceOf group tab)
                                    , attribute "data-group" (String.fromInt (index + 1))
                                    , Html.Events.on "focusin" (Decode.succeed (wrap (Focused group.id)))
                                    , Html.Events.on "mousedown" (Decode.succeed (wrap (Focused group.id)))
                                    ]
                                    [ tabBody group now tab ]
                                )
                            )
                            (tabList group.tabs)
                    )
                    all
                )

        groupView visibility number group =
            let
                (Tabs _ now _) =
                    group.tabs

                tabs =
                    tabList group.tabs

                names =
                    List.map (\tab -> lastPart tab.path) tabs

                label tab =
                    case tab.showing of
                        AsDocument ->
                            Maybe.withDefault tab.path (Maybe.map .title (Dict.get tab.path documents))

                        _ ->
                            fileLabel tab

                fileLabel tab =
                    (if List.length (List.filter (\name -> name == lastPart tab.path) names) > 1 then
                        lastPart tab.path ++ " · " ++ String.join "/" (List.reverse (List.drop 1 (List.reverse (String.split "/" tab.path))))

                     else
                        lastPart tab.path
                    )
                        ++ (case tab.showing of
                                AsText ->
                                    ""

                                AsChanges Head _ _ ->
                                    " ↔ HEAD"

                                AsChanges Index _ _ ->
                                    " ↔ Index"

                                AsCommit hash ->
                                    " @ " ++ String.left 7 hash

                                AsDocument ->
                                    ""
                           )

                crumbs =
                    case now.showing of
                        AsDocument ->
                            Html.text ""

                        _ ->
                            fileCrumbs

                fileCrumbs =
                    let
                        folders =
                            List.reverse (List.drop 1 (List.reverse (String.split "/" now.path)))

                        line =
                            Maybe.withDefault 0 (Dict.get (String.fromInt group.id ++ "/" ++ tabKey now) model.cursors)

                        enclosing =
                            List.foldl
                                (\symbol chain ->
                                    if symbol.line <= line && line <= symbol.endLine && symbol.depth == List.length chain then
                                        chain ++ [ symbol ]

                                    else
                                        chain
                                )
                                []
                                (Maybe.withDefault [] (Dict.get now.path model.symbols))

                        link text msg attributes =
                            Html.node "cds-breadcrumb-item"
                                []
                                [ Html.node "cds-breadcrumb-link" (attribute "href" "#" :: Html.Events.preventDefaultOn "click" (Decode.succeed ( msg, True )) :: attributes) [ Html.text text ] ]
                    in
                    Html.node "cds-layer" []
                        [ Html.node "cds-contained-list"
                            [ attribute "kind" "on-page", attribute "size" "sm" ]
                            [ Html.node "cds-breadcrumb"
                                [ class "code-crumbs", attribute "slot" "label", attribute "size" "sm", attribute "no-trailing-slash" "" ]
                                (List.indexedMap (\index folder -> link folder (Browsed (String.join "/" (List.take (index + 1) folders) ++ "/")) [ class "code-crumb-folder" ]) folders
                                    ++ Html.node "cds-breadcrumb-item" [] [ Html.node "cds-breadcrumb-link" [ attribute "is-currentpage" "", class "code-crumb-file" ] [ Html.text (lastPart now.path) ] ]
                                    :: List.map (\symbol -> link symbol.name (Went now.path (Just { line = symbol.line, column = symbol.column })) [ class "code-crumb-symbol", attribute "data-line" (String.fromInt symbol.line) ]) enclosing
                                )
                            , Html.node "cds-icon-button"
                                [ attribute "slot" "action", attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom-right", Html.Events.onClick (Arranging SplitRight) ]
                                [ Widget.icon "split-screen" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text "Split the editor right" ] ]
                            ]
                        ]
            in
            Html.section
                [ class
                    (case visibility of
                        Visible ->
                            "code-group code-group-focused"

                        Concealed ->
                            "code-group"
                    )
                , attribute "data-group" (String.fromInt number)
                , Html.Events.on "focusin" (Decode.succeed (wrap (Focused group.id)))
                , Html.Events.on "mousedown" (Decode.succeed (wrap (Focused group.id)))
                ]
                [ Html.map wrap
                    (Html.Keyed.node "cds-tabs"
                        ([ class "code-tabs"
                         , attribute "type" "contained"
                         , attribute "size" "sm"
                         , attribute "value" (tabKey now)
                         , attribute "dismissable" ""
                         , attribute "data-tab-strip" (String.fromInt group.id)
                         , Html.Events.on "cds-tabs-selected" (Decode.map (Selected group.id) (Decode.at [ "detail", "item", "value" ] Decode.string))
                         , Html.Events.preventDefaultOn "cds-tab-beingclosed" (Decode.map (\key -> ( Closed group.id key, True )) (Decode.at [ "target", "value" ] Decode.string))
                         , Html.Events.on "tab-drop" (Decode.map (Dropped group.id) (Decode.at [ "detail", "before" ] (Decode.nullable Decode.string)))
                         ]
                            ++ (case visibility of
                                    Visible ->
                                        [ id "code-tabs" ]

                                    Concealed ->
                                        []
                               )
                        )
                        (List.map
                            (\tab ->
                                ( tabKey tab
                                , Html.node "cds-tab"
                                    [ attribute "value" (tabKey tab)
                                    , attribute "data-path" tab.path
                                    , attribute "data-tab-key" (tabKey tab)
                                    , attribute "draggable" "true"
                                    , Html.Events.on "dragstart" (Decode.succeed (Grabbed group.id (tabKey tab)))
                                    ]
                                    (case ( tab.showing, Dict.get tab.path model.buffers ) of
                                        ( AsDocument, _ ) ->
                                            [ Widget.icon (Maybe.withDefault "document" (Maybe.map .icon (Dict.get tab.path documents))) [ class "code-dirty" ], Ui.Content.shortName { key = "tab-" ++ tabKey tab, label = label tab } ]

                                        ( _, Just (Open contents) ) ->
                                            case ( contents.access, contents.saving ) of
                                                ( Protocol.ReadOnly, _ ) ->
                                                    [ Widget.icon "view" [ class "code-dirty", attribute "aria-label" "Read only" ], Html.text (label tab) ]

                                                ( Protocol.Writable, Clean ) ->
                                                    let
                                                        ends suffixes =
                                                            List.any (\suffix -> String.endsWith suffix tab.path) suffixes

                                                        glyph =
                                                            if ends [ ".ts", ".tsx", ".js", ".mjs", ".jsx" ] then
                                                                "script"

                                                            else if ends [ ".ml", ".mli", ".elm" ] then
                                                                "code"

                                                            else if ends [ ".prisma", ".sql" ] then
                                                                "data--base"

                                                            else if ends [ ".json", "/dune", "dune-project" ] then
                                                                "settings"

                                                            else
                                                                "document"
                                                    in
                                                    [ Widget.icon glyph [ class "code-file-icon" ], Html.text (label tab) ]

                                                _ ->
                                                    [ Widget.icon "circle--filled" [ class "code-dirty", attribute "aria-label" "Unsaved" ], Html.text (label tab) ]

                                        _ ->
                                            [ Html.text (label tab) ]
                                    )
                                )
                            )
                            tabs
                        )
                    )
                , Html.map wrap crumbs
                , Html.Keyed.node "div"
                    [ class "code-editors" ]
                    (List.map
                        (\tab ->
                            ( tabKey tab
                            , case editing of
                                InPlace ->
                                    tabBody group now tab

                                Tiling ->
                                    Html.text ""

                                Slotted ->
                                    Html.node "x-slot"
                                        (attribute "surface" (surfaceOf group tab)
                                            :: class "wb-slot"
                                            :: (if tabKey tab == tabKey now then
                                                    []

                                                else
                                                    [ attribute "hidden" "" ]
                                               )
                                        )
                                        []
                            )
                        )
                        tabs
                    )
                ]
    in
    ( Html.Keyed.node "div"
        [ class
            (case laid.arrangement of
                Beside ->
                    "code-groups code-groups-beside"

                Below ->
                    "code-groups code-groups-below"
            )
        ]
        (List.indexedMap
            (\index found ->
                ( String.fromInt found.id
                , groupView
                    (if found.id == laid.focused.id then
                        Visible

                     else
                        Concealed
                    )
                    (index + 1)
                    found
                )
            )
            all
        )
    , case editing of
        InPlace ->
            []

        Slotted ->
            surfaces

        Tiling ->
            surfaces
    )


tiled : (Msg -> msg) -> Dict String (Document msg) -> Model -> { surfaces : List ( String, Html msg ), tiles : String -> Maybe { title : String, icon : String, detail : String, shown : Shown } }
tiled wrap documents model =
    let
        tabs =
            List.concatMap (\group -> tabList group.tabs) (groupList model)
    in
    { surfaces =
        case model.workbench of
            Blank ->
                []

            Laid laid ->
                Tuple.second (groups wrap documents model Tiling laid)
    , tiles =
        \key ->
            Maybe.map
                (\tab ->
                    let
                        folders =
                            String.join "/" (List.reverse (List.drop 1 (List.reverse (String.split "/" tab.path))))
                    in
                    case tab.showing of
                        AsDocument ->
                            { title = Maybe.withDefault tab.path (Maybe.map .title (Dict.get tab.path documents)), icon = Maybe.withDefault "document" (Maybe.map .icon (Dict.get tab.path documents)), detail = "", shown = Plain }

                        _ ->
                            { title =
                                lastPart tab.path
                                    ++ (case tab.showing of
                                            AsChanges Head _ _ ->
                                                " ↔ HEAD"

                                            AsChanges Index _ _ ->
                                                " ↔ Index"

                                            AsCommit hash ->
                                                " @ " ++ String.left 7 hash

                                            _ ->
                                                ""
                                       )
                            , icon = "document"
                            , detail = folders
                            , shown =
                                case Dict.get tab.path model.buffers of
                                    Just (Open contents) ->
                                        case ( contents.access, contents.saving ) of
                                            ( Protocol.ReadOnly, _ ) ->
                                                Locked

                                            ( Protocol.Writable, Clean ) ->
                                                Plain

                                            _ ->
                                                Unsaved

                                    _ ->
                                        Plain
                            }
                )
                (List.head (List.filter (\tab -> "tab:" ++ tabKey tab == key) tabs))
    }


revealed : Model -> Maybe ( Int, String )
revealed model =
    case model.revealed of
        Unrevealed ->
            Nothing

        Revealed serial key ->
            Just ( serial, key )


select : String -> Model -> Model
select key model =
    Maybe.withDefault model
        (Maybe.map
            (\group -> focus group.id (mapGroups (\found -> if found.id == group.id then { found | tabs = Maybe.withDefault found.tabs (picked key found.tabs) } else found) model))
            (List.head (List.filter (\group -> List.any (\tab -> tabKey tab == key) (tabList group.tabs)) (groupList model)))
        )


closing : String -> Model -> Maybe Msg
closing key model =
    Maybe.map (\group -> Closed group.id key) (List.head (List.filter (\group -> List.any (\tab -> tabKey tab == key) (tabList group.tabs)) (groupList model)))


dialogs : Model -> Html Msg
dialogs model =
    case model.dialog of
        Quiet ->
            Html.text ""

        Renaming renaming ->
            let
                files =
                    List.foldr
                        (\edit found ->
                            if List.member edit.path found then
                                found

                            else
                                edit.path :: found
                        )
                        []
                        renaming.edits
            in
            Modal.view { name = "code-rename", label = "Rename", heading = "Rename " ++ renaming.from ++ " to " ++ renaming.to, size = Modal.Medium, close = Dismissed }
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                    [ Html.p [ class "cds--type-body-compact-01" ]
                        [ Html.text (counted (List.length renaming.edits) "edit" ++ " in " ++ counted (List.length files) "file" ++ ". Open files change in their editors; the others are written now.") ]
                    , Html.node "cds-contained-list"
                        [ attribute "label" "Files", attribute "size" "sm", class "code-rename-files" ]
                        (List.map
                            (\path ->
                                Html.node "cds-contained-list-item"
                                    []
                                    [ Html.span [ class "cds--type-code-01" ] [ Html.text path ]
                                    , Html.span [ class "cds--type-label-01 tone-muted" ] [ Html.text (" · " ++ counted (List.length (List.filter (\edit -> edit.path == path) renaming.edits)) "edit") ]
                                    ]
                            )
                            files
                        )
                    ]
                ]
                [ Html.node "cds-modal-footer-button" [ attribute "kind" "secondary", Html.Events.onClick Dismissed ] [ Html.text "Cancel" ]
                , Html.node "cds-modal-footer-button" [ attribute "kind" "primary", id "code-rename-apply", Html.Events.onClick (Applied renaming.edits) ] [ Html.text "Apply" ]
                ]

        Acting acting ->
            Modal.view { name = "code-actions", label = "Code actions", heading = "Quick fixes and refactorings", size = Modal.Medium, close = Dismissed }
                [ if List.isEmpty acting.actions then
                    Html.node "clabs-empty-state" [ Ui.Products.emptyTitle "No code actions here", attribute "subtitle" "Move the cursor to a problem or a name and try again.", attribute "kind" "noData", attribute "size" "sm" ] []

                  else
                    Html.node "cds-contained-list"
                        [ attribute "label" "Actions", attribute "size" "sm" ]
                        (List.map
                            (\found ->
                                if List.isEmpty found.edits then
                                    Html.node "cds-contained-list-item" [ attribute "disabled" "" ] [ Html.text found.title ]

                                else
                                    Html.node "cds-contained-list-item" [ attribute "clickable" "", Html.Events.onClick (Applied found.edits) ] [ Html.text found.title ]
                            )
                            acting.actions
                        )
                ]
                [ Html.node "cds-modal-footer-button" [ attribute "kind" "secondary", Html.Events.onClick Dismissed ] [ Html.text "Close" ] ]


editor : Blame -> Visibility -> Int -> Tab -> Buffer -> Html Msg
editor blame visibility group tab buffer =
    let
        edited =
            Decode.map6 Edit
                (Decode.field "path" Decode.string)
                (Decode.field "line" Decode.int)
                (Decode.field "column" Decode.int)
                (Decode.field "endLine" Decode.int)
                (Decode.field "endColumn" Decode.int)
                (Decode.field "newText" Decode.string)

        direction name =
            case name of
                "incoming" ->
                    Decode.succeed Incoming

                "outgoing" ->
                    Decode.succeed Outgoing

                "supertypes" ->
                    Decode.succeed Supertypes

                "subtypes" ->
                    Decode.succeed Subtypes

                other ->
                    Decode.fail other

        switch value name =
            Html.node "cds-content-switcher-item" [ attribute "value" value ] [ Html.text name ]
    in
    Html.div
        ((class "code-editor" :: attribute "data-path" tab.path :: attribute "data-key" (tabKey tab) :: [])
            ++ (case visibility of
                    Visible ->
                        []

                    Concealed ->
                        [ attribute "hidden" "" ]
               )
        )
        (case buffer of
            Opening ->
                [ Widget.view (Widget.Skeleton 12) ]

            Unopenable reason ->
                [ Html.node "cds-inline-notification"
                    [ attribute "kind" "error", attribute "low-contrast" "", attribute "hide-close-button" "", attribute "subtitle" reason ]
                    [ Ui.Notification.title "The file did not open" ]
                ]

            Open contents ->
                [ case contents.saving of
                    Conflicted conflict ->
                        Html.node "cds-actionable-notification"
                            [ attribute "kind" "warning"
                            , attribute "low-contrast" ""
                            , attribute "inline" ""
                            , attribute "hide-close-button" ""
                            , attribute "subtitle" ("Someone wrote " ++ tab.path ++ " after you opened it (now " ++ String.left 8 conflict.version ++ "). Overwrite it with your text, or reload and lose your edits.")
                            , class "code-conflict"
                            ]
                            [ Ui.Notification.title "The file changed on disk"
                            , Html.node "cds-actionable-notification-button" [ attribute "slot" "action", Html.Events.onClick (Overwrite tab.path) ] [ Html.text "Overwrite" ]
                            , Html.node "cds-button" [ attribute "slot" "action", attribute "kind" "ghost", attribute "size" "sm", Html.Events.onClick (Reload tab.path) ] [ Html.text "Reload" ]
                            ]

                    _ ->
                        Html.text ""
                , case tab.showing of
                    AsText ->
                        Html.text ""

                    AsCommit _ ->
                        Html.text ""

                    AsDocument ->
                        Html.text ""

                    AsChanges against presentation fit ->
                        Html.div [ class "code-diff-bar" ]
                            [ Html.span [ class "cds--type-label-01 tone-muted" ]
                                [ Html.text
                                    (case against of
                                        Head ->
                                            "Changes since the last commit (HEAD ↔ working tree). F7 and ⇧F7 move between changes."

                                        Index ->
                                            "Changes not staged yet (index ↔ working tree). F7 and ⇧F7 move between changes."
                                    )
                                ]
                            , Html.node "cds-content-switcher"
                                ([ attribute "size" "sm"
                                 , attribute "low-contrast" ""
                                 , class "code-diff-layout"
                                 , attribute "value"
                                    (case ( fit, presentation ) of
                                        ( Fits, SideBySide ) ->
                                            "split"

                                        _ ->
                                            "inline"
                                    )
                                 ]
                                    ++ (case fit of
                                            Fits ->
                                                [ attribute "data-fit" "fits" ]

                                            OneSided ->
                                                [ attribute "data-fit" "one-sided", attribute "aria-description" "Shown inline: an added or deleted file has only one side." ]

                                            Narrow ->
                                                [ attribute "data-fit" "narrow", attribute "aria-description" "Shown inline: this pane is narrower than 720 px, too narrow for two columns." ]
                                       )
                                    ++ [ Html.Events.on "cds-content-switcher-selected"
                                            (Decode.at [ "detail", "item", "value" ] Decode.string
                                                |> Decode.andThen
                                                    (\value ->
                                                        case value of
                                                            "split" ->
                                                                Decode.succeed (Presented group (tabKey tab) SideBySide)

                                                            "inline" ->
                                                                Decode.succeed (Presented group (tabKey tab) Inline)

                                                            _ ->
                                                                Decode.fail value
                                                    )
                                            )
                                       ]
                                )
                                (case fit of
                                    Fits ->
                                        [ switch "split" "Side by side", switch "inline" "Inline" ]

                                    _ ->
                                        [ Html.node "cds-content-switcher-item" [ attribute "value" "split", attribute "disabled" "" ] [ Html.text "Side by side" ], switch "inline" "Inline" ]
                                )
                            , Html.node "cds-button" [ attribute "kind" "ghost", attribute "size" "sm", class "code-diff-open", Html.Events.onClick (Went tab.path Nothing) ] [ Html.text "Open file" ]
                            ]
                , Html.node "x-editor"
                    [ class "code-editor-surface"
                    , property "doc" contents.doc
                    , property "mode"
                        (Encode.string
                            (case contents.access of
                                Protocol.Writable ->
                                    "edit"

                                Protocol.ReadOnly ->
                                    "read"
                            )
                        )
                    , property "assist" (Encode.string "language")
                    , property "base" (Encode.string contents.base)
                    , property "reveal" tab.reveal
                    , property "edits" tab.edits
                    , property "command" tab.command
                    , property "debug" contents.marks
                    , property "diff"
                        (case tab.showing of
                            AsText ->
                                Encode.null

                            AsCommit _ ->
                                Encode.null

                            AsDocument ->
                                Encode.null

                            AsChanges against presentation _ ->
                                Encode.object
                                    [ ( "against"
                                      , Encode.string
                                            (case against of
                                                Head ->
                                                    "head"

                                                Index ->
                                                    "index"
                                            )
                                      )
                                    , ( "layout"
                                      , Encode.string
                                            (case presentation of
                                                SideBySide ->
                                                    "split"

                                                Inline ->
                                                    "inline"
                                            )
                                      )
                                    ]
                        )
                    , property "blame"
                        (Encode.string
                            (case blame of
                                Shown ->
                                    "on"

                                Hidden ->
                                    "off"
                            )
                        )
                    , Html.Events.on "editor-compared"
                        (Decode.field "detail" Decode.string
                            |> Decode.map
                                (\drawn ->
                                    Fitted group
                                        (tabKey tab)
                                        (case drawn of
                                            "unified" ->
                                                OneSided

                                            "narrow" ->
                                                Narrow

                                            _ ->
                                                Fits
                                        )
                                )
                        )
                    , Html.Events.on "editor-reload" (Decode.succeed (Reload tab.path))
                    , Html.Events.on "editor-step"
                        (Decode.field "detail" Decode.string
                            |> Decode.andThen
                                (\move ->
                                    case move of
                                        "continue" ->
                                            Decode.succeed (Stepping Debugging.Continue)

                                        "over" ->
                                            Decode.succeed (Stepping Debugging.StepOver)

                                        "in" ->
                                            Decode.succeed (Stepping Debugging.StepIn)

                                        "out" ->
                                            Decode.succeed (Stepping Debugging.StepOut)

                                        "pause" ->
                                            Decode.succeed (Stepping Debugging.Pause)

                                        "stop" ->
                                            Decode.succeed (Stepping Debugging.Stop)

                                        other ->
                                            Decode.fail other
                                )
                        )
                    , Html.Events.on "editor-dirty"
                        (Decode.map
                            (\dirt ->
                                Dirtied tab.path
                                    (if dirt == "dirty" then
                                        Dirty

                                     else
                                        Clean
                                    )
                            )
                            (Decode.field "detail" Decode.string)
                        )
                    , Html.Events.on "editor-cursor"
                        (Decode.field "detail" Decode.string
                            |> Decode.andThen (\text -> Maybe.withDefault (Decode.fail text) (Maybe.map (\line -> Decode.succeed (Moved group (tabKey tab) line)) (String.toInt text)))
                        )
                    , Html.Events.on "editor-save" (Decode.map (SaveAsked tab.path) (Decode.field "detail" Decode.string))
                    , Html.Events.on "editor-open"
                        (Decode.map3 (\path line column -> Went path (Just { line = line, column = column }))
                            (Decode.at [ "detail", "path" ] Decode.string)
                            (Decode.at [ "detail", "line" ] Decode.int)
                            (Decode.at [ "detail", "column" ] Decode.int)
                        )
                    , Html.Events.on "editor-problems"
                        (Decode.map (Diagnosed tab.path)
                            (Decode.at [ "detail", "items" ]
                                (Decode.list
                                    (Decode.map4 Problem
                                        (Decode.field "line" Decode.int)
                                        (Decode.field "column" Decode.int)
                                        (Decode.map
                                            (\severity ->
                                                case severity of
                                                    "error" ->
                                                        Error

                                                    "warning" ->
                                                        Warning

                                                    _ ->
                                                        Note
                                            )
                                            (Decode.field "severity" Decode.string)
                                        )
                                        (Decode.field "message" Decode.string)
                                    )
                                )
                            )
                        )
                    , Html.Events.on "editor-symbols"
                        (Decode.map (Outlined tab.path)
                            (Decode.at [ "detail", "symbols" ]
                                (Decode.list
                                    (Decode.map6 Symbol
                                        (Decode.field "name" Decode.string)
                                        (Decode.field "kind" Decode.string)
                                        (Decode.field "line" Decode.int)
                                        (Decode.field "column" Decode.int)
                                        (Decode.oneOf [ Decode.field "endLine" Decode.int, Decode.field "line" Decode.int ])
                                        (Decode.field "depth" Decode.int)
                                    )
                                )
                            )
                        )
                    , Html.Events.on "editor-references"
                        (Decode.map2 Referred
                            (Decode.at [ "detail", "symbol" ] Decode.string)
                            (Decode.at [ "detail", "locations" ]
                                (Decode.list
                                    (Decode.map4 Location
                                        (Decode.field "path" Decode.string)
                                        (Decode.field "line" Decode.int)
                                        (Decode.field "column" Decode.int)
                                        (Decode.oneOf [ Decode.field "text" Decode.string, Decode.succeed "" ])
                                    )
                                )
                            )
                        )
                    , Html.Events.on "editor-hierarchy"
                        (Decode.at [ "detail", "direction" ] Decode.string
                            |> Decode.andThen direction
                            |> Decode.andThen
                                (\going ->
                                    Decode.map Planted
                                        (Decode.oneOf
                                            [ Decode.at [ "detail", "result" ]
                                                (Decode.map2 (\root below -> Rooted { serial = 0, direction = going, root = Node root (Grown below) })
                                                    (Decode.field "item" item)
                                                    (branches going)
                                                )
                                            , Decode.at [ "detail", "result", "item" ] (Decode.null (Unavailable { direction = going, problem = "nothing_here" }))
                                            , Decode.map (\problem -> Unavailable { direction = going, problem = problem }) (Decode.at [ "detail", "problem" ] Decode.string)
                                            ]
                                        )
                                )
                        )
                    , Html.Events.on "editor-rename"
                        (Decode.map3 RenameAsked
                            (Decode.at [ "detail", "from" ] Decode.string)
                            (Decode.at [ "detail", "to" ] Decode.string)
                            (Decode.at [ "detail", "edits" ] (Decode.list edited))
                        )
                    , Html.Events.on "editor-actions"
                        (Decode.map ActionsAsked
                            (Decode.at [ "detail", "actions" ]
                                (Decode.list
                                    (Decode.map3 Action
                                        (Decode.field "title" Decode.string)
                                        (Decode.field "kind" Decode.string)
                                        (Decode.oneOf [ Decode.field "edits" (Decode.list edited), Decode.succeed [] ])
                                    )
                                )
                            )
                        )
                    , Html.Events.on "editor-command" (Decode.succeed AskedSymbols)
                    , Html.Events.on "editor-arrange"
                        (Decode.field "detail" Decode.string
                            |> Decode.andThen
                                (\towards ->
                                    case towards of
                                        "next" ->
                                            Decode.succeed (Arranging MoveToNext)

                                        "previous" ->
                                            Decode.succeed (Arranging MoveToPrevious)

                                        other ->
                                            Decode.fail other
                                )
                        )
                    ]
                    []
                ]
        )


place : String -> Int -> Int -> Msg
place path line column =
    Went path (Just { line = line, column = column })


whole : String -> Decode.Decoder Int
whole text =
    Maybe.withDefault (Decode.fail text) (Maybe.map Decode.succeed (String.toInt text))


quiet : String -> Html Msg
quiet text =
    Html.p [ class "cds--type-helper-text-01 tone-muted code-side-empty" ] [ Html.text text ]


outlined : Maybe String -> Dict String (List Symbol) -> Html Msg
outlined active symbols =
    let
        here =
            Maybe.withDefault "" active

        nested depth items =
            case items of
                [] ->
                    ( [], [] )

                first :: rest ->
                    if first.depth < depth then
                        ( [], items )

                    else
                        let
                            ( children, after ) =
                                nested (depth + 1) rest

                            ( siblings, remaining ) =
                                nested depth after
                        in
                        ( Nest first children :: siblings, remaining )

        node (Nest symbol children) =
            ( symbol.name ++ ":" ++ String.fromInt symbol.line
            , Html.Keyed.node "cds-tree-node"
                ([ attribute "label" symbol.name, attribute "data-line" (String.fromInt symbol.line), attribute "data-column" (String.fromInt symbol.column) ]
                    ++ (if List.isEmpty children then
                            []

                        else
                            [ attribute "is-expanded" "" ]
                       )
                )
                (List.map node children)
            )
    in
    case Maybe.withDefault [] (Dict.get here symbols) of
        [] ->
            quiet "The outline of the open file appears here."

        found ->
            Html.Keyed.node "cds-tree-view"
                [ attribute "label" "Outline"
                , attribute "hide-label" ""
                , attribute "size" "xs"
                , id "code-outline"
                , Html.Events.on "click"
                    (Decode.map2 (\line column -> place here line column)
                        (Decode.at [ "target", "dataset", "line" ] (Decode.string |> Decode.andThen whole))
                        (Decode.at [ "target", "dataset", "column" ] (Decode.string |> Decode.andThen whole))
                    )
                ]
                (List.map node (Tuple.first (nested 0 found)))


listed : Dict String (List Problem) -> Html Msg
listed problems =
    case List.concatMap (\( path, items ) -> List.map (\found -> ( path, found )) items) (Dict.toList problems) of
        [] ->
            quiet "No problems in the open files."

        found ->
            Html.node "cds-contained-list"
                [ attribute "label" ("Problems · " ++ String.fromInt (List.length found)), attribute "size" "sm", id "code-problems", class "code-problems" ]
                (List.map
                    (\( path, problem ) ->
                        Html.node "cds-contained-list-item"
                            [ attribute "clickable" "", Html.Events.onClick (place path problem.line problem.column) ]
                            [ Widget.icon
                                (case problem.severity of
                                    Error ->
                                        "error--filled"

                                    Warning ->
                                        "warning--alt--filled"

                                    Note ->
                                        "information"
                                )
                                [ attribute "slot" "icon"
                                , class
                                    (case problem.severity of
                                        Error ->
                                            "tone-danger"

                                        Warning ->
                                            "tone-attention"

                                        Note ->
                                            "tone-muted"
                                    )
                                ]
                            , Html.div [ class "code-problem" ]
                                [ Html.div [ class "cds--type-body-compact-01 code-problem-message" ] [ Html.text problem.message ]
                                , Html.div [ class "cds--type-label-01 tone-muted code-problem-place" ] [ Html.text (path ++ ":" ++ String.fromInt problem.line ++ ":" ++ String.fromInt problem.column) ]
                                ]
                            ]
                    )
                    found
                )


docked : (Msg -> msg) -> Model -> { outline : Html msg, problems : Html msg }
docked wrap model =
    { outline = Html.map wrap (Html.div [ class "code-docked code-docked-outline" ] [ Html.Lazy.lazy2 outlined (activePath model) model.symbols ])
    , problems = Html.map wrap (Html.div [ class "code-docked code-docked-problems" ] [ Html.Lazy.lazy listed model.problems ])
    }


{-| Which panes the side pane offers: all four beside the Code screen's editors, or in a workspace pack only the answers to a lookup (references, a hierarchy), the outline and the problems being views of the pack's docks.
-}
type Panes
    = EveryPane
    | LookupPanes


side : Panes -> Pane -> Maybe String -> Dict String (List Symbol) -> Maybe { symbol : String, locations : List Location } -> Dict String (List Problem) -> Tree -> Html Msg
side panes pane active symbols references problems tree =
    let
        switch value name =
            Html.node "cds-content-switcher-item" [ attribute "value" value ] [ Html.text name ]

        branch trail (Node at below) =
            let
                value =
                    String.join "." (List.map String.fromInt trail)
            in
            ( value
            , Html.Keyed.node "cds-tree-node"
                ([ attribute "label" (at.name ++ "  " ++ lastPart at.path ++ ":" ++ String.fromInt at.line)
                 , attribute "data-trail" value
                 , attribute "data-path" at.path
                 , attribute "data-line" (String.fromInt at.line)
                 , attribute "data-column" (String.fromInt at.column)
                 ]
                    ++ (case below of
                            Grown (_ :: _) ->
                                [ attribute "is-expanded" "" ]

                            _ ->
                                []
                       )
                )
                (case below of
                    Unasked ->
                        [ ( value ++ ":more", Html.node "cds-tree-node" [ attribute "label" "…", attribute "disabled" "" ] [] ) ]

                    Asking ->
                        [ ( value ++ ":asking", Html.node "cds-tree-node" [ attribute "label" "Asking the language server…", attribute "disabled" "" ] [] ) ]

                    Grown nodes ->
                        List.indexedMap (\index child -> branch (trail ++ [ index ]) child) nodes
                )
            )
    in
    Html.div [ class "code-side", id "code-side" ]
        [ Html.div [ class "code-side-head" ]
            [ Html.node "cds-content-switcher"
                [ attribute "size" "sm"
                , attribute "low-contrast" ""
                , attribute "value"
                    (case pane of
                        Outline ->
                            "outline"

                        References ->
                            "references"

                        Problems ->
                            "problems"

                        Hierarchy ->
                            "hierarchy"
                    )
                , Html.Events.on "cds-content-switcher-selected"
                    (Decode.at [ "detail", "item", "value" ] Decode.string
                        |> Decode.andThen
                            (\value ->
                                case value of
                                    "outline" ->
                                        Decode.succeed (Switched Outline)

                                    "references" ->
                                        Decode.succeed (Switched References)

                                    "problems" ->
                                        Decode.succeed (Switched Problems)

                                    "hierarchy" ->
                                        Decode.succeed (Switched Hierarchy)

                                    _ ->
                                        Decode.fail value
                            )
                    )
                ]
                (case panes of
                    EveryPane ->
                        [ switch "outline" "Outline", switch "references" "References", switch "problems" "Problems", switch "hierarchy" "Hierarchy" ]

                    LookupPanes ->
                        [ switch "references" "References", switch "hierarchy" "Hierarchy" ]
                )
            , case panes of
                EveryPane ->
                    Html.text ""

                LookupPanes ->
                    Html.node "cds-icon-button"
                        [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom-right", attribute "id" "code-side-close", class "code-side-close", Html.Events.onClick (Switched Outline) ]
                        [ Widget.icon "close" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text "Close" ] ]
            ]
        , case pane of
            Outline ->
                outlined active symbols

            References ->
                case references of
                    Nothing ->
                        quiet "Shift+F12 on a name lists where it is used."

                    Just found ->
                        Html.node "cds-contained-list"
                            [ attribute "label" ("References to " ++ found.symbol ++ " · " ++ String.fromInt (List.length found.locations)), attribute "size" "sm", id "code-references" ]
                            (List.map
                                (\location ->
                                    Html.node "cds-contained-list-item"
                                        [ attribute "clickable" "", Html.Events.onClick (place location.path location.line location.column) ]
                                        [ Html.div [ class "cds--type-label-01 tone-muted" ] [ Html.text (location.path ++ ":" ++ String.fromInt location.line) ]
                                        , Html.div [ class "cds--type-code-01 code-line" ] [ Html.text (String.trim location.text) ]
                                        ]
                                )
                                found.locations
                            )

            Problems ->
                listed problems

            Hierarchy ->
                let
                    heading direction =
                        case direction of
                            Incoming ->
                                "Callers"

                            Outgoing ->
                                "Calls"

                            Supertypes ->
                                "Supertypes"

                            Subtypes ->
                                "Subtypes"
                in
                case tree of
                    Unrooted ->
                        quiet "⇧⌥H on a function shows who calls it; the palette also has its calls, and the supertypes and subtypes of a type."

                    Unavailable unavailable ->
                        Html.node "cds-inline-notification"
                            [ id "code-hierarchy-problem"
                            , attribute "kind" "info"
                            , attribute "low-contrast" ""
                            , attribute "hide-close-button" ""
                            , attribute "subtitle"
                                (case unavailable.problem of
                                    "unsupported" ->
                                        "The language server of this file cannot show this hierarchy."

                                    "nothing_here" ->
                                        "Nothing at the cursor has this hierarchy."

                                    other ->
                                        "The language server did not answer (" ++ other ++ ")."
                                )
                            ]
                            [ Ui.Notification.title (heading unavailable.direction) ]

                    Rooted rooted ->
                        let
                            (Node at _) =
                                rooted.root
                        in
                        Html.div [ class "cds--stack-vertical cds--stack-scale-3" ]
                            [ Html.p [ class "cds--type-label-01 tone-muted" ] [ Html.text (heading rooted.direction ++ " of " ++ at.name) ]
                            , Html.Keyed.node "cds-tree-view"
                                [ attribute "label" (heading rooted.direction)
                                , attribute "hide-label" ""
                                , attribute "size" "xs"
                                , id "code-hierarchy"
                                , Html.Events.on "cds-tree-node-toggled"
                                    (Decode.map2 Tuple.pair (Decode.at [ "target", "dataset", "trail" ] Decode.string) (Decode.at [ "detail", "expanded" ] Decode.bool)
                                        |> Decode.andThen
                                            (\( value, expanded ) ->
                                                if expanded then
                                                    Decode.succeed (Unfolded (List.filterMap String.toInt (String.split "." value)))

                                                else
                                                    Decode.fail value
                                            )
                                    )
                                , Html.Events.on "cds-tree-node-selected"
                                    (Decode.map3 place
                                        (Decode.at [ "target", "dataset", "path" ] Decode.string)
                                        (Decode.at [ "target", "dataset", "line" ] (Decode.string |> Decode.andThen whole))
                                        (Decode.at [ "target", "dataset", "column" ] (Decode.string |> Decode.andThen whole))
                                    )
                                ]
                                [ branch [] rooted.root ]
                            ]
        ]
