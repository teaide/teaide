module Ui.Os exposing
    ( Action
    , Arrival(..)
    , Menu(..)
    , Offering(..)
    , Waited
    , waitingTile
    , waitingFeed
    , waitingNone
    , waitingNoneFeed
    , Brand(..)
    , Titled(..)
    , ways
    , oneTimeCode
    , actions
    , Adder(..)
    , Agent
    , Badge(..)
    , Barred
    , Clock(..)
    , Extra
    , Reading(..)
    , Turn(..)
    , bigClock
    , extraBanner
    , Bar(..)
    , Body(..)
    , Behind
    , Card
    , Caution(..)
    , Cell(..)
    , Choice(..)
    , Chooser(..)
    , Colour(..)
    , Face(..)
    , FaceSize(..)
    , Gathering
    , GuestPage(..)
    , Person
    , Present
    , Held(..)
    , Here(..)
    , Hue(..)
    , Inside(..)
    , Leader(..)
    , Phrase(..)
    , FieldKind(..)
    , Under(..)
    , Readiness(..)
    , Submit
    , Placing(..)
    , Overline(..)
    , Line(..)
    , Mode(..)
    , More(..)
    , Notice
    , Offer
    , Option
    , Pill(..)
    , Place
    , Press
    , Rise(..)
    , Room(..)
    , Screen(..)
    , Seat(..)
    , Size(..)
    , State(..)
    , Steered
    , Tab
    , Tabs
    , Tile
    , Tone(..)
    , Weight(..)
    , Where(..)
    , account
    , adder
    , disclosed
    , agent
    , agents
    , app
    , appBar
    , blocks
    , banner
    , calm
    , caution
    , command
    , decision
    , dock
    , dots
    , entry
    , colour
    , person
    , drawFace
    , whose
    , choice
    , pair
    , linkField
    , settled
    , hereNow
    , presence
    , fact
    , first
    , flagged
    , glyph
    , indicator
    , launcher
    , lede
    , listing
    , notice
    , noticed
    , detailed
    , obstacle
    , options
    , paragraph
    , field
    , phoneCard
    , phoneScreen
    , phonePage
    , pageTitle
    , said
    , live
    , informed
    , signIn
    , machines
    , helperLink
    , submitted
    , codeCard
    , guestPage
    , helper
    , connecting
    , nudge
    , pages
    , pill
    , presses
    , prompt
    , root
    , scan
    , screen
    , section
    , sheet
    , switcher
    , system
    , tabbedSheet
    , top
    , tray
    , widget
    , widgetSheet
    , widgets
    , word
    )

{-| The OS layer's components (docs/design/DESIGN.md §7 "Home screen", the mock-ups F, G and the phone): the rounded cards, the decision card, the dock and its tiles, the agents pill, the app bar, the page strip with its dots and grid, the home indicator, and the system layer over every app (the banner, the pill's cards, the agents with Stop). Their one stylesheet is `home.css`, admitted to Law 0 as the OS layer's closed set (§14).
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Json.Decode
import Json.Encode
import VirtualDom


{-| Whether the person is arranging the home screen or using it.
-}
type Mode
    = Using
    | Editing


{-| What the screen shows: the home screen, or an app full screen under its title.
-}
type Screen
    = AtHome Mode
    | InApp String


{-| A colour that says how something stands: busy, asking, done, failed, or quiet.
-}
type Tone
    = Busy
    | Asking
    | Good
    | Bad
    | Quiet


{-| How an agent stands, said with an icon and a word.
-}
type State
    = Working
    | NeedsYou
    | Done
    | Failed


{-| An agent as a live activity: its name, its step, how it stands, the share of its budget spent (0 to 100) and its tokens.
-}
type alias Agent =
    { name : String, step : String, state : State, spent : Int, tokens : String }


{-| The agents pill: folded to its line of counts, unfolded into what it holds, or opened by an app that asks for the person.
-}
type Pill msg
    = Folded
    | Unfolded (Inside msg)
    | Reminding (Extra msg)


{-| What an unfolded pill holds, never nothing: what waits first with the agents, the agents, or the bar's apps alone.
-}
type Inside msg
    = Holding ( Notice msg, Behind msg ) (List (Steered msg))
    | Steering (Steered msg) (List (Steered msg))
    | Keeping


{-| A clock the screen keeps moving: one that runs to a moment (milliseconds since 1970), or one standing with so many seconds left.
-}
type Clock
    = Running Int
    | Standing Int


{-| What an app's item in the bar reads beside its glyph.
-}
type Reading
    = Says String
    | Clocks Clock


{-| An app in the bar: waiting, with what opens from its item, or asking for the person, with its card.
-}
type Turn msg
    = Waits { body : List (Html msg), links : List (Action msg) }
    | Asks { heading : String, text : String, go : Action msg, others : List (Action msg) }


{-| An app in the bar as its widget draws it.
-}
type alias Barred msg =
    { key : String, title : String, glyph : String, reading : Reading, turn : Turn msg }


{-| An app's item in the bar: what it draws, whether it is open, and what pressing it does.
-}
type alias Extra msg =
    { app : Barred msg, look : More, onPress : msg }


{-| An agent in the system layer, with Stop while it works.
-}
type alias Steered msg =
    { agent : Agent, stop : Maybe (Action msg) }


{-| What the system layer holds for the person: an agent's question, a consent the system asks, a failure, or news.
-}
type Held
    = Question
    | Consent
    | Fault
    | News


{-| One held item, built only by `notice`, so it always has words: its key, what it is, who asks, what it says, the details behind its disclosure (none unless `detailed` gives them), its answers (the first leads) and putting it aside.
-}
type Notice msg
    = Notice { key : String, held : Held, about : String, text : String, details : List String, answers : List (Action msg), aside : Action msg }


{-| How many more wait behind the item shown, and what showing them does.
-}
type alias Behind msg =
    { count : Int, onMore : msg }


{-| Where a prompt stands: alone on page 1, over the widgets of page 1, or over the widgets of a later page.
-}
type Where
    = OnTop
    | OverWidgets
    | OnWidgets Int


{-| A decision card's place: rising in the middle of the first page, or in a widget's cell.
-}
type Rise
    = Rising
    | InPlace


{-| A button's label and what pressing it does.
-}
type alias Action msg =
    { label : String, onPress : msg }


{-| How much a sheet's button weighs, by what it means: the way forward, a plain choice, a quiet one, or one that destroys.
-}
type Weight
    = Lead
    | Plain
    | Light
    | Risky
    | Outlined
    | Destroys


{-| What the top line's account button shows: the person's face and name once signed in, or the words that sign in.
-}
type Badge
    = Named String
    | Worded String


{-| What leads a row of a widget's sheet list: a person's face by their name, a person's face on their colour, a face as drawn (an agent's mark), a glyph, or nothing.
-}
type Leader
    = Faced String
    | Personed Person
    | Pictured Face
    | Glyphed String
    | Unled


{-| The dashed + after the faces: the owner adds an agent to the chat, a guest brings their own.
-}
type Adder msg
    = AddsAgent msg
    | BringsAgent msg


{-| The tabs heading a sheet in place of its title: those before the one on show, it, and those after.
-}
type alias Tabs msg =
    { label : String, before : List (Tab msg), picked : Tab msg, after : List (Tab msg) }


{-| A sheet's tab: its name and what picking it does.
-}
type alias Tab msg =
    { label : String, onPick : msg }


{-| A person's colour, one of the Carbon tag colours a person is given; their face is drawn in its board ink.
-}
type Colour
    = Purple
    | Teal
    | Cyan
    | Magenta
    | Green
    | Blue
    | Red
    | Gray


{-| A person as a face: their name (its first letter is the face) and their colour.
-}
type alias Person =
    { name : String, colour : Colour }


{-| A face as drawn: a person's first letter, an agent's maker's mark by its name, or for an agent whose maker is unknown a neutral agent glyph, never a letter that could pass for a person's; on their colour.
-}
type Face
    = Lettered Person
    | Marked { person : Person, mark : String }
    | Unmarked Person


{-| How big a face is: 24 px beside words, 20 px in a chat's header and its row in the list.
-}
type FaceSize
    = Face24
    | Face20


{-| Whether someone here owns this TeaIDE or came in as a guest.
-}
type Seat
    = Owner
    | Guest


{-| Someone else here now: their face, whether they own this TeaIDE, the item they look at, and the item they type in, if any.
-}
type alias Present =
    { person : Person, seat : Seat, item : Maybe String, typing : Maybe String }


{-| The Search button and the keys that press it.
-}
type alias Search msg =
    { keys : String, onPress : msg }


{-| What an app's bar holds besides its title: for the computer's own people Home, the switcher, the steps, Search, the agents at work, Share and Add an agent; for a guest, whose TeaIDE and project it is, who is here, Bring your agent and Leave.
-}
type Bar msg
    = HomeOnly { search : Search msg, onHome : msg, extras : List (Extra msg) }
    | Owned { on : Maybe String, extras : List (Extra msg), switchKey : String, search : Search msg, working : Maybe { label : String, agents : More, onAgents : msg }, share : Maybe { people : List Face, onShare : msg, onAdd : msg }, history : { back : Maybe (Action msg), forward : Maybe (Action msg) }, onBack : Maybe msg, onHome : msg, onSwitch : msg }
    | Visited { whose : String, people : List Face, onBring : msg, onLeave : msg }


{-| A guest's page: the invitation they join by, under the name they come in with, or what became of it.
-}
type GuestPage msg
    = Invitation { label : String, heading : String, context : String, said : String, name : String, nameHelper : String, join : Submit msg, until : String }
    | Told { heading : String, said : String }


{-| Who is here now, as the presence element tells: you, once the relay has said who you are, and the others.
-}
type alias Gathering =
    { you : Maybe Person, others : List Present }


{-| How a sheet's choice of one of several is drawn: a content switcher, a dropdown, or radio buttons in a row.
-}
type Chooser
    = Switcher
    | Dropdown
    | Radios


{-| An option of a sheet's choice that is not picked: one to pick, with what picking it does, or one drawn disabled.
-}
type Choice msg
    = Choosable { label : String, onPick : msg }
    | Unavailable String


{-| What a phone's own screen asks for in a field: a name, a one-time code in mono, or an email.
-}
type FieldKind
    = NameField
    | CodeField
    | EmailField


{-| What a field says under itself: nothing, a helper line, or why its value is wrong.
-}
type Under
    = Unsaid
    | Helped String
    | Invalid String


{-| Whether a screen's button takes a press now, waits for the answer to the last one, or waits for what it needs typed.
-}
type Readiness
    = Ready
    | Answering
    | Unfilled


{-| Where a phone page's blocks sit: from the top, or in the middle while it waits.
-}
type Placing
    = FromTop
    | InMiddle


{-| What stands over a phone page's heading: nothing, or the online computer it is about, by its words.
-}
type Overline
    = Bare
    | Online String


{-| The one button of a phone's own screen: its id, label, weight, readiness and what pressing it does.
-}
type alias Submit msg =
    { slot : String, label : String, weight : Weight, readiness : Readiness, onPress : msg }


{-| A phrase of a sheet's paragraph: plain words, or code in mono.
-}
type Phrase
    = Prose String
    | Mono String


{-| The ink of a fact's glyph: the text's own, or amber for a caution.
-}
type Hue
    = Ink
    | Amber


{-| A row of a widget's sheet list: its leader, title, detail line and buttons; or the question a destroying button asks in its place.
-}
type Line msg
    = Lined { leader : Leader, title : String, detail : String, presses : List (Press msg) }
    | Confirm { question : String, detail : String, presses : List (Press msg) }
    | Switched { title : String, detail : String, label : String, before : List (Choice msg), picked : { label : String, onPick : msg }, after : List (Choice msg) }
    | Entered { title : String, detail : String, label : String, value : String, placeholder : String, onInput : String -> msg }
    | Coded { title : String, code : String }


{-| One of several a sheet offers, with a line under it: its label, that line, and what picking it does.
-}
type alias Option msg =
    { label : String, detail : String, onPick : msg }


{-| A sheet's button: its weight, its label and what pressing it does.
-}
type alias Press msg =
    { weight : Weight, label : String, onPress : msg }


{-| What a sheet's inline mark warns of: something that cannot be undone, or plain information.
-}
type Caution
    = Lasting
    | Passing


{-| A widget offered while editing: its key, its title and what adding it does.
-}
type alias Offer msg =
    { key : String, title : String, onPress : msg }


{-| Whether the last page has room for the widgets offered.
-}
type Room
    = HasRoom
    | Full


{-| A widget's footprint, named on its cell.
-}
type Size
    = Small
    | Medium
    | Wide
    | Large


{-| A cell's place on a grid of so many columns, from the top left, in cells.
-}
type alias Place =
    { columns : Int, x : Int, y : Int, width : Int, height : Int }


{-| A cell of a widget page: a widget with what it says live and its remove button while editing, or a decision card in its place.
-}
type Cell msg
    = Placed { places : List Place, size : Size, body : Html msg, live : List (Html msg), remove : Maybe (Action msg) }
    | Asked { places : List Place, card : Html msg }


