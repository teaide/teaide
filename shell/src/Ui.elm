module Ui exposing
    ( Block
    , Column
    , Grid
    , Ground(..)
    , Gutter(..)
    , Large(..)
    , Level(..)
    , Medium(..)
    , Orientation(..)
    , Small(..)
    , Spans(..)
    , Step(..)
    , Width(..)
    , blockHtml
    , column
    , embed
    , grid
    , keyedStack
    , gridHtml
    , layer
    , nestedGrid
    , spanClasses
    , stack
    , subgrid
    )

{-| Carbon's own Grid, Column, Stack and Layer in Elm, nothing invented (docs/design/carbon/grid.md, spacing.md).
-}

import Html exposing (Html)
import Html.Attributes exposing (class)
import Html.Keyed


{-| A Carbon 2x Grid (`cds--css-grid`), the frame of a region.
-}
type Grid msg
    = Grid (Html msg)


{-| A column of a grid or of a subgrid; it exists only inside one.
-}
type Column msg
    = Column (Html msg)


{-| What a column or a stack holds: a stack, a layer, a Carbon component, or an embedded IDE surface.
-}
type Block msg
    = Block (Html msg)


{-| The 2x Grid's gutter modes: 32 px, 16 px, 1 px.
-}
type Gutter
    = Wide
    | Narrow
    | Condensed


{-| Whether the grid keeps its maximum width (99 rem) or spans the whole region.
-}
type Width
    = Contained
    | FullWidth


{-| Columns at the `sm` breakpoint (4 columns); `SmHidden` hides the column there.
-}
type Small
    = SmHidden
    | Sm1
    | Sm2
    | Sm3
    | Sm4


{-| Columns at the `md` breakpoint (8 columns).
-}
type Medium
    = MdHidden
    | Md1
    | Md2
    | Md3
    | Md4
    | Md5
    | Md6
    | Md7
    | Md8


{-| Columns at the `lg` breakpoint and up (16 columns; `xlg` and `max` keep it).
-}
type Large
    = LgHidden
    | Lg1
    | Lg2
    | Lg3
    | Lg4
    | Lg5
    | Lg6
    | Lg7
    | Lg8
    | Lg9
    | Lg10
    | Lg11
    | Lg12
    | Lg13
    | Lg14
    | Lg15
    | Lg16


{-| A column's span at `sm`, `md` and `lg`.
-}
type Spans
    = Spans Small Medium Large


{-| Carbon's Stack orientations.
-}
type Orientation
    = Vertical
    | Horizontal


{-| Carbon's spacing scale: 2, 4, 8, 12, 16, 24, 32, 40, 48, 64, 80, 96 and 160 px.
-}
type Step
    = Spacing01
    | Spacing02
    | Spacing03
    | Spacing04
    | Spacing05
    | Spacing06
    | Spacing07
    | Spacing08
    | Spacing09
    | Spacing10
    | Spacing11
    | Spacing12
    | Spacing13


{-| Carbon's three layers.
-}
type Level
    = One
    | Two
    | Three


{-| Whether a layer paints its `$layer` background or only sets the tokens for what it holds.
-}
type Ground
    = Transparent
    | WithBackground


grid : Gutter -> Width -> List (Column msg) -> Grid msg
grid gutter width columns =
    let
        mode =
            case gutter of
                Wide ->
                    []

                Narrow ->
                    [ "cds--css-grid--narrow" ]

                Condensed ->
                    [ "cds--css-grid--condensed" ]

        span =
            case width of
                Contained ->
                    []

                FullWidth ->
                    [ "cds--css-grid--full-width" ]
    in
    Grid (Html.div [ class (String.join " " ("cds--css-grid" :: mode ++ span)) ] (List.map columnHtml columns))


column : Spans -> List (Block msg) -> Column msg
column spans blocks =
    Column (Html.div [ class (spanClasses spans) ] (List.map blockHtml blocks))


subgrid : Spans -> Gutter -> List (Column msg) -> Column msg
subgrid spans gutter columns =
    let
        mode =
            case gutter of
                Wide ->
                    "cds--subgrid cds--subgrid--wide"

                Narrow ->
                    "cds--subgrid cds--subgrid--narrow"

                Condensed ->
                    "cds--subgrid cds--subgrid--condensed"
    in
    Column (Html.div [ class (spanClasses spans) ] [ Html.div [ class mode ] (List.map columnHtml columns) ])


