module Browsing exposing (After(..), Model, Msg(..), Pace(..), Room, address, empty, entered, keys, live, pinLines, pinned, replied, resumed, update, view)

{-| The shared browser as the shell drives it: the page the core's screencast sends (asked for again as each frame lands), what the person's hand does on it (drives the page, or points at something and pins it with words for the chat), everyone's pins on it, and its logs.
-}

import Html exposing (Html)
import Json.Decode
import Protocol
import Ui.Browser
import Ui.Chat
import Ui.Os


{-| The browser as this screen knows it.
-}
type alias Model =
    { project : Maybe String
    , awaited : List (Maybe String)
    , frame : Maybe Frame
    , address : Address
    , point : Point
    , hovering : Hovering
    , pressed : Pressed
    , pins : List Pinned
    , tab : Tab
    , fitted : Maybe { width : Int, height : Int }
    , logs : Maybe { console : List Protocol.BrowserLine, network : List Protocol.BrowserRequest, sites : List Protocol.BrowserSite }
    }


type alias Frame =
    { project : Maybe String, seq : Int, image : Maybe String, width : Int, height : Int, url : String, title : String, driver : Protocol.BrowserDriver, pointers : List Protocol.BrowserPointer, marks : List Protocol.BrowserMark, pins : Int, console : Int, network : Int }


{-| The address field: following the page, or what the person types.
-}
type Address
    = Following
    | Typing String


{-| Point at something: off, aiming (with what is under the hand), a pick asked for and what follows it, or the composer for what was picked.
-}
type Point
    = Off
    | Aiming (Maybe Protocol.BrowserOutline)
    | Asked Follow
    | Composing { pick : Protocol.PagePick, draft : String, parts : List Protocol.BrowserPart }


{-| What follows a pick: the composer (keeping words typed before), or sending the element straight with no words.
-}
type Follow
    = Compose String
    | Straight { session : Protocol.SessionRef, addressed : Maybe String }


{-| Whether a hover is out to the core, and the one to send when it answers.
-}
type Hovering
    = Settled
    | Out
    | OutThen { x : Float, y : Float, aim : Protocol.BrowserAim }


{-| The hand on the page: up, pressed at a point, or dragging a region from a point.
-}
type Pressed
    = Up
    | Down { x : Float, y : Float, at : { x : Float, y : Float } }
    | Banding { x : Float, y : Float, at : { x : Float, y : Float } }


type alias Pinned =
    { pin : Protocol.PagePin, state : PinState }


type PinState
    = PinOpen
    | PinResolved


type Tab
    = PinsTab
    | StepsTab
    | ConsoleTab
    | NetworkTab
    | SitesTab


type Msg
    = AddressTyped String
    | AddressGone
    | Navigated Protocol.BrowserGo
    | PointToggled
    | PointStopped
    | Moved Float Float
    | Pressed Float Float
    | Optioned Float Float
    | Released Float Float
    | Left
    | Wheeled Float Float Float Float
    | Keyed String
    | Chorded Ui.Browser.Chord
    | Pasted String
    | Drafted String
    | Dropped Protocol.BrowserPart
    | Crumbed Int
    | Cancelled
    | Sent
    | Tabbed Tab
    | HandedBack
    | Resolved Int
    | SignedOut String
    | Forgot
    | Shown Int
    | Opened
    | Chatted Protocol.SessionRef
    | Measured (Maybe { width : Int, height : Int })


{-| Where the screen goes after a message: nowhere, to the chat the pin went to, or to the browser app.
-}
type After
    = Stay
    | ToChat Protocol.SessionRef
    | ToApp


{-| Who looks at the browser and where pins go: this person, how to colour anyone, the chat a pin goes to and the agent it is for, the steps the agent took in it, the form.
-}
type alias Room =
    { me : String
    , ink : String -> Ui.Os.Colour
    , people : List Ui.Os.Person
    , session : Maybe Protocol.SessionRef
    , addressed : Maybe String
    , agent : String
    , steps : List String
    , pace : Pace
    , form : Ui.Browser.Form
    }


{-| Whether the chat's agent is at work now.
-}
type Pace
    = AtWork
    | AtRest


empty : Model
empty =
    { project = Nothing, awaited = [], frame = Nothing, address = Following, point = Off, hovering = Settled, pressed = Up, pins = [], tab = StepsTab, fitted = Nothing, logs = Nothing }


