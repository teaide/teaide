module Cloud exposing (Cloud, Heard, Msg, direct, hear, heard, update, view)

{-| The phone app on the web (app.teaide.dev, board L "Your phone from anywhere"): where the browser side stands on its way through TeaIDE's cloud to a Mac, and the screens it shows until that Mac answers.
-}

import Html exposing (Html)
import Json.Decode as Decode
import Json.Encode as Encode
import Protocol
import Ui.Os


{-| A Mac that runs TeaIDE signed in as the person, by its device and its name.
-}
type alias Mac =
    { device : String, name : String }


{-| Who vouches for the person's sign-in.
-}
type Provider
    = GitHub
    | Google
    | Apple
    | Microsoft


{-| How a sign-in on this page began: with a provider, or a company's sign-in by a work email.
-}
type Way
    = With Provider
    | AtWorkAs String


{-| How the account signed in: with a provider, or its company's sign-in.
-}
type Via
    = Vouched Provider
    | Company


{-| Whether the cloud offers a company's sign-in by work email.
-}
type AtWork
    = WorkSignIn
    | NoWorkSignIn


{-| The ways the cloud offers to sign in, providers in the board's order.
-}
type alias Ways =
    { providers : List Provider, atWork : AtWork }


{-| What the sign-in page knows of the cloud's ways: none until it answers.
-}
type Offer
    = Unanswered
    | Answered Ways


{-| Why the cloud did not start a company's sign-in: no company for the email's domain, or no email.
-}
type Turned
    = NoCompany String
    | NotAnEmail


{-| Why the Mac did not take the code typed: not its code, run out, or refused for no reason the phone is told.
-}
type Refusal
    = WrongCode
    | ExpiredCode
    | UnknownRefusal


{-| What a company's link opens: one chat, or a project.
-}
type Opens
    = AChat
    | AProject


{-| Why a guest of a company's link is not signed in yet: an address elsewhere, a company with no sign-in here, or a sign-in that did not finish.
-}
type Unsigned
    = Elsewhere
    | NoSignIn
    | Unfinished


{-| Where the browser side stands, one constructor per screen of the board.
-}
type Standing
    = Starting
    | SignedOut Offer
    | SigningInAtWork { ways : Ways, turned : Maybe Turned }
    | Signing Way
    | SignInFailed (Maybe Way)
    | Choosing { account : String, via : Maybe Via, macs : List Mac }
    | Pairing { mac : Mac, refusal : Maybe Refusal }
    | Locked Mac
    | Connecting Mac
    | Offline Mac
    | Older { mac : Mac, core : String, shell : String }
    | Newer { mac : Mac, core : String, shell : String }
    | Stale { mac : Mac, core : String, shell : String }
    | Visiting { mac : Mac, by : Maybe String }
    | Unvisited { mac : Mac, by : Maybe String }
    | Colleagues { by : Maybe String, company : String, domain : String, opens : Opens, unsigned : Maybe Unsigned }
    | Outsider { by : Maybe String, company : String, domain : String, email : Maybe String }
    | Ended { mac : Mac, by : Maybe String }


{-| What the browser side said: the Mac is reached (or serves this page itself), or where it stands, with this phone's name once known.
-}
type Heard
    = Passed
    | Stood { standing : Standing, phone : Maybe String }


{-| This phone's name in the pair form: the one the browser suggests, or the one the person typed.
-}
type Naming
    = Suggested String
    | Renamed String


{-| Whether the pair form's code went to the Mac and waits for its answer.
-}
type Sending
    = Composing
    | Sent


{-| The phone app: the normal app, or a screen of the way through the cloud with what the pair form holds.
-}
type Cloud
    = Direct
    | Away { standing : Standing, code : String, naming : Naming, email : String, sending : Sending }


type Msg
    = SignIn Way
    | AtWorkStep
    | OtherAccount
    | Emailed String
    | Choose String
    | Coded String
    | Named String
    | Pair
    | Ask
    | Retry
    | Macs
    | Reload
    | SignOut
    | Back


