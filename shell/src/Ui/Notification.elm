module Ui.Notification exposing (Contrast(..), Dismissal(..), Kind(..), actionable, inline)

{-| Carbon's inline and actionable notifications (C-NOTIF, C-P-NOTIF): status in place, with what to do next.
-}

import Html
import Html.Attributes exposing (attribute)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import Ui


{-| Carbon's notification kinds.
-}
type Kind
    = Info
    | Success
    | Warning
    | Error


{-| Carbon's high- and low-contrast notifications.
-}
type Contrast
    = HighContrast
    | LowContrast


{-| Whether the person may close it, and what closing it says.
-}
type Dismissal msg
    = Persistent
    | Dismissible msg


inline : Kind -> Contrast -> Dismissal msg -> { title : String, subtitle : String } -> Ui.Block msg
inline kind contrast dismissal words =
    Ui.embed (Html.node "cds-inline-notification" (facts kind contrast dismissal words) [])


actionable : Kind -> Contrast -> Dismissal msg -> { title : String, subtitle : String, action : String, onAction : msg } -> Ui.Block msg
actionable kind contrast dismissal words =
    Ui.embed
        (Html.node "cds-actionable-notification"
            (attribute "inline" "" :: facts kind contrast dismissal { title = words.title, subtitle = words.subtitle })
            [ Html.node "cds-actionable-notification-button"
                [ attribute "slot" "action", Html.Events.onClick words.onAction ]
                [ Html.text words.action ]
            ]
        )


facts : Kind -> Contrast -> Dismissal msg -> { title : String, subtitle : String } -> List (Html.Attribute msg)
facts kind contrast dismissal words =
    [ attribute "kind"
        (case kind of
            Info ->
                "info"

            Success ->
                "success"

            Warning ->
                "warning"

            Error ->
                "error"
        )
    , Html.Attributes.property "title" (Encode.string words.title)
    , attribute "subtitle" words.subtitle
    , attribute "open" ""
    ]
        ++ (case contrast of
                HighContrast ->
                    []

                LowContrast ->
                    [ attribute "low-contrast" "" ]
           )
        ++ (case dismissal of
                Persistent ->
                    [ attribute "hide-close-button" "" ]

                Dismissible onClose ->
                    [ Html.Events.on "cds-notification-closed" (Decode.succeed onClose) ]
           )
