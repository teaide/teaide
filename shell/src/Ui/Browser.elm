module Ui.Browser exposing (App, Box, Chip, Chord(..), Composer, Crumb, Current(..), Driver(..), Form(..), Glass, Hand(..), Level(..), Line(..), Live, Loupe, Mark, Mono(..), Overlay(..), Panel(..), PinCard, PinRow, PinState(..), Pointing(..), Request, Site, Step, StepState(..), Tab, app, live, pinCard, pinLine, room, stage)

{-| The shared browser of board I (desktop) and I phone: the browser app (its bar, the live page as the screencast draws it with everyone's outlines, pointers and numbered pins over it, the composer pinned to what was picked, the Pins list and the tabs of steps, console, network and sites), the live panel a chat shows while an agent works in the browser, a pin's card in the chat and the line under it. Styled by the OS layer's sheet, `home.css`.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Json.Decode
import Json.Encode
import Ui.Chat
import Ui.Os


{-| The id of the place the desktop's page is drawn in, for measuring it.
-}
stage : String
stage =
    "br-stage"


{-| The size a page may take in a stage measured so.
-}
room : { a | width : Float, height : Float } -> { width : Int, height : Int }
room measured =
    { width = round measured.width - 32, height = round measured.height - 48 }


{-| How the app is laid out: the desktop's page beside its aside, or the phone's page over its sheet.
-}
type Form
    = Wide
    | Narrow


{-| A box on the page, in the page's CSS pixels.
-}
type alias Box =
    { x : Float, y : Float, width : Float, height : Float }


{-| Who drives the page: nobody, an agent by name, the person at this screen (with Hand back), or someone else in the room.
-}
type Driver msg
    = NobodyDrives
    | AgentDrives String
    | YouDrive { agent : String, handBack : msg }
    | OtherDrives String


{-| Whether Point at something is on.
-}
type Pointing
    = PointOff
    | PointOn


{-| What the hand on the page means: a pointer, the crosshair of picking, or the phone's press and hold.
-}
type Hand
    = Arrow
    | Crosshair
    | Holding


{-| Something drawn over the page in someone's ink: an outline (solid round an element, dashed round a region), its tag, a numbered pin, another person's pointer with their name, or the ring under a finger pressing.
-}
type Overlay
    = Outlined { box : Box, ink : Ui.Os.Colour, line : Line }
    | Tagged { box : Box, ink : Ui.Os.Colour, text : String }
    | Pinned { box : Box, ink : Ui.Os.Colour, number : Int }
    | Pointer { x : Float, y : Float, ink : Ui.Os.Colour, name : String }
    | Ring { x : Float, y : Float, ink : Ui.Os.Colour }


{-| How an outline is drawn: round one element, or round a region dragged across.
-}
type Line
    = Solid
    | Dashed


{-| What the page's glass hears, in the page's CSS pixels: the pointer moving, pressed (and with Option), released, leaving, the wheel, a key, typed text.
-}
type alias Glass msg =
    { moved : Float -> Float -> msg
    , pressed : Float -> Float -> msg
    , optioned : Float -> Float -> msg
    , released : Float -> Float -> msg
    , left : msg
    , wheeled : Float -> Float -> Float -> Float -> msg
    , keyed : String -> msg
    , chorded : Chord -> msg
    , pasted : String -> msg
    }


{-| What a chord of the keyboard does to the page's text.
-}
type Chord
    = SelectAll
    | Undo
    | Redo
    | Copy
    | Cut


{-| The phone's loupe: the press magnified over the page, with what it outlines.
-}
type alias Loupe =
    { x : Float, y : Float, overlays : List Overlay }


{-| A chip of what goes with the person's words, and what its ✕ does.
-}
type alias Chip msg =
    { glyph : String, label : String, mono : Mono, remove : msg, removeLabel : String }


{-| Whether a chip's label is code.
-}
type Mono
    = Plain
    | Code


{-| A step of the phone's path from the outermost element to the picked one; the current one is drawn pressed.
-}
type alias Crumb msg =
    { label : String, current : Current, pick : msg }


type Current
    = Here
    | Around


{-| The composer pinned to what was picked: its pin's number and ink, what it is, where it was picked, the words so far, the chips, the phone's path, and Send and Cancel.
-}
type alias Composer msg =
    { number : Int
    , ink : Ui.Os.Colour
    , name : String
    , box : Box
    , draft : String
    , typed : String -> msg
    , chips : List (Chip msg)
    , crumbs : List (Crumb msg)
    , send : msg
    , cancel : msg
    }


{-| A row of the Pins list: its number and ink, whose it is, its selector and words, how it stands, Open the chat once answered, and Resolve.
-}
type alias PinRow msg =
    { number : Int, ink : Ui.Os.Colour, name : String, selector : String, words : String, status : String, chat : Maybe msg, resolve : Maybe msg }


{-| A tab of the aside (a segment of the phone's sheet): its label, whether it is shown, and what picking it does.
-}
type alias Tab msg =
    { label : String, current : Current, pick : msg }


{-| How a step stands: done, being taken, waiting for the person who took the page, the person's own, or not yet.
-}
type StepState
    = Done
    | Taking
    | Paused
    | Yours
    | Ahead


type alias Step =
    { text : String, state : StepState, at : String }


type Level
    = Warning
    | Error
    | Info


type alias Request =
    { verb : String, status : Int, path : String, ms : Int }


type alias Site msg =
    { origin : String, about : String, signOut : msg }


{-| What the aside's tab shows: the pins (the phone's), the steps under their head, the console, the network, or the sites the browser is signed in to with what agents may open.
-}
type Panel msg
    = PinsPanel (List (PinRow msg))
    | StepsPanel { head : String, steps : List Step }
    | ConsolePanel (List { level : Level, text : String })
    | NetworkPanel (List Request)
    | SitesPanel { sites : List (Site msg), forget : msg, allowed : List String }


{-| A pin's number in its ink.
-}
type alias Mark =
    { number : Int, ink : Ui.Os.Colour }


{-| The app: its form, the bar (back, forward, reload, Point, the address and its field, who is here, who drives), the page (its frame, its size, the hand, the overlays, the glass, the composer, the phone's loupe, the screencast's state), the hint while picking, the Pins list and the tabs with their panel; on the phone its own header back to the chat.
-}
type alias App msg =
    { form : Form
    , title : String
    , toChat : Maybe msg
    , back : msg
    , forward : msg
    , reload : msg
    , pointing : Pointing
    , point : msg
    , address : String
    , about : String
    , typeAddress : String -> msg
    , go : msg
    , faces : List Ui.Os.Person
    , driver : Driver msg
    , frame : Maybe String
    , width : Int
    , height : Int
    , hand : Hand
    , overlays : List Overlay
    , glass : Glass msg
    , composer : Maybe (Composer msg)
    , loupe : Maybe Loupe
    , screencast : String
    , hint : msg
    , pins : List (PinRow msg)
    , tabs : List (Tab msg)
    , panel : Panel msg
    }


app : App msg -> Html msg
app shown =
    let
        panelOf writing panel =
            case panel of
                PinsPanel [] ->
                    [ Html.p [ class "br-quiet" ] [ Html.text "No open pins. Tap the hand above to point at something." ] ]

                PinsPanel rows ->
                    List.map (pinRow writing) rows

                StepsPanel steps ->
                    (if String.isEmpty steps.head then
                        []

                     else
                        [ Html.p [ class "br-steps-head" ] [ Html.text steps.head ] ]
                    )
                        ++ (case steps.steps of
                                [] ->
                                    [ Html.p [ class "br-quiet" ] [ Html.text "No steps yet. An agent's steps in the browser show here as it takes them." ] ]

                                some ->
                                    List.map
                                        (\step ->
                                            let
                                                ( state, glyph ) =
                                                    case step.state of
                                                        Done ->
                                                            ( "done", "checkmark--filled" )

                                                        Taking ->
                                                            ( "taking", "in-progress" )

                                                        Paused ->
                                                            ( "paused", "pending--filled" )

                                                        Yours ->
                                                            ( "yours", "user" )

                                                        Ahead ->
                                                            ( "ahead", "circle-dash" )
                                            in
                                            Html.p [ class "br-step", attribute "data-state" state ] [ Ui.Os.glyph glyph, Html.span [ class "br-step-text" ] [ Html.text step.text ], Html.span [ class "br-mono br-step-at" ] [ Html.text step.at ] ]
                                        )
                                        some
                           )

                ConsolePanel [] ->
                    [ Html.p [ class "br-quiet" ] [ Html.text "The page has logged nothing." ] ]

                ConsolePanel lines ->
                    List.map
                        (\each ->
                            Html.p
                                [ class "br-line br-mono"
                                , attribute "data-level"
                                    (case each.level of
                                        Warning ->
                                            "warning"

                                        Error ->
                                            "error"

                                        Info ->
                                            "info"
                                    )
                                ]
                                [ Html.text each.text ]
                        )
                        lines
                        ++ [ Html.p [ class "br-quiet" ] [ Html.text "Also kept in .teaide/browser/console.log, so an agent can grep it." ] ]

                NetworkPanel [] ->
                    [ Html.p [ class "br-quiet" ] [ Html.text "No requests yet." ] ]

                NetworkPanel requests ->
                    List.map
                        (\request ->
                            Html.p [ class "br-req br-mono" ]
                                [ Html.span [ class "br-req-verb" ] [ Html.text request.verb ]
                                , Html.span
                                    [ class "br-req-status"
                                    , attribute "data-status"
                                        (if request.status >= 400 || request.status == 0 then
                                            "bad"

                                         else if request.status >= 300 then
                                            "kept"

                                         else
                                            "ok"
                                        )
                                    ]
                                    [ Html.text
                                        (if request.status == 0 then
                                            "—"

                                         else
                                            String.fromInt request.status
                                        )
                                    ]
                                , Html.span [ class "br-req-path" ] [ Html.text request.path ]
                                , Html.span [ class "br-req-ms" ] [ Html.text (String.fromInt request.ms ++ " ms") ]
                                ]
                        )
                        requests

                SitesPanel sites ->
                    Html.p [ class "br-sites-head" ] [ Html.text "Signed in" ]
                        :: (case sites.sites of
                                [] ->
                                    [ Html.p [ class "br-quiet" ] [ Html.text "No site keeps a sign-in in this browser." ] ]

                                some ->
                                    List.map
                                        (\site ->
                                            Html.div [ class "br-site" ]
                                                [ Html.span [ class "br-site-text" ] [ Html.span [ class "br-mono" ] [ Html.text site.origin ], Html.span [ class "br-site-about" ] [ Html.text site.about ] ]
                                                , Html.button [ class "hs-ghost", attribute "type" "button", Html.Events.onClick site.signOut ] [ Html.text "Sign out" ]
                                                ]
                                        )
                                        some
                                        ++ [ Html.button [ class "hs-ghost br-forget", attribute "type" "button", Html.Events.onClick sites.forget ] [ Html.text "Forget all" ] ]
                           )
                        ++ (case writing of
                                Wide ->
                                    Html.p [ class "br-sites-head" ] [ Html.text "Agents may open, without asking again" ]
                                        :: List.map (\origin -> Html.p [ class "br-mono br-allowed" ] [ Html.text origin ]) sites.allowed
                                        ++ [ Html.p [ class "br-quiet" ] [ Html.text "Sign-ins live in this app's data folder for this project: never in the repo, the journal or an export. Agents never see cookies or passwords; each goal asks before it uses a sign-in. A redirect to another site is stopped when the browser can tell; it cannot always." ] ]

                                Narrow ->
                                    []
                           )

        composerOf screen composer =
            let
                left =
                    clamp 16 (toFloat screen.width - 360 - 16) (composer.box.x + composer.box.width - 360)

                below =
                    composer.box.y + composer.box.height + 16

                top =
                    if below + 232 <= toFloat screen.height then
                        below

                    else
                        max 16 (composer.box.y - 232 - 16)

                percent value whole =
                    String.fromFloat (100 * value / toFloat (max 1 whole)) ++ "%"

                label =
                    "Pin " ++ String.fromInt composer.number ++ ": what should change here?"

                field =
                    Html.textarea
                        [ class "br-field"
                        , attribute "data-composer" "1"
                        , attribute "rows" "2"
                        , attribute "aria-label" "What should change here?"
                        , attribute "placeholder" "What should change here?"
                        , attribute "autofocus" ""
                        , property "value" (Json.Encode.string composer.draft)
                        , Html.Events.onInput composer.typed
                        , Html.Events.custom "keydown"
                            (Json.Decode.map2 Tuple.pair (Json.Decode.field "key" Json.Decode.string) (Json.Decode.field "shiftKey" Json.Decode.bool)
                                |> Json.Decode.andThen
                                    (\( key, shifted ) ->
                                        case ( key, shifted ) of
                                            ( "Enter", False ) ->
                                                Json.Decode.succeed { message = composer.send, stopPropagation = True, preventDefault = True }

                                            ( "Escape", _ ) ->
                                                Json.Decode.succeed { message = composer.cancel, stopPropagation = True, preventDefault = True }

                                            _ ->
                                                Json.Decode.fail key
                                    )
                            )
                        ]
                        []

                chips =
                    Html.div [ class "br-chips", attribute "role" "group", attribute "aria-label" "Sent with your words" ]
                        (case composer.chips of
                            [] ->
                                [ Html.span [ class "br-chips-none" ] [ Html.text "Only your words go, with no element" ] ]

                            some ->
                                List.map
                                    (\each ->
                                        Html.span [ class "br-chip-part" ]
                                            [ Ui.Os.glyph each.glyph
                                            , Html.span
                                                [ class
                                                    (case each.mono of
                                                        Code ->
                                                            "br-chip-label br-mono"

                                                        Plain ->
                                                            "br-chip-label"
                                                    )
                                                ]
                                                [ Html.text each.label ]
                                            , Html.button [ class "br-chip-x", attribute "type" "button", attribute "aria-label" each.removeLabel, Html.Events.onClick each.remove ] [ Ui.Os.glyph "close" ]
                                            ]
                                    )
                                    some
                        )

                head extra =
                    Html.div [ class "br-composer-head" ]
                        (Html.span [ class "br-mark", attribute "data-ink" (Ui.Chat.inkOf composer.ink) ] [ Html.text (String.fromInt composer.number) ]
                            :: Html.span [ class "br-composer-name" ] [ Html.text composer.name ]
                            :: extra
                        )
            in
            case screen.form of
                Wide ->
                    Html.section
                        [ class "br-composer"
                        , attribute "role" "dialog"
                        , attribute "aria-label" label
                        , attribute "style" ("left: " ++ percent left screen.width ++ "; top: " ++ percent top screen.height)
                        , Html.Events.stopPropagationOn "pointerdown" (Json.Decode.succeed ( composer.typed composer.draft, True ))
                        ]
                        [ head []
                        , field
                        , chips
                        , Html.div [ class "br-composer-foot" ]
                            [ Html.span [ class "br-composer-keys" ] [ Html.text "Enter sends · Esc cancels" ]
                            , Html.button [ class "hs-ghost", attribute "type" "button", Html.Events.onClick composer.cancel ] [ Html.text "Cancel" ]
                            , Html.button [ class "hs-primary br-send", attribute "type" "button", Html.Events.onClick composer.send ] [ Html.text "Send" ]
                            ]
                        ]

                Narrow ->
                    Html.section [ class "br-composer br-rise", attribute "data-sheet" "1", attribute "role" "dialog", attribute "aria-label" label ]
                        ([ Html.span [ class "br-handle", attribute "aria-hidden" "true" ] []
                         , head [ Html.button [ class "br-nav br-cancel", attribute "type" "button", attribute "aria-label" "Cancel", Html.Events.onClick composer.cancel ] [ Ui.Os.glyph "close" ] ]
                         ]
                            ++ (case composer.crumbs of
                                    [] ->
                                        []

                                    crumbs ->
                                        [ Html.nav [ class "br-crumbs", attribute "aria-label" "Pick the element around it or inside it" ]
                                            (List.indexedMap
                                                (\index crumb ->
                                                    Html.span [ class "br-crumb-step" ]
                                                        ((if index > 0 then
                                                            [ Html.span [ class "br-crumb-sep", attribute "aria-hidden" "true" ] [ Html.text "›" ] ]

                                                          else
                                                            []
                                                         )
                                                            ++ [ Html.button
                                                                    [ class "br-crumb"
                                                                    , attribute "type" "button"
                                                                    , attribute "aria-current"
                                                                        (case crumb.current of
                                                                            Here ->
                                                                                "true"

                                                                            Around ->
                                                                                "false"
                                                                        )
                                                                    , Html.Events.onClick crumb.pick
                                                                    ]
                                                                    [ Html.text crumb.label ]
                                                               ]
                                                        )
                                                )
                                                crumbs
                                            )
                                        ]
                               )
                            ++ [ chips
                               , field
                               , Html.div [ class "br-composer-foot" ]
                                    [ Html.button [ class "hs-secondary", attribute "type" "button", Html.Events.onClick composer.cancel ] [ Html.text "Cancel" ]
                                    , Html.button [ class "hs-primary br-send", attribute "type" "button", Html.Events.onClick composer.send ] [ Html.text "Send" ]
                                    ]
                               ]
                        )

        loupeOf screen loupe =
            let
                zoom =
                    2.6

                percent value whole =
                    String.fromFloat (100 * value / toFloat (max 1 whole)) ++ "%"
            in
            Html.span
                [ class "br-loupe-anchor"
                , attribute "data-ov" "loupe"
                , attribute "style" ("left: " ++ percent loupe.x screen.width ++ "; top: " ++ percent loupe.y screen.height)
                ]
                [ Html.span
                    [ class "br-loupe"
                    , attribute "aria-hidden" "true"
                    , attribute "style"
                        ("--zoom: "
                            ++ String.fromFloat zoom
                            ++ "; --at-x: "
                            ++ String.fromFloat (loupe.x / toFloat (max 1 screen.width))
                            ++ "; --at-y: "
                            ++ String.fromFloat (loupe.y / toFloat (max 1 screen.height))
                        )
                    ]
                    [ Html.span [ class "br-loupe-page" ]
                        (Maybe.withDefault (Html.text "") (Maybe.map (\image -> Html.img [ class "br-shot", attribute "src" image, attribute "alt" "" ] []) screen.frame)
                            :: List.map (overlay screen.width screen.height) loupe.overlays
                        )
                    ]
                ]

        glass screen =
            let
                at toMsg =
                    Json.Decode.map4 (\x y width height -> toMsg (x * toFloat screen.width / max 1 width) (y * toFloat screen.height / max 1 height))
                        (Json.Decode.field "offsetX" Json.Decode.float)
                        (Json.Decode.field "offsetY" Json.Decode.float)
                        (Json.Decode.at [ "target", "clientWidth" ] Json.Decode.float)
                        (Json.Decode.at [ "target", "clientHeight" ] Json.Decode.float)

                pressing =
                    Json.Decode.field "altKey" Json.Decode.bool
                        |> Json.Decode.andThen
                            (\option ->
                                if option then
                                    at screen.glass.optioned

                                else
                                    at screen.glass.pressed
                            )

                wheel =
                    Json.Decode.map3 (\toMsg dx dy -> ( toMsg dx dy, True ))
                        (at screen.glass.wheeled)
                        (Json.Decode.field "deltaX" Json.Decode.float)
                        (Json.Decode.field "deltaY" Json.Decode.float)

                keyed =
                    Json.Decode.map4 (\key meta ctrl alt -> ( key, meta || (ctrl && not alt) ))
                        (Json.Decode.field "key" Json.Decode.string)
                        (Json.Decode.field "metaKey" Json.Decode.bool)
                        (Json.Decode.field "ctrlKey" Json.Decode.bool)
                        (Json.Decode.field "altKey" Json.Decode.bool)
                        |> Json.Decode.andThen
                            (\( key, shortcut ) ->
                                if shortcut then
                                    Json.Decode.fail "a shortcut"

                                else
                                    Json.Decode.succeed ( screen.glass.keyed key, True )
                            )

                chorded =
                    Json.Decode.at [ "detail", "chord" ] Json.Decode.string
                        |> Json.Decode.andThen
                            (\chord ->
                                case chord of
                                    "select_all" ->
                                        Json.Decode.succeed SelectAll

                                    "undo" ->
                                        Json.Decode.succeed Undo

                                    "redo" ->
                                        Json.Decode.succeed Redo

                                    "copy" ->
                                        Json.Decode.succeed Copy

                                    "cut" ->
                                        Json.Decode.succeed Cut

                                    other ->
                                        Json.Decode.fail other
                            )
            in
            Html.node "x-page-hand"
                [ class "br-glass"
                , attribute "tabindex" "0"
                , attribute "role" "application"
                , attribute "aria-label" "The page"
                , Html.Events.on "pointermove" (at screen.glass.moved)
                , Html.Events.on "pointerdown" pressing
                , Html.Events.on "pointerup" (at screen.glass.released)
                , Html.Events.on "pointerleave" (Json.Decode.succeed screen.glass.left)
                , Html.Events.preventDefaultOn "wheel" wheel
                , Html.Events.preventDefaultOn "keydown" keyed
                , Html.Events.on "page-chord" (Json.Decode.map screen.glass.chorded chorded)
                , Html.Events.on "page-pasted" (Json.Decode.map screen.glass.pasted (Json.Decode.at [ "detail", "text" ] Json.Decode.string))
                , Html.Events.preventDefaultOn "contextmenu" (Json.Decode.succeed ( screen.glass.left, True ))
                ]
                []

        form =
            case shown.form of
                Wide ->
                    "wide"

                Narrow ->
                    "narrow"

        pressed =
            case shown.pointing of
                PointOn ->
                    "true"

                PointOff ->
                    "false"

        navButton label glyph msg =
            Html.button [ class "br-nav", attribute "type" "button", attribute "aria-label" label, Html.Events.onClick msg ] [ Ui.Os.glyph glyph ]

        driving =
            case shown.driver of
                NobodyDrives ->
                    Html.span [ class "br-driver", attribute "data-driver" "nobody" ] [ Html.span [ class "br-dot" ] [], Html.text "Nobody is driving" ]

                AgentDrives agent ->
                    Html.span [ class "br-driver", attribute "data-driver" "agent" ]
                        [ Html.span [ class "br-dot" ] []
                        , Html.text
                            (agent
                                ++ (case shown.form of
                                        Wide ->
                                            " is driving"

                                        Narrow ->
                                            " is driving · touch the page to take it"
                                   )
                            )
                        ]

                YouDrive you ->
                    Html.span [ class "br-driver", attribute "data-driver" "you" ] [ Html.span [ class "br-dot" ] [], Html.text ("You are driving · " ++ you.agent ++ " waits") ]

                OtherDrives name ->
                    Html.span [ class "br-driver", attribute "data-driver" "other" ] [ Html.span [ class "br-dot" ] [], Html.text (name ++ " is driving") ]

        handBack =
            case shown.driver of
                YouDrive you ->
                    [ Html.button [ class "hs-primary br-hand", attribute "type" "button", Html.Events.onClick you.handBack ] [ Html.text "Hand back" ] ]

                _ ->
                    []

        faces =
            case shown.faces of
                [] ->
                    []

                people ->
                    [ Html.span [ class "br-faces" ] (List.map (Ui.Os.person Ui.Os.Face24) people) ]

        address =
            Html.form [ class "br-url", Html.Events.onSubmit shown.go ]
                [ Ui.Os.glyph "locked"
                , Html.input
                    [ class "br-url-field"
                    , attribute "aria-label" "Address"
                    , attribute "spellcheck" "false"
                    , attribute "autocomplete" "off"
                    , attribute "placeholder" "Type an address, such as localhost:3000"
                    , property "value" (Json.Encode.string shown.address)
                    , Html.Events.onInput shown.typeAddress
                    ]
                    []
                , if String.isEmpty shown.about then
                    Html.text ""

                  else
                    Html.span [ class "br-url-about" ] [ Html.text shown.about ]
                ]

        bar =
            case shown.form of
                Wide ->
                    Html.div [ class "br-bar", attribute "role" "toolbar", attribute "aria-label" "Page" ]
                        ([ navButton "Back" "chevron--left" shown.back
                         , navButton "Forward" "chevron--right" shown.forward
                         , navButton "Reload" "renew" shown.reload
                         , Html.button [ class "br-point", attribute "type" "button", attribute "aria-pressed" pressed, attribute "aria-label" "Point at something, ⌘⇧C", attribute "aria-keyshortcuts" "Meta+Shift+C", Html.Events.onClick shown.point ]
                            [ Ui.Os.glyph "cursor--1", Html.text "Point", Html.span [ class "br-kbd", attribute "aria-hidden" "true" ] [ Html.text "⌘⇧C" ] ]
                         , address
                         ]
                            ++ faces
                            ++ [ driving ]
                            ++ handBack
                        )

                Narrow ->
                    Html.div [ class "br-bar", attribute "role" "toolbar", attribute "aria-label" "Page" ]
                        [ navButton "Back" "chevron--left" shown.back
                        , navButton "Reload" "renew" shown.reload
                        , address
                        , Html.button [ class "br-nav br-touch", attribute "type" "button", attribute "aria-pressed" pressed, attribute "aria-label" "Point at something", Html.Events.onClick shown.point ] [ Ui.Os.glyph "touch--1" ]
                        ]

        hint =
            case ( shown.pointing, shown.composer, shown.form ) of
                ( PointOn, Nothing, Wide ) ->
                    [ Html.p [ class "br-hint", attribute "role" "status" ]
                        [ Ui.Os.glyph "cursor--1", Html.span [ class "br-hint-lead" ] [ Html.text "Point at something:" ], Html.text "click to pin it, or drag across a region", Html.span [ class "br-kbd" ] [ Html.text "· Esc stops" ] ]
                    ]

                ( PointOn, Nothing, Narrow ) ->
                    [ Html.p [ class "br-hint", attribute "role" "status" ]
                        [ Ui.Os.glyph "touch--1", Html.span [ class "br-hint-words" ] [ Html.text "Press and hold to pick · drag for a region" ], Html.button [ class "hs-ghost", attribute "type" "button", Html.Events.onClick shown.hint ] [ Html.text "Done" ] ]
                    ]

                _ ->
                    []

        chip =
            case ( shown.form, shown.pointing ) of
                ( Narrow, PointOff ) ->
                    [ Html.p [ class "br-chip" ] (driving :: List.map (\you -> Html.button [ class "hs-ghost", attribute "type" "button", Html.Events.onClick you ] [ Html.text "Hand back" ]) (handOf shown.driver)) ]

                _ ->
                    []

        handOf driver =
            case driver of
                YouDrive you ->
                    [ you.handBack ]

                _ ->
                    []

        hand =
            case shown.hand of
                Arrow ->
                    "arrow"

                Crosshair ->
                    "crosshair"

                Holding ->
                    "holding"

        page =
            Html.div
                [ class "br-page"
                , attribute "data-page" form
                , attribute "data-hand" hand
                , attribute "style" ("aspect-ratio: " ++ String.fromInt shown.width ++ " / " ++ String.fromInt shown.height ++ "; --br-ratio: " ++ String.fromFloat (toFloat shown.width / toFloat (max 1 shown.height)))
                ]
                (Maybe.withDefault (Html.p [ class "br-blank" ] [ Html.text "No page yet. Type an address above, or ask an agent to open one." ])
                    (Maybe.map (\image -> Html.img [ class "br-shot", attribute "src" image, attribute "alt" ("The page at " ++ shown.address), attribute "draggable" "false" ] []) shown.frame)
                    :: glass shown
                    :: List.map (overlay shown.width shown.height) shown.overlays
                    ++ Maybe.withDefault [] (Maybe.map (\loupe -> [ loupeOf shown loupe ]) shown.loupe)
                    ++ (case shown.form of
                            Wide ->
                                Maybe.withDefault [] (Maybe.map (\composer -> [ composerOf shown composer ]) shown.composer)

                            Narrow ->
                                []
                       )
                )

        drawn =
            case shown.form of
                Wide ->
                    Html.div [ class "br-stage", id stage ] (hint ++ [ page, Html.span [ class "br-fps" ] [ Html.text shown.screencast ] ])

                Narrow ->
                    page

        tabs =
            Html.div [ class "br-tabs", attribute "role" "tablist" ]
                (List.map
                    (\tab ->
                        Html.button
                            [ class "br-tab"
                            , attribute "type" "button"
                            , attribute "role" "tab"
                            , attribute "aria-selected"
                                (case tab.current of
                                    Here ->
                                        "true"

                                    Around ->
                                        "false"
                                )
                            , Html.Events.onClick tab.pick
                            ]
                            [ Html.text tab.label ]
                    )
                    shown.tabs
                )

        pinsList =
            case ( shown.form, shown.pins ) of
                ( Wide, _ :: _ ) ->
                    [ Html.section [ class "br-pins", attribute "aria-label" "Pins" ]
                        (Html.p [ class "br-pins-head" ] [ Html.text ("Pins · " ++ String.fromInt (List.length shown.pins) ++ " open") ] :: List.map (pinRow shown.form) shown.pins)
                    ]

                _ ->
                    []
    in
    case shown.form of
        Wide ->
            Html.section [ class "br-app", attribute "data-form" form, attribute "aria-label" "Browser" ]
                [ Html.div [ class "br-main" ] [ bar, drawn ]
                , Html.aside [ class "br-aside", attribute "aria-label" "What happens in the browser" ]
                    (pinsList ++ [ tabs, Html.div [ class "br-panel", attribute "role" "tabpanel" ] (panelOf shown.form shown.panel) ])
                ]

        Narrow ->
            Html.section [ class "br-app", attribute "data-form" form, attribute "aria-label" "Browser" ]
                ([ Html.header [ class "br-head" ]
                    [ Maybe.withDefault (Html.span [] []) (Maybe.map (\toChat -> Html.button [ class "br-back", attribute "type" "button", Html.Events.onClick toChat ] [ Html.text "‹ Chat" ]) shown.toChat)
                    , Html.span [ class "br-head-title" ] [ Html.text shown.title ]
                    , Html.span [ class "br-faces" ] (List.map (Ui.Os.person Ui.Os.Face24) shown.faces)
                    ]
                 , bar
                 ]
                    ++ hint
                    ++ chip
                    ++ [ drawn
                       , Html.div
                            [ class "br-sheet"
                            , attribute "data-under"
                                (case shown.composer of
                                    Just _ ->
                                        "composer"

                                    Nothing ->
                                        "none"
                                )
                            ]
                            [ Html.span [ class "br-handle", attribute "aria-hidden" "true" ] [], tabs, Html.div [ class "br-panel", attribute "role" "tabpanel" ] (panelOf shown.form shown.panel) ]
                       ]
                    ++ Maybe.withDefault [] (Maybe.map (\composer -> [ composerOf shown composer ]) shown.composer)
                )


placed : Int -> Int -> Box -> List (Html.Attribute msg)
placed width height box =
    let
        percent value whole =
            String.fromFloat (100 * value / toFloat (max 1 whole)) ++ "%"
    in
    [ attribute "style"
        ("left: "
            ++ percent box.x width
            ++ "; top: "
            ++ percent box.y height
            ++ "; width: "
            ++ percent box.width width
            ++ "; height: "
            ++ percent box.height height
        )
    ]


overlay : Int -> Int -> Overlay -> Html msg
overlay width height drawn =
    case drawn of
        Outlined outlined ->
            Html.span
                (class "br-outline"
                    :: attribute "data-ink" (Ui.Chat.inkOf outlined.ink)
                    :: attribute "data-ov" "box"
                    :: attribute "data-line"
                        (case outlined.line of
                            Solid ->
                                "solid"

                            Dashed ->
                                "dashed"
                        )
                    :: placed width height outlined.box
                )
                []

        Tagged tagged ->
            Html.span
                (class "br-tag-anchor"
                    :: attribute "data-above"
                        (if tagged.box.y >= 28 then
                            "above"

                         else
                            "below"
                        )
                    :: attribute "data-side"
                        (if tagged.box.x + 240 > toFloat width then
                            "right"

                         else
                            "left"
                        )
                    :: placed width height tagged.box
                )
                [ Html.span [ class "br-tag", attribute "data-ink" (Ui.Chat.inkOf tagged.ink), attribute "data-ov" "tag" ] [ Html.text tagged.text ] ]

        Pinned pinned ->
            Html.span (class "br-mark-anchor" :: placed width height pinned.box)
                [ Html.span [ class "br-mark", attribute "data-ink" (Ui.Chat.inkOf pinned.ink), attribute "data-ov" "mark" ] [ Html.text (String.fromInt pinned.number) ] ]

        Pointer pointer ->
            Html.span (class "br-pointer-anchor" :: placed width height { x = pointer.x, y = pointer.y, width = 0, height = 0 })
                [ Html.span [ class "br-pointer", attribute "data-ink" (Ui.Chat.inkOf pointer.ink), attribute "data-ov" "pointer" ] [ Ui.Os.glyph "cursor--1" ]
                , Html.span [ class "br-pointer-name", attribute "data-ink" (Ui.Chat.inkOf pointer.ink), attribute "data-ov" "name" ] [ Html.text pointer.name ]
                ]

        Ring ring ->
            Html.span (class "br-ring-anchor" :: placed width height { x = ring.x, y = ring.y, width = 0, height = 0 })
                [ Html.span [ class "br-ring", attribute "data-ink" (Ui.Chat.inkOf ring.ink), attribute "data-ov" "ring" ] [] ]


pinRow : Form -> PinRow msg -> Html msg
pinRow form row =
    Html.div [ class "br-pin", attribute "data-pin" (String.fromInt row.number) ]
        [ Html.span [ class "br-mark", attribute "data-ink" (Ui.Chat.inkOf row.ink) ] [ Html.text (String.fromInt row.number) ]
        , Html.span [ class "br-pin-text" ]
            [ Html.span [ class "br-pin-who", attribute "data-ink" (Ui.Chat.inkOf row.ink) ] [ Html.text (row.name ++ " · "), Html.span [ class "br-mono" ] [ Html.text row.selector ] ]
            , Html.span [ class "br-pin-words" ] [ Html.text row.words ]
            , Html.span [ class "br-pin-status" ]
                (Html.text row.status
                    :: (case ( form, row.chat ) of
                            ( Wide, Just chat ) ->
                                [ Html.button [ class "br-link", attribute "type" "button", Html.Events.onClick chat ] [ Html.text "Open the chat" ] ]

                            _ ->
                                []
                       )
                )
            ]
        , Maybe.withDefault (Html.text "") (Maybe.map (\resolve -> Html.button [ class "hs-ghost br-resolve", attribute "type" "button", Html.Events.onClick resolve ] [ Html.text "Resolve" ]) row.resolve)
        ]


{-| The live panel in a chat: the page as it is now (pressing it opens the app), its address, the step being taken, who drives, and Open, Hand back and Stop.
-}
type alias Live msg =
    { form : Form
    , frame : Maybe String
    , width : Int
    , height : Int
    , marks : List Overlay
    , address : String
    , step : String
    , driving : String
    , yours : Maybe msg
    , open : msg
    , stop : Maybe msg
    }


live : Live msg -> Html msg
live shown =
    Html.section [ class "br-live", attribute "data-form"
            (case shown.form of
                Wide ->
                    "wide"

                Narrow ->
                    "narrow"
            ), attribute "aria-label" "The browser, live" ]
        [ Html.button [ class "br-live-shot", attribute "type" "button", attribute "aria-label" "Open the browser full screen", Html.Events.onClick shown.open ]
            [ Html.span [ class "br-live-page", attribute "style" ("aspect-ratio: " ++ String.fromInt shown.width ++ " / " ++ String.fromInt shown.height) ]
                (Maybe.withDefault (Html.span [ class "br-blank" ] [ Html.text "No page yet" ]) (Maybe.map (\image -> Html.img [ class "br-shot", attribute "src" image, attribute "alt" "" ] []) shown.frame)
                    :: List.map (overlay shown.width shown.height) shown.marks
                )
            ]
        , Html.div [ class "br-live-body" ]
            [ Html.p [ class "br-live-url" ] [ Ui.Os.glyph "locked", Html.span [ class "br-mono" ] [ Html.text shown.address ] ]
            , Html.p [ class "br-live-step" ] [ Html.text shown.step ]
            , Html.p
                [ class "br-live-driver"
                , attribute "data-driver"
                    (case shown.yours of
                        Just _ ->
                            "you"

                        Nothing ->
                            "agent"
                    )
                ]
                [ Html.text shown.driving ]
            , Html.div [ class "br-live-actions" ]
                ([ Html.button [ class "hs-secondary", attribute "type" "button", Html.Events.onClick shown.open ] [ Html.text "Open" ] ]
                    ++ Maybe.withDefault [] (Maybe.map (\handBack -> [ Html.button [ class "hs-primary", attribute "type" "button", Html.Events.onClick handBack ] [ Html.text "Hand back" ] ]) shown.yours)
                    ++ Maybe.withDefault [] (Maybe.map (\stop -> [ Html.button [ class "br-stop", attribute "type" "button", Html.Events.onClick stop ] [ Html.span [ class "br-stop-square", attribute "aria-hidden" "true" ] [], Html.text "Stop" ] ]) shown.stop)
                )
            ]
        ]


{-| A pin as the chat shows it: the crop with its mark, the selector, where it was picked and what went with it, the words, and what pressing it does.
-}
type alias PinCard msg =
    { number : Int
    , ink : Ui.Os.Colour
    , crop : Maybe String
    , selector : String
    , place : String
    , parts : String
    , words : String
    , show : msg
    }


pinCard : PinCard msg -> Html msg
pinCard card =
    Html.div [ class "br-said", attribute "data-ink" (Ui.Chat.inkOf card.ink), attribute "data-pin" (String.fromInt card.number) ]
        ([ Html.button [ class "br-card", attribute "type" "button", attribute "aria-label" ("Pin " ++ String.fromInt card.number ++ ", " ++ card.selector ++ ": show it in the browser"), Html.Events.onClick card.show ]
            [ Html.span [ class "br-crop", attribute "aria-hidden" "true" ]
                [ Maybe.withDefault (Html.text "") (Maybe.map (\file -> Html.node "x-chat-image" [ class "br-crop-image", attribute "file" file, attribute "alt" "" ] []) card.crop)
                , Html.span [ class "br-mark", attribute "data-ink" (Ui.Chat.inkOf card.ink) ] [ Html.text (String.fromInt card.number) ]
                ]
            , Html.span [ class "br-card-text" ]
                [ Html.span [ class "br-mono br-card-selector" ] [ Html.text card.selector ]
                , Html.span [ class "br-card-place" ] [ Html.text card.place ]
                , Html.span [ class "br-card-parts" ] [ Html.text card.parts ]
                ]
            ]
         ]
            ++ (if String.isEmpty card.words then
                    []

                else
                    [ Html.span [ class "br-said-words" ] [ Html.text card.words ] ]
               )
        )


{-| Whether a pin waits on the page with Show it and Resolve (Resolve only for who may), or is resolved.
-}
type PinState msg
    = Open { show : msg, resolve : Maybe msg }
    | Resolved


pinLine : Mark -> PinState msg -> Html msg
pinLine mark state =
    case state of
        Open open ->
            Html.p [ class "br-pinline", attribute "data-pin-line" (String.fromInt mark.number) ]
                ([ Html.span [ class "br-mark", attribute "data-ink" (Ui.Chat.inkOf mark.ink) ] [ Html.text (String.fromInt mark.number) ]
                 , Html.span [ class "br-pinline-text" ] [ Html.text ("Pin " ++ String.fromInt mark.number ++ " stays on the page until it’s resolved.") ]
                 , Html.button [ class "br-link", attribute "type" "button", Html.Events.onClick open.show ] [ Html.text "Show it" ]
                 ]
                    ++ Maybe.withDefault [] (Maybe.map (\resolve -> [ Html.button [ class "br-link", attribute "type" "button", Html.Events.onClick resolve ] [ Html.text "Resolve" ] ]) open.resolve)
                )

        Resolved ->
            Html.p [ class "br-pinline", attribute "data-pin-line" (String.fromInt mark.number), attribute "data-resolved" "" ]
                [ Html.span [ class "br-mark", attribute "data-ink" "gray" ] [ Html.text (String.fromInt mark.number) ]
                , Html.span [ class "br-pinline-text" ] [ Html.text ("Pin " ++ String.fromInt mark.number ++ " is resolved.") ]
                ]
