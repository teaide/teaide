module Markdown exposing (view, widgets)

{-| GitHub-flavoured Markdown drawn with Carbon type and list classes: headings, paragraphs, lists with task boxes, quotes, tables, fenced code (a `suggestion` fence is a suggested change, a `widget Name` fence draws that widget in place, live, when the caller can), rules, inline code, emphasis, strikethrough and links. Raw HTML stays text; an image shows its alt text, so nothing is fetched.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, property)
import Json.Encode


{-| A block of a document, parsed from its lines.
-}
type Block
    = Heading Int String
    | Paragraph String
    | Fence String (List String)
    | Quote (List Block)
    | Items Order (List Item)
    | Table (List String) (List (List String))
    | Rule


type Order
    = Bullet
    | Numbered


{-| Whether a list item is a task, and whether it is done.
-}
type Box
    = Plain
    | Unticked
    | Ticked


type alias Item =
    { box : Box, text : String, nested : List Block }


{-| The widgets a document's `widget Name` fences name, in order, each once.
-}
widgets : String -> List String
widgets source =
    List.foldl
        (\line found ->
            case String.words (String.trim line) of
                [ "```widget", name ] ->
                    if List.member name found then
                        found

                    else
                        found ++ [ name ]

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


view : (String -> Maybe (Html msg)) -> String -> Html msg
view embedded source =
    let
        indent line =
            String.length line - String.length (String.trimLeft line)

        marker line =
            let
                trimmed =
                    String.trimLeft line

                number =
                    String.toList trimmed |> takeWhile Char.isDigit |> String.fromList

                after =
                    String.dropLeft (String.length number) trimmed
            in
            if String.startsWith "- " trimmed || String.startsWith "* " trimmed || String.startsWith "+ " trimmed then
                Just ( Bullet, String.dropLeft 2 trimmed )

            else if number /= "" && String.length number < 10 && (String.startsWith ". " after || String.startsWith ") " after) then
                Just ( Numbered, String.dropLeft 2 after )

            else
                Nothing

        takeWhile keep chars =
            case chars of
                c :: rest ->
                    if keep c then
                        c :: takeWhile keep rest

                    else
                        []

                [] ->
                    []

        span keep lines =
            case lines of
                line :: rest ->
                    if keep line then
                        let
                            ( kept, after ) =
                                span keep rest
                        in
                        ( line :: kept, after )

                    else
                        ( [], lines )

                [] ->
                    ( [], [] )

        rule trimmed =
            String.length trimmed >= 3 && List.any (\c -> String.all (\x -> x == c || x == ' ') trimmed && String.contains (String.fromChar c) trimmed) [ '-', '*', '_' ]

        headingOf trimmed =
            let
                level =
                    String.toList trimmed |> takeWhile (\c -> c == '#') |> List.length
            in
            if level >= 1 && level <= 6 && String.slice level (level + 1) trimmed == " " then
                Just ( level, String.trim (String.dropLeft level trimmed) )

            else
                Nothing

        cellsOf line =
            let
                inner =
                    String.trim line
                        |> (\t -> if String.startsWith "|" t then String.dropLeft 1 t else t)
                        |> (\t -> if String.endsWith "|" t then String.dropRight 1 t else t)
            in
            List.map String.trim (String.split "|" inner)

        separator line =
            let
                trimmed =
                    String.trim line
            in
            String.startsWith "|" trimmed && String.contains "-" trimmed && String.all (\c -> List.member c [ '|', '-', ':', ' ' ]) trimmed

        starts line =
            let
                trimmed =
                    String.trim line
            in
            trimmed
                == ""
                || String.startsWith "```" trimmed
                || String.startsWith "~~~" trimmed
                || String.startsWith ">" trimmed
                || headingOf trimmed /= Nothing
                || (indent line < 2 && marker line /= Nothing)
                || rule trimmed

        paragraph first rest =
            let
                ( more, after ) =
                    span (\l -> not (starts l)) rest
            in
            ( Paragraph (String.join " " (List.map String.trim (first :: more))), after )

        blocks lines =
            case lines of
                [] ->
                    []

                line :: rest ->
                    let
                        trimmed =
                            String.trim line
                    in
                    if trimmed == "" then
                        blocks rest

                    else if String.startsWith "```" trimmed || String.startsWith "~~~" trimmed then
                        let
                            fence =
                                String.left 3 trimmed

                            ( body, after ) =
                                span (\l -> not (String.startsWith fence (String.trim l))) rest
                        in
                        Fence (String.trim (String.dropLeft 3 trimmed)) body :: blocks (List.drop 1 after)

                    else
                        case headingOf trimmed of
                            Just ( level, title ) ->
                                Heading level title :: blocks rest

                            Nothing ->
                                if rule trimmed && marker line == Nothing then
                                    Rule :: blocks rest

                                else if String.startsWith ">" trimmed then
                                    let
                                        ( quoted, after ) =
                                            span (\l -> String.startsWith ">" (String.trim l)) lines

                                        unquoted l =
                                            let
                                                t =
                                                    String.dropLeft 1 (String.trim l)
                                            in
                                            if String.startsWith " " t then
                                                String.dropLeft 1 t

                                            else
                                                t
                                    in
                                    Quote (blocks (List.map unquoted quoted)) :: blocks after

                                else
                                    case marker line of
                                        Just ( order, _ ) ->
                                            let
                                                base =
                                                    indent line

                                                belongs l =
                                                    String.trim l == "" || indent l > base || (indent l == base && marker l /= Nothing)

                                                ( listed, after ) =
                                                    span belongs lines

                                                ( kept, rejoined ) =
                                                    let
                                                        trailing =
                                                            List.reverse listed |> takeWhile (\l -> String.trim l == "") |> List.length
                                                    in
                                                    ( List.take (List.length listed - trailing) listed, List.drop (List.length listed - trailing) listed ++ after )

                                                gather items pending =
                                                    case pending of
                                                        [] ->
                                                            List.reverse items

                                                        first :: more ->
                                                            let
                                                                ( inner, others ) =
                                                                    span (\l -> String.trim l == "" || indent l > base) more

                                                                text =
                                                                    Maybe.withDefault "" (Maybe.map Tuple.second (marker first))

                                                                ( box, words ) =
                                                                    if String.startsWith "[ ] " text then
                                                                        ( Unticked, String.dropLeft 4 text )

                                                                    else if String.startsWith "[x] " text || String.startsWith "[X] " text then
                                                                        ( Ticked, String.dropLeft 4 text )

                                                                    else
                                                                        ( Plain, text )
                                                            in
                                                            gather ({ box = box, text = words, nested = blocks (List.map (String.dropLeft (base + 2)) inner) } :: items) others
                                            in
                                            Items order (gather [] kept) :: blocks rejoined

                                        Nothing ->
                                            case rest of
                                                next :: body ->
                                                    if String.startsWith "|" trimmed && separator next then
                                                        let
                                                            ( rows, after ) =
                                                                span (\l -> String.startsWith "|" (String.trim l)) body
                                                        in
                                                        Table (cellsOf line) (List.map cellsOf rows) :: blocks after

                                                    else
                                                        let
                                                            ( block, after ) =
                                                                paragraph line rest
                                                        in
                                                        block :: blocks after

                                                [] ->
                                                    [ Paragraph trimmed ]

        closing delimiter chars =
            let
                size =
                    List.length delimiter

                look before remaining =
                    if List.take size remaining == delimiter && not (List.isEmpty before) then
                        Just ( List.reverse before, List.drop size remaining )

                    else
                        case remaining of
                            c :: more ->
                                look (c :: before) more

                            [] ->
                                Nothing
            in
            look [] chars

        spans chars pending done =
            let
                flushed =
                    if List.isEmpty pending then
                        done

                    else
                        Html.text (String.fromList (List.reverse pending)) :: done

                wrapped delimiter rest node =
                    case closing delimiter rest of
                        Just ( inside, after ) ->
                            spans after [] (node (spans inside [] []) :: flushed)

                        Nothing ->
                            spans rest (List.reverse delimiter ++ pending) done

                boundary =
                    case pending of
                        c :: _ ->
                            not (Char.isAlphaNum c)

                        [] ->
                            True

                bracketed rest =
                    case closing [ ']', '(' ] rest of
                        Just ( label, after ) ->
                            case closing [ ')' ] after of
                                Just ( url, remaining ) ->
                                    Just ( String.fromList label, String.fromList url, remaining )

                                Nothing ->
                                    Nothing

                        Nothing ->
                            Nothing

                linked url label =
                    if String.startsWith "http://" url || String.startsWith "https://" url || String.startsWith "mailto:" url then
                        Html.a [ class "cds--link", attribute "href" url, attribute "target" "_blank", attribute "rel" "noopener noreferrer" ] label

                    else
                        Html.span [ class "w-md-link" ] label
            in
            case chars of
                [] ->
                    List.reverse flushed

                '`' :: rest ->
                    case closing [ '`' ] rest of
                        Just ( inside, after ) ->
                            spans after [] (Html.code [ class "w-md-code" ] [ Html.text (String.fromList inside) ] :: flushed)

                        Nothing ->
                            spans rest ('`' :: pending) done

                '*' :: '*' :: rest ->
                    wrapped [ '*', '*' ] rest (Html.strong [])

                '_' :: '_' :: rest ->
                    if boundary then
                        wrapped [ '_', '_' ] rest (Html.strong [])

                    else
                        spans rest ('_' :: '_' :: pending) done

                '~' :: '~' :: rest ->
                    wrapped [ '~', '~' ] rest (Html.del [])

                '*' :: rest ->
                    wrapped [ '*' ] rest (Html.em [])

                '_' :: rest ->
                    if boundary then
                        wrapped [ '_' ] rest (Html.em [])

                    else
                        spans rest ('_' :: pending) done

                '!' :: '[' :: rest ->
                    case bracketed rest of
                        Just ( alt, _, remaining ) ->
                            spans remaining [] (Html.span [ class "w-md-image" ] [ Html.text alt ] :: flushed)

                        Nothing ->
                            spans rest ('[' :: '!' :: pending) done

                '[' :: rest ->
                    case bracketed rest of
                        Just ( label, url, remaining ) ->
                            spans remaining [] (linked url (spans (String.toList label) [] []) :: flushed)

                        Nothing ->
                            spans rest ('[' :: pending) done

                'h' :: 't' :: 't' :: 'p' :: rest ->
                    let
                        url =
                            'h' :: 't' :: 't' :: 'p' :: takeWhile (\c -> c /= ' ' && c /= ')' && c /= '>') rest

                        text =
                            String.fromList url
                    in
                    if boundary && (String.startsWith "http://" text || String.startsWith "https://" text) then
                        spans (List.drop (List.length url) chars) [] (linked text [ Html.text text ] :: flushed)

                    else
                        spans rest ('p' :: 't' :: 't' :: 'h' :: pending) done

                c :: rest ->
                    spans rest (c :: pending) done

        inline text =
            spans (String.toList text) [] []

        render block =
            case block of
                Heading level title ->
                    let
                        size =
                            case level of
                                1 ->
                                    "cds--type-heading-04"

                                2 ->
                                    "cds--type-heading-03"

                                3 ->
                                    "cds--type-heading-02"

                                _ ->
                                    "cds--type-heading-01"
                    in
                    Html.node ("h" ++ String.fromInt (min 6 (level + 1))) [ class size ] (inline title)

                Paragraph text ->
                    Html.p [ class "cds--type-body-01" ] (inline text)

                Fence info lines ->
                    case Maybe.andThen embedded (widgetNamed info) of
                        Just drawn ->
                            Html.div [ class "w-md-widget", attribute "data-fence" info ] [ drawn ]

                        Nothing ->
                            fenced info lines

                Quote inner ->
                    Html.blockquote [ class "w-md-quote" ] (List.map render inner)

                Items order items ->
                    let
                        entry item =
                            Html.li [ class "cds--list__item" ]
                                ((case item.box of
                                    Plain ->
                                        []

                                    Unticked ->
                                        [ Html.node "x-icon" [ property "glyph" (Json.Encode.string "checkbox"), class "w-md-box" ] [] ]

                                    Ticked ->
                                        [ Html.node "x-icon" [ property "glyph" (Json.Encode.string "checkbox--checked"), class "w-md-box" ] [] ]
                                 )
                                    ++ inline item.text
                                    ++ List.map render item.nested
                                )
                    in
                    case order of
                        Bullet ->
                            Html.ul [ class "cds--list--unordered" ] (List.map entry items)

                        Numbered ->
                            Html.ol [ class "cds--list--ordered" ] (List.map entry items)

                Table header rows ->
                    tabled header rows

                Rule ->
                    Html.hr [ class "w-md-rule" ] []

        widgetNamed info =
            case String.words info of
                "widget" :: name :: _ ->
                    Just name

                _ ->
                    Nothing

        fenced info lines =
            if info == "suggestion" then
                Html.div [ class "w-md-suggestion" ]
                    [ Html.div [ class "cds--type-label-01 w-md-suggestion-title" ] [ Html.text "Suggested change" ]
                    , Html.pre [ class "w-md-pre" ] (List.map (\l -> Html.div [ class "w-md-added" ] [ Html.text ("+ " ++ l) ]) lines)
                    ]

            else
                Html.pre [ class "w-md-pre", attribute "data-language" info ] [ Html.code [] [ Html.text (String.join "\n" lines) ] ]

        tabled header rows =
            Html.div [ class "w-md-table" ]
                [ Html.table [ class "cds--data-table cds--data-table--sm" ]
                    [ Html.thead [] [ Html.tr [] (List.map (\cell -> Html.th [] [ Html.div [ class "cds--table-header-label" ] (inline cell) ]) header) ]
                    , Html.tbody [] (List.map (\row -> Html.tr [] (List.map (\cell -> Html.td [] (inline cell)) row)) rows)
                    ]
                ]
    in
    Html.div [ class "w-markdown" ] (List.map render (blocks (String.lines source)))
