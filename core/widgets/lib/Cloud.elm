module Cloud exposing (Account(..), Device, Form(..), Kind(..), Naming(..), Problem(..), Waiting(..), account, devices, owner, revoke, signIn, signOut, waiting)

{-| This computer's TeaIDE account and its devices, for a widget whose app.json holds `"account": "see"` (the account
and its devices) or `"account": "sign-in"` (also signing in and out, and removing a device) in its `rights`. A widget
acts for the person who pressed it and never gets more than that person's rights: only the owner at this computer
signs in.

    subscriptions _ =
        Sub.batch [ Cloud.account GotAccount, Cloud.devices GotDevices ]

    update msg model =
        case msg of
            SignIn ->
                ( model, Live.attempt SignedIn (Cloud.signIn model.name) )

`Cloud.account` tells whether a cloud server is set (`TEAIDE_CLOUD`) and whether this computer is signed in, as whom
and under which device name. `Cloud.devices` lists this computer first, then the account's other devices, then the
phones and tablets paired with this computer over the same Wi-Fi or Tailscale when app.json also grants `"devices"`;
each says what it is as its enrolment recorded it (`Phone`, `Mac` for this computer when TeaIDE knows it runs macOS,
`Computer`), or `Unrecorded` for a device enrolled before kinds were, never guessed from its name; a phone paired here
is a `Phone`. `Cloud.owner` gives the owner's name as people see it: the account's name when signed in, else the
computer's user name, capitalised, the name to start a sign-in with.
`Cloud.signIn` signs in by name (a local sign-in for testing: one account per server, by name alone, so another name
is refused with `OneAccountOnly`); when another live device of the account already has this computer's name, it is
enrolled beside it under the next free name (`Beside` names the device that holds it, which stays listed);
`Cloud.signOut` removes this computer from the account. `Cloud.revoke` removes any
listed device; a paired phone is unpaired, which needs `"devices": "pair"` too. Signing in again from this computer
reuses its own device, however many times it is asked.

A widget that TeaIDE does not ship asks the person on a consent card before each of these calls; `Cloud.waiting` lists
this widget's calls that wait for that answer now, so the widget can say so. The same call asked again while its card
is open shares that card.

-}

import Agent exposing (Task)
import Json.Decode as Decode
import Json.Encode as Encode
import Live


{-| Whether a cloud server is set, and whether this computer is signed in to it: the account's name and this
computer's device name.
-}
type Account
    = Unconfigured
    | SignedOut
    | SignedIn { name : String, device : String }


{-| The name this computer was enrolled under: the one asked for, or the next free one beside the device that has it.
-}
type Naming
    = AsAsked
    | Beside String


{-| What a device is to this computer: itself, another device of the account, or a phone paired here.
-}
type Kind
    = ThisDevice
    | OnTheAccount
    | PairedHere


{-| What a device is: a phone, this computer when TeaIDE knows it is a Mac, another computer, or unrecorded (enrolled
before kinds were recorded).
-}
type Form
    = Phone
    | Mac
    | Computer
    | Unrecorded


{-| A call of this widget's that waits for the person's answer on a consent card: a sign-in, a sign-out, or removing
the device of that id.
-}
type Waiting
    = WaitingToSignIn
    | WaitingToSignOut
    | WaitingToRevoke String


{-| A device: its id, its name, what it is to this computer, and what it is.
-}
type alias Device =
    { id : String, name : String, kind : Kind, form : Form }


{-| Why a sign-in, a sign-out or a revoke did not happen.
-}
type Problem
    = NoServer
    | OneAccountOnly
    | NotSignedIn
    | Unreachable
    | Refused
    | UnknownDevice
    | NameEmpty
    | NameTooLong
    | NameNotText
    | OwnerOnly
    | NobodyPressed
    | Declined
    | NotGranted
    | Failed String


account : (Account -> msg) -> Sub msg
account toMsg =
    let
        standing =
            Decode.field "state" Decode.string
                |> Decode.andThen
                    (\state ->
                        case state of
                            "signed_in" ->
                                Decode.map2 (\name device -> SignedIn { name = name, device = device })
                                    (Decode.field "name" Decode.string)
                                    (Decode.field "device" Decode.string)

                            "signed_out" ->
                                Decode.succeed SignedOut

                            _ ->
                                Decode.succeed Unconfigured
                    )
    in
    Live.listen "cloud.account" (\value -> toMsg (Result.withDefault Unconfigured (Decode.decodeValue standing value)))