{-| Whether a dock tile's app is the one open.
-}
type Here
    = HereNow
    | Elsewhere


{-| A dock tile: its app's key, title and Carbon glyph, whether it is open, how many wait on it, and what opening it does.
-}
type alias Tile msg =
    { key : String, title : String, glyph : String, here : Here, needs : Maybe Int, onOpen : msg }


{-| Whether what is tucked away is shown: the phone tray's other apps, the agents under the app bar.
-}
type More
    = Tucked
    | Shown


{-| A switcher card: its app's key, a note, its name and what picking it does.
-}
type alias Card msg =
    { key : String, note : String, name : String, onPick : msg }


{-| What an app shows under its bar: a surface's slot or markup drawn here.
-}
type Body msg
    = Slot String
    | Drawn (List (Html msg))


root : { layout : String, showing : String } -> { screen : List (Html msg), layer : List ( String, Html msg ), system : Html msg } -> Html msg
root named drawn =
    Html.div
        [ class "wb wb-home cds--layout--size-sm cds--layout--density-condensed"
        , id "code"
        , attribute "data-layout" named.layout
        , attribute "data-showing" named.showing
        ]
        (drawn.screen ++ [ Html.Keyed.node "x-layer" [ class "wb-layer st-layer" ] drawn.layer, drawn.system ])


launcher : Html msg -> List (Tile msg) -> List (Html msg) -> Html msg
launcher prompt_ tiles overlays =
    Html.div [ class "app" ]
        (root { layout = "Home", showing = "start" }
            { screen =
                [ Html.section [ class "hs hs-at-home hs-launcher", attribute "role" "main", attribute "aria-label" "Home" ]
                    [ Html.div [ class "hs-launcher-prompt" ] [ prompt_ ], dock tiles ]
                ]
            , layer = []
            , system = system (AtHome Using) []
            }
            :: overlays
        )


system : Screen -> List (Html msg) -> Html msg
system shown children =
    Html.div
        [ class
            (case shown of
                InApp _ ->
                    "hs-system hs-system-app"

                AtHome _ ->
                    "hs-system hs-system-home"
            )
        , attribute "aria-live" "polite"
        , attribute "data-system" ""
        ]
        children


notice : { key : String, held : Held, about : String, text : String, answers : List (Action msg), aside : Action msg } -> Maybe (Notice msg)
notice raw =
    case String.trim raw.text of
        "" ->
            Nothing

        text ->
            Just (Notice { key = raw.key, held = raw.held, about = raw.about, text = text, details = [], answers = raw.answers, aside = raw.aside })


detailed : List String -> Notice msg -> Notice msg
detailed lines (Notice inner) =
    Notice { inner | details = List.filter (\line -> not (String.isEmpty (String.trim line))) lines }


noticed : Notice msg -> { key : String, held : Held, text : String }
noticed (Notice inner) =
    { key = inner.key, held = inner.held, text = inner.text }


held : Notice msg -> Behind msg -> List (Html msg)
held (Notice inner) behind =
    let
        ( tone, label ) =
            case inner.held of
                Question ->
                    ( Asking, "▲ Needs you · " ++ inner.about )

                Consent ->
                    ( Asking, "▲ Needs you · " ++ inner.about ++ " · system" )

                Fault ->
                    ( Bad, "✕ " ++ inner.about )

                News ->
                    ( Quiet, inner.about )

        answer index action =
            Html.button
                [ class
                    (case index of
                        0 ->
                            "hs-primary"

                        1 ->
                            "hs-secondary"

                        _ ->
                            "hs-ghost"
                    )
                , attribute "type" "button"
                , attribute "data-answer" action.label
                , tapped action.onPress
                ]
                [ Html.text action.label ]
    in
    [ Html.p [ class "hs-held-about" ] [ word tone label ]
    , Html.p [ class "hs-held-text" ] [ Html.text inner.text ]
    ]
        ++ (case inner.details of
                [] ->
                    []

                lines ->
                    [ Html.node "details" [ class "hs-held-details" ] (Html.node "summary" [] [ Html.text "Details" ] :: List.map (\line -> Html.p [] [ Html.text line ]) lines) ]
           )
        ++ [ Html.div [ class "hs-held-actions" ]
                (List.indexedMap answer inner.answers
                    ++ (if behind.count > 0 then
                            [ Html.button [ class "hs-ghost hs-more", attribute "type" "button", attribute "data-more" "", tapped behind.onMore ] [ Html.text ("+" ++ String.fromInt behind.count ++ " more") ] ]

                        else
                            []
                       )
                )
           , Html.button [ class "hs-aside", attribute "type" "button", attribute "aria-label" (inner.aside.label ++ ": " ++ inner.about), attribute "data-aside" inner.key, tapped inner.aside.onPress ] [ Html.text "✕" ]
           ]


clock : Clock -> Html msg
clock shown =
    Html.node "x-clock"
        [ attribute "role" "timer"
        , case shown of
            Running until ->
                attribute "until" (String.fromInt until)

            Standing left ->
                attribute "left" (String.fromInt left)
        ]
        []


bigClock : Clock -> Html msg
bigClock shown =
    Html.div [ class "hs-extra-clock" ] [ clock shown ]


reading : Barred msg -> List (Html msg)
reading item =
    case item.reading of
        Says words ->
            [ Html.text words ]

        Clocks left ->
            [ clock left ]


extraCard : Barred msg -> List (Html msg)
extraCard item =
    let
        heading title aside =
            Html.div [ class "hs-extra-now" ] [ Html.strong [] [ Html.text (item.glyph ++ " " ++ title) ], Html.small [] [ Html.text aside ] ]

        press classes action =
            Html.button [ class classes, attribute "type" "button", attribute "data-extra-act" action.label, tapped action.onPress ] [ Html.text action.label ]
    in
    case item.turn of
        Waits shown ->
            [ heading item.title "your widget"
            , Html.div [ class "hs-extra-body" ] shown.body
            , Html.div [ class "hs-extra-links" ] (List.map (press "hs-extra-link") shown.links)
            ]

        Asks shown ->
            [ heading shown.heading item.title
            , Html.p [ class "hs-extra-words" ] [ Html.text shown.text ]
            , Html.div [ class "hs-extra-answers" ] (press "hs-primary" shown.go :: List.map (press "hs-secondary") shown.others)
            ]


extraBanner : Barred msg -> Html msg
extraBanner item =
    Html.section [ class "hs-extra-banner", attribute "role" "status", attribute "aria-label" item.title, attribute "data-extra-banner" item.key ] (extraCard item)


extraTone : Barred msg -> String
extraTone item =
    case item.turn of
        Waits _ ->
            ""

        Asks _ ->
            " hs-extra-asks"


barWidgets : List (Extra msg) -> List (Html msg)
barWidgets extras =
    let
        extraButton : Extra msg -> Html msg
        extraButton shown =
            Html.span
                [ class "hs-extra"
                , Html.Events.on "keydown"
                    (Json.Decode.andThen
                        (\key ->
                            case ( key, shown.look ) of
                                ( "Escape", Shown ) ->
                                    Json.Decode.succeed shown.onPress

                                _ ->
                                    Json.Decode.fail key
                        )
                        (Json.Decode.field "key" Json.Decode.string)
                    )
                ]
                [ Html.button
                    [ class ("hs-extra-item" ++ extraTone shown.app)
                    , attribute "type" "button"
                    , attribute "aria-label" shown.app.title
                    , attribute "aria-expanded"
                        (case shown.look of
                            Tucked ->
                                "false"

                            Shown ->
                                "true"
                        )
                    , attribute "data-extra" shown.app.key
                    , tapped shown.onPress
                    ]
                    [ Html.text (shown.app.glyph ++ " "), Html.span [] (reading shown.app) ]
                , case shown.look of
                    Tucked ->
                        Html.text ""

                    Shown ->
                        Html.div []
                            [ Html.button [ class "hs-extra-veil", attribute "type" "button", attribute "aria-label" ("Close " ++ shown.app.title), attribute "tabindex" "-1", tapped shown.onPress ] []
                            , Html.section [ class "hs-extra-pop", attribute "role" "dialog", attribute "aria-label" shown.app.title ] (extraCard shown.app)
                            ]
                ]
    in
    case extras of
        [] ->
            []

        _ ->
            [ Html.span [ class "hs-extras", attribute "role" "group", attribute "aria-label" "Widgets in the bar" ] (List.map extraButton extras) ]


banner : Notice msg -> Behind msg -> Html msg
banner shown behind =
    let
        inner =
            noticed shown
    in
    Html.node "x-band"
        [ class "hs-banner"
        , attribute "role" "region"
        , attribute "aria-label"
            (case inner.held of
                Question ->
                    "An agent needs you"

                Consent ->
                    "System decision"

                Fault ->
                    "System failure"

                News ->
                    "System notice"
            )
        , attribute "data-held" inner.key
        ]
        (held shown behind)


agents : ( Steered msg, List (Steered msg) ) -> Html msg
agents ( lead, rest ) =
    Html.section [ class "hs-agents", attribute "aria-label" "Agents at work" ] (List.map steering (lead :: rest))


steering : Steered msg -> Html msg
steering each =
    let
        ( tone, status ) =
            stated each.agent.state
    in
    Html.div [ class "hs-island-agent" ]
        [ Html.span [ class "hs-island-head" ] [ Html.span [] [ Html.text each.agent.name ], word tone status ]
        , Html.span [ class "hs-island-step" ] [ Html.text each.agent.step ]
        , Html.span [ class "hs-island-foot" ]
            (Html.span [ class "hs-island-track" ] [ Html.span [ class ("hs-island-bar " ++ toneClass tone), attribute "style" ("width:" ++ String.fromInt each.agent.spent ++ "%") ] [] ]
                :: Maybe.withDefault []
                    (Maybe.map (\stop -> [ Html.button [ class "hs-stop", attribute "type" "button", attribute "aria-label" (stop.label ++ ": " ++ each.agent.name), tapped stop.onPress ] [ Html.text stop.label ] ]) each.stop)
            )
        ]


screen : { screen : Screen, chords : Json.Encode.Value, home : msg, next : msg, previous : msg, switched : msg } -> List (Html msg) -> Html msg
screen config children =
    Html.node "x-start"
        [ class
            (case config.screen of
                InApp _ ->
                    "hs hs-in-app"

                AtHome Using ->
                    "hs hs-at-home"

                AtHome Editing ->
                    "hs hs-at-home hs-edit-on"
            )
        , attribute "role" "main"
        , attribute "aria-label"
            (case config.screen of
                InApp title ->
                    title

                AtHome _ ->
                    "Home"
            )
        , property "chords" config.chords
        , Html.Events.on "start-key"
            (Json.Decode.at [ "detail", "run" ] Json.Decode.string
                |> Json.Decode.andThen
                    (\run ->
                        case run of
                            "start" ->
                                Json.Decode.succeed config.home

                            "next" ->
                                Json.Decode.succeed config.next

                            "previous" ->
                                Json.Decode.succeed config.previous

                            _ ->
                                Json.Decode.fail run
                    )
            )
        , Html.Events.on "start-switched" (Json.Decode.succeed config.switched)
        ]
        children


word : Tone -> String -> Html msg
word tone text =
    Html.span [ class (toneClass tone) ] [ Html.text text ]


toneClass : Tone -> String
toneClass tone =
    case tone of
        Busy ->
            "hs-working"

        Asking ->
            "hs-needs"

        Good ->
            "hs-done"

        Bad ->
            "hs-failed"

        Quiet ->
            "hs-quiet"


stated : State -> ( Tone, String )
stated state =
    case state of
        Working ->
            ( Busy, "◐ working" )

        NeedsYou ->
            ( Asking, "▲ needs you" )

        Done ->
            ( Good, "✓ done" )

        Failed ->
            ( Bad, "✕ failed" )


tapped : msg -> Html.Attribute msg
tapped message =
    Html.Events.custom "click" (Json.Decode.succeed { message = message, stopPropagation = True, preventDefault = True })


searching : Search msg -> Html msg
searching search =
    Html.button [ class "hs-search", attribute "type" "button", attribute "data-search" "", Html.Events.onClick search.onPress ]
        [ Html.text "Search", Html.span [ class "hs-search-key" ] [ Html.text search.keys ] ]


top : { search : Search msg, extras : List (Extra msg), place : Maybe String, mode : Mode, looks : List (Offering msg), onEdit : msg, aside : List (Html msg) } -> Html msg
top bar =
    Html.div [ class "hs-top" ]
        [ Html.span [ class "hs-place" ]
            (Maybe.withDefault [] (Maybe.map (\place -> [ glyph "branch", Html.text place ]) bar.place))
        , Html.span [ class "hs-top-end" ]
            (barWidgets bar.extras
                ++ bar.aside
                ++ (case bar.mode of
                        Editing ->
                            [ segmented "hs-cs hs-looks" "Theme" bar.looks ]

                        Using ->
                            []
                   )
                ++ [ searching bar.search
                   , Html.button [ class "hs-edit", attribute "type" "button", attribute "data-edit-home" "", Html.Events.onClick bar.onEdit ]
                        [ glyph "edit"
                        , Html.text
                            (case bar.mode of
                                Editing ->
                                    "Done"

                                Using ->
                                    "Edit home"
                            )
                        ]
                   ]
            )
        ]


