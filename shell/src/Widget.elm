module Widget exposing (Access(..), Act(..), Axis(..), Compositor, Density(..), Direction(..), Empty(..), Extent(..), Fold(..), Hooks(..), Icon(..), Launch(..), Loading(..), Local, Offer(..), Opener(..), Pick(..), Ref(..), Ruling(..), State(..), Support(..), Tone(..), Widget(..), Wiring, actionOf, barredOf, untouched, afterFirst, beside, compact, fromWire, icon, iconName, iconOf, liveTile, page, pageHeader, peek, refOf, sheetOf, stateWord, statusTag, surface, view, whole)

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Html.Lazy
import Json.Decode as Decode
import Json.Encode as Encode
import Board exposing (Hosted)
import Dict exposing (Dict)
import Drawing
import Markdown
import Protocol
import Patch
import Typing
import Ui
import Ui.Button
import Ui.Chat
import Ui.Content
import Ui.DataTable
import Ui.Disclosure
import Ui.Field
import Ui.IconButton
import Ui.Lists
import Ui.Notification
import Ui.Os
import Ui.Products
import Ui.Status
import Ui.Tag
import Ui.Text


type Direction
    = Row
    | Column


type Tone
    = Normal
    | Muted
    | Accent
    | Good
    | Attention
    | Danger


type Access
    = ReadOnly
    | Writable


type State
    = Running
    | Queued
    | Done
    | NeedsYou
    | Failed
    | Stopped


{-| A Carbon support role: notification kind and sticky colour.
-}
type Support
    = Info
    | Success
    | Warning
    | Error


type Color
    = Red
    | Magenta
    | Purple
    | Blue
    | Cyan
    | Teal
    | Green
    | Gray
    | CoolGray
    | WarmGray


type Step
    = Complete
    | Current
    | Incomplete
    | Invalid


{-| What a widget's call in flight waits for, as the journal tells it: the person's OK at a card asked then, the
integration its last journaled call went to, or nothing the journal says (a call that only reads).
-}
type Waits
    = ForOk Float
    | ForIntegration { integration : String, since : Float }
    | Unjournaled


type Loading
    = Active
    | Finished
    | Errored
    | Inactive


type Switch
    = On
    | Off


{-| What opens a widget's sheet: a person's face and name or words in Home's top line, or Share in the Chats app's bar.
-}
type Opener
    = OpenedByFace String
    | OpenedByWords String
    | OpenedByShare


type Icon
    = FolderIcon
    | DocumentIcon
    | CodeIcon
    | ChartIcon
    | UserIcon
    | SettingsIcon
    | WarningIcon
    | CheckIcon
    | InfoIcon
    | LaunchIcon
    | AddIcon
    | EditIcon
    | DeleteIcon
    | SearchIcon
    | TimeIcon
    | SuccessIcon
    | FailureIcon
    | RunningIcon
    | SkippedIcon
    | NotRunIcon
    | AttentionIcon
    | BranchIcon
    | BotIcon
    | DebugIcon
    | TestIcon
    | DashboardIcon
    | PlugIcon
    | TerminalIcon
    | RefreshIcon
    | MaximizeIcon
    | CloseIcon
    | SplitIcon
    | MoreIcon
    | UpIcon
    | DownIcon
    | RevertIcon
    | CommentIcon
    | PlayIcon
    | HistoryIcon
    | FilterIcon
    | SyncIcon
    | MeterIcon
    | ModelIcon
    | ConnectIcon
    | BellIcon
    | ListIcon
    | CompareIcon
    | RuleIcon
    | ViewIcon
    | PanelIcon
    | CollapseIcon
    | NewFileIcon
    | NewFolderIcon
    | ScriptIcon
    | DataIcon
    | TableIcon
    | RemoveIcon
    | LeftPanelIcon
    | BottomPanelIcon
    | KeyboardIcon
    | PinIcon
    | PinnedIcon
    | UndoIcon
    | MobileIcon
    | WifiIcon
    | LockedIcon


type Empty
    = NoData
    | NotFound
    | Unexpected
    | Unauthorized
    | NoNotifications
    | NoTags


type Branch
    = Branch { id : String, label : String, icon : Maybe Icon, children : List Branch, fold : Fold, change : Change }


{-| What source control says of a tree entry; a folder with changes inside takes the colour alone.
-}
type Change
    = Unchanged
    | Modified
    | Added
    | Untracked
    | Deleted
    | Renamed
    | Conflicted
    | Inside


{-| Whether a dialog's action can be undone; a destructive one confirms with the danger button.
-}
type Stakes
    = Safe
    | Destructive


{-| What an excerpt shows of its match: the match, or the match struck through and its replacement.
-}
type Swap
    = Kept
    | Swapped String


{-| Whether a branch of a tree shows its children: the widget's choice until the person folds it.
-}
type Fold
    = Expanded
    | Collapsed


{-| How a table column takes its width: kept on one line at its content's width, or wrapping into the room left.
-}
type Fit
    = Fits
    | Wraps


{-| A titled part of tabs or an accordion, with small widgets after the title.
-}
type alias Panel msg =
    { label : String, aside : List (Widget msg), body : Widget msg }


{-| Whether a data table's rows are picked: not at all, or one row whose pick goes to the compositor.
-}
type RowPick msg
    = NoRowPick
    | RowPicked { picked : String, onPick : String -> msg }


{-| Whether a widget is a field a person fills (a choice, a text, a number, a date): fields lay out on Carbon's grid,
a run of them in a column as a field group, a row of them in grid columns, so each takes its width from the grid.
-}
type Footing
    = Fielded
    | Free


footing : Widget msg -> Footing
footing widget =
    case peek widget of
        Select _ ->
            Fielded

        Dropdown _ ->
            Fielded

        ComboBox _ ->
            Fielded

        MultiSelect _ ->
            Fielded

        TextInput _ ->
            Fielded

        Field _ ->
            Fielded

        NumberInput _ ->
            Fielded

        DatePicker _ ->
            Fielded

        TextArea _ ->
            Fielded

        Slider _ ->
            Fielded

        _ ->
            Free


{-| Where an item given to a toolbar stands: in Carbon's toolbar, drawn as the toolbar draws it (a choice inline, a
search in the toolbar's own field, a button at the toolbar's size), or beside it, above the toolbar, laid out as any
column lays out what it holds.
-}
type Seat msg
    = InToolbar { name : String, block : Ui.Block msg }
    | Beside (Widget msg)


type alias Choice msg =
    { label : String, options : List String, selected : String, onPick : String -> msg }


{-| A number between bounds.
-}
type alias Range msg =
    { label : String, value : Float, min : Float, max : Float, step : Float, onChange : String -> msg }


{-| A labelled item that carries a message: a menu entry or a breadcrumb.
-}
type alias Item msg =
    { label : String, onPress : msg }


{-| An entry of an overflow menu: a message to the program, or text put on the clipboard.
-}
type MenuItem msg
    = Pressing (Item msg)
    | Copying { label : String, text : String }


{-| The drawing program's message constructors, embed drawer and density; a top-level constant, so lazy nodes can skip.
-}
type Hooks msg
    = Hooks
        { press : String -> List Encode.Value -> msg
        , submit : String -> List Encode.Value -> String -> msg
        , secret : { integration : String, variable : String } -> String -> msg
        , typed : String -> List Encode.Value -> String -> msg
        , cleared : List String -> msg -> msg
        , fold : String -> Fold -> msg
        , embedded : Wiring msg -> String -> String -> Widget msg
        , density : Density
        , presented : Offer -> String -> msg
        , pointed : String -> msg
        , pointer : String -> List Encode.Value -> Protocol.Pointer -> msg
        , started : String -> Ui.Content.Start -> msg
        }


{-| How dense the compositor draws: a workspace pack's IDE (xs rows in trees and tables, empty states as text, visual.md 2.8 and 2.16), or the built-in screens (sm rows, illustrated empty states).
-}
type Density
    = Dense
    | Roomy


{-| How a tree reaches the core; every field is kept between views, so `Html.Lazy` skips unchanged `Wired` nodes.
-}
type alias Wiring msg =
    { hooks : Hooks msg
    , widget : String
    , scope : String
    , local : Local
    , embeds : Dict String Hosted
    , compositor : Maybe (Compositor msg)
    }


{-| What the shell keeps of the person's hand in every widget's drawing: the branches they folded, the newest text they typed into each field (`Typing.key`), drawn back whatever the core echoes, and the sounds and films their own presses loaded, by address.
-}
type alias Local =
    { folds : Dict String Fold, typed : Dict String String, played : Dict String Ui.Content.Start }


untouched : Local
untouched =
    { folds = Dict.empty, typed = Dict.empty, played = Dict.empty }


