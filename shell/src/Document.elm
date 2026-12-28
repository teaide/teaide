module Document exposing (Block(..), Box(..), Cell(..), Column, Item, Level(..), Notice(..), Side(..), Span(..), parse)

{-| An answer's Markdown (GitHub's flavour) read into blocks and spans. What the reader does not know stays the text it was, raw HTML included; a link is only an http(s) address or a place inside the checkout; and a text that stops half-way (an open fence, a table's first line) reads as the block it is becoming.
-}

import Chart exposing (Chart)
import Language exposing (Language)
import Metric exposing (Metric)
import NextStep
import Place exposing (Place)
import Suggestion exposing (Closure(..), Elsewhere, Suggestion)
import Web


type Block
    = Heading Level (List Span)
    | Paragraph (List Span)
    | Program { language : Language, code : String }
    | Live { widget : String, closure : Closure }
    | Suggested Suggestion (List Elsewhere)
    | Also Elsewhere
    | Compared { before : List String, after : List String }
    | Charted Chart
    | Measured { metrics : List Metric, source : String }
    | Next { steps : List NextStep.Choice, code : String }
    | Quote (List Block)
    | Callout Notice (List Block)
    | Bullets (List Item)
    | Numbers Int (List Item)
    | Table (List Column) (List (List Cell))
    | Rule


{-| `#`, `##`, `###`, and everything under them.
-}
type Level
    = Title
    | Section
    | Subsection
    | Minor


{-| GitHub's alerts, `> [!NOTE]` and its kin, and what the agent checked and did not.
-}
type Notice
    = Note
    | Tip
    | Important
    | Warning
    | Caution
    | Checked


type Span
    = Words String
    | Code String
    | Strong (List Span)
    | Emphasis (List Span)
    | Struck (List Span)
    | Link Web.Address (List Span)
    | File Place (List Span)
    | Unlinked (List Span)
    | Picture String
    | Break


{-| Whether a list item is a task, and whether it is done.
-}
type Box
    = Plain
    | Unticked
    | Ticked


type alias Item =
    { box : Box, spans : List Span, nested : List Block }


type Side
    = AtStart
    | AtEnd


type alias Column =
    { title : List Span, side : Side }


{-| What a table's cell holds: nothing or a dash, a number, a name of the machine's (a host, an address, a path), or words.
-}
type Cell
    = Absent String
    | Number (List Span)
    | Technical (List Span)
    | Prose (List Span)


{-| What starts a list's item.
-}
type Marker
    = Bullet
    | Numbered Int


parse : Maybe String -> String -> List Block
parse root source =
    blocks root (String.lines (String.replace "\u{000D}" "" source))


takeWhile : (a -> Bool) -> List a -> ( List a, List a )
takeWhile keep items =
    let
        go left taken =
            case left of
                item :: rest ->
                    if keep item then
                        go rest (item :: taken)

                    else
                        ( List.reverse taken, left )

                [] ->
                    ( List.reverse taken, [] )
    in
    go items []


indent : String -> Int
indent line =
    String.length line - String.length (String.trimLeft line)


outdent : Int -> String -> String
outdent width line =
    if width > 0 && String.startsWith " " line then
        outdent (width - 1) (String.dropLeft 1 line)

    else if width > 0 && String.startsWith "\t" line then
        outdent (width - 4) (String.dropLeft 1 line)

    else
        line


marker : String -> Maybe { marker : Marker, text : String, offset : Int }
marker line =
    let
        trimmed =
            String.trimLeft line

        digits =
            String.fromList (Tuple.first (takeWhile Char.isDigit (String.toList trimmed)))

        after =
            String.dropLeft (String.length digits) trimmed

        begins text starts =
            List.any (\start -> String.startsWith start text) starts
    in
    if begins trimmed [ "- ", "* ", "+ " ] then
        Just { marker = Bullet, text = String.dropLeft 2 trimmed, offset = indent line + 2 }

    else if String.length digits < 10 && begins after [ ". ", ") " ] then
        Maybe.map (\number -> { marker = Numbered number, text = String.dropLeft 2 after, offset = indent line + String.length digits + 2 }) (String.toInt digits)

    else
        Nothing


