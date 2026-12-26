module Share exposing (main)

{-| People (board L, People.dc.html): the sheet the Share button in the Chats app's bar opens. It says who is here now,
the people and then the agents in the chat,
makes an invite link for a named person, to this chat (the one the owner is in, as `People.here` says; the default) or
to the whole project (named by `People.project`), with a role and a lifetime, shows the link once with Copy, and
lists the links that still let people in, each revoked after it asks in its row. Before the link exists it says which
secrets the invite would reach (the secrets check): the guest reads them as [redacted]. A link opens only where other
computers reach this one: anywhere through the cloud when signed in, else on the tailnet or on this Wi-Fi, and the
sheet says which; with none it makes no link. Signed out of the cloud, it offers Sign in to invite from anywhere, which
opens Home's account sheet, and with no other way its notice leads with that. A factory widget:
it uses only the public `People`, `Phone` and `Cloud` modules and the rights in its app.json.
-}

import Action
import Cloud
import Live
import People
import Phone
import Widget exposing (Widget)


type Lasting
    = AnHour
    | ADay
    | ThreeDays
    | AWeek


type Stage
    = Inviting
    | Making
    | Made People.Invite


type Asking
    = NotAsking
    | Asking String


type Where
    = InThisChat
    | InProject


type Note
    = Quiet
    | Told { title : String, words : String }


type Showing
    = Folded
    | Unfolded


{-| Where an invite link opens: anywhere through the cloud, on the tailnet, on this Wi-Fi, or nowhere yet. -}
type Route
    = Anywhere
    | OnTailnet
    | OnThisWifi
    | Nowhere


{-| Whether the sheet offers signing in to the cloud. -}
type Offer
    = SignInOffered
    | NoSignIn


type alias Model =
    { here : List People.Person
    , agents : List People.Agent
    , project : String
    , offset : Int
    , invites : List People.Invited
    , reach : Phone.Reach
    , account : Maybe Cloud.Account
    , company : Cloud.Company
    , audience : People.Audience
    , name : String
    , role : People.Role
    , lasting : Lasting
    , where_ : Where
    , stage : Stage
    , asking : Asking
    , note : Note
    , secrets : People.Secrets
    , showing : Showing
    }


type Msg
    = GotHere (List People.Person)
    | GotAgents (List People.Agent)
    | GotProject String
    | GotZone Int
    | GotInvites (List People.Invited)
    | GotReach Phone.Reachable
    | GotAccount Cloud.Account
    | GotCompany Cloud.Company
    | LetsIn People.Audience
    | Typed String
    | Submitted String
    | Lasts Lasting
    | Gives People.Role
    | Opens Where
    | Stays
    | Create
    | Created (Result People.Problem People.Invite)
    | Again
    | Ask String
    | Unask
    | Revoke String
    | Revoked String (Result People.Problem ())
    | GotSecrets People.Secrets
    | Shows Showing


