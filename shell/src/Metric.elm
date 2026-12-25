module Metric exposing (Change, Direction(..), Metric, Tone(..), parse)

{-| A number that matters now, as a line of a `metrics` fence writes it: `p95 latency | 760 ms | +18% worse vs last hour`.
-}


type Direction
    = Up
    | Down


{-| Whether the change is good news, when the line says.
-}
type Tone
    = Better
    | Worse
    | Untold


{-| How much the number moved, as it was written, without its sign.
-}
type alias Change =
    { direction : Direction, amount : String, tone : Tone }


type alias Metric =
    { label : String, value : String, unit : String, change : Maybe Change, note : String }


parse : String -> Maybe Metric
parse line =
    let
        numeric c =
            Char.isDigit c || String.contains (String.fromChar c) ".,-−+"

        measured written =
            let
                go taken rest =
                    case String.uncons rest of
                        Just ( c, left ) ->
                            if numeric c then
                                go (taken ++ String.fromChar c) left

                            else
                                ( taken, rest )

                        Nothing ->
                            ( taken, "" )
            in
            case go "" written of
                ( "", _ ) ->
                    ( written, "" )

                found ->
                    found

        moved word =
            let
                by direction =
                    if String.any Char.isDigit word then
                        Just ( direction, String.dropLeft 1 word )

                    else
                        Nothing
            in
            case String.left 1 word of
                "+" ->
                    by Up

                "-" ->
                    by Down

                "−" ->
                    by Down

                _ ->
                    Nothing

        noted note =
            case String.words note of
                word :: rest ->
                    case ( moved word, rest ) of
                        ( Just ( direction, amount ), "worse" :: more ) ->
                            ( Just { direction = direction, amount = amount, tone = Worse }, String.join " " more )

                        ( Just ( direction, amount ), "better" :: more ) ->
                            ( Just { direction = direction, amount = amount, tone = Better }, String.join " " more )

                        ( Just ( direction, amount ), more ) ->
                            ( Just { direction = direction, amount = amount, tone = Untold }, String.join " " more )

                        ( Nothing, _ ) ->
                            ( Nothing, note )

                [] ->
                    ( Nothing, "" )

        metric label written note =
            let
                ( value, unit ) =
                    measured written

                ( change, rest ) =
                    noted note
            in
            if label == "" || written == "" then
                Nothing

            else
                Just { label = label, value = value, unit = unit, change = change, note = rest }
    in
    case List.map String.trim (String.split "|" line) of
        [ label, written ] ->
            metric label written ""

        [ label, written, note ] ->
            metric label written note

        _ ->
            Nothing