fence : String -> Maybe { ticks : String, info : String }
fence line =
    let
        trimmed =
            String.trim line

        opened tick =
            let
                ticks =
                    String.fromList (Tuple.first (takeWhile ((==) tick) (String.toList trimmed)))

                info =
                    String.trim (String.dropLeft (String.length ticks) trimmed)
            in
            if String.length ticks >= 3 && not (String.contains "`" info) then
                Just { ticks = ticks, info = info }

            else
                Nothing
    in
    case opened '`' of
        Just found ->
            Just found

        Nothing ->
            opened '~'


heading : String -> Maybe ( Level, String )
heading line =
    let
        trimmed =
            String.trim line

        ( hashes, rest ) =
            takeWhile ((==) '#') (String.toList trimmed)

        title =
            String.trim (String.fromList rest)
    in
    if String.startsWith " " (String.fromList rest) then
        Maybe.map (\level -> ( level, title ))
            (case List.length hashes of
                0 ->
                    Nothing

                1 ->
                    Just Title

                2 ->
                    Just Section

                3 ->
                    Just Subsection

                4 ->
                    Just Minor

                5 ->
                    Just Minor

                6 ->
                    Just Minor

                _ ->
                    Nothing
            )

    else
        Nothing


rule : String -> Bool
rule line =
    let
        marks =
            String.filter ((/=) ' ') line
    in
    String.length marks >= 3 && List.any (\c -> String.all ((==) c) marks) [ '-', '*', '_' ]


