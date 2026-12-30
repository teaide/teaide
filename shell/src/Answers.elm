module Answers exposing (Answers, Refusal(..), chose, none, refused, sent, wait)

{-| The person's answers on their way to the core: a card that was answered shows so until the core settles it or refuses the answer.
-}


type Answers key
    = Answers (List { key : key, choice : Maybe String })


{-| Whose answer the core refused: the one it names, or any that waits when it names none.
-}
type Refusal key
    = One key
    | Whichever


none : Answers key
none =
    Answers []


sent : key -> Maybe String -> Answers key -> Answers key
sent key choice (Answers waiting) =
    Answers ({ key = key, choice = choice } :: waiting)


refused : Refusal key -> Answers key -> Answers key
refused refusal (Answers waiting) =
    case refusal of
        One key ->
            Answers (List.filter (\answer -> answer.key /= key) waiting)

        Whichever ->
            none


{-| Whether an answer to this waits, for a card that only needs to know that.
-}
wait : key -> Answers key -> Maybe key
wait key (Answers waiting) =
    Maybe.map .key (List.head (List.filter (\answer -> answer.key == key) waiting))


chose : key -> Answers key -> Maybe String
chose key (Answers waiting) =
    List.head (List.filterMap (\answer -> if answer.key == key then answer.choice else Nothing) waiting)
