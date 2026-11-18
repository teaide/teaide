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
              , radio = "Канбан"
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
              , tab = "Текст"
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
            "вкл"

        Off ->
            "выкл"


view : Model -> Widget Msg
view model =
    Widget.screen "Галерея"
        (Widget.page
            { title = "Галерея виджетов"
            , subtitle = "Каждый конструктор каталога, все из Carbon"
            , actions = [ Widget.tonedButton Normal "Диалог" (Opened On), Widget.menuButton "Ещё" [ ( "Обновить", Heard "обновить" ) ] ]
            , body =
                Widget.column
                    [ Widget.muted ("вкладка: " ++ model.tab)
                    , Widget.tabsOn
                        [ { label = "Текст", aside = [], body = texts model }
                        , { label = "Ввод", aside = [ Widget.icon EditIcon ], body = inputs model }
                        , { label = "Данные", aside = [], body = data model }
                        , { label = "Графики", aside = [], body = charts }
                        , { label = "Доска", aside = [], body = board }
                        , { label = "Шаблоны", aside = [], body = patterns model }
                        ]
                        Tabbed
                    ]
            }
        )


texts : Model -> Widget Msg
texts model =
    Widget.column
        [ Widget.heading "Заголовок"
        , Widget.label "Подпись"
        , Widget.line [ Widget.text "обычный", Widget.muted "приглушённый", Widget.toned Accent "акцент", Widget.toned Good "хорошо", Widget.toned Attention "внимание", Widget.toned Danger "опасно" ]
        , Widget.line [ Widget.tag Red "red", Widget.tag Magenta "magenta", Widget.tag Purple "purple", Widget.tag Blue "blue", Widget.tag Cyan "cyan", Widget.tag Teal "teal", Widget.tag Green "green", Widget.tag Gray "gray", Widget.tag CoolGray "cool-gray", Widget.tag WarmGray "warm-gray" ]
        , Widget.notification Info "Инфо" "сообщение"
        , Widget.notification Success "Успех" "готово"
        , Widget.notification Warning "Внимание" "проверь"
        , Widget.notification Error "Ошибка" "упало"
        , Widget.code "let x = 1\nlet y = 2"
        , Widget.line [ Widget.link "Ссылка" (Heard "ссылка"), Widget.tooltip "термин" "объяснение термина", Widget.avatar "Глеб Иванов" ]
        , Widget.line [ Widget.stat "токены" (String.fromInt model.tokens), Widget.tonedStat Good "успех" "12", Widget.tonedStat Danger "ошибки" "2", Widget.status Running "идёт", Widget.status Done "готово" ]
        , Widget.line [ Widget.externalLink "Carbon" "https://carbondesignsystem.com", Widget.icon FolderIcon, Widget.icon DocumentIcon, Widget.icon CodeIcon, Widget.icon ChartIcon, Widget.icon UserIcon, Widget.icon SettingsIcon, Widget.icon WarningIcon, Widget.icon CheckIcon, Widget.icon InfoIcon, Widget.icon LaunchIcon, Widget.icon AddIcon, Widget.icon EditIcon, Widget.icon DeleteIcon, Widget.icon SearchIcon, Widget.icon TimeIcon ]
        , Widget.gauge 3 10
        , Widget.progress "Прогресс" 7 10
        , Widget.steps [ ( "План", Complete ), ( "Код", Current ), ( "Тесты", Incomplete ), ( "Ошибка", Invalid ) ]
        , Widget.line [ Widget.loading Active "грузится", Widget.loading Finished "готово", Widget.loading Errored "ошибка", Widget.loading Inactive "ждёт" ]
        , Widget.skeleton 3
        , Widget.accordion [ ( "Раздел 1", Widget.text "внутри 1" ), ( "Раздел 2", Widget.text "внутри 2" ) ]
        , Widget.accordionWith [ { label = "С меткой", aside = [ Widget.tag Green "новое" ], body = Widget.text "внутри" } ]
        , Widget.accordionOn [ { label = "Сообщает", aside = [], body = Widget.text "внутри" } ] Heard
        , Widget.switcher [ ( "Первый", Widget.text "панель один" ), ( "Второй", Widget.text "панель два" ) ]
        , Widget.switcherOn [ ( "Список", Widget.text "списком" ), ( "Сетка", Widget.text "сеткой" ) ] Heard
        , Widget.tabsWith [ { label = "Вложенная", aside = [ Widget.tag Blue "3" ], body = Widget.text "вложенные вкладки" } ]
        , Widget.tabs [ ( "Простая", Widget.text "простые вкладки" ) ]
        , Widget.breadcrumb [ ( "Проект", Heard "проект" ), ( "Виджеты", Heard "виджеты" ) ]
        , Widget.tile [ Widget.text "плитка" ]
        , Widget.clickableTile (Heard "плитка") [ Widget.text "кликабельная плитка" ]
        , Widget.sticky Warning "жёлтый стикер"
        , Widget.line [ Widget.sticky Success "зелёный", Widget.sticky Error "красный", Widget.sticky Info "синий" ]
        , Widget.text ("услышал: " ++ model.heard)
        ]


