module Patch exposing (view)

{-| A unified diff to review: hunks with old and new line numbers, added and removed lines on support colours, and review threads drawn under the line they belong to. Pressing a line number reports where to comment, "LEFT:n" for the old file and "RIGHT:n" for the new one.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class)
import Html.Events


{-| What a line of a hunk is.
-}
type Kind
    = Context
    | Added
    | Removed


view : { path : String, patch : String, threads : List { side : String, line : Int, body : Html msg }, onLine : String -> msg } -> Html msg
view review =
    let
        start header marker =
            String.split " " header
                |> List.filter (String.startsWith marker)
                |> List.head
                |> Maybe.andThen (\part -> String.dropLeft 1 part |> String.split "," |> List.head |> Maybe.andThen String.toInt)
                |> Maybe.withDefault 1

        threadsAt side number =
            List.filter (\thread -> thread.side == side && thread.line == number) review.threads

        threadRow thread =
            Html.tr [ class "w-patch-thread" ] [ Html.td [ attribute "colspan" "3" ] [ thread.body ] ]

        numberCell side number =
            Html.td [ class "w-patch-number" ]
                [ Html.button
                    [ class "w-patch-comment"
                    , attribute "type" "button"
                    , attribute "aria-label" ("Comment on line " ++ String.fromInt number)
                    , attribute "data-line" (side ++ ":" ++ String.fromInt number)
                    , Html.Events.onClick (review.onLine (side ++ ":" ++ String.fromInt number))
                    ]
                    [ Html.text (String.fromInt number) ]
                ]

        row kind old new text =
            let
                ( name, sign ) =
                    case kind of
                        Context ->
                            ( "w-patch-context", " " )

                        Added ->
                            ( "w-patch-added", "+" )

                        Removed ->
                            ( "w-patch-removed", "-" )

                cells =
                    case kind of
                        Removed ->
                            [ numberCell "LEFT" old, Html.td [ class "w-patch-number" ] [] ]

                        Added ->
                            [ Html.td [ class "w-patch-number" ] [], numberCell "RIGHT" new ]

                        Context ->
                            [ Html.td [ class "w-patch-number" ] [ Html.text (String.fromInt old) ], numberCell "RIGHT" new ]

                anchored =
                    case kind of
                        Removed ->
                            threadsAt "LEFT" old

                        _ ->
                            threadsAt "RIGHT" new
            in
            Html.tr [ class ("w-patch-line " ++ name) ] (cells ++ [ Html.td [ class "w-patch-code" ] [ Html.span [ class "w-patch-sign" ] [ Html.text sign ], Html.text text ] ])
                :: List.map threadRow anchored

        walk lines old new acc =
            case lines of
                [] ->
                    List.reverse acc

                line :: rest ->
                    if String.startsWith "@@" line then
                        walk rest (start line "-") (start line "+") ([ Html.tr [ class "w-patch-hunk" ] [ Html.td [ attribute "colspan" "3" ] [ Html.text line ] ] ] :: acc)

                    else if String.startsWith "+" line then
                        walk rest old (new + 1) (row Added old new (String.dropLeft 1 line) :: acc)

                    else if String.startsWith "-" line then
                        walk rest (old + 1) new (row Removed old new (String.dropLeft 1 line) :: acc)

                    else if String.startsWith "\\" line then
                        walk rest old new acc

                    else
                        walk rest (old + 1) (new + 1) (row Context old new (String.dropLeft 1 line) :: acc)
    in
    Html.div [ class "w-patch", attribute "data-path" review.path ]
        [ Html.table [ class "w-patch-table" ] [ Html.tbody [] (List.concat (walk (String.lines review.patch) 1 1 [])) ] ]
