module Faces exposing (Context, face, offered)

{-| The live faces of a start screen's tiles (the live tiles preset): what each pinned thing shows at each size, from what the shell already knows. A widget that declares a live tile (`Widget.liveTile`) shows its own faces (the largest one not larger than the tile), any other widget an automatic summary of its tree (its title, its first figures, then its first rows, a few per frame); the shell's own things draw themselves: the agents and what they wait on, the Ask threads with what is new since the person last looked, problems, files, reviews, places, palette commands, integrations; the terminal's last lines are read from its own element (`x-tail`). A face with several frames flips through them; a widget's face is drawn behind `Html.Lazy`, keyed by its tree, so a refresh of anything else draws nothing again.
-}

import Board exposing (Board)
import Chrome
import Dict
import Html exposing (Html)
import Html.Attributes exposing (attribute, class)
import Html.Lazy
import Json.Decode as Decode
import Mosaic
import Protocol exposing (goalIdToString)
import Springboard
import Start
import Threads
import Widget


{-| What the faces are drawn from: the board, the desktop (its views and commands) and its own tree (a view the program draws may declare its live tile), the widgets' hooks, the documents open, the Ask threads and the turns the person has seen of each, the integrations that are on, the open files' problems.
-}
type alias Context msg =
    { board : Board
    , desktop : Chrome.Desktop msg
    , desk : Maybe Decode.Value
    , hooks : Widget.Hooks msg
    , compositor : Maybe (Widget.Compositor msg)
    , documents : String -> Maybe { title : String, icon : String, detail : String }
    , threads : List Threads.Row
    , seen : List ( String, Int )
    , integrations : List { name : String, title : String, tools : Int }
    , problems : { errors : Int, warnings : Int, first : Maybe { path : String, line : Int, message : String } }
    }


unread : List ( String, Int ) -> Threads.Row -> Int
unread seen row =
    Maybe.withDefault 0 (Maybe.map (\turns -> max 0 (row.turns - turns)) (List.head (List.filterMap (\( id, turns ) -> if id == row.id then Just turns else Nothing) seen)))


