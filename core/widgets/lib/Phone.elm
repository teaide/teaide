module Phone exposing (Asked, Asking, Device, Pairing, Problem(..), Reach(..), Reachable, Switch(..), Wifi(..), asked, asking, asks, decline, declined, pair, paired, reach, revoke, test, wifi)

{-| The owner's phones and tablets, for a widget whose app.json holds `"devices": "see"` (the paired devices),
`"devices": "pair"` (also pairing and unpairing) or `"devices": "reach"` (also the Wi-Fi switch) in its `rights`. A widget acts for the person who pressed it and never
gets more than that person's rights: only the owner at this computer pairs, and a device unpairs only itself.

    subscriptions _ =
        Phone.paired GotDevices

    update msg model =
        case msg of
            Pair ->
                ( model, Live.attempt Offered Phone.pair )

`Phone.pair` makes a one-time offer: the code to type (`XXXX-XXXX`), the same code as a QR (an SVG data URI to draw
as an image), the link a phone opens, its lifetime in seconds, and the reach: `SameWifi` when the computer listens on
its LAN address, `Tailscale` over its HTTPS origin, `NotReachable` while it listens on this computer alone (a phone
cannot open the link yet). `Phone.reach` tells the same before any offer, with the origin a phone opens.
`Phone.paired` gives the paired devices, `Phone.revoke` unpairs one by its id (its sockets close at once), and
`Phone.test` sends one a test notification.

`Phone.reach` also tells the person's Wi-Fi switch: `WifiOn` at the origin phones open, `WifiOff` with the origin
turning it on would open, `WifiUnavailable` when this computer has no private address to open it on. `Phone.wifi
TurnOn` lets phones on this Wi-Fi reach the person's TeaIDE until `Phone.wifi TurnOff`; it is the person's own
consent, so ask them first in the person's words (board L draws the sheet), and only the owner at this computer can
press it. The switch is the person's, for every project: one core holds the address, the others wait for it.

-}

import Agent exposing (Task)
import Feed
import Json.Decode as Decode
import Json.Encode as Encode
import Live


{-| How a phone reaches this computer.
-}
type Reach
    = SameWifi
    | Tailscale
    | NotReachable


{-| A paired phone or tablet: its id and the name it was given.
-}
type alias Device =
    { id : String, name : String }


{-| The person's Wi-Fi switch: on at an origin, off with the origin it would open, or unavailable and why.
-}
type Wifi
    = WifiOn String
    | WifiOff String
    | WifiUnavailable String


{-| Which way to turn the Wi-Fi switch.
-}
type Switch
    = TurnOn
    | TurnOff


{-| How a phone reaches this computer now, the origin it opens there, and the Wi-Fi switch.
-}
type alias Reachable =
    { reach : Reach, origin : String, wifi : Wifi }


{-| A pairing offer: the code, the QR as a data URI, the link, its lifetime in seconds and how a phone reaches it.
-}
type alias Pairing =
    { code : String, qr : String, link : String, lifetime : Int, reach : Reach }


{-| Why a pairing or an unpairing did not happen.
-}
type Problem
    = OwnerOnly
    | UnknownDevice
    | NobodyPressed
    | Declined
    | NotGranted
    | Unreachable
    | Failed String


paired : (List Device -> msg) -> Sub msg
paired toMsg =
    let
        device =
            Decode.map2 (\id name -> { id = id, name = name }) (Decode.field "device" Decode.string) (Decode.field "name" Decode.string)
    in
    Live.listen "phone.paired" (\value -> toMsg (Result.withDefault [] (Decode.decodeValue (Decode.list device) value)))


{-| A phone that asked through the cloud to pair, with the live code this computer shows for it: `Phone.asked` follows them, `Phone.asks` reads them once; only for widgets let pair phones. -}
type alias Asked =
    { pairing : String, name : String, code : String, expires : Float }


asked : (List Asked -> msg) -> Sub msg
asked toMsg =
    let
        one =
            Decode.map4 (\pairing name code expires -> { pairing = pairing, name = name, code = code, expires = expires })
                (Decode.field "pairing" Decode.string)
                (Decode.field "name" Decode.string)
                (Decode.field "code" Decode.string)
                (Decode.field "expires" Decode.float)
    in
    Live.listen "phone.asked" (\value -> toMsg (Result.withDefault [] (Decode.decodeValue (Decode.list one) value)))


{-| A phone asked through the cloud to pair, as the log tells it: never with its code. -}
type alias Asking =
    { pairing : String, name : String, expires : Float }


asking : (List Asking -> msg) -> Sub msg
asking toMsg =
    let
        one =
            Decode.field "payload"
                (Decode.map3 (\pairing name expires -> { pairing = pairing, name = name, expires = expires })
                    (Decode.field "pairing" Decode.string)
                    (Decode.field "name" Decode.string)
                    (Decode.field "expires" Decode.float)
                )
    in
    Live.listen "device.asked" (\value -> toMsg (Result.withDefault [] (Decode.decodeValue (Decode.list one) value)))


