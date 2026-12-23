module Markdown exposing (Reading, applicable, view, widgets)

{-| GitHub-flavoured Markdown (`Document`) drawn as an answer reads (`Ui.Answer`): headings, paragraphs, lists with task boxes, callouts, quotes, tables, code with its language and Copy, a `suggestion` or `diff` fence as a suggested change, a `widget Name` fence as that widget, live, when the caller can, inline code, places in the project and links.
-}

import Document exposing (Block(..), Box(..), Cell(..), Level(..), Notice(..), Side(..), Span(..))
import Html exposing (Html)
import Language
import Place exposing (Place)
import Suggestion exposing (Closure(..))
import Ui.Answer
import Ui.DataTable
import Web


{-| What the reader's host can do with an answer: the checkout's folder, the drawing of a widget by name, opening a file, and starting an agent on a suggested change.
-}
type alias Reading msg =
    { root : Maybe String
    , widget : String -> Maybe (Html msg)
    , file : Place -> Maybe msg
    , apply : String -> Maybe msg
    }


{-| The widgets a document's `widget Name` fences name, in order, each once.
-}
widgets : String -> List String
widgets source =
    if String.contains "```widget" source then
        List.foldl
            (\line found ->
                case String.words (String.trim line) of
                    "```widget" :: name :: _ ->
                        if List.member name found then
                            found

                        else
                            found ++ [ name ]

                    _ ->
                        found
            )
            []
            (String.lines source)

    else
        []


applicable : Reading msg -> String -> List msg
applicable reading source =
    let
        within block =
            case block of
                Suggested suggestion ->
                    List.filterMap identity [ Maybe.andThen reading.apply (Suggestion.request suggestion) ]

                Quote inner ->
                    List.concatMap within inner

                Callout _ inner ->
                    List.concatMap within inner

                Bullets items ->
                    List.concatMap (.nested >> List.concatMap within) items

                Numbers _ items ->
                    List.concatMap (.nested >> List.concatMap within) items

                _ ->
                    []
    in
    List.concatMap within (Document.parse reading.root source)


view : Reading msg -> String -> Html msg
view reading source =
    let
        inline spans =
            List.map span spans

        span each =
            case each of
                Words text ->
                    Html.text text

                Code text ->
                    Ui.Answer.inlineCode text

                Strong inside ->
                    Html.strong [] (inline inside)

                Emphasis inside ->
                    Html.em [] (inline inside)

                Struck inside ->
                    Html.del [] (inline inside)

                Link address inside ->
                    Ui.Answer.webLink (Web.href address) (inline inside)

                File place inside ->
                    let
                        at =
                            Place.view place
                    in
                    Maybe.withDefault (Ui.Answer.inlineCode (spoken inside))
                        (Maybe.map (\open -> Ui.Answer.fileLink { path = at.path, line = at.line, open = open } (inline inside)) (reading.file place))

                Unlinked inside ->
                    Ui.Answer.unlinked (inline inside)

                Picture alt ->
                    Ui.Answer.picture alt

                Break ->
                    Html.br [] []

        spoken inside =
            String.concat
                (List.map
                    (\each ->
                        case each of
                            Words text ->
                                text

                            Code text ->
                                text

                            Strong within ->
                                spoken within

                            Emphasis within ->
                                spoken within

                            Struck within ->
                                spoken within

                            Link _ within ->
                                spoken within

                            File _ within ->
                                spoken within

                            Unlinked within ->
                                spoken within

                            Picture alt ->
                                alt

                            Break ->
                                " "
                    )
                    inside
                )

        item each =
            let
                words =
                    inline each.spans ++ List.concatMap block each.nested
            in
            case each.box of
                Plain ->
                    words

                Unticked ->
                    Ui.Answer.task Ui.Answer.Todo words

                Ticked ->
                    Ui.Answer.task Ui.Answer.Done words

        cell each =
            case each of
                Absent words ->
                    Ui.DataTable.Absent words

                Number words ->
                    Ui.DataTable.Mono (inline words)

                Technical words ->
                    Ui.DataTable.Mono (inline words)

                Prose words ->
                    Ui.DataTable.Prose (inline words)

        suggested suggestion =
            let
                ( file, grammar ) =
                    case suggestion.target of
                        Suggestion.Unnamed ->
                            ( Nothing, "" )

                        Suggestion.Inside path ->
                            ( Just (Place.spoken path), Language.grammar (Language.ofFile (Place.spoken path)) )

                        Suggestion.Outside name ->
                            ( Just name, "" )

                tally =
                    Suggestion.counts suggestion

                line { line, mark } =
                    case line of
                        Suggestion.Kept text ->
                            Ui.Answer.Kept text

                        Suggestion.Added text ->
                            Ui.Answer.Added text mark

                        Suggestion.Removed text ->
                            Ui.Answer.Removed text mark

                        Suggestion.Skipped ->
                            Ui.Answer.Skipped
            in
            Ui.Answer.change
                { file = file
                , grammar = grammar
                , added = tally.added
                , removed = tally.removed
                , lines = List.map line (Suggestion.marked suggestion.lines)
                , apply = Maybe.andThen reading.apply (Suggestion.request suggestion)
                }

        noticed notice =
            case notice of
                Note ->
                    Ui.Answer.callout Ui.Answer.Info "Note"

                Tip ->
                    Ui.Answer.callout Ui.Answer.Info "Tip"

                Important ->
                    Ui.Answer.callout Ui.Answer.Info "Important"

                Warning ->
                    Ui.Answer.callout Ui.Answer.Warning "Warning"

                Caution ->
                    Ui.Answer.callout Ui.Answer.Warning "Caution"

        block each =
            case each of
                Heading level title ->
                    [ Ui.Answer.heading
                        (case level of
                            Title ->
                                Ui.Answer.Section

                            Section ->
                                Ui.Answer.Section

                            Subsection ->
                                Ui.Answer.Subsection

                            Document.Minor ->
                                Ui.Answer.Minor
                        )
                        (inline title)
                    ]

                Paragraph words ->
                    [ Ui.Answer.paragraph (inline words) ]

                Program program ->
                    [ Ui.Answer.code { label = Language.label program.language, grammar = Language.grammar program.language, text = program.code } ]

                Live live ->
                    case live.closure of
                        Growing ->
                            []

                        Whole ->
                            [ Maybe.withDefault (Ui.Answer.paragraph [ Ui.Answer.inlineCode live.widget, Html.text " is not running here." ]) (reading.widget live.widget) ]

                Suggested suggestion ->
                    [ suggested suggestion ]

                Quote inner ->
                    [ Ui.Answer.quote (List.concatMap block inner) ]

                Callout notice inner ->
                    [ noticed notice (List.concatMap block inner) ]

                Bullets items ->
                    [ Ui.Answer.bullets (List.map item items) ]

                Numbers first items ->
                    [ Ui.Answer.numbers first (List.map item items) ]

                Table columns rows ->
                    [ Ui.DataTable.reading
                        { label = String.join ", " (List.map (.title >> spoken) columns)
                        , columns =
                            List.map
                                (\column ->
                                    { title = inline column.title
                                    , side =
                                        case column.side of
                                            AtStart ->
                                                Ui.DataTable.AtStart

                                            AtEnd ->
                                                Ui.DataTable.AtEnd
                                    }
                                )
                                columns
                        , rows = List.map (List.map cell) rows
                        }
                    ]

                Rule ->
                    [ Ui.Answer.rule ]
    in
    Ui.Answer.page (List.concatMap block (Document.parse reading.root source))
