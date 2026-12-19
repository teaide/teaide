module Phone exposing (Connection(..), Heard(..), Msg(..), Pairing, Pushing(..), Session(..), connect, heard, problemText, refused, update, view, viewer)

{-| What this browser is to the core: a screen opened by the owner's or a guest's link, or a paired device with a credential of its own, or a device that still has to pair. Also the pairing screen a device sees until it is paired, and the state of its push notifications.
-}

import Html exposing (Html)
import Json.Decode as Decode
import Json.Encode as Encode
import Protocol exposing (Problem(..))
import Springboard
import Ui.Os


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


{-| Which screen a phone that still has to pair shows: Not paired, where it types the code, or Name it, with the code in hand.
-}
type Stage
    = Coding
    | Naming


{-| How this page reached the computer: plain HTTP on this Wi-Fi, or encrypted (Tailscale).
-}
type Over
    = OverWifi
    | OverTailscale


{-| A phone that still has to pair: on Not paired or Name it with what it typed, or disconnected by its computer under the name it had.
-}
type Pairing
    = Asked { stage : Stage, code : String, name : String, step : Step, over : Over }
    | Disconnected { was : String, name : String, over : Over }


type Session
    = Linked
    | Checking
    | Paired { device : String, name : String, pushing : Pushing }
    | Unpaired Pairing


{-| What the page heard from the browser side (connect.js): the device's standing, its push state, and whether the home screen's pages fit the window or fold into the phone's pocket.
-}
type Heard
    = Standing Session
    | Offline
    | PairLink String
    | PairRefused Problem
    | Pushed Pushing (Maybe Decode.Value)
    | Screened Springboard.Screen


type Msg
    = Coded String
    | Named String
    | Submitted
    | Retyped


type Connection
    = Launch Session
    | Retry Session
    | CheckAgain
    | CredentialAccepted


connect : Connection -> Encode.Value
connect connection =
    let
        route session =
            case session of
                Linked ->
                    "socket"

                _ ->
                    "check-device"

        ( action, delay ) =
            case connection of
                Launch session ->
                    ( route session, 0 )

                Retry session ->
                    ( route session, 500 )

                CheckAgain ->
                    ( "check-device", 2000 )

                CredentialAccepted ->
                    ( "socket", 0 )
    in
    Encode.object [ ( "action", Encode.string action ), ( "delay", Encode.int delay ) ]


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
                    Unsupported
                        (case reason of
                            "insecure" ->
                                "Notifications need TeaIDE's HTTPS address (TEAIDE_ORIGIN, an HTTPS tunnel); a plain http:// address cannot have them."

                            "install" ->
                                "On iPhone, add TeaIDE to the Home Screen first: tap Share, then Add to Home Screen."

                            "browser" ->
                                "This browser has no push notifications."

                            "disabled" ->
                                "Push notifications are off in the core on your computer."

                            "unreachable" ->
                                "The core on your computer did not answer; try again."

                            "no-key" ->
                                "The core on your computer has no push key."

                            "subscription" ->
                                "The browser's push service did not answer; try again later."

                            _ ->
                                reason
                        )
    in
    Protocol.constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "pair-link" ->
                        Decode.index 1 (Decode.map PairLink Decode.string)

                    "device" ->
                        Decode.index 1
                            (Decode.field "state" Decode.string
                                |> Decode.andThen
                                    (\state ->
                                        case state of
                                            "offline" ->
                                                Decode.succeed Offline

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
                                                Decode.map5
                                                    (\code name was secure said ->
                                                        let
                                                            over =
                                                                if secure then
                                                                    OverTailscale

                                                                else
                                                                    OverWifi
                                                        in
                                                        Standing
                                                            (Unpaired
                                                                (case ( said, code ) of
                                                                    ( Just (CredentialRevoked _), _ ) ->
                                                                        Disconnected { was = was, name = name, over = over }

                                                                    ( Just DeviceUnpaired, "" ) ->
                                                                        Asked { stage = Coding, code = "", name = name, step = Typing, over = over }

                                                                    ( _, "" ) ->
                                                                        Asked { stage = Coding, code = "", name = name, step = Maybe.withDefault Typing (Maybe.map Refused said), over = over }

                                                                    _ ->
                                                                        Asked { stage = Naming, code = code, name = name, step = Maybe.withDefault Typing (Maybe.map Refused said), over = over }
                                                                )
                                                            )
                                                    )
                                                    (Decode.oneOf [ Decode.field "code" Decode.string, Decode.succeed "" ])
                                                    (Decode.oneOf [ Decode.field "name" Decode.string, Decode.succeed "" ])
                                                    (Decode.oneOf [ Decode.field "was" Decode.string, Decode.succeed "" ])
                                                    (Decode.oneOf [ Decode.field "secure" Decode.bool, Decode.succeed False ])
                                                    problem
                                    )
                            )

                    "push" ->
                        Decode.index 1
                            (Decode.map2 Pushed
                                (Decode.map3 pushing (Decode.field "state" Decode.string) (Decode.oneOf [ Decode.field "reason" Decode.string, Decode.succeed "" ]) note)
                                (Decode.oneOf [ Decode.field "subscription" (Decode.map Just Decode.value), Decode.succeed Nothing ])
                            )

                    "pages" ->
                        Decode.index 1 Decode.string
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
update msg pairing =
    case ( msg, pairing ) of
        ( Coded code, Asked asked ) ->
            ( Asked { asked | code = code, step = Typing }, Nothing )

        ( Named name, Asked asked ) ->
            ( Asked { asked | name = name }, Nothing )

        ( Submitted, Asked asked ) ->
            case ( asked.step, asked.stage, String.trim asked.code ) of
                ( Sending, _, _ ) ->
                    ( pairing, Nothing )

                ( _, Coding, "" ) ->
                    ( pairing, Nothing )

                ( _, Coding, _ ) ->
                    ( Asked { asked | stage = Naming, step = Typing }, Nothing )

                ( _, Naming, _ ) ->
                    ( Asked { asked | step = Sending }
                    , Just (Encode.object [ ( "action", Encode.string "pair" ), ( "code", Encode.string asked.code ), ( "name", Encode.string asked.name ) ])
                    )

        ( Retyped, Disconnected gone ) ->
            ( Asked { stage = Coding, code = "", name = gone.name, step = Typing, over = gone.over }, Nothing )

        _ ->
            ( pairing, Nothing )


