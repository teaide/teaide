module Ui.Button exposing (Kind(..), Size(..), inert, pair, view)

{-| Carbon's button and button pair (C-BUTTON); one primary per surface.
-}

import Html
import Html.Attributes exposing (attribute)
import Html.Events
import Ui


{-| Carbon's button kinds.
-}
type Kind
    = Primary
    | Secondary
    | Tertiary
    | Ghost
    | Danger
    | DangerTertiary
    | DangerGhost


{-| Carbon's button sizes: 24, 32, 40, 48, 64 and 80 px.
-}
type Size
    = ExtraSmall
    | Small
    | Medium
    | Large
    | ExtraLarge
    | ExtraExtraLarge


view : Kind -> Size -> String -> msg -> Ui.Block msg
view kind size label onPress =
    Ui.embed (button kind size label [ Html.Events.onClick onPress ])


inert : Kind -> Size -> String -> Ui.Block msg
inert kind size label =
    Ui.embed (button kind size label [ attribute "disabled" "" ])


pair : Size -> ( String, msg ) -> ( String, msg ) -> Ui.Block msg
pair size ( secondary, onSecondary ) ( primary, onPrimary ) =
    Ui.embed
        (Html.node "cds-button-set"
            []
            [ button Secondary size secondary [ Html.Events.onClick onSecondary ]
            , button Primary size primary [ Html.Events.onClick onPrimary ]
            ]
        )


button : Kind -> Size -> String -> List (Html.Attribute msg) -> Html.Html msg
button kind size label pressing =
    Html.node "cds-button"
        ([ attribute "kind"
            (case kind of
                Primary ->
                    "primary"

                Secondary ->
                    "secondary"

                Tertiary ->
                    "tertiary"

                Ghost ->
                    "ghost"

                Danger ->
                    "danger"

                DangerTertiary ->
                    "danger-tertiary"

                DangerGhost ->
                    "danger-ghost"
            )
        , attribute "size"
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

                ExtraExtraLarge ->
                    "2xl"
            )
         ]
            ++ pressing
        )
        [ Html.text label ]
