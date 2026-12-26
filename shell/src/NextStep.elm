module NextStep exposing (Choice(..), parse, request)

{-| What the person can do right after an answer, from a fixed set an `actions` fence picks from: `apply`, `run tests` and `open path:line`. Anything else in the fence is not a step, and each kind stands once, so there are never more than three.
-}

import Place exposing (Place)


type Choice
    = Apply
    | RunTests
    | Open Place


parse : Maybe String -> List String -> List Choice
parse root lines =
    let
        choice line =
            case String.words line of
                [ "apply" ] ->
                    Just Apply

                [ "run", "tests" ] ->
                    Just RunTests

                [ "open", name ] ->
                    Maybe.map Open (List.head (List.filterMap (Place.linked root) [ name, name ++ ":1" ]))

                _ ->
                    Nothing

        alike one other =
            case ( one, other ) of
                ( Apply, Apply ) ->
                    True

                ( RunTests, RunTests ) ->
                    True

                ( Open _, Open _ ) ->
                    True

                _ ->
                    False
    in
    List.foldl
        (\each found ->
            if List.any (alike each) found then
                found

            else
                found ++ [ each ]
        )
        []
        (List.filterMap choice lines)


request : Choice -> Maybe String
request step =
    case step of
        Apply ->
            Just "Make the change you described."

        RunTests ->
            Just "Run the tests."

        Open _ ->
            Nothing
