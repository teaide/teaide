module Ui.Content exposing (Copying(..), Maker(..), Media(..), Snippet(..), Start(..), Tip(..), Typeface(..), aiLabel, madeBy, clickableTile, code, codeSnippet, definition, media, shortName, tile, toggletip, tooltip, truncated)

{-| Carbon's tile, code snippet, tooltip, definition tooltip and toggletip (C-TILE, C-SNIPPET, C-TOOLTIP); never a native `title`.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import Ui
import Ui.Text


{-| Who made a block: TeaIDE or a person, or an agent, whose block carries Carbon's AI label read as these words (C-AI-GEN-1).
-}
type Maker
    = Made
    | AgentMade String


{-| What a widget plays or shows from an address.
-}
type Media
    = Sound
    | Photo
    | Film


{-| A sound or a film the person's own press loaded, at that press's turn: starting on their screen, held by their browser until they press play, or not loaded here.
-}
type Start
    = Starting Int
    | Held Int
    | Unplayable Int


{-| Carbon's code snippet kinds.
-}
type Snippet
    = Inline
    | Single
    | Multi


{-| Whether a code snippet offers its copy button.
-}
type Copying
    = WithCopy
    | WithoutCopy


{-| Where a tooltip's or a toggletip's bubble opens.
-}
type Tip
    = Above
    | Below
    | Before
    | After


{-| The face truncated words keep: body text or code.
-}
type Typeface
    = Prose
    | Mono


tile : List (Ui.Block msg) -> Ui.Block msg
tile blocks =
    Ui.embed (Html.node "cds-tile" [] (List.map Ui.blockHtml blocks))


clickableTile : msg -> List (Ui.Block msg) -> Ui.Block msg
clickableTile onPress blocks =
    Ui.embed (Html.node "cds-clickable-tile" [ Html.Events.onClick onPress ] (List.map Ui.blockHtml blocks))


codeSnippet : Snippet -> Copying -> String -> Ui.Block msg
codeSnippet kind copying code =
    Ui.embed
        (Html.node "cds-code-snippet"
            (attribute "type"
                (case kind of
                    Inline ->
                        "inline"

                    Single ->
                        "single"

                    Multi ->
                        "multi"
                )
                :: (case copying of
                        WithCopy ->
                            []

                        WithoutCopy ->
                            [ attribute "hide-copy-button" "" ]
                   )
            )
            [ Html.text code ]
        )


madeBy : Maker -> List (Html msg)
madeBy maker =
    case maker of
        Made ->
            []

        AgentMade words ->
            [ Html.node "cds-ai-label" [ attribute "size" "mini", attribute "kind" "inline", attribute "aria-label" words ] [] ]


aiLabel : Tip -> { label : String, title : String, body : String } -> Ui.Block msg
aiLabel tip words =
    Ui.embed
        (Html.node "cds-ai-label"
            [ attribute "size" "xs"
            , attribute "aria-label" words.label
            , attribute "alignment"
                (case tip of
                    Above ->
                        "top"

                    Below ->
                        "bottom-right"

                    Before ->
                        "left"

                    After ->
                        "right"
                )
            ]
            [ Html.div [ attribute "slot" "body-text" ]
                [ Html.p [ Html.Attributes.class "cds--type-label-01" ] [ Html.text words.label ]
                , Html.p [ Html.Attributes.class "cds--type-heading-compact-02" ] [ Html.text words.title ]
                , Html.p [ Html.Attributes.class "cds--type-body-01" ] [ Html.text words.body ]
                ]
            ]
        )


code : String -> Ui.Block msg
code words =
    Ui.embed (Html.code [ Html.Attributes.class "cds--type-code-01" ] [ Html.text words ])


truncated : Typeface -> String -> Ui.Block msg
truncated typeface words =
    Ui.embed
        (Html.node "cds-truncated-text"
            [ Html.Attributes.class
                (case typeface of
                    Prose ->
                        "cds--type-body-compact-01"

                    Mono ->
                        "cds--type-code-01"
                )
            , Html.Attributes.attribute "value" words
            , Html.Attributes.attribute "lines" "1"
            , Html.Attributes.attribute "autoalign" ""
            ]
            []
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


tooltip : Tip -> { key : String, label : String } -> (Html.Attribute msg -> Html msg) -> Html msg
tooltip tip words trigger =
    Html.node "cds-tooltip"
        [ attribute "align"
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
        , attribute "autoalign" ""
        ]
        [ trigger (attribute "aria-describedby" (words.key ++ "-tip"))
        , Html.node "cds-tooltip-content" [ Html.Attributes.id (words.key ++ "-tip") ] [ Html.text words.label ]
        ]


shortName : { key : String, label : String } -> Html msg
shortName words =
    let
        most =
            18

        ( short, _ ) =
            List.foldl
                (\word ( kept, room ) ->
                    if String.isEmpty kept then
                        ( String.left (most - 1) word, most - 1 - String.length word )

                    else if 1 + String.length word <= room then
                        ( kept ++ " " ++ word, room - 1 - String.length word )

                    else
                        ( kept, -1 )
                )
                ( "", most - 1 )
                (String.words words.label)
    in
    if String.length words.label <= most then
        Html.text words.label

    else
        tooltip Below { key = words.key, label = words.label } (\described -> Html.span [ described ] [ Html.text (short ++ "…") ])


media : Media -> { address : String, label : String, start : Maybe Start, started : Start -> msg } -> Html msg
media kind { address, label, start, started } =
    let
        player tag heard missing =
            let
                turned turn =
                    Html.Attributes.property "turn" (Encode.int turn)

                said words =
                    [ Ui.blockHtml (Ui.Text.paragraph Ui.Text.HelperText01 words) ]

                ( wrapper, own, after ) =
                    case start of
                        Just (Starting turn) ->
                            ( [ turned turn, Html.Events.on "media-held" (Decode.succeed (started (Held turn))), Html.Events.on "media-unplayable" (Decode.succeed (started (Unplayable turn))) ], [], [] )

                        Just (Held turn) ->
                            ( [ turned turn ], [ Html.Events.on "play" (Decode.succeed (started (Starting turn))) ], said heard )

                        Just (Unplayable turn) ->
                            ( [ turned turn ], [], said missing )

                        Nothing ->
                            ( [], [], [] )
            in
            Html.node "x-media"
                (Html.Attributes.property "address" (Encode.string address) :: wrapper)
                (Html.node tag ([ attribute "class" "ui-media", attribute "controls" "", attribute "playsinline" "", attribute "preload" "metadata", attribute "src" address, attribute "aria-label" label ] ++ own) [] :: after)
    in
    case kind of
        Sound ->
            player "audio" "Press play to hear it." "This sound did not load here."

        Film ->
            player "video" "Press play to watch it." "This video did not load here."

        Photo ->
            Html.node "x-media" [ Html.Attributes.property "address" (Encode.string address) ] [ Html.img [ attribute "class" "ui-media", attribute "src" address, attribute "alt" label, attribute "referrerpolicy" "no-referrer" ] [] ]
