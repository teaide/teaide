module Debugger exposing (main)

import DebugTools
import Dict exposing (Dict)
import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Terminal
import Widget
import Workspace


{-| What can be started: a project task run under the debugger, or a program file.
-}
type Launch
    = Task { name : String, command : String }
    | Program


{-| A debug session as debug_state names it.
-}
type alias Session =
    { id : Int, name : String, language : String }


{-| A frame of the paused thread.
-}
type alias Frame =
    { id : Int, name : String, path : String, line : Int, column : Int }


{-| Where and why the program paused; `stop` grows with every pause.
-}
type alias Halt =
    { stop : Int, reason : String, path : String, line : Int, frames : List Frame }


{-| What the debugger is doing.
-}
type Debuggee
    = Idle
    | Starting Session
    | Running Session
    | Stopped Session Halt
    | Ended Session (Maybe Int)


{-| A breakpoint and whether the adapter placed it.
-}
type alias Breakpoint =
    { path : String, line : Int, condition : Maybe String, state : String }


{-| A variable scope of a frame, with the reference that lists its variables.
-}
type alias Scope =
    { name : String, reference : Int }


{-| A variable; a reference above zero means it expands.
-}
type alias Variable =
    { name : String, value : String, kind : String, reference : Int }


{-| A watch expression and its value at the current pause.
-}
type Watched
    = Unknown
    | Evaluating
    | Value String
    | Failed String


type alias Watch =
    { expression : String, value : Watched }


{-| A line of the debug console: what the program printed, or an evaluation and its answer.
-}
type Entry
    = Printed { category : String, text : String }
    | Evaluated String Watched


{-| What the person asked the debugger to do.
-}
type Action
    = Start Launch
    | Continue
    | Pause
    | StepOver
    | StepIn
    | StepOut
    | Restart
    | Stop
    | Place String (List Breakpoint)


{-| The last action and how it ended.
-}
type Outcome
    = Quiet
    | Asking Action
    | Declined Action String


type alias Model =
    { tasks : Feed (List Launch)
    , launch : Launch
    , program : String
    , state : Feed Debuggee
    , seen : Int
    , frame : Maybe Int
    , scopes : Feed (List Scope)
    , opened : List Int
    , variables : Dict Int (Feed (List Variable))
    , watches : List Watch
    , breakpoints : Feed (List Breakpoint)
    , output : Feed (List Entry)
    , answers : List Entry
    , source : Feed String
    , outcome : Outcome
    }