blocks : Maybe String -> List String -> List Block
blocks root source =
    let
        starts line =
            String.trim line
                == ""
                || fence line
                /= Nothing
                || String.startsWith ">" (String.trim line)
                || String.startsWith "|" (String.trim line)
                || heading line
                /= Nothing
                || rule line
                || (case Maybe.map .marker (marker line) of
                        Just Bullet ->
                            True

                        Just (Numbered number) ->
                            number == 1

                        Nothing ->
                            False
                   )

        go lines done =
            case lines of
                [] ->
                    List.reverse done

                line :: rest ->
                    if String.trim line == "" then
                        go rest done

                    else
                        case ( fence line, heading line, marker line ) of
                            ( Just opened, _, _ ) ->
                                fenced opened line rest done

                            ( _, Just ( level, title ), _ ) ->
                                go rest (Heading level (inline root title) :: done)

                            ( _, _, found ) ->
                                if rule line then
                                    go rest (Rule :: done)

                                else if String.startsWith ">" (String.trim line) then
                                    quoted lines done

                                else
                                    case found of
                                        Just item ->
                                            listed item line lines done

                                        Nothing ->
                                            tabled line rest done

        fenced opened line rest done =
            let
                only text =
                    String.all (\c -> String.startsWith (String.fromChar c) opened.ticks) text

                closes each =
                    only (String.trim each) && String.length (String.trim each) >= String.length opened.ticks

                ( body, after ) =
                    takeWhile (not << closes) rest

                closure =
                    if List.isEmpty after then
                        Growing

                    else
                        Whole

                kept =
                    case ( closure, List.reverse body ) of
                        ( Growing, last :: earlier ) ->
                            if String.trim last /= "" && only (String.trim last) then
                                List.reverse earlier

                            else
                                body

                        _ ->
                            body

                shown =
                    List.map (outdent (indent line)) kept

                second =
                    Maybe.withDefault "" (List.head (List.drop 1 (String.words opened.info)))

                about =
                    String.join " " (List.drop 1 (String.words opened.info))

                unread =
                    [ Program { language = Language.ofFence "", code = String.join "\n" (List.filter ((/=) "") [ about ] ++ shown) } ]

                read found =
                    case closure of
                        Growing ->
                            unread

                        Whole ->
                            Maybe.withDefault unread (Maybe.map List.singleton found)

                drawn =
                    case List.head (String.words opened.info) of
                        Just "widget" ->
                            [ Live { widget = second, closure = closure } ]

                        Just "suggestion" ->
                            [ Suggested (Suggestion.fromSuggestion root second shown closure) [] ]

                        Just "diff" ->
                            List.map (\change -> Suggested change []) (Suggestion.fromDiff root second shown closure)

                        Just "chart" ->
                            read (Maybe.map Charted (Chart.parse about shown))

                        Just "metrics" ->
                            let
                                lines =
                                    List.filter (String.trim >> (/=) "") shown

                                metrics =
                                    List.filterMap Metric.parse lines
                            in
                            read
                                (if List.isEmpty metrics || List.length metrics < List.length lines then
                                    Nothing

                                 else
                                    Just (Measured { metrics = metrics, source = about })
                                )

                        Just "actions" ->
                            case NextStep.parse root shown of
                                [] ->
                                    unread

                                steps ->
                                    read (Just (Next { steps = steps, code = String.join "\n" (List.filter ((/=) "") [ about ] ++ shown) }))

                        Just "before" ->
                            [ Compared { before = shown, after = [] } ]

                        Just "after" ->
                            [ Compared { before = [], after = shown } ]

                        Just "also" ->
                            case Place.linked root second of
                                Just place ->
                                    [ Also { place = place, words = String.join " " (List.drop 2 (String.words opened.info)), code = String.join "\n" (List.map (outdent (Maybe.withDefault 0 (List.minimum (List.map indent (List.filter (String.trim >> (/=) "") shown))))) shown) } ]

                                Nothing ->
                                    program

                        _ ->
                            program

                program =
                    [ Program { language = Language.ofFence opened.info, code = String.join "\n" shown } ]
            in
            go (List.drop 1 after)
                (case ( drawn, done ) of
                    ( [ Also elsewhere ], (Suggested change others) :: earlier ) ->
                        Suggested change (others ++ [ elsewhere ]) :: earlier

                    ( [ Compared now ], (Compared was) :: earlier ) ->
                        if List.isEmpty was.after && List.isEmpty now.before then
                            Compared { before = was.before, after = now.after } :: earlier

                        else
                            drawn ++ done

                    ( [ Compared now ], (Suggested change others) :: (Compared was) :: earlier ) ->
                        if List.isEmpty was.after && List.isEmpty now.before then
                            Suggested change others :: Compared { before = was.before, after = now.after } :: earlier

                        else
                            Suggested change others :: Compared now :: Compared was :: earlier

                    ( [ Compared now ], (Suggested change others) :: earlier ) ->
                        Suggested change others :: Compared now :: earlier

                    _ ->
                        List.reverse drawn ++ done
                )

        quoted lines done =
            let
                ( inner, after ) =
                    takeWhile (\each -> String.startsWith ">" (String.trim each)) lines

                bare each =
                    let
                        text =
                            String.dropLeft 1 (String.trimLeft each)
                    in
                    if String.startsWith " " text then
                        String.dropLeft 1 text

                    else
                        text

                body =
                    List.map bare inner

                notice =
                    Maybe.andThen
                        (\first -> List.head (List.filter (\( word, _ ) -> String.toUpper (String.trim first) == "[!" ++ word ++ "]") notices))
                        (List.head body)
            in
            go after
                ((case notice of
                    Just ( _, kind ) ->
                        Callout kind (blocks root (List.drop 1 body))

                    Nothing ->
                        Quote (blocks root body)
                 )
                    :: done
                )

        listed first line lines done =
            let
                base =
                    indent line

                alike each =
                    case ( first.marker, Maybe.map .marker (marker each) ) of
                        ( Bullet, Just Bullet ) ->
                            not (rule each)

                        ( Numbered _, Just (Numbered _) ) ->
                            True

                        _ ->
                            False

                ( taken, after ) =
                    takeWhile (\each -> String.trim each == "" || indent each > base || (indent each == base && alike each)) lines

                item each inner =
                    let
                        outdented =
                            List.map (outdent each.offset) inner

                        ( continued, nested ) =
                            takeWhile (not << starts) outdented

                        ( box, text_ ) =
                            if String.startsWith "[ ] " each.text then
                                ( Unticked, String.dropLeft 4 each.text )

                            else if String.startsWith "[x] " (String.toLower each.text) then
                                ( Ticked, String.dropLeft 4 each.text )

                            else
                                ( Plain, each.text )
                    in
                    if starts text_ && String.trim text_ /= "" && box == Plain then
                        { box = box, spans = [], nested = blocks root (text_ :: outdented) }

                    else
                        { box = box, spans = inline root (joined (text_ :: continued)), nested = blocks root nested }

                gather left items =
                    case left of
                        each :: more ->
                            case marker each of
                                Just found ->
                                    let
                                        ( inner, others ) =
                                            takeWhile (\next -> String.trim next == "" || indent next > base) more
                                    in
                                    gather others (item found inner :: items)

                                Nothing ->
                                    gather more items

                        [] ->
                            List.reverse items
            in
            go after
                ((case first.marker of
                    Bullet ->
                        Bullets (gather taken [])

                    Numbered number ->
                        Numbers number (gather taken [])
                 )
                    :: done
                )

        tabled line rest done =
            let
                titles =
                    cells line

                ruled each =
                    String.contains "|" (each ++ line) && String.contains "-" each && String.all (\c -> String.contains (String.fromChar c) "|-: ") each

                drawn sides ( rows, after ) =
                    go after (table root titles sides (List.map cells (List.filter (\row -> String.trim row /= "|") rows)) :: done)

                barred each =
                    String.trim each /= "" && String.contains "|" each && fence each == Nothing

                half =
                    String.startsWith "|" (String.trim line) && List.length titles > 1
            in
            case rest of
                next :: more ->
                    if String.contains "|" line && ruled next && List.length (cells next) == List.length titles then
                        drawn (cells next) (takeWhile barred more)

                    else if half && List.isEmpty more && String.startsWith "|" (String.trim next) && String.all (\c -> String.contains (String.fromChar c) "|-: ") next then
                        drawn [] ( [], [] )

                    else
                        paragraph line rest done

                [] ->
                    if half then
                        drawn [] ( [], [] )

                    else
                        paragraph line rest done

        paragraph line rest done =
            let
                ( more, after ) =
                    takeWhile (not << starts) rest
            in
            go after (Paragraph (inline root (joined (line :: more))) :: done)
    in
    go source []