inputs : Model -> Widget Msg
inputs model =
    Widget.column
        [ Widget.text ("переключатель: " ++ switchWord model.switch ++ " · флажок: " ++ switchWord model.check ++ " · выбор: " ++ model.picked)
        , Widget.toggle "Переключатель" model.switch Switched
        , Widget.controlledToggle "С подтверждением" model.switch Switched
        , Widget.checkbox "Флажок" model.check Checked
        , Widget.select "Язык" [ "Elm", "OCaml", "Rust" ] model.picked Picked
        , Widget.radio "Вид" [ "Канбан", "Таблица" ] model.radio Radioed
        , Widget.dropdown "Тема" [ "g100", "g90", "white" ] model.dropdown Dropped
        , Widget.comboBox "Агент" [ "Планировщик", "Кодер", "Тестер" ] model.combo Combined
        , Widget.multiSelect "Метки" [ "ui", "core", "docs" ] model.multi Multiplied
        , Widget.number "Сколько" { value = model.number, min = 0, max = 10, step = 1 } Numbered
        , Widget.slider "Доля" { value = model.slider, min = 0, max = 100, step = 5 } Slid
        , Widget.date "Срок" model.date Dated
        , Widget.field "Поле (Enter)" Heard
        , Widget.textArea "Заметка (⌘Enter)" Heard
        , Widget.search "Поиск" Searched
        , Widget.line [ Widget.button "Кнопка" (Heard "кнопка"), Widget.tonedButton Danger "Удалить" (Heard "удалить"), Widget.menu [ ( "Переименовать", Heard "переименовать" ), ( "Удалить", Heard "удалить" ) ] ]
        , Widget.form [ Widget.field "Имя" Heard, Widget.checkbox "Согласен" model.check Checked ] "Отправить" (Heard "форма")
        , Widget.text ("радио: " ++ model.radio ++ " · тема: " ++ model.dropdown ++ " · агент: " ++ model.combo ++ " · метки: " ++ String.join "," model.multi ++ " · число: " ++ String.fromFloat model.number ++ " · доля: " ++ String.fromFloat model.slider ++ " · срок: " ++ model.date ++ " · поиск: " ++ model.query)
        ]


data : Model -> Widget Msg
data model =
    Widget.column
        [ Widget.table [ "задача", "состояние" ] [ [ Widget.text "Csv.encode", Widget.status Done "" ], [ Widget.text "Тесты", Widget.status Failed "2 упали" ] ]
        , Widget.structuredList [ "ключ", "значение" ] [ [ Widget.text "a", Widget.text "1" ], [ Widget.text "b", Widget.text "2" ] ]
        , Widget.list "Список" [ Widget.text "первый", Widget.text "второй" ]
        , Widget.bullets [ Widget.text "пункт", Widget.text "ещё пункт" ]
        , Widget.numbered [ Widget.text "раз", Widget.text "два" ]
        , Widget.tree "Файлы"
            [ Widget.folder "src" "src" [ Widget.file "src/main.ml" "main.ml", Widget.file "src/csv.ml" "csv.ml" ]
            , Widget.file "README.md" "README.md"
            , Widget.branch "other" "без значка" []
            ]
            Selected
        , Widget.text ("ветка: " ++ model.branch)
        , Widget.pagination { page = model.page, size = 10, total = 95 } Paged
        , Widget.text ("страница: " ++ String.fromInt model.page)
        , Widget.editor "src/csv.ml" "ocaml" "let encode rows =\n  String.concat \"\\n\" rows\n"
        , Widget.diff "src/report.ml" "let a = 1\n" "let a = 2\n"
        , Widget.codeDiff "src/csv.ml" "ocaml" "let quote c = c\n" "let quote c =\n  String.escaped c\n"
        , Widget.editableEditor "notes.ml" "ocaml" "(* правь меня *)\n" Drafted Heard
        , Widget.text ("черновик: " ++ String.fromInt (String.length model.draft))
        , Widget.embed "Counter"
        , Widget.embed "Gallery"
        ]


