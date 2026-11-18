module Debugging exposing (Breakpoint, Move(..), State(..), breakpoints, breakpointsSource, marks, move, state, stateSource)

{-| The debugger as the debug integration's feeds tell it, for the Code screen: where the program stands and the breakpoints.
-}

import Json.Decode as Decode
import Json.Encode as Encode
import Protocol exposing (Command(..))


{-| What the latest debug session is doing; a pause carries its counter, its place and its top frame.
-}
type State
    = Idle
    | Running Int
    | Stopped { session : Int, stop : Int, path : String, line : Int, frame : Int }


{-| A breakpoint and whether the adapter placed it.
-}
type alias Breakpoint =
    { path : String, line : Int, condition : Maybe String, state : String }


{-| A step the person asks of a session.
-}
type Move
    = Continue
    | StepOver
    | StepIn
    | StepOut
    | Pause
    | Stop


stateSource : String
stateSource =
    "mcp:debug/debug_state?{}"


breakpointsSource : String
breakpointsSource =
    "mcp:debug/debug_breakpoints?{}"


state : Decode.Value -> State
state value =
    let
        session =
            Decode.field "session" Decode.int
    in
    Result.withDefault Idle
        (Decode.decodeValue
            (Decode.field "state" Decode.string
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "running" ->
                                Decode.map Running session

                            "starting" ->
                                Decode.map Running session

                            "stopped" ->
                                Decode.map5 (\id stop path line frame -> Stopped { session = id, stop = stop, path = path, line = line, frame = frame })
                                    session
                                    (Decode.field "stop" Decode.int)
                                    (Decode.oneOf [ Decode.field "path" Decode.string, Decode.succeed "" ])
                                    (Decode.oneOf [ Decode.field "line" Decode.int, Decode.succeed 0 ])
                                    (Decode.oneOf [ Decode.field "frames" (Decode.index 0 (Decode.field "id" Decode.int)), Decode.succeed 0 ])

                            _ ->
                                Decode.succeed Idle
                    )
            )
            value
        )


breakpoints : Decode.Value -> List Breakpoint
breakpoints value =
    Result.withDefault []
        (Decode.decodeValue
            (Decode.field "breakpoints"
                (Decode.list
                    (Decode.map4 Breakpoint
                        (Decode.field "path" Decode.string)
                        (Decode.field "line" Decode.int)
                        (Decode.maybe (Decode.field "condition" Decode.string))
                        (Decode.oneOf [ Decode.field "state" Decode.string, Decode.succeed "pending" ])
                    )
                )
            )
            value
        )


{-| What one editor draws: the breakpoints of its file and, when the program stopped in it, the line and the frame to evaluate in.
-}
marks : String -> State -> List Breakpoint -> Encode.Value
marks path current all =
    Encode.object
        [ ( "breakpoints"
          , Encode.list
                (\breakpoint ->
                    Encode.object
                        (( "line", Encode.int breakpoint.line )
                            :: ( "state", Encode.string breakpoint.state )
                            :: Maybe.withDefault [] (Maybe.map (\condition -> [ ( "condition", Encode.string condition ) ]) breakpoint.condition)
                        )
                )
                (List.filter (\breakpoint -> breakpoint.path == path) all)
          )
        , ( "stopped"
          , case current of
                Stopped stopped ->
                    if stopped.path == path then
                        Encode.object [ ( "line", Encode.int stopped.line ), ( "frame", Encode.int stopped.frame ), ( "session", Encode.int stopped.session ) ]

                    else
                        Encode.null

                _ ->
                    Encode.null
          )
        ]


move : String -> Move -> State -> Maybe Command
move call step current =
    let
        session =
            case current of
                Idle ->
                    Nothing

                Running id ->
                    Just id

                Stopped stopped ->
                    Just stopped.session
    in
    Maybe.map
        (\id ->
            ToolCall
                { call = call
                , integration = "debug"
                , tool =
                    case step of
                        Continue ->
                            "debug_continue"

                        StepOver ->
                            "debug_step_over"

                        StepIn ->
                            "debug_step_in"

                        StepOut ->
                            "debug_step_out"

                        Pause ->
                            "debug_pause"

                        Stop ->
                            "debug_stop"
                , arguments = Encode.object [ ( "session", Encode.int id ) ]
                }
        )
        session