notices : List ( String, Notice )
notices =
    [ ( "NOTE", Note ), ( "TIP", Tip ), ( "IMPORTANT", Important ), ( "WARNING", Warning ), ( "CAUTION", Caution ), ( "CHECKED", Checked ) ]


joined : List String -> String
joined lines =
    case lines of
        [] ->
            ""

        [ line ] ->
            String.trim line

        line :: rest ->
            String.trim line
                ++ (if String.endsWith "  " line then
                        "\n"

                    else
                        " "
                   )
                ++ joined rest


cells : String -> List String
cells line =
    let
        trimmed =
            String.trim line

        inner =
            if String.startsWith "|" trimmed then
                String.dropLeft 1 trimmed

            else
                trimmed

        go chars cell done =
            case chars of
                [] ->
                    if String.trim (String.fromList cell) == "" && not (List.isEmpty done) then
                        List.reverse done

                    else
                        List.reverse (written cell :: done)

                '\\' :: '|' :: rest ->
                    go rest ('|' :: cell) done

                '|' :: rest ->
                    go rest [] (written cell :: done)

                c :: rest ->
                    go rest (c :: cell) done

        written cell =
            String.trim (String.fromList (List.reverse cell))
    in
    go (String.toList inner) [] []


table : Maybe String -> List String -> List String -> List (List String) -> Block
table root titles sides rows =
    let
        width =
            List.length titles

        read text =
            let
                inlined =
                    inline root text
            in
            case inlined of
                [] ->
                    Absent text

                [ Words words ] ->
                    if String.all (\c -> c == '-' || c == '–' || c == '—') words then
                        Absent words

                    else if numeric words then
                        Number inlined

                    else if machine words then
                        Technical inlined

                    else
                        Prose inlined

                [ Code words ] ->
                    if numeric words then
                        Number inlined

                    else
                        Technical inlined

                [ File _ _ ] ->
                    Technical inlined

                _ ->
                    Prose inlined

        read_ =
            List.map (\row -> List.take width (List.map read row ++ List.repeat (width - List.length row) (Absent ""))) rows

        side index =
            let
                ruled =
                    Maybe.withDefault "" (List.head (List.drop index sides))

                column =
                    List.concatMap (\row -> List.take 1 (List.drop index row)) read_

                present =
                    List.filter
                        (\cell ->
                            case cell of
                                Absent _ ->
                                    False

                                _ ->
                                    True
                        )
                        column

                counted cell =
                    case cell of
                        Number _ ->
                            True

                        _ ->
                            False
            in
            if String.startsWith ":" ruled then
                AtStart

            else if String.endsWith ":" ruled || (not (List.isEmpty present) && List.all counted present) then
                AtEnd

            else
                AtStart
    in
    Table (List.indexedMap (\index title -> { title = inline root title, side = side index }) titles) read_