{-| Turns to the browser of a project (`Nothing` for this window's): its pins are asked for, and its next frame unless one is on its way.
-}
entered : Maybe String -> Model -> ( Model, List Protocol.Command )
entered project model =
    ( { empty | project = project, awaited = project :: List.filter (\known -> known /= project) model.awaited }
    , Protocol.BrowserPins {}
        :: (if List.member project model.awaited then
                []

            else
                [ Protocol.BrowserLook { after = 0 } ]
           )
    )


{-| Asks again after the socket came back, keeping what the person was doing.
-}
resumed : Model -> ( Model, List Protocol.Command )
resumed model =
    ( { model | awaited = [ model.project ] }, [ Protocol.BrowserPins {}, Protocol.BrowserLook { after = 0 } ] )


replied : Protocol.Reply -> Model -> Maybe ( Model, List Protocol.Command )
replied reply model =
    let
        everyPart pick =
            Protocol.PartSelector
                :: List.filterMap identity
                    [ if String.isEmpty pick.html then
                        Nothing

                      else
                        Just Protocol.PartHtml
                    , if String.isEmpty pick.styles then
                        Nothing

                      else
                        Just Protocol.PartStyles
                    , if String.isEmpty pick.crop then
                        Nothing

                      else
                        Just Protocol.PartCrop
                    , Maybe.map (\_ -> Protocol.PartSource) pick.source
                    ]
    in
    case reply of
        Protocol.BrowserFrame frame ->
            if frame.project /= model.project then
                Just ( { model | awaited = List.filter (\known -> known /= frame.project) model.awaited }, [] )

            else
            let
                pinsAsked =
                    if Maybe.map .pins model.frame == Just frame.pins then
                        []

                    else
                        [ Protocol.BrowserPins {} ]

                logsAsked =
                    case ( model.tab, model.frame ) of
                        ( StepsTab, _ ) ->
                            []

                        ( PinsTab, _ ) ->
                            []

                        ( _, Just before ) ->
                            if before.console /= frame.console || before.network /= frame.network then
                                [ Protocol.BrowserLogs {} ]

                            else
                                []

                        ( _, Nothing ) ->
                            [ Protocol.BrowserLogs {} ]
            in
            Just
                ( { model
                    | frame =
                        Just
                            (Maybe.withDefault frame
                                (Maybe.andThen
                                    (\before ->
                                        Maybe.map (\image -> { frame | image = Just image, width = before.width, height = before.height })
                                            (Maybe.withDefault before.image (Maybe.map (\_ -> Nothing) frame.image))
                                    )
                                    model.frame
                                )
                            )
                  }
                , Protocol.BrowserLook { after = frame.seq } :: pinsAsked ++ logsAsked
                )

        Protocol.BrowserHit hit ->
            let
                point =
                    case model.point of
                        Aiming _ ->
                            Aiming hit.outline

                        other ->
                            other
            in
            case model.hovering of
                OutThen next ->
                    Just ( { model | point = point, hovering = Out }, [ Protocol.BrowserHover next ] )

                _ ->
                    Just ( { model | point = point, hovering = Settled }, [] )

        Protocol.BrowserPicked picked ->
            case model.point of
                Asked (Compose draft) ->
                    Just ( { model | point = Composing { pick = picked.pick, draft = draft, parts = everyPart picked.pick } }, [] )

                Asked (Straight straight) ->
                    Just ( { model | point = Aiming Nothing }, [ Protocol.BrowserPin { words = "", parts = everyPart picked.pick, session = straight.session, addressed = straight.addressed } ] )

                _ ->
                    Just ( model, [] )

        Protocol.BrowserPinnedAll known ->
            Just
                ( if known.project /= model.project then
                    model

                  else
                    { model
                    | pins =
                        List.map
                            (\one ->
                                { pin = one.pin
                                , state = Maybe.withDefault PinOpen (Maybe.map (\_ -> PinResolved) one.resolved)
                                }
                            )
                            known.pins
                  }
                , []
                )

        Protocol.BrowserLogged logs ->
            Just ( { model | logs = Just logs }, [] )

        _ ->
            Nothing


update : Room -> Msg -> Model -> ( Model, List Protocol.Command, After )
update room msg model =
    let
        hover x y aim =
            case model.hovering of
                Settled ->
                    ( { model | hovering = Out }, [ Protocol.BrowserHover { x = x, y = y, aim = aim } ], Stay )

                _ ->
                    ( { model | hovering = OutThen { x = x, y = y, aim = aim } }, [], Stay )

        box from x y =
            { x = min from.x x, y = min from.y y, width = abs (x - from.x), height = abs (y - from.y) }

        pickAt follow at =
            ( { model | point = Asked follow, pressed = Up }, [ Protocol.BrowserPick { at = at } ], Stay )
    in
    case msg of
        AddressTyped typed ->
            ( { model | address = Typing typed }, [], Stay )

        AddressGone ->
            case model.address of
                Typing typed ->
                    if String.isEmpty (String.trim typed) then
                        ( model, [], Stay )

                    else
                        ( { model | address = Following }, [ Protocol.BrowserOpen { url = String.trim typed } ], Stay )

                Following ->
                    ( model, [], Stay )

        Navigated go ->
            ( model, [ Protocol.BrowserGo { go = go } ], Stay )

        PointToggled ->
            case model.point of
                Off ->
                    ( { model | point = Aiming Nothing, pressed = Up }, [], Stay )

                _ ->
                    ( { model | point = Off, pressed = Up }, [], Stay )

        PointStopped ->
            case model.point of
                Composing _ ->
                    ( { model | point = Aiming Nothing, pressed = Up }, [], Stay )

                _ ->
                    ( { model | point = Off, pressed = Up }, [], Stay )

        Moved x y ->
            case ( model.point, model.pressed ) of
                ( Aiming _, Down down ) ->
                    if abs (x - down.x) + abs (y - down.y) > 8 then
                        let
                            ( hovered, commands, after ) =
                                hover x y (Protocol.AimBanding { box = box down x y })
                        in
                        ( { hovered | pressed = Banding { x = down.x, y = down.y, at = { x = x, y = y } } }, commands, after )

                    else
                        let
                            ( hovered, commands, after ) =
                                hover x y Protocol.AimPicking
                        in
                        ( { hovered | pressed = Down { down | at = { x = x, y = y } } }, commands, after )

                ( Aiming _, Banding band ) ->
                    let
                        ( hovered, commands, after ) =
                            hover x y (Protocol.AimBanding { box = box band x y })
                    in
                    ( { hovered | pressed = Banding { band | at = { x = x, y = y } } }, commands, after )

                ( Aiming _, Up ) ->
                    hover x y Protocol.AimPicking

                ( Off, Down _ ) ->
                    ( model, [ Protocol.BrowserInput { input = Protocol.InputMove { x = x, y = y } } ], Stay )

                ( Off, _ ) ->
                    hover x y Protocol.AimPointing

                _ ->
                    ( model, [], Stay )

        Pressed x y ->
            case model.point of
                Aiming _ ->
                    let
                        ( hovered, commands, after ) =
                            hover x y Protocol.AimPicking
                    in
                    ( { hovered | pressed = Down { x = x, y = y, at = { x = x, y = y } } }, commands, after )

                Off ->
                    ( { model | pressed = Down { x = x, y = y, at = { x = x, y = y } } }, [ Protocol.BrowserInput { input = Protocol.InputDown { x = x, y = y } } ], Stay )

                _ ->
                    ( model, [], Stay )

        Optioned x y ->
            case model.point of
                Aiming _ ->
                    case room.session of
                        Just session ->
                            pickAt (Straight { session = session, addressed = room.addressed }) (Protocol.AtPoint { x = x, y = y })

                        Nothing ->
                            pickAt (Compose "") (Protocol.AtPoint { x = x, y = y })

                _ ->
                    update room (Pressed x y) model

        Released x y ->
            case ( model.point, model.pressed ) of
                ( Aiming _, Down _ ) ->
                    pickAt (Compose "") (Protocol.AtPoint { x = x, y = y })

                ( Aiming _, Banding band ) ->
                    pickAt (Compose "") (Protocol.AtRegion { box = box band x y })

                ( Off, Down _ ) ->
                    ( { model | pressed = Up }, [ Protocol.BrowserInput { input = Protocol.InputUp { x = x, y = y } } ], Stay )

                _ ->
                    ( { model | pressed = Up }, [], Stay )

        Measured measured ->
            ( { model | fitted = measured }
            , if measured == model.fitted then
                []

              else
                Maybe.withDefault [] (Maybe.map (\size -> [ Protocol.BrowserFit size ]) measured)
            , Stay
            )

        Left ->
            case model.point of
                Aiming _ ->
                    ( { model | point = Aiming Nothing, pressed = Up }, [], Stay )

                _ ->
                    ( model, [], Stay )

        Wheeled x y dx dy ->
            case model.point of
                Off ->
                    ( model, [ Protocol.BrowserInput { input = Protocol.InputWheel { x = x, y = y, dx = dx, dy = dy } } ], Stay )

                _ ->
                    ( model, [], Stay )

        Chorded chord ->
            case model.point of
                Off ->
                    ( model
                    , [ case chord of
                            Ui.Browser.SelectAll ->
                                Protocol.BrowserInput { input = Protocol.InputEdit { edit = Protocol.EditSelectAll } }

                            Ui.Browser.Undo ->
                                Protocol.BrowserInput { input = Protocol.InputEdit { edit = Protocol.EditUndo } }

                            Ui.Browser.Redo ->
                                Protocol.BrowserInput { input = Protocol.InputEdit { edit = Protocol.EditRedo } }

                            Ui.Browser.Copy ->
                                Protocol.BrowserCopy { take = Protocol.TakeCopy }

                            Ui.Browser.Cut ->
                                Protocol.BrowserCopy { take = Protocol.TakeCut }
                      ]
                    , Stay
                    )

                _ ->
                    ( model, [], Stay )

        Pasted text ->
            case model.point of
                Off ->
                    ( model, [ Protocol.BrowserInput { input = Protocol.InputText { text = text } } ], Stay )

                _ ->
                    ( model, [], Stay )

        Keyed key ->
            case ( model.point, key ) of
                ( Off, _ ) ->
                    if String.length key == 1 then
                        ( model, [ Protocol.BrowserInput { input = Protocol.InputText { text = key } } ], Stay )

                    else
                        ( model, [ Protocol.BrowserInput { input = Protocol.InputKey { key = key } } ], Stay )

                ( _, "Escape" ) ->
                    update room PointStopped model

                _ ->
                    ( model, [], Stay )

        Drafted draft ->
            case model.point of
                Composing composing ->
                    ( { model | point = Composing { composing | draft = draft } }, [], Stay )

                _ ->
                    ( model, [], Stay )

        Dropped part ->
            case model.point of
                Composing composing ->
                    ( { model | point = Composing { composing | parts = List.filter (\kept -> kept /= part) composing.parts } }, [], Stay )

                _ ->
                    ( model, [], Stay )

        Crumbed node ->
            case model.point of
                Composing composing ->
                    pickAt (Compose composing.draft) (Protocol.AtNode { node = node })

                _ ->
                    ( model, [], Stay )

        Cancelled ->
            update room PointStopped model

        Sent ->
            case ( model.point, room.session ) of
                ( Composing composing, Just session ) ->
                    ( { model | point = Off, pressed = Up }
                    , [ Protocol.BrowserPin { words = String.trim composing.draft, parts = composing.parts, session = session, addressed = room.addressed } ]
                    , ToChat session
                    )

                _ ->
                    ( model, [], Stay )

        Tabbed tab ->
            case tab of
                StepsTab ->
                    ( { model | tab = tab }, [], Stay )

                PinsTab ->
                    ( { model | tab = tab }, [], Stay )

                _ ->
                    ( { model | tab = tab }, [ Protocol.BrowserLogs {} ], Stay )

        HandedBack ->
            ( model, [ Protocol.BrowserHandBack {} ], Stay )

        Resolved pin ->
            ( model, [ Protocol.BrowserResolve { pin = pin } ], Stay )

        SignedOut origin ->
            ( model, [ Protocol.BrowserForget { origin = Just origin }, Protocol.BrowserLogs {} ], Stay )

        Forgot ->
            ( model, [ Protocol.BrowserForget { origin = Nothing }, Protocol.BrowserLogs {} ], Stay )

        Shown number ->
            ( model
            , Maybe.withDefault []
                (Maybe.andThen
                    (\known ->
                        if Maybe.map .url model.frame == Just known.pin.url then
                            Nothing

                        else
                            Just [ Protocol.BrowserOpen { url = known.pin.url } ]
                    )
                    (List.head (List.filter (\known -> known.pin.pin == number) model.pins))
                )
            , ToApp
            )

        Opened ->
            ( model, [], ToApp )

        Chatted session ->
            ( { model | point = Off, pressed = Up }, [], ToChat session )


keys : Json.Decode.Decoder Msg
keys =
    Json.Decode.map3 (\key meta shift -> ( String.toLower key, meta, shift ))
        (Json.Decode.field "key" Json.Decode.string)
        (Json.Decode.map2 (||) (Json.Decode.field "metaKey" Json.Decode.bool) (Json.Decode.field "ctrlKey" Json.Decode.bool))
        (Json.Decode.field "shiftKey" Json.Decode.bool)
        |> Json.Decode.andThen
            (\chord ->
                case chord of
                    ( "c", True, True ) ->
                        Json.Decode.succeed PointToggled

                    ( "escape", False, _ ) ->
                        Json.Decode.succeed PointStopped

                    _ ->
                        Json.Decode.fail "not the browser's"
            )


address : Model -> Maybe String
address model =
    Maybe.map (\frame -> host frame.url) model.frame


host : String -> String
host url =
    String.replace "https://" "" (String.replace "http://" "" url)


pinOverlays : Room -> Maybe Frame -> List Pinned -> List Ui.Browser.Overlay
pinOverlays room frame pins =
    List.filterMap
        (\mark ->
            Maybe.andThen
                (\known ->
                    case known.state of
                        PinOpen ->
                            Just (Ui.Browser.Pinned { box = mark.box, ink = room.ink known.pin.by.name, number = mark.pin })

                        PinResolved ->
                            Nothing
                )
                (List.head (List.filter (\known -> known.pin.pin == mark.pin) pins))
        )
        (Maybe.withDefault [] (Maybe.map .marks frame))


view : (Msg -> msg) -> { title : String, toChat : Maybe msg } -> Room -> Model -> Html msg
view wrap chrome room model =
    let
        frame =
            model.frame

        width =
            Maybe.withDefault 960 (Maybe.map .width frame)

        height =
            Maybe.withDefault 600 (Maybe.map .height frame)

        mine =
            room.ink room.me

        outlined ink line outline =
            [ Ui.Browser.Outlined { box = outline.box, ink = ink, line = line }, Ui.Browser.Tagged { box = outline.box, ink = ink, text = outline.tag } ]

        regionLine target =
            case target of
                Protocol.BrowserRegion _ ->
                    Ui.Browser.Dashed

                Protocol.BrowserElement _ ->
                    Ui.Browser.Solid

        nextNumber =
            1 + Maybe.withDefault 0 (List.maximum (List.map (\known -> known.pin.pin) model.pins))

        aimed =
            case ( model.point, model.pressed ) of
                ( Aiming hit, Banding band ) ->
                    Ui.Browser.Outlined { box = { x = min band.x band.at.x, y = min band.y band.at.y, width = abs (band.at.x - band.x), height = abs (band.at.y - band.y) }, ink = mine, line = Ui.Browser.Dashed }
                        :: Maybe.withDefault [] (Maybe.map (\outline -> [ Ui.Browser.Tagged { box = outline.box, ink = mine, text = outline.tag } ]) hit)

                ( Aiming hit, _ ) ->
                    Maybe.withDefault [] (Maybe.map (outlined mine Ui.Browser.Solid) hit)

                ( Composing composing, _ ) ->
                    [ Ui.Browser.Outlined { box = composing.pick.box, ink = mine, line = regionLine composing.pick.target }
                    , Ui.Browser.Pinned { box = composing.pick.box, ink = mine, number = nextNumber }
                    ]

                _ ->
                    []

        others =
            List.concatMap
                (\pointer ->
                    if pointer.name == room.me then
                        []

                    else
                        Maybe.withDefault [] (Maybe.map (outlined (room.ink pointer.name) Ui.Browser.Solid) pointer.outline)
                            ++ [ Ui.Browser.Pointer { x = pointer.x, y = pointer.y, ink = room.ink pointer.name, name = pointer.name } ]
                )
                (Maybe.withDefault [] (Maybe.map .pointers frame))

        ringed =
            case ( room.form, model.point, model.pressed ) of
                ( Ui.Browser.Narrow, Aiming _, Down down ) ->
                    [ Ui.Browser.Ring { x = down.at.x, y = down.at.y, ink = mine } ]

                _ ->
                    []

        loupe =
            case ( room.form, model.point, model.pressed ) of
                ( Ui.Browser.Narrow, Aiming hit, Down down ) ->
                    Just { x = down.at.x, y = down.at.y, overlays = Maybe.withDefault [] (Maybe.map (outlined mine Ui.Browser.Solid) hit) }

                _ ->
                    Nothing

        openPins =
            List.filter (\known -> known.state == PinOpen) model.pins

        pinRows =
            List.map
                (\known ->
                    { number = known.pin.pin
                    , ink = room.ink known.pin.by.name
                    , name = known.pin.by.name
                    , selector = known.pin.selector
                    , words =
                        if String.isEmpty known.pin.words then
                            "No words, only the element"

                        else
                            known.pin.words
                    , status = "Sent to the chat ·"
                    , chat = Just (wrap (Chatted known.pin.session))
                    , resolve =
                        if known.pin.by.name == room.me then
                            Just (wrap (Resolved known.pin.pin))

                        else
                            Nothing
                    }
                )
                openPins

        current tab =
            if tab == model.tab then
                Ui.Browser.Here

            else
                Ui.Browser.Around

        counted label count =
            if count > 0 then
                label ++ " · " ++ String.fromInt count

            else
                label

        tabs =
            (case room.form of
                Ui.Browser.Narrow ->
                    [ { label = counted "Pins" (List.length openPins), current = current PinsTab, pick = wrap (Tabbed PinsTab) } ]

                Ui.Browser.Wide ->
                    []
            )
                ++ [ { label = "Steps", current = current StepsTab, pick = wrap (Tabbed StepsTab) }
                   , { label = counted "Console" (Maybe.withDefault 0 (Maybe.map .console frame)), current = current ConsoleTab, pick = wrap (Tabbed ConsoleTab) }
                   , { label = counted "Network" (Maybe.withDefault 0 (Maybe.map .network frame)), current = current NetworkTab, pick = wrap (Tabbed NetworkTab) }
                   , { label = "Sites", current = current SitesTab, pick = wrap (Tabbed SitesTab) }
                   ]

        logs =
            Maybe.withDefault { console = [], network = [], sites = [] } model.logs

        stepsPanel =
            Ui.Browser.StepsPanel
                { head =
                    case room.steps of
                        [] ->
                            ""

                        [ _ ] ->
                            "1 browser step"

                        many ->
                            String.fromInt (List.length many) ++ " browser steps"
                , steps =
                    List.indexedMap
                        (\index text ->
                            { text = text
                            , state =
                                case ( index + 1 == List.length room.steps, room.pace, Maybe.map .driver frame ) of
                                    ( True, AtWork, Just (Protocol.AgentDrives _) ) ->
                                        Ui.Browser.Taking

                                    ( True, AtWork, Just (Protocol.PersonDrives _) ) ->
                                        Ui.Browser.Paused

                                    _ ->
                                        Ui.Browser.Done
                            , at = ""
                            }
                        )
                        room.steps
                }

        panel =
            case ( model.tab, room.form ) of
                ( PinsTab, Ui.Browser.Narrow ) ->
                    Ui.Browser.PinsPanel pinRows

                ( PinsTab, Ui.Browser.Wide ) ->
                    stepsPanel

                ( StepsTab, _ ) ->
                    stepsPanel

                ( ConsoleTab, _ ) ->
                    Ui.Browser.ConsolePanel
                        (List.map
                            (\line ->
                                { level =
                                    case line.level of
                                        "error" ->
                                            Ui.Browser.Error

                                        "warning" ->
                                            Ui.Browser.Warning

                                        _ ->
                                            Ui.Browser.Info
                                , text = line.level ++ "  " ++ line.text
                                }
                            )
                            logs.console
                        )

                ( NetworkTab, _ ) ->
                    Ui.Browser.NetworkPanel logs.network

                ( SitesTab, _ ) ->
                    Ui.Browser.SitesPanel
                        { sites =
                            List.map
                                (\site ->
                                    { origin = site.origin
                                    , about =
                                        if site.cookies == 1 then
                                            "1 cookie"

                                        else
                                            String.fromInt site.cookies ++ " cookies"
                                    , signOut = wrap (SignedOut site.origin)
                                    }
                                )
                                logs.sites
                        , forget = wrap Forgot
                        , allowed = []
                        }

        driver =
            case Maybe.map .driver frame of
                Just (Protocol.AgentDrives agent) ->
                    case room.pace of
                        AtWork ->
                            Ui.Browser.AgentDrives agent.agent

                        AtRest ->
                            Ui.Browser.NobodyDrives

                Just (Protocol.PersonDrives person) ->
                    if person.by.name == room.me then
                        Ui.Browser.YouDrive { agent = room.agent, handBack = wrap HandedBack }

                    else
                        Ui.Browser.OtherDrives person.by.name

                _ ->
                    Ui.Browser.NobodyDrives

        composer =
            case model.point of
                Composing composing ->
                    let
                        chip part =
                            case part of
                                Protocol.PartSelector ->
                                    { glyph = "cursor--1"
                                    , label =
                                        case composing.pick.target of
                                            Protocol.BrowserRegion _ ->
                                                "Region " ++ String.fromInt (round composing.pick.box.width) ++ " × " ++ String.fromInt (round composing.pick.box.height)

                                            Protocol.BrowserElement _ ->
                                                composing.pick.selector
                                    , mono = Ui.Browser.Code
                                    , remove = wrap (Dropped part)
                                    , removeLabel = "Don't send the element"
                                    }

                                Protocol.PartHtml ->
                                    { glyph = "html", label = "HTML", mono = Ui.Browser.Plain, remove = wrap (Dropped part), removeLabel = "Don't send its HTML" }

                                Protocol.PartStyles ->
                                    { glyph = "color-palette", label = "Styles", mono = Ui.Browser.Plain, remove = wrap (Dropped part), removeLabel = "Don't send its styles" }

                                Protocol.PartCrop ->
                                    { glyph = "crop", label = "Crop", mono = Ui.Browser.Plain, remove = wrap (Dropped part), removeLabel = "Don't send the crop" }

                                Protocol.PartSource ->
                                    { glyph = "document", label = Maybe.withDefault "Source" composing.pick.source, mono = Ui.Browser.Code, remove = wrap (Dropped part), removeLabel = "Don't send its source" }
                    in
                    Just
                        { number = nextNumber
                        , ink = mine
                        , name = Maybe.withDefault composing.pick.tag (List.head (String.split " · " composing.pick.tag))
                        , box = composing.pick.box
                        , draft = composing.draft
                        , typed = \typed -> wrap (Drafted typed)
                        , chips = List.map chip composing.parts
                        , crumbs =
                            List.indexedMap
                                (\index crumb ->
                                    { label = crumb.label
                                    , current =
                                        if index + 1 == List.length composing.pick.path then
                                            Ui.Browser.Here

                                        else
                                            Ui.Browser.Around
                                    , pick = wrap (Crumbed crumb.node)
                                    }
                                )
                                composing.pick.path
                        , send = wrap Sent
                        , cancel = wrap Cancelled
                        }

                _ ->
                    Nothing
    in
    Ui.Browser.app
        { form = room.form
        , title = chrome.title
        , toChat = chrome.toChat
        , back = wrap (Navigated Protocol.GoBack)
        , forward = wrap (Navigated Protocol.GoForward)
        , reload = wrap (Navigated Protocol.GoReload)
        , pointing =
            case model.point of
                Off ->
                    Ui.Browser.PointOff

                _ ->
                    Ui.Browser.PointOn
        , point = wrap PointToggled
        , address =
            case model.address of
                Typing typed ->
                    typed

                Following ->
                    Maybe.withDefault "" (Maybe.map (\shown -> host shown.url) frame)
        , about =
            case ( room.form, Maybe.map .url frame ) of
                ( Ui.Browser.Wide, Just url ) ->
                    if String.contains "://localhost" url || String.contains "://127.0.0.1" url then
                        "· your dev server, this machine"

                    else
                        ""

                _ ->
                    ""
        , typeAddress = \typed -> wrap (AddressTyped typed)
        , go = wrap AddressGone
        , faces = room.people
        , driver = driver
        , frame = Maybe.andThen .image frame
        , width = width
        , height = height
        , hand =
            case ( model.point, room.form ) of
                ( Off, _ ) ->
                    Ui.Browser.Arrow

                ( _, Ui.Browser.Narrow ) ->
                    Ui.Browser.Holding

                ( _, Ui.Browser.Wide ) ->
                    Ui.Browser.Crosshair
        , overlays = pinOverlays room frame model.pins ++ others ++ aimed ++ ringed
        , glass =
            { moved = \x y -> wrap (Moved x y)
            , pressed = \x y -> wrap (Pressed x y)
            , optioned = \x y -> wrap (Optioned x y)
            , released = \x y -> wrap (Released x y)
            , left = wrap Left
            , wheeled = \x y dx dy -> wrap (Wheeled x y dx dy)
            , keyed = \key -> wrap (Keyed key)
            , chorded = \chord -> wrap (Chorded chord)
            , pasted = \text -> wrap (Pasted text)
            }
        , composer = composer
        , loupe = loupe
        , screencast =
            case room.pace of
                AtWork ->
                    "screencast · live"

                AtRest ->
                    "screencast · idle"
        , hint = wrap PointStopped
        , pins = pinRows
        , tabs = tabs
        , panel = panel
        }


live : (Msg -> msg) -> Maybe msg -> Room -> Model -> Maybe (Html msg)
live wrap stop room model =
    Maybe.map
        (\frame ->
            let
                youDrive =
                    case frame.driver of
                        Protocol.PersonDrives person ->
                            if person.by.name == room.me then
                                Just (wrap HandedBack)

                            else
                                Nothing

                        _ ->
                            Nothing
            in
            Ui.Browser.live
                { form = room.form
                , frame = frame.image
                , width = frame.width
                , height = frame.height
                , marks = pinOverlays room (Just frame) model.pins
                , address = host frame.url
                , step = Maybe.withDefault frame.title (List.head (List.reverse room.steps))
                , driving =
                    case frame.driver of
                        Protocol.AgentDrives agent ->
                            case room.pace of
                                AtWork ->
                                    agent.agent ++ " is driving"

                                AtRest ->
                                    agent.agent ++ " is done"

                        Protocol.PersonDrives person ->
                            if person.by.name == room.me then
                                "You are driving · " ++ room.agent ++ " waits"

                            else
                                person.by.name ++ " is driving"

                        Protocol.NobodyDrives ->
                            "Nobody is driving"
                , yours = youDrive
                , open = wrap Opened
                , stop =
                    case frame.driver of
                        Protocol.AgentDrives _ ->
                            stop

                        _ ->
                            Nothing
                }
        )
        model.frame


pinned : (Msg -> msg) -> Room -> Model -> { pin : Int, words : String, crop : Maybe String } -> Maybe (Html msg)
pinned wrap room model asked =
    let
        partsWord parts =
            String.join " · "
                (List.filterMap
                    (\part ->
                        case part of
                            Protocol.PartSelector ->
                                Nothing

                            Protocol.PartHtml ->
                                Just "HTML"

                            Protocol.PartStyles ->
                                Just "styles"

                            Protocol.PartCrop ->
                                Just "crop"

                            Protocol.PartSource ->
                                Just "source"
                    )
                    parts
                )
    in
    Maybe.map
        (\known ->
            Ui.Browser.pinCard
                { number = known.pin.pin
                , ink =
                    case known.state of
                        PinOpen ->
                            room.ink known.pin.by.name

                        PinResolved ->
                            Ui.Os.Gray
                , crop = asked.crop
                , selector = known.pin.selector
                , place = "/" ++ String.join "/" (List.drop 1 (String.split "/" (host known.pin.url))) ++ " · pin " ++ String.fromInt known.pin.pin
                , parts = partsWord known.pin.parts
                , words = asked.words
                , show = wrap (Shown known.pin.pin)
                }
        )
        (List.head (List.filter (\known -> known.pin.pin == asked.pin) model.pins))


pinLines : (Msg -> msg) -> Room -> Model -> Protocol.SessionRef -> List (Ui.Chat.Turn msg)
pinLines wrap room model session =
    List.filterMap
        (\known ->
            if known.pin.session == session then
                Just
                    (Ui.Chat.Answer
                        (Ui.Browser.pinLine { number = known.pin.pin, ink = room.ink known.pin.by.name }
                            (case known.state of
                                PinOpen ->
                                    Ui.Browser.Open
                                        { show = wrap (Shown known.pin.pin)
                                        , resolve =
                                            if known.pin.by.name == room.me then
                                                Just (wrap (Resolved known.pin.pin))

                                            else
                                                Nothing
                                        }

                                PinResolved ->
                                    Ui.Browser.Resolved
                            )
                        )
                    )

            else
                Nothing
        )
        model.pins