face : String -> Html msg
face name =
    Html.span [ class "hs-face", attribute "role" "img", attribute "aria-label" name ] [ Html.text (String.left 1 (String.toUpper name)) ]


colour : String -> Colour
colour name =
    case name of
        "purple" ->
            Purple

        "teal" ->
            Teal

        "cyan" ->
            Cyan

        "magenta" ->
            Magenta

        "green" ->
            Green

        "blue" ->
            Blue

        "red" ->
            Red

        _ ->
            Gray


person : FaceSize -> Person -> Html msg
person size someone =
    faceOn size someone [ Html.text (String.left 1 (String.toUpper (String.trim someone.name))) ]


drawFace : FaceSize -> Face -> Html msg
drawFace size shown =
    case shown of
        Lettered someone ->
            person size someone

        Marked marked ->
            faceOn size marked.person [ Html.span [ class "hs-face-mark", attribute "style" ("--mark: url(/icons/models/" ++ marked.mark ++ ".svg)") ] [] ]

        Unmarked someone ->
            faceOn size someone [ Html.span [ class "hs-face-mark", attribute "style" "--mark: url(/icons/agent.svg)" ] [] ]


whose : Face -> Person
whose shown =
    case shown of
        Lettered someone ->
            someone

        Marked marked ->
            marked.person

        Unmarked someone ->
            someone


faceOn : FaceSize -> Person -> List (Html msg) -> Html msg
faceOn size someone inside =
    Html.span
        [ class
            (case size of
                Face24 ->
                    "hs-face"

                Face20 ->
                    "hs-face hs-face-small"
            )
        , attribute "data-ink"
            (case someone.colour of
                Purple ->
                    "purple"

                Teal ->
                    "teal"

                Cyan ->
                    "cyan"

                Magenta ->
                    "magenta"

                Green ->
                    "green"

                Blue ->
                    "blue"

                Red ->
                    "red"

                Gray ->
                    "gray"
            )
        , attribute "role" "img"
        , attribute "aria-label" someone.name
        ]
        inside


adder : FaceSize -> Adder msg -> Html msg
adder size adding =
    let
        ( label, onPress ) =
            case adding of
                AddsAgent onAdd ->
                    ( "Add an agent", onAdd )

                BringsAgent onBring ->
                    ( "Bring your agent", onBring )
    in
    Html.button
        [ class
            (case size of
                Face24 ->
                    "hs-adder"

                Face20 ->
                    "hs-adder hs-adder-small"
            )
        , attribute "type" "button"
        , attribute "aria-label" label
        , attribute "data-adder" ""
        , tapped onPress
        ]
        [ glyph "add" ]


presence : { screen : String, item : Maybe String, draft : String, onGathered : Gathering -> msg } -> Html msg
presence here =
    let
        named =
            Json.Decode.map (\item -> if String.isEmpty item then Nothing else Just item) Json.Decode.string

        present =
            Json.Decode.map6
                (\who name ink seat item typing -> ( who, { person = { name = name, colour = colour ink }, seat = seat, item = item, typing = typing } ))
                (Json.Decode.field "me" Json.Decode.bool)
                (Json.Decode.field "name" Json.Decode.string)
                (Json.Decode.oneOf [ Json.Decode.field "colour" Json.Decode.string, Json.Decode.succeed "gray" ])
                (Json.Decode.oneOf
                    [ Json.Decode.field "role" Json.Decode.string
                        |> Json.Decode.map
                            (\role ->
                                if role == "owner" then
                                    Owner

                                else
                                    Guest
                            )
                    , Json.Decode.succeed Guest
                    ]
                )
                (Json.Decode.oneOf [ Json.Decode.at [ "here", "item" ] named, Json.Decode.succeed Nothing ])
                (Json.Decode.oneOf [ Json.Decode.field "typing" named, Json.Decode.succeed Nothing ])
    in
    Html.node "x-presence"
        [ attribute "screen" here.screen
        , attribute "item" (Maybe.withDefault "" here.item)
        , attribute "draft" here.draft
        , Html.Events.on "presence"
            (Json.Decode.field "detail"
                (Json.Decode.list present
                    |> Json.Decode.map
                        (\all ->
                            let
                                ( yours, theirs ) =
                                    List.partition Tuple.first all
                            in
                            here.onGathered { you = Maybe.map (Tuple.second >> .person) (List.head yours), others = List.map Tuple.second theirs }
                        )
                )
            )
        ]
        []


account : { badge : Badge, onOpen : msg } -> Html msg
account button =
    Html.button [ class "hs-account", attribute "type" "button", attribute "data-account" "", tapped button.onOpen ]
        (case button.badge of
            Named name ->
                [ face name, Html.text name ]

            Worded words ->
                [ Html.text words ]
        )


pill : { toggle : msg, agents : Int, needing : Int, extras : List (Extra msg) } -> Pill msg -> Html msg
pill line shown =
    let
        counted many =
            if many == 1 then
                "1 agent"

            else
                String.fromInt many ++ " agents"

        needs =
            case ( line.needing, List.head line.extras, shown ) of
                ( 0, Nothing, _ ) ->
                    [ word Busy "◐ working" ]

                ( 0, Just _, Unfolded _ ) ->
                    [ Html.span []
                        [ Html.text
                            (case List.length line.extras of
                                1 ->
                                    "1 widget"

                                many ->
                                    String.fromInt many ++ " widgets"
                            )
                        ]
                    ]

                ( 0, Just foremost, _ ) ->
                    [ Html.span [ class ("hs-island-extra" ++ extraTone foremost.app) ] (Html.text (foremost.app.glyph ++ " ") :: reading foremost.app) ]

                ( needing, Just foremost, _ ) ->
                    word Asking ("▲ " ++ String.fromInt needing ++ " needs you")
                        :: (if line.agents == 0 then
                                [ Html.span [ class ("hs-island-extra" ++ extraTone foremost.app) ] (Html.text (foremost.app.glyph ++ " ") :: reading foremost.app) ]

                            else
                                []
                           )

                ( needing, Nothing, _ ) ->
                    [ word Asking ("▲ " ++ String.fromInt needing ++ " needs you") ]

        kept =
            List.map
                (\each ->
                    case each.look of
                        Shown ->
                            Html.section [ class "hs-island-card", attribute "aria-label" each.app.title, attribute "data-extra-card" each.app.key ] (extraCard each.app)

                        Tucked ->
                            Html.button [ class "hs-island-card hs-island-row", attribute "type" "button", attribute "data-extra-row" each.app.key, tapped each.onPress ]
                                [ Html.span [] [ Html.text (each.app.glyph ++ " " ++ each.app.title) ], Html.span [ class ("hs-island-extra" ++ extraTone each.app) ] (reading each.app) ]
                )
                line.extras

        agentsIn steered =
            case line.extras of
                [] ->
                    List.map steering steered

                _ ->
                    List.map (\each -> Html.div [ class "hs-island-card" ] [ steering each ]) steered
    in
    Html.div
        [ class
            ("hs-island"
                ++ (case shown of
                        Folded ->
                            ""

                        Unfolded _ ->
                            " hs-island-open"

                        Reminding _ ->
                            " hs-island-open hs-island-reminds"
                   )
                ++ (if List.isEmpty line.extras then
                        ""

                    else
                        " hs-island-extras"
                   )
                ++ (if line.needing > 0 then
                        " hs-island-needs"

                    else
                        ""
                   )
            )
        ]
        (Html.button
            [ class "hs-island-line"
            , attribute "type" "button"
            , attribute "aria-label"
                ((if line.agents == 0 && not (List.isEmpty line.extras) then
                    "Widgets in the bar"

                  else
                    "Agents at work"
                 )
                    ++ (if line.needing > 0 then
                            ", " ++ String.fromInt line.needing ++ " needs you"

                        else
                            ""
                       )
                )
            , attribute "aria-expanded"
                (case shown of
                    Folded ->
                        "false"

                    Unfolded _ ->
                        "true"

                    Reminding _ ->
                        "true"
                )
            , Html.Events.onClick line.toggle
            ]
            ((if line.agents > 0 then
                [ Html.span [ class "hs-island-count" ] [ Html.span [ class "hs-blue-dot" ] [], Html.text (counted line.agents) ] ]

              else
                []
             )
                ++ needs
            )
            :: (case shown of
                    Folded ->
                        []

                    Unfolded (Holding ( front, behind ) steered) ->
                        [ Html.div [ class "hs-island-list" ]
                            (Html.section [ class "hs-island-held", attribute "aria-label" "Needs you", attribute "data-held" (noticed front).key ] (held front behind)
                                :: agentsIn steered
                                ++ kept
                            )
                        ]

                    Unfolded (Steering lead rest) ->
                        [ Html.div [ class "hs-island-list" ] (agentsIn (lead :: rest) ++ kept) ]

                    Unfolded Keeping ->
                        [ Html.div [ class "hs-island-list" ] kept ]

                    Reminding asking ->
                        [ Html.div [ class "hs-island-list" ] [ Html.section [ class "hs-island-card", attribute "role" "status", attribute "aria-label" asking.app.title, attribute "data-extra-card" asking.app.key ] (extraCard asking.app) ] ]
               )
        )


prompt : Where -> { draft : String, model : String -> Html msg, onInput : String -> msg, onEnter : msg, below : List (Html msg) } -> Html msg
prompt where_ asked =
    let
        named =
            case where_ of
                OnTop ->
                    "top"

                OverWidgets ->
                    "top"

                OnWidgets index ->
                    "widgets-" ++ String.fromInt index
    in
    Html.div [ class
        (case where_ of
            OnTop -> "hs-prompt hs-prompt-top"
            OverWidgets -> "hs-prompt hs-widget-prompt"
            OnWidgets _ -> "hs-prompt hs-widget-prompt"
        ) ]
        ([ Html.label [ class "hs-sr", attribute "for" ("hs-ask-" ++ named) ] [ Html.text "Ask TeaIDE" ]
        , Html.input
            [ id ("hs-ask-" ++ named)
            , class "hs-ask"
            , attribute "placeholder" "Tell an agent what to do…"
            , attribute "autocomplete" "off"
            , attribute "autocorrect" "off"
            , attribute "spellcheck" "false"
            , attribute "writingsuggestions" "false"
            , property "value" (Json.Encode.string asked.draft)
            , Html.Events.on "input" (Json.Decode.map asked.onInput (Json.Decode.at [ "target", "value" ] Json.Decode.string))
            , Html.Events.on "keydown"
                (Json.Decode.field "key" Json.Decode.string
                    |> Json.Decode.andThen
                        (\key ->
                            if key == "Enter" then
                                Json.Decode.succeed asked.onEnter

                            else
                                Json.Decode.fail key
                        )
                )
            ]
            []
        , asked.model ("ms-home-" ++ named)
        ]
            ++ asked.below
        )


pages : { page : Int, onTurn : Int -> msg } -> List (Html msg) -> Html msg
pages strip children =
    Html.node "x-pages"
        [ class "hs-pages"
        , property "page" (Json.Encode.int strip.page)
        , Html.Events.on "pages-turned" (Json.Decode.map strip.onTurn (Json.Decode.at [ "detail", "page" ] Json.Decode.int))
        ]
        children


first : List (Html msg) -> Html msg
first children =
    Html.section [ class "hs-page hs-first", attribute "aria-label" "Page 1", attribute "data-page" "0" ] children


calm : String -> Html msg
calm text =
    Html.p [ class "hs-calm" ] [ Html.text text ]


decision : Rise -> { id : String, about : String, question : String, primary : Action msg, secondary : List (Action msg) } -> Html msg
decision rise card =
    Html.section
        [ class
            (case rise of
                Rising ->
                    "hs-decision hs-rising"

                InPlace ->
                    "hs-decision"
            )
        , attribute "aria-label" "Decision"
        , attribute "data-decision" card.id
        ]
        [ Html.div []
            [ Html.p [ class "hs-decision-about" ] [ Html.text ("▲ Needs you · " ++ card.about) ]
            , Html.h2 [ class "hs-decision-question" ] [ Html.text card.question ]
            ]
        , Html.div [ class "hs-decision-actions" ]
            (Html.button [ class "hs-primary", attribute "type" "button", tapped card.primary.onPress ] [ Html.text card.primary.label ]
                :: List.map (\action -> Html.button [ class "hs-secondary", attribute "type" "button", tapped action.onPress ] [ Html.text action.label ]) card.secondary
            )
        ]