numeric : String -> Bool
numeric text =
    let
        figure word =
            let
                body =
                    if List.any (\sign -> String.startsWith sign word) [ "-", "−", "+", "~", "$", "€", "£", "<", ">" ] then
                        String.dropLeft 1 word

                    else
                        word

                ( digits, unit ) =
                    takeWhile (\c -> Char.isDigit c || c == '.' || c == ',') (String.toList body)
            in
            List.any Char.isDigit digits && List.length (List.filter ((==) '.') digits) < 2 && List.length unit < 4 && not (List.any (\c -> Char.isDigit c || c == '-' || c == ':' || c == '/') unit)
    in
    case String.words text of
        [ word ] ->
            figure word

        [ word, unit ] ->
            figure word && String.length unit < 5 && not (String.any Char.isDigit unit)

        _ ->
            False


machine : String -> Bool
machine text =
    let
        dotted chars =
            case chars of
                a :: '.' :: b :: rest ->
                    (Char.isAlphaNum a && Char.isAlphaNum b) || dotted ('.' :: b :: rest)

                _ :: rest ->
                    dotted rest

                [] ->
                    False
    in
    String.length text > 1 && not (String.contains " " text) && (dotted (String.toList text) || List.any (\start -> String.startsWith start text) [ "/", "~/", "./", "../" ])


inline : Maybe String -> String -> List Span
inline root text =
    spans root (String.toList text) [] []


spans : Maybe String -> List Char -> List Char -> List Span -> List Span
spans root chars pending done =
    let
        flushed =
            if List.isEmpty pending then
                done

            else
                Words (String.fromList (List.reverse pending)) :: done

        inner inside =
            spans root inside [] []

        wrapped delimiter rest node =
            case ( rest, closing delimiter rest ) of
                ( ' ' :: _, _ ) ->
                    spans root rest (List.reverse delimiter ++ pending) done

                ( _, Just ( inside, after ) ) ->
                    spans root after [] (node (inner inside) :: flushed)

                ( _, Nothing ) ->
                    spans root rest (List.reverse delimiter ++ pending) done

        follows allowed =
            not (Maybe.withDefault False (Maybe.map allowed (List.head pending)))

        literal taken rest =
            spans root rest (List.reverse taken ++ pending) done
    in
    case chars of
        [] ->
            List.reverse flushed

        '\n' :: rest ->
            spans root rest [] (Break :: flushed)

        '\\' :: c :: rest ->
            if String.contains (String.fromChar c) "\\`*_{}[]()<>#+-.!|~" then
                spans root rest (c :: pending) done

            else
                spans root rest (c :: '\\' :: pending) done

        '`' :: _ ->
            let
                ( ticks, rest ) =
                    takeWhile ((==) '`') chars
            in
            case ticked (List.length ticks) rest [] of
                Just ( inside, after ) ->
                    let
                        code =
                            String.fromList inside

                        bare =
                            if String.startsWith " " code && String.endsWith " " code && String.trim code /= "" then
                                String.slice 1 -1 code

                            else
                                code
                    in
                    spans root
                        after
                        []
                        (Maybe.withDefault (Code bare) (Maybe.map (\place -> File place [ Words bare ]) (Place.mentioned root bare)) :: flushed)

                Nothing ->
                    literal ticks rest

        '*' :: '*' :: '*' :: rest ->
            wrapped [ '*', '*', '*' ] rest (\inside -> Strong [ Emphasis inside ])

        '*' :: '*' :: rest ->
            wrapped [ '*', '*' ] rest Strong

        '_' :: '_' :: rest ->
            if follows Char.isAlphaNum then
                wrapped [ '_', '_' ] rest Strong

            else
                literal [ '_', '_' ] rest

        '~' :: '~' :: rest ->
            wrapped [ '~', '~' ] rest Struck

        '*' :: rest ->
            wrapped [ '*' ] rest Emphasis

        '_' :: rest ->
            if follows Char.isAlphaNum then
                wrapped [ '_' ] rest Emphasis

            else
                literal [ '_' ] rest

        '!' :: '[' :: rest ->
            case bracketed rest of
                Just found ->
                    spans root found.after [] (Picture (String.fromList found.label) :: flushed)

                Nothing ->
                    literal [ '!', '[' ] rest

        '[' :: rest ->
            case bracketed rest of
                Just found ->
                    let
                        label =
                            inner found.label
                    in
                    spans root
                        found.after
                        []
                        ((case ( Web.address found.target, Place.linked root found.target ) of
                            ( Just address, _ ) ->
                                Link address label

                            ( Nothing, Just place ) ->
                                File place label

                            ( Nothing, Nothing ) ->
                                Unlinked label
                         )
                            :: flushed
                        )

                Nothing ->
                    literal [ '[' ] rest

        c :: rest ->
            if follows named && named c then
                let
                    ( word, after ) =
                        takeWhile (\each -> each /= ' ' && each /= '\n' && not (String.contains (String.fromChar each) "<>\"`|*")) chars

                    settled =
                        List.reverse (dropped (List.reverse word))

                    dropped backwards =
                        case backwards of
                            ')' :: earlier ->
                                if List.member '(' earlier then
                                    backwards

                                else
                                    dropped earlier

                            last :: earlier ->
                                if String.contains (String.fromChar last) ".,;:!?']" then
                                    dropped earlier

                                else
                                    backwards

                            [] ->
                                []

                    written =
                        String.fromList settled

                    left =
                        List.drop (List.length settled) word ++ after

                    ( mention, afterMention ) =
                        takeWhile (\each -> named each || each == ':') chars

                    trimmed =
                        List.reverse (dropped (List.reverse mention))
                in
                case ( Web.address written, Place.mentioned root (String.fromList trimmed) ) of
                    ( Just address, _ ) ->
                        spans root left [] (Link address [ Words written ] :: flushed)

                    ( Nothing, Just place ) ->
                        spans root (List.drop (List.length trimmed) mention ++ afterMention) [] (File place [ Words (String.fromList trimmed) ] :: flushed)

                    ( Nothing, Nothing ) ->
                        spans root rest (c :: pending) done

            else
                spans root rest (c :: pending) done


