module Widget exposing
    ( BarAsking
    , Axis(..)
    , Branch
    , Change(..)
    , Clock(..)
    , Reading(..)
    , Tap
    , BarWaiting
    , asksFromBar
    , clock
    , waitsInBar
    , Chart(..)
    , Check
    , Color(..)
    , Dialog
    , Edge
    , Empty(..)
    , Entry
    , Extent(..)
    , FileTree
    , Fold(..)
    , Icon(..)
    , Lead(..)
    , Opener(..)
    , Brand(..)
    , Titled(..)
    , Way
    , ways
    , oneTimeCode
    , actions
    , Phrase(..)
    , Listed(..)
    , Press
    , Weight(..)
    , lede
    , section
    , listing
    , fact
    , obstacle
    , flagged
    , scan
    , presses
    , entryField
    , Chooser(..)
    , Option(..)
    , Offered
    , Here(..)
    , Someone
    , oneOf
    , explained
    , settled
    , Explained
    , pair
    , linkField
    , helper
    , hereNow
    , paragraph
    , sheet
    , asking
    , Lane
    , Loading(..)
    , Mark(..)
    , MenuItem
    , Moment
    , Node
    , Notice
    , Page
    , Pane
    , Pick(..)
    , Point
    , Ruling(..)
    , Step(..)
    , Support(..)
    , Switch(..)
    , TileSize(..)
    , Tone(..)
    , Widget
    , accordion
    , accordionOn
    , act
    , accordionWith
    , avatar
    , branch
    , breadcrumb
    , bullets
    , button
    , agentCallout
    , callout
    , choice
    , canvas
    , drawing
    , every
    , onFrame
    , appearing
    , covering
    , card
    , chart
    , chartWith
    , checkbox
    , clickableTile
    , code
    , codeDiff
    , column
    , columns
    , comboBox
    , composer
    , prompt
    , projects
    , setup
    , changed
    , controlledToggle
    , copy
    , since
    , calling
    , ago
    , thinking
    , thought
    , dashboard
    , date
    , details
    , dangerDialog
    , dialog
    , diff
    , dropdown
    , editableEditor
    , editor
    , embed
    , emptyState
    , excerpt
    , externalLink
    , feed
    , field
    , secret
    , file
    , fileTree
    , findInFiles
    , folder
    , form
    , gauge
    , grid
    , heading
    , icon
    , iconBranch
    , iconButton
    , kanban
    , keyValue
    , keys
    , keyValueWith
    , keyed
    , keyedTable
    , dataTable
    , choiceTable
    , tableSearch
    , helpedSelect
    , label
    , labelled
    , line
    , link
    , list
    , live
    , liveTile
    , Arrival(..)
    , Menu(..)
    , Waited
    , WaitingSource
    , WaitingOffer
    , waitingTile
    , waitingFeed
    , waitingNone
    , waitingNoneFeed
    , loading
    , masterDetail
    , menu
    , menuButton
    , menuCopy
    , menuItem
    , menuOf
    , metric
    , multiSelect
    , muted
    , none
    , notification
    , notifications
    , number
    , numbered
    , page
    , pagination
    , paneBar
    , panel
    , preview
    , film
    , photo
    , sound
    , progress
    , radio
    , rail
    , Ref
    , refTo
    , presenting
    , said
    , note
    , turn
    , chat
    , replaceInFiles
    , replacedExcerpt
    , row
    , participant
    , ruling
    , screen
    , search
    , searchable
    , select
    , skeleton
    , slider
    , split
    , splitOn
    , stat
    , status
    , statusList
    , steps
    , sticky
    , structuredList
    , switcher
    , switcherOn
    , table
    , tabs
    , tabsOn
    , tabsWith
    , tag
    , terminal
    , terminalNew
    , text
    , textArea
    , textInput
    , tile
    , timeline
    , timelineWith
    , toggle
    , toned
    , tonedButton
    , tonedMetric
    , tonedStat
    , toolbar
    , tooltip
    , tree
    , Post(..)
    , Side(..)
    , Being(..)
    , Warm(..)
    , warmth
    , Face
    , faces
    , spotlight
    , byline
    , evidence
    , wheel
    , conversation
    , labelTag
    , markdown
    , reviewDiff
    , tabNav
    )

{-| Carbon catalog: compose from patterns (page, dashboard, card, form, feed, kanban…) first, components only when none fits.
-}

import Action exposing (Action)
import Bus exposing (State(..))
import Canvas
import Live


{-| How text or a button stands out.
-}
type Tone
    = Normal
    | Muted
    | Accent
    | Good
    | Attention
    | Danger


{-| Who wrote a callout's words: the widget, or the agent named (the shell gives its callout Carbon's AI label).
-}
type Maker
    = Made
    | AgentMade String


{-| A Carbon support role: Info is blue, Success green, Warning yellow, Error red.
-}
type Support
    = Info
    | Success
    | Warning
    | Error


{-| A Carbon tag colour.
-}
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


{-| Where a step of a progress indicator stands.
-}
type Step
    = Complete
    | Current
    | Incomplete
    | Invalid


{-| What an inline loading shows.
-}
type Loading
    = Active
    | Finished
    | Errored
    | Inactive


{-| A toggle or a checkbox.
-}
type Switch
    = On
    | Off


{-| A chart of @carbon/charts.
-}
type Chart
    = BarChart
    | GroupedBarChart
    | StackedBarChart
    | LineChart
    | AreaChart
    | StackedAreaChart
    | ScatterChart
    | LollipopChart
    | DonutChart
    | PieChart
    | GaugeChart
    | MeterChart
    | RadarChart
    | HeatmapChart


{-| A Carbon icon from @carbon/icons; the status icons (success, failure, running, skipped, not run) carry their status colour.
-}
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


{-| What an empty state says is missing.
-}
type Empty
    = NoData
    | NotFound
    | Unexpected
    | Unauthorized
    | NoNotifications
    | NoTags


type Direction
    = Row
    | Column


{-| A chart threshold: a line at a value (`AtValue 80 "SLO"`) or at a key (`AtKey "08:44" "deploy"`).
-}
type Mark
    = AtValue Float String
    | AtKey String String


{-| A node of a tree view; built with `branch`, `folder` or `file`, and marked with `changed`.
-}
type Branch
    = Branch { id : String, label : String, icon : Maybe Icon, children : List Branch, fold : Fold, change : Change }


