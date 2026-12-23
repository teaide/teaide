module Ui.DataTable exposing (Cell(..), Paging(..), Row, Selection(..), Side(..), Size(..), Zebra(..), reading, search, searching, toolbar, view)

{-| Carbon's data table (C-TABLE): one grid for the header and every row, so each column shares its x; its title,
description and toolbar above, radio selection, and Carbon pagination under it once the rows pass a page.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class)
import Html.Events
import Html.Keyed
import Json.Decode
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


{-| Rows the person only reads, or rows they pick one of with a radio button.
-}
type Selection msg
    = Unselectable
    | RadioRows { name : String, picked : String, onPick : String -> msg }


{-| Every row at once, or pages of this many rows under a Carbon pagination.
-}
type Paging
    = AllRows
    | PagesOf Int


{-| A row and the key that keeps its place when rows move.
-}
type alias Row msg =
    { key : String, cells : List (Ui.Block msg) }


{-| Where a read-only table's column stands its words.
-}
type Side
    = AtStart
    | AtEnd


{-| A read-only table's cell: words, a figure or a name of the machine's in Plex Mono, or nothing to show.
-}
type Cell msg
    = Prose (List (Html msg))
    | Mono (List (Html msg))
    | Absent String


reading : { label : String, columns : List { title : List (Html msg), side : Side }, rows : List (List (Cell msg)) } -> Html msg
reading table =
    let
        sided side =
            case side of
                AtStart ->
                    []

                AtEnd ->
                    [ attribute "data-side" "end" ]

        cell column drawn =
            case drawn of
                Prose words ->
                    Html.td (sided column.side) words

                Mono words ->
                    Html.td (attribute "data-face" "mono" :: sided column.side) words

                Absent words ->
                    Html.td (attribute "data-face" "absent" :: sided column.side) [ Html.text words ]
    in
    Html.div [ class "ra-block ra-table", attribute "tabindex" "0", attribute "role" "region", attribute "aria-label" ("Table: " ++ table.label) ]
        [ Html.table [ class "cds--data-table cds--data-table--md" ]
            [ Html.thead [] [ Html.tr [] (List.map (\column -> Html.th (attribute "scope" "col" :: sided column.side) [ Html.div [ class "cds--table-header-label" ] column.title ]) table.columns) ]
            , Html.tbody [] (List.map (\row -> Html.tr [] (List.map2 cell table.columns row)) table.rows)
            ]
        ]


view :
    Size
    -> Zebra
    -> Selection msg
    -> Paging
    -> { label : String, title : String, description : String, toolbar : List (Ui.Block msg), columns : List String, rows : List (Row msg) }
    -> Ui.Block msg
view size zebra selection paging table =
    let
        count =
            List.length table.rows

        perPage =
            case paging of
                AllRows ->
                    count

                PagesOf rows ->
                    max 1 rows

        selectionName =
            case selection of
                Unselectable ->
                    []

                RadioRows radio ->
                    [ attribute "selection-name" radio.name ]

        rowFacts index row =
            attribute "data-key" row.key
                :: attribute "selection-label" row.key
                :: selectionName
                ++ (case selection of
                        RadioRows radio ->
                            if radio.picked == row.key then
                                [ attribute "selected" "" ]

                            else
                                []

                        Unselectable ->
                            []
                   )
                ++ (if count <= perPage then
                        []

                    else if index < perPage then
                        [ attribute "data-paged" "" ]

                    else
                        [ attribute "data-paged" "", attribute "hidden" "" ]
                   )

        header name =
            Html.node "cds-table-header-cell"
                []
                [ if String.isEmpty name then
                    Html.node "span" [ Html.Attributes.class "cds--visually-hidden" ] [ Html.text "Actions" ]

                  else
                    Html.text name
                ]

        slotted slot tag words =
            if String.isEmpty words then
                []

            else
                [ Html.node tag [ attribute "slot" slot ] [ Html.text words ] ]

        drawn =
            Html.node "cds-table"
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
                    ++ (case selection of
                            Unselectable ->
                                []

                            RadioRows radio ->
                                [ attribute "is-selectable" ""
                                , attribute "radio" ""
                                , Html.Events.on "cds-table-row-change-selection"
                                    (Json.Decode.map2 Tuple.pair
                                        (Json.Decode.at [ "detail", "selected" ] Json.Decode.bool)
                                        (Json.Decode.at [ "target", "dataset", "key" ] Json.Decode.string)
                                        |> Json.Decode.andThen
                                            (\( selected, key ) ->
                                                if selected then
                                                    Json.Decode.succeed (radio.onPick key)

                                                else
                                                    Json.Decode.fail key
                                            )
                                    )
                                ]
                       )
                )
                (slotted "title" "cds-table-header-title" table.title
                    ++ slotted "description" "cds-table-header-description" table.description
                    ++ (if List.isEmpty table.toolbar then
                            []

                        else
                            [ toolbarHtml [ attribute "slot" "toolbar", attribute "aria-label" ("Toolbar of " ++ table.label) ] table.toolbar ]
                       )
                    ++ [ Html.node "cds-table-head" [] [ Html.node "cds-table-header-row" selectionName (List.map header table.columns) ]
                       , Html.Keyed.node "cds-table-body"
                            []
                            (List.indexedMap
                                (\index row -> ( row.key, Html.node "cds-table-row" (rowFacts index row) (List.map (\cell -> Html.node "cds-table-cell" [] [ Ui.blockHtml cell ]) row.cells) ))
                                table.rows
                            )
                       ]
                )
    in
    Ui.embed
        (if count <= perPage then
            drawn

         else
            Html.node "x-paged"
                []
                [ drawn
                , Html.node "cds-pagination"
                    [ attribute "page-size" (String.fromInt perPage), attribute "total-items" (String.fromInt count), attribute "size" "sm" ]
                    (List.map (\rows -> Html.node "cds-select-item" [ attribute "value" (String.fromInt rows) ] [ Html.text (String.fromInt rows) ]) [ perPage, 2 * perPage, 5 * perPage ])
                ]
        )


toolbar : String -> List (Ui.Block msg) -> Ui.Block msg
toolbar label items =
    Ui.embed (toolbarHtml [ attribute "aria-label" label ] items)


toolbarHtml : List (Html.Attribute msg) -> List (Ui.Block msg) -> Html.Html msg
toolbarHtml placing items =
    Html.node "cds-table-toolbar"
        (placing ++ [ attribute "size" "sm" ])
        [ Html.node "cds-table-toolbar-content" [ attribute "size" "sm" ] (List.map Ui.blockHtml items) ]


searching : String -> (String -> msg) -> Ui.Block msg
searching placeholder onSearch =
    Ui.embed
        (Html.node "cds-table-toolbar-search"
            [ attribute "persistent" ""
            , attribute "size" "sm"
            , attribute "placeholder" placeholder
            , attribute "label-text" placeholder
            , attribute "close-button-label-text" "Clear"
            , Html.Events.on "cds-search-input" (Json.Decode.map onSearch (Json.Decode.at [ "detail", "value" ] Json.Decode.string))
            ]
            []
        )


search : String -> Ui.Block msg
search placeholder =
    Ui.embed
        (Html.node "cds-table-toolbar-search"
            [ attribute "persistent" "", attribute "size" "sm", attribute "placeholder" placeholder, attribute "label-text" placeholder ]
            []
        )
