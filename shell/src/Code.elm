module Code exposing (Effect(..), Model, Msg, Order(..), Position, activePath, answered, empty, open, opened, ordered, outline, paused, placed, refused, showProblems, step, tally, toggleBlame, unopenable, update, view)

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


type alias Symbol =
    { name : String, kind : String, line : Int, column : Int, depth : Int }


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


{-| An open file: the text it was opened with (the editor's document), the version writes go against, the requests the editor takes once, and the debugger's marks in it.
-}
type alias Contents =
    { doc : Encode.Value
    , base : String
    , saving : Saving
    , reveal : Encode.Value
    , edits : Encode.Value
    , command : Encode.Value
    , marks : Encode.Value
    }


{-| Something the person asked of the active editor from the command palette.
-}
type Order
    = Save
    | Format
    | ToggleBreakpoint


{-| Whether editors show who last changed the current line.
-}
type Blame
    = Shown
    | Hidden


type Buffer
    = Opening (Maybe Position)
    | Unopenable String
    | Open Contents


type alias Tab =
    { path : String, buffer : Buffer }


{-| What the side pane shows.
-}
type Pane
    = Outline
    | References
    | Problems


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


type alias Model =
    { tabs : List Tab
    , active : Maybe String
    , pane : Pane
    , problems : Dict String (List Problem)
    , symbols : Dict String (List Symbol)
    , references : Maybe { symbol : String, locations : List Location }
    , dialog : Dialog
    , calls : Dict String Call
    , stamp : Int
    , debugging : Debugging.State
    , breakpoints : List Debugging.Breakpoint
    , blame : Blame
    }


type Msg
    = Selected String
    | Closed String
    | Dirtied String Saving
    | SaveAsked String String
    | Went String (Maybe Position)
    | Diagnosed String (List Problem)
    | Outlined String (List Symbol)
    | Referred String (List Location)
    | RenameAsked String String (List Edit)
    | ActionsAsked (List Action)
    | Applied (List Edit)
    | Dismissed
    | Showing Pane
    | Overwrite String
    | Reload String
    | AskedSymbols
    | Stepping Debugging.Move
    | Blaming


{-| What the Code screen asks of the rest of the shell.
-}
type Effect
    = Commands (List Command)
    | FindSymbols


empty : Model
empty =
    { tabs = []
    , active = Nothing
    , pane = Outline
    , problems = Dict.empty
    , symbols = Dict.empty
    , references = Nothing
    , dialog = Quiet
    , calls = Dict.empty
    , stamp = 0
    , debugging = Debugging.Idle
    , breakpoints = []
    , blame = Hidden
    }


activePath : Model -> Maybe String
activePath model =
    model.active


open : String -> Maybe Position -> Model -> ( Model, List Command )
open path position model =
    let
        stamped =
            { model | active = Just path, stamp = model.stamp + 1 }
    in
    case List.filter (\tab -> tab.path == path) model.tabs of
        tab :: _ ->
            ( retab path
                (case ( tab.buffer, position ) of
                    ( Open contents, Just at ) ->
                        Open { contents | reveal = revealed stamped.stamp at }

                    ( Opening _, Just _ ) ->
                        Opening position

                    ( buffer, _ ) ->
                        buffer
                )
                stamped
            , []
            )

        [] ->
            ( { stamped | tabs = stamped.tabs ++ [ { path = path, buffer = Opening position } ] }, [ FileOpen { path = path } ] )


opened : { path : String, text : String, version : String } -> Model -> Model
opened file model =
    let
        contents reveal =
            { doc = Encode.object [ ( "path", Encode.string file.path ), ( "text", Encode.string file.text ), ( "version", Encode.string file.version ), ( "language", Encode.string "" ) ]
            , base = file.version
            , saving = Clean
            , reveal = reveal
            , edits = Encode.null
            , command = Encode.null
            , marks = Debugging.marks file.path model.debugging model.breakpoints
            }

        stamped =
            { model | stamp = model.stamp + 1 }
    in
    case List.filter (\tab -> tab.path == file.path) model.tabs of
        { buffer } :: _ ->
            case buffer of
                Opening position ->
                    retab file.path (Open (contents (Maybe.withDefault Encode.null (Maybe.map (revealed stamped.stamp) position)))) stamped

                Open current ->
                    case current.saving of
                        Reloading ->
                            retab file.path (Open (contents current.reveal)) stamped

                        _ ->
                            model

                Unopenable _ ->
                    model

        [] ->
            model


unopenable : String -> String -> Model -> Model
unopenable path reason model =
    case List.filter (\tab -> tab.path == path) model.tabs of
        { buffer } :: _ ->
            case buffer of
                Opening _ ->
                    retab path (Unopenable reason) model

                _ ->
                    model

        [] ->
            model


paused : Debugging.State -> Model -> ( Model, List Command )
paused current model =
    let
        marked =
            remarked { model | debugging = current }

        shown stopped =
            if String.isEmpty stopped.path || String.startsWith "/" stopped.path || String.startsWith "<" stopped.path then
                ( marked, [] )

            else
                open stopped.path (Just { line = stopped.line, column = 1 }) marked
    in
    case ( current, model.debugging ) of
        ( Debugging.Stopped now, Debugging.Stopped before ) ->
            if now.stop == before.stop && now.session == before.session then
                ( marked, [] )

            else
                shown now

        ( Debugging.Stopped now, _ ) ->
            shown now

        _ ->
            ( marked, [] )


placed : List Debugging.Breakpoint -> Model -> Model
placed breakpoints model =
    remarked { model | breakpoints = breakpoints }


remarked : Model -> Model
remarked model =
    { model
        | tabs =
            List.map
                (\tab ->
                    case tab.buffer of
                        Open contents ->
                            let
                                marks =
                                    Debugging.marks tab.path model.debugging model.breakpoints
                            in
                            if Encode.encode 0 marks == Encode.encode 0 contents.marks then
                                tab

                            else
                                { tab | buffer = Open { contents | marks = marks } }

                        _ ->
                            tab
                )
                model.tabs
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
    in
    Maybe.withDefault model
        (Maybe.map
            (\path -> revised path (\contents -> { contents | command = Encode.object [ ( "stamp", Encode.int stamped.stamp ), ( "name", Encode.string name ) ] }) stamped)
            model.active
        )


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


tally : Model -> { errors : Int, warnings : Int }
tally model =
    let
        problems =
            List.concat (Dict.values model.problems)

        count severity =
            List.length (List.filter (\problem -> problem.severity == severity) problems)
    in
    { errors = count Error, warnings = count Warning }


outline : Model -> List { name : String, kind : String, path : String, line : Int, column : Int }
outline model =
    Maybe.withDefault []
        (Maybe.map
            (\path -> List.map (\symbol -> { name = symbol.name, kind = symbol.kind, path = path, line = symbol.line, column = symbol.column }) (Maybe.withDefault [] (Dict.get path model.symbols)))
            model.active
        )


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
                    Tuple.first (paused (Debugging.state result) settled)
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
        )
        (Dict.get call model.calls)


update : Msg -> Model -> ( Model, Effect )
update msg model =
    case msg of
        Selected path ->
            ( { model | active = Just path }, Commands [] )

        Closed path ->
            let
                remaining =
                    List.filter (\tab -> tab.path /= path) model.tabs

                position =
                    Maybe.withDefault 0
                        (Tuple.second
                            (List.foldl
                                (\tab ( at, found ) ->
                                    if tab.path == path then
                                        ( at + 1, Just at )

                                    else
                                        ( at + 1, found )
                                )
                                ( 0, Nothing )
                                model.tabs
                            )
                        )
            in
            ( { model
                | tabs = remaining
                , active =
                    if model.active == Just path then
                        Maybe.map .path (List.head (List.drop (max 0 (position - 1)) remaining))

                    else
                        model.active
                , problems = Dict.remove path model.problems
                , symbols = Dict.remove path model.symbols
              }
            , Commands []
            )

        Dirtied path saving ->
            ( revised path
                (\contents ->
                    case ( contents.saving, saving ) of
                        ( Writing, Dirty ) ->
                            contents

                        ( Conflicted _, Dirty ) ->
                            contents

                        _ ->
                            { contents | saving = saving }
                )
                model
            , Commands []
            )

        SaveAsked path text ->
            case buffered path model of
                Just contents ->
                    write path text contents.base { model | stamp = model.stamp + 1 }

                Nothing ->
                    ( model, Commands [] )

        Went path position ->
            Tuple.mapSecond Commands (open path position model)

        Diagnosed path problems ->
            ( { model | problems = Dict.insert path problems model.problems }, Commands [] )

        Outlined path symbols ->
            ( { model | symbols = Dict.insert path symbols model.symbols }, Commands [] )

        Referred symbol locations ->
            ( { model | references = Just { symbol = symbol, locations = locations }, pane = References }, Commands [] )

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
            in
            Tuple.mapSecond Commands
                (List.foldl
                    (\path ( current, sent ) ->
                        let
                            mine =
                                Encode.list encoded (List.filter (\edit -> edit.path == path) edits)
                        in
                        case buffered path current of
                            Just contents ->
                                ( revised path (\_ -> { contents | edits = Encode.object [ ( "stamp", Encode.int current.stamp ), ( "edits", mine ) ] }) current, sent )

                            Nothing ->
                                let
                                    call =
                                        "code:" ++ String.fromInt current.stamp ++ ":" ++ path
                                in
                                ( { current | calls = Dict.insert call (Edited path) current.calls }
                                , sent ++ [ ToolCall { call = call, integration = "workspace", tool = "edit_file", arguments = Encode.object [ ( "path", Encode.string path ), ( "edits", mine ) ] } ]
                                )
                    )
                    ( start, [] )
                    paths
                )

        Dismissed ->
            ( { model | dialog = Quiet }, Commands [] )

        Showing pane ->
            ( { model | pane = pane }, Commands [] )

        Overwrite path ->
            case buffered path model of
                Just contents ->
                    case contents.saving of
                        Conflicted conflict ->
                            write path conflict.text conflict.version { model | stamp = model.stamp + 1 }

                        _ ->
                            ( model, Commands [] )

                Nothing ->
                    ( model, Commands [] )

        Reload path ->
            ( revised path (\contents -> { contents | saving = Reloading }) model, Commands [ FileOpen { path = path } ] )

        AskedSymbols ->
            ( model, FindSymbols )

        Stepping move ->
            Tuple.mapSecond Commands (step move model)

        Blaming ->
            ( toggleBlame model, Commands [] )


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


retab : String -> Buffer -> Model -> Model
retab path buffer model =
    { model
        | tabs =
            List.map
                (\tab ->
                    if tab.path == path then
                        { tab | buffer = buffer }

                    else
                        tab
                )
                model.tabs
    }


buffered : String -> Model -> Maybe Contents
buffered path model =
    List.head
        (List.filterMap
            (\tab ->
                case ( tab.path == path, tab.buffer ) of
                    ( True, Open contents ) ->
                        Just contents

                    _ ->
                        Nothing
            )
            model.tabs
        )


revised : String -> (Contents -> Contents) -> Model -> Model
revised path change model =
    Maybe.withDefault model (Maybe.map (\contents -> retab path (Open (change contents)) model) (buffered path model))


revealed : Int -> Position -> Encode.Value
revealed stamp at =
    Encode.object [ ( "stamp", Encode.int stamp ), ( "line", Encode.int at.line ), ( "column", Encode.int at.column ) ]


view : Model -> Html Msg
view model =
    let
        active =
            List.head (List.filter (\tab -> Just tab.path == model.active) model.tabs)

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

        counted number word =
            String.fromInt number
                ++ " "
                ++ word
                ++ (if number == 1 then
                        ""

                    else
                        "s"
                   )

        lastPart path =
            Maybe.withDefault path (List.head (List.reverse (String.split "/" path)))

        names =
            List.map (\tab -> lastPart tab.path) model.tabs

        label path =
            if List.length (List.filter (\name -> name == lastPart path) names) > 1 then
                lastPart path ++ " · " ++ String.join "/" (List.reverse (List.drop 1 (List.reverse (String.split "/" path))))

            else
                lastPart path
    in
    Html.div [ class "code" ]
        [ Widget.pageHeader
            { title = "Code"
            , description = Maybe.withDefault "Files you open from the finder (Space), widgets and the language server." model.active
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
        , if List.isEmpty model.tabs then
            Html.div [ class "board-empty" ]
                [ Html.node "clabs-empty-state"
                    [ attribute "title" "Open a file"
                    , attribute "subtitle" "Press Space to find a file, pick one in the Explorer widget, or follow a link from a widget. ⌘T finds a symbol."
                    , attribute "kind" "noData"
                    , attribute "size" "lg"
                    ]
                    []
                ]

          else
            Html.div [ class "code-main" ]
                [ Html.Keyed.node "cds-tabs"
                    [ id "code-tabs"
                    , class "code-tabs"
                    , attribute "value" (Maybe.withDefault "" model.active)
                    , attribute "dismissable" ""
                    , Html.Events.on "cds-tabs-selected" (Decode.map Selected (Decode.at [ "detail", "item", "value" ] Decode.string))
                    , Html.Events.preventDefaultOn "cds-tab-beingclosed" (Decode.map (\path -> ( Closed path, True )) (Decode.at [ "target", "value" ] Decode.string))
                    ]
                    (List.map
                        (\tab ->
                            ( tab.path
                            , Html.node "cds-tab"
                                [ attribute "value" tab.path, attribute "title" tab.path, attribute "data-path" tab.path ]
                                (case tab.buffer of
                                    Open contents ->
                                        case contents.saving of
                                            Clean ->
                                                [ Html.text (label tab.path) ]

                                            _ ->
                                                [ Widget.icon "circle--filled" [ class "code-dirty", attribute "aria-label" "Unsaved" ], Html.text (label tab.path) ]

                                    _ ->
                                        [ Html.text (label tab.path) ]
                                )
                            )
                        )
                        model.tabs
                    )
                , Html.div [ class "code-body" ]
                    [ Html.Keyed.node "div"
                        [ class "code-editors" ]
                        (List.map (\tab -> ( tab.path, Html.Lazy.lazy3 editor model.blame (Just tab.path == model.active) tab )) model.tabs)
                    , Html.Lazy.lazy5 side model.pane model.active model.symbols model.references model.problems
                    ]
                ]
        , case model.dialog of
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
                        Html.node "clabs-empty-state" [ attribute "title" "No code actions here", attribute "subtitle" "Move the cursor to a problem or a name and try again.", attribute "kind" "noData", attribute "size" "sm" ] []

                      else
                        Html.node "cds-contained-list"
                            [ attribute "label" "Actions", attribute "size" "sm" ]
                            (List.map
                                (\action ->
                                    if List.isEmpty action.edits then
                                        Html.node "cds-contained-list-item" [ attribute "disabled" "" ] [ Html.text action.title ]

                                    else
                                        Html.node "cds-contained-list-item" [ attribute "clickable" "", Html.Events.onClick (Applied action.edits) ] [ Html.text action.title ]
                                )
                                acting.actions
                            )
                    ]
                    [ Html.node "cds-modal-footer-button" [ attribute "kind" "secondary", Html.Events.onClick Dismissed ] [ Html.text "Close" ] ]
        ]


editor : Blame -> Bool -> Tab -> Html Msg
editor blame shown tab =
    let
        edited =
            Decode.map6 Edit
                (Decode.field "path" Decode.string)
                (Decode.field "line" Decode.int)
                (Decode.field "column" Decode.int)
                (Decode.field "endLine" Decode.int)
                (Decode.field "endColumn" Decode.int)
                (Decode.field "newText" Decode.string)
    in
    Html.div
        ((class "code-editor" :: attribute "data-path" tab.path :: [])
            ++ (if shown then
                    []

                else
                    [ attribute "hidden" "" ]
               )
        )
        (case tab.buffer of
            Opening _ ->
                [ Widget.view (Widget.Skeleton 12) ]

            Unopenable reason ->
                [ Html.node "cds-inline-notification"
                    [ attribute "kind" "error", attribute "low-contrast" "", attribute "hide-close-button" "", attribute "title" "The file did not open", attribute "subtitle" reason ]
                    []
                ]

            Open contents ->
                [ case contents.saving of
                    Conflicted conflict ->
                        Html.node "cds-actionable-notification"
                            [ attribute "kind" "warning"
                            , attribute "low-contrast" ""
                            , attribute "inline" ""
                            , attribute "hide-close-button" ""
                            , attribute "title" "The file changed on disk"
                            , attribute "subtitle" ("Someone wrote " ++ tab.path ++ " after you opened it (now " ++ String.left 8 conflict.version ++ "). Overwrite it with your text, or reload and lose your edits.")
                            , class "code-conflict"
                            ]
                            [ Html.node "cds-actionable-notification-button" [ attribute "slot" "action", Html.Events.onClick (Overwrite tab.path) ] [ Html.text "Overwrite" ]
                            , Html.node "cds-button" [ attribute "slot" "action", attribute "kind" "ghost", attribute "size" "sm", Html.Events.onClick (Reload tab.path) ] [ Html.text "Reload" ]
                            ]

                    _ ->
                        Html.text ""
                , Html.node "x-editor"
                    [ class "code-editor-surface"
                    , property "doc" contents.doc
                    , property "mode" (Encode.string "edit")
                    , property "assist" (Encode.string "language")
                    , property "base" (Encode.string contents.base)
                    , property "reveal" contents.reveal
                    , property "edits" contents.edits
                    , property "command" contents.command
                    , property "debug" contents.marks
                    , property "blame"
                        (Encode.string
                            (case blame of
                                Shown ->
                                    "on"

                                Hidden ->
                                    "off"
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
                                    (Decode.map5 Symbol
                                        (Decode.field "name" Decode.string)
                                        (Decode.field "kind" Decode.string)
                                        (Decode.field "line" Decode.int)
                                        (Decode.field "column" Decode.int)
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
                    ]
                    []
                ]
        )


side : Pane -> Maybe String -> Dict String (List Symbol) -> Maybe { symbol : String, locations : List Location } -> Dict String (List Problem) -> Html Msg
side pane active symbols references problems =
    let
        switch value name =
            Html.node "cds-content-switcher-item" [ attribute "value" value ] [ Html.text name ]

        place path line column =
            Went path (Just { line = line, column = column })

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

        whole text =
            Maybe.withDefault (Decode.fail text) (Maybe.map Decode.succeed (String.toInt text))
    in
    Html.div [ class "code-side", id "code-side" ]
        [ Html.node "cds-content-switcher"
            [ attribute "size" "sm"
            , attribute "value"
                (case pane of
                    Outline ->
                        "outline"

                    References ->
                        "references"

                    Problems ->
                        "problems"
                )
            , Html.Events.on "cds-content-switcher-selected"
                (Decode.at [ "detail", "item", "value" ] Decode.string
                    |> Decode.andThen
                        (\value ->
                            case value of
                                "outline" ->
                                    Decode.succeed (Showing Outline)

                                "references" ->
                                    Decode.succeed (Showing References)

                                "problems" ->
                                    Decode.succeed (Showing Problems)

                                _ ->
                                    Decode.fail value
                        )
                )
            ]
            [ switch "outline" "Outline", switch "references" "References", switch "problems" "Problems" ]
        , case pane of
            Outline ->
                case Maybe.withDefault [] (Dict.get here symbols) of
                    [] ->
                        Html.p [ class "cds--type-helper-text-01 tone-muted code-side-empty" ] [ Html.text "The outline of the open file appears here." ]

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

            References ->
                case references of
                    Nothing ->
                        Html.p [ class "cds--type-helper-text-01 tone-muted code-side-empty" ] [ Html.text "Shift+F12 on a name lists where it is used." ]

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
                case List.concatMap (\( path, items ) -> List.map (\item -> ( path, item )) items) (Dict.toList problems) of
                    [] ->
                        Html.p [ class "cds--type-helper-text-01 tone-muted code-side-empty" ] [ Html.text "No problems in the open files." ]

                    found ->
                        Html.node "cds-contained-list"
                            [ attribute "label" ("Problems · " ++ String.fromInt (List.length found)), attribute "size" "sm", id "code-problems" ]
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
                                        , Html.div [ class "cds--type-body-compact-01" ] [ Html.text problem.message ]
                                        , Html.div [ class "cds--type-label-01 tone-muted" ] [ Html.text (path ++ ":" ++ String.fromInt problem.line ++ ":" ++ String.fromInt problem.column) ]
                                        ]
                                )
                                found
                            )
        ]

