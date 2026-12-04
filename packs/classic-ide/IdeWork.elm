module IdeWork exposing (main)

{-| The Classic IDE's chart of the agents' work, drawn with shaders (Widget.drawing, docs/apps.md "Canvas and GLSL"): one ribbon per agent over time, coloured by what it does: working, waiting for you, done or broken. It reads the Bus `agents` rows and keeps each agent's changes of state as it sees them; an agent seen for the first time starts at its row's `since`, and every later change is stamped with the newest `since` of any agent. A ribbon at work shimmers and one that needs you breathes, on the shell's clock. Each ribbon is named at its left with its agent's title and a word for its state (`Widget.labelled`), so the chart reads without its colours; a press on a ribbon gives its tokens under the chart.
-}

import Bus
import Canvas
import Live
import Widget


{-| What an agent does, as the chart colours it; a queued agent or one that is quiet is working, one the person stopped is done.
-}
type Phase
    = Working
    | Waiting
    | Finished
    | Broken


type alias Span =
    { phase : Phase, from : Float }


{-| An agent's ribbon: its row as last seen, its newest span and the ones before it, newest first.
-}
type alias Lane =
    { agent : Bus.Agent, newest : Span, earlier : List Span }


type alias Model =
    { lanes : List Lane, latest : Float, picked : Maybe String }


type Msg
    = GotAgents (List Bus.Agent)
    | Pointed Canvas.Pointer


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { lanes = [], latest = 0, picked = Nothing }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Bus.on Bus.agents GotAgents
        }


lanePixels : Int
lanePixels =
    24