agent : { key : String, onOpen : msg, onHold : msg } -> Agent -> Html msg
agent at shown =
    let
        ( tone, status ) =
            stated shown.state
    in
    Html.button [ class "hs-widget hs-agent", attribute "type" "button", attribute "data-widget" at.key, Html.Events.onClick at.onOpen, Html.Events.on "hold" (Json.Decode.succeed at.onHold) ]
        [ Html.span [ class "hs-agent-head" ]
            [ Html.span [] [ Html.text "Agent · ", word tone status ]
            , Html.span [ class "hs-mono" ] [ Html.text shown.tokens ]
            ]
        , Html.span [ class "hs-agent-body" ] [ Html.span [ class "hs-agent-name" ] [ Html.text shown.name ], Html.span [ class "hs-agent-step" ] [ Html.text shown.step ] ]
        , Html.span [ class "hs-track" ] [ Html.span [ class "hs-bar", attribute "style" ("width:" ++ String.fromInt shown.spent ++ "%") ] [] ]
        ]


widget : { key : String, onOpen : msg, onHold : msg } -> { title : String, icon : String, face : Html msg } -> Html msg
widget at shown =
    Html.button [ class "hs-widget hs-plain", attribute "type" "button", attribute "data-widget" at.key, Html.Events.onClick at.onOpen, Html.Events.on "hold" (Json.Decode.succeed at.onHold) ]
        [ Html.span [ class "hs-widget-title" ] [ glyph shown.icon, Html.text shown.title ], Html.span [ class "hs-widget-face" ] [ shown.face ] ]


widgets : { index : Int, mode : Mode, prompt : Html msg, cells : List ( String, Cell msg ), adding : Maybe { room : Room, offers : List (Offer msg) } } -> Html msg
widgets page =
    let
        positions =
            List.concatMap
                (\( _, cell ) ->
                    case cell of
                        Placed shown -> shown.places
                        Asked shown -> shown.places
                )
                page.cells

        bounds columns row =
            let
                same = List.filter (\found -> found.columns == columns) positions
                relevant =
                    if List.any (\found -> found.height > 1) same then
                        same
                    else
                        List.filter (\found -> found.y == row) same
            in
            case relevant of
                [] -> ( 0, columns )
                _ ->
                    ( List.foldl (\found left -> min found.x left) columns relevant
                    , List.foldl (\found right -> max (found.x + found.width) right) 0 relevant
                    )

        placed places =
            String.join ";"
                (List.concatMap
                    (\found ->
                        let
                            n =
                                String.fromInt found.columns
                            ( left, right ) =
                                bounds found.columns found.y
                            shift =
                                case page.mode of
                                    Using -> found.columns - left - right
                                    Editing -> 0
                        in
                        [ "--x" ++ n ++ ":" ++ String.fromInt (found.x + 1), "--y" ++ n ++ ":" ++ String.fromInt (found.y + 1), "--w" ++ n ++ ":" ++ String.fromInt found.width, "--h" ++ n ++ ":" ++ String.fromInt found.height, "--shift" ++ n ++ ":" ++ String.fromInt shift ]
                    )
                    places
                )

        rows columns =
            List.foldl
                (\( _, cell ) most ->
                    List.foldl
                        (\found deepest ->
                            if found.columns == columns then
                                max deepest (found.y + found.height)

                            else
                                deepest
                        )
                        most
                        (case cell of
                            Placed shown ->
                                shown.places

                            Asked shown ->
                                shown.places
                        )
                )
                1
                page.cells

        drawn ( key, cell ) =
            ( key
            , case cell of
                Asked shown ->
                    Html.div [ class "hs-cell", attribute "style" (placed shown.places), attribute "data-size" "card" ] [ shown.card ]

                Placed shown ->
                    Html.div [ class "hs-cell", attribute "style" (placed shown.places), attribute "data-size" (sized shown.size) ]
                        (shown.body
                            :: Html.span [ class "hs-live" ] shown.live
                            :: Maybe.withDefault []
                                (Maybe.map (\remove -> [ Html.button [ class "hs-remove", attribute "type" "button", attribute "aria-label" ("Remove " ++ remove.label), attribute "data-remove" key, tapped remove.onPress ] [ Html.text "✕" ] ])
                                    shown.remove
                                )
                        )
            )

        sized size =
            case size of
                Small ->
                    "small"

                Medium ->
                    "medium"

                Wide ->
                    "wide"

                Large ->
                    "large"
    in
    Html.section
        [ class "hs-page hs-widgets"
        , attribute "aria-label" ("Page " ++ String.fromInt (page.index + 1))
        , attribute "data-page" (String.fromInt page.index)
        , attribute "style"
            (String.join ";" (List.map (\columns ->
                let
                    ( left, right ) = bounds columns 0
                in
                "--first" ++ String.fromInt columns ++ ":" ++ String.fromInt (right - left)
            ) [ 4, 3, 2 ]))
        ]
        (page.prompt :: Html.Keyed.node "div"
            [ class
                (case page.mode of
                    Editing ->
                        "hs-grid hs-editing"

                    Using ->
                        "hs-grid"
                )
            , attribute "style" ("--rows4:" ++ String.fromInt (rows 4) ++ ";--rows3:" ++ String.fromInt (rows 3) ++ ";--rows2:" ++ String.fromInt (rows 2))
            ]
            (List.map drawn page.cells)
            :: Maybe.withDefault []
                (Maybe.map
                    (\adding ->
                        [ Html.div [ class "hs-adding" ]
                            (Html.span []
                                [ Html.text
                                    (case adding.room of
                                        HasRoom ->
                                            "Add a widget:"

                                        Full ->
                                            "This page is full: new widgets go to the next page."
                                    )
                                ]
                                :: List.map (\offer -> Html.button [ class "hs-chip", attribute "type" "button", attribute "data-add" offer.key, tapped offer.onPress ] [ Html.text ("+ " ++ offer.title) ]) adding.offers
                            )
                        ]
                    )
                    page.adding
                )
        )


dots : { current : Int, count : Int, onPick : Int -> msg } -> Html msg
dots strip =
    Html.nav [ class "hs-dots", attribute "aria-label" "Pages" ]
        (List.map
            (\index ->
                Html.button
                    [ class
                        (if index == strip.current then
                            "hs-dot hs-dot-current"

                         else
                            "hs-dot"
                        )
                    , attribute "type" "button"
                    , attribute "aria-label"
                        (if index == 0 then
                            "Page 1, the prompt"

                         else
                            "Page " ++ String.fromInt (index + 1) ++ ", widgets"
                        )
                    , attribute "aria-current"
                        (if index == strip.current then
                            "page"

                         else
                            "false"
                        )
                    , Html.Events.onClick (strip.onPick index)
                    ]
                    [ Html.span [] [] ]
            )
            (List.range 0 (strip.count - 1))
        )


glyph : String -> Html msg
glyph name =
    Html.node "x-icon" [ property "glyph" (Json.Encode.string name), class "hs-glyph", attribute "aria-hidden" "true" ] []


icon : Tile msg -> Html msg
icon tile =
    Html.button
        [ class
            ("hs-icon"
                ++ (case tile.here of
                        HereNow ->
                            " hs-here"

                        Elsewhere ->
                            ""
                   )
                ++ Maybe.withDefault "" (Maybe.map (\_ -> " hs-needs-ring") tile.needs)
            )
        , attribute "type" "button"
        , attribute "data-dock" tile.key
        , attribute "aria-label" (Maybe.withDefault tile.title (Maybe.map (\waiting -> tile.title ++ ", " ++ String.fromInt waiting ++ " need you") tile.needs))
        , Html.Events.onClick tile.onOpen
        ]
        [ Html.span [ class "hs-square" ] [ glyph tile.glyph ], Html.span [ class "hs-word" ] [ Html.text tile.title ] ]


dock : List (Tile msg) -> Html msg
dock tiles =
    Html.nav [ class "hs-dock", attribute "aria-label" "Dock" ]
        (List.map (\tile -> Html.div [ class "hs-dock-item" ] [ icon tile ]) tiles)


tray : { tiles : List (Tile msg), more : More, onMore : msg } -> List (Html msg)
tray shown =
    let
        trayed =
            if List.length shown.tiles > 4 then
                List.take 4 shown.tiles

            else
                shown.tiles

        tucked =
            List.drop (List.length trayed) shown.tiles
    in
    Html.nav [ class "hs-tray", attribute "aria-label" "Dock" ]
        (List.map icon trayed
            ++ (if List.isEmpty tucked then
                    []

                else
                    [ Html.button
                        [ class "hs-icon hs-more"
                        , attribute "type" "button"
                        , attribute "aria-label" "More apps"
                        , attribute "aria-expanded"
                            (case shown.more of
                                Shown ->
                                    "true"

                                Tucked ->
                                    "false"
                            )
                        , Html.Events.onClick shown.onMore
                        ]
                        [ Html.span [ class "hs-square" ] [ Html.span [ class "hs-more-dots" ] [ Html.text "•••" ] ], Html.span [ class "hs-word" ] [ Html.text "More" ] ]
                    ]
               )
        )
        :: (case ( shown.more, tucked ) of
                ( Shown, _ :: _ ) ->
                    [ Html.div [ class "hs-tucked", attribute "role" "menu", attribute "aria-label" "More apps" ]
                        (List.map (\tile -> Html.button [ class "hs-tucked-item", attribute "type" "button", attribute "role" "menuitem", Html.Events.onClick tile.onOpen ] [ glyph tile.glyph, Html.text tile.title ]) tucked)
                    ]

                _ ->
                    []
           )


switcher : { cards : List (Card msg), chosen : Int, home : Card msg, onSearch : msg } -> Html msg
switcher shown =
    let
        card classes each =
            Html.button [ class classes, attribute "type" "button", attribute "data-switch" each.key, Html.Events.onClick each.onPick ]
                [ Html.span [ class "hs-card-state" ] [ Html.text each.note ], Html.span [ class "hs-card-name" ] [ Html.text each.name ] ]
    in
    Html.div [ class "hs-switcher", attribute "role" "dialog", attribute "aria-label" "Switch apps" ]
        ([ Html.button [ class "hs-switcher-search", attribute "type" "button", Html.Events.onClick shown.onSearch ] [ Html.text "Search" ] ]
            ++ List.indexedMap
                (\index each ->
                    card
                    (if index == shown.chosen then
                        "hs-card hs-card-current"

                     else
                        "hs-card"
                    )
                    each
                )
                shown.cards
            ++ [ card "hs-card hs-card-home" shown.home ]
        )


appBar : { key : String, title : String, bar : Bar msg } -> Html msg
appBar drawn =
    let
        faces onPress adding people =
            if List.isEmpty people then
                []

            else
                [ Html.span [ class "hs-people", attribute "role" "group", attribute "aria-label" (String.join ", " (List.map (\shown -> (whose shown).name) people) ++ " here now") ]
                    (List.map
                        (\shown ->
                            Html.button
                                ([ class "hs-face-button", attribute "type" "button", attribute "aria-label" (whose shown).name ]
                                    ++ Maybe.withDefault [] (Maybe.map (\message -> [ Html.Events.onClick message ]) onPress)
                                )
                                [ drawFace Face24 shown ]
                        )
                        people
                        ++ [ adder Face24 adding ]
                    )
                ]

        step arrow named direction shown =
            Html.button
                (class "hs-bar-button hs-bar-step"
                    :: attribute "type" "button"
                    :: attribute "data-step" direction
                    :: Maybe.withDefault [ attribute "aria-label" named, attribute "disabled" "" ]
                        (Maybe.map (\action -> [ attribute "aria-label" (named ++ ": " ++ action.label), Html.Events.onClick action.onPress ]) shown)
                )
                [ Html.span [ attribute "aria-hidden" "true" ] [ Html.text arrow ] ]
    in
    case drawn.bar of
        HomeOnly bar ->
            Html.header [ class "hs-appbar", attribute "data-app" drawn.key ]
                [ Html.span [ class "hs-appbar-lead" ]
                    [ Html.button [ class "hs-bar-button hs-app-back", attribute "type" "button", attribute "aria-label" "Home", attribute "data-start-home" "", Html.Events.onClick bar.onHome ]
                        [ Html.node "x-icon" [ property "glyph" (Json.Encode.string "apps"), attribute "aria-hidden" "true" ] []
                        , Html.text "Home"
                        ]
                    ]
                , Html.h1 [ class "hs-appbar-title" ] [ Html.text drawn.title ]
                , Html.span [ class "hs-appbar-trail" ] (barWidgets bar.extras ++ [ searching bar.search ])
                ]

        Visited visited ->
            Html.header [ class "hs-appbar", attribute "data-app" drawn.key ]
                [ Html.span [ class "hs-appbar-lead" ] [ Html.span [ class "hs-appbar-host", attribute "data-host" "" ] [ Html.text visited.whose ] ]
                , Html.h1 [ class "hs-appbar-title" ] [ Html.text drawn.title ]
                , Html.span [ class "hs-appbar-trail" ] (faces Nothing (BringsAgent visited.onBring) visited.people ++ [ Html.button [ class "hs-share", attribute "type" "button", attribute "data-leave" "", tapped visited.onLeave ] [ Html.text "Leave" ] ])
                ]

        Owned bar ->
            Html.header [ class "hs-appbar", attribute "data-app" drawn.key ]
                [ Html.span [ class "hs-appbar-lead" ]
                    (Maybe.withDefault []
                        (Maybe.map (\back -> [ Html.button [ class "hs-bar-button hs-app-back", attribute "type" "button", Html.Events.onClick back ] [ glyph "arrow--left", Html.text "Back to chat" ] ]) bar.onBack)
                        ++ Maybe.withDefault [] (Maybe.map (\host -> [ Html.span [ class "hs-appbar-host", attribute "data-host" host ] [ Html.text host ] ]) bar.on)
                        ++ [ Html.button [ class "hs-bar-button", attribute "type" "button", attribute "aria-label" "Home", attribute "data-start-home" "", Html.Events.onClick bar.onHome ]
                                [ Html.node "x-icon" [ property "glyph" (Json.Encode.string "apps"), attribute "aria-hidden" "true" ] []
                                , Html.text "Home"
                                ]
                           , Html.button [ class "hs-bar-button", attribute "type" "button", attribute "aria-label" ("Switch apps (" ++ bar.switchKey ++ ")"), attribute "data-start-switch" "", Html.Events.onClick bar.onSwitch ] [ Html.text bar.switchKey ]
                           , Html.span [ class "hs-bar-steps" ] [ step "‹" "Back" "back" bar.history.back, step "›" "Forward" "forward" bar.history.forward ]
                           ]
                    )
                , Html.h1 [ class "hs-appbar-title" ] [ Html.text drawn.title ]
                , Html.span [ class "hs-appbar-trail" ]
                    (Maybe.withDefault []
                        (Maybe.map
                            (\share ->
                                faces (Just share.onShare) (AddsAgent share.onAdd) share.people
                                    ++ [ Html.button [ class "hs-share", attribute "type" "button", attribute "data-share" "", tapped share.onShare ] [ glyph "share", Html.text "Share" ] ]
                            )
                            bar.share
                        )
                        ++ barWidgets bar.extras
                        ++ searching bar.search
                        :: Maybe.withDefault []
                            (Maybe.map
                                (\working ->
                                    [ Html.button
                                        [ class "hs-appbar-live"
                                        , attribute "type" "button"
                                        , attribute "aria-expanded"
                                            (case working.agents of
                                                Shown ->
                                                    "true"

                                                Tucked ->
                                                    "false"
                                            )
                                        , Html.Events.onClick working.onAgents
                                        ]
                                        [ Html.span [ class "hs-blue-dot" ] [], Html.text working.label ]
                                    ]
                                )
                                bar.working
                            )
                    )
                ]


