module Ui.Answer exposing (Done(..), Kind(..), Line(..), Tone(..), bullets, callout, change, code, fileLink, heading, inlineCode, numbers, page, paragraph, picture, quote, rule, task, unlinked, webLink, widget)

{-| How an agent's answer reads in a chat (board G, rich answers): prose at the thread's size, and one family of blocks, a hairline frame with 8 px corners and a bar, for a table, code, a live widget and a suggested change.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, property)
import Html.Events
import Json.Encode as Encode
import Ui.Os


{-| How big a heading reads: a section's, or the ones inside it.
-}
type Kind
    = Section
    | Subsection
    | Minor


{-| A callout's status, as Carbon's inline notification has it.
-}
type Tone
    = Info
    | Warning


type Done
    = Todo
    | Done


{-| A line of a suggested change, with the part of it that differs from the line it stands against.
-}
type Line
    = Kept String
    | Added String (Maybe { from : Int, to : Int })
    | Removed String (Maybe { from : Int, to : Int })
    | Skipped


page : List (Html msg) -> Html msg
page blocks =
    Html.div [ class "w-markdown" ] blocks


paragraph : List (Html msg) -> Html msg
paragraph words =
    Html.p [] words


heading : Kind -> List (Html msg) -> Html msg
heading kind words =
    case kind of
        Section ->
            Html.h3 [ class "cds--type-heading-03" ] words

        Subsection ->
            Html.h4 [ class "cds--type-heading-02" ] words

        Minor ->
            Html.h5 [ class "cds--type-heading-01" ] words


bullets : List (List (Html msg)) -> Html msg
bullets items =
    Html.ul [] (List.map (Html.li []) items)


numbers : Int -> List (List (Html msg)) -> Html msg
numbers first items =
    Html.ol [ attribute "start" (String.fromInt first) ] (List.map (Html.li []) items)


task : Done -> List (Html msg) -> List (Html msg)
task done words =
    let
        ( glyph, state, spoken ) =
            case done of
                Done ->
                    ( "checkbox--checked", "done", "Done: " )

                Todo ->
                    ( "checkbox", "todo", "To do: " )
    in
    [ Html.div [ class "ra-task", attribute "data-task" state ]
        [ Ui.Os.glyph glyph, Html.div [] (Html.span [ class "cds--visually-hidden" ] [ Html.text spoken ] :: words) ]
    ]


quote : List (Html msg) -> Html msg
quote body =
    Html.blockquote [ class "ra-quote" ] body


callout : Tone -> String -> List (Html msg) -> Html msg
callout tone label body =
    let
        ( name, glyph ) =
            case tone of
                Info ->
                    ( "info", "information--filled/20" )

                Warning ->
                    ( "warning", "warning--alt--filled" )
    in
    Html.div [ class "ra-callout", attribute "data-tone" name, attribute "role" "note" ]
        (Html.span [ class "ra-callout-label" ] [ Ui.Os.glyph glyph, Html.text label ] :: body)


rule : Html msg
rule =
    Html.hr [ class "w-md-rule" ] []


inlineCode : String -> Html msg
inlineCode text =
    Html.code [ class "w-md-code" ] [ Html.text text ]


picture : String -> Html msg
picture alt =
    Html.span [ class "w-md-image" ] [ Html.text alt ]


unlinked : List (Html msg) -> Html msg
unlinked words =
    Html.span [ class "w-md-link" ] words


webLink : String -> List (Html msg) -> Html msg
webLink href words =
    Html.a [ class "cds--link cds--link--inline ra-link", attribute "href" href, attribute "target" "_blank", attribute "rel" "noopener noreferrer" ]
        (words ++ [ Ui.Os.glyph "launch" ])


fileLink : { path : String, line : Int, open : msg } -> List (Html msg) -> Html msg
fileLink file words =
    Html.button
        [ class "cds--link cds--link--inline ra-link ra-file"
        , attribute "type" "button"
        , attribute "data-file" (file.path ++ ":" ++ String.fromInt file.line)
        , Html.Events.onClick file.open
        ]
        words


