module Skeleton exposing (Width(..), field, items, line, lines, rows, title)

{-| The blocks a screen's skeleton is made of while its code loads (`Html.Split`): Carbon's skeleton shapes, laid out by the screen in its own frame.
-}

import Html exposing (Html)
import Html.Attributes exposing (class)


{-| How much of its column a line of a skeleton takes.
-}
type Width
    = Quarter
    | Half
    | ThreeQuarters
    | Whole


widthClass : Width -> String
widthClass width =
    case width of
        Quarter ->
            "sk-quarter"

        Half ->
            "sk-half"

        ThreeQuarters ->
            "sk-three-quarters"

        Whole ->
            "sk-whole"


line : Width -> Html msg
line width =
    Html.p [ class ("cds--skeleton__text sk-line " ++ widthClass width) ] []


title : Width -> Html msg
title width =
    Html.p [ class ("cds--skeleton__text cds--skeleton__heading sk-line " ++ widthClass width) ] []


field : Html msg
field =
    Html.div [ class "sk-field" ] [ line Quarter, Html.div [ class "cds--skeleton__placeholder sk-box" ] [] ]


varied : Int -> Width
varied at =
    case modBy 3 at of
        0 ->
            Half

        1 ->
            ThreeQuarters

        _ ->
            Quarter


lines : Int -> Html msg
lines count =
    Html.div [ class "sk-lines" ] (List.map (\at -> line (varied at)) (List.range 0 (count - 1)))


rows : Int -> Html msg
rows count =
    Html.div [ class "sk-rows" ] (List.map (\at -> Html.div [ class "sk-row" ] [ line (varied at) ]) (List.range 0 (count - 1)))


items : Int -> Html msg
items count =
    Html.div [ class "sk-rows" ]
        (List.map
            (\at ->
                Html.div [ class "sk-item" ]
                    (if modBy 2 at == 0 then
                        [ line Half, line ThreeQuarters ]

                     else
                        [ line ThreeQuarters, line Quarter ]
                    )
            )
            (List.range 0 (count - 1))
        )