face : Context msg -> String -> Mosaic.Size -> Start.Face msg
face context key size =
    let
        positive count =
            if count > 0 then
                Just count

            else
                Nothing

        sizeName =
            case size of
                Mosaic.Small ->
                    "Small"

                Mosaic.Medium ->
                    "Medium"

                Mosaic.Wide ->
                    "Wide"

                Mosaic.Large ->
                    "Large"

        toneOf viewId =
            if List.member viewId [ "agent", "agents", "evidence", "board", "threads" ] then
                Start.Purple

            else if List.member viewId [ "terminal", "output", "debug" ] then
                Start.Gray

            else if List.member viewId [ "tests" ] then
                Start.Green

            else if List.member viewId [ "widgets", "integrations", "gallery" ] then
                Start.Teal

            else if List.member viewId [ "git", "scm" ] then
                Start.Cyan

            else
                Start.Blue

        missing title =
            { title = title, icon = "help", tone = Start.Gray, inner = inner "help" Nothing [ [ note "Not in this workspace now" ] ], live = [] }

        viewFace viewId =
            Maybe.withDefault (missing viewId)
                (Maybe.map (\each -> forView each) (List.head (List.filter (\each -> each.id == viewId) context.desktop.views)))

        forView each =
            let
                icon =
                    Widget.iconName each.icon

                tone =
                    toneOf each.id

                counted =
                    case each.mark of
                        Chrome.Counted count ->
                            Just count

                        _ ->
                            Nothing
            in
            case each.shows of
                Chrome.Named name ->
                    widgetFace each.title icon tone name counted

                Chrome.Drawn _ ->
                    if each.id == "terminal" then
                        { title = each.title, icon = icon, tone = Start.Gray, inner = Html.Lazy.lazy2 terminalInner sizeName icon, live = [] }

                    else
                        { title = each.title
                        , icon = icon
                        , tone = tone
                        , inner = Maybe.withDefault (inner icon counted []) (Maybe.map (\json -> Html.Lazy.lazy6 treeInner context.hooks context.compositor icon ("desk:" ++ each.id) sizeName json) (drawnTree each.id))
                        , live = []
                        }

                Chrome.BoardView ->
                    agentsFace each.title icon

                Chrome.ThreadsView ->
                    threadsFace each.title icon

                Chrome.ProblemsView ->
                    { title = each.title
                    , icon =
                        case ( context.problems.errors, context.problems.warnings ) of
                            ( 0, 0 ) ->
                                "checkmark"

                            _ ->
                                icon
                    , tone = Start.Blue
                    , inner =
                        inner icon
                            (positive (context.problems.errors + context.problems.warnings))
                            (case ( context.problems.errors, context.problems.warnings ) of
                                ( 0, 0 ) ->
                                    [ [ heading "No problems", note "In open files" ] ]

                                ( errors, warnings ) ->
                                    [ figureRow
                                        [ figure (String.fromInt errors)
                                            (if errors == 1 then
                                                "error"

                                             else
                                                "errors"
                                            )
                                        , figure (String.fromInt warnings)
                                            (if warnings == 1 then
                                                "warning"

                                             else
                                                "warnings"
                                            )
                                        ]
                                        :: Maybe.withDefault [] (Maybe.map (\first -> [ note ("First at " ++ Maybe.withDefault first.path (List.head (List.reverse (String.split "/" first.path))) ++ ":" ++ String.fromInt first.line) ]) context.problems.first)
                                    ]
                                        ++ Maybe.withDefault [] (Maybe.map (\first -> [ [ heading first.message, note (first.path ++ ":" ++ String.fromInt first.line) ] ]) context.problems.first)
                            )
                    , live = []
                    }

                Chrome.Opening ref ->
                    Maybe.withDefault (missing each.title) (Maybe.map (\documentKey -> retitled each.title (documentFace documentKey)) (documentKeyOf ref))

                _ ->
                    { title = each.title, icon = icon, tone = tone, inner = inner icon counted [], live = [] }

        documentKeyOf ref =
            case ref of
                Widget.BoardRef ->
                    Just "tab:doc:board"

                Widget.GalleryRef ->
                    Just "tab:doc:gallery"

                Widget.ProjectsRef ->
                    Just "tab:doc:projects"

                Widget.StoreRef ->
                    Just "tab:doc:store"

                Widget.StoreIntegrationsRef ->
                    Just "tab:doc:store"

                Widget.HostedRef name ->
                    Just ("tab:doc:widget:" ++ name)

                Widget.ReviewRef diff ->
                    Just ("tab:doc:review:" ++ diff)

                Widget.FileRef path ->
                    Just ("tab:" ++ path)

                Widget.LineRef path _ ->
                    Just ("tab:" ++ path)

                Widget.NewestReviewRef ->
                    Nothing

                Widget.AccountRef ->
                    Nothing

                Widget.ThreadRef _ ->
                    Nothing

        retitled title found =
            { found | title = title }

        drawnTree viewId =
            Maybe.andThen
                (\views ->
                    List.head
                        (List.filterMap
                            (\( id, shows ) ->
                                if id == viewId then
                                    Result.toMaybe (Decode.decodeValue (Decode.index 1 Decode.value) shows)

                                else
                                    Nothing
                            )
                            views
                        )
                )
                (Maybe.andThen (\desk -> Result.toMaybe (Decode.decodeValue (Decode.field "views" (Decode.list (Decode.map2 Tuple.pair (Decode.field "id" Decode.string) (Decode.field "shows" Decode.value)))) desk)) context.desk)

        undrawn shown =
            case shown of
                Board.Broken (Protocol.IntegrationHeld _) ->
                    [ heading "Waiting for your OK", note "Open it to review" ]

                Board.Broken (Protocol.IntegrationOff off) ->
                    [ heading "Not connected", note off.integration ]

                Board.Broken (Protocol.IntegrationFailed unlinked) ->
                    [ heading "Not connected", note unlinked.integration ]

                Board.Waiting integration ->
                    [ heading "Not connected", note integration ]

                Board.Broken _ ->
                    [ heading "Did not load", note "Open it to see why" ]

                _ ->
                    [ Html.div [ class "st-skeleton" ] [] ]

        widgetFace title icon tone name counted =
            case Dict.get name context.board.hosted of
                Just hosted ->
                    { title = title
                    , icon = icon
                    , tone = tone
                    , inner = Maybe.withDefault (inner icon counted [ undrawn hosted.shown ]) (Maybe.map (\tree -> Html.Lazy.lazy6 treeInner context.hooks context.compositor icon name sizeName tree) (Maybe.map .tree hosted.painted))
                    , live = [ Widget.surface name ]
                    }

                Nothing ->
                    { title = title, icon = icon, tone = tone, inner = inner icon counted [ undrawn Board.Building ], live = [] }

        goals =
            List.reverse context.board.goals

        agents =
            Dict.values context.board.agents

        working =
            List.filter
                (\agent ->
                    case agent.phase of
                        Board.Working _ ->
                            True

                        _ ->
                            False
                )
                agents

        waiting =
            List.filter (\decision -> decision.resolution == Board.Open) (Dict.values context.board.decisions)

        agentsFace title icon =
            { title = title
            , icon = icon
            , tone = Start.Purple
            , inner =
                inner icon
                    (positive (List.length waiting))
                    (case goals of
                        [] ->
                            [ [ heading "All quiet", note "None running" ] ]

                        _ ->
                            [ figureRow [ figure (String.fromInt (List.length working)) "at work" ], note (plural (List.length waiting) "needs you" "need you") ]
                                :: List.map (\goal -> [ heading goal.text, note (goalState goal) ]) (List.take 3 goals)
                    )
            , live = []
            }

        goalState goal =
            case goal.course of
                Board.Written ->
                    "Written"

                Board.Launched launched ->
                    launched.branch ++ " · " ++ plural (List.length (List.filter (\agent -> agent.goal == goal.id) working)) "agent" "agents" ++ " at work"

                Board.Ended ended _ ->
                    "Ended · " ++ ended.branch

        goalFace id =
            case List.filter (\goal -> goalIdToString goal.id == id) context.board.goals of
                goal :: _ ->
                    let
                        mine =
                            List.filter (\agent -> agent.goal == goal.id) agents

                        asking =
                            List.filter (\decision -> List.any (\agent -> agent.id == decision.agent) mine) waiting

                        steps =
                            List.filterMap
                                (\agent ->
                                    case agent.phase of
                                        Board.Working work ->
                                            Just (note work.doing)

                                        Board.Finished summary ->
                                            Just (note summary)

                                        _ ->
                                            Nothing
                                )
                                mine
                    in
                    { title = goal.text
                    , icon = "bot"
                    , tone = Start.Purple
                    , inner =
                        inner "bot"
                            (positive (List.length asking))
                            ([ heading goal.text, note (goalState goal) ]
                                :: List.map (\decision -> [ heading "Needs you", note decision.question ]) asking
                                ++ (if List.isEmpty steps then
                                        []

                                    else
                                        [ List.take 3 steps ]
                                   )
                            )
                    , live = []
                    }

                [] ->
                    { title = "Agent", icon = "bot", tone = Start.Purple, inner = inner "bot" Nothing [ [ note "This goal is not on the board" ] ], live = [] }

        threadsFace title icon =
            let
                fresh =
                    List.filter (\row -> unread context.seen row > 0) context.threads
            in
            { title = title
            , icon = icon
            , tone = Start.Purple
            , inner =
                inner icon
                    (positive (List.foldl (\row sum -> sum + unread context.seen row) 0 context.threads))
                    (case context.threads of
                        [] ->
                            [ [ heading "No questions", note "Ask anything" ] ]

                        _ ->
                            [ figureRow [ figure (String.fromInt (List.length context.threads)) "threads" ], note (String.fromInt (List.length fresh) ++ " with news") ]
                                :: List.map (\row -> [ heading row.title, note (plural row.turns "turn" "turns") ]) (List.take 3 (fresh ++ List.filter (\row -> unread context.seen row == 0) context.threads))
                    )
            , live = []
            }

        threadFace id =
            case List.filter (\row -> row.id == id) context.threads of
                row :: _ ->
                    { title = row.title, icon = "chat", tone = Start.Purple, inner = inner "chat" (positive (unread context.seen row)) [ [ heading row.title, note (plural row.turns "turn" "turns") ] ], live = [] }

                [] ->
                    { title = "Thread", icon = "chat", tone = Start.Purple, inner = inner "chat" Nothing [ [ note "Open the Ask threads to load it" ] ], live = [] }

        documentFace documentKey =
            if String.startsWith "tab:doc:widget:" documentKey then
                let
                    name =
                        String.dropLeft 15 documentKey

                    title =
                        Maybe.withDefault (humanized name)
                            (Maybe.map
                                (\hosted ->
                                    case hosted.shape of
                                        Protocol.ScreenShape screen ->
                                            screen.title

                                        _ ->
                                            humanized hosted.title
                                )
                                (Dict.get name context.board.hosted)
                            )
                in
                widgetFace title "dashboard" Start.Teal name Nothing

            else if String.startsWith "tab:doc:review:" documentKey then
                let
                    diff =
                        String.dropLeft 15 documentKey

                    found =
                        Dict.get diff context.board.diffs

                    files =
                        Maybe.withDefault [] (Maybe.map (\each -> List.foldl (\hunk known -> if List.member hunk.file known then known else known ++ [ hunk.file ]) [] each.hunks) found)
                in
                { title = Maybe.withDefault "Review" (Maybe.map .claim found)
                , icon = "compare"
                , tone = Start.Magenta
                , inner =
                    inner "compare"
                        (if Maybe.map .resolution found == Just Board.Open then
                            Just 1

                         else
                            Nothing
                        )
                        [ [ heading (Maybe.withDefault "A change for review" (Maybe.map .claim found)), note (plural (List.length files) "file" "files") ], List.map note (List.take 3 files) ]
                , live = []
                }

            else
                case documentKey of
                    "tab:doc:board" ->
                        agentsFace "Agents board" "chart--network"

                    "tab:doc:gallery" ->
                        { title = "Widget gallery", icon = "dashboard", tone = Start.Teal, inner = inner "dashboard" Nothing [ [ figureRow [ figure (String.fromInt (Dict.size context.board.hosted)) "widgets" ] ] ], live = [] }

                    "tab:doc:projects" ->
                        { title = "Projects", icon = "folder", tone = Start.Gray, inner = inner "folder" Nothing [], live = [] }

                    "tab:doc:store" ->
                        { title = "Store", icon = "shopping--bag", tone = Start.Teal, inner = inner "shopping--bag" Nothing [], live = [] }

                    _ ->
                        let
                            path =
                                String.dropLeft 4 documentKey

                            named =
                                Maybe.withDefault path (List.head (List.reverse (String.split "/" path)))

                            opened =
                                context.documents documentKey
                        in
                        { title = named
                        , icon = Maybe.withDefault "document" (Maybe.map .icon opened)
                        , tone = Start.Blue
                        , inner =
                            inner (Maybe.withDefault "document" (Maybe.map .icon opened))
                                Nothing
                                [ [ heading named
                                  , note
                                        (Maybe.withDefault "Not open"
                                            (Maybe.map
                                                (\found ->
                                                    if String.isEmpty found.detail then
                                                        "Open"

                                                    else
                                                        found.detail
                                                )
                                                opened
                                            )
                                        )
                                  ]
                                ]
                        , live = []
                        }

        commandFace id =
            case List.filter (\command -> command.id == id) context.desktop.commands of
                command :: _ ->
                    { title = command.title
                    , icon = commandIcon id
                    , tone = Start.Gray
                    , inner = inner (commandIcon id) Nothing []
                    , live = []
                    }

                [] ->
                    missing id

        integrationFace name =
            case List.filter (\found -> found.name == name) context.integrations of
                found :: _ ->
                    { title = found.title, icon = "plug", tone = Start.Teal, inner = inner "plug" Nothing [ [ heading found.title, note ("On · " ++ plural found.tools "tool" "tools") ] ], live = [] }

                [] ->
                    { title = name, icon = "plug", tone = Start.Gray, inner = inner "plug" Nothing [ [ heading name, note "Off" ] ], live = [] }
    in
    if String.startsWith "view:" key then
        viewFace (String.dropLeft 5 key)

    else if String.startsWith "command:" key then
        commandFace (String.dropLeft 8 key)

    else if String.startsWith "agent:" key then
        goalFace (String.dropLeft 6 key)

    else if String.startsWith "thread:" key then
        threadFace (String.dropLeft 7 key)

    else if String.startsWith "integration:" key then
        integrationFace (String.dropLeft 12 key)

    else if String.startsWith "tab:" key then
        documentFace key

    else
        missing key


