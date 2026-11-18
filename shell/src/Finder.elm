module Finder exposing (Actions, Choice(..), Finder, Found(..), Target, chosen, count, symbolsDecoder, view)

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import Modal


type Choice
    = Browsing
    | OpenFirstWhenAnswered


{-| A definition the language server found by name.
-}
type alias Symbol =
    { name : String, kind : String, path : String, line : Int, column : Int }


{-| What the last answered query found: paths for a part of a path, symbols for # and a name.
-}
type Found
    = Paths (List String)
    | Symbols (List Symbol)


{-| What Enter opens: a file, and where in it.
-}
type alias Target =
    { path : String, at : Maybe { line : Int, column : Int } }


type alias Finder =
    { query : String, answered : Maybe String, found : Found, chosen : Int, choice : Choice }


type alias Actions msg =
    { typed : String -> msg, pick : Target -> msg, close : msg, submit : msg }


targets : Found -> List Target
targets found =
    case found of
        Paths paths ->
            List.map (\path -> { path = path, at = Nothing }) paths

        Symbols symbols ->
            List.map (\symbol -> { path = symbol.path, at = Just { line = symbol.line, column = symbol.column } }) symbols


chosen : Finder -> Maybe Target
chosen finder =
    if finder.answered == Just finder.query then
        List.head (List.drop finder.chosen (targets finder.found))

    else
        Nothing


count : Finder -> Int
count finder =
    List.length (targets finder.found)


symbolsDecoder : Decode.Decoder Found
symbolsDecoder =
    Decode.map Symbols
        (Decode.field "symbols"
            (Decode.list
                (Decode.map5 Symbol
                    (Decode.field "name" Decode.string)
                    (Decode.field "kind" Decode.string)
                    (Decode.field "path" Decode.string)
                    (Decode.field "line" Decode.int)
                    (Decode.field "column" Decode.int)
                )
            )
        )


view : Actions msg -> Finder -> Html msg
view actions finder =
    let
        option index target content =
            Html.div
                [ class
                    (if index == finder.chosen then
                        "cds--list-box__menu-item cds--list-box__menu-item--highlighted"

                     else
                        "cds--list-box__menu-item"
                    )
                , attribute "role" "option"
                , attribute "aria-selected"
                    (if index == finder.chosen then
                        "true"

                     else
                        "false"
                    )
                , Html.Events.onClick (actions.pick target)
                ]
                [ Html.div [ class "cds--list-box__menu-item__option" ] content ]

        options =
            case finder.found of
                Paths paths ->
                    List.indexedMap (\index path -> option index { path = path, at = Nothing } [ Html.span [ class "cds--type-code-02" ] [ Html.text path ] ]) paths

                Symbols symbols ->
                    List.indexedMap
                        (\index symbol ->
                            option index
                                { path = symbol.path, at = Just { line = symbol.line, column = symbol.column } }
                                [ Html.span [ class "cds--type-code-02" ] [ Html.text symbol.name ]
                                , Html.span [ class "cds--type-label-01 tone-muted" ] [ Html.text ("  " ++ symbol.kind ++ " · " ++ symbol.path ++ ":" ++ String.fromInt symbol.line) ]
                                ]
                        )
                        symbols
    in
    Modal.view { name = "finder", label = "Project files", heading = "Find a file or a symbol", size = Modal.Medium, close = actions.close }
        [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
            [ Html.node "cds-search"
                [ id "file-search"
                , attribute "size" "md"
                , attribute "label-text" "Path or # and a symbol"
                , attribute "placeholder" "Part of a path, for example router; # and a name for a symbol"
                , attribute "close-button-label-text" "Clear"
                , attribute "data-modal-primary-focus" ""
                , property "value" (Encode.string finder.query)
                , Html.Events.on "cds-search-input" (Decode.map actions.typed (Decode.at [ "detail", "value" ] Decode.string))
                , Html.Events.on "keydown"
                    (Decode.field "key" Decode.string
                        |> Decode.andThen
                            (\key ->
                                if key == "Enter" then
                                    Decode.succeed actions.submit

                                else
                                    Decode.fail key
                            )
                    )
                ]
                []
            , case options of
                [] ->
                    if finder.answered == Just finder.query then
                        Html.node "clabs-empty-state"
                            [ attribute "title"
                                (case finder.found of
                                    Paths _ ->
                                        "No matching files"

                                    Symbols _ ->
                                        "No matching symbols"
                                )
                            , attribute "subtitle" "Try a shorter or different part of the name."
                            , attribute "kind" "notFound"
                            , attribute "size" "sm"
                            ]
                            []

                    else
                        Html.text ""

                _ ->
                    Html.div [ class "cds--list-box cds--list-box--expanded w-results" ]
                        [ Html.div [ class "cds--list-box__menu", attribute "role" "listbox", attribute "aria-label" "Results" ] options ]
            , Html.p [ class "cds--type-helper-text-01 tone-muted" ] [ Html.text "↑ ↓ to choose · Enter to open · # finds a symbol · Esc to close" ]
            ]
        ]
        []
