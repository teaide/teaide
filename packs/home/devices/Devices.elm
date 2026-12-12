module Devices exposing (main)

{-| Your devices (board L, People.dc.html): the sheet the name in Home's top line opens. Signed out it signs this
computer in by name; signed in it lists this computer, the account's other devices and the phones paired here, says
how a phone reaches this computer, and offers a one-time code to add one. A factory widget: it uses only the public
`Cloud` and `Phone` modules and the rights in its app.json.
-}

import Cloud
import Live
import Phone
import Widget exposing (Widget)


type Standing
    = Unknown
    | Known Cloud.Account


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


type alias Model =
    { standing : Standing
    , devices : List Cloud.Device
    , reach : Phone.Reachable
    , name : String
    , code : Code
    , asking : Asking
    , note : Note
    }


type Msg
    = GotAccount Cloud.Account
    | GotDevices (List Cloud.Device)
    | GotReach Phone.Reachable
    | Typed String
    | SignIn String
    | SignedIn (Result Cloud.Problem { name : String, device : String })
    | SignOut
    | SignedOut (Result Cloud.Problem ())
    | Ask String
    | Unask
    | Revoke Cloud.Device
    | Revoked (Result Cloud.Problem ())
    | Test String
    | Tested (Result Phone.Problem ())
    | Pair
    | Paired (Result Phone.Problem Phone.Pairing)
    | Tick


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { standing = Unknown, devices = [], reach = { reach = Phone.NotReachable, origin = "" }, name = "", code = NoCode, asking = NotAsking, note = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.batch [ Cloud.account GotAccount, Cloud.devices GotDevices, Phone.reach GotReach ]
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        said problem =
            case problem of
                Cloud.NoServer ->
                    "No TeaIDE cloud is set for this computer. Start TeaIDE with TEAIDE_CLOUD set to its address."

                Cloud.OneAccountOnly ->
                    "This cloud already has its one account, under another name. Sign in with that name."

                Cloud.NotSignedIn ->
                    "This computer is not signed in to TeaIDE."

                Cloud.Unreachable ->
                    "The TeaIDE cloud did not answer. Check that it runs, then try again."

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

                Cloud.Failed why ->
                    "It did not work: " ++ why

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

                Phone.Failed why ->
                    "It did not work: " ++ why
    in
    case msg of
        GotAccount account ->
            ( { model | standing = Known account }, Cmd.none )

        GotDevices devices ->
            ( { model | devices = devices }, Cmd.none )

        GotReach reach ->
            ( { model | reach = reach }, Cmd.none )

        Typed name ->
            ( { model | name = name }, Cmd.none )

        SignIn typed ->
            ( { model | name = typed, note = Quiet }, Live.attempt SignedIn (Cloud.signIn (String.trim typed)) )

        SignedIn (Ok _) ->
            ( { model | note = Quiet }, Cmd.none )

        SignedIn (Err problem) ->
            ( { model | note = Told (said problem) }, Cmd.none )

        SignOut ->
            ( { model | note = Quiet, code = NoCode }, Live.attempt SignedOut Cloud.signOut )

        SignedOut (Ok ()) ->
            ( model, Cmd.none )

        SignedOut (Err problem) ->
            ( { model | note = Told (said problem) }, Cmd.none )

        Ask device ->
            ( { model | asking = Asking device }, Cmd.none )

        Unask ->
            ( { model | asking = NotAsking }, Cmd.none )

        Revoke device ->
            ( { model | asking = NotAsking, note = Quiet }, Live.attempt Revoked (Cloud.revoke device) )

        Revoked (Ok ()) ->
            ( model, Cmd.none )

        Revoked (Err problem) ->
            ( { model | note = Told (said problem) }, Cmd.none )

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

        signIn =
            [ Widget.lede "One person for now: you. Your computer and your phone sign in as you and find each other."
            , Widget.entryField
                { label = "Your name"
                , helper = "A local sign-in for testing: no password and no other people. GitHub, Apple and Google come next."
                , onInput = Typed
                , onSubmit = SignIn
                }
            , Widget.presses [ { label = "Sign in", weight = Widget.Leading, onPress = SignIn model.name } ]
            ]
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

        Known Cloud.SignedOut ->
            Widget.sheet { opener = Widget.OpenedByWords "Sign in", heading = "Sign in to TeaIDE", body = signIn ++ noted }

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
                    case device.kind of
                        Cloud.ThisDevice ->
                            Widget.Listed { lead = Widget.LeadIcon Widget.CodeIcon, title = device.name, detail = "This device", presses = [] }

                        Cloud.OnTheAccount ->
                            Widget.Listed { lead = Widget.LeadIcon Widget.CodeIcon, title = device.name, detail = "Signed in as " ++ account.name, presses = [ { label = "Revoke", weight = Widget.Risky, onPress = Ask device.id } ] }

                        Cloud.PairedHere ->
                            Widget.Listed
                                { lead = Widget.LeadIcon Widget.MobileIcon
                                , title = device.name
                                , detail = "Paired " ++ over
                                , presses = [ { label = "Test notification", weight = Widget.Quiet, onPress = Test device.id }, { label = "Revoke", weight = Widget.Risky, onPress = Ask device.id } ]
                                }

                others =
                    List.filter (\device -> device.kind /= Cloud.ThisDevice) model.devices

                reach =
                    case model.reach.reach of
                        Phone.SameWifi ->
                            Widget.fact
                                { icon = Widget.WifiIcon
                                , tone = Widget.Attention
                                , title = "On this Wi-Fi only"
                                , detail = model.reach.origin ++ " · not encrypted"
                                , cautions = [ "Anyone on this Wi-Fi can read this traffic. Use it only on networks you trust." ]
                                }

                        Phone.Tailscale ->
                            Widget.fact { icon = Widget.LockedIcon, tone = Widget.Normal, title = "Over Tailscale", detail = model.reach.origin ++ " · encrypted", cautions = [] }

                        Phone.NotReachable ->
                            Widget.obstacle
                                { title = "Your phone can’t reach this computer yet."
                                , text = "TeaIDE listens on this computer only. For phones on the same Wi-Fi, start it with TEAIDE_LAN; for an encrypted way, with TEAIDE_ORIGIN on Tailscale."
                                , presses = []
                                }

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
                                , presses = [ { label = "Try again", weight = Widget.Quiet, onPress = Pair } ]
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
            in
            Widget.sheet
                { opener = Widget.OpenedByFace account.name
                , heading = "Your devices"
                , body =
                    Widget.listing [ Widget.Listed { lead = Widget.LeadFace account.name, title = account.name, detail = "Signed in on " ++ account.device ++ " · local sign-in", presses = [ { label = "Sign out", weight = Widget.Quiet, onPress = SignOut } ] } ]
                        :: Widget.lede "Your phone acts for you: it answers agents, allows and reviews while you’re away. Each device signs in as you; remove one here at any time."
                        :: Widget.section "Devices" [ Widget.listing (List.map row model.devices) ]
                        :: Widget.section "How your devices reach each other" [ reach ]
                        :: adding
                        ++ noted
                }
