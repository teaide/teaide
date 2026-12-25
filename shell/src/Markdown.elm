module Markdown exposing (Reading, applicable, phrase, view, widgets)

{-| GitHub-flavoured Markdown (`Document`) drawn as an answer reads (`Ui.Answer`): headings, paragraphs, lists with task boxes, callouts, quotes, tables, code with its language and Copy, a `suggestion` or `diff` fence as a suggested change, with the `also` places after it, `before` and `after` fences as what is printed then and now, a `widget Name` fence as that widget, live, when the caller can, a `chart` fence as a line chart, `metrics` as a strip of numbers, the answer's first `actions` fence as buttons for what to do next, inline code, places in the project and links.
-}

import Document exposing (Block(..), Box(..), Cell(..), Level(..), Notice(..), Side(..), Span(..))
import Html exposing (Html)
import Language
import Metric
import NextStep
import Place exposing (Place)
import Suggestion exposing (Closure(..))
import Ui.Answer
import Ui.DataTable
import Web


{-| What the reader's host can do with an answer: the checkout's folder, the drawing of a widget by name, opening a file, starting an agent on a suggested change, and saying something in the chat for the person.
-}
type alias Reading msg =
    { root : Maybe String
    , widget : String -> Maybe (Html msg)
    , file : Place -> Maybe msg
    , apply : String -> Maybe msg
    , say : String -> Maybe msg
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


requests : List Block -> List String
requests blocks =
    let
        within block =
            case block of
                Suggested suggestion _ ->
                    List.filterMap identity [ Suggestion.request suggestion ]

                Quote inner ->
                    requests inner

                Callout _ inner ->
                    requests inner

                Bullets items ->
                    List.concatMap (.nested >> requests) items

                Numbers _ items ->
                    List.concatMap (.nested >> requests) items

                _ ->
                    []
    in
    List.concatMap within blocks


offered : List Block -> List NextStep.Choice
offered blocks =
    Maybe.withDefault []
        (List.head
            (List.filterMap
                (\block ->
                    case block of
                        Next next ->
                            Just next.steps

                        _ ->
                            Nothing
                )
                blocks
            )
        )


applicable : Reading msg -> String -> List msg
applicable reading source =
    let
        blocks =
            Document.parse reading.root source
    in
    List.filterMap reading.apply (requests blocks ++ List.filterMap NextStep.request (List.filter ((==) NextStep.Apply) (offered blocks)))


spoken : List Span -> String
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


inline : Reading msg -> List Span -> List (Html msg)
inline reading spans =
    let
        span each =
            case each of
                Words text ->
                    Html.text text

                Code text ->
                    Ui.Answer.inlineCode text

                Strong inside ->
                    Html.strong [] (inline reading inside)

                Emphasis inside ->
                    Html.em [] (inline reading inside)

                Struck inside ->
                    Html.del [] (inline reading inside)

                Link address inside ->
                    Ui.Answer.webLink (Web.href address) (inline reading inside)

                File place inside ->
                    let
                        at =
                            Place.view place
                    in
                    Maybe.withDefault (Ui.Answer.inlineCode (spoken inside))
                        (Maybe.map (\open -> Ui.Answer.fileLink { path = at.path, line = at.line, open = open } (inline reading inside)) (reading.file place))

                Unlinked inside ->
                    Ui.Answer.unlinked (inline reading inside)

                Picture alt ->
                    Ui.Answer.picture alt

                Break ->
                    Html.br [] []
    in
    List.map span spans


{-| A line of a model's words, for a place that holds no blocks.
-}
phrase : Reading msg -> String -> List (Html msg)
phrase reading source =
    case Document.parse reading.root source of
        [ Paragraph spans ] ->
            inline reading spans

        _ ->
            [ Html.text source ]


view : Reading msg -> String -> Html msg
view reading source =
    let
        document =
            Document.parse reading.root source

        steps =
            offered document

        item each =
            let
                words =
                    inline reading each.spans ++ List.concatMap block each.nested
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
                    Ui.DataTable.Mono (inline reading words)

                Technical words ->
                    Ui.DataTable.Mono (inline reading words)

                Prose words ->
                    Ui.DataTable.Prose (inline reading words)

        linked place =
            let
                at =
                    Place.view place
            in
            Maybe.map (\open -> { path = at.path, line = at.line, open = open }) (reading.file place)

        leading =
            List.head (requests document)

        pressed step =
            let
                button kind press =
                    { kind = kind, press = press }

                asked =
                    case step of
                        NextStep.Apply ->
                            Maybe.withDefault (NextStep.request step) (Maybe.map Just leading)

                        _ ->
                            NextStep.request step
            in
            case step of
                NextStep.Apply ->
                    Maybe.map (button Ui.Answer.Applying) (Maybe.andThen reading.apply asked)

                NextStep.RunTests ->
                    Maybe.map (button Ui.Answer.Testing) (Maybe.andThen reading.say asked)

                NextStep.Open place ->
                    Maybe.map (button (Ui.Answer.Opening (Place.view place).path)) (reading.file place)

        plotted chart =
            Ui.Answer.chart
                { title = chart.title
                , note = chart.note
                , series = chart.first :: chart.others
                , limits = chart.limits
                }

        measured metric =
            { label = metric.label
            , value = metric.value
            , unit = metric.unit
            , note = metric.note
            , change =
                Maybe.map
                    (\change ->
                        { amount = change.amount
                        , way =
                            case change.direction of
                                Metric.Up ->
                                    Ui.Answer.Up

                                Metric.Down ->
                                    Ui.Answer.Down
                        , news =
                            case change.tone of
                                Metric.Better ->
                                    Ui.Answer.Better

                                Metric.Worse ->
                                    Ui.Answer.Worse

                                Metric.Untold ->
                                    Ui.Answer.Untold
                        }
                    )
                    metric.change
            }

        standing blocks =
            case blocks of
                (Next _) :: rest ->
                    (case List.filterMap pressed steps of
                        [] ->
                            []

                        presses ->
                            [ Ui.Answer.next
                                (if leading == Nothing || List.member NextStep.Apply steps then
                                    Ui.Answer.Leading

                                 else
                                    Ui.Answer.Following
                                )
                                presses
                            ]
                    )
                        ++ List.concatMap block rest

                each :: rest ->
                    block each ++ standing rest

                [] ->
                    []

        elsewhere other =
            let
                at =
                    Place.view other.place
            in
            { words = other.words
            , file = { name = at.path ++ ":" ++ String.fromInt at.line, link = linked other.place }
            , grammar = Language.grammar (Language.ofFile at.path)
            , code = other.code
            , fix = reading.apply (Suggestion.sameIn other)
            }

        suggested suggestion others =
            let
                ( file, grammar ) =
                    case suggestion.target of
                        Suggestion.Unnamed ->
                            ( Nothing, "" )

                        Suggestion.Inside path ->
                            let
                                spoken_ =
                                    Place.spoken path ++ Maybe.withDefault "" (Maybe.map (\line_ -> ":" ++ String.fromInt line_) suggestion.at)
                            in
                            ( Just { name = spoken_, link = Maybe.andThen linked (Place.linked reading.root spoken_) }, Language.grammar (Language.ofFile (Place.spoken path)) )

                        Suggestion.Outside name ->
                            ( Just { name = name, link = Nothing }, "" )

                tally =
                    Suggestion.counts suggestion

                request =
                    Suggestion.request suggestion
            in
            Ui.Answer.change
                { file = file
                , grammar = grammar
                , added = tally.added
                , removed = tally.removed
                , lines =
                    List.map
                        (\each ->
                            case each.line of
                                Suggestion.Kept text ->
                                    Ui.Answer.Kept each.number text

                                Suggestion.Added text ->
                                    Ui.Answer.Added each.number text each.marks

                                Suggestion.Removed text ->
                                    Ui.Answer.Removed each.number text each.marks

                                Suggestion.Skipped _ ->
                                    Ui.Answer.Skipped
                        )
                        (Suggestion.marked suggestion)
                , rank =
                    if request == leading then
                        Ui.Answer.Leading

                    else
                        Ui.Answer.Following
                , apply =
                    if request == leading && List.member NextStep.Apply steps then
                        Nothing

                    else
                        Maybe.andThen reading.apply request
                , elsewhere = List.map elsewhere others
                }

        compared sides =
            let
                command line =
                    String.startsWith "$ " line

                ( was, now ) =
                    ( List.filter (not << command) sides.before, List.filter (not << command) sides.after )

                differences =
                    if List.length was == List.length now then
                        List.map2 Suggestion.differing was now

                    else
                        []

                side pick lines =
                    let
                        go left marks =
                            case ( left, marks ) of
                                ( line :: rest, _ ) ->
                                    if command line then
                                        Ui.Answer.Command line :: go rest marks

                                    else
                                        Ui.Answer.Printed line (Maybe.withDefault [] (List.head marks)) :: go rest (List.drop 1 marks)

                                ( [], _ ) ->
                                    []
                    in
                    go lines (List.map pick differences)
            in
            Ui.Answer.compare { before = side .old sides.before, after = side .new sides.after }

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

                Checked ->
                    Ui.Answer.checked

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
                        (inline reading title)
                    ]

                Paragraph words ->
                    [ Ui.Answer.paragraph (inline reading words) ]

                Program program ->
                    [ Ui.Answer.code { label = Language.label program.language, grammar = Language.grammar program.language, text = program.code } ]

                Live live ->
                    case live.closure of
                        Growing ->
                            []

                        Whole ->
                            [ Maybe.withDefault (Ui.Answer.paragraph [ Ui.Answer.inlineCode live.widget, Html.text " is not running here." ]) (reading.widget live.widget) ]

                Suggested suggestion others ->
                    [ suggested suggestion others ]

                Also other ->
                    [ Ui.Answer.place (elsewhere other) ]

                Compared sides ->
                    [ compared sides ]

                Charted chart ->
                    [ plotted chart ]

                Measured strip ->
                    [ Ui.Answer.metrics { metrics = List.map measured strip.metrics, source = strip.source } ]

                Next next ->
                    [ Ui.Answer.code { label = "Text", grammar = "", text = next.code } ]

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
                                    { title = inline reading column.title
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
    Ui.Answer.page (standing document)