direct : Cloud
direct =
    Direct


named : Naming -> String
named naming =
    case naming of
        Suggested suggested ->
            suggested

        Renamed renamed ->
            renamed


heard : Decode.Decoder Heard
heard =
    let
        mac =
            Decode.map2 Mac (Decode.field "device" Decode.string) (Decode.field "name" Decode.string)

        visited made =
            Decode.map2 (\found by -> made { mac = found, by = by }) mac (Decode.maybe (Decode.field "by" Decode.string))

        versions made =
            Decode.map3 (\found core shell -> made { mac = found, core = core, shell = shell }) mac (Decode.field "core" Decode.string) (Decode.field "shell" Decode.string)

        provider word =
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

        via =
            Decode.string
                |> Decode.andThen
                    (\word ->
                        case ( word, provider word ) of
                            ( _, Just vouching ) ->
                                Decode.succeed (Vouched vouching)

                            ( "sso", Nothing ) ->
                                Decode.succeed Company

                            ( other, Nothing ) ->
                                Decode.fail other
                    )

        way =
            Decode.oneOf
                [ Decode.field "provider" Decode.string
                    |> Decode.andThen (\word -> Maybe.withDefault (Decode.fail word) (Maybe.map (Decode.succeed << With) (provider word)))
                , Decode.map AtWorkAs (Decode.field "email" Decode.string)
                ]

        ways =
            Decode.map2
                (\words atWork ->
                    let
                        offered =
                            List.filterMap provider words
                    in
                    { providers = List.filter (\each -> List.member each offered) [ GitHub, Google, Apple, Microsoft ], atWork = atWork }
                )
                (Decode.field "providers" (Decode.list Decode.string))
                (Decode.field "sso" Decode.string
                    |> Decode.map
                        (\word ->
                            case word of
                                "offered" ->
                                    WorkSignIn

                                _ ->
                                    NoWorkSignIn
                        )
                )

        turned =
            Decode.field "refused" Decode.string
                |> Decode.andThen
                    (\word ->
                        case word of
                            "no-sso" ->
                                Decode.map NoCompany (Decode.field "domain" Decode.string)

                            "not-an-email" ->
                                Decode.succeed NotAnEmail

                            other ->
                                Decode.fail other
                    )

        refused found =
            Decode.field "refused" Decode.string
                |> Decode.andThen
                    (\word ->
                        case word of
                            "" ->
                                Decode.succeed (Pairing { mac = found, refusal = Nothing })

                            "wrong" ->
                                Decode.succeed (Pairing { mac = found, refusal = Just WrongCode })

                            "expired" ->
                                Decode.succeed (Pairing { mac = found, refusal = Just ExpiredCode })

                            "unknown" ->
                                Decode.succeed (Pairing { mac = found, refusal = Just UnknownRefusal })

                            "locked" ->
                                Decode.succeed (Locked found)

                            other ->
                                Decode.fail other
                    )

        standing state =
            case state of
                "starting" ->
                    Decode.succeed Starting

                "signed-out" ->
                    Decode.map SignedOut (Decode.oneOf [ Decode.map Answered ways, Decode.succeed Unanswered ])

                "at-work" ->
                    Decode.map2 (\offered why -> SigningInAtWork { ways = offered, turned = Just why }) ways turned

                "signing" ->
                    Decode.map Signing way

                "sign-in-failed" ->
                    Decode.map SignInFailed (Decode.maybe way)

                "choosing" ->
                    Decode.map3 (\account route macs -> Choosing { account = account, via = route, macs = macs })
                        (Decode.field "account" Decode.string)
                        (Decode.maybe (Decode.field "via" via))
                        (Decode.field "macs" (Decode.list mac))

                "asking" ->
                    Decode.map (\found -> Pairing { mac = found, refusal = Nothing }) mac

                "pairing" ->
                    mac |> Decode.andThen refused

                "connecting" ->
                    Decode.map Connecting mac

                "offline" ->
                    Decode.map Offline mac

                "older" ->
                    versions Older

                "newer" ->
                    versions Newer

                "stale" ->
                    versions Stale

                "visiting" ->
                    visited Visiting

                "unvisited" ->
                    visited Unvisited

                "colleagues" ->
                    Decode.map5 (\by company domain opens unsigned -> Colleagues { by = by, company = company, domain = domain, opens = opens, unsigned = unsigned })
                        (Decode.maybe (Decode.field "by" Decode.string))
                        (Decode.field "company" Decode.string)
                        (Decode.field "domain" Decode.string)
                        (Decode.field "opens" Decode.string
                            |> Decode.map
                                (\word ->
                                    case word of
                                        "chat" ->
                                            AChat

                                        _ ->
                                            AProject
                                )
                        )
                        (Decode.field "refused" Decode.string
                            |> Decode.map
                                (\word ->
                                    case word of
                                        "elsewhere" ->
                                            Just Elsewhere

                                        "no-sign-in" ->
                                            Just NoSignIn

                                        "unfinished" ->
                                            Just Unfinished

                                        _ ->
                                            Nothing
                                )
                        )

                "outsider" ->
                    Decode.map4 (\by company domain email -> Outsider { by = by, company = company, domain = domain, email = email })
                        (Decode.maybe (Decode.field "by" Decode.string))
                        (Decode.field "company" Decode.string)
                        (Decode.field "domain" Decode.string)
                        (Decode.maybe (Decode.field "email" Decode.string))

                "ended" ->
                    visited Ended

                other ->
                    Decode.fail other
    in
    Protocol.constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "cloud" ->
                        Decode.index 1
                            (Decode.field "state" Decode.string
                                |> Decode.andThen
                                    (\state ->
                                        case state of
                                            "ready" ->
                                                Decode.succeed Passed

                                            "direct" ->
                                                Decode.succeed Passed

                                            _ ->
                                                Decode.map2 (\found phone -> Stood { standing = found, phone = phone })
                                                    (standing state)
                                                    (Decode.maybe (Decode.field "phone" Decode.string))
                                    )
                            )

                    other ->
                        Decode.fail other
            )


