module Code exposing (Against(..), Document, Effect(..), Grouping(..), Model, Msg, Order(..), Position, Shown(..), activeDocument, activePath, closed, cursorLine, diagnoses, documentKeys, openPaths, answered, empty, grouped, open, openChanges, openCommit, openDocument, opened, ordered, outline, paused, placed, refused, restore, revealed, step, tabGroups, Groups, docked, tally, tiled, toggleBlame, toggleLayout, unopenable, update)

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
    = Focused Int
    | Dirtied String Saving
    | SaveAsked String String
    | Went String (Maybe Position)
    | Moved Int String Int
    | Diagnosed String (List Problem)
    | Outlined String (List Symbol)
    | Referred String (List Location)
    | Planted Tree
    | RenameAsked String String (List Edit)
    | ActionsAsked (List Action)
    | Presented Int String Presentation
    | Fitted Int String Fit
    | Overwrite String
    | Reload String
    | AskedSymbols
    | Stepping Debugging.Move
    | Arranging Grouping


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


closed : String -> Model -> Model
closed path model =
    case model.workbench of
        Blank ->
            model

        Laid laid ->
            let
                kept tab =
                    tab.path /= path || tab.showing /= AsText

                left group =
                    let
                        (Tabs preceding now following) =
                            group.tabs
                    in
                    if kept now then
                        Just { group | tabs = Tabs (List.filter kept preceding) now (List.filter kept following) }

                    else
                        case ( List.filter kept following, List.reverse (List.filter kept preceding) ) of
                            ( next :: rest, earlier ) ->
                                Just { group | tabs = Tabs (List.reverse earlier) next rest }

                            ( [], previous :: earlier ) ->
                                Just { group | tabs = Tabs (List.reverse earlier) previous [] }

                            ( [], [] ) ->
                                Nothing

                before =
                    List.filterMap left laid.before

                after =
                    List.filterMap left laid.after
            in
            { model
                | workbench =
                    case ( left laid.focused, List.reverse before, after ) of
                        ( Just focused, _, _ ) ->
                            Laid { laid | before = before, focused = focused, after = after }

                        ( Nothing, _, next :: rest ) ->
                            Laid { laid | before = before, focused = next, after = rest }

                        ( Nothing, previous :: earlier, [] ) ->
                            Laid { laid | before = List.reverse earlier, focused = previous, after = [] }

                        ( Nothing, [], [] ) ->
                            Blank
            }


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
dropped key (Tabs before current after) =
    if tabKey current == key then
        case ( after, List.reverse before ) of
            ( next :: rest, _ ) ->
                Just (Tabs before next rest)

            ( [], previous :: earlier ) ->
                Just (Tabs (List.reverse earlier) previous [])

            ( [], [] ) ->
                Nothing

    else
        Just (Tabs (List.filter (\tab -> tabKey tab /= key) before) current (List.filter (\tab -> tabKey tab /= key) after))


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
        Focused group ->
            ( focus group model, Commands [] )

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

        RenameAsked from to edits ->
            ( { model | dialog = Renaming { from = from, to = to, edits = edits } }, Commands [] )

        ActionsAsked actions ->
            ( { model | dialog = Acting { actions = actions } }, Commands [] )

        Presented group key presentation ->
            ( reshown group key (\against _ fit -> AsChanges against presentation fit) model, Commands [] )

        Fitted group key fit ->
            ( reshown group key (\against presentation _ -> AsChanges against presentation fit) model, Commands [] )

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

        Arranging grouping ->
            ( grouped grouping model, Commands [] )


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


tiled : (Msg -> msg) -> Dict String (Document msg) -> Model -> { surfaces : List ( String, Html msg ), tiles : String -> Maybe { title : String, icon : String, detail : String, shown : Shown } }
tiled wrap documents model =
    let
        tabs =
            List.concatMap (\group -> tabList group.tabs) (groupList model)

        groups laid =
                let
                    all =
                        laid.before ++ laid.focused :: laid.after

                    surfaceOf group tab =
                        if List.any (\other -> other.id < group.id && List.any (\found -> tabKey found == tabKey tab) (tabList other.tabs)) all then
                            "tab:" ++ tabKey tab ++ "@" ++ String.fromInt group.id

                        else
                            "tab:" ++ tabKey tab

                    tabBody group tab =
                        case tab.showing of
                            AsDocument ->
                                Html.div [ class "code-editor wb-document", attribute "data-key" (tabKey tab) ]
                                    [ Maybe.withDefault (Widget.view (Widget.Skeleton 6)) (Maybe.map .body (Dict.get tab.path documents)) ]

                            AsCommit hash ->
                                Html.map wrap
                                    (Html.div
                                        [ class "code-editor", attribute "data-path" tab.path, attribute "data-key" (tabKey tab) ]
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
                                Html.map wrap (Html.Lazy.lazy5 editor model.blame Visible group.id tab (Maybe.withDefault Opening (Dict.get tab.path model.buffers)))
                in
                List.concat
                    (List.indexedMap
                        (\index group ->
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
                                        [ tabBody group tab ]
                                    )
                                )
                                (tabList group.tabs)
                        )
                        all
                    )
    in
    { surfaces =
        case model.workbench of
            Blank ->
                []

            Laid laid ->
                groups laid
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
