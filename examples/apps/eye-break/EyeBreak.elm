module EyeBreak exposing (main)

{-| Eye Break: the 20-20-20 rule. It waits in the app bar with the time left, and after every 20 minutes in TeaIDE it
asks you to look at something 6 m away for 20 seconds: a card in the open chat, a banner over any other app. Start
covers the screen with a dot to follow. It knows only how long you are in TeaIDE, never in which app, nor what you or
the agents write.
-}

import Bar
import Canvas
import Chat
import Live
import Widget exposing (Widget)


type Stage
    = Waiting Widget.Clock
    | Due
    | Resting Int


type alias Model =
    { every : Int, round : Bar.Round, stage : Stage }


type Msg
    = Counted Bar.Countdown
    | Start
    | Later
    | Every Int
    | Tick
    | Skipped


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { every = 20, round = { number = 1, seconds = 20 * 60 }, stage = Waiting (Widget.StandsAt { left = 20 * 60 }) }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \model -> Bar.countdown model.round Counted
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        again every seconds =
            ( { every = every, round = { number = model.round.number + 1, seconds = seconds }, stage = Waiting (Widget.StandsAt { left = seconds }) }, Cmd.none )
    in
    case ( msg, model.stage ) of
        ( Counted (Bar.Left left), Waiting _ ) ->
            ( { model | stage = Waiting left }, Cmd.none )

        ( Counted Bar.Over, Waiting _ ) ->
            ( { model | stage = Due }, Cmd.none )

        ( Counted _, _ ) ->
            ( model, Cmd.none )

        ( Start, _ ) ->
            ( { model | stage = Resting 20 }, Cmd.none )

        ( Later, _ ) ->
            again model.every (5 * 60)

        ( Every minutes, _ ) ->
            again minutes (minutes * 60)

        ( Tick, Resting left ) ->
            if left <= 1 then
                again model.every (model.every * 60)

            else
                ( { model | stage = Resting (left - 1) }, Cmd.none )

        ( Tick, _ ) ->
            ( model, Cmd.none )

        ( Skipped, _ ) ->
            again model.every (model.every * 60)


view : Model -> Widget Msg
view model =
    let
        choice minutes =
            { label = String.fromInt minutes ++ " min", onPick = Every minutes }

        others keep =
            List.map (\minutes -> Widget.Choosable (choice minutes)) (List.filter keep [ 20, 30, 45 ])
    in
    case model.stage of
        Waiting left ->
            Bar.waits
                { glyph = "◉"
                , reading = Widget.Clocks left
                , body =
                    [ Widget.clock left
                    , Widget.muted "until your eyes rest"
                    , Widget.oneOf
                        { chooser = Widget.AsSwitcher
                        , label = "Remind me every"
                        , before = others (\minutes -> minutes < model.every)
                        , picked = choice model.every
                        , after = others (\minutes -> minutes > model.every)
                        , helper = ""
                        }
                    ]
                , links = [ { label = "Rest now", onPress = Start } ]
                }

        Due ->
            Bar.asks
                { glyph = "◉"
                , reading = Widget.Says "Rest"
                , heading = "Time to rest your eyes"
                , text = String.fromInt model.every ++ " minutes in TeaIDE. Look at something 6 m away for 20 seconds."
                , go = { label = "Start 20 s", onPress = Start }
                , others = [ { label = "In 5 min", onPress = Later } ]
                }

        Resting left ->
            Chat.appear (Chat.Cover { seconds = 20, skipped = Skipped })
                (Widget.every 1000
                    Tick
                    (Widget.column
                        [ Widget.drawing
                            (Canvas.gl
                                { width = 480
                                , height = 200
                                , vertex = vertex
                                , fragment = fragment
                                , meshes = [ { mode = Canvas.TriangleStrip, attributes = [ { name = "position", size = 2, data = [ -1, -1, 1, -1, -1, 1, 1, 1 ] } ] } ]
                                , uniforms = [ ( "time", Canvas.Time ) ]
                                }
                            )
                        , Widget.heading (String.fromInt left)
                        , Widget.text "Follow the dot, then look at something 6 m away"
                        , Widget.muted "Your chats keep working underneath: the agent goes on, nothing you typed is lost."
                        ]
                    )
                )


vertex : String
vertex =
    String.join "\n"
        [ "attribute vec2 position;"
        , "varying vec2 place;"
        , "void main() {"
        , "    place = position * 0.5 + 0.5;"
        , "    gl_Position = vec4(position, 0.0, 1.0);"
        , "}"
        ]


fragment : String
fragment =
    String.join "\n"
        [ "precision mediump float;"
        , "uniform float time;"
        , "varying vec2 place;"
        , "void main() {"
        , "    float t = mod(time, 8.0) / 2.0;"
        , "    vec2 a = vec2(0.2, 0.7);"
        , "    vec2 b = vec2(0.8, 0.7);"
        , "    vec2 c = vec2(0.8, 0.25);"
        , "    vec2 d = vec2(0.2, 0.25);"
        , "    vec2 spot = t < 1.0 ? mix(a, b, t) : t < 2.0 ? mix(b, c, t - 1.0) : t < 3.0 ? mix(c, d, t - 2.0) : mix(d, a, t - 3.0);"
        , "    vec2 seen = (place - spot) * vec2(2.4, 1.0);"
        , "    float inside = 1.0 - smoothstep(0.035, 0.045, length(seen));"
        , "    gl_FragColor = vec4(vec3(0.03, 0.74, 0.73) * inside, inside);"
        , "}"
        ]
