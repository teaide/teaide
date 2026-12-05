module Ui.Content exposing (Snippet(..), Tip(..), clickableTile, codeSnippet, definition, tile, toggletip)

{-| Carbon's tile, code snippet, definition tooltip and toggletip (C-TILE, C-SNIPPET, C-TOOLTIP); never a native `title`.
-}

import Html
import Html.Attributes exposing (attribute)
import Html.Events
import Ui


{-| Carbon's code snippet kinds.
-}
type Snippet
    = Inline
    | Single
    | Multi


{-| Where a toggletip's bubble opens.
-}
type Tip
    = Above
    | Below
    | Before
    | After


tile : List (Ui.Block msg) -> Ui.Block msg
tile blocks =
    Ui.embed (Html.node "cds-tile" [] (List.map Ui.blockHtml blocks))


clickableTile : msg -> List (Ui.Block msg) -> Ui.Block msg
clickableTile onPress blocks =
    Ui.embed (Html.node "cds-clickable-tile" [ Html.Events.onClick onPress ] (List.map Ui.blockHtml blocks))


codeSnippet : Snippet -> String -> Ui.Block msg
codeSnippet kind code =
    Ui.embed
        (Html.node "cds-code-snippet"
            [ attribute "type"
                (case kind of
                    Inline ->
                        "inline"

                    Single ->
                        "single"

                    Multi ->
                        "multi"
                )
            ]
            [ Html.text code ]
        )


definition : String -> String -> Ui.Block msg
definition term meaning =
    Ui.embed
        (Html.node "cds-definition-tooltip"
            []
            [ Html.text term, Html.node "span" [ attribute "slot" "definition" ] [ Html.text meaning ] ]
        )


toggletip : Tip -> { label : String, body : String } -> Ui.Block msg
toggletip tip words =
    Ui.embed
        (Html.node "cds-toggletip"
            [ attribute "button-label" words.label
            , attribute "alignment"
                (case tip of
                    Above ->
                        "top"

                    Below ->
                        "bottom"

                    Before ->
                        "left"

                    After ->
                        "right"
                )
            ]
            [ Html.node "p" [ attribute "slot" "body-text" ] [ Html.text words.body ] ]
        )
