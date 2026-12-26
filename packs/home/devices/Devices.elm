module Devices exposing (main)

{-| Your devices (board L, People.dc.html): the sheet the name in Home's top line opens. Signed out it offers the
providers the cloud offers and a company's sign-in by work email, and while the person finishes in the browser it shows
the code the sign-in page shows; signed in it lists this computer, the account's other devices and the phones paired here, says
how a phone reaches this computer, lets the person allow phones on this Wi-Fi (after a sheet that asks) or turn
that off, and offers a one-time code to add one. On a cloud with companies it also sets one up: its name and work email,
the record that shows the domain is theirs, then whom colleagues may share with and who else runs it. A factory widget: it uses only the public `Cloud` and `Phone`
modules and the rights in its app.json.
-}

import Cloud
import Live
import Phone
import Widget exposing (Widget)


type Standing
    = Unknown
    | Known Cloud.Account


type Entry
    = Untouched
    | Written String


type Code
    = NoCode
    | Making
    | Offered { pairing : Phone.Pairing, left : Int }
    | Unoffered Phone.Problem


type Asking
    = NotAsking
    | Asking String


type Note
    = Quiet
    | Told String
    | Noted String


type Step
    = Choosing
    | AtWork


type Pane
    = Plain
    | Ways
    | Consent
    | AtCompany
    | CompanyAnew
    | CompanyAdmin


