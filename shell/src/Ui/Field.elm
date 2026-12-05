module Ui.Field exposing (Size(..), Validity(..), search, textInput)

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
