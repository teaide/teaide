module Ui.Button exposing (Kind(..), Size(..), pair, view)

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
    Ui.embed (button kind size label onPress)


pair : Size -> ( String, msg ) -> ( String, msg ) -> Ui.Block msg
pair size ( secondary, onSecondary ) ( primary, onPrimary ) =
    Ui.embed
        (Html.node "cds-button-set"
            []
            [ button Secondary size secondary onSecondary
            , button Primary size primary onPrimary
            ]
        )


button : Kind -> Size -> String -> msg -> Html.Html msg
button kind size label onPress =
    Html.node "cds-button"
        [ attribute "kind"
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
        , Html.Events.onClick onPress
        ]
        [ Html.text label ]
