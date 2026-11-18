module Main exposing (main)

import Browser
import Browser.Events
import Html exposing (Html)
import Html.Attributes exposing (class, style)
import Html.Events
import Html.Lazy
import Json.Decode as Decode
import Svg
import Svg.Attributes
import Time


type Status
    = Running
    | Queued
    | Done
    | NeedsYou
    | Failed


type alias Node =
    { id : Int, x : Float, y : Float, status : Status }


type alias Edge =
    { from : Node, to : Node }


type alias Camera =
    { x : Float, y : Float, zoom : Float }


type Drag
    = Idle
    | Panning { x : Float, y : Float }


type Wheel
    = Scroll { dx : Float, dy : Float }
    | Pinch { delta : Float, x : Float, y : Float }


type alias Model =
    { camera : Camera, drag : Drag, nodes : List Node, edges : List Edge, tick : Int }


type Msg
    = Pressed { x : Float, y : Float }
    | Moved { x : Float, y : Float }
    | Released
    | Wheeled Wheel
    | Ticked Time.Posix


main : Program () Model Msg
main =
    Browser.element
        { init = \_ -> ( initial, Cmd.none )
        , update = \msg model -> ( update msg model, Cmd.none )
        , view = view
        , subscriptions = subscriptions
        }


initial : Model
initial =
    let
        nodes =
            List.range 0 499
                |> List.map
                    (\i ->
                        { id = i
                        , x = toFloat (modBy 25 i) * 220
                        , y = toFloat (i // 25) * 120
                        , status = Queued
                        }
                    )

        edges =
            List.map2 Edge nodes (List.drop 1 nodes)
                ++ List.map2 Edge nodes (List.drop 25 nodes)
    in
    { camera = { x = 0, y = 0, zoom = 0.5 }, drag = Idle, nodes = nodes, edges = edges, tick = 0 }


update : Msg -> Model -> Model
update msg model =
    case msg of
        Pressed point ->
            { model | drag = Panning point }

        Moved point ->
            case model.drag of
                Panning last ->
                    { model
                        | drag = Panning point
                        , camera = pan (point.x - last.x) (point.y - last.y) model.camera
                    }

                Idle ->
                    model

        Released ->
            { model | drag = Idle }

        Wheeled (Scroll delta) ->
            { model | camera = pan -delta.dx -delta.dy model.camera }

        Wheeled (Pinch pinch) ->
            { model | camera = zoomAt pinch model.camera }

        Ticked _ ->
            let
                first =
                    modBy 50 model.tick * 10

                cycle status =
                    case status of
                        Queued ->
                            Running

                        Running ->
                            NeedsYou

                        NeedsYou ->
                            Done

                        Done ->
                            Failed

                        Failed ->
                            Queued

                touch node =
                    if node.id >= first && node.id < first + 10 then
                        { node | status = cycle node.status }

                    else
                        node
            in
            { model | tick = model.tick + 1, nodes = List.map touch model.nodes }


pan : Float -> Float -> Camera -> Camera
pan dx dy camera =
    { camera | x = camera.x + dx, y = camera.y + dy }


zoomAt : { delta : Float, x : Float, y : Float } -> Camera -> Camera
zoomAt pinch camera =
    let
        zoom =
            clamp 0.05 4 (camera.zoom * e ^ (-pinch.delta / 100))

        ratio =
            zoom / camera.zoom
    in
    { x = pinch.x - (pinch.x - camera.x) * ratio
    , y = pinch.y - (pinch.y - camera.y) * ratio
    , zoom = zoom
    }


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        drag =
            case model.drag of
                Panning _ ->
                    [ Browser.Events.onMouseMove (Decode.map Moved point)
                    , Browser.Events.onMouseUp (Decode.succeed Released)
                    ]

                Idle ->
                    []
    in
    Sub.batch (Time.every 1000 Ticked :: drag)


point : Decode.Decoder { x : Float, y : Float }
point =
    Decode.map2 (\x y -> { x = x, y = y })
        (Decode.field "clientX" Decode.float)
        (Decode.field "clientY" Decode.float)


wheel : Decode.Decoder ( Msg, Bool )
wheel =
    let
        classify pinching dx dy x y =
            if pinching then
                Pinch { delta = dy, x = x, y = y }

            else
                Scroll { dx = dx, dy = dy }
    in
    Decode.map5 classify
        (Decode.field "ctrlKey" Decode.bool)
        (Decode.field "deltaX" Decode.float)
        (Decode.field "deltaY" Decode.float)
        (Decode.field "clientX" Decode.float)
        (Decode.field "clientY" Decode.float)
        |> Decode.map (\w -> ( Wheeled w, True ))


view : Model -> Html Msg
view model =
    Html.div
        [ class "viewport"
        , Html.Events.on "mousedown" (Decode.map Pressed point)
        , Html.Events.preventDefaultOn "wheel" wheel
        ]
        [ Html.div
            [ class "world"
            , style "transform"
                ("translate("
                    ++ String.fromFloat model.camera.x
                    ++ "px, "
                    ++ String.fromFloat model.camera.y
                    ++ "px) scale("
                    ++ String.fromFloat model.camera.zoom
                    ++ ")"
                )
            ]
            [ Html.Lazy.lazy viewEdges model.edges
            , Html.div [ class "nodes" ] (List.map viewNode model.nodes)
            ]
        ]


viewEdges : List Edge -> Html Msg
viewEdges edges =
    Svg.svg [ Svg.Attributes.class "edges", Svg.Attributes.width "5500", Svg.Attributes.height "2400" ]
        (List.map
            (\edge ->
                Svg.line
                    [ Svg.Attributes.x1 (String.fromFloat (edge.from.x + 90))
                    , Svg.Attributes.y1 (String.fromFloat (edge.from.y + 30))
                    , Svg.Attributes.x2 (String.fromFloat (edge.to.x + 90))
                    , Svg.Attributes.y2 (String.fromFloat (edge.to.y + 30))
                    ]
                    []
            )
            edges
        )


viewNode : Node -> Html Msg
viewNode node =
    let
        ( name, word, sign ) =
            case node.status of
                Running ->
                    ( "running", "работает", "●" )

                Queued ->
                    ( "queued", "в очереди", "○" )

                Done ->
                    ( "done", "готово", "✓" )

                NeedsYou ->
                    ( "needs-you", "ждёт тебя", "!" )

                Failed ->
                    ( "failed", "упал", "×" )
    in
    Html.div
        [ class ("node " ++ name)
        , style "left" (String.fromFloat node.x ++ "px")
        , style "top" (String.fromFloat node.y ++ "px")
        ]
        [ Html.span [ class "label" ] [ Html.text ("agent-" ++ String.fromInt node.id) ]
        , Html.span [ class "status" ] [ Html.text (sign ++ " " ++ word) ]
        ]