nestedGrid : Gutter -> List (Column msg) -> Block msg
nestedGrid gutter columns =
    let
        mode =
            case gutter of
                Wide ->
                    "cds--subgrid cds--subgrid--wide cds--subgrid--with-row-gap"

                Narrow ->
                    "cds--subgrid cds--subgrid--narrow cds--subgrid--with-row-gap"

                Condensed ->
                    "cds--subgrid cds--subgrid--condensed cds--subgrid--with-row-gap"
    in
    Block (Html.div [ class "ui-grid" ] [ Html.div [ class mode ] (List.map columnHtml columns) ])


stack : Orientation -> Step -> List (Block msg) -> Block msg
stack orientation step blocks =
    Block (Html.div [ class (stackClasses orientation step) ] (List.map blockHtml blocks))


keyedStack : Orientation -> Step -> List ( String, Block msg ) -> Block msg
keyedStack orientation step blocks =
    Block (Html.Keyed.node "div" [ class (stackClasses orientation step) ] (List.map (\( key, block ) -> ( key, blockHtml block )) blocks))


stackClasses : Orientation -> Step -> String
stackClasses orientation step =
    let
        direction =
            case orientation of
                Vertical ->
                    "cds--stack-vertical"

                Horizontal ->
                    "cds--stack-horizontal"

        scale =
            case step of
                Spacing01 ->
                    1

                Spacing02 ->
                    2

                Spacing03 ->
                    3

                Spacing04 ->
                    4

                Spacing05 ->
                    5

                Spacing06 ->
                    6

                Spacing07 ->
                    7

                Spacing08 ->
                    8

                Spacing09 ->
                    9

                Spacing10 ->
                    10

                Spacing11 ->
                    11

                Spacing12 ->
                    12

                Spacing13 ->
                    13
    in
    direction ++ " cds--stack-scale-" ++ String.fromInt scale


layer : Level -> Ground -> List (Block msg) -> Block msg
layer level ground blocks =
    let
        name =
            case level of
                One ->
                    "cds--layer-one"

                Two ->
                    "cds--layer-two"

                Three ->
                    "cds--layer-three"

        paint =
            case ground of
                Transparent ->
                    ""

                WithBackground ->
                    " cds--layer__with-background"
    in
    Block (Html.div [ class (name ++ paint) ] (List.map blockHtml blocks))


embed : Html msg -> Block msg
embed html =
    Block html


gridHtml : Grid msg -> Html msg
gridHtml (Grid html) =
    html


blockHtml : Block msg -> Html msg
blockHtml (Block html) =
    html


columnHtml : Column msg -> Html msg
columnHtml (Column html) =
    html


spanClasses : Spans -> String
spanClasses (Spans small medium large) =
    let
        sm =
            case small of
                SmHidden ->
                    0

                Sm1 ->
                    1

                Sm2 ->
                    2

                Sm3 ->
                    3

                Sm4 ->
                    4

        md =
            case medium of
                MdHidden ->
                    0

                Md1 ->
                    1

                Md2 ->
                    2

                Md3 ->
                    3

                Md4 ->
                    4

                Md5 ->
                    5

                Md6 ->
                    6

                Md7 ->
                    7

                Md8 ->
                    8

        lg =
            case large of
                LgHidden ->
                    0

                Lg1 ->
                    1

                Lg2 ->
                    2

                Lg3 ->
                    3

                Lg4 ->
                    4

                Lg5 ->
                    5

                Lg6 ->
                    6

                Lg7 ->
                    7

                Lg8 ->
                    8

                Lg9 ->
                    9

                Lg10 ->
                    10

                Lg11 ->
                    11

                Lg12 ->
                    12

                Lg13 ->
                    13

                Lg14 ->
                    14

                Lg15 ->
                    15

                Lg16 ->
                    16
    in
    "cds--css-grid-column cds--sm:col-span-"
        ++ String.fromInt sm
        ++ " cds--md:col-span-"
        ++ String.fromInt md
        ++ " cds--lg:col-span-"
        ++ String.fromInt lg
