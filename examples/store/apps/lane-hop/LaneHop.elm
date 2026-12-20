module LaneHop exposing (main)

{-| Lane Hop: run down three lanes of track at dusk; change lanes past the oncoming trains, jump the barriers and pick up the coins.
-}

import Canvas
import Live
import Widget exposing (Widget)


{-| One of the three lanes of track.
-}
type Lane
    = LeftLane
    | MiddleLane
    | RightLane


{-| The way a lane change goes.
-}
type Side
    = Left
    | Right


{-| The runner on the track, or in a jump that far through (0 to 1).
-}
type Air
    = Grounded
    | Jumping Float


{-| What comes down a lane: a train that many units long, a barrier to jump, or a coin.
-}
type Kind
    = Train Float
    | Barrier
    | Coin


{-| A thing in a lane, z units ahead of the camera.
-}
type alias Thing =
    { lane : Lane, z : Float, kind : Kind }


{-| What the runner ran into.
-}
type Wreck
    = IntoTrain
    | IntoBarrier


{-| What a thing does to the runner this frame.
-}
type Contact
    = Passes
    | Collects
    | Crashes Wreck


{-| One run: the lane, where the runner is drawn on its way there, the things ahead, the next wave's distance and the dice.
-}
type alias Run =
    { lane : Lane
    , drawnAt : Float
    , air : Air
    , things : List Thing
    , gap : Float
    , seed : Int
    , speed : Float
    , travelled : Float
    , coins : Int
    , frames : Int
    }


{-| Waiting for the first key, running, held, or crashed that many frames ago.
-}
type Game
    = Ready Run
    | Running Run
    | Paused Run
    | Crashed { run : Run, wreck : Wreck, since : Int }


{-| Where a press on the canvas started, so a tap is told from a swipe.
-}
type Touch
    = Untouched
    | TouchedAt Float Float


{-| What a key or a tap asks for.
-}
type Control
    = Steer Side
    | Hop
    | Hold


{-| One layer of the city behind the track: its blocks and lit windows, as drawn before it drifts.
-}
type alias Skyline =
    { shade : Canvas.Color, parallax : Float, crawl : Float, blocks : List (List ( Float, Float )), windows : List (List ( Float, Float )) }


type alias Model =
    { game : Game, touch : Touch, city : List Skyline }


type Msg
    = Tick
    | Key Control
    | Pointed Canvas.Pointer
    | Again


