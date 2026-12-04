module Aim exposing (Aim(..), Next(..), next)

{-| Where a goal's words go from a composer: what the person chose, and what that choice is on the board now.
-}

import Protocol exposing (GoalId)


{-| What the person chose: a new goal (Start a goal, New chat), or a follow-up to one goal they picked.
-}
type Aim
    = Fresh
    | Following GoalId


{-| Where the words go: a new goal, or a follow-up to a goal that is on the board, with its words for the composer to show.
-}
type Next
    = FollowUp { goal : GoalId, text : String }
    | FreshGoal


next : Aim -> List { a | id : GoalId, text : String } -> Next
next aim goals =
    case aim of
        Fresh ->
            FreshGoal

        Following goal ->
            List.filter (\found -> found.id == goal) goals
                |> List.head
                |> Maybe.map (\found -> FollowUp { goal = found.id, text = found.text })
                |> Maybe.withDefault FreshGoal
