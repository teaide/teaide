module Gallery exposing (main)

import Bus exposing (State(..))
import Live
import Widget exposing (Chart(..), Color(..), Empty(..), Icon(..), Loading(..), Step(..), Support(..), Switch(..), Tone(..), Widget)


type alias Model =
    { switch : Switch
    , check : Switch
    , picked : String
    , radio : String
    , dropdown : String
    , combo : String
    , multi : List String
    , number : Float
    , slider : Float
    , date : String
    , query : String
    , page : Int
    , branch : String
    , heard : String
    , dialog : Switch
    , tokens : Int
    , tab : String
    , draft : String
    }


type Msg
    = Switched Switch
    | Checked Switch
    | Picked String
    | Radioed String
    | Dropped String
    | Combined String
    | Multiplied (List String)
    | Numbered Float
    | Slid Float
    | Dated String
    | Searched String
    | Paged Int
    | Selected String
    | Heard String
    | Opened Switch
    | Budget Bus.Budget
    | Tabbed String
    | Drafted String


main =
    Live.program
        { init =
            ( { switch = Off
              , check = Off
              , picked = "Elm"
              , radio = "Kanban"
              , dropdown = "g100"
              , combo = ""
              , multi = []
              , number = 3
              , slider = 40
              , date = ""
              , query = ""
              , page = 1
              , branch = ""
              , heard = ""
              , dialog = Off
              , tokens = 0
              , tab = "Text"
              , draft = ""
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = \_ -> Bus.on Bus.budget Budget
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Switched value ->
            ( { model | switch = value }, Cmd.none )

        Checked value ->
            ( { model | check = value }, Cmd.none )

        Picked value ->
            ( { model | picked = value }, Cmd.none )

        Radioed value ->
            ( { model | radio = value }, Cmd.none )

        Dropped value ->
            ( { model | dropdown = value }, Cmd.none )

        Combined value ->
            ( { model | combo = value }, Cmd.none )

        Multiplied values ->
            ( { model | multi = values }, Cmd.none )

        Numbered value ->
            ( { model | number = value }, Cmd.none )

        Slid value ->
            ( { model | slider = value }, Cmd.none )

        Dated value ->
            ( { model | date = value }, Cmd.none )

        Searched value ->
            ( { model | query = value }, Cmd.none )

        Paged value ->
            ( { model | page = value }, Cmd.none )

        Selected value ->
            ( { model | branch = value }, Cmd.none )

        Heard value ->
            ( { model | heard = value }, Cmd.none )

        Opened value ->
            ( { model | dialog = value }, Cmd.none )

        Budget budget ->
            ( { model | tokens = budget.tokens }, Cmd.none )

        Tabbed value ->
            ( { model | tab = value }, Cmd.none )

        Drafted value ->
            ( { model | draft = value }, Cmd.none )


switchWord : Switch -> String
switchWord value =
    case value of
        On ->
            "On"

        Off ->
            "Off"


view : Model -> Widget Msg
view model =
    Widget.screen "Gallery"
        (Widget.page
            { title = "Widget gallery"
            , subtitle = "Every constructor of the catalog, all from Carbon"
            , actions = [ Widget.tonedButton Normal "Dialog" (Opened On), Widget.menuButton "More" [ ( "Refresh", Heard "refresh" ) ] ]
            , body =
                Widget.column
                    [ Widget.muted ("tab: " ++ model.tab)
                    , Widget.tabsOn
                        [ { label = "Text", aside = [], body = texts model }
                        , { label = "Input", aside = [ Widget.icon EditIcon ], body = inputs model }
                        , { label = "Data", aside = [], body = data model }
                        , { label = "Charts", aside = [], body = charts }
                        , { label = "Board", aside = [], body = board }
                        , { label = "Patterns", aside = [], body = patterns model }
                        ]
                        Tabbed
                    ]
            }
        )


texts : Model -> Widget Msg
texts model =
    Widget.column
        [ Widget.heading "Heading"
        , Widget.label "Label"
        , Widget.line [ Widget.text "normal", Widget.muted "muted", Widget.toned Accent "accent", Widget.toned Good "good", Widget.toned Attention "attention", Widget.toned Danger "danger" ]
        , Widget.line [ Widget.tag Red "red", Widget.tag Magenta "magenta", Widget.tag Purple "purple", Widget.tag Blue "blue", Widget.tag Cyan "cyan", Widget.tag Teal "teal", Widget.tag Green "green", Widget.tag Gray "gray", Widget.tag CoolGray "cool-gray", Widget.tag WarmGray "warm-gray" ]
        , Widget.notification Info "Info" "a message"
        , Widget.notification Success "Success" "it is done"
        , Widget.notification Warning "Warning" "check this"
        , Widget.notification Error "Error" "it failed"
        , Widget.code "let x = 1\nlet y = 2"
        , Widget.line [ Widget.link "Link" (Heard "link"), Widget.tooltip "term" "what the term means", Widget.avatar "Ada Lovelace" ]
        , Widget.line [ Widget.stat "tokens" (String.fromInt model.tokens), Widget.tonedStat Good "passed" "12", Widget.tonedStat Danger "errors" "2", Widget.status Running "step 4", Widget.status Done "3 tasks" ]
        , Widget.line [ Widget.externalLink "Carbon" "https://carbondesignsystem.com", Widget.icon FolderIcon, Widget.icon DocumentIcon, Widget.icon CodeIcon, Widget.icon ChartIcon, Widget.icon UserIcon, Widget.icon SettingsIcon, Widget.icon WarningIcon, Widget.icon CheckIcon, Widget.icon InfoIcon, Widget.icon LaunchIcon, Widget.icon AddIcon, Widget.icon EditIcon, Widget.icon DeleteIcon, Widget.icon SearchIcon, Widget.icon TimeIcon, Widget.icon SuccessIcon, Widget.icon FailureIcon, Widget.icon RunningIcon, Widget.icon SkippedIcon, Widget.icon NotRunIcon ]
        , Widget.gauge 3 10
        , Widget.progress "Progress" 7 10
        , Widget.steps [ ( "Plan", Complete ), ( "Code", Current ), ( "Tests", Incomplete ), ( "Error", Invalid ) ]
        , Widget.line [ Widget.loading Active "Loading", Widget.loading Finished "Done", Widget.loading Errored "Failed", Widget.loading Inactive "Waiting" ]
        , Widget.skeleton 3
        , Widget.accordion [ ( "Section 1", Widget.text "inside 1" ), ( "Section 2", Widget.text "inside 2" ) ]
        , Widget.accordionWith [ { label = "With a tag", aside = [ Widget.tag Green "new" ], body = Widget.text "inside" } ]
        , Widget.accordionOn [ { label = "Reports back", aside = [], body = Widget.text "inside" } ] Heard
        , Widget.switcher [ ( "First", Widget.text "panel one" ), ( "Second", Widget.text "panel two" ) ]
        , Widget.switcherOn [ ( "List", Widget.text "as a list" ), ( "Grid", Widget.text "as a grid" ) ] Heard
        , Widget.tabsWith [ { label = "Nested", aside = [ Widget.tag Blue "3" ], body = Widget.text "nested tabs" } ]
        , Widget.tabs [ ( "Plain", Widget.text "plain tabs" ) ]
        , Widget.breadcrumb [ ( "Project", Heard "project" ), ( "Widgets", Heard "widgets" ) ]
        , Widget.tile [ Widget.text "a tile" ]
        , Widget.clickableTile (Heard "tile") [ Widget.text "a clickable tile" ]
        , Widget.sticky Warning "a yellow sticky"
        , Widget.line [ Widget.sticky Success "green", Widget.sticky Error "red", Widget.sticky Info "blue" ]
        , Widget.text ("heard: " ++ model.heard)
        ]


inputs : Model -> Widget Msg
inputs model =
    Widget.column
        [ Widget.text ("switch: " ++ switchWord model.switch ++ " · checkbox: " ++ switchWord model.check ++ " · choice: " ++ model.picked)
        , Widget.toggle "Switch" model.switch Switched
        , Widget.controlledToggle "Confirmed by the widget" model.switch Switched
        , Widget.checkbox "Checkbox" model.check Checked
        , Widget.select "Language" [ "Elm", "OCaml", "Rust" ] model.picked Picked
        , Widget.radio "View" [ "Kanban", "Table" ] model.radio Radioed
        , Widget.dropdown "Theme" [ "g100", "g90", "white" ] model.dropdown Dropped
        , Widget.comboBox "Agent" [ "Planner", "Coder", "Tester" ] model.combo Combined
        , Widget.multiSelect "Labels" [ "ui", "core", "docs" ] model.multi Multiplied
        , Widget.number "How many" { value = model.number, min = 0, max = 10, step = 1 } Numbered
        , Widget.slider "Share" { value = model.slider, min = 0, max = 100, step = 5 } Slid
        , Widget.date "Due" model.date Dated
        , Widget.field "Field (Enter)" Heard
        , Widget.textArea "Note (⌘Enter)" Heard
        , Widget.search "Search" Searched
        , Widget.line [ Widget.button "Button" (Heard "button"), Widget.tonedButton Danger "Delete" (Heard "delete"), Widget.menu [ ( "Rename", Heard "rename" ), ( "Delete", Heard "delete" ) ] ]
        , Widget.form [ Widget.field "Name" Heard, Widget.checkbox "I agree" model.check Checked ] "Submit" (Heard "form")
        , Widget.text ("radio: " ++ model.radio ++ " · theme: " ++ model.dropdown ++ " · agent: " ++ model.combo ++ " · labels: " ++ String.join "," model.multi ++ " · number: " ++ String.fromFloat model.number ++ " · share: " ++ String.fromFloat model.slider ++ " · due: " ++ model.date ++ " · search: " ++ model.query)
        ]


data : Model -> Widget Msg
data model =
    Widget.column
        [ Widget.table [ "Task", "State" ] [ [ Widget.text "Csv.encode", Widget.status Done "" ], [ Widget.text "Tests", Widget.status Failed "2 failed" ] ]
        , Widget.structuredList [ "Key", "Value" ] [ [ Widget.text "a", Widget.text "1" ], [ Widget.text "b", Widget.text "2" ] ]
        , Widget.list "List" [ Widget.text "first", Widget.text "second" ]
        , Widget.bullets [ Widget.text "an item", Widget.text "another item" ]
        , Widget.numbered [ Widget.text "one", Widget.text "two" ]
        , Widget.tree "Files"
            [ Widget.folder "src" "src" [ Widget.file "src/main.ml" "main.ml", Widget.file "src/csv.ml" "csv.ml" ]
            , Widget.file "README.md" "README.md"
            , Widget.branch "other" "no icon" []
            ]
            Selected
        , Widget.text ("branch: " ++ model.branch)
        , Widget.fileTree
            { label = "Workspace"
            , branches =
                [ Widget.changed Widget.Inside (Widget.iconBranch Widget.FolderIcon Widget.Expanded "lib" "lib" [ Widget.changed Widget.Modified (Widget.file "lib/csv.ml" "csv.ml"), Widget.changed Widget.Untracked (Widget.file "lib/new.ml" "new.ml") ])
                , Widget.file "dune" "dune"
                ]
            , selected = Just "lib/csv.ml"
            , naming = Nothing
            , onSelect = Selected
            , onFold = \_ path -> Selected path
            , onName = Selected
            , onCancel = Selected ""
            , onDrag = Selected
            , onDrop = Selected
            }
        , Widget.excerpt "let " "encode" " rows ="
        , Widget.replacedExcerpt "let " "encode" "to_csv" " rows ="
        , Widget.findInFiles "Find in files" Searched
        , Widget.replaceInFiles "Replace" Searched
        , Widget.textInput "Files to include" "src/**" Searched
        , Widget.copy "Copy path" "lib/csv.ml"
        , Widget.markdown "## Notes\n\nA **bold** word, `code` and a list:\n\n- [x] done\n- [ ] open\n\n```suggestion\nlet a = 2\n```\n\n| Tool | Access |\n| --- | --- |\n| read | pure |"
        , Widget.reviewDiff
            { path = "src/report.ml"
            , patch = "@@ -1,2 +1,2 @@\n let a = 0\n-let b = 1\n+let b = 2"
            , threads = [ { side = Widget.After, line = 2, body = Widget.conversation [ Widget.Said { author = "Lena", at = "09:35", body = Widget.markdown "Why 2?", aside = [ Widget.labelTag "bug" "d73a4a" ] }, Widget.Happened { icon = CheckIcon, text = "resolved", at = "09:40" } ] } ]
            , onLine = \_ line -> Searched (String.fromInt line)
            }
        , Widget.tabNav [ "Code", "Issues" ] "Issues" Searched
        , Widget.pagination { page = model.page, size = 10, total = 95 } Paged
        , Widget.text ("page: " ++ String.fromInt model.page)
        , Widget.editor "src/csv.ml" "ocaml" "let encode rows =\n  String.concat \"\\n\" rows\n"
        , Widget.diff "src/report.ml" "let a = 1\n" "let a = 2\n"
        , Widget.codeDiff "src/csv.ml" "ocaml" "let quote c = c\n" "let quote c =\n  String.escaped c\n"
        , Widget.editableEditor "notes.ml" "ocaml" "(* edit me *)\n" Drafted Heard
        , Widget.text ("draft: " ++ String.fromInt (String.length model.draft))
        , Widget.embed "Counter"
        , Widget.embed "Gallery"
        ]


charts : Widget Msg
charts =
    let
        series =
            [ { group = "agents", key = "Mon", value = 3 }
            , { group = "agents", key = "Tue", value = 5 }
            , { group = "agents", key = "Wed", value = 4 }
            , { group = "diffs", key = "Mon", value = 1 }
            , { group = "diffs", key = "Tue", value = 2 }
            , { group = "diffs", key = "Wed", value = 6 }
            ]

        parts =
            [ { group = "done", key = "", value = 12 }, { group = "running", key = "", value = 5 }, { group = "failed", key = "", value = 2 } ]
    in
    Widget.dashboard
        [ Widget.chart BarChart "Bar" parts
        , Widget.chart GroupedBarChart "Grouped" series
        , Widget.chart StackedBarChart "Stacked" series
        , Widget.chart LineChart "Line" series
        , Widget.chart AreaChart "Area" series
        , Widget.chart StackedAreaChart "Stacked area" series
        , Widget.chart ScatterChart "Scatter" series
        , Widget.chart LollipopChart "Lollipop" (List.take 3 series)
        , Widget.chart DonutChart "Donut" parts
        , Widget.chart PieChart "Pie" parts
        , Widget.chart GaugeChart "Gauge" [ { group = "value", key = "", value = 72 }, { group = "delta", key = "", value = -4 } ]
        , Widget.chart MeterChart "Meter" [ { group = "used", key = "", value = 64 } ]
        , Widget.chart RadarChart "Radar" series
        , Widget.chart HeatmapChart "Heatmap" series
        ]


board : Widget Msg
board =
    Widget.canvas
        [ { id = "idea", x = 40, y = 40, width = 200, height = 120, body = Widget.sticky Warning "Idea: CSV export" }
        , { id = "plan", x = 340, y = 40, width = 200, height = 120, body = Widget.sticky Info "Plan: three tasks" }
        , { id = "done", x = 340, y = 240, width = 200, height = 120, body = Widget.sticky Success "Done" }
        ]
        [ { from = "idea", to = "plan", label = "leads to" }, { from = "plan", to = "done", label = "" } ]


patterns : Model -> Widget Msg
patterns model =
    Widget.column
        [ Widget.toolbar [ Widget.search "Filter" Searched, Widget.button "Add" (Heard "add") ]
        , Widget.dashboard
            [ Widget.card "Tokens" (Widget.metric "today" (toFloat model.tokens)) [ Widget.link "Details" (Heard "tokens") ]
            , Widget.card "Agents" (Widget.statusList [ { label = "Planner", state = Done, note = "3 tasks" }, { label = "Coder", state = Running, note = "step 4" }, { label = "Tester", state = NeedsYou, note = "a question" } ]) []
            , Widget.card "Properties" (Widget.keyValue [ ( "Branch", "main" ), ( "Commit", "4bb1189" ) ]) []
            , Widget.card "Empty" (Widget.emptyState NoData "No data yet" "The agents have not done anything yet." [ Widget.tonedButton Normal "Start" (Heard "start") ]) []
            ]
        , Widget.masterDetail (Widget.list "Goals" [ Widget.text "CSV export", Widget.text "Sessions" ]) (Widget.keyValue [ ( "Goal", "CSV export" ), ( "Agents", "4" ) ])
        , Widget.kanban
            [ { title = "Waiting", cards = [ Widget.tile [ Widget.text "Export tests" ] ] }
            , { title = "Running", cards = [ Widget.tile [ Widget.text "Csv.encode" ], Widget.tile [ Widget.text "Route" ] ] }
            , { title = "Done", cards = [] }
            ]
        , Widget.feed [ { title = "A diff was accepted", text = "src/csv.ml", meta = "2 min ago" }, { title = "Goal created", text = "CSV export", meta = "5 min ago" } ]
        , Widget.timeline [ { label = "Plan", note = "09:00", step = Complete }, { label = "Code", note = "09:20", step = Current }, { label = "Review", note = "", step = Incomplete } ]
        , Widget.notifications [ { kind = Info, title = "New goal", text = "CSV export" }, { kind = Warning, title = "Budget", text = "80% spent" } ]
        , Widget.details "Details" (Widget.text "the expanded text")
        , Widget.searchable "Find a file" Searched [ Widget.text "src/csv.ml", Widget.text "src/report.ml" ]
        , Widget.grid [ ( 4, Widget.text "a quarter" ), ( 12, Widget.text "three quarters" ) ]
        , Widget.columns [ Widget.text "column 1", Widget.text "column 2" ]
        , Widget.panel "Panel" [ Widget.text "inside the panel" ]
        , Widget.dialog { title = "Dialog", open = model.dialog, body = Widget.text "Are you sure?", confirm = "Yes", onConfirm = Opened Off, onClose = Opened Off }
        , Widget.dangerDialog { title = "Delete", open = Off, body = Widget.text "It goes to the trash.", confirm = "Delete", onConfirm = Opened Off, onClose = Opened Off }
        ]