main : Live.Program Model Msg (Widget Msg)
main =
    let
        layer style count low high seed =
            let
                built =
                    List.foldl
                        (\k ( blocks, s ) ->
                            let
                                a =
                                    next s

                                b =
                                    next a

                                c =
                                    next b

                                d =
                                    next c

                                e =
                                    next d

                                f =
                                    next e

                                x =
                                    (-0.3 + toFloat k / toFloat count * 1.6 + unit a * 0.03) * width

                                w =
                                    (0.03 + unit b * 0.05) * width

                                h =
                                    (low + unit c * (high - low)) * height * 1.6
                            in
                            ( { block = corners x (horizon - h) w (h + 1)
                              , windows = List.map (\( u, v ) -> corners (x + u * w * 0.8) (horizon - h + 3 + v * (h - 6)) 1.5 1.5) (List.take style.lit [ ( unit d, unit e ), ( unit e, unit f ) ])
                              }
                                :: blocks
                            , f
                            )
                        )
                        ( [], seed )
                        (List.range 0 (count - 1))
                        |> Tuple.first
            in
            { shade = style.shade, parallax = style.parallax, crawl = style.crawl, blocks = List.map .block built, windows = List.concatMap .windows built }
    in
    Live.program
        { init =
            ( { game = Ready (fresh 11)
              , touch = Untouched
              , city =
                    [ layer { shade = rgb 22 32 62 1, parallax = 0.06, crawl = 1.2, lit = 0 } 26 0.05 0.16 7
                    , layer { shade = rgb 10 18 38 1, parallax = 0.14, crawl = 3, lit = 2 } 22 0.03 0.11 29
                    ]
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


width : Float
width =
    320


height : Float
height =
    240


far : Float
far =
    46


horizon : Float
horizon =
    height * 0.4


grace : Int
grace =
    15


fresh : Int -> Run
fresh seed =
    { lane = MiddleLane
    , drawnAt = 0
    , air = Grounded
    , things =
        { lane = LeftLane, z = 15, kind = Train 11 }
            :: { lane = RightLane, z = 24, kind = Barrier }
            :: List.map (\k -> { lane = MiddleLane, z = 12 + toFloat k * 1.6, kind = Coin }) (List.range 0 3)
    , gap = 30
    , seed = seed
    , speed = 13
    , travelled = 0
    , coins = 0
    , frames = 0
    }


offset : Lane -> Float
offset lane =
    case lane of
        LeftLane ->
            -1

        MiddleLane ->
            0

        RightLane ->
            1


next : Int -> Int
next seed =
    modBy 2147483647 (seed * 16807)


unit : Int -> Float
unit seed =
    toFloat seed / 2147483647


score : Run -> Int
score run =
    floor (run.travelled * 0.5) + run.coins * 10


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        stepped run =
            let
                dt =
                    1 / 30

                dz =
                    run.speed * dt

                length kind =
                    case kind of
                        Train long ->
                            long

                        Barrier ->
                            0

                        Coin ->
                            0

                moved =
                    List.filterMap
                        (\thing ->
                            if thing.z - dz + length thing.kind > -3 then
                                Just { thing | z = thing.z - dz }

                            else
                                Nothing
                        )
                        run.things

                wave seed =
                    let
                        draws =
                            List.foldl (\_ ( drawn, s ) -> ( unit (next s) :: drawn, next s )) ( [], seed ) (List.range 1 8)

                        pick k =
                            Maybe.withDefault 0.5 (List.head (List.drop k (Tuple.first draws)))

                        lanes =
                            [ LeftLane, MiddleLane, RightLane ]

                        open =
                            Maybe.withDefault MiddleLane (List.head (List.drop (floor (pick 0 * 3)) lanes))

                        others =
                            List.filter (\lane -> lane /= open) lanes

                        shut =
                            if pick 1 < 0.55 then
                                List.take 1 (List.drop (floor (pick 2 * 2)) others)

                            else
                                others

                        trains =
                            List.indexedMap (\k lane -> { lane = lane, z = far + pick (3 + k) * 1.5, kind = Train (6 + pick (5 + k) * 5) }) shut

                        extras =
                            if pick 7 < 0.4 then
                                [ { lane = open, z = far + 1, kind = Barrier } ]

                            else
                                List.map (\k -> { lane = open, z = far + 2 + toFloat k * 1.6, kind = Coin }) (List.range 0 3)
                    in
                    ( trains ++ extras, 14 + pick 4 * 8 + run.speed * 0.3, Tuple.second draws )

                ( things, gap, seed ) =
                    if run.gap - dz <= 0 then
                        let
                            ( spawned, nextGap, nextSeed ) =
                                wave run.seed
                        in
                        ( moved ++ spawned, nextGap, nextSeed )

                    else
                        ( moved, run.gap - dz, run.seed )

                air =
                    case run.air of
                        Grounded ->
                            Grounded

                        Jumping through ->
                            if through + dt * 1.7 >= 1 then
                                Grounded

                            else
                                Jumping (through + dt * 1.7)

                moving =
                    { run
                        | drawnAt = run.drawnAt + (offset run.lane - run.drawnAt) * 0.37
                        , air = air
                        , things = things
                        , gap = gap
                        , seed = seed
                        , speed = min 26 (run.speed + dt * 0.35)
                        , travelled = run.travelled + dz
                        , frames = run.frames + 1
                    }

                contact thing =
                    if thing.lane /= moving.lane || abs (moving.drawnAt - offset moving.lane) >= 0.35 then
                        Passes

                    else
                        case thing.kind of
                            Coin ->
                                if abs (thing.z - 1) < 0.7 then
                                    Collects

                                else
                                    Passes

                            Barrier ->
                                case ( abs (thing.z - 1) < 0.35, moving.air ) of
                                    ( True, Jumping through ) ->
                                        if through > 0.12 && through < 0.88 then
                                            Passes

                                        else
                                            Crashes IntoBarrier

                                    ( True, Grounded ) ->
                                        Crashes IntoBarrier

                                    ( False, _ ) ->
                                        Passes

                            Train long ->
                                if thing.z < 1.3 && thing.z + long > 0.6 then
                                    Crashes IntoTrain

                                else
                                    Passes

                contacts =
                    List.map (\thing -> ( thing, contact thing )) moving.things

                wreck =
                    List.head
                        (List.filterMap
                            (\( _, touched ) ->
                                case touched of
                                    Crashes into ->
                                        Just into

                                    Passes ->
                                        Nothing

                                    Collects ->
                                        Nothing
                            )
                            contacts
                        )

                kept =
                    List.filterMap
                        (\( thing, touched ) ->
                            case touched of
                                Collects ->
                                    Nothing

                                Passes ->
                                    Just thing

                                Crashes _ ->
                                    Just thing
                        )
                        contacts
            in
            Maybe.withDefault
                (Running { moving | things = kept, coins = moving.coins + List.length moving.things - List.length kept })
                (Maybe.map (\into -> Crashed { run = moving, wreck = into, since = 0 }) wreck)

        ticked game =
            case game of
                Running run ->
                    stepped run

                Crashed crash ->
                    Crashed { crash | since = min grace (crash.since + 1) }

                Ready _ ->
                    game

                Paused _ ->
                    game

        controlled control =
            case ( control, model.game ) of
                ( Hold, Running run ) ->
                    Paused run

                ( _, Paused run ) ->
                    Running run

                ( _, Ready run ) ->
                    Running run

                ( _, Crashed crash ) ->
                    if crash.since >= grace then
                        Running (fresh crash.run.seed)

                    else
                        model.game

                ( Steer side, Running run ) ->
                    Running
                        { run
                            | lane =
                                case ( side, run.lane ) of
                                    ( Left, RightLane ) ->
                                        MiddleLane

                                    ( Left, _ ) ->
                                        LeftLane

                                    ( Right, LeftLane ) ->
                                        MiddleLane

                                    ( Right, _ ) ->
                                        RightLane
                        }

                ( Hop, Running run ) ->
                    case run.air of
                        Grounded ->
                            Running { run | air = Jumping 0 }

                        Jumping _ ->
                            model.game
    in
    case msg of
        Tick ->
            ( { model | game = ticked model.game }, Cmd.none )

        Key control ->
            ( { model | game = controlled control }, Cmd.none )

        Again ->
            ( { model | game = Running (fresh (runOf model.game).seed) }, Cmd.none )

        Pointed pointer ->
            case ( pointer.press, model.touch ) of
                ( Canvas.Down, _ ) ->
                    ( { model | touch = TouchedAt pointer.x pointer.y }, Cmd.none )

                ( Canvas.Up, TouchedAt x y ) ->
                    if abs (pointer.x - x) < 12 && abs (pointer.y - y) < 12 then
                        ( { model
                            | game =
                                controlled
                                    (if x < width / 3 then
                                        Steer Left

                                     else if x > width * 2 / 3 then
                                        Steer Right

                                     else
                                        Hop
                                    )
                            , touch = Untouched
                          }
                        , Cmd.none
                        )

                    else
                        ( { model | touch = Untouched }, Cmd.none )

                _ ->
                    ( model, Cmd.none )


runOf : Game -> Run
runOf game =
    case game of
        Ready run ->
            run

        Running run ->
            run

        Paused run ->
            run

        Crashed crash ->
            crash.run


view : Model -> Widget Msg
view model =
    let
        scene game =
            let
                run =
                    runOf game

                t =
                    toFloat run.frames / 30

                crashed =
                    case game of
                        Crashed crash ->
                            Just crash

                        Ready _ ->
                            Nothing

                        Running _ ->
                            Nothing

                        Paused _ ->
                            Nothing

                shake =
                    Maybe.withDefault 0 (Maybe.map (\crash -> toFloat (grace - crash.since) / toFloat grace * 4 * sin (toFloat crash.since * 2.7)) crashed)

                bottom =
                    height * 0.96

                lane =
                    min (width * 0.31) (height * 0.95)

                bob =
                    Maybe.withDefault (sin (t * 9) * 0.6) (Maybe.map (\_ -> 0) crashed)

                sc z =
                    6 / (6 + max z (-3.6))

                camera =
                    run.drawnAt * lane * 0.35

                at l z =
                    ( width / 2 + (l * lane - camera) * sc z + shake, horizon + (bottom - horizon) * sc z + bob )

                fog z =
                    max 0 (min 1 (1.3 - z / far))

                fade alpha color =
                    { color | alpha = toFloat (round (color.alpha * alpha * 1000)) / 1000 }

                sky =
                    let
                        mix f =
                            let
                                between ( f0, c0 ) ( f1, c1 ) =
                                    let
                                        u =
                                            (f - f0) / (f1 - f0)
                                    in
                                    fade 1 { red = toFloat (round ((c0.red + (c1.red - c0.red) * u) * 1000)) / 1000, green = toFloat (round ((c0.green + (c1.green - c0.green) * u) * 1000)) / 1000, blue = toFloat (round ((c0.blue + (c1.blue - c0.blue) * u) * 1000)) / 1000, alpha = 1 }
                            in
                            if f < 0.6 then
                                between ( 0, rgb 5 10 22 1 ) ( 0.6, rgb 14 29 66 1 )

                            else
                                between ( 0.6, rgb 14 29 66 1 ) ( 1, rgb 107 53 80 1 )

                        bands =
                            8

                        band k =
                            box (mix ((toFloat k + 0.5) / toFloat bands)) 0 (horizon * toFloat k / toFloat bands) width (horizon / toFloat bands + 1)

                        sunX =
                            width / 2 - camera * 0.02
                    in
                    List.map band (List.range 0 (bands - 1))
                        ++ [ disc (rgb 255 126 182 0.1) sunX horizon (horizon * 0.98)
                           , disc (rgb 255 150 120 0.16) sunX horizon (horizon * 0.7)
                           , disc (rgb 255 150 120 0.22) sunX horizon (horizon * 0.4)
                           , Canvas.Path
                                { segments = [ Canvas.Arc { x = sunX, y = horizon, radius = height * 0.07, from = 3.1416, to = 6.2832 } ]
                                , fill = Just (rgb 255 190 150 0.9)
                                , stroke = Nothing
                                }
                           ]
                        ++ List.concatMap
                            (\skyline ->
                                let
                                    drift =
                                        negate camera * skyline.parallax - toFloat (modBy 30 run.frames) / 30 * skyline.crawl

                                    shifted polygons =
                                        List.map (List.map (\( x, y ) -> ( x + drift, y ))) polygons
                                in
                                [ filled skyline.shade (shifted skyline.blocks)
                                , filled (rgb 255 208 138 0.7) (shifted skyline.windows)
                                ]
                            )
                            model.city

                ground =
                    let
                        sleepers =
                            List.map
                                (\k ->
                                    let
                                        z =
                                            1.6 * toFloat k - (run.travelled - 1.6 * toFloat (floor (run.travelled / 1.6)))
                                    in
                                    Canvas.Path
                                        { segments =
                                            List.concatMap
                                                (\l ->
                                                    line (at (l - 0.36) z) (at (l + 0.36) z)
                                                )
                                                [ -1, 0, 1 ]
                                        , fill = Nothing
                                        , stroke = Just { color = rgb 70 86 120 (fog z * 0.9), width = max 0.6 (3.2 * sc z) }
                                        }
                                )
                                (List.range 1 18)

                        rails =
                            Canvas.Path
                                { segments =
                                    List.concatMap
                                        (\l ->
                                            List.concatMap
                                                (\o ->
                                                    line (at (l + o) (-1)) (at (l + o) far)
                                                )
                                                [ -0.26, 0.26 ]
                                        )
                                        [ -1, 0, 1 ]
                                , fill = Nothing
                                , stroke = Just { color = rgb 141 162 201 1, width = 1.2 }
                                }
                    in
                    box (rgb 13 20 40 1) 0 horizon width (height - horizon)
                        :: [ filled (rgb 17 26 48 1) (List.map (\l -> [ at (l - 0.42) 0, at (l + 0.42) 0, at (l + 0.42) far, at (l - 0.42) far ]) [ -1, 0, 1 ]) ]
                        ++ sleepers
                        ++ [ rails
                           , box (rgb 107 53 80 0.35) 0 horizon width ((bottom - horizon) * 0.08)
                           , box (rgb 107 53 80 0.18) 0 (horizon + (bottom - horizon) * 0.08) width ((bottom - horizon) * 0.1)
                           ]

                train thing long =
                    let
                        l =
                            offset thing.lane

                        z0 =
                            max thing.z (-0.4)

                        z1 =
                            min (thing.z + long) (far + 8)

                        s0 =
                            sc z0

                        s1 =
                            sc z1

                        ( fx, fy ) =
                            at l z0

                        ( bx, by ) =
                            at l z1

                        sw =
                            lane * 0.64 * s0

                        sh =
                            lane * 0.62 * s0

                        bw =
                            lane * 0.64 * s1

                        bh =
                            lane * 0.62 * s1

                        a =
                            fog z0

                        side =
                            if fx > width / 2 + 2 then
                                -1

                            else if fx < width / 2 - 2 then
                                1

                            else
                                0

                        flank =
                            if side == 0 then
                                []

                            else
                                let
                                    e0 =
                                        fx + side * sw / 2

                                    e1 =
                                        bx + side * bw / 2

                                    windows =
                                        List.filterMap
                                            (\k ->
                                                let
                                                    za =
                                                        z0 + 1.2 + toFloat k * 1.5

                                                    zb =
                                                        za + 0.8

                                                    ( xa, ya ) =
                                                        at (l + side * 0.32) za

                                                    ( xb, yb ) =
                                                        at (l + side * 0.32) zb
                                                in
                                                if zb < z1 - 0.2 then
                                                    Just
                                                        [ ( xa, ya - lane * 0.62 * sc za * 0.68 )
                                                        , ( xb, yb - lane * 0.62 * sc zb * 0.68 )
                                                        , ( xb, yb - lane * 0.62 * sc zb * 0.42 )
                                                        , ( xa, ya - lane * 0.62 * sc za * 0.42 )
                                                        ]

                                                else
                                                    Nothing
                                            )
                                            (List.range 0 7)
                                in
                                [ filled (fade a (rgb 0 67 206 1)) [ [ ( e0, fy ), ( e0, fy - sh * 0.86 ), ( e1, by - bh * 0.86 ), ( e1, by ) ] ], filled (fade a (rgb 255 208 138 0.85)) windows ]

                        corner =
                            sw * 0.3

                        front =
                            Canvas.Path
                                { segments =
                                    [ Canvas.MoveTo (fx - sw / 2) fy
                                    , Canvas.LineTo (fx - sw / 2) (fy - sh + corner)
                                    , Canvas.QuadTo (fx - sw / 2) (fy - sh) (fx - sw / 2 + corner) (fy - sh)
                                    , Canvas.LineTo (fx + sw / 2 - corner) (fy - sh)
                                    , Canvas.QuadTo (fx + sw / 2) (fy - sh) (fx + sw / 2) (fy - sh + corner)
                                    , Canvas.LineTo (fx + sw / 2) fy
                                    , Canvas.Close
                                    ]
                                , fill = Just (fade a (rgb 15 98 254 1))
                                , stroke = Nothing
                                }
                    in
                    [ filled (fade a (rgb 0 0 0 0.4)) [ [ ( fx - sw * 0.6, fy + sh * 0.04 ), ( fx + sw * 0.6, fy + sh * 0.04 ), ( fx + sw * 0.5, fy - sh * 0.03 ), ( fx - sw * 0.5, fy - sh * 0.03 ) ] ] ]
                        ++ flank
                        ++ [ filled (fade a (rgb 69 137 255 1)) [ [ ( fx - sw * 0.42, fy - sh ), ( fx + sw * 0.42, fy - sh ), ( bx + bw * 0.42, by - bh ), ( bx - bw * 0.42, by - bh ) ] ]
                           , front
                           , box (fade a (rgb 69 137 255 1)) (fx - sw / 2 + corner * 0.5) (fy - sh + corner * 0.3) (sw - corner) (sh * 0.2)
                           , box (fade a (rgb 0 45 156 1)) (fx - sw / 2) (fy - sh * 0.16) sw (sh * 0.16)
                           , box (fade a (rgb 255 208 138 1)) (fx - sw * 0.33) (fy - sh * 0.82) (sw * 0.66) (sh * 0.28)
                           , box (fade a (rgb 255 255 255 0.35)) (fx - sw * 0.28) (fy - sh * 0.78) (sw * 0.18) (sh * 0.05)
                           , disc (fade a (rgb 255 250 220 0.35)) fx (fy - sh * 0.36) (sw * 0.2)
                           , disc (fade a (rgb 255 255 240 0.95)) fx (fy - sh * 0.36) (sw * 0.09)
                           , filled (fade (a * 0.12) (rgb 255 248 216 1)) [ [ ( fx - sw * 0.12, fy - sh * 0.2 ), ( fx + sw * 0.12, fy - sh * 0.2 ), at (l + 0.4) (z0 - 4), at (l - 0.4) (z0 - 4) ] ]
                           ]

                barrier thing =
                    let
                        s =
                            sc thing.z

                        ( x, y ) =
                            at (offset thing.lane) thing.z

                        w =
                            lane * 0.74 * s

                        h =
                            lane * 0.13 * s

                        top =
                            y - lane * 0.26 * s

                        a =
                            fog thing.z
                    in
                    let
                        stripes parity =
                            List.filterMap
                                (\k ->
                                    if modBy 2 k == parity then
                                        Just (corners (x - w / 2 + w / 6 * toFloat k) top (w / 6 + 0.5) h)

                                    else
                                        Nothing
                                )
                                (List.range 0 5)
                    in
                    [ filled (fade a (rgb 198 198 198 1)) [ corners (x - w * 0.42) top (w * 0.05) (y - top), corners (x + w * 0.37) top (w * 0.05) (y - top) ]
                    , filled (fade a (rgb 255 126 182 1)) (stripes 0)
                    , filled (fade a (rgb 244 244 244 1)) (stripes 1)
                    ]

                coin thing =
                    let
                        s =
                            sc thing.z

                        ( x, base ) =
                            at (offset thing.lane) thing.z

                        y =
                            base - lane * 0.3 * s + sin (t * 5 + thing.z) * 2 * s

                        r =
                            lane * 0.075 * s

                        a =
                            fog thing.z

                        turn =
                            r * (0.3 + 0.7 * abs (cos (t * 3 + thing.z)))
                    in
                    [ disc (fade a (rgb 241 194 27 0.2)) x y (r * 1.8)
                    , Canvas.Path
                        { segments =
                            [ Canvas.MoveTo x (y - r)
                            , Canvas.QuadTo (x + turn * 1.33) (y - r) (x + turn * 1.33) y
                            , Canvas.QuadTo (x + turn * 1.33) (y + r) x (y + r)
                            , Canvas.QuadTo (x - turn * 1.33) (y + r) (x - turn * 1.33) y
                            , Canvas.QuadTo (x - turn * 1.33) (y - r) x (y - r)
                            , Canvas.Close
                            ]
                        , fill = Just (fade a (rgb 241 194 27 1))
                        , stroke = Nothing
                        }
                    ]

                thingShapes thing =
                    case thing.kind of
                        Train long ->
                            train thing long

                        Barrier ->
                            barrier thing

                        Coin ->
                            coin thing

                runner =
                    let
                        s =
                            sc 1

                        k =
                            lane * s * 0.011

                        ( x, base ) =
                            at run.drawnAt 1

                        tuck =
                            case run.air of
                                Jumping through ->
                                    sin (through * 3.1416)

                                Grounded ->
                                    0

                        lift =
                            tuck * lane * 0.5 * s

                        phase =
                            t * 15

                        pose =
                            case ( crashed, run.air ) of
                                ( Just _, _ ) ->
                                    { angle = 0.75, bounce = 0, stride = \i -> 0.1 + toFloat i * 0.8, swing = \_ -> ( 1, 0 ), trail = -1 }

                                ( Nothing, Jumping _ ) ->
                                    { angle = tilt, bounce = 0, stride = \_ -> 0.75, swing = \_ -> ( 0.9, 0 ), trail = -1 }

                                ( Nothing, Grounded ) ->
                                    { angle = tilt
                                    , bounce = abs (sin phase) * 1.6
                                    , stride = \i -> max 0 (sin (phase + toFloat i * 3.1416))
                                    , swing = \i -> ( max 0 (sin (phase + toFloat (1 - i) * 3.1416)), max 0 (negate (sin (phase + toFloat (1 - i) * 3.1416))) )
                                    , trail = 1
                                    }

                        tilt =
                            max (-0.35) (min 0.35 (offset run.lane - run.drawnAt) * 0.55)

                        turned =
                            ( k * cos pose.angle, k * sin pose.angle )

                        place ( u, v ) =
                            let
                                vy =
                                    v - pose.bounce

                                ( kc, ks ) =
                                    turned
                            in
                            ( x + u * kc - vy * ks, base - lift + u * ks + vy * kc )

                        limb color thickness points =
                            case List.map place points of
                                ( ax, ay ) :: rest ->
                                    Canvas.Path
                                        { segments = Canvas.MoveTo ax ay :: List.map (\( px, py ) -> Canvas.LineTo px py) rest
                                        , fill = Nothing
                                        , stroke = Just { color = color, width = thickness * k }
                                        }

                                [] ->
                                    Canvas.Path { segments = [], fill = Nothing, stroke = Nothing }

                        body color points =
                            filled color [ List.map place points ]

                        dot color ( u, v ) radius =
                            let
                                ( px, py ) =
                                    place ( u, v )
                            in
                            disc color px py (radius * k)

                        legs =
                            List.concatMap
                                (\i ->
                                    let
                                        side =
                                            toFloat (i * 2 - 1)

                                        up =
                                            pose.stride i

                                        foot =
                                            ( side * (3.6 + up * 0.6), -up * 10 )

                                        knee =
                                            ( side * (4.6 + up * 0.8), -9 - up * 5 )
                                    in
                                    [ limb (rgb 28 36 56 1) 4.4 [ ( side * 3, -18 ), knee, foot ]
                                    , body
                                        (if up > 0.3 then
                                            rgb 198 198 198 1

                                         else
                                            rgb 244 244 244 1
                                        )
                                        [ ( Tuple.first foot - 2.8, Tuple.second foot - 2.6 ), ( Tuple.first foot + 2.8, Tuple.second foot - 2.6 ), ( Tuple.first foot + 2.8, Tuple.second foot + up * 1.6 ), ( Tuple.first foot - 2.8, Tuple.second foot + up * 1.6 ) ]
                                    ]
                                )
                                [ 0, 1 ]

                        arms =
                            List.concatMap
                                (\i ->
                                    let
                                        side =
                                            toFloat (i * 2 - 1)

                                        ( forward, back ) =
                                            pose.swing i

                                        hand =
                                            ( side * (8 + forward * 1.6 - back * 0.8), -20 - forward * 9 + back * 2 )
                                    in
                                    [ limb (rgb 8 168 166 1) 3.4 [ ( side * 6.4, -31 ), ( side * (8.6 + forward * 1.2), -25 - forward * 4 + back ), hand ]
                                    , dot (rgb 217 162 122 1) hand 1.5
                                    ]
                                )
                                [ 0, 1 ]

                        scarf =
                            limb (rgb 36 161 72 1)
                                2.8
                                (( 1.5, -33 ) :: List.map (\j -> ( 1.5 + toFloat j * 1.1 + sin (t * 13 - toFloat j * 0.9) * 0.45 * toFloat j, -33 + pose.trail * toFloat j * 2 )) (List.range 1 5))
                    in
                    [ filled (rgb 0 0 0 (0.45 - tuck * 0.3)) (List.singleton <| List.map (\i -> ( x + k * (8 - tuck * 4) * cos (toFloat i * 0.5236), base + k * (2.4 - tuck) * sin (toFloat i * 0.5236) )) (List.range 0 11)) ]
                        ++ legs
                        ++ [ body (rgb 0 125 121 1) [ ( -6.6, -32.5 ), ( 6.6, -32.5 ), ( 5.6, -16.5 ), ( -5.6, -16.5 ) ]
                           , body (rgb 61 219 217 1) [ ( -6.6, -32.5 ), ( 6.6, -32.5 ), ( 6.1, -24.5 ), ( -6.1, -24.5 ) ]
                           , body (rgb 158 240 240 0.55) [ ( -6.1, -24.5 ), ( 6.1, -24.5 ), ( 6.1, -23.1 ), ( -6.1, -23.1 ) ]
                           ]
                        ++ arms
                        ++ [ body (rgb 217 162 122 1) [ ( -1.6, -36 ), ( 1.6, -36 ), ( 1.6, -33 ), ( -1.6, -33 ) ]
                           , scarf
                           , body (rgb 66 190 101 1) [ ( -5.2, -34.8 ), ( 5.2, -34.8 ), ( 5.2, -31.4 ), ( -5.2, -31.4 ) ]
                           , dot (rgb 217 162 122 1) ( -4.6, -38.6 ) 1.1
                           , dot (rgb 217 162 122 1) ( 4.6, -38.6 ) 1.1
                           , dot (rgb 43 29 22 1) ( 0, -39.4 ) 4.9
                           , dot (rgb 255 255 255 0.12) ( -1.6, -41.4 ) 1.9
                           ]

                ordered =
                    List.sortBy (\thing -> negate thing.z) run.things

                overlay =
                    case game of
                        Running _ ->
                            []

                        Crashed _ ->
                            [ box (rgb 5 10 22 0.25) 0 0 width height ]

                        Ready _ ->
                            [ box (rgb 5 10 22 0.35) 0 0 width height
                            , filled (rgb 244 244 244 0.92) [ [ ( width / 2 - 9, height * 0.2 - 12 ), ( width / 2 + 13, height * 0.2 ), ( width / 2 - 9, height * 0.2 + 12 ) ] ]
                            ]

                        Paused _ ->
                            [ box (rgb 5 10 22 0.45) 0 0 width height
                            , filled (rgb 244 244 244 0.92) [ corners (width / 2 - 10) (height * 0.2 - 12) 7 24, corners (width / 2 + 3) (height * 0.2 - 12) 7 24 ]
                            ]

                pill =
                    let
                        words =
                            String.fromInt (score run)

                        w =
                            toFloat (String.length words) * 7.4 + 30
                    in
                    [ Canvas.Path
                        { segments =
                            [ Canvas.MoveTo (width - 10 - w + 11) 10
                            , Canvas.LineTo (width - 21) 10
                            , Canvas.Arc { x = width - 21, y = 21, radius = 11, from = -1.5708, to = 1.5708 }
                            , Canvas.LineTo (width - 10 - w + 11) 32
                            , Canvas.Arc { x = width - 10 - w + 11, y = 21, radius = 11, from = 1.5708, to = 4.7124 }
                            , Canvas.Close
                            ]
                        , fill = Just (rgb 5 10 22 0.72)
                        , stroke = Nothing
                        }
                    , disc (rgb 241 194 27 1) (width - 10 - w + 13) 21 3.6
                    , Canvas.Text { x = width - 10 - w + 21, y = 25.5, text = words, size = 12, color = rgb 244 244 244 1 }
                    ]
            in
            List.filterMap
                (\shape ->
                    case shape of
                        Canvas.Path path ->
                            if List.isEmpty path.segments then
                                Nothing

                            else
                                Just shape

                        Canvas.Text _ ->
                            Just shape

                        Canvas.Image _ ->
                            Just shape
                )
                (sky
                    ++ ground
                    ++ List.concatMap thingShapes (List.filter (\thing -> thing.z > 1) ordered)
                    ++ runner
                    ++ List.concatMap thingShapes (List.filter (\thing -> thing.z <= 1) ordered)
                    ++ overlay
                    ++ pill
                )


        run =
            runOf model.game

        counted =
            String.fromInt run.coins
                ++ (if run.coins == 1 then
                        " coin"

                    else
                        " coins"
                   )

        canvas =
            Widget.drawing (Canvas.onPointer Pointed (Canvas.draw { width = round width, height = round height } (scene model.game)))

        playing =
            case model.game of
                Running _ ->
                    Widget.onFrame Tick canvas

                Crashed crash ->
                    if crash.since < grace then
                        Widget.onFrame Tick canvas

                    else
                        canvas

                Ready _ ->
                    canvas

                Paused _ ->
                    canvas

        lines =
            case model.game of
                Ready _ ->
                    [ Widget.heading "Lane Hop"
                    , playing
                    , Widget.muted "Press Space or tap to run. Arrows, A and D or a swipe change lanes; Up, W or Space jumps."
                    ]

                Running _ ->
                    [ Widget.heading ("Score " ++ String.fromInt (score run) ++ " · " ++ counted)
                    , playing
                    , Widget.muted "Arrows or swipe change lanes, Up or Space jumps, P pauses."
                    ]

                Paused _ ->
                    [ Widget.heading ("Paused at " ++ String.fromInt (score run) ++ " · " ++ counted)
                    , playing
                    , Widget.muted "Press any key or tap to go on."
                    ]

                Crashed crash ->
                    [ Widget.heading
                        ((case crash.wreck of
                            IntoTrain ->
                                "Hit a train at "

                            IntoBarrier ->
                                "Hit a barrier at "
                         )
                            ++ String.fromInt (score run)
                            ++ " · "
                            ++ counted
                        )
                    , playing
                    , Widget.button "Run again" Again
                    ]
    in
    Widget.keys
        [ ( "ArrowLeft", Key (Steer Left) )
        , ( "a", Key (Steer Left) )
        , ( "A", Key (Steer Left) )
        , ( "ArrowRight", Key (Steer Right) )
        , ( "d", Key (Steer Right) )
        , ( "D", Key (Steer Right) )
        , ( "ArrowUp", Key Hop )
        , ( "w", Key Hop )
        , ( "W", Key Hop )
        , ( " ", Key Hop )
        , ( "Enter", Key Hop )
        , ( "p", Key Hold )
        , ( "P", Key Hold )
        ]
        (Widget.column lines)


rgb : Int -> Int -> Int -> Float -> Canvas.Color
rgb red green blue alpha =
    { red = toFloat (round (toFloat red / 0.255)) / 1000, green = toFloat (round (toFloat green / 0.255)) / 1000, blue = toFloat (round (toFloat blue / 0.255)) / 1000, alpha = toFloat (round (alpha * 1000)) / 1000 }


edges : List (Float -> Float -> Float)
edges =
    [ \x _ -> x, \x _ -> width - x, \_ y -> y, \_ y -> height - y ]


filled : Canvas.Color -> List (List ( Float, Float )) -> Canvas.Shape
filled color polygons =
    let
        snap v =
            toFloat (round (v * 10)) / 10

        cut distance polygon =
            case List.reverse polygon of
                [] ->
                    []

                last :: _ ->
                    List.foldl
                        (\( x, y ) ( kept, ( px, py ) ) ->
                            let
                                now =
                                    distance x y

                                before =
                                    distance px py

                                crossing =
                                    ( px + (x - px) * before / (before - now), py + (y - py) * before / (before - now) )
                            in
                            ( case ( now >= 0, before >= 0 ) of
                                ( True, True ) ->
                                    ( x, y ) :: kept

                                ( True, False ) ->
                                    ( x, y ) :: crossing :: kept

                                ( False, True ) ->
                                    crossing :: kept

                                ( False, False ) ->
                                    kept
                            , ( x, y )
                            )
                        )
                        ( [], last )
                        polygon
                        |> Tuple.first
                        |> List.reverse

        traced points =
            case
                if List.all (\( x, y ) -> x >= 0 && x <= width && y >= 0 && y <= height) points then
                    points

                else
                    List.foldl cut points edges
            of
                ( x, y ) :: rest ->
                    Canvas.MoveTo (snap x) (snap y) :: List.map (\( px, py ) -> Canvas.LineTo (snap px) (snap py)) rest ++ [ Canvas.Close ]

                [] ->
                    []
    in
    Canvas.Path { segments = List.concatMap traced polygons, fill = Just color, stroke = Nothing }


line : ( Float, Float ) -> ( Float, Float ) -> List Canvas.Segment
line ( ax, ay ) ( bx, by ) =
    let
        ( from, to ) =
            List.foldl
                (\distance ( t0, t1 ) ->
                    let
                        da =
                            distance ax ay

                        db =
                            distance bx by
                    in
                    case ( da >= 0, db >= 0 ) of
                        ( True, True ) ->
                            ( t0, t1 )

                        ( False, False ) ->
                            ( 1, 0 )

                        ( False, True ) ->
                            ( max t0 (da / (da - db)), t1 )

                        ( True, False ) ->
                            ( t0, min t1 (da / (da - db)) )
                )
                ( 0, 1 )
                edges
    in
    if from < to then
        [ Canvas.MoveTo (toFloat (round ((ax + (bx - ax) * from) * 10)) / 10) (toFloat (round ((ay + (by - ay) * from) * 10)) / 10)
        , Canvas.LineTo (toFloat (round ((ax + (bx - ax) * to) * 10)) / 10) (toFloat (round ((ay + (by - ay) * to) * 10)) / 10)
        ]

    else
        []


disc : Canvas.Color -> Float -> Float -> Float -> Canvas.Shape
disc color x y radius =
    Canvas.Path { segments = [ Canvas.Arc { x = x, y = y, radius = radius, from = 0, to = 6.2832 } ], fill = Just color, stroke = Nothing }


corners : Float -> Float -> Float -> Float -> List ( Float, Float )
corners x y w h =
    [ ( x, y ), ( x + w, y ), ( x + w, y + h ), ( x, y + h ) ]


box : Canvas.Color -> Float -> Float -> Float -> Float -> Canvas.Shape
box color x y w h =
    filled color [ corners x y w h ]