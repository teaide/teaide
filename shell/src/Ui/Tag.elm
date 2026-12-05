module Ui.Tag exposing (Color(..), Size(..), view)

{-| Carbon's read-only tag (C-TAG): a label, never a button.
-}

import Html
import Html.Attributes exposing (attribute)
import Ui


{-| Carbon's tag colours.
-}
type Color
    = Red
    | Magenta
    | Purple
    | Blue
    | Cyan
    | Teal
    | Green
    | Gray
    | CoolGray
    | WarmGray
    | HighContrast
    | Outline


{-| Carbon's tag sizes: 18, 24 and 32 px.
-}
type Size
    = Small
    | Medium
    | Large


view : Size -> Color -> String -> Ui.Block msg
view size color label =
    Ui.embed
        (Html.node "cds-tag"
            [ attribute "size"
                (case size of
                    Small ->
                        "sm"

                    Medium ->
                        "md"

                    Large ->
                        "lg"
                )
            , attribute "type"
                (case color of
                    Red ->
                        "red"

                    Magenta ->
                        "magenta"

                    Purple ->
                        "purple"

                    Blue ->
                        "blue"

                    Cyan ->
                        "cyan"

                    Teal ->
                        "teal"

                    Green ->
                        "green"

                    Gray ->
                        "gray"

                    CoolGray ->
                        "cool-gray"

                    WarmGray ->
                        "warm-gray"

                    HighContrast ->
                        "high-contrast"

                    Outline ->
                        "outline"
                )
            ]
            [ Html.text label ]
        )
