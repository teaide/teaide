module Phone exposing (Device, Pairing, Problem(..), Reach(..), Reachable, pair, paired, reach, revoke, test)

{-| The owner's phones and tablets, for a widget whose app.json holds `"devices": "see"` (the paired devices) or
`"devices": "pair"` (also pairing and unpairing) in its `rights`. A widget acts for the person who pressed it and never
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

-}

import Agent exposing (Task)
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


{-| How a phone reaches this computer now, and the origin it opens there.
-}
type alias Reachable =
    { reach : Reach, origin : String }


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
    | Failed String


paired : (List Device -> msg) -> Sub msg
paired toMsg =
    let
        device =
            Decode.map2 (\id name -> { id = id, name = name }) (Decode.field "device" Decode.string) (Decode.field "name" Decode.string)
    in
    Live.listen "phone.paired" (\value -> toMsg (Result.withDefault [] (Decode.decodeValue (Decode.list device) value)))


reach : (Reachable -> msg) -> Sub msg
reach toMsg =
    let
        reachable =
            Decode.map2 (\how origin -> { reach = how, origin = origin })
                (Decode.field "reach" (Decode.map reached Decode.string))
                (Decode.field "origin" Decode.string)
    in
    Live.listen "phone.reach" (\value -> toMsg (Result.withDefault { reach = NotReachable, origin = "" } (Decode.decodeValue reachable value)))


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
                                    (Decode.field "reach" (Decode.field "tag" (Decode.map reached Decode.string)))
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


test : String -> Task Problem ()
test id =
    Elm.Kernel.Agent.call "phone.test" (Encode.object [ ( "kind", Encode.string "push.test" ), ( "payload", Encode.object [ ( "device", Encode.string id ) ] ) ])
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


reached : String -> Reach
reached tag =
    case tag of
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

        _ ->
            if String.startsWith "the manifest does not grant" said then
                NotGranted

            else
                Failed said