{-| The rule on the company's sheet: as it stands, or one picked and not saved yet. -}
type Ruling
    = AsItStands
    | Picked Cloud.Rule


type Call
    = SigningIn
    | SigningOut
    | Revoking String
    | Running


type alias Model =
    { standing : Standing
    , devices : List Cloud.Device
    , reach : Phone.Reachable
    , entry : Entry
    , step : Step
    , code : Code
    , asking : Asking
    , note : Note
    , pane : Pane
    , pending : List Call
    , waiting : List Cloud.Waiting
    , company : Cloud.Company
    , companyName : String
    , workEmail : String
    , adminEmail : String
    , ruling : Ruling
    }


type Msg
    = GotAccount Cloud.Account
    | GotDevices (List Cloud.Device)
    | GotReach Phone.Reachable
    | GotWaiting (List Cloud.Waiting)
    | Typed String
    | SignInWith Cloud.Provider
    | Choose Step
    | SignInAtWork String
    | ContinueAtWork
    | Started (Result Cloud.Problem Cloud.Started)
    | Cancel
    | Cancelled (Result Cloud.Problem ())
    | Reopen
    | Reopened (Result Cloud.Problem ())
    | SignOut
    | SignedOut (Result Cloud.Problem ())
    | Ask String
    | Unask
    | Revoke Cloud.Device
    | Revoked Cloud.Device (Result Cloud.Problem ())
    | Test String
    | Tested (Result Phone.Problem ())
    | Pair
    | Paired (Result Phone.Problem Phone.Pairing)
    | Tick
    | Show Pane
    | Allow
    | Allowed (Result Phone.Problem ())
    | TurnOff
    | TurnedOff (Result Phone.Problem ())
    | GotCompany Cloud.Company
    | NamedCompany String
    | WroteWorkEmail String
    | WroteAdminEmail String
    | SetUp
    | IsSetUp (Result Cloud.Problem ())
    | LookAgain
    | Looked (Result Cloud.Problem ())
    | Rules Cloud.Rule
    | SaveRule
    | SavedRule (Result Cloud.Problem ())
    | AddAdmin
    | AddedAdmin (Result Cloud.Problem ())


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { standing = Unknown, devices = [], reach = { reach = Phone.NotReachable, origin = "", wifi = Phone.WifiUnavailable "" }, entry = Untouched, step = Choosing, code = NoCode, asking = NotAsking, note = Quiet, pane = Plain, pending = [], waiting = [], company = Cloud.NoCompanies, companyName = "", workEmail = "", adminEmail = "", ruling = AsItStands }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.batch [ Cloud.account GotAccount, Cloud.devices GotDevices, Cloud.waiting GotWaiting, Cloud.company GotCompany, Phone.reach GotReach ]
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        said problem =
            case problem of
                Cloud.NoServer ->
                    "No TeaIDE cloud is set for this computer. Start TeaIDE with TEAIDE_CLOUD set to its address."

                Cloud.LocalOff ->
                    "This TeaIDE cloud takes no sign-in by name."

                Cloud.ProviderOff ->
                    "This TeaIDE cloud no longer offers that way to sign in."

                Cloud.NoCompanySignIn ->
                    "No company sign-in is set up for "
                        ++ (case String.split "@" (typed model.entry) of
                                [ _, domain ] ->
                                    domain

                                _ ->
                                    "that address"
                           )
                        ++ ". Ask your company’s admin to set SSO up, or go back and continue with another way."

                Cloud.NotAnEmail ->
                    "Type your work email, like max@example.com."

                Cloud.NotSigningIn ->
                    "No sign-in waits for the browser any more."

                Cloud.NotSignedIn ->
                    "This computer is not signed in to TeaIDE."

                Cloud.Unreachable ->
                    "The TeaIDE cloud isn’t answering. Try again in a moment."

                Cloud.Refused ->
                    "The TeaIDE cloud refused it."

                Cloud.UnknownDevice ->
                    "Your account has no such device any more."

                Cloud.NameEmpty ->
                    "Type your name first."

                Cloud.NameTooLong ->
                    "That name is too long."

                Cloud.NameNotText ->
                    "A name is letters, digits and spaces."

                Cloud.OwnerOnly ->
                    "Only the owner at this computer can do that."

                Cloud.NobodyPressed ->
                    "Press the button yourself to do that."

                Cloud.Declined ->
                    "You said no."

                Cloud.NotGranted ->
                    "Your devices has no right to do that here."

                Cloud.DomainTaken ->
                    "Another company already showed that this domain is theirs."

                Cloud.NotAtWork ->
                    "That address isn’t at your company’s domain, or you didn’t sign in with a work account there."

                Cloud.SignInAgain ->
                    "Sign in with your work account again, then try once more."

                Cloud.Failed why ->
                    "TeaIDE could not finish it (" ++ why ++ "). Try again; if it keeps failing, restart TeaIDE."

        phoneSaid problem =
            case problem of
                Phone.OwnerOnly ->
                    "Only the owner at this computer can do that."

                Phone.UnknownDevice ->
                    "That device is not paired any more."

                Phone.NobodyPressed ->
                    "Press the button yourself to do that."

                Phone.Declined ->
                    "You said no."

                Phone.NotGranted ->
                    "Your devices has no right to do that here."

                Phone.Unreachable ->
                    "The TeaIDE cloud isn’t answering. Try again in a moment."

                Phone.Failed why ->
                    "TeaIDE could not finish it (" ++ why ++ "). Try again; if it keeps failing, restart TeaIDE."

        running after task =
            sending Running (\sent -> ( sent, Live.attempt after task ))

        ranBy result next =
            case result of
                Ok () ->
                    ( next { model | pending = settled Running }, Cmd.none )

                Err problem ->
                    ( { model | pending = settled Running, note = Told (said problem) }, Cmd.none )

        settled call =
            List.filter (\other -> other /= call) model.pending

        sending call next =
            if List.member call model.pending then
                ( model, Cmd.none )

            else
                next { model | pending = call :: model.pending, note = Quiet }
    in
    case msg of
        GotAccount account ->
            ( { model | standing = Known account }, Cmd.none )

        GotDevices devices ->
            ( { model | devices = devices }, Cmd.none )

        GotReach reach ->
            ( { model | reach = reach }, Cmd.none )

        GotWaiting waiting ->
            ( { model | waiting = waiting }, Cmd.none )

        Typed text ->
            ( { model | entry = Written text }, Cmd.none )

        SignInWith provider ->
            sending SigningIn (\sent -> ( sent, Live.attempt Started (Cloud.signInWith provider) ))

        Choose step ->
            ( { model | step = step, note = Quiet }, Cmd.none )

        SignInAtWork email ->
            sending SigningIn (\sent -> ( { sent | entry = Written email }, Live.attempt Started (Cloud.signInAtWork email) ))

        ContinueAtWork ->
            update (SignInAtWork (typed model.entry)) model

        Started (Ok _) ->
            ( { model | pending = settled SigningIn, step = Choosing }, Cmd.none )

        Started (Err problem) ->
            ( { model | pending = settled SigningIn, note = Told (said problem) }, Cmd.none )

        Cancel ->
            ( { model | note = Quiet }, Live.attempt Cancelled Cloud.stopSigningIn )

        Cancelled (Ok ()) ->
            ( model, Cmd.none )

        Cancelled (Err problem) ->
            ( { model | note = Told (said problem) }, Cmd.none )

        Reopen ->
            ( { model | note = Quiet }, Live.attempt Reopened Cloud.openSignInAgain )

        Reopened (Ok ()) ->
            ( model, Cmd.none )

        Reopened (Err problem) ->
            ( { model | note = Told (said problem) }, Cmd.none )

        SignOut ->
            sending SigningOut (\sent -> ( { sent | code = NoCode }, Live.attempt SignedOut Cloud.signOut ))

        SignedOut (Ok ()) ->
            ( { model | pending = settled SigningOut }, Cmd.none )

        SignedOut (Err problem) ->
            ( { model | pending = settled SigningOut, note = Told (said problem) }, Cmd.none )

        Ask device ->
            ( { model | asking = Asking device }, Cmd.none )

        Unask ->
            ( { model | asking = NotAsking }, Cmd.none )

        Revoke device ->
            sending (Revoking device.id) (\sent -> ( { sent | asking = NotAsking }, Live.attempt (Revoked device) (Cloud.revoke device) ))

        Revoked device (Ok ()) ->
            ( { model | pending = settled (Revoking device.id), devices = List.filter (\listed -> listed.id /= device.id) model.devices }, Cmd.none )

        Revoked device (Err problem) ->
            ( { model | pending = settled (Revoking device.id), note = Told (said problem) }, Cmd.none )

        Test device ->
            ( { model | note = Quiet }, Live.attempt Tested (Phone.test device) )

        Tested (Ok ()) ->
            ( model, Cmd.none )

        Tested (Err problem) ->
            ( { model | note = Told (phoneSaid problem) }, Cmd.none )

        Pair ->
            ( { model | code = Making, note = Quiet }, Live.attempt Paired Phone.pair )

        Paired (Ok pairing) ->
            ( { model | code = Offered { pairing = pairing, left = pairing.lifetime } }, Cmd.none )

        Paired (Err problem) ->
            ( { model | code = Unoffered problem }, Cmd.none )

        Show pane ->
            ( { model | pane = pane, note = Quiet, ruling = AsItStands }, Cmd.none )

        Allow ->
            ( { model | note = Quiet }, Live.attempt Allowed (Phone.wifi Phone.TurnOn) )

        Allowed (Ok ()) ->
            ( { model | pane = Plain, code = Making }, Live.attempt Paired Phone.pair )

        Allowed (Err problem) ->
            ( { model | pane = Plain, note = Told (phoneSaid problem) }, Cmd.none )

        TurnOff ->
            ( { model | note = Quiet }, Live.attempt TurnedOff (Phone.wifi Phone.TurnOff) )

        TurnedOff (Ok ()) ->
            ( { model | pane = Plain, code = NoCode }, Cmd.none )

        TurnedOff (Err problem) ->
            ( { model | note = Told (phoneSaid problem) }, Cmd.none )

        GotCompany company ->
            ( { model | company = company }, Cmd.none )

        NamedCompany text ->
            ( { model | companyName = text }, Cmd.none )

        WroteWorkEmail text ->
            ( { model | workEmail = text }, Cmd.none )

        WroteAdminEmail text ->
            ( { model | adminEmail = text }, Cmd.none )

        SetUp ->
            running IsSetUp (Cloud.setUpCompany { name = model.companyName, email = model.workEmail })

        IsSetUp result ->
            ranBy result (\ran -> { ran | pane = AtCompany })

        LookAgain ->
            running Looked Cloud.lookAgain

        Looked result ->
            ranBy result identity

        Rules rule ->
            ( { model | ruling = Picked rule }, Cmd.none )

        SaveRule ->
            case model.ruling of
                AsItStands ->
                    ( { model | pane = Plain, note = Quiet }, Cmd.none )

                Picked rule ->
                    running SavedRule (Cloud.shareRule rule)

        SavedRule result ->
            ranBy result (\ran -> { ran | pane = Plain, ruling = AsItStands })

        AddAdmin ->
            running AddedAdmin (Cloud.addAdmin model.adminEmail)

        AddedAdmin result ->
            ranBy result (\ran -> { ran | pane = AtCompany, adminEmail = "" })

        Tick ->
            case model.code of
                Offered offer ->
                    ( { model | code = Offered { offer | left = max 0 (offer.left - 1) } }, Cmd.none )

                _ ->
                    ( model, Cmd.none )


view : Model -> Widget Msg
view model =
    let
        noted =
            case model.note of
                Quiet ->
                    []

                Told words ->
                    [ Widget.obstacle { title = "That did not happen.", text = words, presses = [] } ]

                Noted words ->
                    [ Widget.lede words ]

        sent call =
            List.member call model.pending

        progress call doing =
            let
                asked =
                    case call of
                        SigningIn ->
                            Just Cloud.WaitingToSignIn

                        SigningOut ->
                            Just Cloud.WaitingToSignOut

                        Revoking id ->
                            Just (Cloud.WaitingToRevoke id)

                        Running ->
                            Nothing
            in
            case Maybe.map (\each -> List.member each model.waiting) asked of
                Just True ->
                    "Waiting for your answer…"

                _ ->
                    doing

        named provider =
            case provider of
                Cloud.GitHub ->
                    { brand = Widget.GitHubBrand, label = "Continue with GitHub", onPress = SignInWith provider }

                Cloud.Google ->
                    { brand = Widget.GoogleBrand, label = "Continue with Google", onPress = SignInWith provider }

                Cloud.Apple ->
                    { brand = Widget.AppleBrand, label = "Continue with Apple", onPress = SignInWith provider }

                Cloud.Microsoft ->
                    { brand = Widget.MicrosoftBrand, label = "Continue with Microsoft", onPress = SignInWith provider }

        waits =
            if sent SigningIn then
                [ Widget.lede (progress SigningIn "Opening the sign-in page…") ]

            else
                []

        ended offer =
            case offer.ended of
                Cloud.NotEnded ->
                    []

                Cloud.CodeExpired ->
                    [ Widget.obstacle { title = "The sign-in ran out of time.", text = "Its code works for 15 minutes. Start again.", presses = [] } ]

                Cloud.Refusal why ->
                    [ Widget.obstacle { title = "The sign-in did not finish.", text = why, presses = [] } ]

        signIn offer =
            case ( model.step, offer.atWork ) of
                ( AtWork, Cloud.WorkSignIn ) ->
                    { heading = "Sign in with SSO"
                    , body =
                        [ Widget.lede "Your company’s sign-in opens in the browser: Okta, Microsoft Entra, Google Workspace or another SAML or OIDC provider."
                        , Widget.entryField
                            { label = "Work email"
                            , helper = "Your company’s admin sets SSO up once for its domain."
                            , start = typed model.entry
                            , onInput = Typed
                            , onSubmit = SignInAtWork
                            }
                        , Widget.actions
                            [ { label = "Back", weight = Widget.Plain, onPress = Choose Choosing }
                            , { label = "Continue", weight = Widget.Leading, onPress = ContinueAtWork }
                            ]
                        ]
                            ++ waits
                            ++ noted
                    }

                _ ->
                    { heading = "Sign in to TeaIDE"
                    , body =
                        Widget.lede "Your Mac and your iPhone sign in as you and find each other from any network. People you invite know it’s you."
                            :: (case offer.providers of
                                    [] ->
                                        []

                                    providers ->
                                        [ Widget.ways { title = Widget.Untitled, ways = List.map named providers } ]
                               )
                            ++ (case offer.atWork of
                                    Cloud.WorkSignIn ->
                                        [ Widget.ways { title = Widget.Titled "At work", ways = [ { brand = Widget.WorkBrand, label = "Continue with SSO", onPress = Choose AtWork } ] } ]

                                    Cloud.NoWorkSignIn ->
                                        []
                               )
                            ++ (case ( offer.providers, offer.atWork ) of
                                    ( [], Cloud.NoWorkSignIn ) ->
                                        [ Widget.obstacle { title = "This TeaIDE cloud offers no way to sign in yet.", text = "Its operator sets the providers up in its config file (docs/cloud.md).", presses = [] } ]

                                    _ ->
                                        [ Widget.helper "TeaIDE gets your name, email and picture only, never your repositories or files." ]
                               )
                            ++ ended offer
                            ++ waits
                            ++ noted
                    }
    in
    case model.standing of
        Unknown ->
            Widget.panel "Your devices" []

        Known Cloud.Unconfigured ->
            Widget.sheet
                { opener = Widget.OpenedByWords "Sign in"
                , heading = "Sign in to TeaIDE"
                , body =
                    [ Widget.obstacle
                        { title = "No TeaIDE cloud is set for this computer."
                        , text = "Start TeaIDE with TEAIDE_CLOUD set to the address of your TeaIDE cloud, then sign in here."
                        , presses = []
                        }
                    ]
                }

        Known Cloud.Reaching ->
            Widget.sheet
                { opener = Widget.OpenedByWords "Sign in"
                , heading = "Sign in to TeaIDE"
                , body =
                    [ Widget.lede "Your Mac and your iPhone sign in as you and find each other from any network. People you invite know it’s you."
                    , Widget.obstacle { title = "The TeaIDE cloud isn’t answering yet.", text = "The ways to sign in show here as soon as it answers.", presses = [] }
                    ]
                }

        Known (Cloud.SignedOut offer) ->
            let
                shown =
                    signIn offer
            in
            Widget.sheet { opener = Widget.OpenedByWords "Sign in", heading = shown.heading, body = shown.body }

        Known (Cloud.SigningIn signing) ->
            Widget.sheet
                { opener = Widget.OpenedByWords "Sign in"
                , heading = "Finish in your browser"
                , body =
                    [ Widget.lede "The sign-in page opened in your browser. Check that it shows this code, then sign in there. This sheet closes by itself."
                    , Widget.oneTimeCode { code = signing.code, helper = "It works for 15 minutes." }
                    , Widget.actions
                        [ { label = "Cancel", weight = Widget.Plain, onPress = Cancel }
                        , { label = "Open the page again", weight = Widget.Bordered, onPress = Reopen }
                        ]
                    ]
                        ++ noted
                }

        Known (Cloud.SignedIn account) ->
            let
                over =
                    case model.reach.reach of
                        Phone.SameWifi ->
                            "over this Wi-Fi"

                        Phone.Tailscale ->
                            "over Tailscale"

                        Phone.NotReachable ->
                            "here"

                row device =
                    case model.asking of
                        Asking id ->
                            if id == device.id then
                                confirm device

                            else
                                listed device

                        NotAsking ->
                            listed device

                confirm device =
                    Widget.Confirming
                        { question = "Revoke " ++ device.name ++ "?"
                        , detail = "It stops working at once; its open screens close and its notifications stop."
                        , presses = [ { label = "Cancel", weight = Widget.Quiet, onPress = Unask }, { label = "Revoke", weight = Widget.Destroying, onPress = Revoke device } ]
                        }

                listed device =
                    let
                        icon =
                            case device.form of
                                Cloud.Phone ->
                                    Widget.MobileIcon

                                Cloud.Mac ->
                                    Widget.CodeIcon

                                Cloud.Computer ->
                                    Widget.CodeIcon

                                Cloud.Unrecorded ->
                                    Widget.ConnectIcon
                    in
                    case ( device.kind, sent (Revoking device.id) ) of
                        ( Cloud.ThisDevice, _ ) ->
                            Widget.Listed { lead = Widget.LeadIcon icon, title = device.name, detail = "This device", presses = [] }

                        ( Cloud.OnTheAccount, False ) ->
                            Widget.Listed { lead = Widget.LeadIcon icon, title = device.name, detail = "Signed in as " ++ account.name, presses = [ { label = "Revoke", weight = Widget.Risky, onPress = Ask device.id } ] }

                        ( Cloud.PairedHere, False ) ->
                            Widget.Listed
                                { lead = Widget.LeadIcon icon
                                , title = device.name
                                , detail = "Paired " ++ over
                                , presses = [ { label = "Test notification", weight = Widget.Quiet, onPress = Test device.id }, { label = "Revoke", weight = Widget.Risky, onPress = Ask device.id } ]
                                }

                        ( _, True ) ->
                            Widget.Listed { lead = Widget.LeadIcon icon, title = device.name, detail = progress (Revoking device.id) "Revoking…", presses = [ { label = "Revoking…", weight = Widget.Risky, onPress = Revoke device } ] }

                via how =
                    case how of
                        Cloud.With Cloud.GitHub ->
                            "GitHub"

                        Cloud.With Cloud.Google ->
                            "Google"

                        Cloud.With Cloud.Apple ->
                            "Apple"

                        Cloud.With Cloud.Microsoft ->
                            "Microsoft"

                        Cloud.AtWork ->
                            "SSO"

                        Cloud.ByName ->
                            "a local sign-in"

                signedOn =
                    if List.any (\device -> device.kind == Cloud.ThisDevice && device.form == Cloud.Mac) model.devices then
                        "this Mac"

                    else
                        account.device

                others =
                    List.filter (\device -> device.kind /= Cloud.ThisDevice) model.devices

                bare origin =
                    List.foldl
                        (\scheme kept ->
                            if String.startsWith scheme kept then
                                String.dropLeft (String.length scheme) kept

                            else
                                kept
                        )
                        origin
                        [ "http://", "https://" ]

                change =
                    case model.pane of
                        Ways ->
                            [ { label = "Done", weight = Widget.Quiet, onPress = Show Plain } ]

                        _ ->
                            [ { label = "Change", weight = Widget.Quiet, onPress = Show Ways } ]

                ways =
                    case model.pane of
                        Ways ->
                            [ Widget.listing
                                [ Widget.Listed
                                    { lead = Widget.LeadNone
                                    , title = "Tailscale"
                                    , detail =
                                        case model.reach.reach of
                                            Phone.Tailscale ->
                                                "In use"

                                            _ ->
                                                "Not set up · start TeaIDE with TEAIDE_ORIGIN"
                                    , presses = []
                                    }
                                , case model.reach.wifi of
                                    Phone.WifiOn _ ->
                                        Widget.Listed { lead = Widget.LeadNone, title = "Same Wi-Fi", detail = "On · not encrypted", presses = [ { label = "Turn off", weight = Widget.Quiet, onPress = TurnOff } ] }

                                    Phone.WifiOff _ ->
                                        Widget.Listed { lead = Widget.LeadNone, title = "Same Wi-Fi", detail = "Off", presses = [ { label = "Turn on…", weight = Widget.Quiet, onPress = Show Consent } ] }

                                    Phone.WifiUnavailable why ->
                                        Widget.Listed { lead = Widget.LeadNone, title = "Same Wi-Fi", detail = "Not available · " ++ why, presses = [] }
                                ]
                            ]

                        _ ->
                            []

                reach =
                    case ( model.reach.reach, model.reach.wifi ) of
                        ( Phone.SameWifi, _ ) ->
                            Widget.fact
                                { icon = Widget.WifiIcon
                                , tone = Widget.Attention
                                , title = "On this Wi-Fi only"
                                , detail = bare model.reach.origin ++ " · not encrypted"
                                , cautions = [ "Anyone on this Wi-Fi can read this traffic. Turn it off on networks you don’t trust." ]
                                , presses = change
                                }
                                :: ways

                        ( Phone.Tailscale, _ ) ->
                            Widget.fact { icon = Widget.LockedIcon, tone = Widget.Normal, title = "Over Tailscale", detail = bare model.reach.origin ++ " · encrypted", cautions = [], presses = change }
                                :: ways

                        ( Phone.NotReachable, Phone.WifiUnavailable why ) ->
                            [ Widget.obstacle
                                { title = "Your phone can’t reach this computer yet."
                                , text = "TeaIDE listens on this computer only, and it found no Wi-Fi address to open (" ++ why ++ ").\n\nFor an encrypted way, start TeaIDE with `TEAIDE_ORIGIN` on Tailscale."
                                , presses = [ { label = "How", weight = Widget.Quiet, onPress = Show Ways } ]
                                }
                            ]
                                ++ ways

                        ( Phone.NotReachable, _ ) ->
                            [ Widget.obstacle
                                { title = "Your phone can’t reach this computer yet."
                                , text = "TeaIDE listens on this computer only.\n\nPhones on the same Wi-Fi can, once you allow it. For an encrypted way, start TeaIDE with `TEAIDE_ORIGIN` on Tailscale."
                                , presses = [ { label = "How", weight = Widget.Quiet, onPress = Show Ways }, { label = "Allow phones on this Wi-Fi…", weight = Widget.Leading, onPress = Show Consent } ]
                                }
                            ]
                                ++ ways

                opening =
                    case model.reach.wifi of
                        Phone.WifiOff origin ->
                            bare origin

                        Phone.WifiOn origin ->
                            bare origin

                        Phone.WifiUnavailable _ ->
                            "this computer’s Wi-Fi address"

                adding =
                    case ( model.reach.reach, model.code ) of
                        ( Phone.NotReachable, _ ) ->
                            []

                        ( _, Offered offer ) ->
                            [ Widget.section "Add a device"
                                [ Widget.every 1000
                                    Tick
                                    (Widget.scan
                                        { image = offer.pairing.qr
                                        , label = "Scan it with your phone’s camera, or open TeaIDE on the phone and type"
                                        , code = offer.pairing.code
                                        , helper =
                                            if offer.left > 0 then
                                                "Works once, for " ++ String.fromInt (offer.left // 60) ++ ":" ++ String.padLeft 2 '0' (String.fromInt (modBy 60 offer.left)) ++ "."

                                            else
                                                "This code has run out."
                                        , presses = [ { label = "Make a new code", weight = Widget.Quiet, onPress = Pair } ]
                                        }
                                    )
                                ]
                            ]

                        ( _, Unoffered problem ) ->
                            [ Widget.obstacle
                                { title = "No code was made."
                                , text =
                                    case problem of
                                        Phone.OwnerOnly ->
                                            "Only the owner at this computer can add a device."

                                        Phone.NotGranted ->
                                            "Your devices has no right to pair here."

                                        _ ->
                                            "Try again in a moment."
                                , presses = [ { label = "Try again", weight = Widget.Bordered, onPress = Pair } ]
                                }
                            ]

                        ( _, Making ) ->
                            [ Widget.lede "Making a code…" ]

                        ( _, NoCode ) ->
                            [ Widget.presses
                                [ if List.isEmpty others then
                                    { label = "Add a device", weight = Widget.Leading, onPress = Pair }

                                  else
                                    { label = "Add another device", weight = Widget.Bordered, onPress = Pair }
                                ]
                            ]

                working =
                    if sent Running then
                        [ Widget.lede "Asking the TeaIDE cloud…" ]

                    else
                        []

                titled heading body =
                    Widget.sheet { opener = Widget.OpenedByFace account.name, heading = heading, body = body ++ working ++ noted }

                founding back =
                    titled "Set up your company"
                        [ Widget.lede "Everyone with a work account at your company’s domain can then open what colleagues share, and no one else unless you allow it."
                        , Widget.entryField { label = "Company name", helper = "", start = model.companyName, onInput = NamedCompany, onSubmit = \_ -> SetUp }
                        , Widget.entryField { label = "Your work email", helper = "Its domain becomes the company’s. Personal addresses such as gmail.com don’t work here.", start = model.workEmail, onInput = WroteWorkEmail, onSubmit = \_ -> SetUp }
                        , Widget.actions [ { label = "Cancel", weight = Widget.Plain, onPress = Show back }, { label = "Continue", weight = Widget.Leading, onPress = SetUp } ]
                        ]

                proving found =
                    titled ("Show that " ++ found.domain ++ " is yours")
                        [ Widget.lede "Add this TXT record where the domain is managed. TeaIDE checks by itself; you can close this sheet."
                        , Widget.section ("TXT record for " ++ found.domain)
                            [ Widget.linkField { label = "TXT record for " ++ found.domain, link = found.record }
                            , Widget.helper
                                (case found.looked of
                                    Cloud.NotYet ->
                                        "Not checked yet. A new record can take up to an hour to appear."

                                    Cloud.Missing ->
                                        "Not found yet. A new record can take up to an hour to appear."
                                )
                            ]
                        , Widget.actions [ { label = "Back", weight = Widget.Plain, onPress = Show CompanyAnew }, { label = "Check now", weight = Widget.Bordered, onPress = LookAgain } ]
                        ]

                dayOf seconds =
                    let
                        z =
                            seconds // 86400 + 719468

                        doe =
                            z - z // 146097 * 146097

                        yoe =
                            (doe - doe // 1460 + doe // 36524 - doe // 146096) // 365

                        doy =
                            doe - (365 * yoe + yoe // 4 - yoe // 100)

                        mp =
                            (5 * doy + 2) // 153
                    in
                    String.fromInt (doy - (153 * mp + 2) // 5 + 1)
                        ++ " "
                        ++ Maybe.withDefault "" (List.head (List.drop (modBy 12 (mp + 2)) [ "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" ]))

                inside company =
                    let
                        domainRow =
                            Widget.Listed { lead = Widget.LeadIcon Widget.LockedIcon, title = company.domain, detail = "Yours since " ++ dayOf company.since, presses = [] }

                        adding_ =
                            [ { label = "Add an admin", weight = Widget.Quiet, onPress = Show CompanyAdmin } ]

                        adminRow admin =
                            case admin of
                                Cloud.You name ->
                                    Widget.Listed { lead = Widget.LeadFace name, title = name ++ " (you)", detail = "Admin", presses = adding_ }

                                Cloud.Another name ->
                                    Widget.Listed { lead = Widget.LeadPerson { name = name, color = Widget.Teal }, title = name, detail = "Admin", presses = [] }

                                Cloud.Awaited email ->
                                    Widget.Listed { lead = Widget.LeadIcon Widget.UserIcon, title = email, detail = "Becomes an admin on signing in with this address", presses = [] }

                        unlessChosen =
                            { label = "Only " ++ company.name ++ ", unless they choose otherwise", detail = "A new link is for " ++ company.name ++ ". A colleague can pick Anyone with the link.", onPick = Rules Cloud.UnlessChosen }

                        onlyCompany =
                            { label = "Only " ++ company.name, detail = "No link opens outside " ++ company.name ++ ". Links already open to anyone stop working.", onPick = Rules Cloud.OnlyCompany }

                        asked =
                            "Who may colleagues share with"

                        rule =
                            case model.ruling of
                                AsItStands ->
                                    company.rule

                                Picked picked ->
                                    picked
                    in
                    case company.seat of
                        Cloud.RunsIt admins ->
                            titled company.name
                                [ Widget.listing (domainRow :: List.map adminRow admins)
                                , case rule of
                                    Cloud.UnlessChosen ->
                                        Widget.explained { label = asked, before = [], picked = unlessChosen, after = [ onlyCompany ] }

                                    Cloud.OnlyCompany ->
                                        Widget.explained { label = asked, before = [ unlessChosen ], picked = onlyCompany, after = [] }
                                , Widget.actions [ { label = "Close", weight = Widget.Plain, onPress = Show Plain }, { label = "Save", weight = Widget.Leading, onPress = SaveRule } ]
                                ]

                        Cloud.Colleague ->
                            titled company.name
                                [ Widget.listing [ domainRow ]
                                , Widget.settled
                                    { label = asked
                                    , words =
                                        case company.rule of
                                            Cloud.UnlessChosen ->
                                                unlessChosen.label

                                            Cloud.OnlyCompany ->
                                                onlyCompany.label
                                    , helper = "An admin of " ++ company.name ++ " sets this."
                                    }
                                , Widget.actions [ { label = "Close", weight = Widget.Plain, onPress = Show Plain } ]
                                ]

                naming company =
                    titled "Add an admin"
                        [ Widget.lede ("An admin sets who colleagues of " ++ company.name ++ " may share with, and adds other admins.")
                        , Widget.entryField { label = "Their work email", helper = "An address at " ++ company.domain ++ ". They become an admin when they sign in with it.", start = model.adminEmail, onInput = WroteAdminEmail, onSubmit = \_ -> AddAdmin }
                        , Widget.actions [ { label = "Cancel", weight = Widget.Plain, onPress = Show AtCompany }, { label = "Add", weight = Widget.Leading, onPress = AddAdmin } ]
                        ]

                companyRow =
                    let
                        entry title detail label =
                            [ Widget.section "Company" [ Widget.listing [ Widget.Listed { lead = Widget.LeadIcon Widget.LockedIcon, title = title, detail = detail, presses = [ { label = label, weight = Widget.Quiet, onPress = Show AtCompany } ] } ] ] ]
                    in
                    case model.company of
                        Cloud.NoCompanies ->
                            []

                        Cloud.Outside ->
                            entry "No company yet" "Share with colleagues only, by their work accounts" "Set up"

                        Cloud.Proving found ->
                            entry found.name ("Waiting for the record of " ++ found.domain) "Open"

                        Cloud.Inside company ->
                            entry company.name company.domain "Open"

                devicesSheet =
                    Widget.sheet
                        { opener = Widget.OpenedByFace account.name
                        , heading = "Your devices"
                        , body =
                            Widget.listing
                                [ if sent SigningOut then
                                    Widget.Listed { lead = Widget.LeadFace account.name, title = account.name, detail = progress SigningOut "Signing out…", presses = [ { label = "Signing out…", weight = Widget.Quiet, onPress = SignOut } ] }

                                  else
                                    Widget.Listed { lead = Widget.LeadFace account.name, title = account.name, detail = "Signed in with " ++ via account.via ++ " · " ++ signedOn, presses = [ { label = "Sign out", weight = Widget.Quiet, onPress = SignOut } ] }
                                ]
                                :: Widget.lede
                                    (if List.any (\device -> device.form == Cloud.Phone) model.devices then
                                        "Your phone acts for you: it answers agents, allows and reviews while you’re away. Each device signs in as you; remove one here at any time."

                                     else
                                        "Your devices act for you: they answer agents, allow and review while you’re away. Each device signs in as you; remove one here at any time."
                                    )
                                :: companyRow
                                ++ Widget.section "Devices" [ Widget.listing (List.map row model.devices) ]
                                :: Widget.section "How your devices reach each other" reach
                                :: adding
                                ++ noted
                        }
            in
            case ( model.pane, model.company ) of
                ( AtCompany, Cloud.Outside ) ->
                    founding Plain

                ( AtCompany, Cloud.Proving found ) ->
                    proving found

                ( AtCompany, Cloud.Inside company ) ->
                    inside company

                ( CompanyAnew, Cloud.Inside company ) ->
                    inside company

                ( CompanyAnew, Cloud.Proving _ ) ->
                    founding AtCompany

                ( CompanyAnew, Cloud.Outside ) ->
                    founding Plain

                ( CompanyAdmin, Cloud.Inside company ) ->
                    naming company

                ( Consent, _ ) ->
                    Widget.asking
                        { opener = Widget.OpenedByFace account.name
                        , heading = "Let phones on this Wi-Fi reach TeaIDE?"
                        , body =
                            [ Widget.paragraph
                                [ Widget.Prose "Phones on this Wi-Fi will open TeaIDE at "
                                , Widget.Mono opening
                                , Widget.Prose " over plain HTTP. Anyone on this network can read that traffic, pairing codes, phones’ sign-ins and invite links included."
                                ]
                            , Widget.lede "Only phones you pair and people you invite get in. This computer’s own link never works this way. It stays on until you turn it off. Tailscale is the encrypted way."
                            ]
                                ++ noted
                        , answers = [ { label = "Not now", weight = Widget.Plain, onPress = Show Plain }, { label = "Allow on this Wi-Fi", weight = Widget.Leading, onPress = Allow } ]
                        , dismiss = Show Plain
                        }

                _ ->
                    devicesSheet


typed : Entry -> String
typed entry =
    case entry of
        Untouched ->
            ""

        Written text ->
            text