asks : Task Problem (List Asked)
asks =
    let
        listed =
            Decode.field "kind" Decode.string
                |> Decode.andThen
                    (\kind ->
                        if kind == "pairing.asks" then
                            Decode.at [ "payload", "asks" ]
                                (Decode.list
                                    (Decode.map4 (\pairing name code expires -> { pairing = pairing, name = name, code = code, expires = expires })
                                        (Decode.field "pairing" Decode.string)
                                        (Decode.field "name" Decode.string)
                                        (Decode.field "code" Decode.string)
                                        (Decode.field "expires" Decode.float)
                                    )
                                )

                        else
                            Decode.fail kind
                    )
    in
    Elm.Kernel.Agent.call "phone.asks" (Encode.object [ ( "kind", Encode.string "device.asks" ), ( "payload", Encode.object [] ) ])
        |> Agent.mapErr problem
        |> Agent.andThen
            (\answer ->
                case Decode.decodeValue (Decode.index 0 listed) answer of
                    Ok found ->
                        Agent.succeed found

                    Err _ ->
                        Agent.fail (Failed "no asks came back")
            )


declined : (List String -> msg) -> Sub msg
declined toMsg =
    Live.listen "device.declined" (\value -> toMsg (Result.withDefault [] (Decode.decodeValue (Decode.list (Decode.at [ "payload", "pairing" ] Decode.string)) value)))


reach : (Reachable -> msg) -> Sub msg
reach toMsg =
    let
        switched =
            Decode.field "state" Decode.string
                |> Decode.andThen
                    (\state ->
                        case state of
                            "on" ->
                                Decode.map WifiOn (Decode.field "origin" Decode.string)

                            "off" ->
                                Decode.map WifiOff (Decode.field "origin" Decode.string)

                            _ ->
                                Decode.map WifiUnavailable (Decode.field "report" Decode.string)
                    )

        reachable =
            Decode.map3 (\how origin switch -> { reach = how, origin = origin, wifi = switch })
                (Decode.field "reach" (Decode.map reached Decode.string))
                (Decode.field "origin" Decode.string)
                (Decode.field "wifi" switched)
    in
    Live.listen "phone.reach" (\value -> toMsg (Result.withDefault { reach = NotReachable, origin = "", wifi = WifiUnavailable "" } (Decode.decodeValue reachable value)))


pair : Task Problem Pairing
pair =
    let
        minted =
            Decode.field "kind" Decode.string
                |> Decode.andThen
                    (\kind ->
                        if kind == "pairing.minted" then
                            Decode.field "payload"
                                (Decode.map5 (\code qr link lifetime reach -> { code = code, qr = qr, link = link, lifetime = lifetime, reach = reach })
                                    (Decode.field "code" Decode.string)
                                    (Decode.field "qr" Decode.string)
                                    (Decode.field "link" Decode.string)
                                    (Decode.field "lifetime" Decode.int)
                                    (Decode.field "reach" (Decode.map reached Feed.constructor))
                                )

                        else
                            Decode.fail kind
                    )
    in
    Elm.Kernel.Agent.call "phone.pair" (Encode.object [ ( "kind", Encode.string "device.pair" ), ( "payload", Encode.object [ ( "replaces", Encode.null ) ] ) ])
        |> Agent.mapErr problem
        |> Agent.andThen
            (\answer ->
                case Decode.decodeValue (Decode.index 0 minted) answer of
                    Ok offer ->
                        Agent.succeed offer

                    Err _ ->
                        Agent.fail (Failed "no pairing came back")
            )


revoke : String -> Task Problem ()
revoke id =
    Elm.Kernel.Agent.call "phone.revoke" (Encode.object [ ( "kind", Encode.string "device.revoke" ), ( "payload", Encode.object [ ( "device", Encode.string id ) ] ) ])
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


decline : String -> Task Problem ()
decline pairing =
    Elm.Kernel.Agent.call "phone.decline" (Encode.object [ ( "kind", Encode.string "device.decline" ), ( "payload", Encode.object [ ( "pairing", Encode.string pairing ) ] ) ])
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


test : String -> Task Problem ()
test id =
    Elm.Kernel.Agent.call "phone.test" (Encode.object [ ( "kind", Encode.string "push.test" ), ( "payload", Encode.object [ ( "device", Encode.string id ) ] ) ])
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


wifi : Switch -> Task Problem ()
wifi switch =
    Elm.Kernel.Agent.call "phone.wifi"
        (Encode.object
            [ ( "kind", Encode.string "wifi.set" )
            , ( "payload"
              , Encode.object
                    [ ( "switch"
                      , Encode.string
                            (case switch of
                                TurnOn ->
                                    "on"

                                TurnOff ->
                                    "off"
                            )
                      )
                    ]
              )
            ]
        )
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


reached : String -> Reach
reached word =
    case word of
        "lan" ->
            SameWifi

        "remote" ->
            Tailscale

        _ ->
            NotReachable


problem : String -> Problem
problem said =
    case said of
        "owner_only" ->
            OwnerOnly

        "not_permitted" ->
            OwnerOnly

        "device_unknown" ->
            UnknownDevice

        "unattended" ->
            NobodyPressed

        "declined" ->
            Declined

        "cloud_unreachable" ->
            Unreachable

        _ ->
            if String.startsWith "the manifest does not grant" said then
                NotGranted

            else
                Failed said