route : Model -> Route
route model =
    case ( model.account, model.reach ) of
        ( Just (Cloud.SignedIn _), _ ) ->
            Anywhere

        ( _, Phone.Tailscale ) ->
            OnTailnet

        ( _, Phone.SameWifi ) ->
            OnThisWifi

        ( _, Phone.NotReachable ) ->
            Nowhere


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { here = [], agents = [], project = "this project", offset = 0, invites = [], reach = Phone.NotReachable, account = Nothing, company = Cloud.NoCompanies, audience = People.OnlyMyCompany, name = "", role = People.Drive, lasting = ADay, where_ = InThisChat, stage = Inviting, asking = NotAsking, note = Quiet, secrets = { thisChat = [], project = [] }, showing = Folded }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.batch [ People.here GotHere, People.agents GotAgents, People.project GotProject, People.zone GotZone, People.invites GotInvites, People.secrets GotSecrets, Phone.reach GotReach, Cloud.account GotAccount, Cloud.company GotCompany ]
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        said problem =
            case problem of
                People.NotAllowed ->
                    "Only the owner, or someone who runs and approves, can do that."

                People.AboveYourRole ->
                    "You can’t give someone more than your own role."

                People.UnknownChat ->
                    "That chat is gone. Open a chat and press Share again."

                People.NameEmpty ->
                    "Type the person’s name first."

                People.NameTooLong ->
                    "That name is too long."

                People.NameNotText ->
                    "A name is letters, digits and spaces."

                People.UnknownInvite ->
                    "That link is gone already."

                People.Unreachable ->
                    "No other computer reaches this one yet."

                People.NobodyPressed ->
                    "Press the button yourself to do that."

                People.Declined ->
                    "You said no."

                People.NotGranted ->
                    "People has no right to do that here."

                People.Failed why ->
                    "It did not work: " ++ why

        create typed =
            case route model of
                Nowhere ->
                    ( { model | name = typed }, Cmd.none )

                Anywhere ->
                    making typed

                OnTailnet ->
                    making typed

                OnThisWifi ->
                    making typed

        making typed =
            ( { model | name = typed, stage = Making, note = Quiet }
            , Live.attempt Created
                (People.inviteTo (letsIn model)
                    { name = String.trim typed
                    , role = model.role
                    , hours =
                        case model.lasting of
                            AnHour ->
                                1

                            ADay ->
                                24

                            ThreeDays ->
                                72

                            AWeek ->
                                168
                    , scope =
                        case ( scopeWhere model, chatOf model ) of
                            ( InThisChat, Just chat ) ->
                                People.ThisChat chat

                            ( InThisChat, Nothing ) ->
                                People.ThisProject

                            ( InProject, _ ) ->
                                People.ThisProject
                    }
                )
            )
    in
    case msg of
        GotHere people ->
            ( { model | here = people }, Cmd.none )

        GotAgents agents ->
            ( { model | agents = agents }, Cmd.none )

        GotProject project ->
            ( { model | project = project }, Cmd.none )

        GotZone offset ->
            ( { model | offset = offset }, Cmd.none )

        GotInvites invites ->
            let
                holds id =
                    List.any (\invited -> invited.id == id)
            in
            case model.stage of
                Made made ->
                    if holds made.id model.invites && not (holds made.id invites) then
                        ( { model | invites = invites, stage = Inviting, name = "" }, Cmd.none )

                    else
                        ( { model | invites = invites }, Cmd.none )

                _ ->
                    ( { model | invites = invites }, Cmd.none )

        GotReach reachable ->
            ( { model | reach = reachable.reach }, Cmd.none )

        GotAccount account ->
            ( { model | account = Just account }, Cmd.none )

        GotCompany company ->
            ( { model | company = company }, Cmd.none )

        LetsIn audience ->
            ( { model | audience = audience }, Cmd.none )

        Typed typed ->
            ( { model | name = typed }, Cmd.none )

        Submitted typed ->
            create typed

        Lasts lasting ->
            ( { model | lasting = lasting }, Cmd.none )

        Gives role ->
            ( { model | role = role }, Cmd.none )

        Opens where_ ->
            ( { model | where_ = where_ }, Cmd.none )

        Stays ->
            ( model, Cmd.none )

        Create ->
            create model.name

        Created (Ok made) ->
            ( { model | stage = Made made }, Cmd.none )

        Created (Err problem) ->
            ( { model | stage = Inviting, note = Told { title = "No link was made.", words = said problem } }, Cmd.none )

        Again ->
            ( { model | stage = Inviting, name = "", note = Quiet }, Cmd.none )

        Ask id ->
            ( { model | asking = Asking id }, Cmd.none )

        Unask ->
            ( { model | asking = NotAsking }, Cmd.none )

        Revoke id ->
            ( { model | asking = NotAsking, note = Quiet, invites = List.filter (\invited -> invited.id /= id) model.invites }, Live.attempt (Revoked id) (People.revoke id) )

        Revoked id (Ok ()) ->
            case model.stage of
                Made made ->
                    if made.id == id then
                        ( { model | stage = Inviting, name = "" }, Cmd.none )

                    else
                        ( model, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        GotSecrets secrets ->
            ( { model | secrets = secrets }, Cmd.none )

        Shows showing ->
            ( { model | showing = showing }, Cmd.none )

        Revoked _ (Err problem) ->
            ( { model | note = Told { title = "The link still lets them in.", words = said problem } }, Cmd.none )


view : Model -> Widget Msg
view model =
    let
        roleWords role =
            case role of
                People.Watch ->
                    "Watch"

                People.Comment ->
                    "Comment"

                People.Drive ->
                    "Drive the agents"

                People.RunAndApprove ->
                    "Run and approve"

        colourOf word =
            case word of
                "purple" ->
                    Widget.Purple

                "teal" ->
                    Widget.Teal

                "cyan" ->
                    Widget.Cyan

                "magenta" ->
                    Widget.Magenta

                "green" ->
                    Widget.Green

                "blue" ->
                    Widget.Blue

                "red" ->
                    Widget.Red

                _ ->
                    Widget.Gray

        until seconds =
            let
                local =
                    seconds + model.offset * 60

                days =
                    local // 86400

                minutes =
                    modBy 1440 (local // 60)

                z =
                    days + 719468

                era =
                    z // 146097

                doe =
                    z - era * 146097

                yoe =
                    (doe - doe // 1460 + doe // 36524 - doe // 146096) // 365

                doy =
                    doe - (365 * yoe + yoe // 4 - yoe // 100)

                mp =
                    (5 * doy + 2) // 153

                pad number =
                    String.padLeft 2 '0' (String.fromInt number)
            in
            Maybe.withDefault "" (List.head (List.drop (modBy 7 (days + 4)) [ "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" ]))
                ++ " "
                ++ String.fromInt (doy - (153 * mp + 2) // 5 + 1)
                ++ " "
                ++ Maybe.withDefault "" (List.head (List.drop (modBy 12 (mp + 2)) [ "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" ]))
                ++ ", "
                ++ pad (minutes // 60)
                ++ ":"
                ++ pad (modBy 60 minutes)

        here =
            case model.here of
                [] ->
                    []

                people ->
                    [ Widget.section "Here now"
                        [ Widget.hereNow
                            (List.map
                                (\person ->
                                    Widget.PersonHere
                                        { name = person.name
                                        , color = colourOf person.colour
                                        , words =
                                            case person.standing of
                                                People.Owner ->
                                                    person.name ++ " (you) · owner"

                                                People.Joined ->
                                                    person.name ++ " · " ++ roleWords person.role
                                        }
                                )
                                people
                                ++ List.map (\agent -> Widget.AgentHere { name = agent.name, color = colourOf agent.colour, mark = agent.mark, words = agent.name ++ " · agent" }) model.agents
                            )
                        ]
                    ]

        secrets guest =
            let
                found =
                    case scopeWhere model of
                        InThisChat ->
                            model.secrets.thisChat

                        InProject ->
                            model.secrets.project

                said secret =
                    case secret.found of
                        People.InChat step ->
                            secret.what ++ " in “" ++ step ++ "”"

                        People.InFile path ->
                            secret.what ++ " in " ++ path

                        People.FileOfSecrets path ->
                            "the file " ++ path

                count =
                    List.length found

                listed =
                    case List.map said found of
                        [ only ] ->
                            only

                        [ one, two ] ->
                            one ++ " and " ++ two

                        one :: two :: _ ->
                            one ++ ", " ++ two ++ " and " ++ String.fromInt (count - 2) ++ " more"

                        [] ->
                            ""
            in
            case found of
                [] ->
                    []

                _ ->
                    Widget.flagged
                        { words =
                            String.fromInt count
                                ++ (if count == 1 then
                                        " secret in "

                                    else
                                        " secrets in "
                                   )
                                ++ (case scopeWhere model of
                                        InThisChat ->
                                            "this chat"

                                        InProject ->
                                            model.project
                                   )
                                ++ ": "
                                ++ listed
                                ++ ". "
                                ++ (if String.isEmpty guest then
                                        "Whoever you invite"

                                    else
                                        guest
                                   )
                                ++ " sees [redacted]."
                        , presses =
                            [ case model.showing of
                                Folded ->
                                    { label = "Show", weight = Widget.Quiet, onPress = Shows Unfolded }

                                Unfolded ->
                                    { label = "Hide", weight = Widget.Quiet, onPress = Shows Folded }
                            ]
                        }
                        :: (case model.showing of
                                Folded ->
                                    []

                                Unfolded ->
                                    List.map (\secret -> Widget.helper (said secret)) found
                           )

        noted =
            case model.note of
                Quiet ->
                    []

                Told told ->
                    [ Widget.obstacle { title = told.title, text = told.words, presses = [] } ]

        row invited =
            case model.asking of
                Asking id ->
                    if id == invited.id then
                        Widget.Confirming
                            { question = "Revoke " ++ invited.name ++ "’s link?"
                            , detail = "It stops working at once, and whoever came in with it leaves."
                            , presses = [ { label = "Cancel", weight = Widget.Quiet, onPress = Unask }, { label = "Revoke", weight = Widget.Destroying, onPress = Revoke invited.id } ]
                            }

                    else
                        listed invited

                NotAsking ->
                    listed invited

        listed invited =
            Widget.Listed
                { lead =
                    Widget.LeadPerson
                        { name = invited.name
                        , color = Maybe.withDefault Widget.Teal (List.head (List.filterMap (\person -> if person.name == invited.name then Just (colourOf person.colour) else Nothing) model.here))
                        }
                , title = invited.name ++ " · " ++ roleWords invited.role
                , detail =
                    (case invited.scope of
                        People.ThisProject ->
                            model.project

                        People.ThisChat _ ->
                            "This chat"
                    )
                        ++ Maybe.withDefault "" (Maybe.map (\company -> " · only " ++ company) invited.company)
                        ++ " · until "
                        ++ until invited.expires
                , presses = [ { label = "Revoke", weight = Widget.Risky, onPress = Ask invited.id } ]
                }

        links =
            case model.invites of
                [] ->
                    []

                invites ->
                    [ Widget.section "Links that still let people in" [ Widget.listing (List.map row invites) ] ]

        around picked all =
            List.foldl
                (\each ( before, found, after ) ->
                    case found of
                        Nothing ->
                            if Tuple.first each == picked then
                                ( before, Just each, after )

                            else
                                ( before ++ [ each ], Nothing, after )

                        Just _ ->
                            ( before, found, after ++ [ each ] )
                )
                ( [], Nothing, [] )
                all

        oneOf chooser label ( before, found, after ) helper =
            Widget.oneOf
                { chooser = chooser
                , label = label
                , before = List.map Widget.Choosable (List.map Tuple.second before)
                , picked = Maybe.withDefault { label = "", onPick = Stays } (Maybe.map Tuple.second found)
                , after = List.map Widget.Choosable (List.map Tuple.second after)
                , helper = helper
                }

        form making =
            Widget.section
                (case scopeWhere model of
                    InThisChat ->
                        "Invite to this chat"

                    InProject ->
                        "Invite to " ++ model.project
                )
                ([ Widget.pair
                    (Widget.entryField { label = "Name", helper = "", start = "", onInput = Typed, onSubmit = Submitted })
                    (oneOf Widget.AsDropdown
                        "The link works for"
                        (around model.lasting
                            (List.map (\( lasting, words ) -> ( lasting, { label = words, onPick = Lasts lasting } ))
                                [ ( AnHour, "1 hour" ), ( ADay, "1 day" ), ( ThreeDays, "3 days" ), ( AWeek, "1 week" ) ]
                            )
                        )
                        ""
                    )
                 , oneOf Widget.AsSwitcher
                    "What they can do"
                    (around model.role (List.map (\role -> ( role, { label = roleWords role, onPick = Gives role } )) [ People.Watch, People.Comment, People.Drive, People.RunAndApprove ]))
                    (case model.role of
                        People.Watch ->
                            "Sees the chat, the changes and who is here. Writes nothing."

                        People.Comment ->
                            "Writes in the chat and on lines. It waits in the queue for the agent it is for."

                        People.Drive ->
                            "Writes, steers the agents and brings their own, which works in its own lane. Can’t allow what runs or leaves this computer."

                        People.RunAndApprove ->
                            "Everything a driver does, and allows what runs or leaves this computer, and invites. Only for people you’d let use it."
                    )
                 , case chatOf model of
                    Just _ ->
                        oneOf Widget.AsRadios
                            "Where"
                            (around (scopeWhere model) [ ( InThisChat, { label = "This chat", onPick = Opens InThisChat } ), ( InProject, { label = "All of " ++ model.project, onPick = Opens InProject } ) ])
                            (case scopeWhere model of
                                InThisChat ->
                                    "They see this chat, its changes and the files it touches. Nothing else of yours."

                                InProject ->
                                    "They see " ++ model.project ++ "’s chats and files. Not your other projects."
                            )

                    Nothing ->
                        Widget.oneOf
                            { chooser = Widget.AsRadios
                            , label = "Where"
                            , before = [ Widget.Unavailable "This chat" ]
                            , picked = { label = "All of " ++ model.project, onPick = Stays }
                            , after = []
                            , helper = "They see " ++ model.project ++ "’s chats and files. Not your other projects. To share one chat, open it and press Share."
                            }
                 ]
                    ++ audience
                    ++ opens
                        (if String.isEmpty (String.trim model.name) then
                            "Whoever you invite"

                         else
                            String.trim model.name
                        )
                    ++ (case route model of
                            Nowhere ->
                                []

                            Anywhere ->
                                secrets (String.trim model.name)

                            OnTailnet ->
                                secrets (String.trim model.name)

                            OnThisWifi ->
                                secrets (String.trim model.name)
                       )
                    ++ anywhere
                    ++ noted
                    ++ making
                )

        audience =
            case model.company of
                Cloud.Inside company ->
                    case ( company.rule, letsIn model ) of
                        ( Cloud.OnlyCompany, _ ) ->
                            [ Widget.settled { label = "Who can open it", words = "Only " ++ company.name, helper = "They sign in with their " ++ company.domain ++ " account. " ++ company.name ++ " allows no links for people outside." } ]

                        ( Cloud.UnlessChosen, picked ) ->
                            [ oneOf Widget.AsRadios
                                "Who can open it"
                                (around picked [ ( People.OnlyMyCompany, { label = "Only " ++ company.name, onPick = LetsIn People.OnlyMyCompany } ), ( People.Anyone, { label = "Anyone with the link", onPick = LetsIn People.Anyone } ) ])
                                (case picked of
                                    People.OnlyMyCompany ->
                                        "They sign in with their " ++ company.domain ++ " account. Forwarded outside " ++ company.name ++ ", the link opens for no one."

                                    People.Anyone ->
                                        "No sign-in: whoever has the link gets in, outside " ++ company.name ++ " too."
                                )
                            ]

                _ ->
                    []

        opens who =
            case ( route model, offer ) of
                ( Anywhere, _ ) ->
                    case model.company of
                        Cloud.Inside _ ->
                            []

                        _ ->
                            [ Widget.helper "The link opens anywhere." ]

                ( OnTailnet, _ ) ->
                    [ Widget.helper ("The link opens only for people on your tailnet. " ++ who ++ " needs to be on it.") ]

                ( OnThisWifi, _ ) ->
                    [ Widget.helper ("The link opens only on this Wi-Fi. " ++ who ++ " needs to be on it.") ]

                ( Nowhere, SignInOffered ) ->
                    [ Widget.notification Widget.Info "People can’t open a link yet." "Sign in and the link opens anywhere. Or use Tailscale, or this Wi-Fi once you allow it in Your devices." ]

                ( Nowhere, NoSignIn ) ->
                    [ Widget.notification Widget.Info "People can’t open a link yet." "Links work over Tailscale, or on this Wi-Fi once you allow it in Your devices." ]

        offer =
            case model.account of
                Just (Cloud.SignedOut _) ->
                    SignInOffered

                Just Cloud.Reaching ->
                    SignInOffered

                Just (Cloud.SigningIn _) ->
                    SignInOffered

                Just (Cloud.SignedIn _) ->
                    NoSignIn

                Just Cloud.Unconfigured ->
                    NoSignIn

                Nothing ->
                    NoSignIn

        anywhere =
            case offer of
                SignInOffered ->
                    [ Widget.act (Action.Open Action.Account) "Sign in to invite from anywhere" ]

                NoSignIn ->
                    []
    in
    Widget.sheet
        { opener = Widget.OpenedByShare
        , heading = "People"
        , body =
            here
                ++ (case model.stage of
                        Inviting ->
                            [ form
                                (case route model of
                                    Nowhere ->
                                        []

                                    Anywhere ->
                                        [ Widget.presses [ { label = "Create link", weight = Widget.Leading, onPress = Create } ] ]

                                    OnTailnet ->
                                        [ Widget.presses [ { label = "Create link", weight = Widget.Leading, onPress = Create } ] ]

                                    OnThisWifi ->
                                        [ Widget.presses [ { label = "Create link", weight = Widget.Leading, onPress = Create } ] ]
                                )
                            ]

                        Making ->
                            [ form [ Widget.lede "Making the link…" ] ]

                        Made made ->
                            [ Widget.section ("Link for " ++ made.name)
                                ([ Widget.linkField { label = "Link for " ++ made.name, link = made.link }
                                , Widget.helper
                                    ((case ( made.company, model.company ) of
                                        ( Just company, Cloud.Inside at ) ->
                                            "Only " ++ company ++ ": they sign in with their " ++ at.domain ++ " account. " ++ made.name ++ " can "

                                        ( Just company, _ ) ->
                                            "Only " ++ company ++ ": they sign in with their work account. " ++ made.name ++ " can "

                                        ( Nothing, _ ) ->
                                            "Whoever opens it joins as " ++ made.name ++ " and can "
                                     )
                                        ++ String.toLower (roleWords made.role)
                                        ++ (case made.scope of
                                                People.ThisChat _ ->
                                                    " in this chat"

                                                People.ThisProject ->
                                                    " in " ++ model.project
                                           )
                                        ++ " until "
                                        ++ until made.expires
                                        ++ (case made.company of
                                                Just _ ->
                                                    "."

                                                Nothing ->
                                                    ". Send it only to " ++ made.name ++ "."
                                           )
                                    )
                                ]
                                    ++ opens made.name
                                    ++ secrets made.name
                                    ++ anywhere
                                    ++ [ Widget.presses [ { label = "Invite someone else", weight = Widget.Quiet, onPress = Again } ] ]
                                )
                            ]
                   )
                ++ (case model.stage of
                        Made _ ->
                            noted

                        _ ->
                            []
                   )
                ++ links
        }


{-| Whom a new link lets in: anyone while there is no company, the company while its rule says so, else what was picked. -}
letsIn : Model -> People.Audience
letsIn model =
    case model.company of
        Cloud.Inside company ->
            case company.rule of
                Cloud.OnlyCompany ->
                    People.OnlyMyCompany

                Cloud.UnlessChosen ->
                    model.audience

        _ ->
            People.Anyone


chatOf : Model -> Maybe String
chatOf model =
    List.head
        (List.filterMap
            (\person ->
                case person.standing of
                    People.Owner ->
                        Maybe.andThen .item person.here

                    People.Joined ->
                        Nothing
            )
            model.here
        )


scopeWhere : Model -> Where
scopeWhere model =
    case chatOf model of
        Just _ ->
            model.where_

        Nothing ->
            InProject
