module Ui.Status exposing (Indicator(..), Loading(..), ProgressSize(..), SkeletonKind(..), indicator, inlineLoading, pending, progress, skeleton)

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


{-| A skeleton's shape: one line of text, a heading, or a paragraph of this many lines.
-}
type SkeletonKind
    = Line
    | Heading
    | Paragraph Int


{-| The icon indicator's kinds (C-P-STATUS): an icon and a colour per state, always beside its label.
-}
type Indicator
    = FailedIndicator
    | CautionMajor
    | CautionMinor
    | Undefined
    | Succeeded
    | NormalIndicator
    | InProgress
    | Incomplete
    | NotStarted
    | Pending
    | Unknown
    | Informative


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


pending : { doing : String, waits : String, since : Maybe Float, overdue : String } -> Ui.Block msg
pending spec =
    Ui.embed
        (Html.node "cds-inline-loading"
            [ attribute "status" "active", attribute "data-pending" spec.waits ]
            [ Html.text (spec.doing ++ " · " ++ spec.waits)
            , Html.node "x-overdue" (attribute "after" "10" :: attribute "note" spec.overdue :: Maybe.withDefault [] (Maybe.map (\since -> [ attribute "start" (String.fromFloat since) ]) spec.since)) []
            ]
        )


indicator : Indicator -> String -> Ui.Block msg
indicator kind label =
    Ui.embed
        (Html.node "cds-icon-indicator"
            [ attribute "kind"
                (case kind of
                    FailedIndicator ->
                        "failed"

                    CautionMajor ->
                        "caution-major"

                    CautionMinor ->
                        "caution-minor"

                    Undefined ->
                        "undefined"

                    Succeeded ->
                        "succeeded"

                    NormalIndicator ->
                        "normal"

                    InProgress ->
                        "in-progress"

                    Incomplete ->
                        "incomplete"

                    NotStarted ->
                        "not-started"

                    Pending ->
                        "pending"

                    Unknown ->
                        "unknown"

                    Informative ->
                        "informative"
                )
            , attribute "label" label
            ]
            []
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

                Paragraph lines ->
                    [ attribute "paragraph" "", attribute "line-count" (String.fromInt (max 1 lines)) ]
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