{-| What the compositor gives a tree: the sizes the person kept for a split (by the split's scoped key), one message when the person lets go of a sash (to keep the sizes and tell the program), the local actions, and the parts only the shell draws: a person's decision and the goal composer.
-}
type alias Compositor msg =
    { kept : String -> Encode.Value
    , chosen : String -> Maybe String
    , resized : String -> Maybe (String -> msg) -> String -> msg
    , act : Act -> msg
    , ruled : Ruling -> Html msg
    , composer : String -> Html msg
    , prompt : String -> Html msg
    , projects : Html msg
    , setup : Html msg
    }


{-| What the person does on a start screen: go back to it, step through the recent apps, pin or unpin the app on screen, list everything that can be pinned.
-}
type Launch
    = ToStart
    | SwitchApps Int
    | PinShown
    | ListApps


{-| What the shell does at once when the person presses something: show, hide or toggle a view of the desktop, open something, open the palette on a prefix, switch to a named layout, wait for a leader sequence's next key, act on the home screen.
-}
type Act
    = ShowView String
    | HideView String
    | ToggleView String
    | OpenRef Ref
    | OpenPalette String
    | SwitchLayout String
    | Choose String String
    | Lead
    | Launching Launch
    | InOrder (List Act)
    | Pointed String
    | Offered Offer String
    | AskAgent String


{-| What the person does with an object a view presents (docs/self.md): open it, ask agents about it, start a goal with it, or see where it is and what it can do.
-}
type Offer
    = OpenIt
    | AskAbout
    | StartWith
    | Describe


{-| Something the shell can open as a document: a file, a line, a review, a widget, or one of the shell's places.
-}
type Ref
    = FileRef String
    | LineRef String Int
    | ReviewRef String
    | NewestReviewRef
    | HostedRef String
    | BoardRef
    | GalleryRef
    | ProjectsRef
    | StoreRef
    | StoreIntegrationsRef
    | AccountRef
    | ThreadRef String


{-| A decision only the person makes; the shell draws its words from the decision itself.
-}
type Ruling
    = Accept String
    | Return String
    | Reject String
    | Sign String
    | Answer String String
    | Allow String
    | Deny String
    | KeepBranch String
    | TakeChange String
    | AcceptPull String
    | ReturnPull String
    | Continue String
    | StopGoal String
    | StopAgent String
    | Retry String
    | Rewind String
    | HandOff String
    | TakeWheel String
    | HandWheel String String String
    | LetIn String
    | Instruct String
    | Tune String
    | Pin String
    | NewGoal
    | Unarrange String
    | PlaceWidget String
    | PinWidget String
    | RemoveWidget String
    | ExportEvidence String


{-| Which way a split lays its panes.
-}
type Axis
    = Across
    | Down


{-| A pane's first size.
-}
type Extent
    = Pixels Int
    | Share Int


{-| Whether a row is the picked one of its list.
-}
type Pick
    = Picked
    | Unpicked


{-| Who a face stands for: a person (a circle in a warm hue) or an agent (a square in a cool one).
-}
type Being
    = Person Warm
    | Agent Color


{-| A person's warm hue.
-}
type Warm
    = Orange
    | Rose
    | Coral
    | Gold
    | Clay


{-| A participant's face: name, who they are with their colour, state as a badge, what they do, and whether the moment is theirs.
-}
type alias Face =
    { name : String, being : Being, state : Maybe Icon, detail : String, lit : Pick }


type Widget msg
    = Stack Direction (List (Widget msg))
    | Text Tone String
    | Label String
    | Heading String
    | Stat { label : String, value : String, tone : Tone }
    | Gauge { label : String, value : Float, max : Float }
    | Status State String
    | Button { label : String, tone : Tone, onPress : msg }
    | Input { name : String, placeholder : String, value : String, onInput : String -> msg, onSubmit : msg }
    | Diff { file : String, language : String, before : String, after : String }
    | Editor { path : String, text : String, version : String, access : Access, onSave : String -> msg, onChange : msg }
    | Table { columns : List String, rows : List (List (Widget msg)), density : Density }
    | Code String
    | Field { placeholder : String, onSubmit : String -> msg }
    | Secret { variable : String, about : String, onKeep : String -> msg }
    | Tile (List (Widget msg))
    | ClickableTile { onPress : msg, body : List (Widget msg) }
    | Keys { keys : List { key : String, onKey : msg }, body : Widget msg }
    | Ticks { every : Int, onTick : msg, body : Widget msg }
    | Grid (List { span : Int, body : Widget msg })
    | Tabs { key : String, panels : List (Panel msg), onSelect : Maybe (String -> msg) }
    | Accordion { panels : List (Panel msg), onSelect : Maybe (String -> msg) }
    | Switcher { key : String, panels : List { label : String, body : Widget msg }, onSelect : Maybe (String -> msg) }
    | Link (Item msg)
    | Tag { color : Color, label : String }
    | Notification { kind : Support, title : String, subtitle : String }
    | Tooltip { term : String, definition : String }
    | Avatar String
    | Steps (List { label : String, step : Step })
    | InlineLoading { state : Loading, label : String }
    | Skeleton Int
    | StructuredList { columns : List String, rows : List (List (Widget msg)) }
    | ContainedList { label : String, items : List (Widget msg) }
    | Bullets (List (Widget msg))
    | Numbered (List (Widget msg))
    | Tree { label : String, branches : List Branch, onSelect : String -> msg, key : String, folds : Dict String Fold, onFold : String -> Fold -> msg, density : Density }
    | Pagination { page : Int, size : Int, total : Int, onPage : String -> msg }
    | Breadcrumb (List (Item msg))
    | TextArea { placeholder : String, onSubmit : String -> msg }
    | Search { placeholder : String, onSearch : String -> msg }
    | Toggle { label : String, state : Switch, onToggle : String -> msg }
    | Checkbox { label : String, state : Switch, onCheck : String -> msg }
    | Radio (Choice msg)
    | Select { choice : Choice msg, helper : String }
    | Dropdown (Choice msg)
    | ComboBox (Choice msg)
    | MultiSelect { label : String, options : List String, selected : List String, onPick : String -> msg }
    | NumberInput (Range msg)
    | Slider (Range msg)
    | DatePicker { label : String, value : String, onDate : String -> msg }
    | OverflowMenu (List (MenuItem msg))
    | MenuButton { label : String, items : List (Item msg) }
    | Plot Decode.Value
    | Drawing { drawing : Drawing.Drawing, onPointer : Maybe (Protocol.Pointer -> msg) }
    | Labelled { pitch : Int, rows : List { label : String, note : String }, body : Widget msg }
    | Source { path : String, language : String, text : String }
    | Sticky { kind : Support, text : String }
    | Screen { title : String, body : Widget msg }
    | Canvas { scene : Decode.Value, nodes : List { id : String, body : Widget msg } }
    | Embedded { name : String, body : Widget msg }
    | PageHeader { title : String, subtitle : String, actions : List (Widget msg) }
    | Card { title : String, body : Widget msg, footer : List (Widget msg) }
    | EmptyState { kind : Empty, title : String, text : String, actions : List (Widget msg), density : Density }
    | BigNumber { label : String, value : Float, unit : String, tone : Tone }
    | Indicator { state : State, label : String }
    | Form { fields : List (Widget msg), submit : Maybe msg }
    | Toolbar (List (Widget msg))
    | Timeline (List { label : String, note : String, step : Step })
    | Modal { title : String, open : Switch, body : Widget msg, confirm : String, onConfirm : msg, onClose : msg, stakes : Stakes }
    | Glyph Icon
    | ExternalLink { label : String, url : String }
    | Editable { path : String, language : String, text : String, onChange : String -> msg, onSave : String -> msg }
    | Journal (List { label : String, note : String, step : Step, actions : List (Widget msg) })
    | ControlledToggle { label : String, state : Switch, onToggle : String -> msg }
    | Preview { url : String, title : String }
    | Media Ui.Content.Media { address : String, label : String, start : Maybe Ui.Content.Start, started : Ui.Content.Start -> msg }
    | Terminal { session : Maybe String, place : String }
    | Files { label : String, branches : List Branch, selected : Maybe String, naming : Maybe String, onSelect : String -> msg, onFold : String -> msg, onName : String -> msg, onCancel : msg, onDrag : String -> msg, onDrop : String -> msg, density : Density }
    | Excerpt { before : String, match : String, after : String, swap : Swap }
    | TextInput { label : String, placeholder : String, onInput : String -> msg, typed : Maybe String, slot : String }
    | FindInFiles { placeholder : String, onInput : String -> msg, typed : Maybe String }
    | ReplaceInFiles { placeholder : String, onInput : String -> msg, typed : Maybe String }
    | Copy { label : String, text : String }
    | Since { text : String, since : Float }
    | Calling { doing : String, waits : Waits }
    | Thinking { thinking : String, said : String, since : Float }
    | Thought { thinking : String, seconds : Float }
    | Ago { text : String, at : Float }
    | Markdown { source : String, embeds : List ( String, Widget msg ) }
    | ReviewDiff { path : String, patch : String, threads : List { side : String, line : Int, body : Widget msg }, onLine : String -> msg }
    | TabNav { tabs : List String, selected : String, onSelect : String -> msg }
    | Split { key : String, axis : Axis, panes : List { key : String, extent : Extent, least : Int, most : Maybe Int, body : Widget msg }, kept : Encode.Value, resized : Maybe (String -> msg) }
    | ListRow { face : Maybe { name : String, color : Color }, icon : Maybe Icon, title : String, detail : String, meta : String, pick : Pick, run : Maybe msg }
    | Faces (List Face)
    | Spotlight { face : Face, label : String, words : String, body : List (Widget msg) }
    | Byline { face : Face, text : String }
    | SharedWheel { title : String, about : String, holder : Maybe Face, steers : String, actions : List (Widget msg), queue : List { face : Face, who : String, at : Float, text : String, actions : List (Widget msg) } }
    | EvidenceCard { title : String, standing : { color : Color, label : String }, rows : List { label : String, value : List (Widget msg) }, actions : List (Widget msg) }
    | Callout { kind : Support, label : String, body : List (Widget msg), maker : Ui.Content.Maker }
    | Rail { label : String, body : Widget msg }
    | Presenting { ref : String, body : Widget msg, offers : List (MenuItem msg), pointed : msg }
    | Spoken { text : String, at : Float }
    | Note { text : String, at : Float }
    | Turn { label : String, body : List (Widget msg) }
    | Chat { icon : Maybe Icon, title : String, detail : String, at : Float, pick : Pick, run : Maybe msg }
    | Native (Html msg)
      -- A widget drawn as a system sheet: what opens it in Home's top line, its heading and its blocks.
    | Sheet { opener : Opener, heading : String, body : List (Widget msg) }
      -- A widget drawn as a system sheet that asks: its opener, question, blocks, answers and what closing it sends.
    | AskingSheet { opener : Opener, heading : String, body : List (Widget msg), answers : List (Ui.Os.Press msg), dismiss : msg }
    | InBar { glyph : String, reading : Ui.Os.Reading, body : List (Widget msg), links : List (Ui.Os.Action msg) }
    | FromBar { glyph : String, reading : Ui.Os.Reading, heading : String, text : String, go : Ui.Os.Action msg, others : List (Ui.Os.Action msg) }
    | IconButton { icon : Icon, label : String, run : Maybe msg }
    | ActButton { label : String, run : Maybe msg }
    | PaneBar (List (Widget msg))
    | Keyed (List ( String, Widget msg ))
    | KeyedTable { columns : List String, rows : List ( String, List (Widget msg) ), density : Density }
      -- Carbon's data table with its title, description and toolbar; a chosen one picks one row (the shell keeps the pick).
    | DataTable { title : String, description : String, toolbar : List (Widget msg), columns : List String, rows : List ( String, List (Widget msg) ), pick : RowPick msg, density : Density }
      -- The search of a data table's toolbar: the table filters its own rows.
    | TableSearch String
    | Wired (Wiring msg) (List Encode.Value) Decode.Value


view : Widget msg -> Html msg
view widget =
    let
        columnScale kept =
            case kept of
                [] ->
                    Ui.Spacing03

                child :: rest ->
                    case peek child of
                        Stack Column ((Label _) :: _) ->
                            Ui.Spacing06

                        _ ->
                            columnScale rest

        stack direction children =
            let
                kept =
                    present children
            in
            Ui.blockHtml
                (case ( direction, List.filter (\child -> footing child == Fielded) kept ) of
                    ( Column, _ ) ->
                        Ui.stack Ui.Vertical (columnScale kept) (fieldRuns kept)

                    ( Row, [] ) ->
                        Ui.stack Ui.Horizontal Ui.Spacing03 (List.map (Ui.embed << view) kept)

                    ( Row, _ ) ->
                        Ui.nestedGrid Ui.Narrow
                            (List.map
                                (\child ->
                                    Ui.column
                                        (Ui.Spans Ui.Sm4
                                            (if List.length kept > 1 then
                                                Ui.Md4

                                             else
                                                Ui.Md8
                                            )
                                            (largeSpan (max 4 (16 // max 1 (List.length kept))))
                                        )
                                        [ Ui.embed (view child) ]
                                )
                                kept
                            )
                )

        fieldColumn blocks =
            Ui.nestedGrid Ui.Narrow [ Ui.column (Ui.Spans Ui.Sm4 Ui.Md8 Ui.Lg8) blocks ]

        fieldRuns kept =
            List.concatMap
                (\( own, run ) ->
                    case ( own, run ) of
                        ( Fielded, _ :: _ :: _ ) ->
                            [ fieldColumn [ Ui.stack Ui.Vertical Ui.Spacing05 (List.map (Ui.embed << view) run) ] ]

                        _ ->
                            List.map (Ui.embed << view) run
                )
                (List.foldr
                    (\child runs ->
                        case ( footing child, runs ) of
                            ( Fielded, ( Fielded, fields ) :: rest ) ->
                                ( Fielded, child :: fields ) :: rest

                            ( own, _ ) ->
                                ( own, [ child ] ) :: runs
                    )
                    []
                    kept
                )

        panelId key index =
            key ++ "-" ++ String.fromInt index

        selecting eventName onSelect =
            Maybe.withDefault [] (Maybe.map (\toMsg -> [ picked eventName (Decode.at [ "detail", "item", "dataset", "label" ] Decode.string) toMsg ]) onSelect)

        switching tag itemTag title key panels selection =
            Ui.blockHtml
                (Ui.stack Ui.Vertical
                    Ui.Spacing01
                    (Ui.embed
                        (Html.node tag
                            (attribute "value" "0" :: selection)
                            (List.indexedMap
                                (\index panel ->
                                    Html.node itemTag
                                        [ attribute "value" (String.fromInt index), attribute "target" (panelId key index), attribute "data-label" panel.label ]
                                        (title panel)
                                )
                                panels
                            )
                        )
                        :: List.indexedMap
                            (\index panel ->
                                Ui.embed (Html.node "section" [ id (panelId key index), attribute "role" "tabpanel", attribute "aria-label" panel.label ] [ view panel.body ])
                            )
                            panels
                    )
                )

        pressing message =
            Html.Events.preventDefaultOn "click" (Decode.succeed ( message, True ))

        rowSize density =
            case density of
                Dense ->
                    "xs"

                Roomy ->
                    "sm"

        buttonSize density =
            case density of
                Dense ->
                    Ui.Button.ExtraSmall

                Roomy ->
                    Ui.Button.Small

        tableSize density =
            case density of
                Dense ->
                    Ui.DataTable.ExtraSmall

                Roomy ->
                    Ui.DataTable.Small

        valueText =
            Decode.oneOf [ Decode.string, Decode.map String.fromFloat Decode.float ]

        picked eventName decoder onPick =
            Html.Events.on eventName (Decode.map onPick decoder)

        typedValue typed =
            Maybe.withDefault [] (Maybe.map (\text -> [ property "value" (Encode.string text) ]) typed)

        cell size content =
            case peek content of
                Button button ->
                    Ui.Button.view
                        (case button.tone of
                            Danger ->
                                Ui.Button.DangerGhost

                            Accent ->
                                Ui.Button.Tertiary

                            _ ->
                                Ui.Button.Ghost
                        )
                        size
                        button.label
                        button.onPress

                Stack direction items ->
                    Ui.stack
                        (case direction of
                            Row ->
                                Ui.Horizontal

                            Column ->
                                Ui.Vertical
                        )
                        Ui.Spacing02
                        (List.map (cell size) (present items))

                Code code ->
                    Ui.Content.code code

                Text tone value ->
                    Ui.Text.run Ui.Text.BodyCompact01 (toneColor tone) value

                _ ->
                    Ui.embed (view content)

        table density columns rows =
            Ui.blockHtml
                (Ui.DataTable.view (tableSize density)
                    Ui.DataTable.Plain
                    Ui.DataTable.Unselectable
                    (Ui.DataTable.PagesOf 10)
                    { label = String.join ", " (List.filter (not << String.isEmpty) columns)
                    , title = ""
                    , description = ""
                    , toolbar = []
                    , columns = columns
                    , rows = List.map (\( key, cells ) -> { key = key, cells = List.map (cell (buttonSize density)) cells }) rows
                    }
                )

        seat item =
            let
                held name block =
                    InToolbar { name = name, block = block }

                choosing choice =
                    held choice.label (Ui.Field.inlineChoice { label = choice.label, picked = choice.selected, options = choice.options, onPick = choice.onPick })
            in
            case peek item of
                Select select ->
                    choosing select.choice

                Dropdown choice ->
                    choosing choice

                ComboBox choice ->
                    choosing choice

                MultiSelect choice ->
                    held choice.label (Ui.Field.inlineChoices { label = choice.label, picked = choice.selected, options = choice.options, onPick = choice.onPick })

                Search search ->
                    held search.placeholder (Ui.DataTable.searching search.placeholder search.onSearch)

                TableSearch placeholder ->
                    held placeholder (Ui.DataTable.search placeholder)

                Button button ->
                    held button.label
                        (Ui.Button.view
                            (case button.tone of
                                Danger ->
                                    Ui.Button.DangerGhost

                                Normal ->
                                    Ui.Button.Ghost

                                Muted ->
                                    Ui.Button.Ghost

                                _ ->
                                    Ui.Button.Primary
                            )
                            Ui.Button.Small
                            button.label
                            button.onPress
                        )

                IconButton button ->
                    held button.label (Ui.embed (view item))

                ActButton button ->
                    held button.label (Ui.embed (view item))

                OverflowMenu _ ->
                    held "More" (Ui.embed (view item))

                MenuButton menu ->
                    held menu.label (Ui.embed (view item))

                Copy copy ->
                    held copy.label (Ui.embed (view item))

                _ ->
                    Beside item

        seated items =
            List.foldr
                (\item ( held, others ) ->
                    case seat item of
                        InToolbar found ->
                            ( found :: held, others )

                        Beside other ->
                            ( held, other :: others )
                )
                ( [], [] )
                (present items)

        toolbarOf held =
            Ui.DataTable.toolbar (String.join ", " (List.map .name held)) (List.map .block held)

        branchViews tree branches =
            Tuple.second
                (List.foldl
                    (\(Branch branch) ( seen, built ) ->
                        let
                            twins =
                                List.length (List.filter (\other -> other == branch.id) seen)
                        in
                        ( branch.id :: seen
                        , built
                            ++ [ ( if twins == 0 then
                                    branch.id

                                   else
                                    branch.id ++ " #" ++ String.fromInt twins
                                 , Html.Keyed.node "cds-tree-node"
                                    [ attribute "label" branch.label
                                    , attribute "data-branch" branch.id
                                    , attribute "data-fold"
                                        (case branch.fold of
                                            Expanded ->
                                                "expanded"

                                            Collapsed ->
                                                "collapsed"
                                        )
                                    , property "isExpanded"
                                        (Encode.bool
                                            (case Maybe.withDefault branch.fold (Dict.get (tree.key ++ " " ++ branch.id) tree.folds) of
                                                Expanded ->
                                                    True

                                                Collapsed ->
                                                    False
                                            )
                                        )
                                    ]
                                    (Maybe.withDefault [] (Maybe.map (\shape -> [ ( " icon", icon (iconName shape) (attribute "slot" "icon" :: iconTone shape) ) ]) branch.icon)
                                        ++ branchViews tree branch.children
                                    )
                                 )
                               ]
                        )
                    )
                    ( [], [] )
                    branches
                )

        switchedBy eventName detail onSwitch =
            Html.Events.on eventName
                (Decode.map
                    (\on ->
                        onSwitch
                            (if on then
                                "On"

                             else
                                "Off"
                            )
                    )
                    (Decode.at [ "detail", detail ] Decode.bool)
                )

        isOn state =
            Encode.bool (state == On)

        switchName state =
            case state of
                On ->
                    "On"

                Off ->
                    "Off"

        journalKind step =
            case step of
                Complete ->
                    "succeeded"

                Current ->
                    "in-progress"

                Incomplete ->
                    "incomplete"

                Invalid ->
                    "failed"

        emptyKind empty =
            case empty of
                NoData ->
                    Ui.Products.NoData

                NotFound ->
                    Ui.Products.NotFound

                Unexpected ->
                    Ui.Products.Failed

                Unauthorized ->
                    Ui.Products.Unauthorized

                NoNotifications ->
                    Ui.Products.Notifications

                NoTags ->
                    Ui.Products.NoTags

        colorName color =
            case color of
                Red ->
                    "red"

                Magenta ->
                    "magenta"

                Purple ->
                    "purple"

                Blue ->
                    "blue"

                Cyan ->
                    "cyan"

                Teal ->
                    "teal"

                Green ->
                    "green"

                Gray ->
                    "gray"

                CoolGray ->
                    "cool-gray"

                WarmGray ->
                    "warm-gray"

        faceMark size face =
            let
                badge =
                    Maybe.withDefault [] (Maybe.map (\shape -> [ Html.span [ class "w-face-badge" ] [ icon (iconName shape) (class "w-row-icon" :: iconTone shape) ] ]) face.state)

                initials single =
                    case String.words face.name of
                        [ only ] ->
                            String.toUpper (String.left single only)

                        first :: rest ->
                            String.toUpper (String.left 1 first ++ String.left 1 (Maybe.withDefault "" (List.head (List.reverse rest))))

                        [] ->
                            ""
            in
            case face.being of
                Person warm ->
                    Html.span
                        [ class ("w-face-mark w-face-mark-" ++ size)
                        , attribute "data-being" "person"
                        , attribute "data-hue"
                            (case warm of
                                Orange ->
                                    "orange"

                                Rose ->
                                    "rose"

                                Coral ->
                                    "coral"

                                Gold ->
                                    "gold"

                                Clay ->
                                    "clay"
                            )
                        ]
                        (Html.span [ class "w-face-circle", attribute "aria-hidden" "true" ] [ Html.text (initials 1) ] :: badge)

                Agent color ->
                    Html.span [ class ("w-face-mark w-face-mark-" ++ size), attribute "data-being" "agent", attribute "data-hue" (colorName color) ]
                        (Html.span [ class "w-face-square", attribute "aria-hidden" "true" ] [ Html.text (initials 2) ] :: badge)

        stepName step =
            case step of
                Complete ->
                    "complete"

                Current ->
                    "current"

                Incomplete ->
                    "incomplete"

                Invalid ->
                    "invalid"

        loadingName loading =
            case loading of
                Active ->
                    "active"

                Finished ->
                    "finished"

                Errored ->
                    "error"

                Inactive ->
                    "inactive"
    in
    case widget of
        Stack direction children ->
            stack direction children

        Text tone text ->
            let
                lines =
                    String.lines text
            in
            if String.length text <= 480 && List.length lines <= 6 then
                Ui.blockHtml (Ui.Text.run Ui.Text.BodyCompact01 (toneColor tone) text)

            else
                Ui.blockHtml
                    (Ui.stack Ui.Vertical
                        Ui.Spacing03
                        [ Ui.Text.run Ui.Text.BodyCompact01
                            (toneColor tone)
                            (let
                                first =
                                    Maybe.withDefault "" (List.head (List.filter (not << String.isEmpty << String.trim) lines))
                             in
                             if String.length first > 160 then
                                String.left 157 first ++ "…"

                             else
                                first
                            )
                        , Ui.Disclosure.accordion Ui.Disclosure.Small
                            Ui.Disclosure.ChevronStart
                            [ { title = "Show details (" ++ String.fromInt (List.length lines) ++ " lines)"
                              , openness = Ui.Disclosure.Shut
                              , body = [ Ui.Content.codeSnippet Ui.Content.Multi Ui.Content.WithCopy (String.left 20000 text) ]
                              }
                            ]
                        ]
                    )

        Label text ->
            Ui.blockHtml (Ui.Text.run Ui.Text.HeadingCompact01 Ui.Text.Primary text)

        Heading text ->
            Ui.blockHtml (Ui.Text.heading Ui.Text.H3 Ui.Text.Heading03 text)

        Stat stat ->
            Ui.blockHtml
                (Ui.stack Ui.Horizontal
                    Ui.Spacing02
                    [ Ui.Text.run Ui.Text.Label01 Ui.Text.Secondary stat.label
                    , Ui.Text.run Ui.Text.Code01 (toneColor stat.tone) stat.value
                    ]
                )

        Gauge gauge ->
            Ui.blockHtml
                (Ui.Status.progress Ui.Status.SmallBar
                    { label = gauge.label
                    , helper = ""
                    , value = round (clamp 0 (max 1 gauge.max) gauge.value)
                    , max = round (max 1 gauge.max)
                    }
                )

        Status state text ->
            Ui.blockHtml
                (Ui.Status.indicator (indicatorOf state)
                    (if String.isEmpty text then
                        stateWord state

                     else
                        text
                    )
                )

        Button button ->
            Ui.blockHtml
                (Ui.Button.view
                    (case button.tone of
                        Normal ->
                            Ui.Button.Tertiary

                        Muted ->
                            Ui.Button.Ghost

                        Danger ->
                            Ui.Button.Danger

                        _ ->
                            Ui.Button.Primary
                    )
                    Ui.Button.Medium
                    button.label
                    button.onPress
                )

        Input input ->
            Html.node "cds-text-input"
                [ Html.Attributes.id input.name
                , attribute "label" input.placeholder
                , attribute "hide-label" ""
                , attribute "placeholder" input.placeholder
                , attribute "size" "md"
                , property "value" (Encode.string input.value)
                , Html.Events.on "input" (Decode.map input.onInput (Decode.at [ "target", "value" ] Decode.string))
                , Html.Events.on "keydown"
                    (Decode.field "key" Decode.string
                        |> Decode.andThen
                            (\key ->
                                if key == "Enter" then
                                    Decode.succeed input.onSubmit

                                else
                                    Decode.fail key
                            )
                    )
                ]
                []

        Diff diff ->
            Html.node "cds-tile" [ class "w-diff" ]
                [ Html.span [ class "cds--type-code-01 tone-muted" ] [ Html.text diff.file ]
                , Html.node "x-diff"
                    [ property "doc"
                        (Encode.object
                            [ ( "path", Encode.string diff.file )
                            , ( "language", Encode.string diff.language )
                            , ( "before", Encode.string diff.before )
                            , ( "after", Encode.string diff.after )
                            ]
                        )
                    ]
                    []
                ]

        Editor editor ->
            Html.node "x-editor"
                [ class "w-editor"
                , property "doc"
                    (Encode.object
                        [ ( "path", Encode.string editor.path )
                        , ( "text", Encode.string editor.text )
                        , ( "version", Encode.string editor.version )
                        , ( "language", Encode.string "" )
                        ]
                    )
                , property "mode" (Encode.string (accessName editor.access))
                , Html.Events.on "editor-save" (Decode.map editor.onSave (Decode.field "detail" Decode.string))
                , Html.Events.on "editor-changed" (Decode.succeed editor.onChange)
                ]
                []

        Source source ->
            Html.node "cds-tile" [ class "w-source" ]
                [ Html.span [ class "cds--type-code-01 tone-muted" ] [ Html.text source.path ]
                , Html.node "x-editor"
                    [ class "w-editor"
                    , property "doc"
                        (Encode.object
                            [ ( "path", Encode.string source.path )
                            , ( "text", Encode.string source.text )
                            , ( "version", Encode.string source.text )
                            , ( "language", Encode.string source.language )
                            ]
                        )
                    , property "mode" (Encode.string (accessName ReadOnly))
                    ]
                    []
                ]

        Table data ->
            table data.density data.columns (List.indexedMap (\index cells -> ( String.fromInt index, cells )) data.rows)

        KeyedTable data ->
            table data.density data.columns data.rows

        Keyed items ->
            Ui.blockHtml
                (Ui.keyedStack Ui.Vertical
                    (columnScale (List.map Tuple.second items))
                    (List.map
                        (\( itemKey, body ) ->
                            ( itemKey
                            , Ui.embed
                                (case body of
                                    Wired wiring path json ->
                                        Html.Lazy.lazy8 wiredItem wiring.hooks wiring.widget wiring.scope wiring.local wiring.embeds wiring.compositor (Encode.encode 0 (Encode.list identity path)) json

                                    _ ->
                                        keyedItem body
                                )
                            )
                        )
                        items
                    )
                )

        Code code ->
            Ui.blockHtml
                (Ui.Content.codeSnippet
                    (if String.contains "\n" code then
                        Ui.Content.Multi

                     else if String.length code > 32 then
                        Ui.Content.Single

                     else
                        Ui.Content.Inline
                    )
                    Ui.Content.WithoutCopy
                    code
                )

        Field field ->
            Html.node "cds-text-input"
                [ attribute "label" field.placeholder
                , attribute "hide-label" ""
                , attribute "placeholder" field.placeholder
                , attribute "size" "md"
                , Html.Events.on "keydown"
                    (Decode.map2 Tuple.pair (Decode.field "key" Decode.string) (Decode.at [ "target", "value" ] Decode.string)
                        |> Decode.andThen
                            (\( key, value ) ->
                                if key == "Enter" then
                                    Decode.succeed (field.onSubmit value)

                                else
                                    Decode.fail key
                            )
                    )
                ]
                []

        Secret asked ->
            Html.node "cds-password-input"
                [ attribute "label" asked.variable
                , attribute "helper-text" asked.about
                , attribute "size" "md"
                , attribute "autocomplete" "off"
                , attribute "data-secret" asked.variable
                , attribute "placeholder" "Paste it and press Enter"
                , attribute "show-password-label" "Show the secret"
                , attribute "hide-password-label" "Hide the secret"
                , Html.Events.on "keydown"
                    (Decode.map2 Tuple.pair (Decode.field "key" Decode.string) (Decode.at [ "target", "value" ] Decode.string)
                        |> Decode.andThen
                            (\( key, value ) ->
                                if key == "Enter" && String.trim value /= "" then
                                    Decode.succeed (asked.onKeep value)

                                else
                                    Decode.fail key
                            )
                    )
                ]
                []

        Tile children ->
            Ui.blockHtml (Ui.Content.tile [ Ui.embed (stack Column children) ])

        ClickableTile tile ->
            Html.node "cds-clickable-tile" [ attribute "href" "#", pressing tile.onPress ] [ stack Column tile.body ]

        Keys bound ->
            Html.div
                [ class "w-keys"
                , attribute "tabindex" "0"
                , attribute "role" "group"
                , attribute "aria-label" ("Takes the keys " ++ String.join ", " (List.map .key bound.keys))
                , Html.Events.custom "keydown"
                    (Decode.map2 Tuple.pair (Decode.field "key" Decode.string) (Decode.oneOf [ Decode.at [ "target", "tagName" ] Decode.string, Decode.succeed "" ])
                        |> Decode.andThen
                            (\( typed, tag ) ->
                                case ( tag, List.head (List.filter (\each -> each.key == typed) bound.keys) ) of
                                    ( "INPUT", _ ) ->
                                        Decode.fail typed

                                    ( "TEXTAREA", _ ) ->
                                        Decode.fail typed

                                    ( "SELECT", _ ) ->
                                        Decode.fail typed

                                    ( _, Just found ) ->
                                        Decode.succeed { message = found.onKey, stopPropagation = True, preventDefault = True }

                                    ( _, Nothing ) ->
                                        Decode.fail typed
                            )
                    )
                ]
                [ view bound.body ]

        Ticks clock ->
            Html.node "x-ticker"
                [ attribute "every" (String.fromInt clock.every)
                , Html.Events.on "tick" (Decode.succeed clock.onTick)
                ]
                [ view clock.body ]

        Grid cells ->
            Ui.blockHtml
                (Ui.nestedGrid Ui.Narrow
                    (List.map
                        (\item ->
                            Ui.column
                                (Ui.Spans Ui.Sm4
                                    (if item.span >= 6 then
                                        Ui.Md8

                                     else
                                        Ui.Md4
                                    )
                                    (largeSpan item.span)
                                )
                                [ Ui.embed
                                    (case peek item.body of
                                        Embedded embedded ->
                                            view
                                                (case peek embedded.body of
                                                    Stack Column ((Label title) :: rest) ->
                                                        Card { title = title, body = Embedded { embedded | body = Stack Column rest }, footer = [] }

                                                    _ ->
                                                        Card { title = embedded.name, body = item.body, footer = [] }
                                                )

                                        _ ->
                                            view item.body
                                    )
                                ]
                        )
                        cells
                    )
                )

        Tabs tabs ->
            switching "cds-tabs" "cds-tab" (\panel -> Ui.Content.shortName { key = tabs.key ++ "-" ++ panel.label, label = panel.label } :: List.map view panel.aside) tabs.key tabs.panels (selecting "cds-tabs-selected" tabs.onSelect)

        Switcher switcher ->
            switching "cds-content-switcher" "cds-content-switcher-item" (\panel -> [ Html.text panel.label ]) switcher.key switcher.panels (attribute "low-contrast" "" :: selecting "cds-content-switcher-selected" switcher.onSelect)

        Accordion accordion ->
            Html.node "cds-accordion"
                (attribute "size" "md"
                    :: Maybe.withDefault [] (Maybe.map (\toMsg -> [ picked "cds-accordion-item-toggled" (Decode.at [ "target", "dataset", "label" ] Decode.string) toMsg ]) accordion.onSelect)
                )
                (List.map
                    (\panel ->
                        Html.node "cds-accordion-item"
                            [ attribute "data-label" panel.label ]
                            (Html.p [ attribute "slot" "title" ] [ Html.text panel.label ]
                                :: (case panel.aside of
                                [] ->
                                    [ view panel.body ]

                                aside ->
                                    [ Ui.blockHtml (Ui.stack Ui.Vertical Ui.Spacing05 [ Ui.stack Ui.Horizontal Ui.Spacing03 (List.map (Ui.embed << view) aside), Ui.embed (view panel.body) ]) ]
                                   )
                            )
                    )
                    accordion.panels
                )

        Link link ->
            Html.node "cds-link" [ attribute "href" "#", pressing link.onPress ] [ Html.text link.label ]

        Tag tag ->
            Ui.blockHtml (Ui.Tag.view Ui.Tag.Small (tagColor tag.color) tag.label)

        Notification notification ->
            Ui.blockHtml (Ui.Notification.inline (supportKind notification.kind) Ui.Notification.LowContrast Ui.Notification.Persistent { title = notification.title, subtitle = notification.subtitle })

        Tooltip tooltip ->
            Ui.blockHtml (Ui.Content.definition tooltip.term tooltip.definition)

        Avatar name ->
            Html.node "cds-user-avatar" [ attribute "name" name, attribute "size" "md" ] []

        Steps steps ->
            Html.node "cds-progress-indicator"
                [ attribute "space-equally" "" ]
                (List.map (\step -> Html.node "cds-progress-step" [ attribute "label" step.label, attribute "state" (stepName step.step) ] []) steps)

        Calling call ->
            Ui.blockHtml
                (Ui.Status.pending
                    (case call.waits of
                        ForOk since ->
                            { doing = call.doing, waits = "Waiting for your OK", since = Just since, overdue = "it has waited for your OK for" }

                        ForIntegration called ->
                            { doing = call.doing, waits = "Waiting for " ++ called.integration, since = Just called.since, overdue = called.integration ++ " has not answered for" }

                        Unjournaled ->
                            { doing = call.doing, waits = "Waiting for an answer", since = Nothing, overdue = "no answer for" }
                    )
                )

        InlineLoading loading ->
            Ui.blockHtml
                (Ui.Status.inlineLoading
                    (case loading.state of
                        Active ->
                            Ui.Status.Active

                        Finished ->
                            Ui.Status.Finished

                        Errored ->
                            Ui.Status.Failed

                        Inactive ->
                            Ui.Status.Inactive
                    )
                    loading.label
                )

        Skeleton lines ->
            Ui.blockHtml
                (Ui.stack Ui.Vertical
                    Ui.Spacing05
                    (Ui.Status.skeleton Ui.Status.Heading
                        :: (if lines > 1 then
                                [ Ui.Status.skeleton (Ui.Status.Paragraph (lines - 1)) ]

                            else
                                []
                           )
                    )
                )

        StructuredList list ->
            Ui.blockHtml
                (Ui.Lists.structured Ui.Lists.Condensed
                    Ui.Lists.Flush
                    { columns = list.columns
                    , rows = List.map (List.map (cell Ui.Button.Small)) list.rows
                    }
                )

        ContainedList list ->
            Ui.blockHtml (Ui.Lists.contained Ui.Lists.OnPage Ui.Lists.Small { label = list.label, items = List.map (Ui.embed << view) list.items })
        Bullets items ->
            Html.ul [ class "cds--list--unordered" ] (List.map (\item -> Html.li [ class "cds--list__item" ] [ view item ]) items)

        Numbered items ->
            Html.ol [ class "cds--list--ordered" ] (List.map (\item -> Html.li [ class "cds--list__item" ] [ view item ]) items)

        Tree tree ->
            let
                branchOfTarget =
                    Decode.at [ "target", "dataset", "branch" ] Decode.string
            in
            Html.div [ class "w-tree" ]
                [ case tree.label of
                    "" ->
                        Html.text ""

                    label ->
                        Html.span [ class "cds--label w-tree-label" ] [ Html.text label ]
                , Html.Keyed.node "cds-tree-view"
                    [ attribute "label" tree.label
                    , attribute "hide-label" ""
                    , attribute "size" (rowSize tree.density)
                    , Html.Events.on "click" (Decode.map tree.onSelect branchOfTarget)
                    , Html.Events.on "keydown"
                        (Decode.field "key" Decode.string
                            |> Decode.andThen
                                (\pressedKey ->
                                    if pressedKey == "Enter" || pressedKey == " " then
                                        Decode.map tree.onSelect branchOfTarget

                                    else
                                        Decode.fail pressedKey
                                )
                        )
                    , Html.Events.on "cds-tree-node-toggled"
                        (Decode.map3
                            (\branch open given ->
                                ( tree.key ++ " " ++ branch
                                , open
                                , if given == "expanded" then
                                    Expanded

                                  else
                                    Collapsed
                                )
                            )
                            branchOfTarget
                            (Decode.at [ "detail", "expanded" ] Decode.bool)
                            (Decode.at [ "target", "dataset", "fold" ] Decode.string)
                            |> Decode.andThen
                                (\( key, open, given ) ->
                                    case ( open, Maybe.withDefault given (Dict.get key tree.folds) ) of
                                        ( True, Collapsed ) ->
                                            Decode.succeed (tree.onFold key Expanded)

                                        ( False, Expanded ) ->
                                            Decode.succeed (tree.onFold key Collapsed)

                                        _ ->
                                            Decode.fail "unchanged"
                                )
                        )
                    ]
                    (branchViews tree tree.branches)
                ]

        Pagination pagination ->
            Html.node "cds-pagination"
                [ attribute "page" (String.fromInt pagination.page)
                , attribute "page-size" (String.fromInt pagination.size)
                , attribute "total-items" (String.fromInt pagination.total)
                , attribute "size" "sm"
                , picked "cds-pagination-changed-current" (Decode.map String.fromInt (Decode.at [ "detail", "page" ] Decode.int)) pagination.onPage
                ]
                [ Html.node "cds-select-item" [ attribute "value" (String.fromInt pagination.size) ] [ Html.text (String.fromInt pagination.size) ] ]

        Breadcrumb items ->
            Html.node "cds-breadcrumb"
                [ attribute "no-trailing-slash" "" ]
                (List.indexedMap
                    (\index item ->
                        Html.node "cds-breadcrumb-item"
                            []
                            [ Html.node "cds-breadcrumb-link"
                                ([ attribute "href" "#", pressing item.onPress ]
                                    ++ (if index == List.length items - 1 then
                                            [ attribute "is-currentpage" "" ]

                                        else
                                            []
                                       )
                                )
                                [ Html.text item.label ]
                            ]
                    )
                    items
                )

        TextArea area ->
            Html.node "cds-textarea"
                [ attribute "label" area.placeholder
                , attribute "hide-label" ""
                , attribute "placeholder" area.placeholder
                , attribute "rows" "4"
                , Html.Events.on "keydown"
                    (Decode.map3 (\key meta value -> { key = key, meta = meta, value = value })
                        (Decode.field "key" Decode.string)
                        (Decode.map2 (||) (Decode.field "metaKey" Decode.bool) (Decode.field "ctrlKey" Decode.bool))
                        (Decode.at [ "target", "value" ] Decode.string)
                        |> Decode.andThen
                            (\press ->
                                if press.key == "Enter" && press.meta then
                                    Decode.succeed (area.onSubmit press.value)

                                else
                                    Decode.fail press.key
                            )
                    )
                ]
                []

        Search search ->
            Html.node "cds-search"
                [ attribute "label-text" search.placeholder
                , attribute "placeholder" search.placeholder
                , attribute "size" "md"
                , picked "cds-search-input" (Decode.at [ "detail", "value" ] Decode.string) search.onSearch
                ]
                []

        Toggle toggle ->
            Html.node "cds-toggle"
                [ attribute "label-text" toggle.label
                , attribute "label-a" "On"
                , attribute "label-b" "Off"
                , property "toggled" (isOn toggle.state)
                , switchedBy "cds-toggle-changed" "toggled" toggle.onToggle
                ]
                []

        Checkbox checkbox ->
            Html.node "cds-checkbox"
                [ attribute "label-text" checkbox.label
                , property "checked" (isOn checkbox.state)
                , switchedBy "cds-checkbox-changed" "checked" checkbox.onCheck
                ]
                []

        Radio choice ->
            Html.node "cds-radio-button-group"
                [ attribute "legend-text" choice.label
                , attribute "name" choice.label
                , attribute "value" choice.selected
                , picked "cds-radio-button-group-changed" (Decode.at [ "detail", "value" ] Decode.string) choice.onPick
                ]
                (List.map (\option -> Html.node "cds-radio-button" [ attribute "value" option, attribute "label-text" option ] []) choice.options)

        Select select ->
            Ui.blockHtml
                (Ui.Field.select Ui.Field.Medium
                    { label = select.choice.label
                    , helper = select.helper
                    , picked = select.choice.selected
                    , options = List.map (\option -> { value = option, label = option }) select.choice.options
                    , onPick = select.choice.onPick
                    }
                )

        TableSearch placeholder ->
            Ui.blockHtml (Ui.DataTable.search placeholder)

        DataTable data ->
            let
                ( held, others ) =
                    seated data.toolbar
            in
            Ui.blockHtml
                (Ui.DataTable.view (tableSize data.density)
                    Ui.DataTable.Plain
                    (case data.pick of
                        NoRowPick ->
                            Ui.DataTable.Unselectable

                        RowPicked pick ->
                            Ui.DataTable.RadioRows { name = String.join "-" ("pick" :: data.columns), picked = pick.picked, onPick = pick.onPick }
                    )
                    (Ui.DataTable.PagesOf 10)
                    { label = Maybe.withDefault (String.join ", " data.columns) (List.head (List.filter (not << String.isEmpty) [ data.title ]))
                    , title = data.title
                    , description = data.description
                    , toolbar = List.map .block held ++ List.map (Ui.embed << view) others
                    , columns = data.columns
                    , rows =
                        List.map
                            (\( rowKey, cells ) ->
                                { key = rowKey
                                , cells =
                                    List.map
                                        (\content ->
                                            case peek content of
                                                Text Normal words ->
                                                    Ui.Content.truncated Ui.Content.Prose words

                                                Code words ->
                                                    Ui.Content.truncated Ui.Content.Mono words

                                                _ ->
                                                    cell (buttonSize data.density) content
                                        )
                                        cells
                                }
                            )
                            data.rows
                    }
                )

        Dropdown choice ->
            Html.node "cds-dropdown"
                [ attribute "title-text" choice.label
                , attribute "label" "Choose an option"
                , attribute "autoalign" ""
                , attribute "value" choice.selected
                , attribute "size" "md"
                , picked "cds-dropdown-selected" (Decode.at [ "detail", "item", "value" ] Decode.string) choice.onPick
                ]
                (List.map (\option -> Html.node "cds-dropdown-item" [ attribute "value" option ] [ Html.text option ]) choice.options)

        ComboBox choice ->
            Html.node "cds-combo-box"
                [ attribute "title-text" choice.label
                , attribute "label" "Filter…"
                , attribute "autoalign" ""
                , attribute "value" choice.selected
                , attribute "size" "md"
                , picked "cds-combo-box-selected"
                    (Decode.oneOf [ Decode.at [ "detail", "item", "value" ] Decode.string, Decode.succeed "" ])
                    choice.onPick
                ]
                (List.map (\option -> Html.node "cds-combo-box-item" [ attribute "value" option ] [ Html.text option ]) choice.options)

        MultiSelect choice ->
            Html.node "cds-multi-select"
                [ attribute "title-text" choice.label
                , attribute "label" "Choose options"
                , attribute "autoalign" ""
                , attribute "size" "md"
                , picked "cds-multi-select-selected" (Decode.at [ "target", "value" ] Decode.string) choice.onPick
                ]
                (List.map
                    (\option ->
                        Html.node "cds-multi-select-item"
                            (attribute "value" option
                                :: (if List.member option choice.selected then
                                        [ attribute "selected" "" ]

                                    else
                                        []
                                   )
                            )
                            [ Html.text option ]
                    )
                    choice.options
                )

        NumberInput range ->
            Html.node "cds-number-input"
                [ attribute "label" range.label
                , attribute "value" (String.fromFloat range.value)
                , attribute "min" (String.fromFloat range.min)
                , attribute "max" (String.fromFloat range.max)
                , attribute "step" (String.fromFloat range.step)
                , attribute "size" "md"
                , picked "cds-number-input" (Decode.at [ "detail", "value" ] valueText) range.onChange
                ]
                []

        Slider range ->
            Html.node "cds-slider"
                [ attribute "label-text" range.label
                , attribute "value" (String.fromFloat range.value)
                , attribute "min" (String.fromFloat range.min)
                , attribute "max" (String.fromFloat range.max)
                , attribute "step" (String.fromFloat range.step)
                , picked "cds-slider-changed" (Decode.at [ "detail", "value" ] valueText) range.onChange
                ]
                []

        DatePicker picker ->
            Html.node "cds-date-picker"
                [ attribute "date-format" "Y-m-d", attribute "value" picker.value, picked "cds-date-picker-changed" (Decode.at [ "target", "value" ] Decode.string) picker.onDate ]
                [ Html.node "cds-date-picker-input" [ attribute "kind" "single", attribute "size" "md", attribute "label-text" picker.label, attribute "placeholder" "yyyy-mm-dd" ] [] ]

        OverflowMenu items ->
            Html.node "cds-overflow-menu"
                [ attribute "enable-v12-overflowmenu" "", attribute "kind" "ghost", attribute "label" "Options", attribute "size" "md" ]
                [ glyph "overflow-menu--vertical"
                , Html.node "cds-menu" [] (List.map menuEntry items)
                ]

        Presenting presented ->
            Html.div
                (class "w-presenting"
                    :: attribute "data-ref" presented.ref
                    :: attribute "tabindex" "0"
                    :: [ Html.Events.stopPropagationOn "focusin" (Decode.succeed ( presented.pointed, True )) ]
                )
                [ view presented.body
                , Html.node "cds-overflow-menu"
                    [ class "w-presenting-menu", attribute "enable-v12-overflowmenu" "", attribute "kind" "ghost", attribute "label" "Actions", attribute "size" "sm" ]
                    [ glyph "overflow-menu--vertical"
                    , Html.node "cds-menu" [] (List.map menuEntry presented.offers)
                    ]
                ]

        MenuButton button ->
            Html.node "cds-menu-button" [ attribute "label" button.label, attribute "kind" "tertiary", attribute "size" "md" ] [ Html.node "cds-menu" [] (List.map (\item -> Html.node "cds-menu-item" [ attribute "label" item.label, Html.Events.onClick item.onPress ] []) button.items) ]

        Plot plot ->
            Html.node "x-chart" [ property "plot" plot ] []

        Drawing drawing ->
            Drawing.view drawing.drawing drawing.onPointer

        Labelled labelled ->
            Html.div [ class "w-labelled" ]
                [ Html.div [ class "w-labelled-rows", attribute "role" "list", Html.Attributes.style "grid-auto-rows" (String.fromInt labelled.pitch ++ "px") ]
                    (List.map
                        (\row ->
                            Html.div [ class "w-labelled-row", attribute "role" "listitem" ]
                                [ Html.span [ class "w-labelled-label" ] [ Html.text row.label ]
                                , Html.span [ class "w-labelled-note" ] [ Html.text row.note ]
                                ]
                        )
                        labelled.rows
                    )
                , Html.div [ class "w-labelled-body" ] [ view labelled.body ]
                ]

        Sticky sticky ->
            Html.div [ class ("cds--tile w-sticky cds--type-body-compact-01 " ++ supportName sticky.kind) ] [ Html.text sticky.text ]

        Screen screen ->
            stack Column [ Heading screen.title, screen.body ]

        Canvas board ->
            Html.Keyed.node "x-canvas"
                [ class "w-canvas", property "scene" board.scene ]
                (List.map
                    (\node ->
                        ( node.id
                        , Html.div [ attribute "slot" ("node-" ++ node.id), class "w-board-node" ]
                            [ case peek node.body of
                                Sticky _ ->
                                    view node.body

                                Tile _ ->
                                    view node.body

                                ClickableTile _ ->
                                    view node.body

                                Card _ ->
                                    view node.body

                                _ ->
                                    Html.div [ class "cds--tile w-tile" ] [ Html.div [ class "cds--layer-two" ] [ view node.body ] ]
                            ]
                        )
                    )
                    board.nodes
                )

        Glyph shape ->
            icon (iconName shape) (iconTone shape)

        ExternalLink link ->
            if List.any (\scheme -> String.startsWith scheme (String.toLower (String.trim link.url))) [ "https://", "http://", "mailto:" ] then
                Html.node "cds-link" [ attribute "href" (String.trim link.url), attribute "target" "_blank", attribute "rel" "noopener noreferrer" ] [ Html.text link.label ]

            else
                Ui.blockHtml (Ui.Text.run Ui.Text.BodyCompact01 Ui.Text.LinkColor link.label)

        Editable editable ->
            Html.node "cds-tile"
                [ class "w-source" ]
                [ Html.span [ class "cds--type-code-01 tone-muted" ] [ Html.text editable.path ]
                , Html.node "x-editor"
                    [ class "w-editor"
                    , property "doc"
                        (Encode.object
                            [ ( "path", Encode.string editable.path )
                            , ( "text", Encode.string editable.text )
                            , ( "version", Encode.string editable.path )
                            , ( "language", Encode.string editable.language )
                            ]
                        )
                    , property "mode" (Encode.string (accessName Writable))
                    , Html.Events.on "editor-save" (Decode.map editable.onSave (Decode.field "detail" Decode.string))
                    , Html.Events.on "editor-input" (Decode.map editable.onChange (Decode.field "detail" Decode.string))
                    ]
                    []
                ]

        Journal moments ->
            Html.node "cds-contained-list"
                [ attribute "size" "md" ]
                (List.map
                    (\moment ->
                        Html.node "cds-contained-list-item"
                            []
                            [ Html.div [ class "cds--stack-horizontal cds--stack-scale-4" ]
                                [ Html.node "cds-icon-indicator" [ attribute "kind" (journalKind moment.step), attribute "label" moment.label ] []
                                , Html.span [ class "cds--type-label-01 tone-muted" ] [ Html.text moment.note ]
                                ]
                            , Html.div [ attribute "slot" "action", class "cds--stack-horizontal cds--stack-scale-2" ] (List.map view moment.actions)
                            ]
                    )
                    moments
                )

        ControlledToggle toggle ->
            Html.node "x-controlled"
                [ property "state" (Encode.string (switchName toggle.state)) ]
                [ Html.node "cds-toggle"
                    [ attribute "label-text" toggle.label
                    , attribute "label-a" "On"
                    , attribute "label-b" "Off"
                    , property "toggled" (isOn toggle.state)
                    , switchedBy "cds-toggle-changed" "toggled" toggle.onToggle
                    ]
                    []
                ]

        Embedded embedded ->
            Html.node "cds-layer" [ class "w-embed", attribute "data-widget" embedded.name ] [ surface embedded.name, view embedded.body ]

        Wired wiring path json ->
            Html.Lazy.lazy8 wired wiring.hooks wiring.widget wiring.scope wiring.local wiring.embeds wiring.compositor (Encode.encode 0 (Encode.list identity path)) json

        Terminal terminal ->
            Html.node "x-terminal"
                (class "w-terminal"
                    :: property "place" (Encode.string terminal.place)
                    :: Maybe.withDefault [] (Maybe.map (\session -> [ property "session" (Encode.string session) ]) terminal.session)
                )
                []

        Files files ->
            let
                changeName change =
                    case change of
                        Unchanged ->
                            ( "unchanged", "" )

                        Modified ->
                            ( "modified", "M" )

                        Added ->
                            ( "added", "A" )

                        Untracked ->
                            ( "untracked", "U" )

                        Deleted ->
                            ( "deleted", "D" )

                        Renamed ->
                            ( "renamed", "R" )

                        Conflicted ->
                            ( "conflicted", "C" )

                        Inside ->
                            ( "inside", "" )

                nodes branches =
                    List.map
                        (\(Branch branch) ->
                            let
                                ( changeWord, letter ) =
                                    changeName branch.change

                                naming =
                                    List.filterMap
                                        (\named ->
                                            if named == branch.id then
                                                Just branch.label

                                            else
                                                Nothing
                                        )
                                        (Maybe.withDefault [] (Maybe.map List.singleton files.naming))

                                marked =
                                    Encode.bool (files.selected == Just branch.id)
                            in
                            ( if List.isEmpty branch.children then
                                branch.id

                              else
                                branch.id ++ "/"
                            , Html.Keyed.node "cds-tree-node"
                                [ attribute "label" (Maybe.withDefault branch.label (Maybe.map (\_ -> "") (List.head naming)))
                                , attribute "data-branch" branch.id
                                , attribute "data-change" changeWord
                                , attribute "draggable" "true"
                                , attribute "data-fold"
                                    (case branch.fold of
                                        Expanded ->
                                            "expanded"

                                        Collapsed ->
                                            "collapsed"
                                    )
                                , property "isExpanded" (Encode.bool (branch.fold == Expanded))
                                , property "selected" marked
                                , property "active" marked
                                ]
                                (Maybe.withDefault [] (Maybe.map (\shape -> [ ( " icon", icon (iconName shape) (attribute "slot" "icon" :: iconTone shape) ) ]) branch.icon)
                                    ++ List.map (\shown -> ( " change", Html.span [ attribute "slot" "icon", class "w-change cds--type-label-01" ] [ Html.text shown ] )) (List.filter (\shown -> shown /= "") [ letter ])
                                    ++ List.map
                                        (\start ->
                                            ( " naming"
                                            , Html.node "x-naming"
                                                [ attribute "slot" "icon"
                                                , Html.Events.on "naming-done" (Decode.map files.onName (Decode.field "detail" Decode.string))
                                                , Html.Events.on "naming-cancel" (Decode.succeed files.onCancel)
                                                ]
                                                [ Html.node "cds-text-input" [ attribute "size" "sm", attribute "label" "Name", attribute "hide-label" "", attribute "value" start ] [] ]
                                            )
                                        )
                                        naming
                                    ++ nodes branch.children
                                )
                            )
                        )
                        branches

                target =
                    Decode.at [ "target", "dataset", "branch" ] Decode.string
            in
            Html.node "x-files"
                [ class "w-files"
                , Html.Events.on "files-drag" (Decode.map files.onDrag (Decode.field "detail" Decode.string))
                , Html.Events.on "files-drop" (Decode.map files.onDrop (Decode.field "detail" Decode.string))
                ]
                [ Html.Keyed.node "cds-tree-view"
                    [ attribute "label" files.label
                    , attribute "hide-label" ""
                    , attribute "size" (rowSize files.density)
                    , Html.Events.on "click" (Decode.map files.onSelect target)
                    , Html.Events.on "keydown"
                        (Decode.field "key" Decode.string
                            |> Decode.andThen
                                (\pressedKey ->
                                    if pressedKey == "Enter" || pressedKey == " " then
                                        Decode.map files.onSelect target

                                    else
                                        Decode.fail pressedKey
                                )
                        )
                    , Html.Events.on "cds-tree-node-toggled"
                        (Decode.map3 (\branch open given -> ( branch, open, given ))
                            target
                            (Decode.at [ "detail", "expanded" ] Decode.bool)
                            (Decode.at [ "target", "dataset", "fold" ] Decode.string)
                            |> Decode.andThen
                                (\( branch, open, given ) ->
                                    case ( open, given ) of
                                        ( True, "collapsed" ) ->
                                            Decode.succeed (files.onFold ("Expanded " ++ branch))

                                        ( False, "expanded" ) ->
                                            Decode.succeed (files.onFold ("Collapsed " ++ branch))

                                        _ ->
                                            Decode.fail "unchanged"
                                )
                        )
                    ]
                    (nodes files.branches)
                ]

        Excerpt excerpt ->
            Html.span [ class "cds--type-code-01 w-excerpt" ]
                (Html.text excerpt.before
                    :: (case excerpt.swap of
                            Kept ->
                                [ Html.mark [ class "w-found" ] [ Html.text excerpt.match ] ]

                            Swapped replacement ->
                                [ Html.del [ class "w-removed" ] [ Html.text excerpt.match ], Html.ins [ class "w-inserted" ] [ Html.text replacement ] ]
                       )
                    ++ [ Html.text excerpt.after ]
                )

        TextInput input ->
            Html.node "cds-text-input"
                ([ attribute "data-typed" input.slot
                 , attribute "label" input.label
                 , attribute "placeholder" input.placeholder
                 , attribute "size" "sm"
                 , Html.Events.on "input" (Decode.map input.onInput (Decode.at [ "target", "value" ] Decode.string))
                 ]
                    ++ typedValue input.typed
                )
                []

        FindInFiles find ->
            Html.node "cds-search"
                ([ id "find-in-files"
                 , attribute "label-text" find.placeholder
                 , attribute "placeholder" find.placeholder
                 , attribute "size" "md"
                 , picked "cds-search-input" (Decode.at [ "detail", "value" ] Decode.string) find.onInput
                 ]
                    ++ typedValue find.typed
                )
                []

        ReplaceInFiles replace ->
            Html.node "cds-text-input"
                ([ id "replace-in-files"
                 , attribute "label" replace.placeholder
                 , attribute "hide-label" ""
                 , attribute "placeholder" replace.placeholder
                 , attribute "size" "md"
                 , Html.Events.on "input" (Decode.map replace.onInput (Decode.at [ "target", "value" ] Decode.string))
                 ]
                    ++ typedValue replace.typed
                )
                []

        Copy copy ->
            Html.node "cds-copy-button" [ attribute "data-copy" copy.text, attribute "size" "sm", attribute "feedback" "Copied" ] [ Html.text copy.label ]

        Since since ->
            Html.p [ class "w-since cds--type-helper-text-01" ]
                [ Html.span [ class "w-since-text" ] [ Html.text since.text ]
                , Html.span [ class "w-since-time" ] [ Html.text " · ", Html.node "x-since" [ attribute "start" (String.fromFloat since.since) ] [] ]
                ]

        Thinking turn ->
            Html.node "details"
                [ class "w-thought", attribute "open" "", attribute "data-thought" "live" ]
                [ Html.node "summary" [ class "w-thought-summary cds--type-label-01" ] [ Html.text "Thinking · ", Html.node "x-since" [ attribute "start" (String.fromFloat turn.since) ] [] ]
                , Html.div [ class "w-thought-stream" ]
                    [ Html.div [ class "w-thought-body" ]
                        (List.filterMap
                            (\( kind, words ) ->
                                if String.isEmpty (String.trim words) then
                                    Nothing

                                else
                                    Just (Html.p [ class ("w-thought-" ++ kind ++ " cds--type-body-compact-01") ] [ Html.text words ])
                            )
                            [ ( "thinking", turn.thinking ), ( "said", turn.said ) ]
                        )
                    ]
                ]

        Thought turn ->
            let
                took =
                    let
                        seconds =
                            max 1 (round turn.seconds)
                    in
                    if seconds < 60 then
                        String.fromInt seconds ++ " s"

                    else
                        String.fromInt (seconds // 60) ++ " min " ++ String.fromInt (modBy 60 seconds) ++ " s"
            in
            if String.isEmpty (String.trim turn.thinking) then
                Html.p [ class "w-thought w-thought-quiet cds--type-helper-text-01", attribute "data-thought" "done" ] [ Html.text ("Answered in " ++ took) ]

            else
                Html.node "details"
                    [ class "w-thought", attribute "data-thought" "done" ]
                    [ Html.node "summary" [ class "w-thought-summary cds--type-label-01" ] [ Html.text ("Thought for " ++ took) ]
                    , Html.div [ class "w-thought-body" ] [ Html.p [ class "w-thought-thinking cds--type-body-compact-01" ] [ Html.text turn.thinking ] ]
                    ]

        Ago ago ->
            Html.p [ class "cds--form__helper-text" ] [ Html.text (ago.text ++ " "), Html.node "x-since" [ attribute "start" (String.fromFloat ago.at), attribute "kind" "ago" ] [] ]

        Markdown markdown ->
            Markdown.view
                { root = Nothing
                , widget = \name -> List.head (List.filterMap (\( embedded, body ) -> if embedded == name then Just (view (Embedded { name = name, body = body })) else Nothing) markdown.embeds)
                , file = \_ -> Nothing
                , apply = \_ -> Nothing
                , say = \_ -> Nothing
                }
                markdown.source

        ReviewDiff review ->
            Patch.view
                { path = review.path
                , patch = review.patch
                , threads = List.map (\thread -> { side = thread.side, line = thread.line, body = view thread.body }) review.threads
                , onLine = review.onLine
                }

        Split split ->
            Html.Keyed.node "x-split"
                (class "w-split"
                    :: property "layout"
                        (Encode.object
                            [ ( "key", Encode.string split.key )
                            , ( "axis"
                              , Encode.string
                                    (case split.axis of
                                        Across ->
                                            "across"

                                        Down ->
                                            "down"
                                    )
                              )
                            , ( "panes"
                              , Encode.list
                                    (\pane ->
                                        Encode.object
                                            [ ( "key", Encode.string pane.key )
                                            , ( "least", Encode.int pane.least )
                                            , ( "most", Maybe.withDefault Encode.null (Maybe.map Encode.int pane.most) )
                                            , case pane.extent of
                                                Pixels pixels ->
                                                    ( "pixels", Encode.int pixels )

                                                Share weight ->
                                                    ( "share", Encode.int weight )
                                            ]
                                    )
                                    split.panes
                              )
                            , ( "kept", split.kept )
                            ]
                        )
                    :: Maybe.withDefault [] (Maybe.map (\resized -> [ Html.Events.on "split-resized" (Decode.map resized (Decode.at [ "detail", "sizes" ] Decode.string)) ]) split.resized)
                )
                (List.map (\pane -> ( pane.key, Html.div [ class "w-split-pane", attribute "slot" ("pane-" ++ pane.key) ] [ view pane.body ] )) split.panes)

        ListRow row ->
            Html.div
                ([ class
                    (case row.pick of
                        Picked ->
                            "w-row w-row-picked"

                        Unpicked ->
                            "w-row"
                    )
                 ]
                    ++ Maybe.withDefault [] (Maybe.map (\message -> [ attribute "role" "button", attribute "tabindex" "0", pressing message ]) row.run)
                )
                (Maybe.withDefault (Maybe.withDefault [] (Maybe.map (\shape -> [ icon (iconName shape) (class "w-row-icon" :: iconTone shape) ]) row.icon))
                    (Maybe.map
                        (\face ->
                            [ Html.span [ class "w-row-face", attribute "data-hue" (colorName face.color) ]
                                [ faceMark "md" { name = face.name, being = Agent face.color, state = row.icon, detail = "", lit = Unpicked } ]
                            ]
                        )
                        row.face
                    )
                    ++ [ Html.Keyed.node "div"
                            [ class "w-row-text" ]
                            (( "title", Html.span [ class "w-row-title cds--type-body-compact-01" ] [ Html.text row.title ] )
                                :: (if String.isEmpty row.detail then
                                        []

                                    else
                                        [ ( "detail " ++ row.detail, Html.span [ class "w-row-detail cds--type-label-01" ] [ Html.text row.detail ] ) ]
                                   )
                            )
                       ]
                    ++ (if String.isEmpty row.meta then
                            []

                        else
                            [ Html.span [ class "w-row-meta cds--type-code-01" ] [ Html.text row.meta ] ]
                       )
                )

        Faces shown ->
            let
                drawn face =
                    Html.div
                        [ class
                            (case face.lit of
                                Picked ->
                                    "w-face w-face-lit"

                                Unpicked ->
                                    "w-face"
                            )
                        , attribute "role" "listitem"
                        , attribute "aria-label" (String.join " · " (List.filter (not << String.isEmpty) [ face.name, face.detail ]))
                        ]
                        [ faceMark "lg" face
                        , Html.span [ class "w-face-name cds--type-heading-compact-01" ] [ Html.text face.name ]
                        , Html.span [ class "w-face-detail cds--type-label-01" ] [ Html.text face.detail ]
                        ]

                ( humans, agents ) =
                    List.partition
                        (\face ->
                            case face.being of
                                Person _ ->
                                    True

                                Agent _ ->
                                    False
                        )
                        shown
            in
            Html.div [ class "w-faces", attribute "role" "list", attribute "aria-label" "Who is here" ]
                (List.map drawn humans
                    ++ (if List.isEmpty humans || List.isEmpty agents then
                            []

                        else
                            [ Html.span [ class "w-faces-gap", attribute "aria-hidden" "true" ] [] ]
                       )
                    ++ List.map drawn agents
                )

        Spotlight spot ->
            Html.node "section"
                [ class "w-spotlight", attribute "aria-label" (spot.face.name ++ " " ++ spot.label) ]
                (Html.p [ class "w-spotlight-label cds--type-label-01" ]
                    ([ faceMark "sm" spot.face
                     , Html.span [] [ Html.strong [ class "w-spotlight-who" ] [ Html.text spot.face.name ], Html.text (" " ++ spot.label) ]
                     ]
                        ++ Ui.Content.madeBy
                            (case spot.face.being of
                                Agent _ ->
                                    Ui.Content.AgentMade ("Written by " ++ spot.face.name ++ ", an agent")

                                Person _ ->
                                    Ui.Content.Made
                            )
                    )
                    :: Html.p [ class "w-spotlight-words" ] [ Html.text spot.words ]
                    :: List.map view spot.body
                )

        Byline line ->
            Html.span [ class "w-byline" ] [ faceMark "sm" line.face, Html.span [ class "w-byline-text cds--type-body-compact-01" ] [ Html.text line.text ] ]

        SharedWheel shared ->
            Html.node "section"
                [ class "w-wheel", attribute "aria-label" shared.title ]
                [ Html.div [ class "w-wheel-head" ]
                    [ icon "send" [ class "w-wheel-icon" ]
                    , Html.h3 [ class "w-wheel-title cds--type-heading-compact-01" ] [ Html.text shared.title ]
                    , Html.span [ class "w-wheel-about cds--type-label-01" ] [ Html.text shared.about ]
                    ]
                , Html.div [ class "w-wheel-holder" ]
                    (Maybe.withDefault (Html.text "") (Maybe.map (faceMark "sm") shared.holder)
                        :: Html.p [ class "w-wheel-steers cds--type-body-compact-01" ] [ Html.text shared.steers ]
                        :: (case shared.actions of
                                [] ->
                                    []

                                actions ->
                                    [ Html.div [ class "w-wheel-actions" ] (List.map view actions) ]
                           )
                    )
                , Html.ol [ class "w-wheel-queue", attribute "aria-label" "Waiting for the wheel" ]
                    (List.indexedMap
                        (\at waiting ->
                            Html.li [ class "w-wheel-item" ]
                                [ Html.span [ class "w-wheel-place cds--type-label-01" ] [ Html.text (String.fromInt (at + 1)) ]
                                , faceMark "sm" waiting.face
                                , Html.div [ class "w-wheel-said" ]
                                    [ Html.p [ class "w-wheel-who cds--type-label-01" ]
                                        [ Html.strong [] [ Html.text waiting.who ], Html.text " · ", Html.node "x-since" [ attribute "start" (String.fromFloat waiting.at), attribute "kind" "ago" ] [] ]
                                    , Html.p [ class "w-wheel-text cds--type-body-compact-01" ] [ Html.text waiting.text ]
                                    ]
                                , Html.div [ class "w-wheel-actions" ] (List.map view waiting.actions)
                                ]
                        )
                        shared.queue
                    )
                ]

        Sheet shown ->
            Ui.Os.blocks shown.heading (List.map view shown.body)

        InBar shown ->
            view (Stack Column (shown.body ++ List.map (\link -> Link { label = link.label, onPress = link.onPress }) shown.links))

        FromBar shown ->
            Ui.Chat.reminder shown

        AskingSheet shown ->
            Ui.Os.blocks shown.heading (List.map view shown.body ++ [ Ui.Os.presses shown.answers ])

        EvidenceCard card ->
            Html.node "section"
                [ class "w-evidence", attribute "aria-label" card.title ]
                [ Html.div [ class "w-evidence-head" ]
                    [ icon "security" [ class "w-evidence-icon" ]
                    , Html.h3 [ class "w-evidence-title cds--type-heading-compact-01" ] [ Html.text card.title ]
                    , Html.div [ class ("cds--tag cds--tag--sm cds--tag--" ++ colorName card.standing.color) ] [ Html.span [ class "cds--tag__label" ] [ Html.text card.standing.label ] ]
                    ]
                , Html.dl [ class "w-evidence-rows" ]
                    (List.concatMap
                        (\row ->
                            [ Html.div [ class "w-evidence-row" ]
                                [ Html.dt [ class "w-evidence-label cds--type-label-01" ] [ Html.text row.label ]
                                , Html.dd [ class "w-evidence-value" ] (List.map view row.value)
                                ]
                            ]
                        )
                        card.rows
                    )
                , Html.div [ class "w-evidence-actions" ] (List.map view card.actions)
                ]

        Callout callout ->
            Html.div [ class ("w-callout w-callout-" ++ supportName callout.kind) ]
                (Html.p [ class "cds--type-label-01 w-callout-label" ] (Html.text callout.label :: List.concatMap (\mark -> [ Html.text " ", mark ]) (Ui.Content.madeBy callout.maker)) :: List.map view callout.body)

        Rail rail ->
            Html.node "aside" [ class "w-rail", attribute "aria-label" rail.label ] [ view rail.body ]

        Spoken said ->
            Html.div [ class "w-said" ]
                [ Html.p [ class "w-said-head cds--type-label-01" ] [ Html.span [ class "w-said-who" ] [ Html.text "You" ], Html.text " · ", Html.node "x-since" [ attribute "start" (String.fromFloat said.at), attribute "kind" "ago" ] [] ]
                , Html.p [ class "w-said-text cds--type-body-01" ] [ Html.text said.text ]
                ]

        Note note ->
            Html.p [ class "w-note cds--type-label-01" ] [ Html.text note.text, Html.text " · ", Html.node "x-since" [ attribute "start" (String.fromFloat note.at), attribute "kind" "ago" ] [] ]

        Turn turn ->
            Html.node "section" [ class "w-turn", attribute "aria-label" turn.label ] (Html.p [ class "w-turn-label cds--type-label-01" ] (Html.text turn.label :: Ui.Content.madeBy (Ui.Content.AgentMade "Written by an agent")) :: List.map view turn.body)

        Chat chat ->
            Html.div
                ([ class
                    (case chat.pick of
                        Picked ->
                            "w-row w-chat w-row-picked"

                        Unpicked ->
                            "w-row w-chat"
                    )
                 ]
                    ++ (case chat.pick of
                            Picked ->
                                [ attribute "aria-current" "true" ]

                            Unpicked ->
                                []
                       )
                    ++ Maybe.withDefault [] (Maybe.map (\message -> [ attribute "role" "button", attribute "tabindex" "0", pressing message ]) chat.run)
                )
                (Maybe.withDefault [] (Maybe.map (\shape -> [ icon (iconName shape) (class "w-row-icon" :: iconTone shape) ]) chat.icon)
                    ++ [ Html.div [ class "w-row-text" ]
                            [ Html.span [ class "w-row-title cds--type-body-compact-01" ] [ Html.text chat.title ]
                            , Html.span [ class "w-row-detail cds--type-label-01" ] [ Html.text chat.detail ]
                            ]
                       , Html.node "x-since" [ class "w-row-meta cds--type-label-01", attribute "start" (String.fromFloat chat.at), attribute "kind" "ago" ] []
                       ]
                )

        Native html ->
            html

        IconButton button ->
            Ui.blockHtml
                (Maybe.withDefault (Ui.IconButton.inert Ui.IconButton.Ghost Ui.IconButton.Small Ui.IconButton.Bottom { glyph = iconName button.icon, label = button.label })
                    (Maybe.map (\message -> Ui.IconButton.view Ui.IconButton.Ghost Ui.IconButton.Small Ui.IconButton.Bottom { glyph = iconName button.icon, label = button.label, onPress = message }) button.run)
                )

        ActButton button ->
            Ui.blockHtml
                (Maybe.withDefault (Ui.Button.inert Ui.Button.Ghost Ui.Button.Small button.label)
                    (Maybe.map (Ui.Button.view Ui.Button.Ghost Ui.Button.Small button.label) button.run)
                )
        PaneBar actions ->
            Ui.blockHtml (toolbarOf (Tuple.first (seated actions)))

        TabNav nav ->
            Html.div [ class "w-tab-nav" ]
                [ Html.node "cds-tabs"
                    [ attribute "value" nav.selected ]
                    (List.map (\label -> Html.node "cds-tab" [ attribute "value" label, Html.Events.onClick (nav.onSelect label) ] [ Html.text label ]) nav.tabs)
                ]

        Media kind shown ->
            Ui.Content.media kind shown

        Preview preview ->
            Html.node "x-preview"
                [ class "w-preview"
                , property "page" (Encode.object [ ( "url", Encode.string preview.url ), ( "title", Encode.string preview.title ) ])
                ]
                []

        PageHeader header ->
            pageHeader { title = header.title, description = header.subtitle, aside = [], actions = List.map (quiet "md" "danger-tertiary" "primary") header.actions }

        Card card ->
            Ui.blockHtml
                (Ui.Content.tile
                    [ Ui.stack Ui.Vertical
                        Ui.Spacing05
                        (Ui.Text.heading Ui.Text.H3 Ui.Text.HeadingCompact02 card.title
                            :: Ui.embed
                                (view
                                    (case peek card.body of
                                        Stack Column ((Label label) :: rest) ->
                                            if label == card.title then
                                                Stack Column rest

                                            else
                                                card.body

                                        Embedded embedded ->
                                            case peek embedded.body of
                                                Stack Column ((Label label) :: rest) ->
                                                    if label == card.title then
                                                        Embedded { embedded | body = Stack Column rest }

                                                    else
                                                        card.body

                                                _ ->
                                                    card.body

                                        _ ->
                                            card.body
                                    )
                                )
                            :: (if List.isEmpty card.footer then
                                    []

                                else
                                    [ Ui.stack Ui.Horizontal Ui.Spacing03 (List.map (Ui.embed << view) card.footer) ]
                               )
                        )
                    ]
                )

        EmptyState empty ->
            Ui.blockHtml
                (Ui.Products.emptyState (emptyKind empty.kind)
                    Ui.Products.SmallEmpty
                    (case empty.density of
                        Dense ->
                            Ui.Products.WordsOnly

                        Roomy ->
                            Ui.Products.Illustrated
                    )
                    { title = empty.title
                    , subtitle = empty.text
                    , actions = List.filterMap (\action -> case peek action of
                                                            Link _ -> Nothing

                                                            _ -> Just (Ui.embed (view action))) empty.actions
                    , links = List.filterMap (\action -> case peek action of
                                                          Link _ -> Just (Ui.embed (view action))

                                                          _ -> Nothing) empty.actions
                    }
                )

        BigNumber number ->
            Html.node "cds-big-number"
                [ class (toneName number.tone)
                , attribute "label"
                    (if String.isEmpty number.unit then
                        number.label

                     else
                        number.label ++ ", " ++ number.unit
                    )
                , attribute "value" (String.fromFloat number.value)
                , attribute "fraction-digits"
                    (if toFloat (round number.value) == number.value then
                        "0"

                     else
                        "1"
                    )
                ]
                []

        Indicator indicator ->
            Ui.blockHtml (Ui.Status.indicator (indicatorOf indicator.state) indicator.label)

        Form form ->
            Ui.blockHtml
                (fieldColumn
                    [ Ui.embed
                        (Html.node "cds-form"
                            (Maybe.withDefault []
                                (Maybe.map
                                    (\submit ->
                                        [ Html.Events.preventDefaultOn "keydown"
                                            (Decode.map3 (\pressed typed composing -> ( pressed, typed, composing ))
                                                (Decode.field "key" Decode.string)
                                                (Decode.maybe (Decode.at [ "target", "dataset", "typed" ] Decode.string))
                                                (Decode.oneOf [ Decode.field "isComposing" Decode.bool, Decode.succeed False ])
                                                |> Decode.andThen
                                                    (\( pressed, typed, composing ) ->
                                                        case ( pressed, typed, composing ) of
                                                            ( "Enter", Just _, False ) ->
                                                                Decode.succeed ( submit, True )
            
                                                            _ ->
                                                                Decode.fail pressed
                                                    )
                                            )
                                        ]
                                    )
                                    form.submit
                                )
                            )
                            [ Ui.blockHtml (Ui.stack Ui.Vertical Ui.Spacing06 (List.map (\field -> Ui.embed (Html.node "cds-form-item" [] [ view field ])) form.fields)) ]
                        )
                    ]
                )

        Toolbar items ->
            let
                ( held, others ) =
                    seated items
            in
            case ( held, others ) of
                ( [], _ ) ->
                    stack Column others

                ( _, [] ) ->
                    Ui.blockHtml (toolbarOf held)

                _ ->
                    Ui.blockHtml (Ui.stack Ui.Vertical Ui.Spacing05 [ Ui.embed (stack Column others), toolbarOf held ])

        Timeline moments ->
            Html.node "cds-progress-indicator"
                [ attribute "vertical" "" ]
                (List.map
                    (\moment -> Html.node "cds-progress-step" [ attribute "label" moment.label, attribute "description" moment.note, attribute "secondary-label" moment.note, attribute "state" (stepName moment.step) ] [])
                    moments
                )

        Modal modal ->
            Html.node "cds-modal"
                ([ attribute "size" "sm"
                 , Html.Events.on "cds-modal-closed" (Decode.succeed modal.onClose)
                 ]
                    ++ (case modal.stakes of
                            Safe ->
                                []

                            Destructive ->
                                [ attribute "alert" "", attribute "danger" "" ]
                       )
                    ++ (case modal.open of
                            On ->
                                [ attribute "open" "" ]

                            Off ->
                                []
                       )
                )
                [ Html.node "cds-modal-header" [] [ Html.node "cds-modal-close-button" [] [], Html.node "cds-modal-heading" [] [ Html.text modal.title ] ]
                , Html.node "cds-modal-body" [] [ view modal.body ]
                , Html.node "cds-modal-footer"
                    []
                    [ Html.node "cds-modal-footer-button" [ attribute "kind" "secondary", attribute "data-modal-close" "" ] [ Html.text "Cancel" ]
                    , Html.node "cds-modal-footer-button"
                        [ attribute "kind"
                            (case modal.stakes of
                                Safe ->
                                    "primary"

                                Destructive ->
                                    "danger"
                            )
                        , Html.Events.onClick modal.onConfirm
                        ]
                        [ Html.text modal.confirm ]
                    ]
                ]


quiet : String -> String -> String -> Widget msg -> Html msg
quiet size danger plain content =
    case peek content of
        Button button ->
            Html.node "cds-button"
                [ attribute "kind"
                    (case button.tone of
                        Danger ->
                            danger

                        Accent ->
                            plain

                        _ ->
                            "ghost"
                    )
                , attribute "size" size
                , Html.Events.onClick button.onPress
                ]
                [ Html.text button.label ]

        _ ->
            view content


present : List (Widget msg) -> List (Widget msg)
present children =
    List.concatMap
        (\child ->
            case peek child of
                Stack direction items ->
                    case present items of
                        [] ->
                            []

                        kept ->
                            [ Stack direction kept ]

                _ ->
                    [ child ]
        )
        children


pageHeader : { title : String, description : String, aside : List (Html msg), actions : List (Html msg) } -> Html msg
pageHeader header =
    Html.div [ class "cds--page-header" ]
        [ Html.div [ class "cds--page-header__content" ]
            [ Html.div [ class "cds--css-grid cds--css-grid--full-width cds--css-grid--narrow" ]
                [ Html.div [ class "cds--css-grid-column cds--sm:col-span-4 cds--md:col-span-8 cds--lg:col-span-16" ]
                    (Html.div [ class "cds--page-header__content__title-wrapper" ]
                        [ Html.div [ class "cds--page-header__content__start" ]
                            [ Html.div [ class "cds--page-header__content__title-container" ]
                                [ Html.h1 [ class "cds--page-header__content__title" ] [ Html.text header.title ] ]
                            ]
                        , Html.div [ class "cds--page-header__content__page-actions" ] header.actions
                        ]
                        :: (if String.isEmpty header.description then
                                []

                            else
                                [ Html.p [ class "cds--page-header__content__body tone-muted" ] [ Html.text header.description ] ]
                           )
                        ++ (if List.isEmpty header.aside then
                                []

                            else
                                [ Html.div [ class "cds--stack-horizontal cds--stack-scale-3 w-page-tags" ] header.aside ]
                           )
                    )
                ]
            ]
        ]

page : Density -> String -> Widget msg -> Html msg
page density pane widget =
    let
        ( title, inner ) =
            case peek widget of
                Screen screen ->
                    ( screen.title, peek screen.body )

                other ->
                    ( "", other )

        ( header, sections, named ) =
            case inner of
                Stack Column ((PageHeader found) :: rest) ->
                    ( found, rest, List.filter (\own -> own /= title && not (String.isEmpty own)) [ found.title ] )

                Stack Column ((PaneBar actions) :: rest) ->
                    ( { title = pane, subtitle = "", actions = actions }, rest, [ pane ] )

                other ->
                    ( { title = title, subtitle = "", actions = [] }, [ other ], [] )

        flat =
            present
                (List.concatMap
                    (\section ->
                        case peek section of
                            Stack Column items ->
                                items

                            other ->
                                [ other ]
                    )
                    sections
                )

        last =
            List.map peek (List.take 1 (List.reverse flat))
    in
    Html.div [ class "w-page" ]
        [ case ( density, ( header.title, header.subtitle, header.actions ) ) of
            ( _, ( "", "", [] ) ) ->
                Html.text ""

            ( Roomy, _ ) ->
                pageHeader { title = header.title, description = header.subtitle, aside = [], actions = List.map (quiet "md" "danger-tertiary" "primary") header.actions }

            ( Dense, _ ) ->
                case ( named, header.subtitle, header.actions ) of
                    ( [], "", [] ) ->
                        Html.text ""

                    _ ->
                        Html.div [ class "w-page-bar" ]
                            (List.map (\own -> Html.h2 [ class "cds--type-heading-compact-01 w-page-bar-title" ] [ Html.text own ]) named
                                ++ [ Html.p [ class "cds--type-label-01 tone-muted w-page-bar-said" ] [ Html.text header.subtitle ]
                                   , Html.div [ class "w-page-bar-actions" ] (List.map (quiet "sm" "danger-tertiary" "primary") header.actions)
                                   ]
                            )
        , case ( List.map peek flat, last ) of
            ( [ Canvas _ ], _ ) ->
                Html.div [ class "w-page-canvas" ] (List.map view flat)

            ( _, (Terminal _) :: _ ) ->
                Html.div [ class "w-page-fill" ] (List.map view flat)

            ( _, (Preview _) :: _ ) ->
                Html.div [ class "w-page-fill" ] (List.map view flat)

            ( _, (Editor _) :: _ ) ->
                Html.div [ class "w-page-fill" ] (List.map view flat)

            _ ->
                Html.div [ class "cds--css-grid cds--css-grid--full-width cds--css-grid--narrow w-page-body" ]
                    [ Html.div [ class "cds--css-grid-column cds--sm:col-span-4 cds--md:col-span-8 cds--lg:col-span-16" ]
                        [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ] (List.map view flat) ]
                    ]
        ]


liveTile : Wiring msg -> Decode.Value -> Maybe { badge : Maybe Int, faces : List ( String, List (Widget msg) ) }
liveTile wiring tree =
    let
        face index =
            Decode.map2 Tuple.pair
                (Decode.field "size" Decode.string)
                (Decode.field "frames"
                    (Decode.list Decode.value
                        |> Decode.map
                            (List.indexedMap
                                (\frame json -> Wired wiring [ Encode.int 1, Encode.string "faces", Encode.int index, Encode.string "frames", Encode.int frame ] json)
                            )
                    )
                )

        tile =
            Decode.index 0 Decode.string
                |> Decode.andThen
                    (\tag ->
                        if tag == "LiveTile" then
                            Decode.index 1
                                (Decode.map2 (\badge faces -> { badge = badge, faces = faces })
                                    (Decode.field "badge" (Decode.oneOf [ Decode.index 1 Decode.int |> Decode.map Just, Decode.succeed Nothing ]))
                                    (Decode.field "faces"
                                        (Decode.list Decode.value
                                            |> Decode.map (List.indexedMap (\index json -> Result.toMaybe (Decode.decodeValue (face index) json)))
                                            |> Decode.map (List.filterMap identity)
                                        )
                                    )
                                )

                        else
                            Decode.fail tag
                    )
    in
    Result.toMaybe (Decode.decodeValue tile tree)


fromWire : Wiring msg -> List Encode.Value -> Decode.Decoder (Widget msg)
fromWire wiring path =
    decoded (Levels 2) wiring path


whole : Wiring msg -> Decode.Decoder (Widget msg)
whole wiring =
    decoded Whole wiring []


{-| How deep a decoder goes before it leaves nodes `Wired`.
-}
type Depth
    = Levels Int
    | Whole


sheetOf : Widget msg -> Maybe { opener : Opener, heading : String, body : List (Widget msg), asks : Maybe { answers : List (Ui.Os.Press msg), dismiss : msg } }
sheetOf widget =
    case opened (Levels 2) widget of
        Sheet found ->
            Just { opener = found.opener, heading = found.heading, body = found.body, asks = Nothing }

        AskingSheet found ->
            Just { opener = found.opener, heading = found.heading, body = found.body, asks = Just { answers = found.answers, dismiss = found.dismiss } }

        _ ->
            Nothing


barredOf : { key : String, title : String } -> Widget msg -> Maybe (Ui.Os.Barred msg)
barredOf app widget =
    case opened (Levels 2) widget of
        InBar found ->
            Just { key = app.key, title = app.title, glyph = found.glyph, reading = found.reading, turn = Ui.Os.Waits { body = List.map view found.body, links = found.links } }

        FromBar found ->
            Just { key = app.key, title = app.title, glyph = found.glyph, reading = found.reading, turn = Ui.Os.Asks { heading = found.heading, text = found.text, go = found.go, others = found.others } }

        _ ->
            Nothing


peek : Widget msg -> Widget msg
peek widget =
    case opened (Levels 1) widget of
        Stack direction (first :: rest) ->
            Stack direction (opened (Levels 2) first :: rest)

        decodedNode ->
            decodedNode


menuEntry : MenuItem msg -> Html msg
menuEntry item =
    case item of
        Pressing pressing ->
            Html.node "cds-menu-item" [ attribute "label" pressing.label, Html.Events.onClick pressing.onPress ] []

        Copying copying ->
            Html.node "cds-menu-item" [ attribute "label" copying.label, attribute "data-copy" copying.text ] []


opened : Depth -> Widget msg -> Widget msg
opened depth widget =
    case widget of
        Wired wiring path json ->
            Result.withDefault (Code ("This part of the widget does not decode: " ++ Encode.encode 0 json)) (Decode.decodeValue (decoded depth wiring path) json)

        _ ->
            widget


wired : Hooks msg -> String -> String -> Local -> Dict String Hosted -> Maybe (Compositor msg) -> String -> Decode.Value -> Html msg
wired hooks widget scope local embeds compositor path json =
    view (opened (Levels 2) (Wired { hooks = hooks, widget = widget, scope = scope, local = local, embeds = embeds, compositor = compositor } (Result.withDefault [] (Decode.decodeString (Decode.list Decode.value) path)) json))


beside : Maybe Decode.Value -> Widget msg -> Widget msg -> Widget msg
beside control aside widget =
    let
        steps =
            Maybe.withDefault [] (Maybe.andThen (Result.toMaybe << Decode.decodeValue (Decode.list (Decode.oneOf [ Decode.map Just Decode.int, Decode.succeed Nothing ]))) control)

        placed path node =
            case ( path, opened (Levels 1) node ) of
                ( (Just 2) :: (Just index) :: rest, Stack direction children ) ->
                    Maybe.andThen
                        (\held ->
                            case ( placed rest held, direction ) of
                                ( Just inner, _ ) ->
                                    Just (Stack direction (List.take index children ++ inner :: List.drop (index + 1) children))

                                ( Nothing, Column ) ->
                                    Just (Stack Column (List.take (index + 1) children ++ aside :: List.drop (index + 1) children))

                                ( Nothing, Row ) ->
                                    Nothing
                        )
                        (List.head (List.drop index children))

                _ ->
                    Nothing
    in
    Maybe.withDefault (Stack Column [ aside, widget ]) (placed steps widget)


afterFirst : Widget msg -> Widget msg
afterFirst widget =
    case widget of
        Wired wiring path json ->
            Native (Html.Lazy.lazy8 wiredAfterFirst wiring.hooks wiring.widget wiring.scope wiring.local wiring.embeds wiring.compositor (Encode.encode 0 (Encode.list identity path)) json)

        _ ->
            case peek widget of
                Stack direction (_ :: rest) ->
                    Stack direction rest

                other ->
                    other


wiredItem : Hooks msg -> String -> String -> Local -> Dict String Hosted -> Maybe (Compositor msg) -> String -> Decode.Value -> Html msg
wiredItem hooks widget scope local embeds compositor path json =
    keyedItem (Wired { hooks = hooks, widget = widget, scope = scope, local = local, embeds = embeds, compositor = compositor } (Result.withDefault [] (Decode.decodeString (Decode.list Decode.value) path)) json)


keyedItem : Widget msg -> Html msg
keyedItem body =
    Maybe.withDefault (Html.text "") (Maybe.map view (List.head (present [ body ])))


wiredAfterFirst : Hooks msg -> String -> String -> Local -> Dict String Hosted -> Maybe (Compositor msg) -> String -> Decode.Value -> Html msg
wiredAfterFirst hooks widget scope local embeds compositor path json =
    case opened (Levels 2) (Wired { hooks = hooks, widget = widget, scope = scope, local = local, embeds = embeds, compositor = compositor } (Result.withDefault [] (Decode.decodeString (Decode.list Decode.value) path)) json) of
        Stack direction (_ :: rest) ->
            view (Stack direction rest)

        other ->
            view other


decoded : Depth -> Wiring msg -> List Encode.Value -> Decode.Decoder (Widget msg)
decoded depth wiring path =
    let
        (Hooks hooks) =
            wiring.hooks

        at index decoder =
            Decode.index index decoder

        int =
            Encode.int

        key =
            Encode.string

        child steps =
            case depth of
                Levels 1 ->
                    Decode.map (Wired wiring (path ++ steps)) Decode.value

                Levels levels ->
                    Decode.lazy (\_ -> decoded (Levels (levels - 1)) wiring (path ++ steps))

                Whole ->
                    Decode.lazy (\_ -> decoded Whole wiring (path ++ steps))

        text name =
            Decode.field name Decode.string

        float name =
            Decode.field name Decode.float

        integer name =
            Decode.field name Decode.int

        strings name =
            Decode.field name (Decode.list Decode.string)

        pressed steps =
            hooks.press wiring.widget (path ++ steps)

        sent steps =
            hooks.submit wiring.widget (path ++ steps)

        typing steps =
            ( hooks.typed wiring.widget (path ++ steps), Dict.get (Typing.key wiring.widget (path ++ steps)) wiring.local.typed )

        nullary decoders =
            Decode.string
                |> Decode.andThen
                    (\tag ->
                        List.filterMap
                            (\( name, value ) ->
                                if name == tag then
                                    Just value

                                else
                                    Nothing
                            )
                            decoders
                            |> List.head
                            |> Maybe.map Decode.succeed
                            |> Maybe.withDefault (Decode.fail ("unknown " ++ tag))
                    )

        weightOf =
            nullary [ ( "Leading", Ui.Os.Lead ), ( "Plain", Ui.Os.Plain ), ( "Bordered", Ui.Os.Outlined ), ( "Quiet", Ui.Os.Light ), ( "Risky", Ui.Os.Risky ), ( "Destroying", Ui.Os.Destroys ) ]

        clockOf =
            at 0 Decode.string
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "CountsTo" ->
                                at 1 (Decode.map Ui.Os.Running (integer "until"))

                            "StandsAt" ->
                                at 1 (Decode.map Ui.Os.Standing (integer "left"))

                            _ ->
                                Decode.fail ("unknown clock " ++ tag)
                    )

        readingOf =
            at 0 Decode.string
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "Says" ->
                                Decode.map Ui.Os.Says (at 1 Decode.string)

                            "Clocks" ->
                                Decode.map Ui.Os.Clocks (at 1 clockOf)

                            _ ->
                                Decode.fail ("unknown reading " ++ tag)
                    )

        taps name =
            Decode.field name (indexed (\index -> Decode.map (\label -> { label = label, onPress = pressed [ int 1, key name, int index, key "onPress" ] }) (text "label")))

        openerOf =
            Decode.oneOf
                [ nullary [ ( "OpenedByShare", OpenedByShare ) ]
                , at 0 Decode.string
                    |> Decode.andThen
                        (\tag ->
                            case tag of
                                "OpenedByFace" ->
                                    Decode.map OpenedByFace (at 1 Decode.string)

                                _ ->
                                    Decode.map OpenedByWords (at 1 Decode.string)
                        )
                ]

        inkOf =
            Decode.map
                (\color ->
                    case color of
                        Red ->
                            Ui.Os.Red

                        Magenta ->
                            Ui.Os.Magenta

                        Purple ->
                            Ui.Os.Purple

                        Blue ->
                            Ui.Os.Blue

                        Cyan ->
                            Ui.Os.Cyan

                        Teal ->
                            Ui.Os.Teal

                        Green ->
                            Ui.Os.Green

                        _ ->
                            Ui.Os.Gray
                )
                colorOf

        pressesAt steps =
            indexed (\index -> Decode.map2 (\label weight -> { label = label, weight = weight, onPress = pressed (steps ++ [ int index, key "onPress" ]) }) (text "label") (Decode.field "weight" weightOf))

        toneOf =
            nullary [ ( "Normal", Normal ), ( "Muted", Muted ), ( "Accent", Accent ), ( "Good", Good ), ( "Attention", Attention ), ( "Danger", Danger ) ]

        stateOf =
            nullary [ ( "Running", Running ), ( "Queued", Queued ), ( "Done", Done ), ( "NeedsYou", NeedsYou ), ( "Failed", Failed ), ( "Stopped", Stopped ) ]

        directionOf =
            nullary [ ( "Row", Row ), ( "Column", Column ) ]

        supportOf =
            nullary [ ( "Info", Info ), ( "Success", Success ), ( "Warning", Warning ), ( "Error", Error ) ]

        switchOf =
            nullary [ ( "On", On ), ( "Off", Off ) ]

        colorOf =
            nullary [ ( "Red", Red ), ( "Magenta", Magenta ), ( "Purple", Purple ), ( "Blue", Blue ), ( "Cyan", Cyan ), ( "Teal", Teal ), ( "Green", Green ), ( "Gray", Gray ), ( "CoolGray", CoolGray ), ( "WarmGray", WarmGray ) ]

        progressOf =
            nullary [ ( "Complete", Complete ), ( "Current", Current ), ( "Incomplete", Incomplete ), ( "Invalid", Invalid ) ]

        faceOf =
            Decode.map5 (\name being state detail lit -> { name = name, being = being, state = state, detail = detail, lit = lit })
                (text "name")
                (Decode.field "being"
                    (at 0 Decode.string
                        |> Decode.andThen
                            (\tag ->
                                case tag of
                                    "Person" ->
                                        Decode.map Person (at 1 (nullary [ ( "Orange", Orange ), ( "Rose", Rose ), ( "Coral", Coral ), ( "Gold", Gold ), ( "Clay", Clay ) ]))

                                    _ ->
                                        Decode.map Agent (at 1 colorOf)
                            )
                    )
                )
                (Decode.field "state" (Decode.oneOf [ Decode.map Just (at 1 iconOf), Decode.succeed Nothing ]))
                (text "detail")
                (Decode.field "lit" (nullary [ ( "Picked", Picked ), ( "Unpicked", Unpicked ) ]))

        indexed decode =
            Decode.list Decode.value
                |> Decode.andThen
                    (\nested ->
                        List.indexedMap
                            (\index item ->
                                case Decode.decodeValue (decode index) item of
                                    Ok widget ->
                                        Decode.succeed widget

                                    Err error ->
                                        Decode.fail (Decode.errorToString error)
                            )
                            nested
                            |> List.foldr (Decode.map2 (::)) (Decode.succeed [])
                    )

        children steps =
            indexed (\index -> child (steps ++ [ int index ]))

        cells name =
            Decode.field name (indexed (\row -> indexed (\cell -> child [ int 1, key name, int row, int cell ])))

        panels =
            Decode.field "panels"
                (indexed
                    (\index ->
                        Decode.map3 Panel
                            (text "label")
                            (Decode.field "aside" (children [ int 1, key "panels", int index, key "aside" ]))
                            (Decode.field "body" (child [ int 1, key "panels", int index, key "body" ]))
                    )
                )

        selection =
            Decode.field "onSelect" (Decode.oneOf [ Decode.map (\_ -> Just (sent [ int 1, key "onSelect", int 1 ])) (Decode.list Decode.value), Decode.succeed Nothing ])

        items steps =
            indexed (\index -> Decode.map (\label -> { label = label, onPress = pressed (steps ++ [ int index, key "onPress" ]) }) (text "label"))

        media kind =
            at 1
                (Decode.map2
                    (\address label ->
                        if List.any (\route -> String.startsWith (route ++ wiring.widget ++ "/") address) [ "clips/", "media/" ] && String.all (\char -> Char.isAlphaNum char || String.contains (String.fromChar char) "/-_.?=") address then
                            Media kind { address = address, label = label, start = Dict.get address wiring.local.played, started = hooks.started address }

                        else
                            Text Muted "This is not one of this widget's own addresses."
                    )
                    (text "address")
                    (text "label")
                )

        scoped =
            wiring.scope
                ++ String.concat
                    (List.map
                        (\step -> "-" ++ Result.withDefault "" (Decode.decodeValue (Decode.oneOf [ Decode.string, Decode.map String.fromInt Decode.int ]) step))
                        path
                    )

        choice =
            Decode.map3 (\label options selected -> { label = label, options = options, selected = selected, onPick = sent [ int 1, key "onPick" ] })
                (text "label")
                (strings "options")
                (text "selected")

        range =
            Decode.map5 (\label value low high step -> { label = label, value = value, min = low, max = high, step = step, onChange = sent [ int 1, key "onChange" ] })
                (text "label")
                (float "value")
                (float "min")
                (float "max")
                (float "step")

        branchOf _ =
            at 1
                (Decode.map6 (\id label shape branches fold change -> Branch { id = id, label = label, icon = shape, children = branches, fold = fold, change = change })
                    (text "id")
                    (text "label")
                    (Decode.field "icon" (Decode.oneOf [ Decode.map Just (at 1 iconOf), Decode.succeed Nothing ]))
                    (Decode.field "children" (Decode.list (Decode.lazy branchOf)))
                    (Decode.oneOf [ Decode.field "fold" (nullary [ ( "Expanded", Expanded ), ( "Collapsed", Collapsed ) ]), Decode.succeed Collapsed ])
                    (Decode.oneOf
                        [ Decode.field "change"
                            (nullary
                                [ ( "Unchanged", Unchanged )
                                , ( "Modified", Modified )
                                , ( "Added", Added )
                                , ( "Untracked", Untracked )
                                , ( "Deleted", Deleted )
                                , ( "Renamed", Renamed )
                                , ( "Conflicted", Conflicted )
                                , ( "Inside", Inside )
                                ]
                            )
                        , Decode.succeed Unchanged
                        ]
                    )
                )
    in
    Decode.oneOf [ at 0 Decode.string, Decode.string ]
        |> Decode.andThen
            (\tag ->
                case tag of
                    "Stack" ->
                        Decode.map2 Stack (at 1 directionOf) (at 2 (children [ int 2 ]))

                    "Text" ->
                        Decode.map2 Text (at 1 toneOf) (at 2 Decode.string)

                    "Label" ->
                        Decode.map Label (at 1 Decode.string)

                    "Heading" ->
                        Decode.map Heading (at 1 Decode.string)

                    "Stat" ->
                        at 1 (Decode.map3 (\label value tone -> Stat { label = label, value = value, tone = tone }) (text "label") (text "value") (Decode.field "tone" toneOf))

                    "Gauge" ->
                        at 1 (Decode.map3 (\label value most -> Gauge { label = label, value = value, max = most }) (text "label") (float "value") (float "max"))

                    "Status" ->
                        Decode.map2 Status (at 1 stateOf) (at 2 Decode.string)

                    "Table" ->
                        at 1 (Decode.map2 (\names rows -> Table { columns = names, rows = rows, density = hooks.density }) (strings "columns") (cells "rows"))

                    "Button" ->
                        at 1 (Decode.map2 (\label tone -> Button { label = label, tone = tone, onPress = pressed [ int 1, key "onPress" ] }) (text "label") (Decode.field "tone" toneOf))

                    "Field" ->
                        at 1 (Decode.map (\placeholder -> Field { placeholder = placeholder, onSubmit = sent [ int 1, key "onSubmit" ] }) (text "placeholder"))

                    "Secret" ->
                        at 1
                            (Decode.map3
                                (\integration variable about -> Secret { variable = variable, about = about, onKeep = hooks.secret { integration = integration, variable = variable } })
                                (text "integration")
                                (text "variable")
                                (text "about")
                            )

                    "Tile" ->
                        Decode.map Tile (at 1 (children [ int 1 ]))

                    "ClickableTile" ->
                        at 1 (Decode.map (\body -> ClickableTile { onPress = pressed [ int 1, key "onPress" ], body = body }) (Decode.field "body" (children [ int 1, key "body" ])))

                    "Keys" ->
                        at 1
                            (Decode.map2 (\bound body -> Keys { keys = bound, body = body })
                                (Decode.field "keys" (indexed (\index -> Decode.map (\name -> { key = name, onKey = pressed [ int 1, key "keys", int index, key "onKey" ] }) (text "key"))))
                                (Decode.field "body" (child [ int 1, key "body" ]))
                            )

                    "Appear" ->
                        at 1 (Decode.field "body" (child [ int 1, key "body" ]))

                    "WaitsInBar" ->
                        at 1
                            (Decode.map4 (\drawing reading body links -> InBar { glyph = drawing, reading = reading, body = body, links = links })
                                (text "glyph")
                                (Decode.field "reading" readingOf)
                                (Decode.field "body" (children [ int 1, key "body" ]))
                                (taps "links")
                            )

                    "AsksFromBar" ->
                        at 1
                            (Decode.map6
                                (\drawing reading heading words go others ->
                                    FromBar { glyph = drawing, reading = reading, heading = heading, text = words, go = { label = go, onPress = pressed [ int 1, key "go", key "onPress" ] }, others = others }
                                )
                                (text "glyph")
                                (Decode.field "reading" readingOf)
                                (text "heading")
                                (text "text")
                                (Decode.at [ "go", "label" ] Decode.string)
                                (taps "others")
                            )

                    "Clocked" ->
                        Decode.map (Native << Ui.Os.bigClock) (at 1 clockOf)

                    "Covering" ->
                        at 1 (Decode.field "body" (child [ int 1, key "body" ]))

                    "Ticks" ->
                        at 1
                            (Decode.map2 (\every body -> Ticks { every = max 33 every, onTick = pressed [ int 1, key "onTick" ], body = body })
                                (integer "every")
                                (Decode.field "body" (child [ int 1, key "body" ]))
                            )

                    "Grid" ->
                        Decode.map Grid (at 1 (indexed (\index -> Decode.map2 (\span body -> { span = span, body = body }) (integer "span") (Decode.field "body" (child [ int 1, int index, key "body" ])))))

                    "Tabs" ->
                        at 1 (Decode.map2 (\all onSelect -> Tabs { key = scoped, panels = all, onSelect = onSelect }) panels selection)

                    "Accordion" ->
                        at 1 (Decode.map2 (\all onSelect -> Accordion { panels = all, onSelect = onSelect }) panels selection)

                    "Switcher" ->
                        at 1
                            (Decode.map2 (\all onSelect -> Switcher { key = scoped, panels = all, onSelect = onSelect })
                                (Decode.field "panels" (indexed (\index -> Decode.map2 (\label body -> { label = label, body = body }) (text "label") (Decode.field "body" (child [ int 1, key "panels", int index, key "body" ])))))
                                selection
                            )

                    "Link" ->
                        at 1 (Decode.map (\label -> Link { label = label, onPress = pressed [ int 1, key "onPress" ] }) (text "label"))

                    "Tag" ->
                        at 1
                            (Decode.map2 (\color label -> Tag { color = color, label = label })
                                (Decode.field "color" colorOf)
                                (text "label")
                            )

                    "Notification" ->
                        at 1 (Decode.map3 (\kind title subtitle -> Notification { kind = kind, title = title, subtitle = subtitle }) (Decode.field "kind" supportOf) (text "title") (text "subtitle"))

                    "Code" ->
                        Decode.map Code (at 1 Decode.string)

                    "Keyed" ->
                        Decode.map Keyed (at 1 (indexed (\index -> Decode.map2 Tuple.pair (text "key") (Decode.field "body" (child [ int 1, int index, key "body" ])))))

                    "KeyedTable" ->
                        at 1
                            (Decode.map2 (\names rows -> KeyedTable { columns = names, rows = rows, density = hooks.density })
                                (strings "columns")
                                (Decode.field "rows" (indexed (\row -> Decode.map2 Tuple.pair (text "key") (Decode.field "cells" (indexed (\at_ -> child [ int 1, key "rows", int row, key "cells", int at_ ]))))))
                            )

                    "Tooltip" ->
                        at 1 (Decode.map2 (\term definition -> Tooltip { term = term, definition = definition }) (text "term") (text "definition"))

                    "Avatar" ->
                        Decode.map Avatar (at 1 Decode.string)

                    "Steps" ->
                        Decode.map Steps
                            (at 1
                                (Decode.list
                                    (Decode.map2 (\label step -> { label = label, step = step })
                                        (text "label")
                                        (Decode.field "step" progressOf)
                                    )
                                )
                            )

                    "Calling" ->
                        Decode.map
                            (\doing ->
                                Calling
                                    { doing = doing
                                    , waits =
                                        Maybe.withDefault Unjournaled
                                            (Maybe.andThen
                                                (\hosted ->
                                                    case ( hosted.asking, hosted.calling ) of
                                                        ( asked :: _, _ ) ->
                                                            Just (ForOk asked.since)

                                                        ( [], Just call ) ->
                                                            Just (ForIntegration call)

                                                        ( [], Nothing ) ->
                                                            Nothing
                                                )
                                                (Dict.get wiring.widget wiring.embeds)
                                            )
                                    }
                            )
                            (at 1 Decode.string)

                    "InlineLoading" ->
                        at 1
                            (Decode.map2 (\state label -> InlineLoading { state = state, label = label })
                                (Decode.field "state" (nullary [ ( "Active", Active ), ( "Finished", Finished ), ( "Errored", Errored ), ( "Inactive", Inactive ) ]))
                                (text "label")
                            )

                    "Skeleton" ->
                        Decode.map Skeleton (at 1 Decode.int)

                    "StructuredList" ->
                        at 1 (Decode.map2 (\names rows -> StructuredList { columns = names, rows = rows }) (strings "columns") (cells "rows"))

                    "ContainedList" ->
                        at 1 (Decode.map2 (\label all -> ContainedList { label = label, items = all }) (text "label") (Decode.field "items" (children [ int 1, key "items" ])))

                    "Bullets" ->
                        Decode.map Bullets (at 1 (children [ int 1 ]))

                    "Numbered" ->
                        Decode.map Numbered (at 1 (children [ int 1 ]))

                    "Tree" ->
                        at 1
                            (Decode.map2 (\label branches -> Tree { label = label, branches = branches, onSelect = sent [ int 1, key "onSelect" ], key = scoped, folds = wiring.local.folds, onFold = hooks.fold, density = hooks.density })
                                (text "label")
                                (Decode.field "branches" (Decode.list (branchOf ())))
                            )

                    "Pagination" ->
                        at 1
                            (Decode.map3 (\current size total -> Pagination { page = current, size = size, total = total, onPage = sent [ int 1, key "onPage" ] })
                                (integer "page")
                                (integer "size")
                                (integer "total")
                            )

                    "Breadcrumb" ->
                        Decode.map Breadcrumb (at 1 (items [ int 1 ]))

                    "TextArea" ->
                        at 1 (Decode.map (\placeholder -> TextArea { placeholder = placeholder, onSubmit = sent [ int 1, key "onSubmit" ] }) (text "placeholder"))

                    "Search" ->
                        at 1 (Decode.map (\placeholder -> Search { placeholder = placeholder, onSearch = sent [ int 1, key "onSearch" ] }) (text "placeholder"))

                    "Toggle" ->
                        at 1 (Decode.map2 (\label state -> Toggle { label = label, state = state, onToggle = sent [ int 1, key "onToggle" ] }) (text "label") (Decode.field "state" switchOf))

                    "Checkbox" ->
                        at 1 (Decode.map2 (\label state -> Checkbox { label = label, state = state, onCheck = sent [ int 1, key "onCheck" ] }) (text "label") (Decode.field "state" switchOf))

                    "Radio" ->
                        Decode.map Radio (at 1 choice)

                    "Select" ->
                        Decode.map2 (\found helper -> Select { choice = found, helper = helper }) (at 1 choice) (at 1 (Decode.oneOf [ text "helper", Decode.succeed "" ]))

                    "TableSearch" ->
                        Decode.map TableSearch (at 1 Decode.string)

                    "DataTable" ->
                        at 1
                            (Decode.map6
                                (\title description toolbar names rows pick ->
                                    DataTable { title = title, description = description, toolbar = toolbar, columns = names, rows = rows, pick = pick (List.map Tuple.first rows), density = hooks.density }
                                )
                                (text "title")
                                (text "description")
                                (Decode.field "toolbar" (children [ int 1, key "toolbar" ]))
                                (strings "columns")
                                (Decode.field "rows" (indexed (\row -> Decode.map2 Tuple.pair (text "key") (Decode.field "cells" (indexed (\at_ -> child [ int 1, key "rows", int row, key "cells", int at_ ]))))))
                                (Decode.field "selection"
                                    (Decode.oneOf
                                        [ at 1
                                            (Decode.map2
                                                (\host fallback keys ->
                                                    Maybe.withDefault NoRowPick
                                                        (Maybe.map
                                                            (\compositor ->
                                                                RowPicked
                                                                    { picked = Maybe.withDefault fallback (Maybe.andThen (\found -> if List.member found keys then Just found else Nothing) (compositor.chosen host))
                                                                    , onPick = \row -> compositor.act (Choose host row)
                                                                    }
                                                            )
                                                            wiring.compositor
                                                        )
                                                )
                                                (text "host")
                                                (text "fallback")
                                            )
                                        , Decode.succeed (\_ -> NoRowPick)
                                        ]
                                    )
                                )
                            )

                    "Dropdown" ->
                        Decode.map Dropdown (at 1 choice)

                    "ComboBox" ->
                        Decode.map ComboBox (at 1 choice)

                    "MultiSelect" ->
                        at 1
                            (Decode.map3 (\label options selected -> MultiSelect { label = label, options = options, selected = selected, onPick = sent [ int 1, key "onPick" ] })
                                (text "label")
                                (strings "options")
                                (strings "selected")
                            )

                    "NumberInput" ->
                        Decode.map NumberInput (at 1 range)

                    "Slider" ->
                        Decode.map Slider (at 1 range)

                    "DatePicker" ->
                        at 1 (Decode.map2 (\label value -> DatePicker { label = label, value = value, onDate = sent [ int 1, key "onDate" ] }) (text "label") (text "value"))

                    "OverflowMenu" ->
                        Decode.map OverflowMenu
                            (at 1
                                (indexed
                                    (\index ->
                                        at 0 Decode.string
                                            |> Decode.andThen
                                                (\entry ->
                                                    case entry of
                                                        "Pressing" ->
                                                            at 1 (Decode.map (\label -> Pressing { label = label, onPress = pressed [ int 1, int index, int 1, key "onPress" ] }) (text "label"))

                                                        "Copying" ->
                                                            at 1 (Decode.map2 (\label copied -> Copying { label = label, text = copied }) (text "label") (text "text"))

                                                        other ->
                                                            Decode.fail ("unknown menu item " ++ other)
                                                )
                                    )
                                )
                            )

                    "MenuButton" ->
                        at 1 (Decode.map2 (\label all -> MenuButton { label = label, items = all }) (text "label") (Decode.field "items" (items [ int 1, key "items" ])))

                    "Plot" ->
                        Decode.map Plot (at 1 Decode.value)

                    "Labelled" ->
                        at 1
                            (Decode.map3 (\pitch rows body -> Labelled { pitch = pitch, rows = rows, body = body })
                                (integer "pitch")
                                (Decode.field "rows" (Decode.list (Decode.map2 (\label note -> { label = label, note = note }) (text "label") (text "note"))))
                                (Decode.field "body" (child [ int 1, key "body" ]))
                            )

                    "Drawing" ->
                        at 1 (Decode.map (\drawing -> Drawing { drawing = drawing, onPointer = Maybe.map (\steps -> hooks.pointer wiring.widget (path ++ int 1 :: steps)) (Drawing.handler drawing) }) Drawing.decoder)

                    "Source" ->
                        at 1 (Decode.map3 (\file language body -> Source { path = file, language = language, text = body }) (text "path") (text "language") (text "text"))

                    "Diff" ->
                        at 1
                            (Decode.map4 (\file language before after -> Diff { file = file, language = language, before = before, after = after })
                                (text "file")
                                (Decode.oneOf [ text "language", Decode.succeed "" ])
                                (text "before")
                                (text "after")
                            )

                    "Glyph" ->
                        Decode.map Glyph (at 1 iconOf)

                    "ExternalLink" ->
                        at 1 (Decode.map2 (\label url -> ExternalLink { label = label, url = url }) (text "label") (text "url"))

                    "Editable" ->
                        at 1
                            (Decode.map3 (\file language body -> Editable { path = file, language = language, text = body, onChange = sent [ int 1, key "onChange" ], onSave = sent [ int 1, key "onSave" ] })
                                (text "path")
                                (text "language")
                                (text "text")
                            )

                    "Sticky" ->
                        at 1 (Decode.map2 (\kind body -> Sticky { kind = kind, text = body }) (Decode.field "kind" supportOf) (text "text"))

                    "Screen" ->
                        at 1 (Decode.map2 (\title body -> Screen { title = title, body = body }) (text "title") (Decode.field "body" (child [ int 1, key "body" ])))

                    "Sheet" ->
                        at 1
                            (Decode.map3 (\opener heading body -> Sheet { opener = opener, heading = heading, body = body })
                                (Decode.field "opener" openerOf)
                                (text "heading")
                                (Decode.field "body" (children [ int 1, key "body" ]))
                            )

                    "Asking" ->
                        at 1
                            (Decode.map4 (\opener heading body answers -> AskingSheet { opener = opener, heading = heading, body = body, answers = answers, dismiss = pressed [ int 1, key "dismiss" ] })
                                (Decode.field "opener" openerOf)
                                (text "heading")
                                (Decode.field "body" (children [ int 1, key "body" ]))
                                (Decode.field "answers" (pressesAt [ int 1, key "answers" ]))
                            )

                    "Paragraph" ->
                        Decode.map (\phrases -> Native (Ui.Os.paragraph phrases))
                            (at 1
                                (Decode.list
                                    (at 0 Decode.string
                                        |> Decode.andThen
                                            (\constructor ->
                                                case constructor of
                                                    "Mono" ->
                                                        Decode.map Ui.Os.Mono (at 1 Decode.string)

                                                    _ ->
                                                        Decode.map Ui.Os.Prose (at 1 Decode.string)
                                            )
                                    )
                                )
                            )

                    "Lede" ->
                        Decode.map (\words -> Native (Ui.Os.lede words)) (at 1 Decode.string)

                    "Section" ->
                        at 1 (Decode.map2 (\title body -> Native (Ui.Os.section title (List.map view body))) (text "title") (Decode.field "body" (children [ int 1, key "body" ])))

                    "Listing" ->
                        at 1
                            (indexed
                                (\row ->
                                    at 0 Decode.string
                                        |> Decode.andThen
                                            (\constructor ->
                                                case constructor of
                                                    "Confirming" ->
                                                        at 1
                                                            (Decode.map3 (\question detail presses -> Ui.Os.Confirm { question = question, detail = detail, presses = presses })
                                                                (text "question")
                                                                (text "detail")
                                                                (Decode.field "presses" (pressesAt [ int 1, int row, int 1, key "presses" ]))
                                                            )

                                                    _ ->
                                                        at 1
                                                            (Decode.map4 (\leader title detail presses -> Ui.Os.Lined { leader = leader, title = title, detail = detail, presses = presses })
                                                                (Decode.field "lead"
                                                                    (Decode.oneOf
                                                                        [ nullary [ ( "LeadNone", Ui.Os.Unled ) ]
                                                                        , at 0 Decode.string
                                                                            |> Decode.andThen
                                                                                (\lead ->
                                                                                    case lead of
                                                                                        "LeadFace" ->
                                                                                            Decode.map Ui.Os.Faced (at 1 Decode.string)

                                                                                        "LeadPerson" ->
                                                                                            at 1 (Decode.map2 (\name ink -> Ui.Os.Personed { name = name, colour = ink }) (text "name") (Decode.field "color" inkOf))

                                                                                        _ ->
                                                                                            Decode.map (Ui.Os.Glyphed << iconName) (at 1 iconOf)
                                                                                )
                                                                        ]
                                                                    )
                                                                )
                                                                (text "title")
                                                                (text "detail")
                                                                (Decode.field "presses" (pressesAt [ int 1, int row, int 1, key "presses" ]))
                                                            )
                                            )
                                )
                                |> Decode.map (\lines -> Native (Ui.Os.listing lines))
                            )

                    "Fact" ->
                        at 1
                            (Decode.map6
                                (\shape tone title detail cautions presses ->
                                    Native
                                        (Ui.Os.fact
                                            { glyph = iconName shape
                                            , hue =
                                                case tone of
                                                    Attention ->
                                                        Ui.Os.Amber

                                                    _ ->
                                                        Ui.Os.Ink
                                            , title = title
                                            , detail = detail
                                            , cautions = cautions
                                            , presses = presses
                                            }
                                        )
                                )
                                (Decode.field "icon" iconOf)
                                (Decode.field "tone" toneOf)
                                (text "title")
                                (text "detail")
                                (strings "cautions")
                                (Decode.field "presses" (pressesAt [ int 1, key "presses" ]))
                            )

                    "WaitingTile" ->
                        at 1
                            (Decode.map4 (\count rows sources change -> Native (Ui.Os.waitingTile { count = count, rows = rows, sources = sources, change = change }))
                                (integer "count")
                                (Decode.field "rows" (Decode.list (Decode.map3 (\source title age -> { source = source, title = title, age = age }) (text "source") (text "title") (text "age"))))
                                (Decode.field "sources" (Decode.list (Decode.map2 (\source title -> { source = source, title = title }) (text "source") (text "title"))))
                                (Decode.field "change"
                                    (Decode.oneOf
                                        [ at 1 (Decode.map (\words -> Just { words = words, onUndo = pressed [ int 1, key "change", int 1, key "onUndo" ] }) (text "words"))
                                        , Decode.succeed Nothing
                                        ]
                                    )
                                )
                            )

                    "WaitingNone" ->
                        at 1
                            (Decode.map2 (\offers connect -> Native (Ui.Os.waitingNone { offers = offers, onConnect = Maybe.withDefault (pressed [ int 1, key "onConnect" ]) connect }))
                                (Decode.field "offers" (Decode.list (Decode.map3 (\source title brings -> { source = source, title = title, brings = brings }) (text "source") (text "title") (text "brings"))))
                                (Decode.field "onConnect" (actionOf wiring (path ++ [ int 1, key "onConnect" ])))
                            )

                    "WaitingNoneFeed" ->
                        at 1
                            (Decode.map2 (\offers connect -> Native (Ui.Os.waitingNoneFeed { offers = offers, onConnect = Maybe.withDefault (pressed [ int 1, key "onConnect" ]) connect }))
                                (Decode.field "offers" (Decode.list (Decode.map3 (\source title brings -> { source = source, title = title, brings = brings }) (text "source") (text "title") (text "brings"))))
                                (Decode.field "onConnect" (actionOf wiring (path ++ [ int 1, key "onConnect" ])))
                            )

                    "WaitingFeed" ->
                        let
                            waited steps =
                                let
                                    on name =
                                        pressed (steps ++ [ key name ])
                                in
                                Decode.map5
                                    (\( source, sourceTitle, scope ) ( age, title, meta ) ( detail, link, ask ) arrival menu ->
                                        { source = source
                                        , sourceTitle = sourceTitle
                                        , scope = scope
                                        , age = age
                                        , title = title
                                        , meta = meta
                                        , detail = detail
                                        , link = link
                                        , arrival = arrival
                                        , menu = menu
                                        , onAsk = Maybe.withDefault (on "onAsk") ask
                                        , onPick = on "onPick"
                                        , onLater = on "onLater"
                                        , onMute = on "onMute"
                                        , onMenu = on "onMenu"
                                        }
                                    )
                                    (Decode.map3 (\a b c -> ( a, b, c )) (text "source") (text "sourceTitle") (text "scope"))
                                    (Decode.map3 (\a b c -> ( a, b, c )) (text "age") (text "title") (text "meta"))
                                    (Decode.map3 (\a b c -> ( a, b, c )) (strings "detail") (text "link") (Decode.field "onAsk" (actionOf wiring (path ++ steps ++ [ key "onAsk" ]))))
                                    (Decode.field "arrival" (nullary [ ( "Arrived", Ui.Os.Arrived ), ( "Earlier", Ui.Os.Earlier ) ]))
                                    (Decode.field "menu" (nullary [ ( "MenuShut", Ui.Os.MenuShut ), ( "MenuOpen", Ui.Os.MenuOpen ) ]))
                        in
                        at 1
                            (Decode.map5 (\chips fresh earlier foot picked -> Native (Ui.Os.waitingFeed { chips = chips, fresh = fresh, earlier = earlier, onSeen = pressed [ int 1, key "onSeen" ], foot = foot, picked = picked, onClose = pressed [ int 1, key "onClose" ] }))
                                (Decode.field "chips"
                                    (indexed
                                        (\index ->
                                            Decode.map4 (\source label count lit -> { source = source, label = label, count = count, lit = lit, onPick = pressed [ int 1, key "chips", int index, key "onPick" ] })
                                                (Decode.field "source" (Decode.oneOf [ at 1 (Decode.map Just Decode.string), Decode.succeed Nothing ]))
                                                (text "label")
                                                (integer "count")
                                                (Decode.field "lit" (nullary [ ( "Picked", Ui.Os.HereNow ), ( "Unpicked", Ui.Os.Elsewhere ) ]))
                                        )
                                    )
                                )
                                (Decode.field "fresh" (indexed (\index -> waited [ int 1, key "fresh", int index ])))
                                (Decode.field "earlier" (indexed (\index -> waited [ int 1, key "earlier", int index ])))
                                (text "foot")
                                (Decode.field "picked" (Decode.oneOf [ at 1 (Decode.map Just (waited [ int 1, key "picked", int 1 ])), Decode.succeed Nothing ]))
                            )

                    "Obstacle" ->
                        at 1 (Decode.map3 (\title words presses -> Native (Ui.Os.obstacle { title = title, text = words, presses = presses })) (text "title") (text "text") (Decode.field "presses" (pressesAt [ int 1, key "presses" ])))

                    "Flagged" ->
                        at 1 (Decode.map2 (\words presses -> Native (Ui.Os.flagged { words = words, presses = presses })) (text "words") (Decode.field "presses" (pressesAt [ int 1, key "presses" ])))

                    "Scan" ->
                        at 1
                            (Decode.map5 (\image label code helper presses -> Native (Ui.Os.scan { image = image, label = label, code = code, helper = helper, presses = presses }))
                                (text "image")
                                (text "label")
                                (text "code")
                                (text "helper")
                                (Decode.field "presses" (pressesAt [ int 1, key "presses" ]))
                            )

                    "Presses" ->
                        Decode.map (\presses -> Native (Ui.Os.presses presses)) (at 1 (pressesAt [ int 1 ]))

                    "Actions" ->
                        Decode.map (\presses -> Native (Ui.Os.actions presses)) (at 1 (pressesAt [ int 1 ]))

                    "EntryField" ->
                        at 1
                            (Decode.map3
                                (\label helper start ->
                                    Native
                                        (Ui.Os.entry
                                            { label = label
                                            , helper = helper
                                            , text = Maybe.withDefault start (Tuple.second (typing [ int 1, key "onInput" ]))
                                            , onInput = Tuple.first (typing [ int 1, key "onInput" ])
                                            , onSubmit = \typedText -> hooks.cleared [ Typing.key wiring.widget (path ++ [ int 1, key "onInput" ]) ] (sent [ int 1, key "onSubmit" ] typedText)
                                            , slot = Typing.key wiring.widget (path ++ [ int 1, key "onInput" ])
                                            }
                                        )
                                )
                                (text "label")
                                (text "helper")
                                (Decode.oneOf [ text "start", Decode.succeed "" ])
                            )

                    "OneOf" ->
                        let
                            options steps =
                                indexed
                                    (\index ->
                                        at 0 Decode.string
                                            |> Decode.andThen
                                                (\constructor ->
                                                    case constructor of
                                                        "Choosable" ->
                                                            at 1 (Decode.map (\label -> Ui.Os.Choosable { label = label, onPick = pressed (steps ++ [ int index, int 1, key "onPick" ]) }) (text "label"))

                                                        _ ->
                                                            Decode.map Ui.Os.Unavailable (at 1 Decode.string)
                                                )
                                    )
                        in
                        at 1
                            (Decode.map6
                                (\chooser label before picked after helper ->
                                    Native (Ui.Os.choice { chooser = chooser, label = label, before = before, picked = { label = picked, onPick = pressed [ int 1, key "picked", key "onPick" ] }, after = after, helper = helper })
                                )
                                (Decode.field "chooser" (nullary [ ( "AsSwitcher", Ui.Os.Switcher ), ( "AsDropdown", Ui.Os.Dropdown ), ( "AsRadios", Ui.Os.Radios ) ]))
                                (text "label")
                                (Decode.field "before" (options [ int 1, key "before" ]))
                                (Decode.at [ "picked", "label" ] Decode.string)
                                (Decode.field "after" (options [ int 1, key "after" ]))
                                (text "helper")
                            )

                    "ExplainedOf" ->
                        let
                            option steps =
                                Decode.map2 (\label detail -> { label = label, detail = detail, onPick = pressed (steps ++ [ key "onPick" ]) }) (text "label") (text "detail")
                        in
                        at 1
                            (Decode.map4 (\label before picked after -> Native (Ui.Os.options { label = label, before = before, picked = picked, after = after }))
                                (text "label")
                                (Decode.field "before" (indexed (\index -> option [ int 1, key "before", int index ])))
                                (Decode.field "picked" (option [ int 1, key "picked" ]))
                                (Decode.field "after" (indexed (\index -> option [ int 1, key "after", int index ])))
                            )

                    "Settled" ->
                        at 1 (Decode.map3 (\label words helper -> Native (Ui.Os.settled { label = label, words = words, helper = helper })) (text "label") (text "words") (text "helper"))

                    "Pair" ->
                        at 1 (Decode.map2 (\wide narrow -> Native (Ui.Os.pair (view wide) (view narrow))) (Decode.field "wide" (child [ int 1, key "wide" ])) (Decode.field "narrow" (child [ int 1, key "narrow" ])))

                    "LinkField" ->
                        at 1 (Decode.map2 (\label link -> Native (Ui.Os.linkField { label = label, link = link })) (text "label") (text "link"))

                    "Helper" ->
                        Decode.map (\words -> Native (Ui.Os.helper words)) (at 1 Decode.string)

                    "Ways" ->
                        at 1
                            (Decode.map2 (\title offered -> Native (Ui.Os.ways { title = title, ways = offered }))
                                (Decode.field "title" (Decode.oneOf [ nullary [ ( "Untitled", Ui.Os.Untitled ) ], Decode.map Ui.Os.Titled (at 1 Decode.string) ]))
                                (Decode.field "ways"
                                    (indexed
                                        (\index ->
                                            Decode.map2 (\brand label -> { brand = brand, label = label, onPress = pressed [ int 1, key "ways", int index, key "onPress" ] })
                                                (Decode.field "brand" (nullary [ ( "GitHubBrand", Ui.Os.GitHubBrand ), ( "GoogleBrand", Ui.Os.GoogleBrand ), ( "AppleBrand", Ui.Os.AppleBrand ), ( "MicrosoftBrand", Ui.Os.MicrosoftBrand ), ( "WorkBrand", Ui.Os.WorkBrand ) ]))
                                                (text "label")
                                        )
                                    )
                                )
                            )

                    "OneTimeCode" ->
                        at 1 (Decode.map2 (\shownCode helper -> Native (Ui.Os.oneTimeCode { code = shownCode, helper = helper })) (text "code") (text "helper"))

                    "HereNow" ->
                        let
                            someone =
                                Decode.map3 (\name ink words -> ( { name = name, colour = ink }, words ))
                                    (text "name")
                                    (Decode.field "color" inkOf)
                                    (text "words")

                            marked =
                                Decode.oneOf
                                    [ Decode.field "mark" (Decode.index 1 Decode.string)
                                        |> Decode.map (\mark -> List.head (List.filter ((==) mark) [ "claude", "openai", "qwen" ]))
                                    , Decode.succeed Nothing
                                    ]
                        in
                        at 1
                            (Decode.list
                                (at 0 Decode.string
                                    |> Decode.andThen
                                        (\constructor ->
                                            case constructor of
                                                "AgentHere" ->
                                                    at 1
                                                        (Decode.map2
                                                            (\( shown, words ) mark ->
                                                                { face = Maybe.withDefault (Ui.Os.Unmarked shown) (Maybe.map (\known -> Ui.Os.Marked { person = shown, mark = known }) mark), words = words }
                                                            )
                                                            someone
                                                            marked
                                                        )

                                                _ ->
                                                    at 1 (Decode.map (\( shown, words ) -> { face = Ui.Os.Lettered shown, words = words }) someone)
                                        )
                                )
                                |> Decode.map (\people -> Native (Ui.Os.hereNow people))
                            )

                    "LiveTile" ->
                        at 1 (Decode.field "body" (Decode.lazy (\_ -> decoded depth wiring (path ++ [ int 1, key "body" ]))))

                    "Canvas" ->
                        at 1
                            (Decode.map2 (\scene nodes -> Canvas { scene = scene, nodes = nodes })
                                Decode.value
                                (Decode.field "nodes"
                                    (indexed (\index -> Decode.map2 (\name body -> { id = name, body = body }) (text "id") (Decode.field "body" (child [ int 1, key "nodes", int index, key "body" ]))))
                                )
                            )

                    "PageHeader" ->
                        at 1
                            (Decode.map3 (\title subtitle actions -> PageHeader { title = title, subtitle = subtitle, actions = actions })
                                (text "title")
                                (text "subtitle")
                                (Decode.field "actions" (children [ int 1, key "actions" ]))
                            )

                    "Card" ->
                        at 1
                            (Decode.map3 (\title body footer -> Card { title = title, body = body, footer = footer })
                                (text "title")
                                (Decode.field "body" (child [ int 1, key "body" ]))
                                (Decode.field "footer" (children [ int 1, key "footer" ]))
                            )

                    "EmptyState" ->
                        at 1
                            (Decode.map4 (\kind title body actions -> EmptyState { kind = kind, title = title, text = body, actions = actions, density = hooks.density })
                                (Decode.field "kind" (nullary [ ( "NoData", NoData ), ( "NotFound", NotFound ), ( "Unexpected", Unexpected ), ( "Unauthorized", Unauthorized ), ( "NoNotifications", NoNotifications ), ( "NoTags", NoTags ) ]))
                                (text "title")
                                (text "text")
                                (Decode.field "actions" (children [ int 1, key "actions" ]))
                            )

                    "BigNumber" ->
                        at 1 (Decode.map4 (\label value unit tone -> BigNumber { label = label, value = value, unit = unit, tone = tone }) (text "label") (float "value") (text "unit") (Decode.field "tone" toneOf))

                    "Indicator" ->
                        at 1 (Decode.map2 (\state label -> Indicator { state = state, label = label }) (Decode.field "state" stateOf) (text "label"))

                    "Form" ->
                        Decode.map
                            (\fields ->
                                let
                                    shown =
                                        List.map (opened (Levels 1)) fields

                                    sending =
                                        hooks.cleared
                                            (List.filterMap
                                                (\field ->
                                                    case field of
                                                        TextInput input ->
                                                            Just input.slot

                                                        _ ->
                                                            Nothing
                                                )
                                                shown
                                            )

                                    submitting =
                                        List.map
                                            (\field ->
                                                case field of
                                                    Button button ->
                                                        Button { button | onPress = sending button.onPress }

                                                    other ->
                                                        other
                                            )
                                            shown
                                in
                                Form
                                    { fields = submitting
                                    , submit =
                                        List.head
                                            (List.reverse
                                                (List.filterMap
                                                    (\field ->
                                                        case field of
                                                            Button button ->
                                                                Just button.onPress

                                                            _ ->
                                                                Nothing
                                                    )
                                                    submitting
                                                )
                                            )
                                    }
                            )
                            (at 1 (children [ int 1 ]))

                    "Toolbar" ->
                        Decode.map Toolbar (at 1 (children [ int 1 ]))

                    "Timeline" ->
                        Decode.map Timeline
                            (at 1
                                (Decode.list
                                    (Decode.map3 (\label note step -> { label = label, note = note, step = step })
                                        (text "label")
                                        (text "note")
                                        (Decode.field "step" progressOf)
                                    )
                                )
                            )

                    "Journal" ->
                        Decode.map Journal
                            (at 1
                                (indexed
                                    (\index ->
                                        Decode.map4 (\label note step actions -> { label = label, note = note, step = step, actions = actions })
                                            (text "label")
                                            (text "note")
                                            (Decode.field "step" progressOf)
                                            (Decode.field "actions" (children [ int 1, int index, key "actions" ]))
                                    )
                                )
                            )

                    "Terminal" ->
                        at 1 (Decode.map (\session -> Terminal { session = session, place = scoped }) (Decode.oneOf [ Decode.map Just (Decode.index 1 Decode.string), Decode.succeed Nothing ]))

                    "Preview" ->
                        at 1 (Decode.map2 (\url title -> Preview { url = url, title = title }) (text "url") (text "title"))

                    "Sound" ->
                        media Ui.Content.Sound

                    "Photo" ->
                        media Ui.Content.Photo

                    "Film" ->
                        media Ui.Content.Film

                    "ControlledToggle" ->
                        at 1 (Decode.map2 (\label state -> ControlledToggle { label = label, state = state, onToggle = sent [ int 1, key "onToggle" ] }) (text "label") (Decode.field "state" switchOf))

                    "Modal" ->
                        at 1
                            (Decode.map4
                                (\title open body confirm ->
                                    Modal
                                        { title = title
                                        , open = open
                                        , body = body
                                        , confirm = confirm
                                        , onConfirm = pressed [ int 1, key "onConfirm" ]
                                        , onClose = pressed [ int 1, key "onClose" ]
                                        , stakes = Safe
                                        }
                                )
                                (text "title")
                                (Decode.field "open" switchOf)
                                (Decode.field "body" (child [ int 1, key "body" ]))
                                (text "confirm")
                                |> Decode.andThen
                                    (\built ->
                                        Decode.map
                                            (\stakes ->
                                                case built of
                                                    Modal modal ->
                                                        Modal { modal | stakes = stakes }

                                                    other ->
                                                        other
                                            )
                                            (Decode.oneOf [ Decode.field "stakes" (nullary [ ( "Safe", Safe ), ( "Destructive", Destructive ) ]), Decode.succeed Safe ])
                                    )
                            )

                    "Files" ->
                        let
                            maybeText name =
                                Decode.field name (Decode.oneOf [ Decode.map Just (Decode.index 1 Decode.string), Decode.succeed Nothing ])
                        in
                        at 1
                            (Decode.map4
                                (\label branches selected naming ->
                                    Files
                                        { label = label
                                        , branches = branches
                                        , selected = selected
                                        , naming = naming
                                        , onSelect = sent [ int 1, key "onSelect" ]
                                        , onFold = sent [ int 1, key "onFold" ]
                                        , onName = sent [ int 1, key "onName" ]
                                        , onCancel = pressed [ int 1, key "onCancel" ]
                                        , onDrag = sent [ int 1, key "onDrag" ]
                                        , onDrop = sent [ int 1, key "onDrop" ]
                                        , density = hooks.density
                                        }
                                )
                                (text "label")
                                (Decode.field "branches" (Decode.list (branchOf ())))
                                (maybeText "selected")
                                (maybeText "naming")
                            )

                    "Excerpt" ->
                        at 1
                            (Decode.map4 (\before found after swap -> Excerpt { before = before, match = found, after = after, swap = swap })
                                (text "before")
                                (text "match")
                                (text "after")
                                (Decode.field "swap" (Decode.oneOf [ nullary [ ( "Kept", Kept ) ], Decode.map Swapped (Decode.index 1 Decode.string) ]))
                            )

                    "TextInput" ->
                        at 1
                            (Decode.map2
                                (\label placeholder ->
                                    let
                                        ( onInput, typed ) =
                                            typing [ int 1, key "onInput" ]
                                    in
                                    TextInput { label = label, placeholder = placeholder, onInput = onInput, typed = typed, slot = Typing.key wiring.widget (path ++ [ int 1, key "onInput" ]) }
                                )
                                (text "label")
                                (text "placeholder")
                            )

                    "FindInFiles" ->
                        at 1
                            (Decode.map
                                (\placeholder ->
                                    let
                                        ( onInput, typed ) =
                                            typing [ int 1, key "onInput" ]
                                    in
                                    FindInFiles { placeholder = placeholder, onInput = onInput, typed = typed }
                                )
                                (text "placeholder")
                            )

                    "ReplaceInFiles" ->
                        at 1
                            (Decode.map
                                (\placeholder ->
                                    let
                                        ( onInput, typed ) =
                                            typing [ int 1, key "onInput" ]
                                    in
                                    ReplaceInFiles { placeholder = placeholder, onInput = onInput, typed = typed }
                                )
                                (text "placeholder")
                            )

                    "Copy" ->
                        at 1 (Decode.map2 (\label body -> Copy { label = label, text = body }) (text "label") (text "text"))

                    "Since" ->
                        at 1 (Decode.map2 (\label moment -> Since { text = label, since = moment }) (text "text") (Decode.field "since" Decode.float))

                    "Thinking" ->
                        at 1 (Decode.map3 (\thought said moment -> Thinking { thinking = thought, said = said, since = moment }) (text "thinking") (text "said") (float "since"))

                    "Thought" ->
                        at 1 (Decode.map2 (\thought seconds -> Thought { thinking = thought, seconds = seconds }) (text "thinking") (float "seconds"))

                    "Ago" ->
                        at 1 (Decode.map2 (\label moment -> Ago { text = label, at = moment }) (text "text") (Decode.field "at" Decode.float))

                    "Markdown" ->
                        Decode.map (\source -> Markdown { source = source, embeds = List.map (\name -> ( name, hooks.embedded wiring scoped name )) (Markdown.widgets source) }) (at 1 Decode.string)

                    "ReviewDiff" ->
                        at 1
                            (Decode.map3 (\file patch threads -> ReviewDiff { path = file, patch = patch, threads = threads, onLine = sent [ int 1, key "onLine" ] })
                                (text "path")
                                (text "patch")
                                (Decode.field "threads"
                                    (indexed
                                        (\index ->
                                            Decode.map3 (\side line body -> { side = side, line = line, body = body })
                                                (text "side")
                                                (integer "line")
                                                (Decode.field "body" (child [ int 1, key "threads", int index, key "body" ]))
                                        )
                                    )
                                )
                            )

                    "TabNav" ->
                        at 1 (Decode.map2 (\tabs selected -> TabNav { tabs = tabs, selected = selected, onSelect = sent [ int 1, key "onSelect" ] }) (strings "tabs") (text "selected"))

                    "Embed" ->
                        Decode.map (\name -> Embedded { name = name, body = hooks.embedded wiring scoped name }) (at 1 Decode.string)

                    "Split" ->
                        at 1
                            (Decode.map4
                                (\splitKey axis panes told ->
                                    Split
                                        { key = splitKey
                                        , axis = axis
                                        , panes = panes
                                        , kept = Maybe.withDefault Encode.null (Maybe.map (\compositor -> compositor.kept (wiring.scope ++ "/" ++ splitKey)) wiring.compositor)
                                        , resized =
                                            case wiring.compositor of
                                                Just compositor ->
                                                    Just (compositor.resized (wiring.scope ++ "/" ++ splitKey) told)

                                                Nothing ->
                                                    told
                                        }
                                )
                                (text "key")
                                (Decode.field "axis" (nullary [ ( "Across", Across ), ( "Down", Down ) ]))
                                (Decode.field "panes"
                                    (indexed
                                        (\index ->
                                            Decode.map5 (\paneKey extent least most body -> { key = paneKey, extent = extent, least = least, most = most, body = body })
                                                (text "key")
                                                (Decode.field "extent"
                                                    (at 0 Decode.string
                                                        |> Decode.andThen
                                                            (\shape ->
                                                                case shape of
                                                                    "Pixels" ->
                                                                        Decode.map Pixels (at 1 Decode.int)

                                                                    _ ->
                                                                        Decode.map Share (at 1 Decode.int)
                                                            )
                                                    )
                                                )
                                                (integer "least")
                                                (Decode.field "most" (Decode.oneOf [ Decode.map Just (at 1 Decode.int), Decode.succeed Nothing ]))
                                                (Decode.field "body" (child [ int 1, key "panes", int index, key "body" ]))
                                        )
                                    )
                                )
                                (Decode.field "onResize" (Decode.oneOf [ Decode.map (\_ -> Just (sent [ int 1, key "onResize", int 1 ])) (Decode.list Decode.value), Decode.succeed Nothing ]))
                            )

                    "ListRow" ->
                        at 1
                            (Decode.map7 (\face shape title detail meta pick run -> ListRow { face = face, icon = shape, title = title, detail = detail, meta = meta, pick = pick, run = run })
                                (Decode.oneOf [ Decode.field "face" (at 1 (Decode.map2 (\name color -> Just { name = name, color = color }) (text "name") (Decode.field "color" colorOf))), Decode.succeed Nothing ])
                                (Decode.field "icon" (Decode.oneOf [ Decode.map Just (at 1 iconOf), Decode.succeed Nothing ]))
                                (text "title")
                                (text "detail")
                                (text "meta")
                                (Decode.map2
                                    (\pick choosing ->
                                        Maybe.withDefault pick
                                            (Maybe.andThen
                                                (\( host, item ) ->
                                                    Maybe.map
                                                        (\found ->
                                                            if found == item then
                                                                Picked

                                                            else
                                                                Unpicked
                                                        )
                                                        (Maybe.andThen (\compositor -> Maybe.andThen (\found -> if String.isEmpty found then Nothing else Just found) (compositor.chosen host)) wiring.compositor)
                                                )
                                                choosing
                                            )
                                    )
                                    (Decode.field "pick" (nullary [ ( "Picked", Picked ), ( "Unpicked", Unpicked ) ]))
                                    (Decode.field "run"
                                        (Decode.oneOf
                                            [ at 1 (Decode.map3 (\constructor host item -> if constructor == "Choose" then Just ( host, item ) else Nothing) (at 0 Decode.string) (at 1 Decode.string) (at 2 Decode.string))
                                            , Decode.succeed Nothing
                                            ]
                                        )
                                    )
                                )
                                (Decode.field "run" (Decode.oneOf [ at 1 (actionOf wiring (path ++ [ int 1, key "run", int 1 ])), Decode.succeed Nothing ]))
                            )

                    "Chat" ->
                        at 1
                            (Decode.map6 (\shape title detail moment pick run -> Chat { icon = shape, title = title, detail = detail, at = moment, pick = pick, run = run })
                                (Decode.field "icon" (Decode.oneOf [ Decode.map Just (at 1 iconOf), Decode.succeed Nothing ]))
                                (text "title")
                                (text "detail")
                                (Decode.field "at" Decode.float)
                                (Decode.map2
                                    (\pick choosing ->
                                        Maybe.withDefault pick
                                            (Maybe.andThen
                                                (\( host, item ) ->
                                                    Maybe.map
                                                        (\found ->
                                                            if found == item then
                                                                Picked

                                                            else
                                                                Unpicked
                                                        )
                                                        (Maybe.andThen (\compositor -> Maybe.andThen (\found -> if String.isEmpty found then Nothing else Just found) (compositor.chosen host)) wiring.compositor)
                                                )
                                                choosing
                                            )
                                    )
                                    (Decode.field "pick" (nullary [ ( "Picked", Picked ), ( "Unpicked", Unpicked ) ]))
                                    (Decode.field "run"
                                        (Decode.oneOf
                                            [ at 1 (Decode.map3 (\constructor host item -> if constructor == "Choose" then Just ( host, item ) else Nothing) (at 0 Decode.string) (at 1 Decode.string) (at 2 Decode.string))
                                            , Decode.succeed Nothing
                                            ]
                                        )
                                    )
                                )
                                (Decode.field "run" (Decode.oneOf [ at 1 (actionOf wiring (path ++ [ int 1, key "run", int 1 ])), Decode.succeed Nothing ]))
                            )

                    "Choice" ->
                        at 1
                            (Decode.map3 (\host fallback keys -> ( host, fallback, keys )) (text "host") (text "fallback") (Decode.field "choices" (Decode.list (text "key")))
                                |> Decode.andThen
                                    (\( host, fallback, keys ) ->
                                        let
                                            wanted =
                                                Maybe.withDefault fallback
                                                    (Maybe.andThen
                                                        (\compositor ->
                                                            Maybe.andThen
                                                                (\found ->
                                                                    if List.member found keys then
                                                                        Just found

                                                                    else
                                                                        Nothing
                                                                )
                                                                (compositor.chosen host)
                                                        )
                                                        wiring.compositor
                                                    )
                                        in
                                        case List.filter (\( _, found ) -> found == wanted) (List.indexedMap Tuple.pair keys) of
                                            ( index, _ ) :: _ ->
                                                Decode.field "choices" (Decode.index index (Decode.field "body" (child [ int 1, key "choices", int index, key "body" ])))

                                            [] ->
                                                Decode.succeed (Stack Column [])
                                    )
                            )

                    "Faces" ->
                        at 1 (Decode.list faceOf |> Decode.map Faces)

                    "Spotlight" ->
                        at 1
                            (Decode.map4 (\face label words body -> Spotlight { face = face, label = label, words = words, body = body })
                                (Decode.field "face" faceOf)
                                (text "label")
                                (text "words")
                                (Decode.field "body" (children [ int 1, key "body" ]))
                            )

                    "Byline" ->
                        at 1 (Decode.map2 (\face words -> Byline { face = face, text = words }) (Decode.field "face" faceOf) (text "text"))

                    "SharedWheel" ->
                        at 1
                            (Decode.map6
                                (\title about holder steers actions queue -> SharedWheel { title = title, about = about, holder = holder, steers = steers, actions = actions, queue = queue })
                                (text "title")
                                (text "about")
                                (Decode.field "holder" (Decode.oneOf [ Decode.map Just (at 1 faceOf), Decode.succeed Nothing ]))
                                (text "steers")
                                (Decode.field "actions" (children [ int 1, key "actions" ]))
                                (Decode.field "queue"
                                    (indexed
                                        (\index ->
                                            Decode.map5 (\face who moment words actions -> { face = face, who = who, at = moment, text = words, actions = actions })
                                                (Decode.field "face" faceOf)
                                                (text "who")
                                                (Decode.field "at" Decode.float)
                                                (text "text")
                                                (Decode.field "actions" (children [ int 1, key "queue", int index, key "actions" ]))
                                        )
                                    )
                                )
                            )

                    "EvidenceCard" ->
                        at 1
                            (Decode.map4 (\title standing rows actions -> EvidenceCard { title = title, standing = standing, rows = rows, actions = actions })
                                (text "title")
                                (Decode.field "standing" (Decode.map2 (\color label -> { color = color, label = label }) (Decode.field "color" colorOf) (text "label")))
                                (Decode.field "rows"
                                    (indexed
                                        (\index ->
                                            Decode.map2 (\label value -> { label = label, value = value })
                                                (text "label")
                                                (Decode.field "value" (children [ int 1, key "rows", int index, key "value" ]))
                                        )
                                    )
                                )
                                (Decode.field "actions" (children [ int 1, key "actions" ]))
                            )

                    "Callout" ->
                        at 1
                            (Decode.map4 (\kind label body maker -> Callout { kind = kind, label = label, body = body, maker = maker })
                                (Decode.field "kind" supportOf)
                                (text "label")
                                (Decode.field "body" (children [ int 1, key "body" ]))
                                (Decode.oneOf
                                    [ Decode.field "maker" (at 1 (Decode.map (\agent -> Ui.Content.AgentMade ("Written by " ++ agent ++ ", an agent")) Decode.string))
                                    , Decode.succeed Ui.Content.Made
                                    ]
                                )
                            )

                    "Ruling" ->
                        at 1
                            (Decode.oneOf [ Decode.string, at 0 Decode.string ]
                                |> Decode.andThen
                                    (\kind ->
                                        case kind of
                                            "Accept" ->
                                                Decode.map Accept (at 1 Decode.string)

                                            "Sign" ->
                                                Decode.map Sign (at 1 Decode.string)

                                            "Return" ->
                                                Decode.map Return (at 1 Decode.string)

                                            "Reject" ->
                                                Decode.map Reject (at 1 Decode.string)

                                            "Answer" ->
                                                Decode.map2 Answer (at 1 Decode.string) (at 2 Decode.string)

                                            "Allow" ->
                                                Decode.map Allow (at 1 Decode.string)

                                            "KeepBranch" ->
                                                Decode.map KeepBranch (at 1 Decode.string)

                                            "TakeChange" ->
                                                Decode.map TakeChange (at 1 Decode.string)

                                            "AcceptPull" ->
                                                Decode.map AcceptPull (at 1 Decode.string)

                                            "ReturnPull" ->
                                                Decode.map ReturnPull (at 1 Decode.string)

                                            "Continue" ->
                                                Decode.map Continue (at 1 Decode.string)

                                            "StopGoal" ->
                                                Decode.map StopGoal (at 1 Decode.string)

                                            "StopAgent" ->
                                                Decode.map StopAgent (at 1 Decode.string)

                                            "Retry" ->
                                                Decode.map Retry (at 1 Decode.string)

                                            "Rewind" ->
                                                Decode.map Rewind (at 1 Decode.string)

                                            "HandOff" ->
                                                Decode.map HandOff (at 1 Decode.string)

                                            "TakeWheel" ->
                                                Decode.map TakeWheel (at 1 Decode.string)

                                            "HandWheel" ->
                                                Decode.map3 HandWheel (at 1 Decode.string) (at 2 Decode.string) (at 3 Decode.string)

                                            "LetIn" ->
                                                Decode.map LetIn (at 1 Decode.string)

                                            "Instruct" ->
                                                Decode.map Instruct (at 1 Decode.string)

                                            "Tune" ->
                                                Decode.map Tune (at 1 Decode.string)

                                            "Pin" ->
                                                Decode.map Pin (at 1 Decode.string)

                                            "Unarrange" ->
                                                Decode.map Unarrange (at 1 Decode.string)

                                            "PlaceWidget" ->
                                                Decode.map PlaceWidget (at 1 Decode.string)

                                            "PinWidget" ->
                                                Decode.map PinWidget (at 1 Decode.string)

                                            "RemoveWidget" ->
                                                Decode.map RemoveWidget (at 1 Decode.string)

                                            "ExportEvidence" ->
                                                Decode.map ExportEvidence (at 1 Decode.string)

                                            "NewGoal" ->
                                                Decode.succeed NewGoal

                                            _ ->
                                                Decode.map Deny (at 1 Decode.string)
                                    )
                            )
                            |> Decode.map (\decision -> Native (Maybe.withDefault (Html.text "") (Maybe.map (\compositor -> compositor.ruled decision) wiring.compositor)))

                    "Composer" ->
                        Decode.map (\placeholder -> Native (Maybe.withDefault (Html.text "") (Maybe.map (\compositor -> compositor.composer placeholder) wiring.compositor))) (at 1 Decode.string)

                    "Prompt" ->
                        Decode.map (\placeholder -> Native (Maybe.withDefault (Html.text "") (Maybe.map (\compositor -> compositor.prompt placeholder) wiring.compositor))) (at 1 Decode.string)

                    "Projects" ->
                        Decode.succeed (Native (Maybe.withDefault (Html.text "") (Maybe.map .projects wiring.compositor)))

                    "Setup" ->
                        Decode.succeed (Native (Maybe.withDefault (Html.text "") (Maybe.map .setup wiring.compositor)))

                    "IconButton" ->
                        at 1
                            (Decode.map3 (\shape label run -> IconButton { icon = shape, label = label, run = run })
                                (Decode.field "icon" iconOf)
                                (text "label")
                                (Decode.field "run" (actionOf wiring (path ++ [ int 1, key "run" ])))
                            )

                    "Act" ->
                        at 1
                            (Decode.map2 (\label run -> ActButton { label = label, run = run })
                                (text "label")
                                (Decode.field "run" (actionOf wiring (path ++ [ int 1, key "run" ])))
                            )

                    "PaneBar" ->
                        Decode.map PaneBar (at 1 (children [ int 1 ]))

                    "Spoken" ->
                        at 1 (Decode.map2 (\words moment -> Spoken { text = words, at = moment }) (text "text") (Decode.field "at" Decode.float))

                    "Note" ->
                        at 1 (Decode.map2 (\words moment -> Note { text = words, at = moment }) (text "text") (Decode.field "at" Decode.float))

                    "Turn" ->
                        at 1 (Decode.map2 (\label body -> Turn { label = label, body = body }) (text "label") (Decode.field "body" (children [ int 1, key "body" ])))

                    "Rail" ->
                        at 1
                            (Decode.map2 (\label body -> Rail { label = label, body = body })
                                (text "label")
                                (Decode.field "body" (child [ int 1, key "body" ]))
                            )

                    "Presenting" ->
                        at 1
                            (Decode.map2
                                (\ref body ->
                                    Presenting
                                        { ref = ref
                                        , body = body
                                        , offers =
                                            [ Pressing { label = "Open", onPress = hooks.presented OpenIt ref }
                                            , Pressing { label = "Ask about it", onPress = hooks.presented AskAbout ref }
                                            , Pressing { label = "Start a goal with it", onPress = hooks.presented StartWith ref }
                                            , Pressing { label = "Where it is and what it can do", onPress = hooks.presented Describe ref }
                                            , Copying { label = "Copy its ref", text = ref }
                                            ]
                                        , pointed = hooks.pointed ref
                                        }
                                )
                                (text "ref")
                                (Decode.field "body" (child [ int 1, key "body" ]))
                            )

                    _ ->
                        Decode.fail ("unknown widget " ++ tag)
            )


iconOf : Decode.Decoder Icon
iconOf =
    let
        names =
            [ ( "FolderIcon", FolderIcon )
            , ( "DocumentIcon", DocumentIcon )
            , ( "CodeIcon", CodeIcon )
            , ( "ChartIcon", ChartIcon )
            , ( "UserIcon", UserIcon )
            , ( "SettingsIcon", SettingsIcon )
            , ( "WarningIcon", WarningIcon )
            , ( "CheckIcon", CheckIcon )
            , ( "InfoIcon", InfoIcon )
            , ( "LaunchIcon", LaunchIcon )
            , ( "AddIcon", AddIcon )
            , ( "EditIcon", EditIcon )
            , ( "DeleteIcon", DeleteIcon )
            , ( "SearchIcon", SearchIcon )
            , ( "TimeIcon", TimeIcon )
            , ( "SuccessIcon", SuccessIcon )
            , ( "FailureIcon", FailureIcon )
            , ( "RunningIcon", RunningIcon )
            , ( "SkippedIcon", SkippedIcon )
            , ( "NotRunIcon", NotRunIcon )
            , ( "AttentionIcon", AttentionIcon )
            , ( "BranchIcon", BranchIcon )
            , ( "BotIcon", BotIcon )
            , ( "DebugIcon", DebugIcon )
            , ( "TestIcon", TestIcon )
            , ( "DashboardIcon", DashboardIcon )
            , ( "PlugIcon", PlugIcon )
            , ( "TerminalIcon", TerminalIcon )
            , ( "RefreshIcon", RefreshIcon )
            , ( "MaximizeIcon", MaximizeIcon )
            , ( "CloseIcon", CloseIcon )
            , ( "SplitIcon", SplitIcon )
            , ( "MoreIcon", MoreIcon )
            , ( "UpIcon", UpIcon )
            , ( "DownIcon", DownIcon )
            , ( "RevertIcon", RevertIcon )
            , ( "CommentIcon", CommentIcon )
            , ( "PlayIcon", PlayIcon )
            , ( "HistoryIcon", HistoryIcon )
            , ( "FilterIcon", FilterIcon )
            , ( "SyncIcon", SyncIcon )
            , ( "MeterIcon", MeterIcon )
            , ( "ModelIcon", ModelIcon )
            , ( "ConnectIcon", ConnectIcon )
            , ( "BellIcon", BellIcon )
            , ( "ListIcon", ListIcon )
            , ( "CompareIcon", CompareIcon )
            , ( "RuleIcon", RuleIcon )
            , ( "ViewIcon", ViewIcon )
            , ( "PanelIcon", PanelIcon )
            , ( "CollapseIcon", CollapseIcon )
            , ( "NewFileIcon", NewFileIcon )
            , ( "NewFolderIcon", NewFolderIcon )
            , ( "ScriptIcon", ScriptIcon )
            , ( "DataIcon", DataIcon )
            , ( "TableIcon", TableIcon )
            , ( "RemoveIcon", RemoveIcon )
            , ( "LeftPanelIcon", LeftPanelIcon )
            , ( "BottomPanelIcon", BottomPanelIcon )
            , ( "KeyboardIcon", KeyboardIcon )
            , ( "PinIcon", PinIcon )
            , ( "PinnedIcon", PinnedIcon )
            , ( "UndoIcon", UndoIcon )
            , ( "MobileIcon", MobileIcon )
            , ( "WifiIcon", WifiIcon )
            , ( "LockedIcon", LockedIcon )
            ]
    in
    Decode.string
        |> Decode.andThen
            (\tag ->
                case List.filter (\( name, _ ) -> name == tag) names of
                    ( _, found ) :: _ ->
                        Decode.succeed found

                    [] ->
                        Decode.fail ("unknown icon " ++ tag)
            )


actionOf : Wiring msg -> List Encode.Value -> Decode.Decoder (Maybe msg)
actionOf wiring path =
    let
        (Hooks hooks) =
            wiring.hooks

        local act =
            Decode.succeed (Maybe.map (\compositor -> compositor.act act) wiring.compositor)

        named make =
            Decode.index 1 Decode.string |> Decode.andThen (\name -> local (make name))
    in
    Decode.oneOf
        [ Decode.string
            |> Decode.andThen
                (\tag ->
                    case tag of
                        "Lead" ->
                            local Lead

                        _ ->
                            Decode.fail ("unknown action " ++ tag)
                )
        , Decode.index 0 Decode.string
            |> Decode.andThen
            (\tag ->
                case tag of
                    "Arrange" ->
                        Decode.index 1
                                (Decode.oneOf
                                    [ Decode.string
                                        |> Decode.andThen
                                            (\launch ->
                                                case launch of
                                                    "ShowStart" ->
                                                        Decode.succeed ToStart

                                                    "PinApp" ->
                                                        Decode.succeed PinShown

                                                    "AllApps" ->
                                                        Decode.succeed ListApps

                                                    _ ->
                                                        Decode.fail ("not a start screen's " ++ launch)
                                            )
                                    , Decode.index 0 Decode.string
                                        |> Decode.andThen
                                            (\launch ->
                                                if launch == "SwitchApp" then
                                                    Decode.map SwitchApps (Decode.index 1 Decode.int)

                                                else
                                                    Decode.fail ("not a start screen's " ++ launch)
                                            )
                                    ]
                                )
                                |> Decode.andThen (\launched -> local (Launching launched))

                    "Tell" ->
                        Decode.succeed (Just (hooks.press wiring.widget (path ++ [ Encode.int 1 ])))

                    "Show" ->
                        named ShowView

                    "Hide" ->
                        named HideView

                    "Toggle" ->
                        named ToggleView

                    "Palette" ->
                        named OpenPalette

                    "AskAgent" ->
                        named AskAgent

                    "Switch" ->
                        named SwitchLayout

                    "Choose" ->
                        Decode.map2 Choose (Decode.index 1 Decode.string) (Decode.index 2 Decode.string) |> Decode.andThen local

                    "Open" ->
                        Decode.index 1 refOf
                            |> Decode.andThen (\ref -> local (OpenRef ref))

                    "Steps" ->
                        Decode.index 1 (Decode.list (Decode.maybe stepOf)) |> Decode.andThen (\acts -> local (InOrder (List.filterMap identity acts)))

                    _ ->
                        Decode.fail ("unknown action " ++ tag)
            )
        ]


stepOf : Decode.Decoder Act
stepOf =
    let
        named make =
            Decode.map make (Decode.index 1 Decode.string)
    in
    Decode.index 0 Decode.string
        |> Decode.andThen
            (\tag ->
                case tag of
                    "Show" ->
                        named ShowView

                    "Hide" ->
                        named HideView

                    "Toggle" ->
                        named ToggleView

                    "Palette" ->
                        named OpenPalette

                    "AskAgent" ->
                        named AskAgent

                    "Switch" ->
                        named SwitchLayout

                    "Choose" ->
                        Decode.map2 Choose (Decode.index 1 Decode.string) (Decode.index 2 Decode.string)

                    "Open" ->
                        Decode.map OpenRef (Decode.index 1 refOf)

                    "Steps" ->
                        Decode.map (\acts -> InOrder (List.filterMap identity acts)) (Decode.index 1 (Decode.list (Decode.maybe (Decode.lazy (\_ -> stepOf)))))

                    _ ->
                        Decode.fail ("not a step " ++ tag)
            )


refOf : Decode.Decoder Ref
refOf =
    Decode.oneOf
        [ Decode.string
            |> Decode.andThen
                (\place ->
                    case place of
                        "AgentsBoard" ->
                            Decode.succeed BoardRef

                        "Gallery" ->
                            Decode.succeed GalleryRef

                        "Projects" ->
                            Decode.succeed ProjectsRef

                        "Store" ->
                            Decode.succeed StoreRef

                        "StoreIntegrations" ->
                            Decode.succeed StoreIntegrationsRef

                        "Account" ->
                            Decode.succeed AccountRef

                        "NewestReview" ->
                            Decode.succeed NewestReviewRef

                        _ ->
                            Decode.fail ("unknown place " ++ place)
                )
        , Decode.index 0 Decode.string
            |> Decode.andThen
                (\kind ->
                    case kind of
                        "File" ->
                            Decode.map FileRef (Decode.index 1 Decode.string)

                        "Line" ->
                            Decode.map2 LineRef (Decode.index 1 Decode.string) (Decode.index 2 Decode.int)

                        "Review" ->
                            Decode.map ReviewRef (Decode.index 1 Decode.string)

                        "Hosted" ->
                            Decode.map HostedRef (Decode.index 1 Decode.string)

                        "Thread" ->
                            Decode.map ThreadRef (Decode.index 1 Decode.string)

                        _ ->
                            Decode.fail ("unknown reference " ++ kind)
                )
        ]


surface : String -> Html msg
surface name =
    Html.node "x-surface" [ attribute "surface" name ] []


icon : String -> List (Html.Attribute msg) -> Html msg
icon name attributes =
    Html.node "x-icon" (property "glyph" (Encode.string name) :: attributes) []


glyph : String -> Html msg
glyph name =
    icon name [ attribute "slot" "icon" ]


compact : Widget msg -> Widget msg
compact widget =
    case peek widget of
        Screen screen ->
            compact screen.body

        Stack direction ((PageHeader header) :: rest) ->
            Stack direction (Stack Row (Label header.title :: header.actions) :: rest)

        drawable ->
            drawable


iconName : Icon -> String
iconName shape =
    case shape of
        FolderIcon ->
            "folder"

        DocumentIcon ->
            "document"

        CodeIcon ->
            "code"

        ChartIcon ->
            "chart--bar"

        UserIcon ->
            "user"

        SettingsIcon ->
            "settings"

        WarningIcon ->
            "warning"

        CheckIcon ->
            "checkmark"

        InfoIcon ->
            "information"

        LaunchIcon ->
            "launch"

        AddIcon ->
            "add"

        EditIcon ->
            "edit"

        DeleteIcon ->
            "trash-can"

        SearchIcon ->
            "search"

        TimeIcon ->
            "time"

        SuccessIcon ->
            "checkmark--filled"

        FailureIcon ->
            "error--filled"

        RunningIcon ->
            "in-progress"

        SkippedIcon ->
            "subtract--alt"

        NotRunIcon ->
            "circle-dash"

        AttentionIcon ->
            "warning--alt--filled"

        BranchIcon ->
            "branch"

        BotIcon ->
            "bot"

        DebugIcon ->
            "debug"

        TestIcon ->
            "chemistry"

        DashboardIcon ->
            "dashboard"

        PlugIcon ->
            "plug"

        TerminalIcon ->
            "terminal"

        RefreshIcon ->
            "renew"

        MaximizeIcon ->
            "maximize"

        CloseIcon ->
            "close"

        SplitIcon ->
            "column"

        MoreIcon ->
            "overflow-menu--horizontal"

        UpIcon ->
            "arrow--up"

        DownIcon ->
            "arrow--down"

        RevertIcon ->
            "undo"

        CommentIcon ->
            "add-comment"

        PlayIcon ->
            "play--outline"

        HistoryIcon ->
            "recently-viewed"

        FilterIcon ->
            "filter"

        SyncIcon ->
            "renew"

        MeterIcon ->
            "meter"

        ModelIcon ->
            "machine-learning-model"

        ConnectIcon ->
            "connect"

        BellIcon ->
            "notification"

        ListIcon ->
            "list"

        CompareIcon ->
            "compare"

        RuleIcon ->
            "rule"

        ViewIcon ->
            "view"

        PanelIcon ->
            "open-panel--right"

        CollapseIcon ->
            "collapse-all"

        NewFileIcon ->
            "document--add"

        NewFolderIcon ->
            "folder--add"

        ScriptIcon ->
            "script"

        DataIcon ->
            "data--base"

        TableIcon ->
            "table"

        RemoveIcon ->
            "subtract"

        LeftPanelIcon ->
            "open-panel--left"

        BottomPanelIcon ->
            "open-panel--bottom"

        KeyboardIcon ->
            "keyboard"

        PinIcon ->
            "pin"

        PinnedIcon ->
            "pin--filled"

        UndoIcon ->
            "undo"

        MobileIcon ->
            "mobile"

        WifiIcon ->
            "wifi"

        LockedIcon ->
            "locked"


iconTone : Icon -> List (Html.Attribute msg)
iconTone shape =
    case shape of
        SuccessIcon ->
            [ class "tone-good" ]

        FailureIcon ->
            [ class "tone-danger" ]

        RunningIcon ->
            [ class "tone-accent" ]

        SkippedIcon ->
            [ class "tone-muted" ]

        NotRunIcon ->
            [ class "tone-muted" ]

        AttentionIcon ->
            [ class "tone-caution" ]

        _ ->
            []


accessName : Access -> String
accessName access =
    case access of
        ReadOnly ->
            "read"

        Writable ->
            "edit"


directionName : Direction -> String
directionName direction =
    case direction of
        Row ->
            "horizontal"

        Column ->
            "vertical"


toneName : Tone -> String
toneName tone =
    case tone of
        Normal ->
            "tone-normal"

        Muted ->
            "tone-muted"

        Accent ->
            "tone-accent"

        Good ->
            "tone-good"

        Attention ->
            "tone-attention"

        Danger ->
            "tone-danger"


toneColor : Tone -> Ui.Text.Color
toneColor tone =
    case tone of
        Normal ->
            Ui.Text.Primary

        Muted ->
            Ui.Text.Secondary

        Accent ->
            Ui.Text.LinkColor

        Good ->
            Ui.Text.SuccessColor

        Attention ->
            Ui.Text.WarningColor

        Danger ->
            Ui.Text.ErrorColor


tagColor : Color -> Ui.Tag.Color
tagColor color =
    case color of
        Red ->
            Ui.Tag.Red

        Magenta ->
            Ui.Tag.Magenta

        Purple ->
            Ui.Tag.Purple

        Blue ->
            Ui.Tag.Blue

        Cyan ->
            Ui.Tag.Cyan

        Teal ->
            Ui.Tag.Teal

        Green ->
            Ui.Tag.Green

        Gray ->
            Ui.Tag.Gray

        CoolGray ->
            Ui.Tag.CoolGray

        WarmGray ->
            Ui.Tag.WarmGray


supportKind : Support -> Ui.Notification.Kind
supportKind support =
    case support of
        Info ->
            Ui.Notification.Info

        Success ->
            Ui.Notification.Success

        Warning ->
            Ui.Notification.Warning

        Error ->
            Ui.Notification.Error


largeSpan : Int -> Ui.Large
largeSpan span =
    Maybe.withDefault Ui.Lg16
        (List.head
            (List.drop (clamp 1 16 span - 1)
                [ Ui.Lg1, Ui.Lg2, Ui.Lg3, Ui.Lg4, Ui.Lg5, Ui.Lg6, Ui.Lg7, Ui.Lg8, Ui.Lg9, Ui.Lg10, Ui.Lg11, Ui.Lg12, Ui.Lg13, Ui.Lg14, Ui.Lg15, Ui.Lg16 ]
            )
        )


indicatorOf : State -> Ui.Status.Indicator
indicatorOf state =
    case state of
        Running ->
            Ui.Status.InProgress

        Queued ->
            Ui.Status.Pending

        Done ->
            Ui.Status.Succeeded

        NeedsYou ->
            Ui.Status.CautionMajor

        Failed ->
            Ui.Status.FailedIndicator

        Stopped ->
            Ui.Status.Incomplete


supportName : Support -> String
supportName support =
    case support of
        Info ->
            "info"

        Success ->
            "success"

        Warning ->
            "warning"

        Error ->
            "error"


stateWord : State -> String
stateWord state =
    case state of
        Running ->
            "Running"

        Queued ->
            "Queued"

        Done ->
            "Done"

        NeedsYou ->
            "Needs you"

        Failed ->
            "Failed"

        Stopped ->
            "Stopped"


statusTag : State -> String -> Html msg
statusTag state label =
    Html.div
        [ class
            ("cds--tag cds--tag--sm cds--tag--"
                ++ (case state of
                        Running ->
                            "blue"

                        Queued ->
                            "gray"

                        Done ->
                            "green"

                        NeedsYou ->
                            "magenta"

                        Failed ->
                            "red"

                        Stopped ->
                            "warm-gray"
                   )
            )
        ]
        [ Html.div [ class "cds--tag__custom-icon" ]
            [ icon
                (case state of
                    Running ->
                        "in-progress"

                    Queued ->
                        "pending--filled"

                    Done ->
                        "checkmark--filled"

                    NeedsYou ->
                        "warning--alt--filled"

                    Failed ->
                        "error--filled"

                    Stopped ->
                        "stop--filled"
                )
                []
            ]
        , Html.span [ class "cds--tag__label" ] [ Html.text label ]
        ]
