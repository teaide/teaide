module Main exposing (main)

import Agent exposing (..)
import Bus exposing (AgentInfo, Worktree)
import Widget exposing (..)


main : Task String (List Worktree -> Widget ())
main =
    succeed view


view : List Worktree -> Widget msg
view worktrees =
    let
        waiting =
            worktrees
                |> List.filter (\w -> Maybe.map (\a -> a.state == NeedsYou) w.agent |> Maybe.withDefault False)
                |> List.length

        idle =
            worktrees
                |> List.filter (\w -> w.agent == Nothing)
                |> List.length

        dirty =
            worktrees |> List.filter .dirty |> List.length
    in
    panel ("Прогресс по ворктри (" ++ String.fromInt (List.length worktrees) ++ ")")
        (line
            [ stat "ждут" (String.fromInt waiting) (tone waiting)
            , stat "без агента" (String.fromInt idle) Muted
            , stat "грязные" (String.fromInt dirty) Normal
            ]
            :: (worktrees |> List.sortBy .branch |> List.map row)
        )


tone : Int -> Tone
tone waiting =
    if waiting > 0 then
        Attention

    else
        Widget.Ok


row : Worktree -> Widget msg
row w =
    let
        name =
            if w.dirty then
                w.branch ++ " *"

            else
                w.branch
    in
    case w.agent of
        Just a ->
            line [ text name, gauge a.step a.stepsTotal, status a.state, muted (describe a) ]

        Nothing ->
            line [ text name, muted "нет агента" ]


describe : AgentInfo -> String
describe a =
    a.name
        ++ " · шаг "
        ++ String.fromInt a.step
        ++ "/"
        ++ String.fromInt a.stepsTotal
        ++ (if a.idleSeconds > 60 then
                " · простаивает " ++ String.fromInt (a.idleSeconds // 60) ++ " мин"

            else
                ""
           )
