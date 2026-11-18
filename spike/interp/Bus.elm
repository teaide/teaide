module Bus exposing (..)

import Widget exposing (State)


type alias AgentInfo =
    { name : String, state : State, step : Int, stepsTotal : Int, idleSeconds : Int }


type alias Worktree =
    { path : String, branch : String, dirty : Bool, agent : Maybe AgentInfo }