hear : Heard -> Cloud -> Cloud
hear told cloud =
    case told of
        Passed ->
            Direct

        Stood stood ->
            let
                kept =
                    case cloud of
                        Away away ->
                            { code =
                                case ( away.standing, stood.standing ) of
                                    ( Pairing _, Pairing _ ) ->
                                        away.code

                                    _ ->
                                        ""
                            , naming =
                                case away.naming of
                                    Renamed _ ->
                                        away.naming

                                    Suggested before ->
                                        Suggested (Maybe.withDefault before stood.phone)
                            , email = away.email
                            }

                        Direct ->
                            { code = "", naming = Suggested (Maybe.withDefault "" stood.phone), email = "" }
            in
            Away { standing = stood.standing, code = kept.code, naming = kept.naming, email = kept.email, sending = Composing }


update : Msg -> Cloud -> ( Cloud, Maybe Encode.Value )
update msg cloud =
    let
        order word fields =
            Just (Encode.object (( "action", Encode.string "cloud" ) :: ( "do", Encode.string word ) :: fields))
    in
    case ( msg, cloud ) of
        ( _, Direct ) ->
            ( cloud, Nothing )

        ( SignIn (With provider), _ ) ->
            ( cloud
            , order "sign-in"
                [ ( "provider"
                  , Encode.string
                        (case provider of
                            GitHub ->
                                "github"

                            Google ->
                                "google"

                            Apple ->
                                "apple"

                            Microsoft ->
                                "microsoft"
                        )
                  )
                ]
            )

        ( SignIn (AtWorkAs email), Away away ) ->
            ( Away { away | sending = Sent }, order "sign-in" [ ( "email", Encode.string (String.trim email) ) ] )

        ( AtWorkStep, Away away ) ->
            ( Away
                { away
                    | standing =
                        case away.standing of
                            SignedOut (Answered offered) ->
                                SigningInAtWork { ways = offered, turned = Nothing }

                            other ->
                                other
                }
            , Nothing
            )

        ( Emailed email, Away away ) ->
            ( Away
                { away
                    | email = email
                    , standing =
                        case away.standing of
                            SigningInAtWork atWork ->
                                SigningInAtWork { atWork | turned = Nothing }

                            Colleagues wanted ->
                                Colleagues { wanted | unsigned = Nothing }

                            other ->
                                other
                }
            , Nothing
            )

        ( Choose device, _ ) ->
            ( cloud, order "choose" [ ( "device", Encode.string device ) ] )

        ( Coded code, Away away ) ->
            ( Away
                { away
                    | code = code
                    , standing =
                        case away.standing of
                            Pairing { mac, refusal } ->
                                Pairing
                                    { mac = mac
                                    , refusal =
                                        Maybe.andThen
                                            (\why ->
                                                case why of
                                                    WrongCode ->
                                                        Nothing

                                                    _ ->
                                                        Just why
                                            )
                                            refusal
                                    }

                            other ->
                                other
                }
            , Nothing
            )

        ( Named name, Away away ) ->
            ( Away { away | naming = Renamed name }, Nothing )

        ( Pair, Away away ) ->
            ( Away { away | sending = Sent }, order "pair" [ ( "code", Encode.string (String.trim away.code) ), ( "name", Encode.string (String.trim (named away.naming)) ) ] )

        ( Ask, Away away ) ->
            ( Away { away | code = "" }, order "ask" [] )

        ( Retry, _ ) ->
            ( cloud, order "retry" [] )

        ( OtherAccount, _ ) ->
            ( cloud, order "other-account" [] )

        ( Macs, _ ) ->
            ( cloud, order "macs" [] )

        ( Reload, _ ) ->
            ( cloud, order "reload" [] )

        ( SignOut, _ ) ->
            ( cloud, order "sign-out" [] )

        ( Back, Away away ) ->
            ( Away
                { away
                    | standing =
                        case away.standing of
                            SigningInAtWork atWork ->
                                SignedOut (Answered atWork.ways)

                            other ->
                                other
                }
            , order "back" []
            )


