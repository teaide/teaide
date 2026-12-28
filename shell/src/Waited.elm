module Waited exposing (Waited, lasted, none, seconds, ticked)

{-| How long the step a chat shows has run, on this computer's clock. The step's start is told on the clock of the computer the chat runs on, which may be behind or ahead of this one: how far apart they are is read off the steps seen to begin, and guessed for the step that was running already.
-}


{-| How far the other clock is ahead: guessed from a step that ran before it was seen, or measured on one seen to begin.
-}
type Ahead
    = Guessed Float
    | Measured Float


{-| The step being timed: the chat it is in, its start on the other clock, how far that clock is ahead, and the time here.
-}
type Waited
    = Waiting
    | Timing { chat : String, since : Float, ahead : Ahead, now : Float }


none : Waited
none =
    Waiting


ticked : { chat : String, since : Float, now : Float } -> Waited -> Waited
ticked seen waited =
    let
        apart =
            seen.since - seen.now

        timing ahead =
            Timing { chat = seen.chat, since = seen.since, ahead = ahead, now = seen.now }

        afresh =
            timing (Guessed (max 0 apart))
    in
    case waited of
        Waiting ->
            afresh

        Timing known ->
            if known.chat /= seen.chat then
                afresh

            else if known.since == seen.since then
                timing known.ahead

            else
                case known.ahead of
                    Guessed _ ->
                        timing (Measured apart)

                    Measured ahead ->
                        timing (Measured (max ahead apart))


seconds : { chat : String, since : Float } -> Waited -> Int
seconds shown waited =
    case waited of
        Waiting ->
            0

        Timing known ->
            if known.since == shown.since then
                lasted shown waited

            else
                0


{-| How long anything else that began in the timed chat has lasted, on the same two clocks.
-}
lasted : { chat : String, since : Float } -> Waited -> Int
lasted shown waited =
    case waited of
        Waiting ->
            0

        Timing known ->
            if known.chat == shown.chat then
                let
                    ahead =
                        case known.ahead of
                            Guessed guess ->
                                guess

                            Measured measured ->
                                measured
                in
                max 0 (floor (known.now + ahead - shown.since))

            else
                0