coloured : { grammar : String, text : String, mark : Maybe { from : Int, to : Int } } -> Html msg
coloured spec =
    Html.node "x-code"
        [ property "doc"
            (Encode.object
                [ ( "grammar", Encode.string spec.grammar )
                , ( "text", Encode.string spec.text )
                , ( "from", Encode.int (Maybe.withDefault 0 (Maybe.map .from spec.mark)) )
                , ( "to", Encode.int (Maybe.withDefault 0 (Maybe.map .to spec.mark)) )
                ]
            )
        ]
        []


code : { label : String, grammar : String, text : String } -> Html msg
code block =
    Html.div [ class "ra-block ra-code" ]
        [ Html.div [ class "ra-head" ]
            [ Html.span [ class "ra-label" ] [ Html.text block.label ]
            , Html.button [ class "hs-ghost ra-copy", attribute "type" "button", attribute "data-copy" block.text, attribute "aria-label" "Copy the code" ]
                [ Ui.Os.glyph "copy", Html.span [ class "hs-copy-word" ] [ Html.text "Copy" ], Html.span [ class "hs-copied-word" ] [ Html.text "Copied" ] ]
            ]
        , Html.pre [ attribute "tabindex" "0", attribute "role" "region", attribute "aria-label" (block.label ++ " code") ]
            [ Html.code [] [ coloured { grammar = block.grammar, text = block.text, mark = Nothing } ] ]
        ]


change : { file : Maybe String, grammar : String, added : Int, removed : Int, lines : List Line, apply : Maybe msg } -> Html msg
change suggested =
    let
        lined count what =
            String.fromInt count
                ++ (if count == 1 then
                        " line "

                    else
                        " lines "
                   )
                ++ what

        row kind sign text mark =
            Html.li [ attribute "data-line" kind ]
                [ Html.span [ class "ra-sign" ] [ Html.text sign ], Html.code [] [ coloured { grammar = suggested.grammar, text = text, mark = mark } ] ]

        line each =
            case each of
                Kept text ->
                    row "kept" "" text Nothing

                Added text mark ->
                    row "added" "+" text mark

                Removed text mark ->
                    row "removed" "−" text mark

                Skipped ->
                    Html.li [ attribute "data-line" "skipped" ] [ Html.span [ class "ra-sign" ] [ Html.text "⋯" ] ]
    in
    Html.section [ class "ra-block ra-change", attribute "aria-label" ("Suggested change" ++ Maybe.withDefault "" (Maybe.map (\file -> " to " ++ file) suggested.file)) ]
        [ Html.div [ class "ra-head" ]
            ([ Ui.Os.glyph "code"
             , Html.span [ class "ra-label" ]
                (Html.strong [] [ Html.text "Suggested change" ]
                    :: Maybe.withDefault [] (Maybe.map (\file -> [ Html.text " · ", Html.span [ class "ra-path" ] [ Html.text file ] ]) suggested.file)
                )
             , Html.span [ class "ra-counts", attribute "role" "img", attribute "aria-label" (lined suggested.added "added" ++ ", " ++ lined suggested.removed "removed") ]
                [ Html.span [ class "ra-plus" ] [ Html.text ("+" ++ String.fromInt suggested.added) ]
                , Html.span [ class "ra-minus" ] [ Html.text ("−" ++ String.fromInt suggested.removed) ]
                ]
             ]
                ++ Maybe.withDefault [] (Maybe.map (\apply -> [ Html.button [ class "hs-secondary ra-apply", attribute "type" "button", Html.Events.onClick apply ] [ Html.text "Apply" ] ]) suggested.apply)
            )
        , Html.div [ class "ra-lines", attribute "tabindex" "0", attribute "role" "region", attribute "aria-label" "Lines of the suggested change" ]
            [ Html.ol [] (List.map line suggested.lines) ]
        ]


widget : { title : String, actions : List (Html msg), body : Html msg } -> Html msg
widget live =
    Html.section [ class "ch-widget-live", attribute "aria-label" (live.title ++ ", a live widget") ]
        [ Html.header [ class "ch-widget-header" ]
            (Html.span [] [ Html.strong [] [ Html.text live.title ], Html.text " · live widget" ] :: live.actions)
        , live.body
        ]