app : { banner : Maybe (Html msg), history : { back : Maybe (Action msg), forward : Maybe (Action msg) }, body : Body msg } -> Html msg
app shown =
    Html.Keyed.node "div"
        [ class "hs-app"
        , Html.Events.preventDefaultOn "mouseup"
            (Json.Decode.andThen
                (\button ->
                    Maybe.withDefault (Json.Decode.fail "no step that way")
                        (Maybe.map (\action -> Json.Decode.succeed ( action.onPress, True ))
                            (case button of
                                3 ->
                                    shown.history.back

                                4 ->
                                    shown.history.forward

                                _ ->
                                    Nothing
                            )
                        )
                )
                (Json.Decode.field "button" Json.Decode.int)
            )
        ]
        (Maybe.withDefault [] (Maybe.map (\action -> [ ( "step", Html.button [ class "hs-app-step", attribute "type" "button", attribute "data-step" "back", attribute "aria-label" ("Back: " ++ action.label), Html.Events.onClick action.onPress ] [ Html.text ("‹ " ++ action.label) ] ) ]) shown.history.back)
            ++ Maybe.withDefault [] (Maybe.map (\strip -> [ ( "banner", strip ) ]) shown.banner)
            ++ (case shown.body of
                    Slot surface ->
                        [ ( "slot", Html.node "x-slot" [ attribute "surface" surface, class "wb-slot hs-app-slot" ] [] ) ]

                    Drawn drawn ->
                        [ ( "body", Html.div [ class "hs-app-body" ] drawn ) ]
               )
        )


indicator : { label : String, onTap : msg, onHold : msg } -> Html msg
indicator button =
    Html.button
        [ class "hs-indicator"
        , attribute "type" "button"
        , attribute "data-hold" ""
        , attribute "aria-label" button.label
        , Html.Events.onClick button.onTap
        , Html.Events.on "hold" (Json.Decode.succeed button.onHold)
        ]
        [ Html.span [] [] ]


sheet : { label : String, heading : String, close : msg, body : List (Html msg), presses : List (Press msg) } -> Html msg
sheet shown =
    let
        press each =
            Html.button
                [ class
                    (case each.weight of
                        Lead ->
                            "hs-primary"

                        Plain ->
                            "hs-secondary"

                        Light ->
                            "hs-ghost"

                        Risky ->
                            "hs-ghost hs-risky"

                        Outlined ->
                            "hs-press hs-press-bordered"

                        Destroys ->
                            "hs-press hs-press-destroying"
                    )
                , attribute "type" "button"
                , attribute "data-press" each.label
                , tapped each.onPress
                ]
                [ Html.text each.label ]
    in
    Html.div
        [ class "hs-sheet-layer"
        , attribute "data-sheet" ""
        , Html.Events.custom "keydown"
            (Json.Decode.andThen
                (\key ->
                    case key of
                        "Escape" ->
                            Json.Decode.succeed { message = shown.close, stopPropagation = True, preventDefault = True }

                        _ ->
                            Json.Decode.fail key
                )
                (Json.Decode.field "key" Json.Decode.string)
            )
        ]
        [ Html.div [ class "hs-sheet-scrim", attribute "aria-hidden" "true", tapped shown.close ] []
        , Html.section [ class "hs-sheet", id "hs-sheet", attribute "tabindex" "-1", attribute "role" "dialog", attribute "aria-modal" "true", attribute "aria-label" shown.heading ]
            [ Html.span [ class "hs-sheet-handle", attribute "aria-hidden" "true" ] []
            , Html.p [ class "hs-sheet-label" ] [ word Asking shown.label ]
            , Html.h2 [ class "hs-sheet-heading" ] [ Html.text shown.heading ]
            , Html.button [ class "hs-sheet-close", attribute "type" "button", attribute "aria-label" "Close", tapped shown.close ] [ glyph "close" ]
            , Html.div [ class "hs-sheet-body" ] shown.body
            , Html.div [ class "hs-sheet-actions" ] (List.map press shown.presses)
            ]
        ]


widgetSheet : { heading : String, close : msg, body : List (Html msg) } -> Html msg
widgetSheet shown =
    blocksLayer shown.heading shown.close (Html.h2 [ class "hs-sheet-heading" ] [ Html.text shown.heading ] :: shown.body)


tabbedSheet : { tabs : Tabs msg, close : msg, body : List (Html msg) } -> Html msg
tabbedSheet shown =
    let
        tab picked each =
            Html.button
                [ attribute "type" "button"
                , attribute "role" "tab"
                , attribute "aria-selected" picked
                , attribute "data-tab" each.label
                , tapped each.onPick
                ]
                [ Html.text each.label ]
    in
    blocksLayer shown.tabs.label
        shown.close
        (Html.div [ class "hs-tabs", attribute "role" "tablist", attribute "aria-label" shown.tabs.label ]
            (List.map (tab "false") shown.tabs.before ++ tab "true" shown.tabs.picked :: List.map (tab "false") shown.tabs.after)
            :: shown.body
        )


blocksLayer : String -> msg -> List (Html msg) -> Html msg
blocksLayer label close inside =
    Html.div
        [ class "hs-sheet-layer"
        , attribute "data-sheet" ""
        , Html.Events.custom "keydown"
            (Json.Decode.andThen
                (\key ->
                    case key of
                        "Escape" ->
                            Json.Decode.succeed { message = close, stopPropagation = True, preventDefault = True }

                        _ ->
                            Json.Decode.fail key
                )
                (Json.Decode.field "key" Json.Decode.string)
            )
        ]
        [ Html.div [ class "hs-sheet-scrim", attribute "aria-hidden" "true", tapped close ] []
        , Html.section [ class "hs-sheet hs-sheet-blocks", id "hs-sheet", attribute "tabindex" "-1", attribute "role" "dialog", attribute "aria-modal" "true", attribute "aria-label" label ]
            (Html.span [ class "hs-sheet-handle", attribute "aria-hidden" "true" ] []
                :: Html.button [ class "hs-sheet-close", attribute "type" "button", attribute "aria-label" "Close", tapped close ] [ glyph "close" ]
                :: inside
            )
        ]


blocks : String -> List (Html msg) -> Html msg
blocks heading body =
    Html.div [ class "hs-sheet-blocks" ] (Html.h2 [ class "hs-sheet-heading" ] [ Html.text heading ] :: body)


pressed : String -> Press msg -> Html msg
pressed size each =
    Html.button
        [ class
            ("hs-press "
                ++ size
                ++ (case each.weight of
                        Lead ->
                            " hs-press-lead"

                        Plain ->
                            " hs-press-plain"

                        Light ->
                            " hs-press-quiet"

                        Risky ->
                            " hs-press-risky"

                        Outlined ->
                            " hs-press-bordered"

                        Destroys ->
                            " hs-press-destroying"
                   )
            )
        , attribute "type" "button"
        , attribute "data-press" each.label
        , tapped each.onPress
        ]
        [ Html.text each.label ]


actions : List (Press msg) -> Html msg
actions all =
    Html.div [ class "hs-presses hs-actions" ] (List.map (pressed "hs-press-medium") all)


presses : List (Press msg) -> Html msg
presses all =
    Html.div [ class "hs-presses" ] (List.map (pressed "hs-press-medium") all)


section : String -> List (Html msg) -> Html msg
section title body =
    Html.div [ class "hs-sec" ] (Html.h3 [ class "hs-sec-title" ] [ Html.text title ] :: body)


listing : List (Line msg) -> Html msg
listing lines =
    let
        switched option =
            case option of
                Choosable offered ->
                    Html.button [ attribute "type" "button", attribute "role" "radio", attribute "aria-checked" "false", tapped offered.onPick ] [ Html.text offered.label ]

                Unavailable label ->
                    Html.button [ attribute "type" "button", attribute "role" "radio", attribute "aria-checked" "false", attribute "disabled" "" ] [ Html.text label ]

        texts title detail =
            Html.span [ class "hs-row-text" ]
                (Html.span [] [ Html.text title ]
                    :: (if String.isEmpty detail then
                            []

                        else
                            [ Html.small [] [ Html.text detail ] ]
                       )
                )

        acts all =
            if List.isEmpty all then
                []

            else
                [ Html.span [ class "hs-row-acts" ] (List.map (pressed "hs-press-small") all) ]
    in
    Html.div [ class "hs-list" ]
        (List.map
            (\line ->
                case line of
                    Lined row ->
                        Html.div [ class "hs-row", attribute "data-row" row.title ]
                            ((case row.leader of
                                Faced name ->
                                    [ face name ]

                                Personed someone ->
                                    [ person Face24 someone ]

                                Pictured shown ->
                                    [ drawFace Face24 shown ]

                                Glyphed name ->
                                    [ glyph name ]

                                Unled ->
                                    []
                             )
                                ++ texts row.title row.detail
                                :: acts row.presses
                            )

                    Confirm asked ->
                        Html.div [ class "hs-row hs-row-confirm", attribute "data-row" asked.question ] (texts asked.question asked.detail :: acts asked.presses)

                    Coded row ->
                        Html.div [ class "hs-row", attribute "data-row" row.title ]
                            [ Html.span [ class "hs-row-text" ] [ Html.span [] [ Html.text row.title ], Html.code [] [ Html.text row.code ] ] ]

                    Switched row ->
                        Html.div [ class "hs-row hs-row-ruled", attribute "data-row" row.title ]
                            [ texts row.title row.detail
                            , Html.span [ class "hs-row-acts" ]
                                [ Html.div [ class "hs-cs", attribute "role" "radiogroup", attribute "aria-label" row.label ]
                                    (List.map switched row.before
                                        ++ Html.button [ attribute "type" "button", attribute "role" "radio", attribute "aria-checked" "true", tapped row.picked.onPick ] [ Html.text row.picked.label ]
                                        :: List.map switched row.after
                                    )
                                ]
                            ]

                    Entered row ->
                        Html.div [ class "hs-row hs-row-ruled", attribute "data-row" row.title ]
                            [ texts row.title row.detail
                            , Html.span [ class "hs-row-acts" ]
                                [ Html.input
                                    [ class "hs-field-input hs-field-mono hs-field-small"
                                    , attribute "type" "text"
                                    , attribute "aria-label" row.label
                                    , attribute "placeholder" row.placeholder
                                    , property "value" (Json.Encode.string row.value)
                                    , Html.Events.onInput row.onInput
                                    ]
                                    []
                                ]
                            ]
            )
            lines
        )


fact : { glyph : String, hue : Hue, title : String, detail : String, cautions : List String, presses : List (Press msg) } -> Html msg
fact shown =
    Html.div [ class "hs-fact" ]
        ([ Html.node "x-icon"
            [ property "glyph" (Json.Encode.string shown.glyph)
            , class
                (case shown.hue of
                    Ink ->
                        "hs-glyph"

                    Amber ->
                        "hs-glyph hs-amber"
                )
            , attribute "aria-hidden" "true"
            ]
            []
        , Html.span [ class "hs-fact-text" ]
            (Html.span [] [ Html.text shown.title ]
                :: Html.small [] [ Html.text shown.detail ]
                :: List.map (\warned -> Html.small [ class "hs-amber" ] [ Html.text warned ]) shown.cautions
            )
        ]
            ++ List.map (pressed "hs-press-small") shown.presses
        )


