module EyeBreak exposing (main)

{-| Eye Break: after every 20 minutes in chats (the 20-20-20 rule) a card in the chat asks you to look at something
6 m away for 20 seconds; Start covers the screen with a dot to follow and a countdown. It knows only that you are in a
chat and for how long, never what you or the agents write.
-}

import Canvas
import Chat
import Live
import Widget exposing (Widget)


type Stage
    = Waiting
    | Due
    | Choosing
    | Resting Int


type alias Model =
    { minutes : Int, every : Int, due : Int, stage : Stage }


type Msg
    = GotActivity Chat.Activity
    | Start
    | Later
    | Settings
    | Every Int
    | Tick
    | Skipped


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { minutes = 0, every = 20, due = 20, stage = Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Chat.listen GotActivity
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        rested =
            ( { model | stage = Waiting, due = model.minutes + model.every }, Cmd.none )
    in
    case msg of
        GotActivity activity ->
            case model.stage of
                Waiting ->
                    if activity.minutes >= model.due then
                        ( { model | minutes = activity.minutes, stage = Due }, Cmd.none )

                    else
                        ( { model | minutes = activity.minutes }, Cmd.none )

                _ ->
                    ( { model | minutes = activity.minutes }, Cmd.none )

        Start ->
            ( { model | stage = Resting 20 }, Cmd.none )

        Later ->
            ( { model | stage = Waiting, due = model.minutes + 5 }, Cmd.none )

        Settings ->
            ( { model | stage = Choosing }, Cmd.none )

        Every minutes ->
            ( { model | every = minutes, due = model.minutes + minutes, stage = Waiting }, Cmd.none )

        Tick ->
            case model.stage of
                Resting left ->
                    if left <= 1 then
                        rested

                    else
                        ( { model | stage = Resting (left - 1) }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        Skipped ->
            rested


view : Model -> Widget Msg
view model =
    case model.stage of
        Waiting ->
            Widget.panel "Eye Break"
                [ Widget.text ("Next break after " ++ String.fromInt model.due ++ " minutes in chats.")
                , Widget.muted ("You have been in chats for " ++ String.fromInt model.minutes ++ " minutes.")
                , Widget.line [ Widget.button "Every 20 min" (Every 20), Widget.button "Every 30 min" (Every 30), Widget.button "Every 45 min" (Every 45) ]
                ]

        Due ->
            Chat.appear Chat.Inline
                (Widget.column
                    [ Widget.text ("You've been reading code for " ++ String.fromInt model.every ++ " minutes. Look at something 6 m away for 20 seconds.")
                    , Widget.line [ Widget.button "Start 20 s" Start, Widget.tonedButton Widget.Muted "In 5 min" Later, Widget.tonedButton Widget.Muted "Settings" Settings ]
                    ]
                )

        Choosing ->
            Chat.appear Chat.Inline
                (Widget.column
                    [ Widget.text "Remind me after this many minutes in chats:"
                    , Widget.line [ Widget.button "20 min" (Every 20), Widget.button "30 min" (Every 30), Widget.button "45 min" (Every 45) ]
                    ]
                )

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