offered : Context msg -> { apps : List Start.Entry, others : List Start.Entry }
offered context =
    let
        hostedTitle hosted =
            case hosted.shape of
                Protocol.ScreenShape screen ->
                    screen.title

                _ ->
                    humanized hosted.title
    in
    { apps =
            List.map (\hosted -> { key = "tab:doc:widget:" ++ Protocol.widgetIdToString hosted.id, title = hostedTitle hosted, detail = Protocol.widgetIdToString hosted.id, icon = "dashboard" })
                (List.filter
                    (\hosted ->
                        not (Dict.member (Protocol.widgetIdToString hosted.id) context.board.packs)
                            || List.member ("tab:doc:widget:" ++ Protocol.widgetIdToString hosted.id) (List.concatMap (\layout -> List.concatMap (Springboard.tiles >> List.map .key) layout.pages) context.desktop.layouts)
                    )
                    (Dict.values context.board.hosted)
                )
                ++ List.map (\each -> { key = "view:" ++ each.id, title = each.title, detail = "", icon = Widget.iconName each.icon }) context.desktop.views
    , others =
        List.concat
            [ List.map (\goal -> { key = "agent:" ++ goalIdToString goal.id, title = goal.text, detail = "Goal", icon = "bot" }) (List.reverse context.board.goals)
            , List.filterMap
                    (\diff ->
                        if diff.resolution == Board.Open then
                            Just { key = "tab:doc:review:" ++ Protocol.diffIdToString diff.id, title = diff.claim, detail = "Review", icon = "compare" }
    
                        else
                            Nothing
                    )
                    (Dict.values context.board.diffs)
            , List.map (\row -> { key = "thread:" ++ row.id, title = row.title, detail = plural row.turns "turn" "turns", icon = "chat" }) context.threads
            , List.map (\found -> { key = "integration:" ++ found.name, title = found.title, detail = plural found.tools "tool" "tools", icon = "plug" }) context.integrations
            , List.map (\command -> { key = "command:" ++ command.id, title = command.title, detail = command.keys, icon = commandIcon command.id }) context.desktop.commands
            ]
    }