refused : Problem -> Pairing -> Pairing
refused problem pairing =
    case pairing of
        Asked asked ->
            Asked { asked | step = Refused problem }

        Disconnected _ ->
            pairing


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
view wrap pairing =
    let
        refusal step =
            case step of
                Refused problem ->
                    [ Ui.Os.obstacle { title = "Not paired.", text = problemText problem, presses = [] } ]

                _ ->
                    []

        readiness step =
            case step of
                Sending ->
                    Ui.Os.Answering

                _ ->
                    Ui.Os.Ready

        codeField code =
            Ui.Os.field { slot = "pairing-code-input", label = "Pairing code", kind = Ui.Os.CodeField, value = code, placeholder = "XXXX-XXXX", under = Ui.Os.Unsaid, onInput = wrap << Coded }
    in
    case pairing of
        Asked asked ->
            case asked.stage of
                Naming ->
                    Ui.Os.phoneCard
                        { label =
                            case asked.over of
                                OverWifi ->
                                    "Pairing with your TeaIDE · over this Wi-Fi"

                                OverTailscale ->
                                    "Pairing with your TeaIDE · over Tailscale"
                        , heading = "Pair this phone with TeaIDE"
                        , body =
                            [ codeField asked.code
                            , Ui.Os.field { slot = "pairing-name-input", label = "Name of this phone", kind = Ui.Os.NameField, value = asked.name, placeholder = "", under = Ui.Os.Helped "Shown on your computer, where you can revoke it.", onInput = wrap << Named }
                            ]
                                ++ refusal asked.step
                                ++ [ Ui.Os.helper "This phone gets a sign-in of its own, kept by the browser and never shown." ]
                        , submit = { slot = "pairing-submit", label = "Pair", weight = Ui.Os.Lead, readiness = readiness asked.step, onPress = wrap Submitted }
                        }

                Coding ->
                    Ui.Os.phoneScreen
                        { heading = "This phone isn’t paired with TeaIDE"
                        , said = [ "On your computer, open Your devices (your name at the top of Home) and press Add a device. Scan the QR code, or type the code here." ]
                        , body = codeField asked.code :: refusal asked.step
                        , submit = { slot = "pairing-submit", label = "Pair this phone", weight = Ui.Os.Lead, readiness = readiness asked.step, onPress = wrap Submitted }
                        }

        Disconnected gone ->
            Ui.Os.phoneScreen
                { heading = "This phone was disconnected"
                , said =
                    [ (if String.isEmpty gone.was then
                        "Your computer revoked this phone."

                       else
                        "Your computer revoked “" ++ gone.was ++ "”."
                      )
                        ++ " Nothing on this phone reaches your TeaIDE now."
                    , "To use it again: on your computer, open Your devices and press Add a device, then scan the new code."
                    ]
                , body = []
                , submit = { slot = "pairing-retype", label = "Type a code", weight = Ui.Os.Outlined, readiness = Ui.Os.Ready, onPress = wrap Retyped }
                }
