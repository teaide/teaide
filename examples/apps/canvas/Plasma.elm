module Plasma exposing (main)

{-| Plasma: a GLSL shader whose rings ripple with time out of a centre; press the canvas to move the centre.
-}

import Canvas
import Live
import Widget exposing (Widget)


type alias Model =
    { x : Float, y : Float }


type Msg
    = Pointed Canvas.Pointer


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { x = 0.5, y = 0.5 }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Pointed pointer ->
            case pointer.press of
                Canvas.Up ->
                    ( model, Cmd.none )

                _ ->
                    ( { x = pointer.x / 320, y = 1 - pointer.y / 200 }, Cmd.none )


view : Model -> Widget Msg
view model =
    Widget.column
        [ Widget.heading "Plasma"
        , Widget.drawing
            (Canvas.gl
                { width = 320
                , height = 200
                , vertex = vertex
                , fragment = fragment
                , meshes = [ { mode = Canvas.TriangleStrip, attributes = [ { name = "position", size = 2, data = [ -1, -1, 1, -1, -1, 1, 1, 1 ] } ] } ]
                , uniforms = [ ( "time", Canvas.Time ), ( "centre", Canvas.Vec2 model.x model.y ) ]
                }
                |> Canvas.onPointer Pointed
            )
        , Widget.muted ("Centre at " ++ String.fromInt (round (model.x * 100)) ++ "%, " ++ String.fromInt (round (model.y * 100)) ++ "%")
        ]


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
        , "uniform vec2 centre;"
        , "varying vec2 place;"
        , "void main() {"
        , "    float rings = sin(distance(place, centre) * 24.0 - time * 3.0) * 0.5 + 0.5;"
        , "    gl_FragColor = vec4(mix(vec3(0.06, 0.38, 0.99), vec3(0.93, 0.33, 0.62), rings), 1.0);"
        , "}"
        ]
