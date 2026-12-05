module Ui.Disclosure exposing (Alignment(..), Openness(..), Size(..), TreeSize(..), Tree(..), accordion, tree)

{-| Carbon's accordion and tree view (C-ACCORDION, C-TREE, C-P-DISCLOSE).
-}

import Html
import Html.Attributes exposing (attribute)
import Html.Events
import Json.Decode
import Json.Encode
import Ui


{-| Carbon's accordion heading heights: 32, 40 and 48 px.
-}
type Size
    = Small
    | Medium
    | Large


{-| Where an accordion's chevron sits.
-}
type Alignment
    = ChevronEnd
    | ChevronStart


{-| Whether a disclosure is open.
-}
type Openness
    = Open
    | Shut


{-| Carbon's tree row heights: 24 and 32 px.
-}
type TreeSize
    = ExtraSmallTree
    | SmallTree


{-| A tree node: a leaf, or a branch with its openness and children, each named by a key.
-}
type Tree
    = Leaf { key : String, label : String }
    | Branch { key : String, label : String, openness : Openness, children : List Tree }


accordion : Size -> Alignment -> List { title : String, openness : Openness, body : List (Ui.Block msg) } -> Ui.Block msg
accordion size alignment items =
    Ui.embed
        (Html.node "cds-accordion"
            [ attribute "size"
                (case size of
                    Small ->
                        "sm"

                    Medium ->
                        "md"

                    Large ->
                        "lg"
                )
            , attribute "alignment"
                (case alignment of
                    ChevronEnd ->
                        "end"

                    ChevronStart ->
                        "start"
                )
            ]
            (List.map
                (\item ->
                    Html.node "cds-accordion-item"
                        (Html.Attributes.property "title" (Json.Encode.string item.title)
                            :: (case item.openness of
                                    Open ->
                                        [ attribute "open" "" ]

                                    Shut ->
                                        []
                               )
                        )
                        (List.map Ui.blockHtml item.body)
                )
                items
            )
        )


tree : TreeSize -> { label : String, picked : String, nodes : List Tree, onPick : String -> msg } -> Ui.Block msg
tree size view =
    let
        node each =
            case each of
                Leaf leaf ->
                    Html.node "cds-tree-node" (facts leaf.key leaf.label) []

                Branch branch ->
                    Html.node "cds-tree-node"
                        (facts branch.key branch.label
                            ++ (case branch.openness of
                                    Open ->
                                        [ attribute "is-expanded" "" ]

                                    Shut ->
                                        []
                               )
                        )
                        (List.map node branch.children)

        facts key label =
            attribute "label" label
                :: attribute "data-key" key
                :: (if key == view.picked then
                        [ attribute "selected" "" ]

                    else
                        []
                   )
    in
    Ui.embed
        (Html.node "cds-tree-view"
            [ attribute "label" view.label
            , attribute "hide-label" ""
            , attribute "size"
                (case size of
                    ExtraSmallTree ->
                        "xs"

                    SmallTree ->
                        "sm"
                )
            , Html.Events.on "cds-tree-node-selected" (Json.Decode.map view.onPick (Json.Decode.at [ "target", "dataset", "key" ] Json.Decode.string))
            ]
            (List.map node view.nodes)
        )

