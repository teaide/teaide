module Devices exposing (Actions, Ask, Device, Hearing(..), Minted, Offer(..), apply, asked, empty, live, offered, skeleton, view)

{-| Paired phones and tablets, folded from the log, the phones that ask through the cloud to reach this computer, and the owner's "Phones and tablets" modal: the list with Revoke and a test notification, and pairing a new device by a QR code.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id)
import Html.Events
import Html.Keyed
import Modal
import Skeleton
import Protocol exposing (Body(..), DeviceId, Event, Reach(..), deviceIdToString)
import Ui.Notification
import Ui.Products


{-| Whether a device gets push notifications.
-}
type Hearing
    = Silent
    | Subscribed


type alias Device =
    { id : DeviceId, name : String, hearing : Hearing }


{-| A phone signed in as the owner that asks through the cloud to reach this computer: its pairing, its name, the code to type on it, and when the code runs out (epoch seconds).
-}
type alias Ask =
    { pairing : String, name : String, code : String, expires : Float }


{-| A pairing offer as the core minted it.
-}
type alias Minted =
    { pairing : String, code : String, link : String, qr : String, lifetime : Int, reach : Reach }


{-| What the modal shows: the devices, a code being made, a code to scan, or the device that just paired.
-}
type Offer
    = Listing
    | Asking
    | Showing Minted
    | Welcomed String


type alias Actions msg =
    { close : msg, pair : Maybe String -> msg, revoke : DeviceId -> msg, test : DeviceId -> msg, back : msg }


empty : List Device
empty =
    []


apply : Event -> List Device -> List Device
apply event devices =
    let
        hearing device chosen =
            List.map
                (\known ->
                    if known.id == device then
                        { known | hearing = chosen }

                    else
                        known
                )
                devices
    in
    case event.body of
        DevicePaired paired ->
            devices ++ [ { id = paired.device, name = paired.name, hearing = Silent } ]

        DeviceRevoked revoked ->
            List.filter (\known -> known.id /= revoked.device) devices

        PushSubscribed subscribed ->
            hearing subscribed.device Subscribed

        PushUnsubscribed unsubscribed ->
            hearing unsubscribed.device Silent

        _ ->
            devices


asked : Event -> List Ask -> List Ask
asked event asks =
    case event.body of
        DeviceAsked ask ->
            List.filter (\known -> known.pairing /= ask.pairing && known.name /= ask.name) asks ++ [ ask ]

        DevicePaired paired ->
            List.filter (\known -> known.pairing /= paired.pairing) asks

        DeviceDeclined declined ->
            List.filter (\known -> known.pairing /= declined.pairing) asks

        _ ->
            asks


live : Float -> List Ask -> List Ask
live now asks =
    List.filter (\known -> known.expires > now) asks


offered : Event -> Offer -> Offer
offered event offer =
    case ( event.body, offer ) of
        ( DevicePaired paired, Showing minted ) ->
            if paired.pairing == minted.pairing then
                Welcomed paired.name

            else
                offer

        _ ->
            offer


skeleton : msg -> Html msg
skeleton close =
    Modal.view { name = "devices-loading", label = "Phones and tablets", heading = "Phones and tablets", size = Modal.Medium, close = close }
        [ Html.div [ class "cds--stack-vertical cds--stack-scale-5", attribute "aria-busy" "true" ]
            [ Skeleton.lines 2, Skeleton.items 2 ]
        ]
        []


view : Actions msg -> Offer -> List Device -> Html msg
view actions offer devices =
    let
        footerButton kind label msg =
            Html.node "cds-modal-footer-button" [ attribute "kind" kind, Html.Events.onClick msg ] [ Html.text label ]

        notification kind title subtitle =
            Html.node "cds-inline-notification"
                [ attribute "kind" kind, attribute "low-contrast" "", attribute "hide-close-button" "", attribute "subtitle" subtitle ]
                [ Ui.Notification.title title ]

        listing =
            if List.isEmpty devices then
                Html.node "clabs-empty-state"
                    [ Ui.Products.emptyTitle "No phone is paired"
                    , attribute "subtitle" "Pair a phone to review diffs, answer agents and allow calls while you are away from this computer."
                    , attribute "kind" "noData"
                    , attribute "size" "sm"
                    ]
                    []

            else
                Html.Keyed.node "cds-contained-list"
                    [ attribute "label" "Paired", attribute "kind" "on-page", id "devices-list" ]
                    (List.map
                        (\device ->
                            ( deviceIdToString device.id
                            , Html.node "cds-contained-list-item"
                                [ class "device-item", attribute "data-device" (deviceIdToString device.id) ]
                                [ Html.div [ class "cds--stack-horizontal cds--stack-scale-3 device-row" ]
                                    ([ Html.div [ class "cds--stack-vertical cds--stack-scale-1" ]
                                        [ Html.span [ class "cds--type-body-compact-01" ] [ Html.text device.name ]
                                        , Html.span [ class "cds--type-label-01 tone-muted" ]
                                            [ Html.text
                                                (case device.hearing of
                                                    Subscribed ->
                                                        "Notifications on"

                                                    Silent ->
                                                        "Notifications off"
                                                )
                                            ]
                                        ]
                                     ]
                                        ++ (case device.hearing of
                                                Subscribed ->
                                                    [ Html.node "cds-button" [ attribute "kind" "ghost", attribute "size" "sm", class "device-test", Html.Events.onClick (actions.test device.id) ] [ Html.text "Send a test notification" ] ]

                                                Silent ->
                                                    []
                                           )
                                        ++ [ Html.node "cds-button" [ attribute "kind" "danger-ghost", attribute "size" "sm", class "device-revoke", Html.Events.onClick (actions.revoke device.id) ] [ Html.text "Revoke" ] ]
                                    )
                                ]
                            )
                        )
                        devices
                    )

        reachNote minted =
            case minted.reach of
                Remote ->
                    notification "info" "Over your HTTPS tunnel" ("The phone opens " ++ originOf minted.link ++ ", the origin TEAIDE_ORIGIN opted in.")

                Lan ->
                    notification "warning" "Over your local network, unencrypted" "Anyone on this network can read the traffic. Prefer an HTTPS tunnel (TEAIDE_ORIGIN with Tailscale Serve)."

                Local ->
                    notification "warning" "Only this computer can open this link" "Start the core with TEAIDE_ORIGIN (an HTTPS tunnel such as Tailscale Serve) or TEAIDE_LAN to pair a phone. See docs/collaboration.md."

        originOf link =
            Maybe.withDefault link (List.head (String.split "/#" link))

        hint text =
            Html.p [ class "cds--type-helper-text-01 tone-muted" ] [ Html.text text ]
    in
    case offer of
        Showing minted ->
            Modal.view { name = "devices", label = "Phones and tablets", heading = "Pair a phone", size = Modal.Medium, close = actions.close }
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                    [ Html.div [ class "pairing-offer" ]
                        [ Html.img [ class "pairing-qr", attribute "src" minted.qr, attribute "alt" ("QR code of " ++ minted.link) ] []
                        , Html.div [ class "cds--stack-vertical cds--stack-scale-3" ]
                            [ Html.p [ class "cds--type-label-01 tone-muted" ] [ Html.text "Pairing code" ]
                            , Html.p [ class "cds--type-heading-04 pairing-code", id "pairing-code" ] [ Html.text minted.code ]
                            , hint ("Scan it with the phone's camera, or open TeaIDE on the phone and type the code. It works once, for " ++ String.fromInt (minted.lifetime // 60) ++ " minutes.")
                            ]
                        ]
                    , reachNote minted
                    , Html.node "cds-code-snippet" [ attribute "type" "single", id "pairing-link" ] [ Html.text minted.link ]
                    ]
                ]
                [ footerButton "secondary" "Back" actions.back
                , footerButton "primary" "Make a new code" (actions.pair (Just minted.pairing))
                ]

        Asking ->
            Modal.view { name = "devices", label = "Phones and tablets", heading = "Pair a phone", size = Modal.Medium, close = actions.close }
                [ Html.node "cds-inline-loading" [ attribute "status" "active" ] [ Html.text "Making a pairing code" ] ]
                [ footerButton "secondary" "Back" actions.back ]

        Welcomed name ->
            Modal.view { name = "devices", label = "Phones and tablets", heading = "Phones and tablets", size = Modal.Medium, close = actions.close }
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                    [ notification "success" ("Paired: " ++ name) "It reaches this core with a credential of its own. Revoke it here at any time."
                    , listing
                    ]
                ]
                [ footerButton "secondary" "Close" actions.close
                , footerButton "primary" "Pair another phone" (actions.pair Nothing)
                ]

        Listing ->
            Modal.view { name = "devices", label = "Phones and tablets", heading = "Phones and tablets", size = Modal.Medium, close = actions.close }
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                    [ hint "A paired phone acts for you: it sees what this core shows and answers what waits for you. Its credential is its own, never this computer's link."
                    , listing
                    ]
                ]
                [ footerButton "secondary" "Close" actions.close
                , footerButton "primary" "Pair a phone" (actions.pair Nothing)
                ]
