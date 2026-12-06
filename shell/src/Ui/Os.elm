module Ui.Os exposing
    ( Action
    , Agent
    , Body(..)
    , Card
    , Cell(..)
    , Here(..)
    , Mode(..)
    , More(..)
    , Offer
    , Pill(..)
    , Place
    , Rise(..)
    , Room(..)
    , Screen(..)
    , Size(..)
    , State(..)
    , Tile
    , Tone(..)
    , Where(..)
    , agent
    , app
    , appBar
    , calm
    , decision
    , dock
    , dots
    , first
    , indicator
    , pages
    , pill
    , prompt
    , root
    , screen
    , switcher
    , top
    , tray
    , widget
    , widgets
    , word
    )

{-| The OS layer's components (docs/design/DESIGN.md §7 "Home screen", the mock-ups F, G and the phone): the rounded cards, the decision card, the dock and its tiles, the agents pill, the app bar, the page strip with its dots and grid, and the home indicator. Their one stylesheet is `home.css`, admitted to Law 0 as the OS layer's closed set (§14).
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Json.Decode
import Json.Encode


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


{-| The agents pill: one line of counts, or unfolded into the agents.
-}
type Pill
    = Line { agents : Int, needing : Int }
    | Listed (List Agent)


{-| Where a prompt stands: in the top bar (wide) or on the first page (phone).
-}
type Where
    = OnTop
    | OnPage


{-| A decision card's place: rising in the middle of the first page, or in a widget's cell.
-}
type Rise
    = Rising
    | InPlace


{-| A button's label and what pressing it does.
-}
type alias Action msg =
    { label : String, onPress : msg }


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


{-| Whether the phone tray's tucked apps are shown.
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


root : { layout : String, showing : String } -> { screen : List (Html msg), layer : List ( String, Html msg ), toasts : Html msg } -> Html msg
root named drawn =
    Html.div
        [ class "wb wb-home cds--layout--size-sm cds--layout--density-condensed"
        , id "code"
        , attribute "data-layout" named.layout
        , attribute "data-showing" named.showing
        ]
        (drawn.screen ++ [ Html.Keyed.node "x-layer" [ class "wb-layer st-layer" ] drawn.layer, drawn.toasts ])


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


top : { place : String, mode : Mode, onEdit : msg } -> Html msg
top bar =
    Html.div [ class "hs-top" ]
        [ Html.span [ class "hs-place" ] [ Html.text bar.place ]
        , Html.button [ class "hs-edit", attribute "type" "button", attribute "data-edit-home" "", Html.Events.onClick bar.onEdit ]
            [ Html.text
                (case bar.mode of
                    Editing ->
                        "Done"

                    Using ->
                        "Edit home"
                )
            ]
        ]


pill : msg -> Pill -> Html msg
pill onToggle shown =
    let
        counted many =
            if many == 1 then
                "1 agent"

            else
                String.fromInt many ++ " agents"
    in
    Html.button
        [ class
            (case shown of
                Line _ ->
                    "hs-island"

                Listed _ ->
                    "hs-island hs-island-open"
            )
        , attribute "type" "button"
        , attribute "aria-label" "Agents at work"
        , attribute "aria-expanded"
            (case shown of
                Line _ ->
                    "false"

                Listed _ ->
                    "true"
            )
        , Html.Events.onClick onToggle
        ]
        [ case shown of
            Line line ->
                Html.span [ class "hs-island-line" ]
                    [ Html.span [ class "hs-island-count" ] [ Html.span [ class "hs-blue-dot" ] [], Html.text (counted line.agents) ]
                    , if line.needing > 0 then
                        word Asking ("▲ " ++ String.fromInt line.needing ++ " needs you")

                      else
                        word Busy "◐ working"
                    ]

            Listed agents ->
                Html.span [ class "hs-island-list" ]
                    (List.map
                        (\each ->
                            let
                                ( tone, said ) =
                                    stated each.state
                            in
                            Html.span [ class "hs-island-agent" ]
                                [ Html.span [ class "hs-island-head" ] [ Html.span [] [ Html.text each.name ], word tone said ]
                                , Html.span [ class "hs-island-step" ] [ Html.text each.step ]
                                , Html.span [ class "hs-island-track" ] [ Html.span [ class ("hs-island-bar " ++ toneClass tone), attribute "style" ("width:" ++ String.fromInt each.spent ++ "%") ] [] ]
                                ]
                        )
                        agents
                    )
        ]


prompt : Where -> { draft : String, onInput : String -> msg, onEnter : msg } -> Html msg
prompt where_ field =
    let
        named =
            case where_ of
                OnTop ->
                    "top"

                OnPage ->
                    "page"
    in
    Html.div [ class ("hs-prompt hs-prompt-" ++ named) ]
        [ Html.label [ class "hs-sr", attribute "for" ("hs-ask-" ++ named) ] [ Html.text "Ask TeaIDE" ]
        , Html.input
            [ id ("hs-ask-" ++ named)
            , class "hs-ask"
            , attribute "placeholder" "Tell an agent what to do…"
            , attribute "autocomplete" "off"
            , property "value" (Json.Encode.string field.draft)
            , Html.Events.on "input" (Json.Decode.map field.onInput (Json.Decode.at [ "target", "value" ] Json.Decode.string))
            , Html.Events.on "keydown"
                (Json.Decode.field "key" Json.Decode.string
                    |> Json.Decode.andThen
                        (\key ->
                            if key == "Enter" then
                                Json.Decode.succeed field.onEnter

                            else
                                Json.Decode.fail key
                        )
                )
            ]
            []
        ]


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
        ( tone, said ) =
            stated shown.state
    in
    Html.button [ class "hs-widget hs-agent", attribute "type" "button", attribute "data-widget" at.key, Html.Events.onClick at.onOpen, Html.Events.on "hold" (Json.Decode.succeed at.onHold) ]
        [ Html.span [ class "hs-agent-head" ]
            [ Html.span [] [ Html.text "Agent · ", word tone said ]
            , Html.span [ class "hs-mono" ] [ Html.text shown.tokens ]
            ]
        , Html.span [ class "hs-agent-body" ] [ Html.span [ class "hs-agent-name" ] [ Html.text shown.name ], Html.span [ class "hs-agent-step" ] [ Html.text shown.step ] ]
        , Html.span [ class "hs-track" ] [ Html.span [ class "hs-bar", attribute "style" ("width:" ++ String.fromInt shown.spent ++ "%") ] [] ]
        ]


widget : { key : String, onOpen : msg, onHold : msg } -> { title : String, face : Html msg } -> Html msg
widget at shown =
    Html.button [ class "hs-widget hs-plain", attribute "type" "button", attribute "data-widget" at.key, Html.Events.onClick at.onOpen, Html.Events.on "hold" (Json.Decode.succeed at.onHold) ]
        [ Html.span [ class "hs-widget-title" ] [ Html.text shown.title ], Html.span [ class "hs-widget-face" ] [ shown.face ] ]


widgets : { index : Int, mode : Mode, cells : List ( String, Cell msg ), adding : Maybe { room : Room, offers : List (Offer msg) } } -> Html msg
widgets page =
    let
        placed places =
            String.join ";"
                (List.concatMap
                    (\found ->
                        let
                            n =
                                String.fromInt found.columns
                        in
                        [ "--x" ++ n ++ ":" ++ String.fromInt (found.x + 1), "--y" ++ n ++ ":" ++ String.fromInt (found.y + 1), "--w" ++ n ++ ":" ++ String.fromInt found.width, "--h" ++ n ++ ":" ++ String.fromInt found.height ]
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
    Html.section [ class "hs-page hs-widgets", attribute "aria-label" ("Page " ++ String.fromInt (page.index + 2)), attribute "data-page" (String.fromInt (page.index + 1)) ]
        (Html.Keyed.node "div"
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
    Html.node "x-icon" [ property "glyph" (Json.Encode.string name), class "hs-glyph" ] []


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


switcher : { cards : List (Card msg), chosen : Int, home : Card msg } -> Html msg
switcher shown =
    let
        card classes each =
            Html.button [ class classes, attribute "type" "button", attribute "data-switch" each.key, Html.Events.onClick each.onPick ]
                [ Html.span [ class "hs-card-state" ] [ Html.text each.note ], Html.span [ class "hs-card-name" ] [ Html.text each.name ] ]
    in
    Html.div [ class "hs-switcher", attribute "role" "dialog", attribute "aria-label" "Switch apps" ]
        (List.indexedMap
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


appBar : { key : String, title : String, switchKey : String, working : String, onHome : msg, onSwitch : msg } -> Html msg
appBar bar =
    Html.header [ class "hs-appbar", attribute "data-app" bar.key ]
        [ Html.span [ class "hs-appbar-lead" ]
            [ Html.button [ class "hs-bar-button", attribute "type" "button", attribute "aria-label" "Home", attribute "data-start-home" "", Html.Events.onClick bar.onHome ]
                [ Html.node "x-icon" [ property "glyph" (Json.Encode.string "apps"), attribute "aria-hidden" "true" ] []
                , Html.text "Home"
                ]
            , Html.button [ class "hs-bar-button", attribute "type" "button", attribute "aria-label" ("Switch apps (" ++ bar.switchKey ++ ")"), attribute "data-start-switch" "", Html.Events.onClick bar.onSwitch ] [ Html.text bar.switchKey ]
            ]
        , Html.h1 [ class "hs-appbar-title" ] [ Html.text bar.title ]
        , Html.span [ class "hs-appbar-live", attribute "role" "status" ] [ Html.span [ class "hs-blue-dot" ] [], Html.text bar.working ]
        ]


app : Body msg -> Html msg
app body =
    Html.div [ class "hs-app" ]
        (case body of
            Slot surface ->
                [ Html.node "x-slot" [ attribute "surface" surface, class "wb-slot hs-app-slot" ] [] ]

            Drawn drawn ->
                drawn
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
