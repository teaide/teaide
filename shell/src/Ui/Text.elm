module Ui.Text exposing (Color(..), Rank(..), Token(..), heading, paragraph, run)

{-| Carbon's type tokens, productive and expressive, as text blocks (C-TYPE).
-}

import Html exposing (Html)
import Html.Attributes exposing (class)
import Ui


{-| A Carbon type token; the productive set inside panels, the expressive headings only on pages and start screens.
-}
type Token
    = Label01
    | Label02
    | HelperText01
    | Legal01
    | BodyCompact01
    | BodyCompact02
    | Body01
    | Body02
    | Code01
    | Code02
    | HeadingCompact01
    | HeadingCompact02
    | Heading01
    | Heading02
    | Heading03
    | Heading04
    | Heading05
    | Heading06
    | Heading07
    | FluidHeading03
    | FluidHeading04
    | FluidHeading05
    | FluidHeading06


{-| Carbon's text colour tokens: primary, secondary, the link colour and the support colours.
-}
type Color
    = Primary
    | Secondary
    | LinkColor
    | SuccessColor
    | WarningColor
    | ErrorColor


{-| A heading's rank in the document outline.
-}
type Rank
    = H1
    | H2
    | H3
    | H4


paragraph : Token -> String -> Ui.Block msg
paragraph token words =
    Ui.embed (Html.p [ class (tokenClass token) ] [ Html.text words ])


run : Token -> Color -> String -> Ui.Block msg
run token color words =
    Ui.embed
        (Html.span
            [ class
                (tokenClass token
                    ++ (case color of
                            Primary ->
                                ""

                            Secondary ->
                                " tone-muted"

                            LinkColor ->
                                " tone-accent"

                            SuccessColor ->
                                " tone-good"

                            WarningColor ->
                                " tone-attention"

                            ErrorColor ->
                                " tone-danger"
                       )
                )
            ]
            [ Html.text words ]
        )


heading : Rank -> Token -> String -> Ui.Block msg
heading rank token words =
    let
        element =
            case rank of
                H1 ->
                    Html.h1

                H2 ->
                    Html.h2

                H3 ->
                    Html.h3

                H4 ->
                    Html.h4
    in
    Ui.embed (element [ class (tokenClass token) ] [ Html.text words ])


tokenClass : Token -> String
tokenClass token =
    "cds--type-"
        ++ (case token of
                Label01 ->
                    "label-01"

                Label02 ->
                    "label-02"

                HelperText01 ->
                    "helper-text-01"

                Legal01 ->
                    "legal-01"

                BodyCompact01 ->
                    "body-compact-01"

                BodyCompact02 ->
                    "body-compact-02"

                Body01 ->
                    "body-01"

                Body02 ->
                    "body-02"

                Code01 ->
                    "code-01"

                Code02 ->
                    "code-02"

                HeadingCompact01 ->
                    "heading-compact-01"

                HeadingCompact02 ->
                    "heading-compact-02"

                Heading01 ->
                    "heading-01"

                Heading02 ->
                    "heading-02"

                Heading03 ->
                    "heading-03"

                Heading04 ->
                    "heading-04"

                Heading05 ->
                    "heading-05"

                Heading06 ->
                    "heading-06"

                Heading07 ->
                    "heading-07"

                FluidHeading03 ->
                    "fluid-heading-03"

                FluidHeading04 ->
                    "fluid-heading-04"

                FluidHeading05 ->
                    "fluid-heading-05"

                FluidHeading06 ->
                    "fluid-heading-06"
           )
