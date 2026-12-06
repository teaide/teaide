module HomeScreen exposing (Activity, Decision, State(..), view)

{-| The compositor's home screen (`Desktop.Home`, docs/home.md §1, the mock-ups F, G and the phone): a dock of apps at the bottom and pages of widgets above it, right to left, with dots between. The first page is the prompt, and the decision card of an agent that needs the person rising in its middle; the next pages hold the widgets on a grid (`Springboard`), an agent as a live activity, an agent that needs the person as its decision card in place. An app opens full screen under a bar with Home and the switcher. The same screen on a phone: a pill of the agents at the top, two columns, a floating tray of four icons, and the home indicator (a tap goes home, a hold opens the switcher). The layout follows the width in CSS (`home.css`): each widget carries its place on four, three and two columns.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Json.Decode as Decode
import Json.Encode as Encode
import Mosaic
import Springboard
import Start
import Widget


{-| How an agent stands, said with an icon and a word.
-}
type State
    = Working
    | NeedsYou
    | Done
    | Failed


{-| A question an agent waits on: its id, what it is about, the question, the answers offered, and the agent's widget key.
-}
type alias Decision =
    { id : String, about : String, question : String, options : List String, key : String }


{-| An agent as a live activity: its name, its current step, how it stands, the share of its token budget spent (0 to 100), its tokens, and the question it waits on.
-}
type alias Activity =
    { name : String, step : String, state : State, spent : Int, tokens : String, asking : Maybe Decision }


view :
    { event : Start.Event -> msg }
    ->
        { session : Start.Session
        , dock : List String
        , pages : List Springboard.Page
        , face : String -> Mosaic.Size -> Start.Face msg
        , activity : String -> Maybe Activity
        , decisions : List Decision
        , place : String
        , draft : String
        , app : Maybe { key : String, surface : Maybe String, title : String }
        , chats : List (Html msg)
        , working : Int
        , waiting : Int
        , offered : List { key : String, title : String }
        , chords : Encode.Value
        , switchKey : String
        }
    -> List (Html msg)
view config drawn =
    let
        event =
            config.event

        session =
            drawn.session

        count =
            1 + List.length drawn.pages

        current =
            clamp 0 (count - 1) session.page

        stateWord state =
            case state of
                Working ->
                    ( "hs-working", "◐ working" )

                NeedsYou ->
                    ( "hs-needs", "▲ needs you" )

                Done ->
                    ( "hs-done", "✓ done" )

                Failed ->
                    ( "hs-failed", "✕ failed" )

        tapped message =
            Html.Events.custom "click" (Decode.succeed { message = message, stopPropagation = True, preventDefault = True })

        held message =
            Html.Events.on "hold" (Decode.succeed message)

        glyph key =
            Widget.icon
                (if key == "view:threads" then
                    "chat"

                 else if key == "view:explorer" then
                    "code"

                 else if key == "view:agents" then
                    "compare"

                 else
                    (drawn.face key Mosaic.Small).icon
                )
                [ class "hs-glyph" ]

        decisionCard decision extra =
            Html.section (class "hs-decision" :: attribute "aria-label" "Decision" :: attribute "data-decision" decision.id :: extra)
                [ Html.div []
                    [ Html.p [ class "hs-decision-about" ] [ Html.text ("▲ Needs you · " ++ decision.about) ]
                    , Html.h2 [ class "hs-decision-question" ] [ Html.text decision.question ]
                    ]
                , Html.div [ class "hs-decision-actions" ]
                    (case decision.options of
                        [] ->
                            [ Html.button [ class "hs-primary", attribute "type" "button", tapped (event (Start.Opened decision.key)) ] [ Html.text "Answer" ] ]

                        first :: rest ->
                            Html.button [ class "hs-primary", attribute "type" "button", tapped (event (Start.Answered decision.id first)) ] [ Html.text first ]
                                :: List.map (\option -> Html.button [ class "hs-secondary", attribute "type" "button", tapped (event (Start.Answered decision.id option)) ] [ Html.text option ]) (List.take 2 rest)
                    )
                ]

        editing =
            case session.editing of
                Start.Editing ->
                    True

                Start.Using ->
                    False

        removal key title =
            if editing then
                [ Html.button [ class "hs-remove", attribute "type" "button", attribute "aria-label" ("Remove " ++ title), attribute "data-remove" key, tapped (event (Start.UnpinnedKey key)) ] [ Html.text "✕" ] ]

            else
                []

        placedStyle places =
            String.join ";"
                (List.concatMap
                    (\( columns, found ) ->
                        let
                            n =
                                String.fromInt columns
                        in
                        [ "--x" ++ n ++ ":" ++ String.fromInt (found.x + 1), "--y" ++ n ++ ":" ++ String.fromInt (found.y + 1), "--w" ++ n ++ ":" ++ String.fromInt found.width, "--h" ++ n ++ ":" ++ String.fromInt found.height ]
                    )
                    places
                )

        widget places tile =
            let
                faceSize =
                    case tile.size of
                        Mosaic.Small ->
                            Mosaic.Medium

                        other ->
                            other

                face =
                    drawn.face tile.key faceSize

                body =
                    case drawn.activity tile.key of
                        Just activity ->
                            let
                                ( tone, word ) =
                                    stateWord activity.state
                            in
                            Html.button [ class "hs-widget hs-agent", attribute "type" "button", attribute "data-widget" tile.key, Html.Events.onClick (event (Start.Opened tile.key)), held (event (Start.Edited Start.Editing)) ]
                                [ Html.span [ class "hs-agent-head" ]
                                    [ Html.span [] [ Html.text "Agent · ", Html.span [ class tone ] [ Html.text word ] ]
                                    , Html.span [ class "hs-mono" ] [ Html.text activity.tokens ]
                                    ]
                                , Html.span [ class "hs-agent-body" ] [ Html.span [ class "hs-agent-name" ] [ Html.text activity.name ], Html.span [ class "hs-agent-step" ] [ Html.text activity.step ] ]
                                , Html.span [ class "hs-track" ] [ Html.span [ class "hs-bar", attribute "style" ("width:" ++ String.fromInt activity.spent ++ "%") ] [] ]
                                ]

                        Nothing ->
                            Html.button [ class "hs-widget hs-plain", attribute "type" "button", attribute "data-widget" tile.key, Html.Events.onClick (event (Start.Opened tile.key)), held (event (Start.Edited Start.Editing)) ]
                                [ Html.span [ class "hs-widget-title" ] [ Html.text face.title ], Html.span [ class "hs-widget-face" ] [ face.inner ] ]
            in
            ( tile.key
            , case Maybe.andThen .asking (drawn.activity tile.key) of
                Just decision ->
                    Html.div [ class "hs-cell", attribute "style" (placedStyle places), attribute "data-size" "card" ] [ decisionCard decision [] ]

                Nothing ->
                    Html.div [ class "hs-cell", attribute "style" (placedStyle places), attribute "data-size" (sizeName tile.size) ] (body :: Html.span [ class "hs-live" ] face.live :: removal tile.key face.title)
            )

        sizeName size =
            case size of
                Mosaic.Small ->
                    "small"

                Mosaic.Medium ->
                    "medium"

                Mosaic.Wide ->
                    "wide"

                Mosaic.Large ->
                    "large"

        grown page =
            Maybe.withDefault page
                (Springboard.page
                    (List.map
                        (\tile ->
                            case Maybe.andThen .asking (drawn.activity tile.key) of
                                Just _ ->
                                    { tile | size = Mosaic.Large }

                                Nothing ->
                                    tile
                        )
                        (Springboard.tiles page)
                    )
                )

        widgetPage index page =
            let
                shown =
                    grown page

                on columns =
                    List.map (\found -> ( found.key, ( columns, found ) )) (Springboard.place (Springboard.Columns columns) shown)

                placesOf key =
                    List.filterMap (\( found, place ) -> if found == key then Just place else Nothing) (on 4 ++ on 3 ++ on 2)

                rows columns =
                    List.foldl (\found most -> max most (found.y + found.height)) 1 (Springboard.place (Springboard.Columns columns) shown)

                cells =
                    List.foldl (\tile sum -> sum + area tile.size) 0 (Springboard.tiles page)

                area size =
                    case size of
                        Mosaic.Small ->
                            1

                        Mosaic.Large ->
                            4

                        _ ->
                            2
            in
            Html.section [ class "hs-page hs-widgets", attribute "aria-label" ("Page " ++ String.fromInt (index + 2)), attribute "data-page" (String.fromInt (index + 1)) ]
                (Html.Keyed.node "div"
                    [ class
                        (if editing then
                            "hs-grid hs-editing"

                         else
                            "hs-grid"
                        )
                    , attribute "style" ("--rows4:" ++ String.fromInt (rows 4) ++ ";--rows3:" ++ String.fromInt (rows 3) ++ ";--rows2:" ++ String.fromInt (rows 2))
                    ]
                    (List.map (\tile -> widget (placesOf tile.key) tile) (Springboard.tiles shown))
                    :: (if editing && index == List.length drawn.pages - 1 then
                            [ Html.div [ class "hs-adding" ]
                                (Html.span []
                                    [ Html.text
                                        (if cells >= 12 then
                                            "This page is full: new widgets go to the next page."

                                         else
                                            "Add a widget:"
                                        )
                                    ]
                                    :: List.map (\offer -> Html.button [ class "hs-chip", attribute "type" "button", attribute "data-add" offer.key, tapped (event (Start.PinnedKey offer.key)) ] [ Html.text ("+ " ++ offer.title) ]) (List.take 4 drawn.offered)
                                )
                            ]

                        else
                            []
                       )
                )

        prompt where_ =
            Html.div [ class ("hs-prompt hs-prompt-" ++ where_) ]
                [ Html.label [ class "hs-sr", attribute "for" ("hs-ask-" ++ where_) ] [ Html.text "Ask TeaIDE" ]
                , Html.input
                    [ id ("hs-ask-" ++ where_)
                    , class "hs-ask"
                    , attribute "placeholder" "Tell an agent what to do…"
                    , attribute "autocomplete" "off"
                    , property "value" (Encode.string drawn.draft)
                    , Html.Events.on "input" (Decode.map (\text -> event (Start.Prompted text)) (Decode.at [ "target", "value" ] Decode.string))
                    , Html.Events.on "keydown"
                        (Decode.field "key" Decode.string
                            |> Decode.andThen
                                (\key ->
                                    if key == "Enter" then
                                        Decode.succeed (event Start.Prompting)

                                    else
                                        Decode.fail key
                                )
                        )
                    ]
                    []
                ]

        first =
            Html.section [ class "hs-page hs-first", attribute "aria-label" "Page 1", attribute "data-page" "0" ]
                [ prompt "page"
                , case drawn.decisions of
                    decision :: _ ->
                        decisionCard decision [ class "hs-rising" ]

                    [] ->
                        Html.p [ class "hs-calm" ]
                            [ Html.text
                                ("All quiet. "
                                    ++ (case List.length (List.filter (\( _, activity ) -> activity.state == Working) agentsHere) of
                                            0 ->
                                                ""

                                            1 ->
                                                "1 agent working. "

                                            many ->
                                                String.fromInt many ++ " agents working. "
                                       )
                                    ++ (if List.isEmpty drawn.pages then
                                            ""

                                        else
                                            "Swipe for widgets."
                                       )
                                )
                            ]
                ]

        dots =
            Html.nav [ class "hs-dots", attribute "aria-label" "Pages" ]
                (List.map
                    (\index ->
                        Html.button
                            [ class
                                (if index == current then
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
                                (if index == current then
                                    "page"

                                 else
                                    "false"
                                )
                            , Html.Events.onClick (event (Start.Paged index))
                            ]
                            [ Html.span [] [] ]
                    )
                    (List.range 0 (count - 1))
                )

        trayed =
            if List.length drawn.dock > 4 then
                List.take 4 drawn.dock

            else
                drawn.dock

        tucked =
            List.drop (List.length trayed) drawn.dock

        dockIcon key =
            let
                face =
                    drawn.face key Mosaic.Small

                needs =
                    key == "view:agents" && drawn.waiting > 0
            in
            Html.button
                [ class
                    ("hs-icon"
                        ++ (if Maybe.map .key drawn.app == Just key then
                                " hs-here"

                            else
                                ""
                           )
                        ++ (if needs then
                                " hs-needs-ring"

                            else
                                ""
                           )
                    )
                , attribute "type" "button"
                , attribute "data-dock" key
                , attribute "aria-label"
                    (if needs then
                        face.title ++ ", " ++ String.fromInt drawn.waiting ++ " need you"

                     else
                        face.title
                    )
                , Html.Events.onClick (event (Start.Opened key))
                ]
                [ Html.span [ class "hs-square" ] [ glyph key ], Html.span [ class "hs-word" ] [ Html.text face.title ] ]

        dock =
            Html.nav [ class "hs-dock", attribute "aria-label" "Dock" ]
                (List.map (\key -> Html.div [ class "hs-dock-item" ] [ dockIcon key ]) drawn.dock)

        tray =
            Html.nav [ class "hs-tray", attribute "aria-label" "Dock" ]
                (List.map dockIcon trayed
                    ++ (case tucked of
                            [] ->
                                []

                            _ ->
                                [ Html.button
                                    [ class "hs-icon hs-more"
                                    , attribute "type" "button"
                                    , attribute "aria-label" "More apps"
                                    , attribute "aria-expanded"
                                        (case session.tray of
                                            Start.Unfolded ->
                                                "true"

                                            Start.Folded ->
                                                "false"
                                        )
                                    , Html.Events.onClick
                                        (event
                                            (Start.Trayed
                                                (case session.tray of
                                                    Start.Unfolded ->
                                                        Start.Folded

                                                    Start.Folded ->
                                                        Start.Unfolded
                                                )
                                            )
                                        )
                                    ]
                                    [ Html.span [ class "hs-square" ] [ Html.span [ class "hs-more-dots" ] [ Html.text "•••" ] ], Html.span [ class "hs-word" ] [ Html.text "More" ] ]
                                ]
                       )
                )
                :: (case ( session.tray, tucked ) of
                        ( Start.Unfolded, _ :: _ ) ->
                            [ Html.div [ class "hs-tucked", attribute "role" "menu", attribute "aria-label" "More apps" ]
                                (List.map (\key -> Html.button [ class "hs-tucked-item", attribute "type" "button", attribute "role" "menuitem", Html.Events.onClick (event (Start.Opened key)) ] [ glyph key, Html.text (drawn.face key Mosaic.Small).title ]) tucked)
                            ]

                        _ ->
                            []
                   )

        agentsHere =
            List.filterMap (\key -> Maybe.map (\activity -> ( key, activity )) (drawn.activity key)) (List.concatMap (Springboard.tiles >> List.map .key) drawn.pages)

        needing =
            List.length (List.filter (\( _, activity ) -> activity.state == NeedsYou) agentsHere) + List.length (List.filter (\decision -> not (List.any (\( key, _ ) -> key == decision.key) agentsHere)) drawn.decisions)

        island =
            if List.isEmpty agentsHere && List.isEmpty drawn.decisions then
                Html.text ""

            else
            Html.button
                [ class
                    (case session.island of
                        Start.Unfolded ->
                            "hs-island hs-island-open"

                        Start.Folded ->
                            "hs-island"
                    )
                , attribute "type" "button"
                , attribute "aria-label" "Agents at work"
                , attribute "aria-expanded"
                    (case session.island of
                        Start.Unfolded ->
                            "true"

                        Start.Folded ->
                            "false"
                    )
                , Html.Events.onClick
                    (event
                        (Start.Islanded
                            (case session.island of
                                Start.Unfolded ->
                                    Start.Folded

                                Start.Folded ->
                                    Start.Unfolded
                            )
                        )
                    )
                ]
                (case session.island of
                    Start.Folded ->
                        [ Html.span [ class "hs-island-line" ]
                            [ Html.span [ class "hs-island-count" ] [ Html.span [ class "hs-blue-dot" ] [], Html.text (agentsCount (List.length agentsHere)) ]
                            , if needing > 0 then
                                Html.span [ class "hs-needs" ] [ Html.text ("▲ " ++ String.fromInt needing ++ " needs you") ]

                              else
                                Html.span [ class "hs-working" ] [ Html.text "◐ working" ]
                            ]
                        ]

                    Start.Unfolded ->
                        [ Html.span [ class "hs-island-list" ]
                            (List.map
                                (\( _, activity ) ->
                                    let
                                        ( tone, word ) =
                                            stateWord activity.state
                                    in
                                    Html.span [ class "hs-island-agent" ]
                                        [ Html.span [ class "hs-island-head" ] [ Html.span [] [ Html.text activity.name ], Html.span [ class tone ] [ Html.text word ] ]
                                        , Html.span [ class "hs-island-step" ] [ Html.text activity.step ]
                                        , Html.span [ class "hs-island-track" ] [ Html.span [ class ("hs-island-bar " ++ tone), attribute "style" ("width:" ++ String.fromInt activity.spent ++ "%") ] [] ]
                                        ]
                                )
                                agentsHere
                            )
                        ]
                )

        agentsCount many =
            if many == 1 then
                "1 agent"

            else
                String.fromInt many ++ " agents"

        top =
            Html.div [ class "hs-top" ]
                [ Html.span [ class "hs-place" ] [ Html.text drawn.place ]
                , Html.button
                    [ class "hs-edit"
                    , attribute "type" "button"
                    , attribute "data-edit-home" ""
                    , Html.Events.onClick
                        (event
                            (Start.Edited
                                (if editing then
                                    Start.Using

                                 else
                                    Start.Editing
                                )
                            )
                        )
                    ]
                    [ Html.text
                        (if editing then
                            "Done"

                         else
                            "Edit home"
                        )
                    ]
                ]

        home =
            [ top
            , island
            , prompt "top"
            , Html.node "x-pages"
                [ class "hs-pages"
                , property "page" (Encode.int current)
                , Html.Events.on "pages-turned" (Decode.map (\index -> event (Start.Paged index)) (Decode.at [ "detail", "page" ] Decode.int))
                ]
                (first :: List.indexedMap widgetPage drawn.pages)
            , dots
            , dock
            ]
                ++ tray

        switcher =
            case session.switching of
                Start.Switching at ->
                    let
                        entries =
                            Maybe.withDefault [] (Maybe.map (\app -> [ app.key ]) drawn.app) ++ List.filter (\key -> Just key /= Maybe.map .key drawn.app) session.recent

                        chosen =
                            modBy (max 1 (List.length entries + 1)) at
                    in
                    Html.div [ class "hs-switcher", attribute "role" "dialog", attribute "aria-label" "Switch apps" ]
                        (List.indexedMap
                            (\index key ->
                                let
                                    face =
                                        drawn.face key Mosaic.Small
                                in
                                Html.button
                                    [ class
                                        (if index + 1 == chosen || (chosen == 0 && index == 0) then
                                            "hs-card hs-card-current"

                                         else
                                            "hs-card"
                                        )
                                    , attribute "type" "button"
                                    , attribute "data-switch" key
                                    , Html.Events.onClick (event (Start.SwitchedTo key))
                                    ]
                                    [ Html.span [ class "hs-card-state" ]
                                        [ Html.text
                                            (if Just key == Maybe.map .key drawn.app then
                                                "open now"

                                             else
                                                "recent"
                                            )
                                        ]
                                    , Html.span [ class "hs-card-name" ] [ Html.text face.title ]
                                    ]
                            )
                            entries
                            ++ [ Html.button [ class "hs-card hs-card-home", attribute "type" "button", attribute "data-switch" "home", Html.Events.onClick (event (Start.SwitchedTo "start")) ] [ Html.span [ class "hs-card-state" ] [ Html.text "⌘Esc" ], Html.span [ class "hs-card-name" ] [ Html.text "Home" ] ] ]
                        )

                Start.Resting ->
                    Html.text ""

        appView app =
            [ Html.header [ class "hs-appbar", attribute "data-app" app.key ]
                [ Html.span [ class "hs-appbar-lead" ]
                    [ Html.button [ class "hs-bar-button", attribute "type" "button", attribute "aria-label" "Home", attribute "data-start-home" "", Html.Events.onClick (event Start.WentHome) ]
                        [ Widget.icon "apps" [ attribute "aria-hidden" "true" ]
                        , Html.text "Home"
                        ]
                    , Html.button [ class "hs-bar-button", attribute "type" "button", attribute "aria-label" ("Switch apps (" ++ drawn.switchKey ++ ")"), attribute "data-start-switch" "", Html.Events.onClick (event (Start.Switched 1)) ] [ Html.text drawn.switchKey ]
                    ]
                , Html.h1 [ class "hs-appbar-title" ] [ Html.text app.title ]
                , Html.span [ class "hs-appbar-live", attribute "role" "status" ] [ Html.span [ class "hs-blue-dot" ] [], Html.text (agentsCount drawn.working ++ " working") ]
                ]
            , Html.div [ class "hs-app" ]
                (case app.surface of
                    Just surface ->
                        [ Html.node "x-slot" [ attribute "surface" surface, class "wb-slot hs-app-slot" ] [] ]

                    Nothing ->
                        drawn.chats
                )
            ]

        indicator =
            Html.button
                [ class "hs-indicator"
                , attribute "type" "button"
                , attribute "data-hold" ""
                , attribute "aria-label"
                    (case drawn.app of
                        Just _ ->
                            "Home (hold to switch apps)"

                        Nothing ->
                            "Hold to switch apps"
                    )
                , Html.Events.onClick
                    (event
                        (case ( session.switching, drawn.app ) of
                            ( Start.Switching _, _ ) ->
                                Start.SwitchEnded

                            ( Start.Resting, _ ) ->
                                Start.WentHome
                        )
                    )
                , held (event (Start.Switched 1))
                ]
                [ Html.span [] [] ]
    in
    [ Html.node "x-start"
        [ class
            ((case drawn.app of
                Just _ ->
                    "hs hs-in-app"

                Nothing ->
                    "hs hs-at-home"
             )
                ++ (if editing then
                        " hs-edit-on"

                    else
                        ""
                   )
            )
        , attribute "role" "main"
        , attribute "aria-label" (Maybe.withDefault "Home" (Maybe.map .title drawn.app))
        , property "chords" drawn.chords
        , Html.Events.on "start-key"
            (Decode.at [ "detail", "run" ] Decode.string
                |> Decode.andThen
                    (\run ->
                        case run of
                            "start" ->
                                Decode.succeed (event Start.WentHome)

                            "next" ->
                                Decode.succeed (event (Start.Switched 1))

                            "previous" ->
                                Decode.succeed (event (Start.Switched -1))

                            _ ->
                                Decode.fail run
                    )
            )
        , Html.Events.on "start-switched" (Decode.succeed (event Start.SwitchEnded))
        ]
        (Maybe.withDefault home (Maybe.map appView drawn.app))
    , switcher
    , indicator
    ]
