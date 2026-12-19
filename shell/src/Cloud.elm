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


{-| Why the Mac did not take the code typed: not its code, run out, or refused for no reason the phone is told.
-}
type Refusal
    = WrongCode
    | ExpiredCode
    | UnknownRefusal


{-| Where the browser side stands, one constructor per screen of the board.
-}
type Standing
    = Starting
    | SignedOut
    | Signing
    | SignInFailed
    | Choosing { account : String, via : Maybe Provider, macs : List Mac }
    | Pairing { mac : Mac, refusal : Maybe Refusal }
    | Locked Mac
    | Connecting Mac
    | Offline Mac
    | Older { mac : Mac, core : String, shell : String }
    | Newer { mac : Mac, core : String, shell : String }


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
    | Away { standing : Standing, code : String, naming : Naming, sending : Sending }


type Msg
    = SignIn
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

        versions made =
            Decode.map3 (\found core shell -> made { mac = found, core = core, shell = shell }) mac (Decode.field "core" Decode.string) (Decode.field "shell" Decode.string)

        provider =
            Decode.string
                |> Decode.andThen
                    (\word ->
                        case word of
                            "github" ->
                                Decode.succeed GitHub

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
                    Decode.succeed SignedOut

                "signing" ->
                    Decode.succeed Signing

                "sign-in-failed" ->
                    Decode.succeed SignInFailed

                "choosing" ->
                    Decode.map3 (\account via macs -> Choosing { account = account, via = via, macs = macs })
                        (Decode.field "account" Decode.string)
                        (Decode.maybe (Decode.field "via" provider))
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
                            }

                        Direct ->
                            { code = "", naming = Suggested (Maybe.withDefault "" stood.phone) }
            in
            Away { standing = stood.standing, code = kept.code, naming = kept.naming, sending = Composing }


update : Msg -> Cloud -> ( Cloud, Maybe Encode.Value )
update msg cloud =
    let
        order word fields =
            Just (Encode.object (( "action", Encode.string "cloud" ) :: ( "do", Encode.string word ) :: fields))
    in
    case ( msg, cloud ) of
        ( _, Direct ) ->
            ( cloud, Nothing )

        ( SignIn, _ ) ->
            ( cloud, order "sign-in" [ ( "provider", Encode.string "github" ) ] )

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

        ( Macs, _ ) ->
            ( cloud, order "macs" [] )

        ( Reload, _ ) ->
            ( cloud, order "reload" [] )

        ( SignOut, _ ) ->
            ( cloud, order "sign-out" [] )

        ( Back, Away away ) ->
            ( Away { away | standing = SignedOut }, Nothing )


view : (Msg -> msg) -> Cloud -> Maybe (Html msg)
view wrap cloud =
    let
        press slot weight label msg =
            Ui.Os.submitted { slot = slot, label = label, weight = weight, readiness = Ui.Os.Ready, onPress = wrap msg }

        otherMac =
            press "cloud-macs" Ui.Os.Light "Choose another Mac" Macs

        signOut =
            press "cloud-sign-out" Ui.Os.Light "Sign out" SignOut

        page label placing body =
            Ui.Os.phonePage { label = label, placing = placing, body = body }

        shown away =
            case away.standing of
                Starting ->
                    page "Connecting" Ui.Os.InMiddle [ Ui.Os.live "Connecting to TeaIDE…" ]

                SignedOut ->
                    page "TeaIDE on your phone"
                        Ui.Os.FromTop
                        [ Ui.Os.pageTitle Ui.Os.Bare "TeaIDE on your phone"
                        , Ui.Os.said "Answer your agents, allow and review while you’re away. Your Mac does the work; this phone reaches it from any network, sealed end to end."
                        , Ui.Os.informed { lead = "On iPhone, add it to your Home Screen first.", said = "Then open it from there and sign in once. Only then can it notify you." }
                        , Ui.Os.signIn { slot = "cloud-sign-in", brand = Ui.Os.GitHubBrand, label = "Continue with GitHub", onPress = wrap SignIn }
                        , Ui.Os.helper "More ways to sign in come soon. TeaIDE gets your name, email and picture only, never your repositories or files."
                        , Ui.Os.helperLink { said = "No Mac with TeaIDE yet?", label = "Download for Mac", link = "https://teaide.dev" }
                        ]

                Signing ->
                    page "Signing you in"
                        Ui.Os.InMiddle
                        [ Ui.Os.live "Signing you in…"
                        , Ui.Os.said "Back from GitHub. TeaIDE’s cloud is finishing your sign-in."
                        , Ui.Os.helper "It takes a few seconds. After 20 seconds, this page says what went wrong."
                        ]

                SignInFailed ->
                    page "Sign-in didn’t finish"
                        Ui.Os.FromTop
                        [ Ui.Os.pageTitle Ui.Os.Bare "Sign-in didn’t finish"
                        , Ui.Os.said "GitHub didn’t send you back, or the page was closed. Nothing was saved."
                        , press "cloud-sign-in" Ui.Os.Lead "Try again" SignIn
                        , press "cloud-back" Ui.Os.Light "Back" Back
                        ]

                Choosing choosing ->
                    let
                        with =
                            Maybe.withDefault "" (Maybe.map (\GitHub -> " with GitHub") choosing.via)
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

                Newer newer ->
                    page "This app is older than your Mac’s TeaIDE"
                        Ui.Os.FromTop
                        [ Ui.Os.pageTitle Ui.Os.Bare "This app is older than your Mac’s TeaIDE"
                        , Ui.Os.said (newer.mac.name ++ " has TeaIDE " ++ newer.core ++ ". This app is " ++ newer.shell ++ ". Reload to get the new one; nothing on the phone is lost.")
                        , press "cloud-reload" Ui.Os.Lead "Reload" Reload
                        ]
    in
    case cloud of
        Direct ->
            Nothing

        Away away ->
            Just (shown away)