charts : Widget Msg
charts =
    let
        series =
            [ { group = "агенты", key = "пн", value = 3 }
            , { group = "агенты", key = "вт", value = 5 }
            , { group = "агенты", key = "ср", value = 4 }
            , { group = "диффы", key = "пн", value = 1 }
            , { group = "диффы", key = "вт", value = 2 }
            , { group = "диффы", key = "ср", value = 6 }
            ]

        parts =
            [ { group = "готово", key = "", value = 12 }, { group = "идёт", key = "", value = 5 }, { group = "упало", key = "", value = 2 } ]
    in
    Widget.dashboard
        [ Widget.chart BarChart "Бар" parts
        , Widget.chart GroupedBarChart "Группы" series
        , Widget.chart StackedBarChart "Стопка" series
        , Widget.chart LineChart "Линия" series
        , Widget.chart AreaChart "Площадь" series
        , Widget.chart StackedAreaChart "Площади стопкой" series
        , Widget.chart ScatterChart "Точки" series
        , Widget.chart LollipopChart "Леденцы" (List.take 3 series)
        , Widget.chart DonutChart "Бублик" parts
        , Widget.chart PieChart "Пирог" parts
        , Widget.chart GaugeChart "Шкала" [ { group = "value", key = "", value = 72 }, { group = "delta", key = "", value = -4 } ]
        , Widget.chart MeterChart "Метр" [ { group = "занято", key = "", value = 64 } ]
        , Widget.chart RadarChart "Радар" series
        , Widget.chart HeatmapChart "Тепло" series
        ]


board : Widget Msg
board =
    Widget.canvas
        [ { id = "idea", x = 40, y = 40, width = 200, height = 120, body = Widget.sticky Warning "Идея: экспорт в CSV" }
        , { id = "plan", x = 340, y = 40, width = 200, height = 120, body = Widget.sticky Info "План: три задачи" }
        , { id = "done", x = 340, y = 240, width = 200, height = 120, body = Widget.sticky Success "Готово" }
        ]
        [ { from = "idea", to = "plan", label = "ведёт к" }, { from = "plan", to = "done", label = "" } ]


patterns : Model -> Widget Msg
patterns model =
    Widget.column
        [ Widget.toolbar [ Widget.search "Фильтр" Searched, Widget.button "Добавить" (Heard "добавить") ]
        , Widget.dashboard
            [ Widget.card "Токены" (Widget.metric "за сегодня" (toFloat model.tokens)) [ Widget.link "Подробнее" (Heard "токены") ]
            , Widget.card "Агенты" (Widget.statusList [ { label = "Планировщик", state = Done, note = "3 задачи" }, { label = "Кодер", state = Running, note = "шаг 4" }, { label = "Тестер", state = NeedsYou, note = "вопрос" } ]) []
            , Widget.card "Свойства" (Widget.keyValue [ ( "ветка", "main" ), ( "коммит", "4bb1189" ) ]) []
            , Widget.card "Пусто" (Widget.emptyState NoData "Нет данных" "Агенты ещё ничего не сделали" [ Widget.button "Запустить" (Heard "запуск") ]) []
            ]
        , Widget.masterDetail (Widget.list "Цели" [ Widget.text "Экспорт CSV", Widget.text "Сессии" ]) (Widget.keyValue [ ( "цель", "Экспорт CSV" ), ( "агентов", "4" ) ])
        , Widget.kanban
            [ { title = "Ждёт", cards = [ Widget.tile [ Widget.text "Тесты экспорта" ] ] }
            , { title = "Идёт", cards = [ Widget.tile [ Widget.text "Csv.encode" ], Widget.tile [ Widget.text "Маршрут" ] ] }
            , { title = "Готово", cards = [] }
            ]
        , Widget.feed [ { title = "Агент принял дифф", text = "src/csv.ml", meta = "2 мин назад" }, { title = "Цель создана", text = "Экспорт CSV", meta = "5 мин назад" } ]
        , Widget.timeline [ { label = "План", note = "09:00", step = Complete }, { label = "Код", note = "09:20", step = Current }, { label = "Ревью", note = "", step = Incomplete } ]
        , Widget.notifications [ { kind = Info, title = "Новая цель", text = "Экспорт CSV" }, { kind = Warning, title = "Бюджет", text = "80%" } ]
        , Widget.details "Подробности" (Widget.text "раскрытый текст")
        , Widget.searchable "Найти файл" Searched [ Widget.text "src/csv.ml", Widget.text "src/report.ml" ]
        , Widget.grid [ ( 4, Widget.text "четверть" ), ( 12, Widget.text "три четверти" ) ]
        , Widget.columns [ Widget.text "колонка 1", Widget.text "колонка 2" ]
        , Widget.panel "Панель" [ Widget.text "внутри панели" ]
        , Widget.dialog { title = "Диалог", open = model.dialog, body = Widget.text "Точно?", confirm = "Да", onConfirm = Opened Off, onClose = Opened Off }
        ]