devices : (List Device -> msg) -> Sub msg
devices toMsg =
    let
        kind word =
            case word of
                "this" ->
                    ThisDevice

                "paired" ->
                    PairedHere

                _ ->
                    OnTheAccount

        form word =
            case word of
                "phone" ->
                    Phone

                "mac" ->
                    Mac

                "computer" ->
                    Computer

                _ ->
                    Unrecorded

        device =
            Decode.map4 (\id name made shaped -> { id = id, name = name, kind = made, form = shaped })
                (Decode.field "device" Decode.string)
                (Decode.field "name" Decode.string)
                (Decode.field "kind" (Decode.map kind Decode.string))
                (Decode.oneOf [ Decode.field "form" (Decode.map form Decode.string), Decode.succeed Unrecorded ])
    in
    Live.listen "cloud.devices" (\value -> toMsg (Result.withDefault [] (Decode.decodeValue (Decode.list device) value)))


owner : (String -> msg) -> Sub msg
owner toMsg =
    Live.listen "cloud.owner" (\value -> toMsg (Result.withDefault "" (Decode.decodeValue (Decode.field "name" Decode.string) value)))


waiting : (List Waiting -> msg) -> Sub msg
waiting toMsg =
    let
        call =
            Decode.field "call" Decode.string
                |> Decode.andThen
                    (\word ->
                        case word of
                            "sign_in" ->
                                Decode.succeed WaitingToSignIn

                            "sign_out" ->
                                Decode.succeed WaitingToSignOut

                            "revoke" ->
                                Decode.map WaitingToRevoke (Decode.field "device" Decode.string)

                            _ ->
                                Decode.fail word
                    )
    in
    Live.listen "cloud.waiting" (\value -> toMsg (Result.withDefault [] (Decode.decodeValue (Decode.list call) value)))


signIn : String -> Task Problem { name : String, device : String, naming : Naming }
signIn name =
    let
        signed =
            Decode.field "kind" Decode.string
                |> Decode.andThen
                    (\kind ->
                        if kind == "cloud.signed_in" then
                            Decode.field "payload"
                                (Decode.map3 (\named device naming -> { name = named, device = device, naming = naming })
                                    (Decode.field "name" Decode.string)
                                    (Decode.field "device" Decode.string)
                                    (Decode.oneOf [ Decode.field "beside" (Decode.map Beside Decode.string), Decode.succeed AsAsked ])
                                )

                        else
                            Decode.fail kind
                    )
    in
    Elm.Kernel.Agent.call "cloud.sign_in" (Encode.object [ ( "kind", Encode.string "cloud.sign_in" ), ( "payload", Encode.object [ ( "name", Encode.string name ) ] ) ])
        |> Agent.mapErr problem
        |> Agent.andThen
            (\answer ->
                case Decode.decodeValue (Decode.index 0 signed) answer of
                    Ok done ->
                        Agent.succeed done

                    Err _ ->
                        Agent.fail (Failed "no sign-in came back")
            )


signOut : Task Problem ()
signOut =
    Elm.Kernel.Agent.call "cloud.sign_out" (Encode.object [ ( "kind", Encode.string "cloud.sign_out" ), ( "payload", Encode.object [] ) ])
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


revoke : Device -> Task Problem ()
revoke device =
    Elm.Kernel.Agent.call "cloud.revoke" (Encode.object [ ( "kind", Encode.string "cloud.revoke" ), ( "payload", Encode.object [ ( "device", Encode.string device.id ) ] ) ])
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


problem : String -> Problem
problem said =
    case said of
        "cloud_unconfigured" ->
            NoServer

        "cloud_one_account_only" ->
            OneAccountOnly

        "cloud_signed_out" ->
            NotSignedIn

        "cloud_unreachable" ->
            Unreachable

        "cloud_refused" ->
            Refused

        "cloud_device_unknown" ->
            UnknownDevice

        "device_unknown" ->
            UnknownDevice

        "name_empty" ->
            NameEmpty

        "name_too_long" ->
            NameTooLong

        "name_not_text" ->
            NameNotText

        "owner_only" ->
            OwnerOnly

        "not_permitted" ->
            OwnerOnly

        "unattended" ->
            NobodyPressed

        "declined" ->
            Declined

        _ ->
            if String.startsWith "the manifest does not grant" said then
                NotGranted

            else
                Failed said