type Msg
    = GotTasks Decode.Value
    | GotState Decode.Value
    | GotBreakpoints Decode.Value
    | GotOutput Decode.Value
    | GotScopes Decode.Value
    | GotVariables Int Decode.Value
    | GotSource Decode.Value
    | PickLaunch String
    | SetProgram String
    | PickFrame Int
    | Open String
    | AddWatch String
    | RemoveWatch String
    | Watched String (Result String Decode.Value)
    | Evaluate String
    | Answered String (Result String Decode.Value)
    | AddBreakpoint String
    | RemoveBreakpoint Breakpoint
    | Run Action
    | Ran Action (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { tasks = Waiting
              , launch = Program
              , program = ""
              , state = Waiting
              , seen = 0
              , frame = Nothing
              , scopes = Waiting
              , opened = []
              , variables = Dict.empty
              , watches = []
              , breakpoints = Waiting
              , output = Waiting
              , answers = []
              , source = Waiting
              , outcome = Quiet
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


paused : Model -> Maybe ( Session, Halt )
paused model =
    case model.state of
        Ready (Stopped current pause) ->
            Just ( current, pause )

        _ ->
            Nothing


selected : Model -> Maybe ( Session, Frame )
selected model =
    paused model
        |> Maybe.andThen
            (\( current, pause ) ->
                case List.filter (\frame -> Just frame.id == model.frame) pause.frames of
                    frame :: _ ->
                        Just ( current, frame )

                    [] ->
                        List.head pause.frames |> Maybe.map (\frame -> ( current, frame ))
            )


projectPath : String -> Maybe String
projectPath path =
    if path == "" || String.startsWith "/" path || String.startsWith "<" path then
        Nothing

    else
        Just path


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        frameSubs =
            case selected model of
                Just ( current, frame ) ->
                    DebugTools.debugScopesFeed (Encode.object [ ( "session", Encode.int current.id ), ( "frame", Encode.int frame.id ) ]) GotScopes
                        :: List.map
                            (\reference ->
                                DebugTools.debugVariablesFeed (Encode.object [ ( "session", Encode.int current.id ), ( "reference", Encode.int reference ) ]) (GotVariables reference)
                            )
                            (expanded model)
                        ++ (projectPath frame.path
                                |> Maybe.map (\path -> [ Workspace.readFileFeed (Encode.object [ ( "path", Encode.string path ) ]) GotSource ])
                                |> Maybe.withDefault []
                           )

                Nothing ->
                    []
    in
    Sub.batch
        ([ Terminal.listTasksFeed (Encode.object []) GotTasks
         , DebugTools.debugStateFeed (Encode.object []) GotState
         , DebugTools.debugBreakpointsFeed (Encode.object []) GotBreakpoints
         , DebugTools.debugOutputFeed (Encode.object [ ( "tail", Encode.int 200 ) ]) GotOutput
         ]
            ++ frameSubs
        )


expanded : Model -> List Int
expanded model =
    case model.scopes of
        Ready (first :: _) ->
            first.reference :: List.filter (\reference -> reference /= first.reference) model.opened

        _ ->
            model.opened


evaluation : Result String Decode.Value -> Watched
evaluation result =
    case result of
        Ok value ->
            case Decode.decodeValue (Decode.field "result" Decode.string) value of
                Ok text ->
                    Value text

                Err _ ->
                    Failed (Encode.encode 0 value)

        Err why ->
            Failed why


reevaluate : Model -> List Watch -> Cmd Msg
reevaluate model watches =
    case selected model of
        Just ( current, frame ) ->
            Cmd.batch
                (List.map
                    (\watch ->
                        Live.attempt (Watched watch.expression)
                            (DebugTools.debugEvaluate
                                (Encode.object [ ( "session", Encode.int current.id ), ( "frame", Encode.int frame.id ), ( "expression", Encode.string watch.expression ) ])
                            )
                    )
                    watches
                )

        Nothing ->
            Cmd.none


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotTasks value ->
            let
                task =
                    Decode.map3
                        (\name command source ->
                            if source == "package.json" then
                                Just (Task { name = name, command = command })

                            else
                                Nothing
                        )
                        (Decode.field "name" Decode.string)
                        (Decode.field "command" Decode.string)
                        (Decode.field "source" Decode.string)

                tasks =
                    Feed.decode (Decode.field "tasks" (Decode.map (List.filterMap identity) (Decode.list task))) value
            in
            ( { model
                | tasks = tasks
                , launch =
                    case ( model.launch, tasks ) of
                        ( Program, Ready (first :: _) ) ->
                            if model.program == "" then
                                first

                            else
                                Program

                        _ ->
                            model.launch
              }
            , Cmd.none
            )

        GotState value ->
            let
                current =
                    Decode.map3 Session (Decode.field "session" Decode.int) (Decode.field "name" Decode.string) (Decode.field "language" Decode.string)

                frame =
                    Decode.map5 Frame
                        (Decode.field "id" Decode.int)
                        (Decode.field "name" Decode.string)
                        (Decode.field "path" Decode.string)
                        (Decode.field "line" Decode.int)
                        (Decode.field "column" Decode.int)

                halt =
                    Decode.map5 Halt
                        (Decode.field "stop" Decode.int)
                        (Decode.field "reason" Decode.string)
                        (Decode.oneOf [ Decode.field "path" Decode.string, Decode.succeed "" ])
                        (Decode.oneOf [ Decode.field "line" Decode.int, Decode.succeed 0 ])
                        (Decode.field "frames" (Decode.list frame))

                debuggee =
                    Decode.field "state" Decode.string
                        |> Decode.andThen
                            (\tag ->
                                case tag of
                                    "idle" ->
                                        Decode.succeed Idle

                                    "starting" ->
                                        Decode.map Starting current

                                    "running" ->
                                        Decode.map Running current

                                    "stopped" ->
                                        Decode.map2 Stopped current halt

                                    "ended" ->
                                        Decode.map2 Ended current (Decode.maybe (Decode.field "exitCode" Decode.int))

                                    _ ->
                                        Decode.fail tag
                            )

                state =
                    Feed.decode debuggee value

                fresh =
                    { model | state = state }
            in
            case state of
                Ready (Stopped _ pause) ->
                    if pause.stop /= model.seen then
                        let
                            next =
                                { fresh | seen = pause.stop, frame = Nothing, scopes = Waiting, opened = [], variables = Dict.empty, source = Waiting }
                        in
                        ( { next | watches = List.map (\watch -> { watch | value = Evaluating }) model.watches }, reevaluate next model.watches )

                    else
                        ( fresh, Cmd.none )

                Ready _ ->
                    ( { fresh | watches = List.map (\watch -> { watch | value = Unknown }) model.watches }, Cmd.none )

                _ ->
                    ( fresh, Cmd.none )

        GotBreakpoints value ->
            let
                breakpoint =
                    Decode.map4 Breakpoint
                        (Decode.field "path" Decode.string)
                        (Decode.field "line" Decode.int)
                        (Decode.maybe (Decode.field "condition" Decode.string))
                        (Decode.field "state" Decode.string)
            in
            ( { model | breakpoints = Feed.decode (Decode.field "breakpoints" (Decode.list breakpoint)) value }, Cmd.none )

        GotOutput value ->
            let
                line =
                    Decode.map2 (\category text -> Printed { category = category, text = text }) (Decode.field "category" Decode.string) (Decode.field "text" Decode.string)
            in
            case Decode.decodeValue (Decode.field "error" (Decode.field "code" Decode.string)) value of
                Ok "no_session" ->
                    ( { model | output = Ready [] }, Cmd.none )

                _ ->
                    ( { model | output = Feed.decode (Decode.field "lines" (Decode.list line)) value }, Cmd.none )

        GotScopes value ->
            let
                scope =
                    Decode.map2 Scope (Decode.field "name" Decode.string) (Decode.field "reference" Decode.int)
            in
            ( { model | scopes = Feed.decode (Decode.field "scopes" (Decode.list scope)) value }, Cmd.none )

        GotVariables reference value ->
            let
                variable =
                    Decode.map4 Variable
                        (Decode.field "name" Decode.string)
                        (Decode.field "value" Decode.string)
                        (Decode.field "type" Decode.string)
                        (Decode.oneOf [ Decode.field "reference" Decode.int, Decode.succeed 0 ])
            in
            ( { model | variables = Dict.insert reference (Feed.decode (Decode.field "variables" (Decode.list variable)) value) model.variables }, Cmd.none )

        GotSource value ->
            ( { model | source = Feed.decode (Decode.field "text" Decode.string) value }, Cmd.none )

        PickLaunch name ->
            let
                chosen =
                    Feed.withDefault [] model.tasks
                        |> List.filter
                            (\launch ->
                                case launch of
                                    Task task ->
                                        task.name == name

                                    Program ->
                                        False
                            )
                        |> List.head
                        |> Maybe.withDefault Program
            in
            ( { model | launch = chosen }, Cmd.none )

        SetProgram path ->
            ( { model | program = String.trim path, launch = Program }, Cmd.none )

        PickFrame id ->
            let
                next =
                    { model | frame = Just id, scopes = Waiting, opened = [], variables = Dict.empty, source = Waiting }
            in
            ( { next | watches = List.map (\watch -> { watch | value = Evaluating }) model.watches }, reevaluate next model.watches )

        Open id ->
            case String.toInt id of
                Just reference ->
                    if reference > 0 && not (List.member reference model.opened) then
                        ( { model | opened = model.opened ++ [ reference ] }, Cmd.none )

                    else
                        ( model, Cmd.none )

                Nothing ->
                    ( model, Cmd.none )

        AddWatch text ->
            let
                expression =
                    String.trim text
            in
            if expression == "" || List.any (\watch -> watch.expression == expression) model.watches then
                ( model, Cmd.none )

            else
                let
                    watch =
                        { expression = expression, value = Evaluating }
                in
                case selected model of
                    Just _ ->
                        ( { model | watches = model.watches ++ [ watch ] }, reevaluate model [ watch ] )

                    Nothing ->
                        ( { model | watches = model.watches ++ [ { watch | value = Unknown } ] }, Cmd.none )

        RemoveWatch expression ->
            ( { model | watches = List.filter (\watch -> watch.expression /= expression) model.watches }, Cmd.none )

        Watched expression result ->
            ( { model
                | watches =
                    List.map
                        (\watch ->
                            if watch.expression == expression then
                                { watch | value = evaluation result }

                            else
                                watch
                        )
                        model.watches
              }
            , Cmd.none
            )

        Evaluate text ->
            let
                expression =
                    String.trim text

                frame =
                    selected model |> Maybe.map (\( _, found ) -> [ ( "frame", Encode.int found.id ) ]) |> Maybe.withDefault []
            in
            if expression == "" then
                ( model, Cmd.none )

            else
                ( { model | answers = model.answers ++ [ Evaluated expression Evaluating ] }
                , Live.attempt (Answered expression) (DebugTools.debugEvaluate (Encode.object (( "expression", Encode.string expression ) :: frame)))
                )

        Answered expression result ->
            ( { model
                | answers =
                    List.map
                        (\entry ->
                            case entry of
                                Evaluated asked Evaluating ->
                                    if asked == expression then
                                        Evaluated asked (evaluation result)

                                    else
                                        entry

                                _ ->
                                    entry
                        )
                        model.answers
              }
            , Cmd.none
            )

        AddBreakpoint text ->
            case List.reverse (String.split ":" (String.trim text)) of
                line :: rest ->
                    case ( String.toInt (String.trim line), String.join ":" (List.reverse rest) ) of
                        ( Just number, path ) ->
                            if path == "" then
                                ( model, Cmd.none )

                            else
                                let
                                    existing =
                                        Feed.withDefault [] model.breakpoints |> List.filter (\breakpoint -> breakpoint.path == path && breakpoint.line /= number)
                                in
                                update (Run (Place path (existing ++ [ { path = path, line = number, condition = Nothing, state = "pending" } ]))) model

                        ( Nothing, _ ) ->
                            ( model, Cmd.none )

                [] ->
                    ( model, Cmd.none )

        RemoveBreakpoint gone ->
            update
                (Run
                    (Place gone.path
                        (Feed.withDefault [] model.breakpoints |> List.filter (\breakpoint -> breakpoint.path == gone.path && breakpoint.line /= gone.line))
                    )
                )
                model

        Run action ->
            let
                current =
                    case model.state of
                        Ready (Starting found) ->
                            [ ( "session", Encode.int found.id ) ]

                        Ready (Running found) ->
                            [ ( "session", Encode.int found.id ) ]

                        Ready (Stopped found _) ->
                            [ ( "session", Encode.int found.id ) ]

                        Ready (Ended found _) ->
                            [ ( "session", Encode.int found.id ) ]

                        _ ->
                            []

                stepping =
                    Encode.object current
            in
            ( { model | outcome = Asking action }
            , Live.attempt (Ran action)
                (case action of
                    Start (Task task) ->
                        DebugTools.debugLaunch (Encode.object [ ( "name", Encode.string task.name ), ( "command", Encode.string task.command ), ( "language", Encode.string "node" ) ])

                    Start Program ->
                        DebugTools.debugLaunch (Encode.object [ ( "program", Encode.string model.program ) ])

                    Continue ->
                        DebugTools.debugContinue stepping

                    Pause ->
                        DebugTools.debugPause stepping

                    StepOver ->
                        DebugTools.debugStepOver stepping

                    StepIn ->
                        DebugTools.debugStepIn stepping

                    StepOut ->
                        DebugTools.debugStepOut stepping

                    Restart ->
                        DebugTools.debugRestart stepping

                    Stop ->
                        DebugTools.debugStop stepping

                    Place path breakpoints ->
                        DebugTools.debugSetBreakpoints
                            (Encode.object
                                [ ( "path", Encode.string path )
                                , ( "lines"
                                  , Encode.list
                                        (\breakpoint ->
                                            Encode.object
                                                (( "line", Encode.int breakpoint.line )
                                                    :: (breakpoint.condition |> Maybe.map (\condition -> [ ( "condition", Encode.string condition ) ]) |> Maybe.withDefault [])
                                                )
                                        )
                                        breakpoints
                                  )
                                ]
                            )
                )
            )

        Ran (Start _) (Ok _) ->
            ( { model | outcome = Quiet, seen = 0 }, Cmd.none )

        Ran Restart (Ok _) ->
            ( { model | outcome = Quiet, seen = 0 }, Cmd.none )

        Ran _ (Ok _) ->
            ( { model | outcome = Quiet }, Cmd.none )

        Ran action (Err why) ->
            ( { model | outcome = Declined action why }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        described action =
            case action of
                Start (Task task) ->
                    "Start " ++ task.name

                Start Program ->
                    "Start " ++ model.program

                Continue ->
                    "Continue"

                Pause ->
                    "Pause"

                StepOver ->
                    "Step over"

                StepIn ->
                    "Step into"

                StepOut ->
                    "Step out"

                Restart ->
                    "Restart"

                Stop ->
                    "Stop"

                Place path _ ->
                    "Breakpoints in " ++ path

        outcome =
            case model.outcome of
                Quiet ->
                    []

                Asking action ->
                    [ Widget.loading Widget.Active (described action) ]

                Declined action why ->
                    [ Widget.notification Widget.Error (described action) why ]

        broken title feed =
            case feed of
                Refused error ->
                    Widget.notification Widget.Error title (Encode.encode 0 error)

                Garbled report ->
                    Widget.notification Widget.Error title report

                _ ->
                    Widget.skeleton 2

        launchName launch =
            case launch of
                Task task ->
                    task.name

                Program ->
                    "Program…"

        launcher =
            let
                options =
                    Feed.withDefault [] model.tasks ++ [ Program ]
            in
            Widget.column
                ([ Widget.select "Launch" (List.map launchName options) (launchName model.launch) PickLaunch ]
                    ++ (case model.launch of
                            Program ->
                                [ Widget.field
                                    (if model.program == "" then
                                        "Program, e.g. src/index.js, app.py, main.bc"

                                     else
                                        model.program
                                    )
                                    SetProgram
                                ]

                            Task task ->
                                [ Widget.code task.command ]
                       )
                )

        start =
            case ( model.launch, model.program ) of
                ( Program, "" ) ->
                    []

                ( launch, _ ) ->
                    [ Widget.button ("Start " ++ launchName launch) (Run (Start launch)) ]

        toolbar =
            case model.state of
                Ready (Stopped _ _) ->
                    [ Widget.button "Continue" (Run Continue)
                    , Widget.tonedButton Widget.Normal "Step over" (Run StepOver)
                    , Widget.tonedButton Widget.Normal "Step into" (Run StepIn)
                    , Widget.tonedButton Widget.Normal "Step out" (Run StepOut)
                    , Widget.tonedButton Widget.Normal "Restart" (Run Restart)
                    , Widget.tonedButton Widget.Danger "Stop" (Run Stop)
                    ]

                Ready (Running _) ->
                    [ Widget.tonedButton Widget.Normal "Pause" (Run Pause), Widget.tonedButton Widget.Normal "Restart" (Run Restart), Widget.tonedButton Widget.Danger "Stop" (Run Stop) ]

                Ready (Starting _) ->
                    [ Widget.tonedButton Widget.Danger "Stop" (Run Stop) ]

                _ ->
                    start

        subtitle =
            case model.state of
                Ready Idle ->
                    "No session yet: pick what to launch and start it"

                Ready (Starting current) ->
                    current.name ++ " · starting"

                Ready (Running current) ->
                    current.name ++ " · running"

                Ready (Stopped current pause) ->
                    current.name ++ " · paused on " ++ pause.reason ++ " at " ++ pause.path ++ ":" ++ String.fromInt pause.line

                Ready (Ended current code) ->
                    current.name ++ " · ended" ++ (code |> Maybe.map (\exit -> " with code " ++ String.fromInt exit) |> Maybe.withDefault "")

                _ ->
                    "Run and Debug"

        stack =
            case paused model of
                Just ( _, pause ) ->
                    let
                        current =
                            selected model |> Maybe.map (\( _, frame ) -> frame.id)
                    in
                    Widget.structuredList [ "Frame", "Where" ]
                        (List.map
                            (\frame ->
                                [ if Just frame.id == current then
                                    Widget.toned Widget.Accent ("▶ " ++ frame.name)

                                  else
                                    Widget.link frame.name (PickFrame frame.id)
                                , Widget.muted (frame.path ++ ":" ++ String.fromInt frame.line)
                                ]
                            )
                            pause.frames
                        )

                Nothing ->
                    Widget.muted "The call stack shows when the program pauses"

        children reference =
            case Dict.get reference model.variables of
                Just (Ready variables) ->
                    List.map
                        (\variable ->
                            let
                                label =
                                    variable.name ++ " = " ++ variable.value ++ (if variable.kind == "" then "" else "  : " ++ variable.kind)
                            in
                            if variable.reference > 0 then
                                Widget.branch (String.fromInt variable.reference) label (children variable.reference)

                            else
                                Widget.branch ("v" ++ String.fromInt reference ++ "-" ++ variable.name) label []
                        )
                        variables

                Just (Refused _) ->
                    [ Widget.branch ("gone-" ++ String.fromInt reference) "Not available any more" [] ]

                _ ->
                    if List.member reference (expanded model) then
                        [ Widget.branch ("loading-" ++ String.fromInt reference) "Loading…" [] ]

                    else
                        [ Widget.branch ("more-" ++ String.fromInt reference) "…" [] ]

        variables =
            case ( paused model, model.scopes ) of
                ( Just _, Ready (first :: rest) ) ->
                    Widget.tree first.name
                        (children first.reference ++ List.map (\scope -> Widget.branch (String.fromInt scope.reference) scope.name (children scope.reference)) rest)
                        Open

                ( Just _, Ready [] ) ->
                    Widget.muted "No variables in this frame"

                ( Just _, Waiting ) ->
                    Widget.skeleton 3

                ( Just _, other ) ->
                    broken "Could not read the scopes" other

                ( Nothing, _ ) ->
                    Widget.muted "Variables show when the program pauses"

        watchValue watched =
            case watched of
                Unknown ->
                    Widget.muted "not paused"

                Evaluating ->
                    Widget.loading Widget.Active ""

                Value text ->
                    Widget.code text

                Failed why ->
                    Widget.toned Widget.Danger why

        watch =
            Widget.column
                [ Widget.structuredList []
                    (List.map (\item -> [ Widget.text item.expression, watchValue item.value, Widget.link "Remove" (RemoveWatch item.expression) ]) model.watches)
                , Widget.field "Add an expression to watch" AddWatch
                ]

        breakpoints =
            Widget.column
                [ case model.breakpoints of
                    Ready [] ->
                        Widget.muted "No breakpoints"

                    Ready all ->
                        Widget.structuredList []
                            (List.map
                                (\breakpoint ->
                                    [ Widget.text (breakpoint.path ++ ":" ++ String.fromInt breakpoint.line)
                                    , Widget.tag
                                        (case breakpoint.state of
                                            "bound" ->
                                                Widget.Green

                                            "unbound" ->
                                                Widget.Red

                                            _ ->
                                                Widget.Gray
                                        )
                                        breakpoint.state
                                    , breakpoint.condition |> Maybe.map Widget.code |> Maybe.withDefault Widget.none
                                    , Widget.link "Remove" (RemoveBreakpoint breakpoint)
                                    ]
                                )
                                all
                            )

                    other ->
                        broken "Could not list the breakpoints" other
                , Widget.field "Add a breakpoint: path:line, e.g. src/app.js:12" AddBreakpoint
                ]

        source =
            case selected model of
                Just ( _, frame ) ->
                    case ( projectPath frame.path, model.source ) of
                        ( Just path, Ready text ) ->
                            let
                                first =
                                    max 1 (frame.line - 7)

                                width =
                                    String.length (String.fromInt (frame.line + 7))

                                numbered index content =
                                    let
                                        number =
                                            first + index

                                        mark =
                                            if number == frame.line then
                                                "→ "

                                            else
                                                "  "
                                    in
                                    mark ++ String.padLeft width ' ' (String.fromInt number) ++ "  " ++ content
                            in
                            Widget.column
                                [ Widget.line [ Widget.label path, Widget.tag Widget.Blue ("line " ++ String.fromInt frame.line) ]
                                , Widget.code (String.join "\n" (List.indexedMap numbered (List.take 15 (List.drop (first - 1) (String.lines text)))))
                                ]

                        ( Just _, Waiting ) ->
                            Widget.skeleton 6

                        ( Just path, other ) ->
                            broken ("Could not read " ++ path) other

                        ( Nothing, _ ) ->
                            Widget.notification Widget.Info "Source outside the project" (frame.path ++ ":" ++ String.fromInt frame.line)

                Nothing ->
                    case model.state of
                        Ready (Running current) ->
                            Widget.loading Widget.Active (current.name ++ " is running")

                        _ ->
                            Widget.emptyState Widget.NoData "Not paused" "Set a breakpoint, then start the program. When it pauses, its current line shows here." []

        printed entry =
            case entry of
                Printed line ->
                    [ case line.category of
                        "stderr" ->
                            Widget.toned Widget.Danger line.text

                        "console" ->
                            Widget.muted line.text

                        "important" ->
                            Widget.toned Widget.Attention line.text

                        _ ->
                            Widget.text line.text
                    ]

                Evaluated expression answer ->
                    [ Widget.code ("> " ++ expression), watchValue answer ]

        console =
            Widget.column
                [ case model.output of
                    Ready lines ->
                        case lines ++ model.answers of
                            [] ->
                                Widget.muted "Nothing printed yet"

                            entries ->
                                Widget.column (List.concatMap printed entries)

                    Waiting ->
                        Widget.skeleton 3

                    other ->
                        broken "Could not read the output" other
                , Widget.field "Evaluate an expression" Evaluate
                ]

        stateTag =
            case model.state of
                Ready (Stopped _ _) ->
                    [ Widget.tag Widget.Magenta "paused" ]

                Ready (Running _) ->
                    [ Widget.tag Widget.Blue "running" ]

                Ready (Starting _) ->
                    [ Widget.tag Widget.Cyan "starting" ]

                Ready (Ended _ _) ->
                    [ Widget.tag Widget.Gray "ended" ]

                Ready Idle ->
                    []

                _ ->
                    []

        stateBody =
            case model.state of
                Refused _ ->
                    [ broken "Could not read the debugger state" model.state ]

                Garbled _ ->
                    [ broken "Could not read the debugger state" model.state ]

                _ ->
                    []
    in
    Widget.screen "Debug"
        (Widget.page
            { title = "Run and Debug"
            , subtitle = subtitle
            , actions = toolbar
            , body =
                Widget.column
                    (outcome
                        ++ stateBody
                        ++ [ Widget.grid
                                [ ( 6
                                  , Widget.column
                                        [ Widget.line stateTag
                                        , launcher
                                        , Widget.panel "Call stack" [ stack ]
                                        , Widget.panel "Variables" [ variables ]
                                        , Widget.panel "Watch" [ watch ]
                                        , Widget.panel "Breakpoints" [ breakpoints ]
                                        ]
                                  )
                                , ( 10, Widget.column [ Widget.panel "Current line" [ source ], Widget.panel "Debug console" [ console ] ] )
                                ]
                           ]
                    )
            }
        )
