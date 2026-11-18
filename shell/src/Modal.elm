module Modal exposing (Size(..), view)

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id)
import Html.Events
import Json.Decode as Decode


type Size
    = Medium
    | Large


view : { name : String, label : String, heading : String, size : Size, close : msg } -> List (Html msg) -> List (Html msg) -> Html msg
view modal body footer =
    Html.node "cds-modal"
        [ id modal.name
        , class "modal"
        , attribute "open" ""
        , attribute "size"
            (case modal.size of
                Medium ->
                    "md"

                Large ->
                    "lg"
            )
        , Html.Events.preventDefaultOn "cds-modal-beingclosed" (Decode.succeed ( modal.close, True ))
        ]
        ([ Html.node "cds-modal-header"
            []
            [ Html.node "cds-modal-close-button" [] []
            , Html.node "cds-modal-label" [] [ Html.text modal.label ]
            , Html.node "cds-modal-heading" [] [ Html.text modal.heading ]
            ]
         , Html.node "cds-modal-body" [] body
         ]
            ++ (if List.isEmpty footer then
                    []

                else
                    [ Html.node "cds-modal-footer" [] footer ]
               )
        )
