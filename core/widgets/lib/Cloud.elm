module Cloud exposing (Account(..), Admin(..), Company(..), Looked(..), Rule(..), Seat(..), company, setUpCompany, lookAgain, shareRule, addAdmin, Device, Ended(..), Form(..), Kind(..), Naming(..), Offer, Problem(..), Provider(..), Started, Via(..), Waiting(..), Work(..), account, devices, openSignInAgain, owner, revoke, signIn, signInAtWork, signInWith, signOut, stopSigningIn, waiting)

{-| This computer's TeaIDE account and its devices, for a widget whose app.json holds `"account": "see"` (the account
and its devices) or `"account": "sign-in"` (also signing in and out, and removing a device) in its `rights`. A widget
acts for the person who pressed it and never gets more than that person's rights: only the owner at this computer
signs in.

    subscriptions _ =
        Sub.batch [ Cloud.account GotAccount, Cloud.devices GotDevices ]

    update msg model =
        case msg of
            SignIn provider ->
                ( model, Live.attempt Started (Cloud.signInWith provider) )

`Cloud.account` tells whether a cloud server is set (`TEAIDE_CLOUD`) and where this computer stands with it: signed
out, with the providers the server offers, whether it offers companies' sign-in by work email, and how the last try
ended; signing in, with the code its page in the browser shows; or signed in, as whom, under which device name and
with which provider. `Cloud.devices` lists this computer first, then the account's other devices, then the
phones and tablets paired with this computer over the same Wi-Fi or Tailscale when app.json also grants `"devices"`;
each says what it is as its enrolment recorded it (`Phone`, `Mac` for this computer when TeaIDE knows it runs macOS,
`Computer`), or `Unrecorded` for a device enrolled before kinds were, never guessed from its name; a phone paired here
is a `Phone`. `Cloud.owner` gives the owner's name as people see it: the account's name when signed in, else the
computer's user name, capitalised, the name to start a sign-in with. `Cloud.company` says how the account stands with a
company; `Cloud.setUpCompany`, `Cloud.lookAgain`, `Cloud.shareRule` and `Cloud.addAdmin` set one up and run it, for an
admin only and with `"account": "sign-in"`.
`Cloud.signInWith` starts a sign-in with a provider and `Cloud.signInAtWork` one with the company sign-in of a work
email (`NoCompanySignIn` when the server knows no company for its domain): each opens the sign-in page in the browser
and answers its code and the seconds it works for; `Cloud.account` turns signed in by itself once the person has
signed in there. `Cloud.stopSigningIn` gives up the sign-in under way and `Cloud.openSignInAgain` opens its page
again. `Cloud.signIn` signs in by name, only on a server started with `--local-sign-in` for testing (`LocalOff`
otherwise). When another live device of the account already has this computer's name, it is enrolled beside it under
the next free name (`Beside` names the device that holds it, which stays listed);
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


{-| Whether a cloud server is set, and where this computer stands with it: signed out, before the server has said which
ways it offers (`Reaching`) or after; finishing a sign-in in the browser; or signed in.
-}
type Account
    = Unconfigured
    | Reaching
    | SignedOut Offer
    | SigningIn { code : String, via : Via, until : Int }
    | SignedIn { name : String, device : String, via : Via }


{-| A provider a person signs in with.
-}
type Provider
    = GitHub
    | Google
    | Apple
    | Microsoft


{-| How a sign-in goes: with a provider, with a company's sign-in, or by name for testing.
-}
type Via
    = With Provider
    | AtWork
    | ByName


{-| How the last sign-in in the browser ended when it did not sign in: it did not, it ran out of time, or the
provider's answer was refused, with why.
-}
type Ended
    = NotEnded
    | CodeExpired
    | Refusal String


{-| The ways the server offers, and how the last try ended: its providers in the order to show them, and whether it
signs people in with their company's sign-in by work email.
-}
type alias Offer =
    { providers : List Provider, atWork : Work, ended : Ended }


{-| Whether the server signs people in with their company's sign-in by work email.
-}
type Work
    = WorkSignIn
    | NoWorkSignIn


{-| A sign-in under way: the code its page in the browser shows, and the seconds it works for.
-}
type alias Started =
    { code : String, left : Int }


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
    | LocalOff
    | ProviderOff
    | NoCompanySignIn
    | NotAnEmail
    | NotSigningIn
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
    | DomainTaken
    | NotAtWork
    | SignInAgain
    | Failed String


{-| How the account stands with a company in the cloud: unknown until the cloud says (or on a cloud without companies),
in none, setting one up until its domain shows the record, or in one.
-}
type Company
    = NoCompanies
    | Outside
    | Proving { name : String, domain : String, record : String, looked : Looked }
    | Inside { name : String, domain : String, since : Int, rule : Rule, seat : Seat }