{-| What source control says of a tree entry: a coloured letter after its name (M, A, U, D, R, C); a folder with changes inside takes the colour alone.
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


{-| Whether a dialog's action can be undone; a destructive one confirms with Carbon's danger button.
-}
type Stakes
    = Safe
    | Destructive


{-| What a line excerpt shows of its match: the match found, or the match struck through and what replaces it.
-}
type Swap
    = Kept
    | Swapped String


{-| A tree of project files the person works in: the selected entry, the entry whose name is being typed (`naming`, its label is the text to start from), folds that `onFold` reports, and entries dragged onto others.
-}
type alias FileTree msg =
    { label : String
    , branches : List Branch
    , selected : Maybe String
    , naming : Maybe String
    , onSelect : String -> msg
    , onFold : Fold -> String -> msg
    , onName : String -> msg
    , onCancel : msg
    , onDrag : String -> msg
    , onDrop : String -> msg
    }


{-| Whether a tree node shows its children from the start.
-}
type Fold
    = Expanded
    | Collapsed


{-| One data point of a chart: `group` is the series, `key` the x label.
-}
type alias Point =
    { group : String, key : String, value : Float }


{-| A card on a canvas, placed at an explicit position.
-}
type alias Node msg =
    { id : String, x : Int, y : Int, width : Int, height : Int, body : Widget msg }


{-| An arrow between two canvas nodes.
-}
type alias Edge =
    { from : String, to : String, label : String }


{-| A whole page: Carbon page header with title, subtitle and actions over the body; put it under a screen.
-}
type alias Page msg =
    { title : String, subtitle : String, actions : List (Widget msg), body : Widget msg }


{-| A kanban lane: a titled column of cards, one lane per status.
-}
type alias Lane msg =
    { title : String, cards : List (Widget msg) }


{-| An entry of an overflow menu: a message to the program, or text the shell puts on the clipboard.
-}
type MenuItem msg
    = Pressing { label : String, onPress : msg }
    | Copying { label : String, text : String }


{-| One feed entry: what happened, details, and when or who.
-}
type alias Entry =
    { title : String, text : String, meta : String }


{-| Who a face stands for: a person, drawn as a circle in a warm colour, or an agent, drawn as a square in a cool one.
-}
type Being
    = Person Warm
    | Agent Color


{-| A person's colour, from Carbon's warm hues only, so a person never looks like an agent; `warmth` gives each person theirs.
-}
type Warm
    = Orange
    | Rose
    | Coral
    | Gold
    | Clay


{-| A participant's face: their name, who they are with their colour, their state as a badge, a line of what they do, and whether what happens now is about them.
-}
type alias Face =
    { name : String, being : Being, state : Maybe Icon, detail : String, lit : Pick }


{-| One timeline event and where it stands.
-}
type alias Moment =
    { label : String, note : String, step : Step }


{-| One row of a status list: a thing, its state and a note.
-}
type alias Check =
    { label : String, state : State, note : String }


{-| One notification of a notifications stack.
-}
type alias Notice =
    { kind : Support, title : String, text : String }


{-| A modal dialog: open while `open` is On; asks to confirm one action or close.
-}
type alias Dialog msg =
    { title : String, open : Switch, body : Widget msg, confirm : String, onConfirm : msg, onClose : msg }


{-| Which session a terminal shows first: a new login shell in the project root, or a session that already runs, by the id from `Terminal.ptyOpen`, `Terminal.ptyListFeed` or a process's `session` in `Terminal.listProcessesFeed`.
-}
type Attach
    = NewShell
    | Session String


{-| Which way a split lays its panes: side by side, or one above the other.
-}
type Axis
    = Across
    | Down


{-| How much a pane of a split takes before the person drags it: pixels, or a share of what the other panes leave.
-}
type Extent
    = Pixels Int
    | Share Int


{-| A pane of a split: its key (the person's size for it is kept by this key, wherever the pane moves), its first size, the least and the most pixels it may take, and what it holds.
-}
type alias Pane msg =
    { key : String, extent : Extent, least : Int, most : Maybe Int, body : Widget msg }


{-| A source of Waiting for you: its Store name (sentry, github, linear, datadog, stripe, grafana), whose icon the shell draws, and its title.
-}
type alias WaitingSource =
    { source : String, title : String }


{-| A source Waiting for you could read once connected: its Store name, its title, and what it brings here.
-}
type alias WaitingOffer =
    { source : String, title : String, brings : String }


{-| Whether something waiting came after what the person last saw.
-}
type Arrival
    = Arrived
    | Earlier


{-| Whether a card's ⋯ menu (Later, Mute this kind) is open.
-}
type Menu
    = MenuShut
    | MenuOpen


{-| One thing waiting for the person, as a card, with its presses.
-}
type alias Waited msg =
    { source : String
    , title : String
    , scope : String
    , age : String
    , meta : String
    , detail : List String
    , link : String
    , sourceTitle : String
    , arrival : Arrival
    , menu : Menu
    , onAsk : Action msg
    , onPick : msg
    , onLater : msg
    , onMute : msg
    , onMenu : msg
    }


{-| Whether a row is the one picked in its list.
-}
type Pick
    = Picked
    | Unpicked


{-| A decision only the person makes. A program places it; the shell draws its words from the decision itself and sends it to the core as the person's, so no program can make it or disguise it: accept a staged diff, ask its agent for changes, reject it outright (it ends that change and its agent's copy of the project), answer a question with one of its options, allow or deny a call that waits for consent, settle a merge conflict by keeping the goal branch or taking the agent's change, approve a pull request from GitHub or ask its author for changes, export the evidence of a staged change for an auditor (written beside the journal, as JSON and a printable page), raise the budget of a goal its budget stopped and let it go on (the shell asks how much), stop a running goal or one of its agents (the shell asks to confirm), try the turn of an agent that is not responding again.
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


type Widget msg
    = Stack Direction (List (Widget msg))
    | Text Tone String
    | Label String
    | Heading String
    | Stat { label : String, value : String, tone : Tone }
    | Gauge { label : String, value : Float, max : Float }
    | Status State String
    | Table { columns : List String, rows : List (List (Widget msg)) }
    | Button { label : String, tone : Tone, onPress : msg }
    | Field { placeholder : String, onSubmit : String -> msg }
    | Secret { integration : String, variable : String, about : String }
    | Tile (List (Widget msg))
    | ClickableTile { onPress : msg, body : List (Widget msg) }
      -- What it holds, taking these keys while the person's focus is in it: a game's arrows, a board's moves.
    | Keys { keys : List { key : String, onKey : msg }, body : Widget msg }
      -- What it holds, sent `onTick` every `every` milliseconds (at least 33) while it is on screen; nothing while hidden or closed.
    | Ticks { every : Int, onTick : msg, body : Widget msg }
      -- The whole view, shown in the person's chats as a card in the thread ("inline") or a banner over the composer ("banner"): `Chat.appear`.
    | Appear { place : String, body : Widget msg }
      -- The whole view, covering the screen for at most `seconds`, with Skip sending `skipped`: `Chat.appear (Chat.Cover ...)`.
    | Covering { seconds : Int, skipped : msg, body : Widget msg }
      -- The whole view, waiting in the app bar; what it holds opens from its item: `Bar.waits`.
    | WaitsInBar (BarWaiting msg)
      -- The whole view, asking for the person from the app bar: `Bar.asks`.
    | AsksFromBar (BarAsking msg)
      -- A clock in large digits: `clock`.
    | Clocked Clock
    | Grid (List { span : Int, body : Widget msg })
    | Tabs { panels : List { label : String, aside : List (Widget msg), body : Widget msg }, onSelect : Maybe (String -> msg) }
    | Accordion { panels : List { label : String, aside : List (Widget msg), body : Widget msg }, onSelect : Maybe (String -> msg) }
    | Switcher { panels : List { label : String, body : Widget msg }, onSelect : Maybe (String -> msg) }
    | Link { label : String, onPress : msg }
    | Tag { color : Color, label : String }
    | Notification { kind : Support, title : String, subtitle : String }
    | Code String
    | Tooltip { term : String, definition : String }
    | Avatar String
    | Steps (List { label : String, step : Step })
    | InlineLoading { state : Loading, label : String }
    | Skeleton Int
    | StructuredList { columns : List String, rows : List (List (Widget msg)) }
    | ContainedList { label : String, items : List (Widget msg) }
    | Bullets (List (Widget msg))
    | Numbered (List (Widget msg))
    | Tree { label : String, branches : List Branch, onSelect : String -> msg }
    | Pagination { page : Int, size : Int, total : Int, onPage : String -> msg }
    | Breadcrumb (List { label : String, onPress : msg })
    | TextArea { placeholder : String, onSubmit : String -> msg }
    | Search { placeholder : String, onSearch : String -> msg }
    | Toggle { label : String, state : Switch, onToggle : String -> msg }
    | Checkbox { label : String, state : Switch, onCheck : String -> msg }
    | Radio { label : String, options : List String, selected : String, onPick : String -> msg }
    | Select { label : String, helper : String, options : List String, selected : String, onPick : String -> msg }
    | Dropdown { label : String, options : List String, selected : String, onPick : String -> msg }
    | ComboBox { label : String, options : List String, selected : String, onPick : String -> msg }
    | MultiSelect { label : String, options : List String, selected : List String, onPick : String -> msg }
    | NumberInput { label : String, value : Float, min : Float, max : Float, step : Float, onChange : String -> msg }
    | Slider { label : String, value : Float, min : Float, max : Float, step : Float, onChange : String -> msg }
    | DatePicker { label : String, value : String, onDate : String -> msg }
    | OverflowMenu (List (MenuItem msg))
    | MenuButton { label : String, items : List { label : String, onPress : msg } }
    | Plot { chart : Chart, title : String, rows : List Point, marks : List Mark }
    | Source { path : String, language : String, text : String }
    | Diff { file : String, language : String, before : String, after : String }
    | Sticky { kind : Support, text : String }
    | Screen { title : String, body : Widget msg }
    | Canvas { nodes : List (Node msg), edges : List Edge }
    | Drawing (Canvas.Canvas msg)
      -- Rows `pitch` pixels apart down the left of `body`, a label and a note each: a chart's lanes named in words.
    | Labelled { pitch : Int, rows : List { label : String, note : String }, body : Widget msg }
    | Embed String
    | PageHeader { title : String, subtitle : String, actions : List (Widget msg) }
    | Card { title : String, body : Widget msg, footer : List (Widget msg) }
    | EmptyState { kind : Empty, title : String, text : String, actions : List (Widget msg) }
    | BigNumber { label : String, value : Float, unit : String, tone : Tone }
    | Indicator { state : State, label : String }
      -- Fields and their submit button: Enter in a text field submits, and its text fields empty once it is sent.
    | Form (List (Widget msg))
    | Toolbar (List (Widget msg))
    | Timeline (List Moment)
    | Modal { title : String, open : Switch, body : Widget msg, confirm : String, onConfirm : msg, onClose : msg, stakes : Stakes }
    | Glyph Icon
    | ExternalLink { label : String, url : String }
    | Editable { path : String, language : String, text : String, onChange : String -> msg, onSave : String -> msg }
    | Journal (List { label : String, note : String, step : Step, actions : List (Widget msg) })
    | ControlledToggle { label : String, state : Switch, onToggle : String -> msg }
      -- A live page of the project; only http://localhost:PORT and http://127.0.0.1:PORT addresses are shown.
    | Preview { url : String, title : String }
      -- A clip of this widget's own recordings with the system's play and pause: build it with `Audio.player`.
    | Sound { address : String, label : String }
    | Photo { address : String, label : String }
    | Film { address : String, label : String }
      -- A real terminal (x-terminal): tabs, split, find, clear with Cmd+K, copy and paste; tabs survive a reload.
    | Terminal Attach
      -- A file tree with selection, naming in place, folds the widget keeps and drag and drop.
    | Files { label : String, branches : List Branch, selected : Maybe String, naming : Maybe String, onSelect : String -> msg, onFold : String -> msg, onName : String -> msg, onCancel : msg, onDrag : String -> msg, onDrop : String -> msg }
      -- A line of text around one match, the match marked.
    | Excerpt { before : String, match : String, after : String, swap : Swap }
      -- A text input that reports every edit; it keeps its text unless a form it sits in is sent.
    | TextInput { label : String, placeholder : String, onInput : String -> msg }
      -- The project's find-in-files query; ⌘⇧F and the palette's Find in files focus it.
    | FindInFiles { placeholder : String, onInput : String -> msg }
      -- The project's replace-in-files text; the palette's Replace in files focuses it.
    | ReplaceInFiles { placeholder : String, onInput : String -> msg }
      -- Carbon's copy button: puts the text on the clipboard.
    | Copy { label : String, text : String }
      -- What something is doing now and since when (seconds of the core's clock); the shell keeps the time current.
    | Since { text : String, since : Float }
      -- A call of the widget's own in flight, by what it does; the shell says what it waits for and, after 10 s, why it still waits.
    | Calling String
      -- A model turn as it streams: its thinking and what it wrote so far, open, with how long it has thought (seconds of the core's clock).
    | Thinking { thinking : String, said : String, since : Float }
      -- A model turn's thinking once the turn is over, closed under how long it thought; the person opens it.
    | Thought { thinking : String, seconds : Float }
      -- What happened and how long ago, coarsely, as a chat says it: "Asked 31 min ago" (seconds of the core's clock).
    | Ago { text : String, at : Float }
      -- Markdown as GitHub writes it; raw HTML stays text and images show their alt text.
    | Markdown String
      -- A unified diff with review threads under their lines; a line number reports "LEFT:n" or "RIGHT:n".
    | ReviewDiff { path : String, patch : String, threads : List { side : String, line : Int, body : Widget msg }, onLine : String -> msg }
      -- Carbon tabs used as navigation: the widget owns the selected tab and draws its page below.
    | TabNav { tabs : List String, selected : String, onSelect : String -> msg }
      -- Panes the person resizes by dragging the hairline between them; the shell keeps their sizes and sends the program only the sizes the person let go at.
    | Split { key : String, axis : Axis, panes : List (Pane msg), onResize : Maybe (String -> msg) }
      -- A dense row of a list: icon, title, second line, a fact at the right, its action; a participant's face leads it.
    | ListRow { face : Maybe { name : String, color : Color }, icon : Maybe Icon, title : String, detail : String, meta : String, pick : Pick, run : Maybe (Action msg) }
      -- A block with a coloured edge that asks for attention: a label over its content.
    | Callout { kind : Support, label : String, body : List (Widget msg), maker : Maker }
      -- The body of the item the person chose under the host key (Action.Choose), else of the fallback: each person who looks sees their own choice.
    | Choice { host : String, fallback : String, choices : List { key : String, body : Widget msg } }
      -- A decision only the person makes, drawn by the shell.
    | Ruling Ruling
      -- The shell's goal composer: context, mentions, Goal or Ask, send.
    | Composer String
      -- The shell's start prompt: one wide field to begin with (a goal in a project; a project, a folder, a git URL or user@host with none open), and under it one quiet line.
    | Prompt String
      -- The shell's recent projects on this machine, by last activity, each with its branch and what waits there.
    | Projects
      -- The shell's setup: before a project's first goal its repository, model and first goal; with no project open, the ways to start and the machines.
    | Setup
      -- A quiet list beside a canvas's column, at the canvas's left edge when both fit; on a narrow canvas it waits behind its label.
    | Rail { label : String, body : Widget msg }
      -- Something of TeaIDE drawn as an object: the person can focus it (then "this" names it), and its menu offers Open, Ask about it and Start a goal with it.
    | Presenting { ref : String, body : Widget msg }
      -- The person's own words in a chat, with how long ago they said them (seconds of the core's clock).
    | Spoken { text : String, at : Float }
      -- A quiet line of what a chat did besides the person's words, with how long ago.
    | Note { text : String, at : Float }
      -- One turn the system took in a chat: who took it, then what it did and what waits.
    | Turn { label : String, body : List (Widget msg) }
      -- A chat in a list of chats: its state's glyph, title, a second line, how long ago it last moved, and what pressing it does.
    | Chat { icon : Maybe Icon, title : String, detail : String, at : Float, pick : Pick, run : Maybe (Action msg) }
      -- A ghost icon-only button with a tooltip.
    | IconButton { icon : Icon, label : String, run : Action msg }
      -- A ghost text button that runs an action.
    | Act { label : String, run : Action msg }
      -- The actions of the pane a widget fills; the shell puts them in the pane's header.
    | PaneBar (List (Widget msg))
      -- A column whose items carry keys: a reordered item keeps its place on screen instead of being drawn again.
    | Keyed (List { key : String, body : Widget msg })
      -- A table whose rows carry keys, as Keyed does for a column.
    | KeyedTable { columns : List String, rows : List { key : String, cells : List (Widget msg) } }
      -- Carbon's data table with its title, description and toolbar; its rows carry keys, and a chosen table picks one row under a host key (Action.Choose).
    | DataTable { title : String, description : String, toolbar : List (Widget msg), columns : List String, rows : List { key : String, cells : List (Widget msg) }, selection : Selection }
      -- The search of a data table's toolbar: it filters the table's rows as the person types.
    | TableSearch String
      -- A row of participants' faces: people first, then agents, each with its name and what it does under it.
    | Faces (List Face)
      -- The one thing happening now, drawn large: whose it is, what it is, its words, then what can be done about it.
    | Spotlight { face : Face, label : String, words : String, body : List (Widget msg) }
      -- A small face and a few words on one line: who asked, wrote or approved something.
    | Byline { face : Face, text : String }
      -- What the journal proves about a change: a title, where it stands as a tag, rows of a label and what it holds, then the decisions, pinned to the foot of a narrow pane.
    | EvidenceCard { title : String, standing : { color : Color, label : String }, rows : List { label : String, value : List (Widget msg) }, actions : List (Widget msg) }
      -- The shared wheel of a running goal: a title and what it steers, who has it, what can be done with it, then the words waiting for its holder, in order, each with who said them and how long ago.
    | SharedWheel { title : String, about : String, holder : Maybe Face, steers : String, actions : List (Widget msg), queue : List { face : Face, who : String, at : Float, text : String, actions : List (Widget msg) } }
      -- A widget drawn as a system sheet: what opens it in Home's top line, its heading and its blocks.
    | Sheet { opener : Opener, heading : String, body : List (Widget msg) }
      -- A widget drawn as a system sheet that asks the person: what opens it, its question, its blocks, the answers, and what closing it means.
    | Asking { opener : Opener, heading : String, body : List (Widget msg), answers : List (Press msg), dismiss : msg }
      -- A sheet's running text under its heading, in the secondary colour.
    | Lede String
      -- A sheet's paragraph in the text colour, its phrases plain words or code.
    | Paragraph (List Phrase)
      -- A titled block of a sheet.
    | Section { title : String, body : List (Widget msg) }
      -- A sheet's list: rows between hairlines, each led by a face or an icon, and a row that asks before it destroys.
    | Listing (List (Listed msg))
      -- A fact with its icon, the icon toned, its detail and the cautions under it.
    | Fact { icon : Icon, tone : Tone, title : String, detail : String, cautions : List String, presses : List (Press msg) }
      -- What stands in the way, with a warning mark, why, and the ways past it.
    | Obstacle { title : String, text : String, presses : List (Press msg) }
      -- A line of small words after a warning mark, its presses as links at its end.
    | Flagged { words : String, presses : List (Press msg) }
      -- A code to scan beside the same code to type: the image, the words before the code, the code, a helper line, the presses.
    | Scan { image : String, label : String, code : String, helper : String, presses : List (Press msg) }
      -- A sheet's row of buttons.
    | Presses (List (Press msg))
      -- A sheet's closing row of buttons, at its end: the way back or out, then the way forward.
    | Actions (List (Press msg))
      -- A sheet's labelled text field with its helper line, starting with the given text until the person types; Enter submits what is typed.
    | EntryField { label : String, helper : String, start : String, onInput : String -> msg, onSubmit : String -> msg }
      -- A sheet's choice of exactly one of several: how it is drawn, its label, the options before the picked one, the picked one, the options after it, and a helper line under it ("" for none).
    | OneOf { chooser : Chooser, label : String, before : List (Option msg), picked : Offered msg, after : List (Option msg), helper : String }
      -- A sheet's choice whose options each say what they mean, one under another.
    | ExplainedOf { label : String, before : List (Explained msg), picked : Explained msg, after : List (Explained msg) }
      -- A choice made elsewhere, shown in its field: its label, what it is, and why.
    | Settled { label : String, words : String, helper : String }
      -- Two blocks of a sheet side by side: a wide one and a 160 px one at its right; stacked on a phone.
    | Pair { wide : Widget msg, narrow : Widget msg }
      -- A link to hand on: its label, and the link in mono beside a Copy button that copies it.
    | LinkField { label : String, link : String }
      -- A sheet's helper line: small words in the helper colour.
    | Helper String
      -- A sheet's ways to sign in, full-width bordered buttons each led by its brand's mark, under an optional label.
    | Ways { title : Titled, ways : List (Way msg) }
      -- A short code to check somewhere else, large in mono, with a helper line under it.
    | OneTimeCode { code : String, helper : String }
      -- Who is here now on one line, people and agents, each a face on their colour and the words after it.
    | HereNow (List Here)
      -- A widget's live tile on a start screen: a badge count, and faces by size, each a few frames the tile flips through; the body is drawn everywhere else.
    | LiveTile { badge : Maybe Int, faces : List { size : TileSize, frames : List (Widget msg) }, body : Widget msg }
      -- Waiting for you on Home (board M): the count, the newest few with their source's mark and age, and the sources line, or the last change by words with its Undo.
    | WaitingTile { count : Int, rows : List { source : String, title : String, age : String }, sources : List WaitingSource, change : Maybe { words : String, onUndo : msg } }
      -- Waiting for you on Home with nothing connected yet: it says so, names the first few sources it would read, and offers one way to connect them.
    | WaitingNone { offers : List WaitingOffer, onConnect : Action msg }
      -- Waiting for you opened with nothing connected: what each source would bring here, and the one way to connect them.
    | WaitingNoneFeed { offers : List WaitingOffer, onConnect : Action msg }
      -- Waiting for you opened: filter chips by source with counts, the new items (with Mark all seen) and the earlier ones as cards, a foot line, and on the phone the item picked as a sheet.
    | WaitingFeed { chips : List { source : Maybe String, label : String, count : Int, lit : Pick, onPick : msg }, fresh : List (Waited msg), earlier : List (Waited msg), onSeen : msg, foot : String, picked : Maybe (Waited msg), onClose : msg }


{-| The mark that leads a way to sign in: a provider's own, or the lock of a company's sign-in.
-}
type Brand
    = GitHubBrand
    | GoogleBrand
    | AppleBrand
    | MicrosoftBrand
    | WorkBrand


{-| Whether a group of ways has a label above it.
-}
type Titled
    = Untitled
    | Titled String


{-| A way to sign in: its brand's mark, its words and what pressing it does.
-}
type alias Way msg =
    { brand : Brand, label : String, onPress : msg }


{-| What opens a sheet: a person's face and name or words in Home's top line, or the Share button in the Chats app's bar.
-}
type Opener
    = OpenedByFace String
    | OpenedByWords String
    | OpenedByShare


{-| A phrase of a sheet's paragraph: plain words, or code drawn in mono.
-}
type Phrase
    = Prose String
    | Mono String


{-| What leads a row of a sheet's list: a person's face by their name, a person's face on their colour, an icon, or nothing.
-}
type Lead
    = LeadFace String
    | LeadPerson { name : String, color : Color }
    | LeadIcon Icon
    | LeadNone


{-| How much a sheet's button weighs: the way forward, the plain choice beside it, a bordered choice, a quiet link, one that destroys after asking, or the one that destroys now.
-}
type Weight
    = Leading
    | Plain
    | Bordered
    | Quiet
    | Risky
    | Destroying


{-| A sheet's button: its label, its weight and what pressing it does.
-}
type alias Press msg =
    { label : String, weight : Weight, onPress : msg }


{-| A row of a sheet's list: what leads it, its title, its detail line and its presses; or the question a destroying press asks in the row's place.
-}
type Listed msg
    = Listed { lead : Lead, title : String, detail : String, presses : List (Press msg) }
    | Confirming { question : String, detail : String, presses : List (Press msg) }


{-| How a sheet's choice of one of several is drawn: side by side as a content switcher, folded into a dropdown, or as radio buttons in a row.
-}
type Chooser
    = AsSwitcher
    | AsDropdown
    | AsRadios


{-| An option the person can pick: its label and what picking it does.
-}
type alias Offered msg =
    { label : String, onPick : msg }


{-| An option of a sheet's choice that is not picked: one the person can pick, or one shown but not available, drawn disabled.
-}
type Option msg
    = Choosable (Offered msg)
    | Unavailable String


{-| A clock that counts down to a moment (milliseconds since 1970), or one standing with so many seconds left; `Bar.countdown` gives it.
-}
type Clock
    = CountsTo { until : Int }
    | StandsAt { left : Int }


{-| What an app's item in the bar reads beside its glyph: words, or a clock.
-}
type Reading
    = Says String
    | Clocks Clock


{-| A press of an app in the bar: its label and what it does.
-}
type alias Tap msg =
    { label : String, onPress : msg }


{-| An app waiting in the app bar: its glyph and reading there, and what opens from it, with quiet links at its end.
-}
type alias BarWaiting msg =
    { glyph : String, reading : Reading, body : List (Widget msg), links : List (Tap msg) }


{-| An app asking for the person: its glyph and reading in the bar, the card's heading and words, and its answers, the way forward first.
-}
type alias BarAsking msg =
    { glyph : String, reading : Reading, heading : String, text : String, go : Tap msg, others : List (Tap msg) }


{-| A person drawn by face: their name (its first letter is the face), their colour, and the words beside the face.
-}
type alias Someone =
    { name : String, color : Color, words : String }


{-| Who is here now: a person by face, or an agent by its maker's mark ("claude", "openai", "qwen"; the first letter of
its name when there is none) on its colour, with the words beside it.
-}
type Here
    = PersonHere Someone
    | AgentHere { name : String, color : Color, mark : Maybe String, words : String }


{-| An option that says what it means under its label.
-}
type alias Explained msg =
    { label : String, detail : String, onPick : msg }


explained : { label : String, before : List (Explained msg), picked : Explained msg, after : List (Explained msg) } -> Widget msg
explained spec =
    ExplainedOf spec


settled : { label : String, words : String, helper : String } -> Widget msg
settled spec =
    Settled spec


oneOf : { chooser : Chooser, label : String, before : List (Option msg), picked : Offered msg, after : List (Option msg), helper : String } -> Widget msg
oneOf spec =
    OneOf spec


pair : Widget msg -> Widget msg -> Widget msg
pair wide narrow =
    Pair { wide = wide, narrow = narrow }


linkField : { label : String, link : String } -> Widget msg
linkField spec =
    LinkField spec


helper : String -> Widget msg
helper words =
    Helper words


hereNow : List Here -> Widget msg
hereNow present =
    HereNow present


ways : { title : Titled, ways : List (Way msg) } -> Widget msg
ways spec =
    Ways spec


oneTimeCode : { code : String, helper : String } -> Widget msg
oneTimeCode spec =
    OneTimeCode spec


sheet : { opener : Opener, heading : String, body : List (Widget msg) } -> Widget msg
sheet spec =
    Sheet spec


asking : { opener : Opener, heading : String, body : List (Widget msg), answers : List (Press msg), dismiss : msg } -> Widget msg
asking spec =
    Asking spec


paragraph : List Phrase -> Widget msg
paragraph phrases =
    Paragraph phrases


lede : String -> Widget msg
lede words =
    Lede words


section : String -> List (Widget msg) -> Widget msg
section title body =
    Section { title = title, body = body }


listing : List (Listed msg) -> Widget msg
listing rows =
    Listing rows


fact : { icon : Icon, tone : Tone, title : String, detail : String, cautions : List String, presses : List (Press msg) } -> Widget msg
fact spec =
    Fact spec


obstacle : { title : String, text : String, presses : List (Press msg) } -> Widget msg
obstacle spec =
    Obstacle spec


flagged : { words : String, presses : List (Press msg) } -> Widget msg
flagged spec =
    Flagged spec


scan : { image : String, label : String, code : String, helper : String, presses : List (Press msg) } -> Widget msg
scan spec =
    Scan spec


actions : List (Press msg) -> Widget msg
actions all =
    Actions all


presses : List (Press msg) -> Widget msg
presses all =
    Presses all


entryField : { label : String, helper : String, start : String, onInput : String -> msg, onSubmit : String -> msg } -> Widget msg
entryField spec =
    EntryField spec


{-| Whether a data table's rows are picked: not at all, or one at a time under a host key, the fallback until the person picks.
-}
type Selection
    = NoSelection
    | ChosenUnder { host : String, fallback : String }


{-| The size of a live tile on a start screen, in cells of its grid: small (1×1), medium (2×2), wide (4×2), large (4×4).
-}
type TileSize
    = Small
    | Medium
    | Wide
    | Large


waitingTile : { count : Int, rows : List { source : String, title : String, age : String }, sources : List WaitingSource, change : Maybe { words : String, onUndo : msg } } -> Widget msg
waitingTile spec =
    WaitingTile spec


waitingFeed : { chips : List { source : Maybe String, label : String, count : Int, lit : Pick, onPick : msg }, fresh : List (Waited msg), earlier : List (Waited msg), onSeen : msg, foot : String, picked : Maybe (Waited msg), onClose : msg } -> Widget msg
waitingFeed spec =
    WaitingFeed spec


waitingNone : { offers : List WaitingOffer, onConnect : Action msg } -> Widget msg
waitingNone spec =
    WaitingNone spec


waitingNoneFeed : { offers : List WaitingOffer, onConnect : Action msg } -> Widget msg
waitingNoneFeed spec =
    WaitingNoneFeed spec


liveTile : { badge : Maybe Int, faces : List ( TileSize, List (Widget msg) ) } -> Widget msg -> Widget msg
liveTile declared body =
    LiveTile { badge = declared.badge, faces = List.map (\( size, frames ) -> { size = size, frames = frames }) declared.faces, body = body }


panel : String -> List (Widget msg) -> Widget msg
panel title children =
    Stack Column (Label title :: children)


column : List (Widget msg) -> Widget msg
column children =
    Stack Column children


line : List (Widget msg) -> Widget msg
line children =
    Stack Row children


tile : List (Widget msg) -> Widget msg
tile children =
    Tile children


{-| What the body draws, taking keys while the person's focus is in it (a click into it gives it the focus), each key
named as the browser names it: `"ArrowLeft"`, `"ArrowUp"`, `" "` for Space, `"Enter"`, `"r"`. A game, a board or anything
played with the keyboard binds its keys here; every other key goes on as usual. On a touch screen a swipe across it is
the arrow key in its direction, so a game bound to the arrows plays on a phone too: its help says "arrow keys or swipe".

    Widget.keys
        [ ( "ArrowLeft", Move Left ), ( "ArrowRight", Move Right ), ( "ArrowUp", Move Up ), ( "ArrowDown", Move Down ) ]
        (board model)

-}
keys : List ( String, msg ) -> Widget msg -> Widget msg
keys bound body =
    Keys { keys = List.map (\( key, message ) -> { key = key, onKey = message }) bound, body = body }


{-| What the body draws, with a clock: `msg` comes every `ms` milliseconds while the widget is on screen, never faster
than every 33 ms, and not at all while it is hidden, off screen or closed. Widgets have no `Time`, `Browser.Events` or
`Process`: this is their clock. Count the ticks in the model for the time that passed.

    Widget.every 1000 Second (clock model)

-}
every : Int -> msg -> Widget msg -> Widget msg
every ms message body =
    Ticks { every = max 33 ms, onTick = message, body = body }


{-| What the body draws, with `msg` on every frame the screen draws while the widget is on screen, at most every 33 ms:
an animation steps its model on each one, such as particles that move and fade.

    Widget.onFrame Frame (Widget.drawing (Canvas.draw { width = 320, height = 200 } (particles model)))

-}
onFrame : msg -> Widget msg -> Widget msg
onFrame message body =
    Ticks { every = 33, onTick = message, body = body }


{-| The view, shown in the person's chats; write `Chat.appear Chat.Inline view` instead.
-}
appearing : String -> Widget msg -> Widget msg
appearing place body =
    Appear { place = place, body = body }


{-| The view, covering the screen; write `Chat.appear (Chat.Cover { seconds = 20, skipped = Skipped }) view` instead.
-}
covering : { seconds : Int, skipped : msg } -> Widget msg -> Widget msg
covering cover body =
    Covering { seconds = cover.seconds, skipped = cover.skipped, body = body }


{-| The view, waiting in the app bar; write `Bar.waits` instead.
-}
waitsInBar : BarWaiting msg -> Widget msg
waitsInBar spec =
    WaitsInBar spec


{-| The view, asking for the person from the app bar; write `Bar.asks` instead.
-}
asksFromBar : BarAsking msg -> Widget msg
asksFromBar spec =
    AsksFromBar spec


{-| A clock in large digits, such as 14:20, that the screen keeps moving by itself.
-}
clock : Clock -> Widget msg
clock shown =
    Clocked shown


clickableTile : msg -> List (Widget msg) -> Widget msg
clickableTile message children =
    ClickableTile { onPress = message, body = children }


grid : List ( Int, Widget msg ) -> Widget msg
grid cells =
    Grid (List.map (\( span, body ) -> { span = span, body = body }) cells)


columns : List (Widget msg) -> Widget msg
columns children =
    Grid (List.map (\body -> { span = 16 // max 1 (List.length children), body = body }) children)


tabs : List ( String, Widget msg ) -> Widget msg
tabs panels =
    Tabs { panels = List.map (\( name, body ) -> { label = name, aside = [], body = body }) panels, onSelect = Nothing }


tabsWith : List { label : String, aside : List (Widget msg), body : Widget msg } -> Widget msg
tabsWith panels =
    Tabs { panels = panels, onSelect = Nothing }


tabsOn : List { label : String, aside : List (Widget msg), body : Widget msg } -> (String -> msg) -> Widget msg
tabsOn panels toMsg =
    Tabs { panels = panels, onSelect = Just toMsg }


accordion : List ( String, Widget msg ) -> Widget msg
accordion panels =
    Accordion { panels = List.map (\( name, body ) -> { label = name, aside = [], body = body }) panels, onSelect = Nothing }


accordionWith : List { label : String, aside : List (Widget msg), body : Widget msg } -> Widget msg
accordionWith panels =
    Accordion { panels = panels, onSelect = Nothing }


accordionOn : List { label : String, aside : List (Widget msg), body : Widget msg } -> (String -> msg) -> Widget msg
accordionOn panels toMsg =
    Accordion { panels = panels, onSelect = Just toMsg }


switcher : List ( String, Widget msg ) -> Widget msg
switcher panels =
    Switcher { panels = List.map (\( name, body ) -> { label = name, body = body }) panels, onSelect = Nothing }


switcherOn : List ( String, Widget msg ) -> (String -> msg) -> Widget msg
switcherOn panels toMsg =
    Switcher { panels = List.map (\( name, body ) -> { label = name, body = body }) panels, onSelect = Just toMsg }


screen : String -> Widget msg -> Widget msg
screen title body =
    Screen { title = title, body = body }


canvas : List (Node msg) -> List Edge -> Widget msg
canvas nodes edges =
    Canvas { nodes = nodes, edges = edges }


drawing : Canvas.Canvas msg -> Widget msg
drawing picture =
    Drawing picture


labelled : { pitch : Int, rows : List { label : String, note : String } } -> Widget msg -> Widget msg
labelled lanes body =
    Labelled { pitch = lanes.pitch, rows = lanes.rows, body = body }


embed : String -> Widget msg
embed name =
    Embed name


preview : { url : String, title : String } -> Widget msg
preview page =
    Preview page


{-| A clip this widget recorded, with play and pause. Use `Audio.player clip`; an address that is not one of the widget's own clips plays nothing.
-}
sound : { address : String, label : String } -> Widget msg
sound clip =
    Sound clip


photo : { address : String, label : String } -> Widget msg
photo shown =
    Photo shown


film : { address : String, label : String } -> Widget msg
film shown =
    Film shown


terminal : { session : String } -> Widget msg
terminal attach =
    Terminal (Session attach.session)


terminalNew : Widget msg
terminalNew =
    Terminal NewShell


sticky : Support -> String -> Widget msg
sticky kind value =
    Sticky { kind = kind, text = value }


heading : String -> Widget msg
heading value =
    Heading value


text : String -> Widget msg
text value =
    Text Normal value


muted : String -> Widget msg
muted value =
    Text Muted value


toned : Tone -> String -> Widget msg
toned tone value =
    Text tone value


label : String -> Widget msg
label value =
    Label value


link : String -> msg -> Widget msg
link name message =
    Link { label = name, onPress = message }


externalLink : String -> String -> Widget msg
externalLink name url =
    ExternalLink { label = name, url = url }


icon : Icon -> Widget msg
icon glyph =
    Glyph glyph


tag : Color -> String -> Widget msg
tag color name =
    Tag { color = color, label = name }


notification : Support -> String -> String -> Widget msg
notification kind title subtitle =
    Notification { kind = kind, title = title, subtitle = subtitle }


code : String -> Widget msg
code value =
    Code value


tooltip : String -> String -> Widget msg
tooltip term definition =
    Tooltip { term = term, definition = definition }


avatar : String -> Widget msg
avatar name =
    Avatar name


stat : String -> String -> Widget msg
stat name value =
    Stat { label = name, value = value, tone = Normal }


tonedStat : Tone -> String -> String -> Widget msg
tonedStat tone name value =
    Stat { label = name, value = value, tone = tone }


status : State -> String -> Widget msg
status state note =
    Status state note


gauge : Int -> Int -> Widget msg
gauge value most =
    Gauge { label = "", value = toFloat value, max = toFloat most }


progress : String -> Int -> Int -> Widget msg
progress name value most =
    Gauge { label = name, value = toFloat value, max = toFloat most }


steps : List ( String, Step ) -> Widget msg
steps items =
    Steps (List.map (\( name, step ) -> { label = name, step = step }) items)


loading : Loading -> String -> Widget msg
loading state name =
    InlineLoading { state = state, label = name }


skeleton : Int -> Widget msg
skeleton lines =
    Skeleton lines


table : List String -> List (List (Widget msg)) -> Widget msg
table names rows =
    Table { columns = names, rows = rows }


{-| A column whose items carry keys (an issue's number, a file's path): when items move, are added or go away, the others keep their place on screen. Use it for any list whose order changes.
-}
keyed : List ( String, Widget msg ) -> Widget msg
keyed items =
    Keyed (List.map (\( key, body ) -> { key = key, body = body }) items)


dataTable : { title : String, description : String, toolbar : List (Widget msg), columns : List String } -> List ( String, List (Widget msg) ) -> Widget msg
dataTable header rows =
    DataTable { title = header.title, description = header.description, toolbar = header.toolbar, columns = header.columns, rows = List.map (\( key, cells ) -> { key = key, cells = cells }) rows, selection = NoSelection }


choiceTable : { title : String, host : String, fallback : String, toolbar : List (Widget msg), columns : List String } -> List ( String, List (Widget msg) ) -> Widget msg
choiceTable header rows =
    DataTable { title = header.title, description = "", toolbar = header.toolbar, columns = header.columns, rows = List.map (\( key, cells ) -> { key = key, cells = cells }) rows, selection = ChosenUnder { host = header.host, fallback = header.fallback } }


tableSearch : String -> Widget msg
tableSearch placeholder =
    TableSearch placeholder


{-| A table whose rows carry keys, so a row that moves keeps its place on screen.
-}
keyedTable : List String -> List ( String, List (Widget msg) ) -> Widget msg
keyedTable names rows =
    KeyedTable { columns = names, rows = List.map (\( key, cells ) -> { key = key, cells = cells }) rows }


structuredList : List String -> List (List (Widget msg)) -> Widget msg
structuredList names rows =
    StructuredList { columns = names, rows = rows }


list : String -> List (Widget msg) -> Widget msg
list name items =
    ContainedList { label = name, items = items }


bullets : List (Widget msg) -> Widget msg
bullets items =
    Bullets items


numbered : List (Widget msg) -> Widget msg
numbered items =
    Numbered items


tree : String -> List Branch -> (String -> msg) -> Widget msg
tree name branches toMsg =
    Tree { label = name, branches = branches, onSelect = toMsg }


branch : String -> String -> List Branch -> Branch
branch id name children =
    Branch { id = id, label = name, icon = Nothing, children = children, fold = Collapsed, change = Unchanged }


folder : String -> String -> List Branch -> Branch
folder id name children =
    Branch { id = id, label = name, icon = Just FolderIcon, children = children, fold = Collapsed, change = Unchanged }


file : String -> String -> Branch
file id name =
    Branch { id = id, label = name, icon = Just DocumentIcon, children = [], fold = Collapsed, change = Unchanged }


iconBranch : Icon -> Fold -> String -> String -> List Branch -> Branch
iconBranch shape fold id name children =
    Branch { id = id, label = name, icon = Just shape, children = children, fold = fold, change = Unchanged }


changed : Change -> Branch -> Branch
changed change (Branch node) =
    Branch { node | change = change }


fileTree : FileTree msg -> Widget msg
fileTree spec =
    Files
        { label = spec.label
        , branches = spec.branches
        , selected = spec.selected
        , naming = spec.naming
        , onSelect = spec.onSelect
        , onFold =
            \value ->
                if String.startsWith "Expanded " value then
                    spec.onFold Expanded (String.dropLeft 9 value)

                else
                    spec.onFold Collapsed (String.dropLeft 10 value)
        , onName = spec.onName
        , onCancel = spec.onCancel
        , onDrag = spec.onDrag
        , onDrop = spec.onDrop
        }


excerpt : String -> String -> String -> Widget msg
excerpt before found after =
    Excerpt { before = before, match = found, after = after, swap = Kept }


replacedExcerpt : String -> String -> String -> String -> Widget msg
replacedExcerpt before found replacement after =
    Excerpt { before = before, match = found, after = after, swap = Swapped replacement }


textInput : String -> String -> (String -> msg) -> Widget msg
textInput name placeholder toMsg =
    TextInput { label = name, placeholder = placeholder, onInput = toMsg }


findInFiles : String -> (String -> msg) -> Widget msg
findInFiles placeholder toMsg =
    FindInFiles { placeholder = placeholder, onInput = toMsg }


replaceInFiles : String -> (String -> msg) -> Widget msg
replaceInFiles placeholder toMsg =
    ReplaceInFiles { placeholder = placeholder, onInput = toMsg }


copy : String -> String -> Widget msg
copy name value =
    Copy { label = name, text = value }


{-| A calm live line: what something is doing and how long it has been at it, such as "Reading doc/sql/ddl.md · turn 2 · 14 s". The time is the core's clock in seconds, as the Bus gives it; the shell counts on from it.
-}
since : String -> Float -> Widget msg
since text moment =
    Since { text = text, since = moment }


{-| A call of the widget's own in flight, as one line by what it does, such as "Switch to klean2"; put it beside the control
that made the call. The shell adds what the call waits for ("Waiting for your OK" while a consent card waits at that
control, else the integration it went to: "Waiting for git") and, after 10 s, why it still waits and for how long.
-}
calling : String -> Widget msg
calling doing =
    Calling doing


{-| A model turn as it streams: its thinking and what it wrote so far, open under "Thinking" and how long it has thought; `since` is the core's clock in seconds, as the Bus gives it.
-}
thinking : { thinking : String, said : String, since : Float } -> Widget msg
thinking turn =
    Thinking turn


{-| A model turn's thinking once the turn is over, closed under "Thought for 40 s"; the person opens it to read it again.
-}
thought : { thinking : String, seconds : Float } -> Widget msg
thought turn =
    Thought turn


{-| What happened and how long ago, such as "Asked 31 min ago"; the time is the core's clock in seconds, and the shell keeps it current.
-}
ago : String -> Float -> Widget msg
ago text moment =
    Ago { text = text, at = moment }


pagination : { page : Int, size : Int, total : Int } -> (Int -> msg) -> Widget msg
pagination at toMsg =
    Pagination
        { page = at.page
        , size = at.size
        , total = at.total
        , onPage = \value -> toMsg (Maybe.withDefault at.page (String.toInt value))
        }


breadcrumb : List ( String, msg ) -> Widget msg
breadcrumb items =
    Breadcrumb (List.map (\( name, message ) -> { label = name, onPress = message }) items)


button : String -> msg -> Widget msg
button name message =
    Button { label = name, tone = Accent, onPress = message }


tonedButton : Tone -> String -> msg -> Widget msg
tonedButton tone name message =
    Button { label = name, tone = tone, onPress = message }


field : String -> (String -> msg) -> Widget msg
field placeholder toMsg =
    Field { placeholder = placeholder, onSubmit = toMsg }


secret : { integration : String, variable : String, about : String } -> Widget msg
secret asked =
    Secret asked


textArea : String -> (String -> msg) -> Widget msg
textArea placeholder toMsg =
    TextArea { placeholder = placeholder, onSubmit = toMsg }


search : String -> (String -> msg) -> Widget msg
search placeholder toMsg =
    Search { placeholder = placeholder, onSearch = toMsg }


toggle : String -> Switch -> (Switch -> msg) -> Widget msg
toggle name state toMsg =
    Toggle { label = name, state = state, onToggle = \value -> toMsg (switched value) }


controlledToggle : String -> Switch -> (Switch -> msg) -> Widget msg
controlledToggle name state toMsg =
    ControlledToggle { label = name, state = state, onToggle = \value -> toMsg (switched value) }


checkbox : String -> Switch -> (Switch -> msg) -> Widget msg
checkbox name state toMsg =
    Checkbox { label = name, state = state, onCheck = \value -> toMsg (switched value) }


switched : String -> Switch
switched value =
    if value == "On" then
        On

    else
        Off


radio : String -> List String -> String -> (String -> msg) -> Widget msg
radio name options selected toMsg =
    Radio { label = name, options = options, selected = selected, onPick = toMsg }


select : String -> List String -> String -> (String -> msg) -> Widget msg
select name options selected toMsg =
    Select { label = name, helper = "", options = options, selected = selected, onPick = toMsg }


helpedSelect : { label : String, helper : String, options : List String, selected : String } -> (String -> msg) -> Widget msg
helpedSelect field toMsg =
    Select { label = field.label, helper = field.helper, options = field.options, selected = field.selected, onPick = toMsg }


dropdown : String -> List String -> String -> (String -> msg) -> Widget msg
dropdown name options selected toMsg =
    Dropdown { label = name, options = options, selected = selected, onPick = toMsg }


comboBox : String -> List String -> String -> (String -> msg) -> Widget msg
comboBox name options selected toMsg =
    ComboBox { label = name, options = options, selected = selected, onPick = toMsg }


multiSelect : String -> List String -> List String -> (List String -> msg) -> Widget msg
multiSelect name options selected toMsg =
    MultiSelect
        { label = name
        , options = options
        , selected = selected
        , onPick = \value -> toMsg (List.filter (\one -> one /= "") (String.split "," value))
        }


number : String -> { value : Float, min : Float, max : Float, step : Float } -> (Float -> msg) -> Widget msg
number name range toMsg =
    NumberInput
        { label = name
        , value = range.value
        , min = range.min
        , max = range.max
        , step = range.step
        , onChange = \value -> toMsg (Maybe.withDefault range.value (String.toFloat value))
        }


slider : String -> { value : Float, min : Float, max : Float, step : Float } -> (Float -> msg) -> Widget msg
slider name range toMsg =
    Slider
        { label = name
        , value = range.value
        , min = range.min
        , max = range.max
        , step = range.step
        , onChange = \value -> toMsg (Maybe.withDefault range.value (String.toFloat value))
        }


date : String -> String -> (String -> msg) -> Widget msg
date name value toMsg =
    DatePicker { label = name, value = value, onDate = toMsg }


menu : List ( String, msg ) -> Widget msg
menu items =
    OverflowMenu (List.map (\( name, message ) -> menuItem name message) items)


menuOf : List (MenuItem msg) -> Widget msg
menuOf items =
    OverflowMenu items


menuItem : String -> msg -> MenuItem msg
menuItem name message =
    Pressing { label = name, onPress = message }


menuCopy : String -> String -> MenuItem msg
menuCopy name value =
    Copying { label = name, text = value }


menuButton : String -> List ( String, msg ) -> Widget msg
menuButton name items =
    MenuButton { label = name, items = List.map (\( item, message ) -> { label = item, onPress = message }) items }


chart : Chart -> String -> List Point -> Widget msg
chart kind title rows =
    Plot { chart = kind, title = title, rows = rows, marks = [] }


chartWith : Chart -> String -> List Point -> List Mark -> Widget msg
chartWith kind title rows marks =
    Plot { chart = kind, title = title, rows = rows, marks = marks }


editor : String -> String -> String -> Widget msg
editor path language value =
    Source { path = path, language = language, text = value }


editableEditor : String -> String -> String -> (String -> msg) -> (String -> msg) -> Widget msg
editableEditor path language value onChange onSave =
    Editable { path = path, language = language, text = value, onChange = onChange, onSave = onSave }


diff : String -> String -> String -> Widget msg
diff path before after =
    Diff { file = path, language = "", before = before, after = after }


codeDiff : String -> String -> String -> String -> Widget msg
codeDiff path language before after =
    Diff { file = path, language = language, before = before, after = after }


page : Page msg -> Widget msg
page spec =
    Stack Column [ PageHeader { title = spec.title, subtitle = spec.subtitle, actions = spec.actions }, spec.body ]


dashboard : List (Widget msg) -> Widget msg
dashboard cards =
    Grid
        (List.map
            (\body ->
                { span = 4
                , body =
                    case body of
                        Card _ ->
                            body

                        Tile _ ->
                            body

                        ClickableTile _ ->
                            body

                        _ ->
                            Tile [ body ]
                }
            )
            cards
        )


card : String -> Widget msg -> List (Widget msg) -> Widget msg
card title body footer =
    Card { title = title, body = body, footer = footer }


metric : String -> Float -> Widget msg
metric name value =
    BigNumber { label = name, value = value, unit = "", tone = Normal }


tonedMetric : Tone -> String -> Float -> String -> Widget msg
tonedMetric tone name value unit =
    BigNumber { label = name, value = value, unit = unit, tone = tone }


none : Widget msg
none =
    Stack Column []


masterDetail : Widget msg -> Widget msg -> Widget msg
masterDetail master detail =
    Grid [ { span = 6, body = master }, { span = 10, body = detail } ]


emptyState : Empty -> String -> String -> List (Widget msg) -> Widget msg
emptyState kind title value actions =
    EmptyState { kind = kind, title = title, text = value, actions = actions }


feed : List Entry -> Widget msg
feed entries =
    ContainedList
        { label = ""
        , items = List.map (\entry -> Stack Column [ Label entry.title, Text Normal entry.text, Text Muted entry.meta ]) entries
        }


timeline : List Moment -> Widget msg
timeline moments =
    Timeline moments


timelineWith : List { label : String, note : String, step : Step, actions : List (Widget msg) } -> Widget msg
timelineWith moments =
    Journal moments


kanban : List (Lane msg) -> Widget msg
kanban lanes =
    Grid
        (List.map
            (\lane ->
                { span = 16 // max 1 (List.length lanes)
                , body = Stack Column (Stack Row [ Label lane.title, Tag { color = Gray, label = String.fromInt (List.length lane.cards) } ] :: lane.cards)
                }
            )
            lanes
        )


form : List (Widget msg) -> String -> msg -> Widget msg
form fields submit message =
    Form (fields ++ [ Button { label = submit, tone = Accent, onPress = message } ])


toolbar : List (Widget msg) -> Widget msg
toolbar items =
    Toolbar items


statusList : List Check -> Widget msg
statusList checks =
    StructuredList
        { columns = []
        , rows = List.map (\check -> [ Indicator { state = check.state, label = check.label }, Text Muted check.note ]) checks
        }


keyValue : List ( String, String ) -> Widget msg
keyValue pairs =
    StructuredList { columns = [], rows = List.map (\( name, value ) -> [ Label name, Text Normal value ]) pairs }


keyValueWith : List ( String, Widget msg ) -> Widget msg
keyValueWith pairs =
    StructuredList { columns = [], rows = List.map (\( name, value ) -> [ Label name, value ]) pairs }


notifications : List Notice -> Widget msg
notifications notices =
    Stack Column (List.map (\notice -> Notification { kind = notice.kind, title = notice.title, subtitle = notice.text }) notices)


dialog : Dialog msg -> Widget msg
dialog spec =
    Modal
        { title = spec.title
        , open = spec.open
        , body = spec.body
        , confirm = spec.confirm
        , onConfirm = spec.onConfirm
        , onClose = spec.onClose
        , stakes = Safe
        }


dangerDialog : Dialog msg -> Widget msg
dangerDialog spec =
    Modal
        { title = spec.title
        , open = spec.open
        , body = spec.body
        , confirm = spec.confirm
        , onConfirm = spec.onConfirm
        , onClose = spec.onClose
        , stakes = Destructive
        }


details : String -> Widget msg -> Widget msg
details title body =
    Accordion { panels = [ { label = title, aside = [], body = body } ], onSelect = Nothing }


searchable : String -> (String -> msg) -> List (Widget msg) -> Widget msg
searchable placeholder toMsg results =
    Stack Column [ Search { placeholder = placeholder, onSearch = toMsg }, ContainedList { label = "", items = results } ]


live : Bus.Source a -> (a -> Widget a) -> Live.Program (Maybe a) a (Widget a)
live source view =
    Live.program
        { init = ( Nothing, Cmd.none )
        , update = \data _ -> ( Just data, Cmd.none )
        , view = \model -> Maybe.withDefault (Skeleton 3) (Maybe.map view model)
        , subscriptions = \_ -> Bus.on source identity
        }



-- Views for code review and conversations (GitHub, GitLab and the like): Markdown, a diff with review threads, tab navigation, conversations and label chips.


{-| Which file of a diff a line belongs to: the old one (Before, GitHub's LEFT) or the new one (After, RIGHT).
-}
type Side
    = Before
    | After


{-| One entry of a conversation: something a person wrote, or an event on the item.
-}
type Post msg
    = Said { author : String, at : String, body : Widget msg, aside : List (Widget msg) }
    | Happened { icon : Icon, text : String, at : String }


markdown : String -> Widget msg
markdown source =
    Markdown source


reviewDiff : { path : String, patch : String, threads : List { side : Side, line : Int, body : Widget msg }, onLine : Side -> Int -> msg } -> Widget msg
reviewDiff spec =
    ReviewDiff
        { path = spec.path
        , patch = spec.patch
        , threads =
            List.map
                (\thread ->
                    { side =
                        case thread.side of
                            Before ->
                                "LEFT"

                            After ->
                                "RIGHT"
                    , line = thread.line
                    , body = thread.body
                    }
                )
                spec.threads
        , onLine =
            \place ->
                case String.split ":" place of
                    [ "LEFT", number ] ->
                        spec.onLine Before (Maybe.withDefault 0 (String.toInt number))

                    [ _, number ] ->
                        spec.onLine After (Maybe.withDefault 0 (String.toInt number))

                    _ ->
                        spec.onLine After 0
        }


tabNav : List String -> String -> (String -> msg) -> Widget msg
tabNav tabs selected onSelect =
    TabNav { tabs = tabs, selected = selected, onSelect = onSelect }


conversation : List (Post msg) -> Widget msg
conversation posts =
    Stack Column
        (List.map
            (\post ->
                case post of
                    Said said ->
                        Tile [ Stack Row ([ Avatar said.author, Label said.author, Text Muted said.at ] ++ said.aside), said.body ]

                    Happened event ->
                        Stack Row [ Glyph event.icon, Text Muted event.text, Text Muted event.at ]
            )
            posts
        )


labelTag : String -> String -> Widget msg
labelTag name hex =
    let
        digit char =
            let
                code =
                    Char.toCode (Char.toLower char)
            in
            if code >= 48 && code <= 57 then
                code - 48

            else if code >= 97 && code <= 102 then
                code - 87

            else
                0

        channel at =
            case String.toList (String.slice at (at + 2) hex) of
                [ high, low ] ->
                    toFloat (digit high * 16 + digit low) / 255

                _ ->
                    0

        red =
            channel 0

        green =
            channel 2

        blue =
            channel 4

        top =
            max red (max green blue)

        spread =
            top - min red (min green blue)

        sector =
            if spread == 0 then
                0

            else if top == red then
                (green - blue) / spread

            else if top == green then
                ((blue - red) / spread) + 2

            else
                ((red - green) / spread) + 4

        degrees =
            if sector < 0 then
                60 * (sector + 6)

            else
                60 * sector

        color =
            if top == 0 || spread / top < 0.2 then
                Gray

            else if degrees < 20 || degrees >= 345 then
                Red

            else if degrees < 65 then
                WarmGray

            else if degrees < 165 then
                Green

            else if degrees < 190 then
                Teal

            else if degrees < 210 then
                Cyan

            else if degrees < 255 then
                Blue

            else if degrees < 290 then
                Purple

            else
                Magenta
    in
    Tag { color = color, label = name }



-- Workbench: panes the person resizes, rows, actions the shell runs at once, and decisions only the person makes.


split : String -> Axis -> List (Pane msg) -> Widget msg
split key axis panes =
    Split { key = key, axis = axis, panes = panes, onResize = Nothing }


splitOn : String -> Axis -> List (Pane msg) -> (List ( String, Int ) -> msg) -> Widget msg
splitOn key axis panes toMsg =
    Split
        { key = key
        , axis = axis
        , panes = panes
        , onResize =
            Just
                (\value ->
                    toMsg
                        (List.filterMap
                            (\kept ->
                                case String.split "=" kept of
                                    [ pane, size ] ->
                                        Maybe.map (\pixels -> ( pane, pixels )) (String.toInt size)

                                    _ ->
                                        Nothing
                            )
                            (String.split "," value)
                        )
                )
        }


row : { icon : Maybe Icon, title : String, detail : String, meta : String, pick : Pick, run : Maybe (Action msg) } -> Widget msg
row spec =
    ListRow { face = Nothing, icon = spec.icon, title = spec.title, detail = spec.detail, meta = spec.meta, pick = spec.pick, run = spec.run }


participant : { name : String, color : Color, state : Icon, detail : String, meta : String, pick : Pick, run : Maybe (Action msg) } -> Widget msg
participant spec =
    ListRow { face = Just { name = spec.name, color = spec.color }, icon = Just spec.state, title = spec.name, detail = spec.detail, meta = spec.meta, pick = spec.pick, run = spec.run }


callout : Support -> String -> List (Widget msg) -> Widget msg
callout kind name body =
    Callout { kind = kind, label = name, body = body, maker = Made }


agentCallout : String -> Support -> String -> List (Widget msg) -> Widget msg
agentCallout agent kind name body =
    Callout { kind = kind, label = name, body = body, maker = AgentMade agent }


choice : String -> String -> List ( String, Widget msg ) -> Widget msg
choice host fallback choices =
    Choice { host = host, fallback = fallback, choices = List.map (\( key, body ) -> { key = key, body = body }) choices }


ruling : Ruling -> Widget msg
ruling decision =
    Ruling decision


composer : String -> Widget msg
composer placeholder =
    Composer placeholder


prompt : String -> Widget msg
prompt placeholder =
    Prompt placeholder


projects : Widget msg
projects =
    Projects


setup : Widget msg
setup =
    Setup


iconButton : Icon -> String -> Action msg -> Widget msg
iconButton glyph name run =
    IconButton { icon = glyph, label = name, run = run }


act : Action msg -> String -> Widget msg
act run name =
    Act { label = name, run = run }


said : String -> Float -> Widget msg
said text at =
    Spoken { text = text, at = at }


note : String -> Float -> Widget msg
note text at =
    Note { text = text, at = at }


turn : String -> List (Widget msg) -> Widget msg
turn label body =
    Turn { label = label, body = body }


chat : { icon : Maybe Icon, title : String, detail : String, at : Float, pick : Pick, run : Maybe (Action msg) } -> Widget msg
chat spec =
    Chat spec


rail : String -> Widget msg -> Widget msg
rail label body =
    Rail { label = label, body = body }


{-| A thing of TeaIDE, by its kind's word (file, diff, thread, goal, agent, person, widget, view, layout, command, integration, setting, evidence) and its id: `teaide:<kind>/<id>`.
-}
type Ref
    = Ref String


refTo : String -> String -> Ref
refTo kind id =
    Ref ("teaide:" ++ kind ++ "/" ++ String.replace "?" "%3F" (String.replace "#" "%23" (String.replace " " "%20" (String.replace "%" "%25" id))))


presenting : Ref -> Widget msg -> Widget msg
presenting (Ref uri) body =
    Presenting { ref = uri, body = body }


paneBar : List (Widget msg) -> Widget msg
paneBar actions =
    PaneBar actions


faces : List Face -> Widget msg
faces shown =
    Faces shown


{-| The warm colour of the person with this key (their id) among everyone in the room. Each key prefers a hue of its own; the first key, in key order, that prefers a hue keeps it, and the others who prefer it take the next hue nobody holds. So a room of at most five never shares a colour, and who came first, or where anyone stands in a list, changes nothing.
-}
warmth : List String -> String -> Warm
warmth room key =
    let
        hues =
            [ Orange, Rose, Coral, Gold, Clay ]

        count =
            List.length hues

        preferred person =
            modBy count (String.foldl (\char sum -> modBy 1000003 (sum * 31 + Char.toCode char)) 7 person)

        everyone =
            List.sort (List.foldr (\person kept -> if List.member person kept then kept else person :: kept) [] (key :: room))

        first person =
            List.head (List.filter (\other -> preferred other == preferred person) everyone) == Just person

        free taken start =
            Maybe.withDefault start (List.head (List.filter (\at -> not (List.member at taken)) (List.map (\step -> modBy count (start + step)) (List.range 0 (count - 1)))))

        placed =
            List.foldl
                (\person taken ->
                    if List.any (\( known, _ ) -> known == person) taken then
                        taken

                    else
                        taken ++ [ ( person, free (List.map Tuple.second taken) (preferred person) ) ]
                )
                (List.map (\person -> ( person, preferred person )) (List.filter first everyone))
                everyone
    in
    Maybe.withDefault Orange
        (List.head (List.drop (Maybe.withDefault (preferred key) (List.head (List.filterMap (\( person, at ) -> if person == key then Just at else Nothing) placed))) hues))


spotlight : { face : Face, label : String, words : String, body : List (Widget msg) } -> Widget msg
spotlight spec =
    Spotlight spec


byline : Face -> String -> Widget msg
byline face words =
    Byline { face = face, text = words }


evidence : { title : String, standing : { color : Color, label : String }, rows : List { label : String, value : List (Widget msg) }, actions : List (Widget msg) } -> Widget msg
evidence spec =
    EvidenceCard spec


wheel : { title : String, about : String, holder : Maybe Face, steers : String, actions : List (Widget msg), queue : List { face : Face, who : String, at : Float, text : String, actions : List (Widget msg) } } -> Widget msg
wheel spec =
    SharedWheel spec