flagged : { words : String, presses : List (Press msg) } -> Html msg
flagged shown =
    Html.p [ class "hs-flagged" ]
        [ Html.node "x-icon" [ property "glyph" (Json.Encode.string "warning--filled"), class "hs-glyph hs-amber", attribute "aria-hidden" "true" ] []
        , Html.span []
            (Html.text shown.words
                :: List.concatMap (\each -> [ Html.text " ", Html.button [ class "hs-obstacle-link", attribute "type" "button", attribute "data-press" each.label, tapped each.onPress ] [ Html.text each.label ] ]) shown.presses
            )
        ]


obstacle : { title : String, text : String, presses : List (Press msg) } -> Html msg
obstacle shown =
    let
        ( links, buttons ) =
            List.partition (\each -> each.weight == Light) shown.presses

        phrased words =
            List.indexedMap
                (\at piece ->
                    if modBy 2 at == 1 then
                        Html.code [ class "hs-mono" ] [ Html.text piece ]

                    else
                        Html.text piece
                )
                (String.split "`" words)

        linked =
            List.concatMap (\each -> [ Html.text " ", Html.button [ class "hs-obstacle-link", attribute "type" "button", attribute "data-press" each.label, tapped each.onPress ] [ Html.text each.label ] ]) links

        paragraphs =
            case String.split "\n\n" shown.text of
                [] ->
                    [ Html.p [] (Html.b [] [ Html.text shown.title ] :: linked) ]

                [ only ] ->
                    [ Html.p [] (Html.b [] [ Html.text shown.title ] :: Html.text " " :: phrased only ++ linked) ]

                opening :: rest ->
                    Html.p [] (Html.b [] [ Html.text shown.title ] :: Html.text " " :: phrased opening)
                        :: List.indexedMap
                            (\at written ->
                                Html.p []
                                    (phrased written
                                        ++ (if at == List.length rest - 1 then
                                                linked

                                            else
                                                []
                                           )
                                    )
                            )
                            rest
    in
    Html.div [ class "hs-obstacle" ]
        [ Html.node "x-icon" [ property "glyph" (Json.Encode.string "warning--filled"), class "hs-glyph hs-amber", attribute "aria-hidden" "true" ] []
        , Html.div [ class "hs-obstacle-text" ]
            (paragraphs
                ++ (if List.isEmpty buttons then
                        []

                    else
                        [ presses buttons ]
                   )
            )
        ]


{-| The mark that leads a way to sign in: a provider's own, or the lock of a company's sign-in.
-}
type Brand
    = GitHubBrand
    | GoogleBrand
    | AppleBrand
    | MicrosoftBrand
    | WorkBrand


{-| Whether a group of ways has a label above it.
-}
type Titled
    = Untitled
    | Titled String


brandMark : Brand -> Html msg
brandMark brand =
    let
        drawn viewBox paths =
            VirtualDom.nodeNS "http://www.w3.org/2000/svg"
                "svg"
                [ VirtualDom.attribute "class" "hs-way-mark", VirtualDom.attribute "viewBox" viewBox, VirtualDom.attribute "aria-hidden" "true" ]
                (List.map
                    (\( fill, d ) ->
                        VirtualDom.nodeNS "http://www.w3.org/2000/svg"
                            "path"
                            (VirtualDom.attribute "d" d
                                :: (case fill of
                                        "" ->
                                            []

                                        ink ->
                                            [ VirtualDom.attribute "fill" ink ]
                                   )
                            )
                            []
                    )
                    paths
                )
    in
    case brand of
        GitHubBrand ->
            drawn "0 0 32 32" [ ( "", "M16,2a14,14,0,0,0-4.43,27.28c.7.13,1-.3,1-.67s0-1.21,0-2.38c-3.89.84-4.71-1.88-4.71-1.88A3.71,3.71,0,0,0,6.24,22.3c-1.27-.86.1-.85.1-.85A2.94,2.94,0,0,1,8.48,22.9a3,3,0,0,0,4.08,1.16,2.93,2.93,0,0,1,.88-1.87c-3.1-.36-6.37-1.56-6.37-6.92a5.4,5.4,0,0,1,1.44-3.76,5,5,0,0,1,.14-3.7s1.17-.38,3.85,1.43a13.3,13.3,0,0,1,7,0c2.67-1.81,3.84-1.43,3.84-1.43a5,5,0,0,1,.14,3.7,5.4,5.4,0,0,1,1.44,3.76c0,5.38-3.27,6.56-6.39,6.91a3.33,3.33,0,0,1,.95,2.59c0,1.87,0,3.38,0,3.84s.25.81,1,.67A14,14,0,0,0,16,2Z" ) ]

        GoogleBrand ->
            drawn "0 0 24 24"
                [ ( "#4285F4", "M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z" )
                , ( "#34A853", "M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z" )
                , ( "#FBBC05", "M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.07H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.93l3.66-2.84z" )
                , ( "#EA4335", "M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.07l3.66 2.84c.87-2.6 3.3-4.53 6.16-4.53z" )
                ]

        AppleBrand ->
            drawn "0 0 24 24" [ ( "", "M12.152 6.896c-.948 0-2.415-1.078-3.96-1.04-2.04.027-3.91 1.183-4.961 3.014-2.117 3.675-.546 9.103 1.519 12.09 1.013 1.454 2.208 3.09 3.792 3.039 1.52-.065 2.09-.987 3.935-.987 1.831 0 2.35.987 3.96.948 1.637-.026 2.676-1.48 3.676-2.948 1.156-1.688 1.636-3.325 1.662-3.415-.039-.013-3.182-1.221-3.22-4.857-.026-3.04 2.48-4.494 2.597-4.559-1.429-2.09-3.623-2.324-4.39-2.376-2-.156-3.675 1.09-4.61 1.09zM15.53 3.83c.843-1.012 1.4-2.427 1.245-3.83-1.207.052-2.662.805-3.532 1.818-.78.896-1.454 2.338-1.273 3.714 1.338.104 2.715-.688 3.559-1.701" ) ]

        MicrosoftBrand ->
            drawn "0 0 21 21" [ ( "#f25022", "M1 1h9v9H1z" ), ( "#7fba00", "M11 1h9v9h-9z" ), ( "#00a4ef", "M1 11h9v9H1z" ), ( "#ffb900", "M11 11h9v9h-9z" ) ]

        WorkBrand ->
            drawn "0 0 32 32" [ ( "", "M24,14H22V8A6,6,0,0,0,10,8v6H8a2,2,0,0,0-2,2V28a2,2,0,0,0,2,2H24a2,2,0,0,0,2-2V16A2,2,0,0,0,24,14ZM12,8a4,4,0,0,1,8,0v6H12ZM24,28H8V16H24Z" ) ]


ways : { title : Titled, ways : List { brand : Brand, label : String, onPress : msg } } -> Html msg
ways shown =
    let
        buttons =
            Html.div [ class "hs-ways" ]
                (List.map
                    (\way -> Html.button [ class "hs-press hs-press-medium hs-press-bordered hs-way", attribute "type" "button", attribute "data-press" way.label, tapped way.onPress ] [ brandMark way.brand, Html.text way.label ])
                    shown.ways
                )
    in
    case shown.title of
        Untitled ->
            buttons

        Titled title ->
            Html.div [ class "hs-entry" ] [ Html.span [ class "hs-entry-label" ] [ Html.text title ], buttons ]


oneTimeCode : { code : String, helper : String } -> Html msg
oneTimeCode shown =
    Html.div [ class "hs-code" ]
        [ Html.span [ class "hs-scan-code", attribute "data-code" "" ] [ Html.text shown.code ]
        , Html.span [ class "hs-helper" ] [ Html.text shown.helper ]
        ]


scan : { image : String, label : String, code : String, helper : String, presses : List (Press msg) } -> Html msg
scan shown =
    Html.div [ class "hs-scan" ]
        [ Html.span [ class "hs-scan-image" ] [ Html.img [ Html.Attributes.src shown.image, Html.Attributes.alt ("QR code for " ++ shown.code) ] [] ]
        , Html.span [ class "hs-scan-text" ]
            (Html.span [] [ Html.text shown.label ]
                :: Html.span [ class "hs-scan-code", attribute "data-code" "" ] [ Html.text shown.code ]
                :: Html.span [ class "hs-helper" ] [ Html.text shown.helper ]
                :: List.map (\each -> Html.span [] [ pressed "hs-press-small" each ]) shown.presses
            )
        ]


entry : { label : String, helper : String, text : String, onInput : String -> msg, onSubmit : String -> msg, slot : String } -> Html msg
entry line =
    Html.label [ class "hs-entry" ]
        (Html.span [ class "hs-entry-label" ] [ Html.text line.label ]
            :: Html.input
            [ class "hs-entry-input"
            , id line.slot
            , attribute "type" "text"
            , attribute "autocomplete" "name"
            , property "value" (Json.Encode.string line.text)
            , Html.Events.onInput line.onInput
            , Html.Events.on "keydown"
                (Json.Decode.field "key" Json.Decode.string
                    |> Json.Decode.andThen
                        (\key ->
                            case key of
                                "Enter" ->
                                    Json.Decode.map line.onSubmit (Json.Decode.at [ "target", "value" ] Json.Decode.string)

                                _ ->
                                    Json.Decode.fail key
                        )
                )
            ]
            []
            :: (if String.isEmpty line.helper then
                    []

                else
                    [ Html.span [ class "hs-helper" ] [ Html.text line.helper ] ]
               )
        )


{-| An option of a sheet's choice as drawn: the picked one, or another.
-}
type Offering msg
    = Picked { label : String, onPick : msg }
    | Other (Choice msg)


labelOf : Offering msg -> String
labelOf option =
    case option of
        Picked picked ->
            picked.label

        Other (Choosable offered) ->
            offered.label

        Other (Unavailable label) ->
            label


checked : Offering msg -> Html.Attribute msg
checked option =
    case option of
        Picked _ ->
            attribute "aria-checked" "true"

        Other _ ->
            attribute "aria-checked" "false"


pressing : Offering msg -> List (Html.Attribute msg)
pressing option =
    case option of
        Picked picked ->
            [ tapped picked.onPick ]

        Other (Choosable offered) ->
            [ tapped offered.onPick ]

        Other (Unavailable _) ->
            [ attribute "disabled" "" ]


segmented : String -> String -> List (Offering msg) -> Html msg
segmented kind label offered =
    Html.div [ class kind, attribute "role" "radiogroup", attribute "aria-label" label ]
        (List.map
            (\option -> Html.button ([ attribute "type" "button", attribute "role" "radio", checked option, attribute "data-pick" (labelOf option) ] ++ pressing option) [ Html.text (labelOf option) ])
            offered
        )


choice : { chooser : Chooser, label : String, before : List (Choice msg), picked : { label : String, onPick : msg }, after : List (Choice msg), helper : String } -> Html msg
choice shown =
    let
        choices =
            List.map Other shown.before ++ Picked shown.picked :: List.map Other shown.after

        group kind body =
            Html.div [ class kind, attribute "role" "radiogroup", attribute "aria-label" shown.label ] body

        control =
            case shown.chooser of
                Switcher ->
                    segmented "hs-cs" shown.label choices

                Radios ->
                    group "hs-radios"
                        (List.map
                            (\option ->
                                Html.button ([ class "hs-radio", attribute "type" "button", attribute "role" "radio", checked option, attribute "data-pick" (labelOf option) ] ++ pressing option)
                                    [ Html.span [ class "hs-radio-dot", attribute "aria-hidden" "true" ] [], Html.text (labelOf option) ]
                            )
                            choices
                        )

                Dropdown ->
                    Html.span [ class "hs-select-wrap" ]
                        [ Html.select
                            [ class "hs-select"
                            , attribute "aria-label" shown.label
                            , Html.Events.on "change"
                                (Json.Decode.at [ "target", "selectedIndex" ] Json.Decode.int
                                    |> Json.Decode.andThen
                                        (\index ->
                                            case List.head (List.drop index choices) of
                                                Just (Picked picked) ->
                                                    Json.Decode.succeed picked.onPick

                                                Just (Other (Choosable offered)) ->
                                                    Json.Decode.succeed offered.onPick

                                                _ ->
                                                    Json.Decode.fail "not an option to pick"
                                        )
                                )
                            ]
                            (List.map
                                (\option ->
                                    Html.option
                                        (case option of
                                            Picked _ ->
                                                [ Html.Attributes.selected True ]

                                            Other (Choosable _) ->
                                                [ Html.Attributes.selected False ]

                                            Other (Unavailable _) ->
                                                [ Html.Attributes.selected False, Html.Attributes.disabled True ]
                                        )
                                        [ Html.text (labelOf option) ]
                                )
                                choices
                            )
                        , glyph "chevron--down"
                        ]
    in
    Html.div [ class "hs-choice" ]
        (Html.span [ class "hs-choice-label" ] [ Html.text shown.label ]
            :: control
            :: (if String.isEmpty shown.helper then
                    []

                else
                    [ Html.span [ class "hs-helper" ] [ Html.text shown.helper ] ]
               )
        )