named : Char -> Bool
named c =
    Char.isAlphaNum c || String.contains (String.fromChar c) "_-./@+~"


ticked : Int -> List Char -> List Char -> Maybe ( List Char, List Char )
ticked size chars before =
    case chars of
        '`' :: _ ->
            let
                ( ticks, rest ) =
                    takeWhile ((==) '`') chars
            in
            if List.length ticks == size then
                Just ( List.reverse before, rest )

            else
                ticked size rest (ticks ++ before)

        c :: rest ->
            ticked size rest (c :: before)

        [] ->
            Nothing


closing : List Char -> List Char -> Maybe ( List Char, List Char )
closing delimiter chars =
    let
        size =
            List.length delimiter

        closes before after =
            case ( before, after, List.head delimiter ) of
                ( [], _, _ ) ->
                    False

                ( ' ' :: _, _, _ ) ->
                    False

                ( _, next :: _, Just '_' ) ->
                    not (Char.isAlphaNum next)

                _ ->
                    True

        look before remaining =
            case remaining of
                '`' :: _ ->
                    let
                        ( ticks, rest ) =
                            takeWhile ((==) '`') remaining
                    in
                    case ticked (List.length ticks) rest [] of
                        Just ( inside, after ) ->
                            look (ticks ++ List.reverse inside ++ ticks ++ before) after

                        Nothing ->
                            look (ticks ++ before) rest

                '\\' :: c :: rest ->
                    look (c :: '\\' :: before) rest

                c :: rest ->
                    if List.take size remaining == delimiter && List.take 2 remaining /= delimiter ++ delimiter && closes before (List.drop size remaining) then
                        Just ( List.reverse before, List.drop size remaining )

                    else if List.take 2 remaining == delimiter ++ delimiter then
                        look (c :: c :: before) (List.drop 1 rest)

                    else
                        look (c :: before) rest

                [] ->
                    Nothing
    in
    look [] chars


bracketed : List Char -> Maybe { label : List Char, target : String, after : List Char }
bracketed chars =
    let
        upTo open close depth before remaining =
            case remaining of
                c :: rest ->
                    if c == close then
                        if depth == 0 then
                            Just ( List.reverse before, rest )

                        else
                            upTo open close (depth - 1) (c :: before) rest

                    else if c == open then
                        upTo open close (depth + 1) (c :: before) rest

                    else
                        upTo open close depth (c :: before) rest

                [] ->
                    Nothing
    in
    case upTo '[' ']' 0 [] chars of
        Just ( label, '(' :: rest ) ->
            Maybe.map
                (\( target, after ) ->
                    { label = label
                    , target = String.replace "<" "" (String.replace ">" "" (Maybe.withDefault "" (List.head (String.words (String.fromList target)))))
                    , after = after
                    }
                )
                (upTo '(' ')' 0 [] rest)

        _ ->
            Nothing
