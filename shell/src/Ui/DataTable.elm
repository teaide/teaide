module Ui.DataTable exposing (Size(..), Zebra(..), view)

{-| Carbon's data table (C-TABLE): one grid for the header and every row, so each column shares its x.
-}

import Html
import Html.Attributes exposing (attribute)
import Ui


{-| Carbon's table row heights: 24, 32, 40, 48 and 64 px.
-}
type Size
    = ExtraSmall
    | Small
    | Medium
    | Large
    | ExtraLarge


{-| Plain rows or Carbon's zebra stripes.
-}
type Zebra
    = Plain
    | Striped


view : Size -> Zebra -> { label : String, columns : List String, rows : List (List (Ui.Block msg)) } -> Ui.Block msg
view size zebra table =
    Ui.embed
        (Html.node "cds-table"
            ([ attribute "size"
                (case size of
                    ExtraSmall ->
                        "xs"

                    Small ->
                        "sm"

                    Medium ->
                        "md"

                    Large ->
                        "lg"

                    ExtraLarge ->
                        "xl"
                )
             , attribute "aria-label" table.label
             ]
                ++ (case zebra of
                        Plain ->
                            []

                        Striped ->
                            [ attribute "use-zebra-styles" "" ]
                   )
            )
            [ Html.node "cds-table-head"
                []
                [ Html.node "cds-table-header-row"
                    []
                    (List.map (\name -> Html.node "cds-table-header-cell" [] [ Html.text name ]) table.columns)
                ]
            , Html.node "cds-table-body"
                []
                (List.map
                    (\cells -> Html.node "cds-table-row" [] (List.map (\cell -> Html.node "cds-table-cell" [] [ Ui.blockHtml cell ]) cells))
                    table.rows
                )
            ]
        )
