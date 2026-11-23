module Rules exposing (Seen, Trigger(..), fired, unseen)

{-| The workspace program's rules fire on edges, never on levels (docs/os.md §2.3): a rule runs once when its trigger happens (the desktop came up for the person, the person entered a named layout) and never again while that stays so, however often the desktop is drawn again or reloaded, so a rule never fights the person who moved what it placed. The compositor tells this module the layout it shows each time it looks; it answers what to run. Pure Elm on lists only: the shell compiles it, and the core's property tests interpret the same module.
-}


{-| What a rule waits for; a change staged for review is the compositor's to watch, once per change, not this module's.
-}
type Trigger
    = Started
    | Entered String
    | ChangeStaged


{-| What the compositor saw last: nothing yet, or the person in a layout.
-}
type Seen
    = Unseen
    | Seen String


unseen : Seen
unseen =
    Unseen


fired : String -> List ( Trigger, run ) -> Seen -> ( Seen, List run )
fired layout rules seen =
    let
        runs trigger =
            List.filterMap
                (\( on, run ) ->
                    if on == trigger then
                        Just run

                    else
                        Nothing
                )
                rules
    in
    case seen of
        Unseen ->
            ( Seen layout, runs Started ++ runs (Entered layout) )

        Seen before ->
            if before == layout then
                ( seen, [] )

            else
                ( Seen layout, runs (Entered layout) )
