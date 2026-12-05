module Ui.Lists exposing (ContainedKind(..), ContainedSize(..), Density(..), Edge(..), contained, structured)

{-| Carbon's structured list and contained list (C-SLIST, C-CLIST).
-}

import Html
import Html.Attributes exposing (attribute)
import Ui


{-| A structured list's rows: Carbon's default padding or condensed.
-}
type Density
    = Roomy
    | Condensed


{-| Whether a structured list keeps its side padding or runs flush to its container.
-}
type Edge
    = Inset
    | Flush


{-| A contained list on a page, or one disclosed inside a panel or a popover.
-}
type ContainedKind
    = OnPage
    | Disclosed


{-| Carbon's contained list row heights: 32, 40, 48 and 64 px.
-}
type ContainedSize
    = Small
    | Medium
    | Large
    | ExtraLarge


structured : Density -> Edge -> { columns : List String, rows : List (List (Ui.Block msg)) } -> Ui.Block msg
structured density edge list =
    Ui.embed
        (Html.node "cds-structured-list"
            ((case density of
                Roomy ->
                    []

                Condensed ->
                    [ attribute "condensed" "" ]
             )
                ++ (case edge of
                        Inset ->
                            []

                        Flush ->
                            [ attribute "flush" "" ]
                   )
            )
            [ Html.node "cds-structured-list-head"
                []
                [ Html.node "cds-structured-list-header-row"
                    []
                    (List.map (\name -> Html.node "cds-structured-list-header-cell" [] [ Html.text name ]) list.columns)
                ]
            , Html.node "cds-structured-list-body"
                []
                (List.map
                    (\cells ->
                        Html.node "cds-structured-list-row"
                            []
                            (List.map (\cell -> Html.node "cds-structured-list-cell" [] [ Ui.blockHtml cell ]) cells)
                    )
                    list.rows
                )
            ]
        )


contained : ContainedKind -> ContainedSize -> { label : String, items : List (Ui.Block msg) } -> Ui.Block msg
contained kind size list =
    Ui.embed
        (Html.node "cds-contained-list"
            [ attribute "label" list.label
            , attribute "kind"
                (case kind of
                    OnPage ->
                        "on-page"

                    Disclosed ->
                        "disclosed"
                )
            , attribute "size"
                (case size of
                    Small ->
                        "sm"

                    Medium ->
                        "md"

                    Large ->
                        "lg"

                    ExtraLarge ->
                        "xl"
                )
            ]
            (List.map (\item -> Html.node "cds-contained-list-item" [] [ Ui.blockHtml item ]) list.items)
        )