options : { label : String, before : List (Option msg), picked : Option msg, after : List (Option msg) } -> Html msg
options shown =
    let
        drawn state option =
            Html.button [ class "hs-radio", attribute "type" "button", attribute "role" "radio", attribute "aria-checked" state, attribute "data-pick" option.label, tapped option.onPick ]
                [ Html.span [ class "hs-radio-dot", attribute "aria-hidden" "true" ] []
                , Html.span [ class "hs-row-text" ] [ Html.span [] [ Html.text option.label ], Html.small [] [ Html.text option.detail ] ]
                ]
    in
    Html.div [ class "hs-choice" ]
        [ Html.span [ class "hs-choice-label" ] [ Html.text shown.label ]
        , Html.div [ class "hs-radios hs-radios-stacked", attribute "role" "radiogroup", attribute "aria-label" shown.label ]
            (List.map (drawn "false") shown.before ++ drawn "true" shown.picked :: List.map (drawn "false") shown.after)
        ]


pair : Html msg -> Html msg -> Html msg
pair wide narrow =
    Html.div [ class "hs-pair" ] [ wide, narrow ]


settled : { label : String, words : String, helper : String } -> Html msg
settled shown =
    Html.div [ class "hs-choice" ]
        [ Html.span [ class "hs-choice-label" ] [ Html.text shown.label ]
        , Html.input [ class "hs-entry-input", attribute "type" "text", attribute "readonly" "", attribute "aria-label" shown.label, property "value" (Json.Encode.string shown.words) ] []
        , Html.span [ class "hs-helper" ] [ Html.text shown.helper ]
        ]


linkField : { label : String, link : String } -> Html msg
linkField shown =
    Html.div [ class "hs-link", attribute "role" "group", attribute "aria-label" shown.label ]
        [ Html.input [ class "hs-link-text", attribute "type" "text", attribute "readonly" "", attribute "aria-label" shown.label, property "value" (Json.Encode.string shown.link) ] []
        , Html.button [ class "hs-press hs-press-lead hs-link-copy", attribute "type" "button", attribute "data-copy" shown.link ]
            [ glyph "copy", Html.span [ class "hs-copy-word" ] [ Html.text "Copy" ], Html.span [ class "hs-copied-word" ] [ Html.text "Copied" ] ]
        ]


hereNow : List { face : Face, words : String } -> Html msg
hereNow present =
    Html.div [ class "hs-here-now" ]
        (List.map
            (\each ->
                Html.span []
                    [ drawFace Face24 each.face
                    , Html.text each.words
                    ]
            )
            present
        )


caution : Caution -> String -> Html msg
caution kind words =
    Html.p
        [ class
            (case kind of
                Lasting ->
                    "hs-caution hs-caution-lasting"

                Passing ->
                    "hs-caution hs-caution-passing"
            )
        ]
        [ Html.span [ class "hs-caution-mark", attribute "aria-hidden" "true" ] [], Html.text words ]


command : String -> Html msg
command text =
    case String.lines (String.trim text) of
        (_ :: _ :: _) as lines ->
            Html.div [ class "hs-command-fold" ]
                [ Html.pre [ class "hs-command" ] [ Html.text (String.trim text) ]
                , Html.node "details"
                    [ class "hs-command-more" ]
                    [ Html.node "summary"
                        []
                        [ Html.span [ class "hs-when-shut" ] [ Html.text ("Show all " ++ String.fromInt (List.length lines) ++ " lines") ]
                        , Html.span [ class "hs-when-open" ] [ Html.text "Show the first line only" ]
                        ]
                    ]
                ]

        _ ->
            Html.pre [ class "hs-command" ] [ Html.text (String.trim text) ]


disclosed : { shut : String, open : String } -> String -> Html msg
disclosed labels text =
    Html.node "details"
        [ class "hs-command-more hs-disclosed" ]
        [ Html.node "summary"
            []
            [ Html.span [ class "hs-when-shut" ] [ Html.text labels.shut ]
            , Html.span [ class "hs-when-open" ] [ Html.text labels.open ]
            ]
        , Html.pre [ class "hs-command" ] [ Html.text (String.trim text) ]
        ]


lede : String -> Html msg
lede text =
    Html.p [ class "hs-sheet-lede" ] [ Html.text text ]


paragraph : List Phrase -> Html msg
paragraph phrases =
    Html.p [ class "hs-sheet-said" ]
        (List.map
            (\phrase ->
                case phrase of
                    Prose words ->
                        Html.text words

                    Mono code ->
                        Html.code [ class "hs-mono" ] [ Html.text code ]
            )
            phrases
        )


field : { slot : String, label : String, kind : FieldKind, value : String, placeholder : String, under : Under, onInput : String -> msg } -> Html msg
field shown =
    Html.label
        [ class
            (case shown.under of
                Invalid _ ->
                    "hs-field hs-field-bad"

                _ ->
                    "hs-field"
            )
        ]
        (Html.span [ class "hs-field-label" ] [ Html.text shown.label ]
            :: Html.input
                ([ id shown.slot
                 , class
                    (case shown.kind of
                        NameField ->
                            "hs-field-input"

                        CodeField ->
                            "hs-field-input hs-field-code"

                        EmailField ->
                            "hs-field-input"
                    )
                 , attribute "placeholder" shown.placeholder
                 , property "value" (Json.Encode.string shown.value)
                 , Html.Events.onInput shown.onInput
                 ]
                    ++ (case shown.kind of
                            NameField ->
                                [ attribute "type" "text", attribute "autocomplete" "off" ]

                            CodeField ->
                                [ attribute "type" "text", attribute "autocomplete" "one-time-code", attribute "autocapitalize" "characters", attribute "spellcheck" "false" ]

                            EmailField ->
                                [ attribute "type" "email", attribute "autocomplete" "email", attribute "autocapitalize" "off", attribute "spellcheck" "false" ]
                       )
                    ++ (case shown.under of
                            Invalid _ ->
                                [ attribute "aria-invalid" "true" ]

                            _ ->
                                []
                       )
                )
                []
            :: (case shown.under of
                    Unsaid ->
                        []

                    Helped words ->
                        [ Html.span [ class "hs-helper" ] [ Html.text words ] ]

                    Invalid why ->
                        [ Html.span [ class "hs-field-error", attribute "role" "alert" ] [ Html.node "x-icon" [ property "glyph" (Json.Encode.string "error--filled"), class "hs-glyph", attribute "aria-hidden" "true" ] [], Html.span [] [ Html.text why ] ] ]
               )
        )


submitted : Submit msg -> Html msg
submitted button =
    Html.button
        ([ id button.slot
         , class
            (case button.weight of
                Lead ->
                    "hs-press hs-press-whole hs-press-lead"

                Outlined ->
                    "hs-press hs-press-whole hs-press-bordered"

                Light ->
                    "hs-press hs-press-whole hs-press-quiet"

                Risky ->
                    "hs-press hs-press-whole hs-press-risky"

                Destroys ->
                    "hs-press hs-press-whole hs-press-destroying"

                Plain ->
                    "hs-press hs-press-whole hs-press-plain"
            )
         , attribute "type" "button"
         , attribute "data-press" button.label
         ]
            ++ (case button.readiness of
                    Ready ->
                        [ tapped button.onPress ]

                    Answering ->
                        [ attribute "disabled" "", attribute "aria-busy" "true" ]

                    Unfilled ->
                        [ attribute "disabled" "" ]
               )
        )
        [ Html.text button.label ]


phoneCard : { label : String, heading : String, body : List (Html msg), submit : Submit msg } -> Html msg
phoneCard shown =
    Html.div [ class "hs-phone-page" ]
        [ Html.section [ class "hs-phone-card", attribute "aria-label" shown.heading ]
            (Html.div [] [ Html.p [ class "hs-phone-label" ] [ Html.text shown.label ], Html.h2 [] [ Html.text shown.heading ] ]
                :: shown.body
                ++ [ submitted shown.submit ]
            )
        ]


guestPage : GuestPage msg -> Html msg
guestPage page =
    Html.div [ class "hs-guest-page" ]
        [ Html.span [ class "hs-guest-mark", attribute "aria-hidden" "true" ] [ Html.text "TeaIDE" ]
        , case page of
            Invitation invited ->
                Html.section [ class "hs-guest-card", attribute "aria-label" invited.label, attribute "data-join" "" ]
                    [ Html.div []
                        [ Html.p [ class "hs-guest-label" ] [ Html.text invited.label ]
                        , Html.h2 [] [ Html.text invited.heading ]
                        , Html.p [ class "hs-guest-context" ] [ glyph "branch", Html.span [] [ Html.text invited.context ] ]
                        ]
                    , Html.p [] [ Html.text invited.said ]
                    , Html.label [ class "hs-field" ]
                        [ Html.span [ class "hs-field-label" ] [ Html.text "Your name" ]
                        , Html.input [ class "hs-field-input", attribute "type" "text", attribute "readonly" "", attribute "data-guest-name" "", property "value" (Json.Encode.string invited.name) ] []
                        , Html.span [ class "hs-helper" ] [ Html.text invited.nameHelper ]
                        ]
                    , submitted invited.join
                    , Html.p [ class "hs-helper" ] [ Html.text invited.until ]
                    ]

            Told told ->
                Html.section [ class "hs-guest-card", attribute "aria-label" told.heading, attribute "data-ended" "" ]
                    [ Html.div [] [ Html.h2 [] [ Html.text told.heading ] ]
                    , Html.p [] [ Html.text told.said ]
                    ]
        ]


phoneScreen : { heading : String, said : List String, body : List (Html msg), submit : Submit msg } -> Html msg
phoneScreen shown =
    Html.section [ class "hs-phone-screen", attribute "aria-label" shown.heading ]
        (Html.h2 [] [ Html.text shown.heading ]
            :: List.map (\words -> Html.p [] [ Html.text words ]) shown.said
            ++ shown.body
            ++ [ submitted shown.submit ]
        )


phonePage : { label : String, placing : Placing, body : List (Html msg) } -> Html msg
phonePage shown =
    Html.section
        [ class
            (case shown.placing of
                FromTop ->
                    "hs-phone-screen hs-phone-web"

                InMiddle ->
                    "hs-phone-screen hs-phone-web hs-phone-mid"
            )
        , attribute "aria-label" shown.label
        ]
        shown.body


pageTitle : Overline -> String -> Html msg
pageTitle over heading =
    case over of
        Bare ->
            Html.h2 [] [ Html.text heading ]

        Online words ->
            Html.div [] [ Html.p [ class "hs-phone-label" ] [ Html.span [ class "hs-online" ] [ Html.text words ] ], Html.h2 [] [ Html.text heading ] ]


said : String -> Html msg
said words =
    Html.p [] [ Html.text words ]


live : String -> Html msg
live words =
    Html.div [ class "hs-live", attribute "role" "status" ] [ Html.span [ class "ch-spin", attribute "aria-hidden" "true" ] [], Html.span [] [ Html.text words ] ]


informed : { lead : String, said : String } -> Html msg
informed shown =
    Html.div [ class "hs-obstacle hs-informed" ]
        [ Html.node "x-icon" [ property "glyph" (Json.Encode.string "information--filled/20"), class "hs-glyph", attribute "aria-hidden" "true" ] []
        , Html.div [ class "hs-obstacle-text" ] [ Html.p [] [ Html.b [] [ Html.text shown.lead ], Html.text (" " ++ shown.said) ] ]
        ]


signIn : { slot : String, brand : Brand, label : String, onPress : msg } -> Html msg
signIn way =
    Html.button [ id way.slot, class "hs-press hs-press-whole hs-press-lead hs-way", attribute "type" "button", attribute "data-press" way.label, tapped way.onPress ] [ brandMark way.brand, Html.text way.label ]


machines : List { key : String, title : String, status : String, onPick : msg } -> Html msg
machines rows =
    Html.div [ class "hs-list" ]
        (List.map
            (\row ->
                Html.button [ class "hs-row hs-row-go", attribute "type" "button", attribute "data-machine" row.key, attribute "data-row" row.title, tapped row.onPick ]
                    [ glyph "laptop"
                    , Html.span [ class "hs-row-text" ] [ Html.span [] [ Html.text row.title ], Html.small [] [ Html.span [ class "hs-online" ] [ Html.text row.status ] ] ]
                    , glyph "chevron--right"
                    ]
            )
            rows
        )


helperLink : { said : String, label : String, link : String } -> Html msg
helperLink shown =
    Html.p [ class "hs-helper" ] [ Html.text (shown.said ++ " "), Html.a [ class "hs-helper-link", Html.Attributes.href shown.link, attribute "target" "_blank", attribute "rel" "noopener" ] [ Html.text shown.label ] ]