humanized : String -> String
humanized name =
    String.concat
        (List.indexedMap
            (\at char ->
                if at > 0 && Char.isUpper char then
                    " " ++ String.fromChar (Char.toLower char)

                else
                    String.fromChar char
            )
            (String.toList name)
        )


commandIcon : String -> String
commandIcon id =
    if String.contains "palette" id || String.contains "search" id then
        "search"

    else if String.contains "terminal" id then
        "terminal"

    else if String.contains "review" id then
        "compare"

    else if String.contains "all-apps" id then
        "apps"

    else
        "launch"


plural : Int -> String -> String -> String
plural count one many =
    String.fromInt count
        ++ " "
        ++ (if count == 1 then
                one

            else
                many
           )


heading : String -> Html msg
heading text =
    Html.p [ class "st-line st-heading cds--type-heading-compact-01" ] [ Html.text text ]


note : String -> Html msg
note text =
    Html.p [ class "st-line st-note cds--type-label-01" ] [ Html.text text ]


figure : String -> String -> Html msg
figure value label =
    Html.div [ class "st-figure" ] [ Html.span [ class "st-figure-value cds--type-productive-heading-04" ] [ Html.text value ], Html.span [ class "st-figure-label cds--type-label-01" ] [ Html.text label ] ]


figureRow : List (Html msg) -> Html msg
figureRow figures =
    Html.div [ class "st-figures" ] figures


