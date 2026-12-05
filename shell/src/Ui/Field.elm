module Ui.Field exposing (Size(..), Validity(..), inlineChoice, inlineChoices, search, select, textInput)

{-| Carbon's text input and search (C-INPUT, C-SEARCH, C-P-FORM): a visible label, helper text, one validity at a time.
-}

import Html
import Html.Attributes exposing (attribute)
import Html.Events
import Json.Decode
import Json.Encode
import Ui


{-| Carbon's field sizes: 24, 32, 40 and 48 px.
-}
type Size
    = ExtraSmall
    | Small
    | Medium
    | Large


{-| A field's one validity: fine, invalid with why, or a warning with why.
-}
type Validity
    = Fine
    | Invalid String
    | Warn String


textInput : Size -> Validity -> { label : String, helper : String, placeholder : String, value : String, onInput : String -> msg } -> Ui.Block msg
textInput size validity field =
    Ui.embed
        (Html.node "cds-text-input"
            ([ attribute "size" (sizeName size)
             , attribute "label" field.label
             , attribute "helper-text" field.helper
             , attribute "placeholder" field.placeholder
             , Html.Attributes.property "value" (Json.Encode.string field.value)
             , Html.Events.on "input" (Json.Decode.map field.onInput (Json.Decode.at [ "target", "value" ] Json.Decode.string))
             ]
                ++ (case validity of
                        Fine ->
                            []

                        Invalid why ->
                            [ attribute "invalid" "", attribute "invalid-text" why ]

                        Warn why ->
                            [ attribute "warn" "", attribute "warn-text" why ]
                   )
            )
            []
        )


search : Size -> { label : String, placeholder : String, value : String, onSearch : String -> msg } -> Ui.Block msg
search size field =
    Ui.embed
        (Html.node "cds-search"
            [ attribute "size" (sizeName size)
            , attribute "label-text" field.label
            , attribute "placeholder" field.placeholder
            , attribute "close-button-label-text" "Clear"
            , Html.Attributes.property "value" (Json.Encode.string field.value)
            , Html.Events.on "cds-search-input" (Json.Decode.map field.onSearch (Json.Decode.at [ "detail", "value" ] Json.Decode.string))
            ]
            []
        )


select : Size -> { label : String, helper : String, picked : String, options : List { value : String, label : String }, onPick : String -> msg } -> Ui.Block msg
select size field =
    Ui.embed
        (Html.node "cds-select"
            [ attribute "size" (sizeName size)
            , attribute "label-text" field.label
            , attribute "helper-text" field.helper
            , attribute "value" field.picked
            , Html.Events.on "cds-select-selected" (Json.Decode.map field.onPick (Json.Decode.at [ "detail", "value" ] Json.Decode.string))
            ]
            (List.map (\option -> Html.node "cds-select-item" [ attribute "value" option.value, attribute "label" option.label ] [ Html.text option.label ]) field.options)
        )


inlineChoice : { label : String, picked : String, options : List String, onPick : String -> msg } -> Ui.Block msg
inlineChoice field =
    Ui.embed
        (Html.node "cds-dropdown"
            [ attribute "type" "inline"
            , attribute "size" "sm"
            , attribute "title-text" field.label
            , attribute "label" field.label
            , attribute "value" field.picked
            , attribute "autoalign" ""
            , Html.Events.on "cds-dropdown-selected" (Json.Decode.map field.onPick (Json.Decode.at [ "detail", "item", "value" ] Json.Decode.string))
            ]
            (List.map (\option -> Html.node "cds-dropdown-item" [ attribute "value" option, attribute "size" "sm" ] [ Html.text option ]) field.options)
        )


inlineChoices : { label : String, picked : List String, options : List String, onPick : String -> msg } -> Ui.Block msg
inlineChoices field =
    Ui.embed
        (Html.node "cds-multi-select"
            [ attribute "type" "inline"
            , attribute "size" "sm"
            , attribute "title-text" field.label
            , attribute "label" field.label
            , attribute "autoalign" ""
            , Html.Events.on "cds-multi-select-selected" (Json.Decode.map field.onPick (Json.Decode.at [ "target", "value" ] Json.Decode.string))
            ]
            (List.map
                (\option ->
                    Html.node "cds-multi-select-item"
                        (attribute "value" option :: attribute "size" "sm" :: List.map (\_ -> attribute "selected" "") (List.filter ((==) option) field.picked))
                        [ Html.text option ]
                )
                field.options
            )
        )


sizeName : Size -> String
sizeName size =
    case size of
        ExtraSmall ->
            "xs"

        Small ->
            "sm"

        Medium ->
            "md"

        Large ->
            "lg"