codeCard : { key : String, about : String, from : String, question : String, said : String, code : String, lasting : { before : String, clock : Clock, after : String }, presses : List (Press msg) } -> Html msg
codeCard card =
    Html.section [ class "hs-decision hs-rising hs-code-card", attribute "aria-label" card.question, attribute "data-pairing" card.key ]
        [ Html.div []
            [ Html.p [ class "hs-decision-about" ] [ Html.text card.about, Html.span [ class "hs-decision-from" ] [ Html.text card.from ] ]
            , Html.h2 [ class "hs-decision-question" ] [ Html.text card.question ]
            , Html.p [ class "hs-nudge-said" ] [ Html.text card.said ]
            ]
        , Html.div [ class "hs-code" ]
            [ Html.span [ class "hs-scan-code", attribute "data-code" card.code ] [ Html.text card.code ]
            , Html.p [ class "hs-helper" ] [ Html.text card.lasting.before, clock card.lasting.clock, Html.text card.lasting.after ]
            ]
        , presses card.presses
        ]


helper : String -> Html msg
helper text =
    Html.p [ class "hs-helper" ] [ Html.text text ]


connecting : String -> Html msg
connecting text =
    Html.div [ class "hs-phone-page", attribute "aria-busy" "true" ] [ Html.p [ class "hs-helper" ] [ Html.text text ] ]


nudge : { about : String, glyph : String, question : String, said : String, primary : Action msg, secondary : Action msg } -> Html msg
nudge card =
    Html.section [ class "hs-decision hs-rising hs-nudge", attribute "aria-label" card.about, attribute "data-nudge" card.about ]
        [ Html.div []
            [ Html.p [ class "hs-decision-about" ] [ glyph card.glyph, Html.text card.about ]
            , Html.h2 [ class "hs-decision-question" ] [ Html.text card.question ]
            , Html.p [ class "hs-nudge-said" ] [ Html.text card.said ]
            ]
        , Html.div [ class "hs-decision-actions" ]
            [ Html.button [ class "hs-primary", attribute "type" "button", tapped card.primary.onPress ] [ Html.text card.primary.label ]
            , Html.button [ class "hs-secondary", attribute "type" "button", tapped card.secondary.onPress ] [ Html.text card.secondary.label ]
            ]
        ]


{-| Whether something waiting came after what the person last saw.
-}
type Arrival
    = Arrived
    | Earlier


{-| Whether a card's ⋯ menu is open.
-}
type Menu
    = MenuShut
    | MenuOpen


{-| One card of Waiting for you (board M), with its presses.
-}
type alias Waited msg =
    { source : String
    , sourceTitle : String
    , scope : String
    , age : String
    , title : String
    , meta : String
    , detail : List String
    , link : String
    , arrival : Arrival
    , menu : Menu
    , onAsk : msg
    , onPick : msg
    , onLater : msg
    , onMute : msg
    , onMenu : msg
    }


appMark : String -> String -> Html msg
appMark size source =
    Html.img [ class ("hs-wait-mark " ++ size), attribute "src" ("/icons/apps/" ++ source ++ ".svg"), attribute "alt" "" ] []


waitingTile : { count : Int, rows : List { source : String, title : String, age : String }, sources : List { source : String, title : String }, change : Maybe { words : String, onUndo : msg } } -> Html msg
waitingTile tile =
    let
        more size prefix shown =
            if tile.count > shown then
                [ Html.span [ class size ] [ Html.text (prefix ++ String.fromInt (tile.count - shown) ++ " more") ] ]

            else
                []
    in
    Html.div [ class "hs-wait", attribute "aria-label" ("Waiting for you, " ++ String.fromInt tile.count ++ " items") ]
        [ Html.div [ class "hs-wait-head" ]
            (Html.strong [] [ Html.text "Waiting for you" ]
                :: (case tile.count of
                        0 ->
                            []

                        _ ->
                            [ Html.span [ class "hs-wait-count" ] [ Html.text (String.fromInt tile.count) ] ]
                   )
            )
        , Html.div [ class "hs-wait-rows" ]
            (List.map
                (\row -> Html.div [ class "hs-wait-row" ] [ appMark "" row.source, Html.span [ class "hs-wait-t" ] [ Html.text row.title ], Html.span [ class "hs-wait-m" ] [ Html.text row.age ] ])
                (List.take 4 tile.rows)
            )
        , Html.div [ class "hs-wait-srcs" ]
            (Maybe.withDefault
                (List.map (\source -> appMark "hs-wait-sm" source.source) tile.sources
                    ++ Html.span [ class "hs-wait-names" ] [ Html.text (String.join ", " (List.map .title tile.sources)) ]
                    :: more "hs-wait-wide" "· +" 4
                    ++ more "hs-wait-narrow" "+" 3
                )
                (Maybe.map
                    (\change ->
                        [ Html.span [ class "hs-wait-changed" ]
                            [ Html.span [ class "hs-wait-wide" ] [ Html.text "Changed by your words: " ]
                            , Html.text change.words
                            , Html.span [ class "hs-wait-undo", attribute "role" "button", attribute "tabindex" "0", attribute "data-undo" "", tapped change.onUndo ] [ Html.text "Undo" ]
                            ]
                        ]
                    )
                    tile.change
                )
            )
        ]


waitingNone : { offers : List { source : String, title : String, brings : String }, onConnect : msg } -> Html msg
waitingNone none =
    let
        named =
            List.map .title (List.take 4 none.offers)

        listed =
            case List.reverse named of
                last :: rest ->
                    String.join ", " (List.reverse rest) ++ " or " ++ last

                [] ->
                    ""
    in
    Html.div [ class "hs-wait hs-wait-none", attribute "aria-label" "Waiting for you, nothing yet" ]
        [ Html.div [ class "hs-wait-head" ] [ Html.strong [] [ Html.text "Waiting for you" ] ]
        , Html.p [ class "hs-wait-say" ] [ Html.text "Nothing waits for you yet." ]
        , Html.p [ class "hs-wait-why" ] [ Html.text ("Connect " ++ listed ++ ", and what needs you there lands here, newest first.") ]
        , Html.span [ class "hs-wait-ter", attribute "role" "button", attribute "tabindex" "0", attribute "data-connect" "", tapped none.onConnect ] [ Html.text "Connect from the Store" ]
        , Html.div [ class "hs-wait-offer" ]
            (List.map (\offer -> Html.span [] [ appMark "hs-wait-sm" offer.source, Html.text offer.title ]) (List.take 4 none.offers)
                ++ [ Html.span [] [ Html.text "and more in the Store" ] ]
            )
        ]


waitingNoneFeed : { offers : List { source : String, title : String, brings : String }, onConnect : msg } -> Html msg
waitingNoneFeed none =
    Html.section [ class "hs-wait-feed" ]
        [ Html.h2 [] [ Html.text "Waiting for you" ]
        , Html.p [ class "hs-wait-lede" ] [ Html.text "Nothing waits for you yet: no service is connected." ]
        , Html.div [ class "hs-wait-day" ] [ Html.span [] [ Html.text "What each one brings here" ] ]
        , Html.ul [ class "hs-wait-brings" ]
            (List.map
                (\offer ->
                    Html.li []
                        [ appMark "hs-wait-lg" offer.source
                        , Html.div [] [ Html.div [] [ Html.text offer.title ], Html.div [ class "hs-wait-meta" ] [ Html.text offer.brings ] ]
                        ]
                )
                none.offers
            )
        , Html.button [ class "hs-wait-pri hs-wait-connect", attribute "type" "button", attribute "data-connect" "", tapped none.onConnect ] [ Html.text "Connect from the Store" ]
        , Html.p [ class "hs-wait-foot" ] [ Html.text "Each signs in with your own account, on this computer; nothing goes through our cloud." ]
        ]


waitingFeed : { chips : List { source : Maybe String, label : String, count : Int, lit : Here, onPick : msg }, fresh : List (Waited msg), earlier : List (Waited msg), onSeen : msg, foot : String, picked : Maybe (Waited msg), onClose : msg } -> Html msg
waitingFeed feed =
    let
        button kind label message =
            Html.button [ class kind, attribute "type" "button", tapped message ] [ Html.text label ]

        card emphasis item =
            Html.article
                [ class
                    (case item.arrival of
                        Arrived ->
                            "hs-wait-card hs-wait-new"

                        Earlier ->
                            "hs-wait-card"
                    )
                , attribute "data-waiting" item.title
                ]
                [ appMark "hs-wait-lg" item.source
                , Html.div [ class "hs-wait-body", attribute "role" "button", attribute "tabindex" "0", tapped item.onPick ]
                    [ Html.div [ class "hs-wait-src" ] [ Html.text (String.join " · " (List.filter (not << String.isEmpty) [ item.sourceTitle, item.scope, item.age ])) ]
                    , Html.div [ class "hs-wait-title" ] [ Html.text item.title ]
                    , Html.div [ class "hs-wait-meta" ] [ Html.text item.meta ]
                    ]
                , Html.div [ class "hs-wait-acts" ]
                    (button emphasis
                        "Ask an agent"
                        item.onAsk
                        :: Html.a [ class "hs-wait-gho", attribute "href" item.link, attribute "target" "_blank", attribute "rel" "noopener" ] [ Html.text "Open" ]
                        :: Html.button [ class "hs-wait-more", attribute "type" "button", attribute "aria-label" "Later or mute", attribute "aria-expanded" (menuOpen item.menu), tapped item.onMenu ] [ Html.text "⋯" ]
                        :: (case item.menu of
                                MenuOpen ->
                                    [ Html.div [ class "hs-wait-menu", attribute "role" "menu" ] [ button "hs-wait-item" "Later" item.onLater, button "hs-wait-item" "Mute this kind" item.onMute ] ]

                                MenuShut ->
                                    []
                           )
                    )
                ]

        menuOpen menu =
            case menu of
                MenuOpen ->
                    "true"

                MenuShut ->
                    "false"

        cards leading items =
            List.indexedMap
                (\index item ->
                    card
                        (case index of
                            0 ->
                                leading

                            _ ->
                                "hs-wait-ter"
                        )
                        item
                )
                items
    in
    Html.section [ class "hs-wait-feed" ]
        ([ Html.h2 [] [ Html.text "Waiting for you" ]
         , Html.p [ class "hs-wait-lede" ] [ Html.text "What needs you from the services you connected, newest first." ]
         , Html.div [ class "hs-wait-chips", attribute "role" "group", attribute "aria-label" "Sources" ]
            (List.map
                (\chip ->
                    Html.button
                        [ class "hs-wait-chip"
                        , attribute "type" "button"
                        , attribute "aria-pressed"
                            (case chip.lit of
                                HereNow ->
                                    "true"

                                Elsewhere ->
                                    "false"
                            )
                        , tapped chip.onPick
                        ]
                        (Maybe.withDefault [] (Maybe.map (\source -> [ appMark "" source ]) chip.source) ++ [ Html.text (chip.label ++ " " ++ String.fromInt chip.count) ])
                )
                feed.chips
            )
         ]
            ++ (case feed.fresh of
                    [] ->
                        []

                    _ ->
                        Html.div [ class "hs-wait-day" ] [ Html.span [] [ Html.text ("New · " ++ String.fromInt (List.length feed.fresh)) ], button "hs-wait-seen" "Mark all seen" feed.onSeen ] :: cards "hs-wait-pri" feed.fresh
               )
            ++ (case feed.earlier of
                    [] ->
                        []

                    _ ->
                        Html.div [ class "hs-wait-day" ] [ Html.span [] [ Html.text "Earlier today" ] ] :: cards
                            (case feed.fresh of
                                [] ->
                                    "hs-wait-pri"

                                _ ->
                                    "hs-wait-ter"
                            )
                            feed.earlier
               )
            ++ [ Html.p [ class "hs-wait-foot" ] [ Html.text feed.foot ] ]
            ++ Maybe.withDefault []
                (Maybe.map
                    (\item ->
                        [ Html.div [ class "hs-wait-scrim", tapped feed.onClose ] []
                        , Html.section [ class "hs-wait-sheet", attribute "role" "dialog", attribute "aria-label" item.title ]
                            [ Html.div [ class "hs-wait-handle" ] []
                            , Html.div [ class "hs-wait-src" ] [ Html.text (String.join " · " (List.filter (not << String.isEmpty) [ item.sourceTitle, item.scope, item.age ])) ]
                            , Html.h3 [] [ Html.text item.title ]
                            , Html.div [ class "hs-wait-meta" ] [ Html.text item.meta ]
                            , case item.detail of
                                [] ->
                                    Html.text ""

                                lines ->
                                    Html.pre [ class "hs-wait-code" ] [ Html.text (String.join "\n" (List.take 6 lines)) ]
                            , Html.div [ class "hs-wait-stack" ]
                                [ button "hs-wait-pri" "Ask an agent" item.onAsk
                                , Html.a [ class "hs-wait-sec", attribute "href" item.link, attribute "target" "_blank", attribute "rel" "noopener" ] [ Html.text "Open" ]
                                , button "hs-wait-sec" "Later" item.onLater
                                ]
                            ]
                        ]
                    )
                    feed.picked
                )
        )