faced : Widget.Widget msg -> List (Html msg)
faced frame =
    let
        flushed stats done =
            case stats of
                [] ->
                    done

                _ ->
                    figureRow (List.map Widget.view (List.reverse stats)) :: done

        step item ( stats, done ) =
            case Widget.peek item of
                Widget.Stat _ ->
                    ( item :: stats, done )

                _ ->
                    ( [], Widget.view item :: flushed stats done )
    in
    case Widget.peek frame of
        Widget.Stack Widget.Column items ->
            let
                ( last, built ) =
                    List.foldl step ( [], [] ) items
            in
            List.reverse (flushed last built)

        _ ->
            [ Widget.view frame ]


inner : String -> Maybe Int -> List (List (Html msg)) -> Html msg
inner icon badge frames =
    let
        count =
            List.length frames
    in
    Html.div [ class "st-inner" ]
        [ Widget.icon icon [ class "st-icon" ]
        , Html.div [ class ("st-face st-flips-" ++ String.fromInt (min 4 count)) ]
            (List.map (\frame -> Html.div [ class "st-frame" ] frame) (List.take 4 frames))
        , Maybe.withDefault (Html.text "") (Maybe.map (\number -> Html.span [ class "st-badge cds--type-label-01", attribute "role" "img", attribute "aria-label" (String.fromInt number ++ " new") ] [ Html.text (String.fromInt number) ]) badge)
        ]