{-| What the last look for the domain's record found.
-}
type Looked
    = NotYet
    | Missing


{-| Whom colleagues may share with: the company unless one of them chooses otherwise, or the company only.
-}
type Rule
    = UnlessChosen
    | OnlyCompany


{-| Whether the person runs the company, and with whom, or is a colleague in it.
-}
type Seat
    = RunsIt (List Admin)
    | Colleague


{-| An admin: this person, another by name, or an address that becomes one when its person signs in.
-}
type Admin
    = You String
    | Another String
    | Awaited String


account : (Account -> msg) -> Sub msg
account toMsg =
    let
        standing =
            Decode.field "state" Decode.string
                |> Decode.andThen
                    (\state ->
                        case state of
                            "signed_in" ->
                                Decode.map3 (\name device via -> SignedIn { name = name, device = device, via = via })
                                    (Decode.field "name" Decode.string)
                                    (Decode.field "device" Decode.string)
                                    (Decode.field "via" (Decode.map viaOf Decode.string))

                            "signing_in" ->
                                Decode.map3 (\code via until -> SigningIn { code = code, via = via, until = until })
                                    (Decode.field "code" Decode.string)
                                    (Decode.field "way" (Decode.map viaOf Decode.string))
                                    (Decode.field "until" Decode.int)

                            "signed_out" ->
                                Decode.oneOf
                                    [ Decode.field "providers" (Decode.list Decode.string) |> Decode.andThen (\_ -> offered)
                                    , Decode.succeed Reaching
                                    ]

                            _ ->
                                Decode.succeed Unconfigured
                    )

        offered =
            Decode.map3 (\providers sso ended -> SignedOut { providers = List.filterMap providerOf providers, atWork = workOf sso, ended = ended })
                (Decode.field "providers" (Decode.list Decode.string))
                (Decode.oneOf [ Decode.field "sso" Decode.string, Decode.succeed "none" ])
                (Decode.oneOf
                    [ Decode.field "ended" Decode.string
                        |> Decode.andThen
                            (\ended ->
                                case ended of
                                    "expired" ->
                                        Decode.succeed CodeExpired

                                    _ ->
                                        Decode.map Refusal (Decode.oneOf [ Decode.field "report" Decode.string, Decode.succeed "" ])
                            )
                    , Decode.succeed NotEnded
                    ]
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


company : (Company -> msg) -> Sub msg
company toMsg =
    let
        rule word =
            case word of
                "only_company" ->
                    OnlyCompany

                _ ->
                    UnlessChosen

        looked word =
            case word of
                "missing" ->
                    Missing

                _ ->
                    NotYet

        admin =
            Decode.map2
                (\word called ->
                    case word of
                        "you" ->
                            You called

                        "awaited" ->
                            Awaited called

                        _ ->
                            Another called
                )
                (Decode.field "admin" Decode.string)
                (Decode.field "called" Decode.string)

        domainOf email =
            Maybe.withDefault email (List.head (List.drop 1 (String.split "@" email)))

        standing =
            Decode.field "standing" Decode.string
                |> Decode.andThen
                    (\word ->
                        case word of
                            "outside" ->
                                Decode.succeed Outside

                            "proving" ->
                                Decode.field "proving"
                                    (Decode.map4 (\name email record found -> Proving { name = name, domain = domainOf email, record = record, looked = found })
                                        (Decode.field "name" Decode.string)
                                        (Decode.field "email" Decode.string)
                                        (Decode.field "record" Decode.string)
                                        (Decode.field "looked" (Decode.map looked Decode.string))
                                    )

                            "inside" ->
                                Decode.field "company"
                                    (Decode.map5 (\name domain since kept seat -> Inside { name = name, domain = domain, since = since, rule = kept, seat = seat })
                                        (Decode.field "name" Decode.string)
                                        (Decode.field "domain" Decode.string)
                                        (Decode.field "since" (Decode.map round Decode.float))
                                        (Decode.field "rule" (Decode.map rule Decode.string))
                                        (Decode.oneOf [ Decode.field "admins" (Decode.map RunsIt (Decode.list admin)), Decode.succeed Colleague ])
                                    )

                            _ ->
                                Decode.succeed NoCompanies
                    )
    in
    Live.listen "cloud.company" (\value -> toMsg (Result.withDefault NoCompanies (Decode.decodeValue standing value)))


ran : Encode.Value -> Task Problem ()
ran act =
    Elm.Kernel.Agent.call "cloud.company" (Encode.object [ ( "kind", Encode.string "cloud.company" ), ( "payload", Encode.object [ ( "act", act ) ] ) ])
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


setUpCompany : { name : String, email : String } -> Task Problem ()
setUpCompany found =
    ran (Encode.list identity [ Encode.string "found", Encode.object [ ( "name", Encode.string (String.trim found.name) ), ( "email", Encode.string (String.trim found.email) ) ] ])


lookAgain : Task Problem ()
lookAgain =
    ran (Encode.string "check")


shareRule : Rule -> Task Problem ()
shareRule kept =
    let
        word =
            case kept of
                UnlessChosen ->
                    "unless_chosen"

                OnlyCompany ->
                    "only_company"
    in
    ran (Encode.list identity [ Encode.string "rule", Encode.object [ ( "rule", Encode.string word ) ] ])


addAdmin : String -> Task Problem ()
addAdmin email =
    ran (Encode.list identity [ Encode.string "admin", Encode.object [ ( "email", Encode.string (String.trim email) ) ] ])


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


providerOf : String -> Maybe Provider
providerOf word =
    case word of
        "github" ->
            Just GitHub

        "google" ->
            Just Google

        "apple" ->
            Just Apple

        "microsoft" ->
            Just Microsoft

        _ ->
            Nothing


workOf : String -> Work
workOf word =
    case word of
        "offered" ->
            WorkSignIn

        _ ->
            NoWorkSignIn


viaOf : String -> Via
viaOf word =
    case ( word, providerOf word ) of
        ( _, Just provider ) ->
            With provider

        ( "sso", Nothing ) ->
            AtWork

        _ ->
            ByName


started : Encode.Value -> Task Problem Started
started way =
    let
        answer =
            Decode.field "kind" Decode.string
                |> Decode.andThen
                    (\kind ->
                        if kind == "cloud.signing_in" then
                            Decode.field "payload" (Decode.map2 Started (Decode.field "code" Decode.string) (Decode.field "left" Decode.int))

                        else
                            Decode.fail kind
                    )
    in
    Elm.Kernel.Agent.call "cloud.sign_in" (Encode.object [ ( "kind", Encode.string "cloud.sign_in" ), ( "payload", Encode.object [ ( "way", way ) ] ) ])
        |> Agent.mapErr problem
        |> Agent.andThen
            (\answered ->
                case Decode.decodeValue (Decode.index 0 answer) answered of
                    Ok done ->
                        Agent.succeed done

                    Err _ ->
                        Agent.fail (Failed "no sign-in started")
            )


signInWith : Provider -> Task Problem Started
signInWith provider =
    let
        word =
            case provider of
                GitHub ->
                    "github"

                Google ->
                    "google"

                Apple ->
                    "apple"

                Microsoft ->
                    "microsoft"
    in
    started (Encode.list identity [ Encode.string "with", Encode.object [ ( "provider", Encode.string word ) ] ])


signInAtWork : String -> Task Problem Started
signInAtWork email =
    started (Encode.list identity [ Encode.string "at_work", Encode.object [ ( "email", Encode.string (String.trim email) ) ] ])


stopSigningIn : Task Problem ()
stopSigningIn =
    Elm.Kernel.Agent.call "cloud.sign_in_stop" (Encode.object [ ( "kind", Encode.string "cloud.sign_in_stop" ), ( "payload", Encode.object [] ) ])
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


openSignInAgain : Task Problem ()
openSignInAgain =
    Elm.Kernel.Agent.call "cloud.sign_in_reopen" (Encode.object [ ( "kind", Encode.string "cloud.sign_in_reopen" ), ( "payload", Encode.object [] ) ])
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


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
    Elm.Kernel.Agent.call "cloud.sign_in" (Encode.object [ ( "kind", Encode.string "cloud.sign_in" ), ( "payload", Encode.object [ ( "way", Encode.list identity [ Encode.string "by_name", Encode.object [ ( "name", Encode.string name ) ] ] ) ] ) ])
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

        "cloud_local_off" ->
            LocalOff

        "cloud_provider_off" ->
            ProviderOff

        "cloud_no_sso" ->
            NoCompanySignIn

        "cloud_email_invalid" ->
            NotAnEmail

        "cloud_not_signing_in" ->
            NotSigningIn

        "cloud_signed_out" ->
            NotSignedIn

        "cloud_unreachable" ->
            Unreachable

        "cloud_refused" ->
            Refused

        "company_domain_taken" ->
            DomainTaken

        "company_not_at_work" ->
            NotAtWork

        "company_sign_in_again" ->
            SignInAgain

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