view : (Msg -> msg) -> Cloud -> Maybe (Html msg)
view wrap cloud =
    let
        inviter =
            Maybe.withDefault "the person who invited you"

        possessive =
            Maybe.withDefault "your" << Maybe.map (\by -> by ++ "’s")

        press slot weight label msg =
            Ui.Os.submitted { slot = slot, label = label, weight = weight, readiness = Ui.Os.Ready, onPress = wrap msg }

        otherMac =
            press "cloud-macs" Ui.Os.Light "Choose another Mac" Macs

        signOut =
            press "cloud-sign-out" Ui.Os.Light "Sign out" SignOut

        page label placing body =
            Ui.Os.phonePage { label = label, placing = placing, body = body }

        vouching provider =
            case provider of
                GitHub ->
                    { brand = Ui.Os.GitHubBrand, label = "GitHub" }

                Google ->
                    { brand = Ui.Os.GoogleBrand, label = "Google" }

                Apple ->
                    { brand = Ui.Os.AppleBrand, label = "Apple" }

                Microsoft ->
                    { brand = Ui.Os.MicrosoftBrand, label = "Microsoft" }

        whose way =
            case way of
                With provider ->
                    (vouching provider).label

                AtWorkAs _ ->
                    "your company’s sign-in"

        emailReady away =
            case ( away.sending, String.trim away.email ) of
                ( Sent, _ ) ->
                    Ui.Os.Answering

                ( Composing, "" ) ->
                    Ui.Os.Unfilled

                ( Composing, _ ) ->
                    Ui.Os.Ready

        shown away =
            case away.standing of
                Starting ->
                    page "Connecting" Ui.Os.InMiddle [ Ui.Os.live "Connecting to TeaIDE…" ]

                SignedOut offer ->
                    page "TeaIDE on your phone"
                        Ui.Os.FromTop
                        ([ Ui.Os.pageTitle Ui.Os.Bare "TeaIDE on your phone"
                         , Ui.Os.said "Answer your agents, allow and review while you’re away. Your Mac does the work; this phone reaches it from any network, sealed end to end."
                         , Ui.Os.informed { lead = "On iPhone, add it to your Home Screen first.", said = "Then open it from there and sign in once. Only then can it notify you." }
                         ]
                            ++ (case offer of
                                    Unanswered ->
                                        [ Ui.Os.live "The TeaIDE cloud isn’t answering yet. The ways to sign in show here as soon as it answers." ]

                                    Answered offered ->
                                        (case offered.providers of
                                            [] ->
                                                []

                                            providers ->
                                                [ Ui.Os.ways
                                                    { title = Ui.Os.Untitled
                                                    , ways = List.map (\provider -> { brand = (vouching provider).brand, label = "Continue with " ++ (vouching provider).label, onPress = wrap (SignIn (With provider)) }) providers
                                                    }
                                                ]
                                        )
                                            ++ (case offered.atWork of
                                                    WorkSignIn ->
                                                        [ Ui.Os.ways { title = Ui.Os.Titled "At work", ways = [ { brand = Ui.Os.WorkBrand, label = "Continue with SSO", onPress = wrap AtWorkStep } ] } ]

                                                    NoWorkSignIn ->
                                                        []
                                               )
                                            ++ (case ( offered.providers, offered.atWork ) of
                                                    ( [], NoWorkSignIn ) ->
                                                        [ Ui.Os.said "This TeaIDE cloud offers no way to sign in yet." ]

                                                    _ ->
                                                        [ Ui.Os.helper "TeaIDE gets your name, email and picture only, never your repositories or files." ]
                                               )
                               )
                            ++ [ Ui.Os.helperLink { said = "No Mac with TeaIDE yet?", label = "Download for Mac", link = "https://teaide.dev" } ]
                        )

                SigningInAtWork atWork ->
                    page "Sign in with SSO"
                        Ui.Os.FromTop
                        [ Ui.Os.pageTitle Ui.Os.Bare "Sign in with SSO"
                        , Ui.Os.said "Your company’s sign-in opens in the browser: Okta, Microsoft Entra, Google Workspace or another SAML or OIDC provider."
                        , Ui.Os.field
                            { slot = "cloud-email"
                            , label = "Work email"
                            , kind = Ui.Os.EmailField
                            , value = away.email
                            , placeholder = ""
                            , under =
                                case atWork.turned of
                                    Nothing ->
                                        Ui.Os.Helped "Your company’s admin sets SSO up once for its domain."

                                    Just (NoCompany domain) ->
                                        Ui.Os.Invalid ("No company sign-in is set up for " ++ domain ++ ". Ask your company’s admin to set SSO up, or go back and continue with another way.")

                                    Just NotAnEmail ->
                                        Ui.Os.Invalid "Type your work email, like max@example.com."
                            , onInput = wrap << Emailed
                            }
                        , Ui.Os.submitted
                            { slot = "cloud-sso"
                            , label = "Continue"
                            , weight = Ui.Os.Lead
                            , readiness = emailReady away
                            , onPress = wrap (SignIn (AtWorkAs away.email))
                            }
                        , press "cloud-back" Ui.Os.Light "Back" Back
                        ]

                Signing way ->
                    page "Signing you in"
                        Ui.Os.InMiddle
                        [ Ui.Os.live "Signing you in…"
                        , Ui.Os.said ("Back from " ++ whose way ++ ". TeaIDE’s cloud is finishing your sign-in.")
                        , Ui.Os.helper "It takes a few seconds. After 20 seconds, this page says what went wrong."
                        ]

                SignInFailed failed ->
                    page "Sign-in didn’t finish"
                        Ui.Os.FromTop
                        ([ Ui.Os.pageTitle Ui.Os.Bare "Sign-in didn’t finish" ]
                            ++ (case failed of
                                    Just way ->
                                        [ Ui.Os.said
                                            ((case way of
                                                With provider ->
                                                    (vouching provider).label

                                                AtWorkAs _ ->
                                                    "Your company’s sign-in"
                                             )
                                                ++ " didn’t send you back, or the page was closed. Nothing was saved."
                                            )
                                        , press "cloud-sign-in" Ui.Os.Lead "Try again" (SignIn way)
                                        ]

                                    Nothing ->
                                        [ Ui.Os.said "TeaIDE’s cloud didn’t finish your sign-in. Nothing was saved." ]
                               )
                            ++ [ press "cloud-back" Ui.Os.Light "Back" Back ]
                        )

                Choosing choosing ->
                    let
                        with =
                            Maybe.withDefault ""
                                (Maybe.map
                                    (\via ->
                                        case via of
                                            Vouched provider ->
                                                " with " ++ (vouching provider).label

                                            Company ->
                                                " with SSO"
                                    )
                                    choosing.via
                                )
                    in
                    case choosing.macs of
                        [] ->
                            page "Install TeaIDE on your Mac first"
                                Ui.Os.FromTop
                                [ Ui.Os.pageTitle Ui.Os.Bare "Install TeaIDE on your Mac first"
                                , Ui.Os.said ("No Mac is signed in as " ++ choosing.account ++ " yet. Install TeaIDE on your Mac and sign in there" ++ with ++ ". It shows up here by itself.")
                                , Ui.Os.helperLink { said = "TeaIDE is the app for your Mac.", label = "Download for Mac", link = "https://teaide.dev" }
                                , Ui.Os.live "Waiting for a Mac to sign in as you…"
                                , signOut
                                ]

                        macs ->
                            page "Choose your Mac"
                                Ui.Os.FromTop
                                [ Ui.Os.pageTitle Ui.Os.Bare "Choose your Mac"
                                , Ui.Os.said ("Signed in as " ++ choosing.account ++ with ++ ". These Macs run TeaIDE signed in as you.")
                                , Ui.Os.machines (List.map (\found -> { key = found.device, title = found.name, status = "Online", onPick = wrap (Choose found.device) }) macs)
                                , Ui.Os.helper "An offline Mac comes back here by itself when it wakes. To pair, this phone still needs the code that Mac shows."
                                , signOut
                                ]

                Pairing pairing ->
                    let
                        name =
                            named away.naming

                        under =
                            Maybe.withDefault Ui.Os.Unsaid
                                (Maybe.map
                                    (\why ->
                                        Ui.Os.Invalid
                                            (case why of
                                                WrongCode ->
                                                    "That isn’t the code your Mac shows."

                                                ExpiredCode ->
                                                    "That code expired. A code works for 5 minutes."

                                                UnknownRefusal ->
                                                    "That didn’t pair. Ask for a new code."
                                            )
                                    )
                                    pairing.refusal
                                )

                        paired =
                            Ui.Os.submitted
                                { slot = "cloud-pair"
                                , label = "Pair"
                                , weight = Ui.Os.Lead
                                , readiness =
                                    case ( away.sending, String.trim away.code, String.trim name ) of
                                        ( Sent, _, _ ) ->
                                            Ui.Os.Answering

                                        ( Composing, "", _ ) ->
                                            Ui.Os.Unfilled

                                        ( Composing, _, "" ) ->
                                            Ui.Os.Unfilled

                                        ( Composing, _, _ ) ->
                                            Ui.Os.Ready
                                , onPress = wrap Pair
                                }

                        askNew =
                            press "cloud-ask" Ui.Os.Outlined "Ask for a new code" Ask
                    in
                    page ("Pair with " ++ pairing.mac.name)
                        Ui.Os.FromTop
                        [ Ui.Os.pageTitle (Ui.Os.Online (pairing.mac.name ++ " · online")) ("Pair with " ++ pairing.mac.name)
                        , Ui.Os.said "Your Mac now shows a code under Waiting for you. Type it here. Signed in as you is not enough: without the code, nothing on this phone reaches your Mac."
                        , Ui.Os.field { slot = "cloud-code", label = "Pairing code", kind = Ui.Os.CodeField, value = away.code, placeholder = "XXXX-XXXX", under = under, onInput = wrap << Coded }
                        , Ui.Os.field { slot = "cloud-name", label = "Name of this phone", kind = Ui.Os.NameField, value = name, placeholder = "", under = Ui.Os.Helped "Shown on your Mac, where you can revoke it.", onInput = wrap << Named }
                        , case pairing.refusal of
                            Just ExpiredCode ->
                                askNew

                            Just UnknownRefusal ->
                                askNew

                            _ ->
                                paired
                        , otherMac
                        ]

                Locked _ ->
                    page "Pairing is stopped"
                        Ui.Os.FromTop
                        [ Ui.Os.pageTitle Ui.Os.Bare "Pairing is stopped"
                        , Ui.Os.said "Five wrong codes in a row, so your Mac stopped every code. Nobody can keep guessing."
                        , Ui.Os.said "If it was you: on your Mac, open Waiting for you and press Make a new code. Then ask again here."
                        , press "cloud-ask" Ui.Os.Outlined "Ask again" Ask
                        , otherMac
                        ]

                Connecting mac ->
                    page ("Connecting to " ++ mac.name)
                        Ui.Os.InMiddle
                        [ Ui.Os.live ("Connecting to " ++ mac.name ++ "…")
                        , Ui.Os.said "Through TeaIDE’s cloud, sealed end to end: the cloud passes it on and can’t read it."
                        , Ui.Os.helper "If your Mac doesn’t answer in 4 seconds, this page says so."
                        ]

                Offline mac ->
                    page "Can’t reach your Mac"
                        Ui.Os.InMiddle
                        [ Ui.Os.pageTitle Ui.Os.Bare "Can’t reach your Mac."
                        , Ui.Os.said "TeaIDE comes back when it can."
                        , Ui.Os.helper (mac.name ++ " may be asleep, closed or offline.")
                        , press "cloud-retry" Ui.Os.Outlined "Try now" Retry
                        , otherMac
                        ]

                Older older ->
                    page "Your Mac’s TeaIDE is older than this app"
                        Ui.Os.FromTop
                        [ Ui.Os.pageTitle Ui.Os.Bare "Your Mac’s TeaIDE is older than this app"
                        , Ui.Os.said (older.mac.name ++ " has TeaIDE " ++ older.core ++ ". This app is " ++ older.shell ++ " and needs " ++ older.shell ++ " or later on the Mac.")
                        , Ui.Os.said "On your Mac, press Update and restart under Waiting for you. Open chats and agents carry on after the restart."
                        , press "cloud-retry" Ui.Os.Outlined "Try again" Retry
                        ]

                Visiting visiting ->
                    page "Opening the invite"
                        Ui.Os.InMiddle
                        [ Ui.Os.live ("Opening " ++ possessive visiting.by ++ " invite…")
                        , Ui.Os.said "Through TeaIDE’s cloud, sealed end to end: the cloud passes it on and can’t read it."
                        , Ui.Os.helper ("If " ++ visiting.mac.name ++ " doesn’t answer in 4 seconds, this page says so.")
                        ]

                Unvisited unvisited ->
                    page "Can’t open the invite"
                        Ui.Os.InMiddle
                        [ Ui.Os.pageTitle Ui.Os.Bare "Can’t open this invite right now."
                        , Ui.Os.said (unvisited.mac.name ++ " may be asleep, closed or offline, or " ++ inviter unvisited.by ++ " ended the invite.")
                        , Ui.Os.helper ("If it stays this way, ask " ++ inviter unvisited.by ++ " for a new link.")
                        , press "cloud-retry" Ui.Os.Outlined "Try now" Retry
                        ]

                Colleagues wanted ->
                    let
                        heading =
                            Maybe.withDefault "Someone" wanted.by
                                ++ (case wanted.opens of
                                        AChat ->
                                            " shared a chat with "

                                        AProject ->
                                            " shared a project with "
                                   )
                                ++ wanted.company
                                ++ "."
                    in
                    page heading
                        Ui.Os.InMiddle
                        [ Ui.Os.pageTitle Ui.Os.Bare heading
                        , Ui.Os.said "Sign in with your work account to open it."
                        , Ui.Os.field
                            { slot = "cloud-email"
                            , label = "Work email"
                            , kind = Ui.Os.EmailField
                            , value = away.email
                            , placeholder = ""
                            , under =
                                case wanted.unsigned of
                                    Nothing ->
                                        Ui.Os.Unsaid

                                    Just Elsewhere ->
                                        Ui.Os.Invalid ("Type your " ++ wanted.domain ++ " address.")

                                    Just NoSignIn ->
                                        Ui.Os.Invalid ("TeaIDE knows no sign-in for " ++ wanted.domain ++ " yet. Tell " ++ inviter wanted.by ++ ".")

                                    Just Unfinished ->
                                        Ui.Os.Invalid "The sign-in didn’t finish. Try again."
                            , onInput = wrap << Emailed
                            }
                        , Ui.Os.submitted
                            { slot = "cloud-sso"
                            , label = "Continue"
                            , weight = Ui.Os.Lead
                            , readiness = emailReady away
                            , onPress = wrap (SignIn (AtWorkAs away.email))
                            }
                        , Ui.Os.helper "TeaIDE gets your name, email and picture only."
                        ]

                Outsider outsider ->
                    page ("This link is only for " ++ outsider.company)
                        Ui.Os.InMiddle
                        [ Ui.Os.pageTitle Ui.Os.Bare ("This link is only for " ++ outsider.company ++ ".")
                        , Ui.Os.said
                            (Maybe.withDefault ("The account you signed in with isn’t an " ++ outsider.domain ++ " account.")
                                (Maybe.map
                                    (\email ->
                                        "You signed in as "
                                            ++ email
                                            ++ (if String.endsWith ("@" ++ outsider.domain) (String.toLower email) then
                                                    ", but nobody at " ++ outsider.company ++ " vouches for that account."

                                                else
                                                    ", which isn’t an " ++ outsider.domain ++ " account."
                                               )
                                    )
                                    outsider.email
                                )
                            )
                        , Ui.Os.helper ("If you should have access, ask " ++ inviter outsider.by ++ " for a link for people outside " ++ outsider.company ++ ".")
                        , press "cloud-other-account" Ui.Os.Outlined "Use another account" OtherAccount
                        ]

                Ended ended ->
                    Ui.Os.guestPage
                        (Ui.Os.Told
                            { heading = "This invite has ended"
                            , said =
                                Maybe.withDefault "The person who invited you ended it, or it ran out. Ask them for a new link."
                                    (Maybe.map (\person -> person ++ " ended it, or it ran out. Ask " ++ person ++ " for a new link.") ended.by)
                            }
                        )

                Newer newer ->
                    page "This app is older than your Mac’s TeaIDE"
                        Ui.Os.FromTop
                        [ Ui.Os.pageTitle Ui.Os.Bare "This app is older than your Mac’s TeaIDE"
                        , Ui.Os.said (newer.mac.name ++ " has TeaIDE " ++ newer.core ++ ". This app is " ++ newer.shell ++ ". Reload to get the new one; nothing on the phone is lost.")
                        , press "cloud-reload" Ui.Os.Lead "Reload" Reload
                        ]

                Stale stale ->
                    page "This app hasn’t been updated yet"
                        Ui.Os.FromTop
                        [ Ui.Os.pageTitle Ui.Os.Bare "This app hasn’t been updated yet"
                        , Ui.Os.said ("Reloading brought back TeaIDE " ++ stale.shell ++ " again, and " ++ stale.mac.name ++ " has " ++ stale.core ++ ", which this app can’t talk to. The new app isn’t published yet; that’s on our side, not yours. Nothing on the phone is lost.")
                        , Ui.Os.helper ("Until then, open TeaIDE on " ++ stale.mac.name ++ " itself.")
                        , press "cloud-reload" Ui.Os.Outlined "Check again" Reload
                        ]
    in
    case cloud of
        Direct ->
            Nothing

        Away away ->
            Just (shown away)