shown : Model -> List Lane
shown model =
    List.drop (List.length model.lanes - 12) model.lanes


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotAgents rows ->
            let
                phaseOf state =
                    case state of
                        Bus.Running ->
                            Working

                        Bus.Queued ->
                            Working

                        Bus.NotResponding _ ->
                            Working

                        Bus.NeedsYou ->
                            Waiting

                        Bus.Done ->
                            Finished

                        Bus.Stopped ->
                            Finished

                        Bus.Failed ->
                            Broken

                latest =
                    List.foldl (\row most -> max row.since most) model.latest rows

                kept =
                    List.map
                        (\lane ->
                            Maybe.withDefault lane
                                (Maybe.map
                                    (\row ->
                                        if phaseOf row.state == lane.newest.phase then
                                            { lane | agent = row }

                                        else
                                            { agent = row, newest = { phase = phaseOf row.state, from = latest }, earlier = lane.newest :: lane.earlier }
                                    )
                                    (List.head (List.filter (\row -> row.id == lane.agent.id) rows))
                                )
                        )
                        model.lanes

                fresh =
                    List.filter (\row -> not (List.any (\lane -> lane.agent.id == row.id) model.lanes)) rows
                        |> List.map (\row -> { agent = row, newest = { phase = phaseOf row.state, from = row.since }, earlier = [] })
            in
            ( { model | lanes = kept ++ fresh, latest = latest }, Cmd.none )

        Pointed pointer ->
            case pointer.press of
                Canvas.Down ->
                    let
                        at =
                            List.head (List.drop (floor (pointer.y / toFloat lanePixels)) (shown model))
                    in
                    ( { model
                        | picked =
                            Maybe.andThen
                                (\lane ->
                                    if model.picked == Just lane.agent.id then
                                        Nothing

                                    else
                                        Just lane.agent.id
                                )
                                at
                      }
                    , Cmd.none
                    )

                _ ->
                    ( model, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        lanes =
            shown model

        first =
            List.foldl (\lane earliest -> min earliest (Maybe.withDefault lane.newest (List.head (List.reverse lane.earlier))).from) model.latest lanes

        span =
            max 60 (model.latest - first)

        at moment =
            0.97 * (moment - first) / span

        count phase =
            List.length (List.filter (\lane -> lane.newest.phase == phase) lanes)

        word phase =
            case phase of
                Working ->
                    "working"

                Waiting ->
                    "needs you"

                Finished ->
                    "done"

                Broken ->
                    "broken"

        shade phase =
            case phase of
                Working ->
                    [ 0.271, 0.537, 1.0, 1.0 ]

                Waiting ->
                    [ 0.933, 0.325, 0.588, 1.0 ]

                Finished ->
                    [ 0.141, 0.631, 0.282, 1.0 ]

                Broken ->
                    [ 0.98, 0.302, 0.337, 1.0 ]

        motion phase =
            case phase of
                Working ->
                    1

                Waiting ->
                    2

                Finished ->
                    0

                Broken ->
                    0

        quad row left right color moving =
            let
                top =
                    toFloat row + 0.25

                bottom =
                    toFloat row + 0.75
            in
            List.map (\( x, y ) -> { corner = [ x, y ], shade = color, motion = moving })
                [ ( left, top ), ( right, top ), ( left, bottom ), ( left, bottom ), ( right, top ), ( right, bottom ) ]

        ribbon row lane =
            let
                spans =
                    List.reverse (lane.newest :: lane.earlier)

                ends =
                    List.map .from (List.drop 1 spans) ++ [ model.latest ]

                track =
                    quad row
                        0
                        1
                        (if model.picked == Just lane.agent.id then
                            [ 0.553, 0.553, 0.553, 0.3 ]

                         else
                            [ 0.553, 0.553, 0.553, 0.14 ]
                        )
                        0
            in
            track
                ++ List.concat
                    (List.map2
                        (\each end ->
                            case each.phase of
                                Finished ->
                                    quad row (at each.from) (at each.from + 0.012) (shade each.phase) 0

                                Broken ->
                                    quad row (at each.from) (at each.from + 0.012) (shade each.phase) 0

                                _ ->
                                    quad row (at each.from) (max (at end) (at each.from + 0.012)) (shade each.phase) (motion each.phase)
                        )
                        spans
                        ends
                    )

        vertices =
            List.concat (List.indexedMap ribbon lanes)

        chart =
            Canvas.gl
                { width = 960
                , height = lanePixels * List.length lanes
                , vertex = """
attribute vec2 corner;
attribute vec4 shade;
attribute float motion;
uniform float lanes;
varying vec4 color;
varying float kind;
varying float along;
void main() {
    gl_Position = vec4(corner.x * 2.0 - 1.0, 1.0 - 2.0 * corner.y / lanes, 0.0, 1.0);
    color = shade;
    kind = motion;
    along = corner.x;
}
"""
                , fragment = """
precision mediump float;
uniform float time;
varying vec4 color;
varying float kind;
varying float along;
void main() {
    float working = 1.0 - step(0.5, abs(kind - 1.0));
    float waiting = 1.0 - step(0.5, abs(kind - 2.0));
    float wave = pow(0.5 + 0.5 * sin(6.2831 * (along * 3.0 - time * 0.12)), 12.0);
    float breath = 0.82 + 0.18 * sin(time * 1.6);
    vec3 lit = min(color.rgb + vec3(0.16 * wave * working), vec3(1.0));
    gl_FragColor = vec4(lit, color.a * mix(1.0, breath, waiting));
}
"""
                , meshes =
                    [ { mode = Canvas.Triangles
                      , attributes =
                            [ { name = "corner", size = 2, data = List.concatMap .corner vertices }
                            , { name = "shade", size = 4, data = List.concatMap .shade vertices }
                            , { name = "motion", size = 1, data = List.map .motion vertices }
                            ]
                      }
                    ]
                , uniforms = [ ( "time", Canvas.Time ), ( "lanes", Canvas.Float (toFloat (List.length lanes)) ) ]
                }
                |> Canvas.onPointer Pointed

        minutes =
            round (span / 60)

        picked =
            List.head (List.filter (\lane -> model.picked == Just lane.agent.id) lanes)
    in
    case lanes of
        [] ->
            Widget.emptyState Widget.NoData "No agents at work yet" "Each agent's work shows here as a ribbon over time, coloured by what it does, once a goal starts." []

        _ ->
            Widget.column
                [ Widget.line
                    [ Widget.tag Widget.Blue ("Working " ++ String.fromInt (count Working))
                    , Widget.tag Widget.Magenta ("Needs you " ++ String.fromInt (count Waiting))
                    , Widget.tag Widget.Green ("Done " ++ String.fromInt (count Finished))
                    , Widget.tag Widget.Red ("Broken " ++ String.fromInt (count Broken))
                    ]
                , Widget.labelled { pitch = lanePixels, rows = List.map (\lane -> { label = lane.agent.title, note = word lane.newest.phase }) lanes } (Widget.drawing chart)
                , Maybe.withDefault
                    (Widget.muted
                        ("The last "
                            ++ (if minutes <= 1 then
                                    "minute"

                                else
                                    String.fromInt minutes ++ " minutes"
                               )
                            ++ ", oldest agent on top. Press a ribbon for its tokens."
                        )
                    )
                    (Maybe.map (\lane -> Widget.text (lane.agent.title ++ ": " ++ word lane.newest.phase ++ ", " ++ String.fromInt lane.agent.tokens ++ " tokens")) picked)
                ]