terminalInner : String -> String -> Html msg
terminalInner _ icon =
    Html.div [ class "st-inner" ]
        [ Widget.icon icon [ class "st-icon" ]
        , Html.div [ class "st-face st-flips-1" ] [ Html.div [ class "st-frame st-tail-frame" ] [ Html.node "x-tail" [ attribute "surface" "view:terminal", class "st-tail" ] [] ] ]
        ]


treeInner : Widget.Hooks msg -> Maybe (Widget.Compositor msg) -> String -> String -> String -> Decode.Value -> Html msg
treeInner hooks compositor icon name size tree =
    let
        rank wanted =
            case wanted of
                "Small" ->
                    0

                "Medium" ->
                    1

                "Wide" ->
                    2

                _ ->
                    3

        wiring =
            { hooks = hooks, widget = name, scope = "tile-" ++ name, local = Widget.untouched, embeds = Dict.empty, compositor = compositor }

        summary badge =
            let
                string field json =
                    Result.toMaybe (Decode.decodeValue (Decode.field field Decode.string) json)

                walk json gathered =
                    if gathered.seen > 600 || (List.length gathered.rows >= 12 && List.length gathered.figures >= 4) then
                        gathered

                    else
                        case Decode.decodeValue (Decode.list Decode.value) json of
                            Ok items ->
                                let
                                    counted =
                                        { gathered | seen = gathered.seen + 1 }
                                in
                                case items of
                                    tag :: rest ->
                                        case Decode.decodeValue Decode.string tag of
                                            Ok kind ->
                                                List.foldl walk (noticed kind rest counted) rest

                                            Err _ ->
                                                List.foldl walk counted items

                                    [] ->
                                        counted

                            Err _ ->
                                List.foldl
                                    (\part more ->
                                        Result.withDefault more (Result.map (\child -> walk child more) (Decode.decodeValue (Decode.field part Decode.value) json))
                                    )
                                    { gathered | seen = gathered.seen + 1 }
                                    [ "body", "items", "rows", "cells", "panels", "panes", "choices", "footer", "nodes" ]

                noticed kind rest gathered =
                    let
                        record =
                            List.head rest

                        textOf field =
                            Maybe.andThen (string field) record
                    in
                    case kind of
                        "Screen" ->
                            { gathered | title = orElse gathered.title (textOf "title") }

                        "PageHeader" ->
                            { gathered | title = orElse gathered.title (textOf "title") }

                        "Card" ->
                            { gathered | title = orElse gathered.title (textOf "title") }

                        "Heading" ->
                            { gathered | title = orElse gathered.title (Maybe.andThen (\json -> Result.toMaybe (Decode.decodeValue Decode.string json)) record) }

                        "Stat" ->
                            { gathered | figures = gathered.figures ++ List.filterMap identity [ Maybe.map2 (\label value -> ( value, label )) (textOf "label") (textOf "value") ] }

                        "BigNumber" ->
                            { gathered
                                | figures =
                                    gathered.figures
                                        ++ List.filterMap identity
                                            [ Maybe.map2 (\label value -> ( String.fromFloat value, label ))
                                                (textOf "label")
                                                (Maybe.andThen (\json -> Result.toMaybe (Decode.decodeValue (Decode.field "value" Decode.float) json)) record)
                                            ]
                            }

                        "Table" ->
                            { gathered | figures = gathered.figures ++ List.filterMap identity [ Maybe.map (\json -> Result.withDefault [] (Result.map (\lines -> [ ( String.fromInt (List.length lines), "rows" ) ]) (Decode.decodeValue (Decode.field "rows" (Decode.list Decode.value)) json))) record |> Maybe.andThen List.head ] }

                        "ListRow" ->
                            { gathered | rows = gathered.rows ++ List.filterMap identity [ textOf "title" ] }

                        "Notification" ->
                            { gathered | rows = gathered.rows ++ List.filterMap identity [ textOf "title" ] }

                        "Indicator" ->
                            { gathered | rows = gathered.rows ++ List.filterMap identity [ textOf "label" ] }

                        _ ->
                            gathered

                orElse first second =
                    case first of
                        Just _ ->
                            first

                        Nothing ->
                            second

                found =
                    walk tree { title = Nothing, figures = [], rows = [], seen = 0 }

                perFrame =
                    if size == "Large" then
                        7

                    else
                        3

                figures =
                    List.take
                        (if size == "Medium" then
                            2

                         else
                            4
                        )
                        found.figures

                rows =
                    List.take 9 found.rows

                firstFrame =
                    if List.isEmpty figures then
                        []

                    else
                        Maybe.withDefault [] (Maybe.map (\title -> [ heading title ]) found.title)
                            ++ [ figureRow (List.map (\( value, label ) -> figure value label) figures) ]

                rowFrames =
                    List.filter (not << List.isEmpty) (List.map (\at -> List.map (\row -> Html.p [ class "st-line st-note cds--type-label-01" ] [ Html.text row ]) (List.take perFrame (List.drop (perFrame * at) rows))) [ 0, 1, 2 ])
            in
            inner icon badge (List.filter (not << List.isEmpty) (firstFrame :: rowFrames))
    in
    case Widget.liveTile wiring tree of
        Just declared ->
            let
                fitting =
                    List.sortBy (\( faceSize, _ ) -> negate (rank faceSize)) (List.filter (\( faceSize, _ ) -> rank faceSize <= rank size) declared.faces)
            in
            case fitting of
                ( _, frames ) :: _ ->
                    inner icon declared.badge (List.map faced frames)

                [] ->
                    summary declared.badge

        Nothing ->
            summary Nothing

