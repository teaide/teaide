module Ui.Notification exposing (Contrast(..), Dismissal(..), Kind(..), Lasting(..), Toast, actionable, actionableBlock, actionableToast, inline, title, toast, toasts)

{-| Carbon's inline and actionable notifications (C-NOTIF, C-P-NOTIF): status in place, with what to do next; and the one toast host, at the top right under the header (C-P-NOTIF-4).
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute)
import Html.Events
import Html.Keyed
import Json.Decode
import Json.Encode
import Ui
import Ui.Content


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


{-| One notification of the toast host, keyed (`data-toast`) so a closed one leaves without moving the rest.
-}
type Toast msg
    = Toast String (Html msg)


{-| How long a toast stays: Carbon's timeout in ms, or until the person closes it.
-}
type Lasting
    = For Int
    | UntilClosed


inline : Kind -> Contrast -> Dismissal msg -> { title : String, subtitle : String } -> Ui.Block msg
inline kind contrast dismissal words =
    Ui.embed (Html.node "cds-inline-notification" (facts kind contrast dismissal words) [ titled words.title [] ])


actionable : Kind -> Contrast -> Dismissal msg -> { title : String, subtitle : String, action : String, onAction : msg } -> Ui.Block msg
actionable kind contrast dismissal words =
    acting [ attribute "inline" "" ] kind contrast dismissal words


actionableBlock : Kind -> Contrast -> Dismissal msg -> { title : String, subtitle : String, action : String, onAction : msg } -> Ui.Block msg
actionableBlock kind contrast dismissal words =
    acting [ Html.Attributes.property "hasFocus" (Json.Encode.bool False) ] kind contrast dismissal words


acting : List (Html.Attribute msg) -> Kind -> Contrast -> Dismissal msg -> { title : String, subtitle : String, action : String, onAction : msg } -> Ui.Block msg
acting placement kind contrast dismissal words =
    Ui.embed
        (Html.node "cds-actionable-notification"
            (placement ++ facts kind contrast dismissal words)
            [ titled words.title []
            , Html.node "cds-actionable-notification-button"
                [ attribute "slot" "action", Html.Events.onClick words.onAction ]
                [ Html.text words.action ]
            ]
        )


toast : { key : String, kind : Kind, subtitle : String, lasting : Lasting, closeLabel : String, onClose : msg } -> Toast msg
toast words =
    Toast words.key
        (Html.node "cds-toast-notification"
            [ attribute "data-toast" words.key
            , attribute "kind" (kindName words.kind)
            , attribute "subtitle" words.subtitle
            , attribute "low-contrast" ""
            , attribute "close-button-label" words.closeLabel
            , attribute "timeout"
                (case words.lasting of
                    For milliseconds ->
                        String.fromInt milliseconds

                    UntilClosed ->
                        "0"
                )
            , Html.Events.on "cds-notification-closed" (Json.Decode.succeed words.onClose)
            ]
            []
        )


actionableToast : { key : String, kind : Kind, maker : Ui.Content.Maker, title : String, subtitle : String, closeLabel : String, action : String, onAction : msg, onClose : msg } -> Toast msg
actionableToast words =
    Toast words.key
        (Html.node "cds-actionable-notification"
            [ attribute "data-toast" words.key
            , attribute "kind" (kindName words.kind)
            , Html.Attributes.property "hasFocus" (Json.Encode.bool False)
            , Html.Attributes.property "closeOnEscape" (Json.Encode.bool False)
            , attribute "low-contrast" ""
            , attribute "subtitle" words.subtitle
            , attribute "close-button-label" words.closeLabel
            , Html.Events.on "cds-notification-closed" (Json.Decode.succeed words.onClose)
            ]
            [ titled words.title (List.concatMap (\mark -> [ Html.text " ", mark ]) (Ui.Content.madeBy words.maker))
            , Html.node "cds-actionable-notification-button" [ attribute "slot" "action", Html.Events.onClick words.onAction ] [ Html.text words.action ]
            ]
        )


toasts : List (Toast msg) -> Html msg
toasts shown =
    Html.Keyed.node "div"
        [ Html.Attributes.id "notices", attribute "aria-live" "polite" ]
        (List.map (\(Toast key html) -> ( key, html )) shown)


title : String -> Html msg
title words =
    titled words []


titled : String -> List (Html msg) -> Html msg
titled words after =
    Html.node "span" [ attribute "slot" "title" ] (Html.text words :: after)


kindName : Kind -> String
kindName kind =
    case kind of
        Info ->
            "info"

        Success ->
            "success"

        Warning ->
            "warning"

        Error ->
            "error"


facts : Kind -> Contrast -> Dismissal msg -> { a | subtitle : String } -> List (Html.Attribute msg)
facts kind contrast dismissal words =
    [ attribute "kind" (kindName kind)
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
                    [ Html.Events.on "cds-notification-closed" (Json.Decode.succeed onClose) ]
           )
