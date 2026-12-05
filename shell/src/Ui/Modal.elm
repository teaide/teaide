module Ui.Modal exposing (Footer(..), Openness(..), Size(..), view)

{-| Carbon's modal (C-MODAL, C-P-DIALOG): passive with no footer, or transactional with secondary then primary.
-}

import Html
import Html.Attributes exposing (attribute)
import Html.Events
import Json.Decode as Decode
import Ui


{-| Carbon's modal widths: extra small, small, medium and large.
-}
type Size
    = ExtraSmall
    | Small
    | Medium
    | Large


{-| Whether the modal shows.
-}
type Openness
    = Open
    | Closed


{-| A passive modal only informs; a transactional one asks for a decision; a danger one for one that cannot be undone.
-}
type Footer msg
    = Passive
    | Transactional { cancel : String, confirm : String, onConfirm : msg }
    | Danger { cancel : String, confirm : String, onConfirm : msg }


view : Size -> Openness -> Footer msg -> { label : String, heading : String, body : List (Ui.Block msg), onClose : msg } -> Ui.Block msg
view size openness footer modal =
    let
        pair primary decision =
            [ Html.node "cds-modal-footer"
                []
                [ Html.node "cds-modal-footer-button" [ attribute "kind" "secondary", attribute "data-modal-close" "" ] [ Html.text decision.cancel ]
                , Html.node "cds-modal-footer-button" [ attribute "kind" primary, Html.Events.onClick decision.onConfirm ] [ Html.text decision.confirm ]
                ]
            ]
    in
    Ui.embed
        (Html.node "cds-modal"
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
                )
             , Html.Events.on "cds-modal-closed" (Decode.succeed modal.onClose)
             ]
                ++ (case openness of
                        Open ->
                            [ attribute "open" "" ]

                        Closed ->
                            []
                   )
                ++ (case footer of
                        Danger _ ->
                            [ attribute "danger" "" ]

                        Passive ->
                            []

                        Transactional _ ->
                            []
                   )
            )
            ([ Html.node "cds-modal-header"
                []
                [ Html.node "cds-modal-close-button" [] []
                , Html.node "cds-modal-label" [] [ Html.text modal.label ]
                , Html.node "cds-modal-heading" [] [ Html.text modal.heading ]
                ]
             , Html.node "cds-modal-body" [] (List.map Ui.blockHtml modal.body)
             ]
                ++ (case footer of
                        Passive ->
                            []

                        Transactional decision ->
                            pair "primary" decision

                        Danger decision ->
                            pair "danger" decision
                   )
            )
        )
