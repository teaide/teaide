module Phone exposing (Heard(..), Msg(..), Pairing, Pushing(..), Session(..), Step(..), heard, problemText, update, view, viewer)

{-| What this browser is to the core: a screen opened by the owner's or a guest's link, or a paired device with a credential of its own, or a device that still has to pair. Also the pairing screen a device sees until it is paired, and the state of its push notifications.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import Protocol exposing (Problem(..))
import Springboard
import Ui.Notification


{-| Whether this device gets push notifications, or why it cannot.
-}
type Pushing
    = Unsupported String
    | Off
    | Asking
    | On (Maybe String)
    | Blocked


{-| Where pairing stands: typing the code, waiting for the core, or refused with the core's reason.
-}
type Step
    = Typing
    | Sending
    | Refused Problem


type alias Pairing =
    { code : String, name : String, step : Step }


type Session
    = Linked
    | Checking
    | Paired { device : String, name : String, pushing : Pushing }
    | Unpaired Pairing


{-| What the page heard from the browser side (connect.js): the device's standing, its push state, the arrangement the viewport asks for, whether the window is too narrow for the workbench's docks (under 770 px), and the screen the browser's history went to.
-}
type Heard
    = Standing Session
    | PairRefused Problem
    | Pushed Pushing (Maybe Decode.Value)
    | Arranged String
    | Narrowed
    | Widened
    | Navigated String
    | Screened Springboard.Screen


type Msg
    = Coded String
    | Named String
    | Submitted


heard : Decode.Decoder Heard
heard =
    let
        problem =
            Decode.oneOf [ Decode.field "problem" (Decode.map Just Protocol.problemDecoder), Decode.succeed Nothing ]

        note =
            Decode.oneOf [ Decode.field "note" (Decode.map Just Decode.string), Decode.succeed Nothing ]

        pushing state reason kept =
            case state of
                "on" ->
                    On kept

                "off" ->
                    Off

                "asking" ->
                    Asking

                "blocked" ->
                    Blocked

                _ ->
                    Unsupported reason
    in
    Decode.field "tag" Decode.string
        |> Decode.andThen
            (\tag ->
                case tag of
                    "device" ->
                        Decode.field "state" Decode.string
                            |> Decode.andThen
                                (\state ->
                                    case state of
                                        "paired" ->
                                            Decode.map3 (\device name pushed -> Standing (Paired { device = device, name = name, pushing = pushed }))
                                                (Decode.field "device" Decode.string)
                                                (Decode.field "name" Decode.string)
                                                (Decode.map3 pushing (Decode.oneOf [ Decode.field "push" Decode.string, Decode.succeed "off" ]) (Decode.oneOf [ Decode.field "reason" Decode.string, Decode.succeed "" ]) note)

                                        "refused" ->
                                            Decode.map PairRefused (Decode.field "problem" Protocol.problemDecoder)

                                        "checking" ->
                                            Decode.succeed (Standing Checking)

                                        _ ->
                                            Decode.map3
                                                (\code name refused ->
                                                    Standing
                                                        (Unpaired
                                                            { code = code
                                                            , name = name
                                                            , step = Maybe.withDefault Typing (Maybe.map Refused refused)
                                                            }
                                                        )
                                                )
                                                (Decode.oneOf [ Decode.field "code" Decode.string, Decode.succeed "" ])
                                                (Decode.oneOf [ Decode.field "name" Decode.string, Decode.succeed "" ])
                                                problem
                                )

                    "push" ->
                        Decode.map2 Pushed
                            (Decode.map3 pushing (Decode.field "state" Decode.string) (Decode.oneOf [ Decode.field "reason" Decode.string, Decode.succeed "" ]) note)
                            (Decode.oneOf [ Decode.field "subscription" (Decode.map Just Decode.value), Decode.succeed Nothing ])

                    "arrangement" ->
                        Decode.map Arranged (Decode.field "value" Decode.string)

                    "span" ->
                        Decode.field "value" Decode.string
                            |> Decode.andThen
                                (\span ->
                                    case span of
                                        "narrow" ->
                                            Decode.succeed Narrowed

                                        "wide" ->
                                            Decode.succeed Widened

                                        _ ->
                                            Decode.fail span
                                )

                    "screen" ->
                        Decode.map Navigated (Decode.field "path" Decode.string)

                    "pages" ->
                        Decode.field "value" Decode.string
                            |> Decode.andThen
                                (\pages ->
                                    case pages of
                                        "pocketed" ->
                                            Decode.succeed (Screened Springboard.Pocketed)

                                        "whole" ->
                                            Decode.succeed (Screened Springboard.Whole)

                                        _ ->
                                            Decode.fail pages
                                )

                    other ->
                        Decode.fail other
            )


viewer : Session -> String -> String
viewer session fallback =
    case session of
        Paired paired ->
            "device:" ++ paired.device

        _ ->
            fallback


update : Msg -> Pairing -> ( Pairing, Maybe Encode.Value )
update msg form =
    case msg of
        Coded code ->
            ( { form | code = code, step = Typing }, Nothing )

        Named name ->
            ( { form | name = name }, Nothing )

        Submitted ->
            case form.step of
                Sending ->
                    ( form, Nothing )

                _ ->
                    ( { form | step = Sending }
                    , Just (Encode.object [ ( "action", Encode.string "pair" ), ( "code", Encode.string form.code ), ( "name", Encode.string form.name ) ])
                    )


problemText : Problem -> String
problemText problem =
    case problem of
        PairingCodeUnknown ->
            "That code is not valid. Check it against the one on your computer."

        PairingCodeUsed ->
            "That code was used already. Make a new one on your computer."

        PairingCodeExpired ->
            "That code expired. Make a new one on your computer."

        PairingLocked ->
            "Too many wrong codes: every code was withdrawn. Make a new one on your computer."

        PairingUnsaved unsaved ->
            "The core could not save the pairing: " ++ unsaved.report

        DeviceUnpaired ->
            "This device is not paired with TeaIDE yet."

        CredentialRevoked _ ->
            "This device was revoked. Pair it again with a new code."

        NameEmpty ->
            "Give this device a name."

        NameTooLong _ ->
            "The name is longer than 40 characters."

        NameNotText _ ->
            "The name has characters that are not text."

        _ ->
            "The core refused to pair this device."


view : (Msg -> msg) -> Pairing -> Html msg
view wrap form =
    let
        refusal =
            case form.step of
                Refused problem ->
                    [ Html.node "cds-inline-notification"
                        [ id "pairing-refusal"
                        , attribute "kind" "error"
                        , attribute "low-contrast" ""
                        , attribute "hide-close-button" ""
                        , attribute "subtitle" (problemText problem)
                        ]
                        [ Ui.Notification.title "Not paired" ]
                    ]

                _ ->
                    [ Html.text "" ]

        sending =
            case form.step of
                Sending ->
                    [ attribute "disabled" "" ]

                _ ->
                    []
    in
    Html.div [ class "pairing-page", id "pairing" ]
        [ Html.div [ class "cds--tile pairing-tile" ]
            [ Html.div [ class "cds--layer-two cds--stack-vertical cds--stack-scale-6" ]
                ([ Html.div [ class "cds--stack-vertical cds--stack-scale-3" ]
                    [ Html.h1 [ class "cds--type-heading-03" ] [ Html.text "Pair this device with TeaIDE" ]
                    , Html.p [ class "cds--type-body-01 tone-muted" ]
                        [ Html.text "On your computer, open Phones and tablets (the phone in the header) and choose Pair a phone. Scan the QR code, or type the code here." ]
                    ]
                 ]
                    ++ refusal
                    ++ [ Html.node "cds-text-input"
                            [ id "pairing-code-input"
                            , attribute "label" "Pairing code"
                            , attribute "placeholder" "XXXX-XXXX"
                            , attribute "size" "lg"
                            , attribute "autocomplete" "one-time-code"
                            , attribute "helper-text" "8 letters and digits; it works once."
                            , property "value" (Encode.string form.code)
                            , Html.Events.on "input" (Decode.map (wrap << Coded) (Decode.at [ "target", "value" ] Decode.string))
                            ]
                            []
                       , Html.node "cds-text-input"
                            [ id "pairing-name-input"
                            , attribute "label" "Name of this device"
                            , attribute "size" "lg"
                            , attribute "helper-text" "Shown on your computer, where you can revoke it."
                            , property "value" (Encode.string form.name)
                            , Html.Events.on "input" (Decode.map (wrap << Named) (Decode.at [ "target", "value" ] Decode.string))
                            ]
                            []
                       , Html.node "cds-button"
                            ([ id "pairing-submit", attribute "kind" "primary", attribute "size" "lg", class "pairing-submit", Html.Events.onClick (wrap Submitted) ] ++ sending)
                            [ Html.text "Pair" ]
                       , case form.step of
                            Sending ->
                                Html.node "cds-inline-loading" [ attribute "status" "active" ] [ Html.text "Pairing this device" ]

                            _ ->
                                Html.text ""
                       , Html.p [ class "cds--type-helper-text-01 tone-muted" ]
                            [ Html.text "The device gets a credential of its own, kept by the browser and never shown. Your computer can revoke it at any time." ]
                       ]
                )
            ]
        ]
