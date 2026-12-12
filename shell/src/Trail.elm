module Trail exposing (Shown(..), Step(..), Trail, back, depth, go, now, start, step, swap)

{-| The editor surface's way back to the chat (board H4): what it shows now and, behind it, every view it came from, most recent first. Esc takes one step back, and a step back from the first view is the chat; File | Diff swaps the view in place. Pure Elm: the shell draws it in Surface, and the core's property tests interpret the same module.
-}


{-| What the surface shows: a changed file's diff in one staged change, or a file at a line.
-}
type Shown
    = DiffOf { diff : String, path : String }
    | FileAt { path : String, line : Int }


{-| The view shown now and the views behind it, most recent first.
-}
type Trail
    = Trail Shown (List Shown)


{-| Which way j and k move between the hunks of a diff.
-}
type Step
    = Down
    | Up


start : Shown -> Trail
start shown =
    Trail shown []


now : Trail -> Shown
now (Trail shown _) =
    shown


depth : Trail -> Int
depth (Trail _ before) =
    1 + List.length before


go : Shown -> Trail -> Trail
go shown (Trail current before) =
    if shown == current then
        Trail current before

    else
        Trail shown (current :: before)


swap : Shown -> Trail -> Trail
swap shown (Trail _ before) =
    Trail shown before


back : Trail -> Maybe Trail
back (Trail _ before) =
    case before of
        previous :: rest ->
            Just (Trail previous rest)

        [] ->
            Nothing


step : Step -> Int -> Int -> Int
step direction count at =
    clamp 0
        (max 0 (count - 1))
        (case direction of
            Down ->
                at + 1

            Up ->
                at - 1
        )
