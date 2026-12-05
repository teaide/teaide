module Ui.Status exposing (Loading(..), ProgressSize(..), SkeletonKind(..), inlineLoading, progress, skeleton)

{-| Carbon's loading states (C-LOADING, C-SKELETON, C-PROGRESS, C-P-LOADING): bounded, and saying what they wait for.
-}

import Html
import Html.Attributes exposing (attribute)
import Ui


{-| What an inline loading shows.
-}
type Loading
    = Active
    | Finished
    | Failed
    | Inactive


{-| A skeleton's shape: one line of text, or a heading.
-}
type SkeletonKind
    = Line
    | Heading


{-| Carbon's progress bar heights: small 4 px and big 8 px.
-}
type ProgressSize
    = SmallBar
    | BigBar


inlineLoading : Loading -> String -> Ui.Block msg
inlineLoading loading label =
    Ui.embed
        (Html.node "cds-inline-loading"
            [ attribute "status"
                (case loading of
                    Active ->
                        "active"

                    Finished ->
                        "finished"

                    Failed ->
                        "error"

                    Inactive ->
                        "inactive"
                )
            ]
            [ Html.text label ]
        )


skeleton : SkeletonKind -> Ui.Block msg
skeleton kind =
    Ui.embed
        (Html.node "cds-skeleton-text"
            (case kind of
                Line ->
                    []

                Heading ->
                    [ attribute "type" "heading" ]
            )
            []
        )


progress : ProgressSize -> { label : String, helper : String, value : Int, max : Int } -> Ui.Block msg
progress size bar =
    Ui.embed
        (Html.node "cds-progress-bar"
            [ attribute "size"
                (case size of
                    SmallBar ->
                        "small"

                    BigBar ->
                        "big"
                )
            , attribute "label" bar.label
            , attribute "helper-text" bar.helper
            , attribute "value" (String.fromInt bar.value)
            , attribute "max" (String.fromInt bar.max)
            ]
            []
        )
