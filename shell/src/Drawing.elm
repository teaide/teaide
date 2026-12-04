module Drawing exposing (Drawing, decoder, encode, handler, view)

{-| A widget's canvas as the display channel carries it (teagent's `Canvas.to_json`, R-T174), parsed once at the edge: WebGL shaders with their meshes and uniforms, or Canvas 2D shapes. `x-drawing` (shell/www/drawing.js) draws it; the shell keeps its GL context, its compiled shaders and its clock.
-}

import Html exposing (Html)
import Html.Attributes exposing (class, property)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import Protocol


{-| A canvas: its size in CSS pixels, what it draws, and the path from the canvas to its pointer handler, if it has one.
-}
type Drawing
    = Drawing { width : Int, height : Int, picture : Picture, pointer : Maybe (List Encode.Value) }


{-| WebGL (the shaders' GLSL and what they read) or Canvas 2D (shapes, in order).
-}
type Picture
    = Gl { vertex : String, fragment : String, meshes : List Mesh, uniforms : List Uniform }
    | Drawn (List Shape)


{-| How a mesh's vertices join.
-}
type Mode
    = Triangles
    | TriangleStrip
    | TriangleFan
    | Lines
    | LineStrip
    | Points


{-| One attribute of a mesh: `size` floats a vertex, in order.
-}
type alias Attribute =
    { name : String, size : Int, data : List Float }


type alias Mesh =
    { mode : Mode, vertices : Int, attributes : List Attribute }


{-| A value every vertex reads; `Time` is the shell's clock, in seconds since the canvas was first drawn.
-}
type Value
    = Float Float
    | Vec2 Float Float
    | Vec3 Float Float Float
    | Vec4 Float Float Float Float
    | Mat4 (List Float)
    | Time


type alias Uniform =
    { name : String, value : Value }


type alias Color =
    { red : Float, green : Float, blue : Float, alpha : Float }


type Segment
    = MoveTo Float Float
    | LineTo Float Float
    | QuadTo Float Float Float Float
    | CubicTo Float Float Float Float Float Float
    | Arc { x : Float, y : Float, radius : Float, from : Float, to : Float }
    | Close


type Shape
    = Path { segments : List Segment, fill : Maybe Color, stroke : Maybe { color : Color, width : Float } }
    | Text { x : Float, y : Float, text : String, size : Float, color : Color }
    | Image { x : Float, y : Float, width : Float, height : Float, source : String }


decoder : Decode.Decoder Drawing
decoder =
    let
        color =
            Decode.list Decode.float
                |> Decode.andThen
                    (\values ->
                        case values of
                            [ red, green, blue, alpha ] ->
                                Decode.succeed { red = red, green = green, blue = blue, alpha = alpha }

                            _ ->
                                Decode.fail "a colour of other than four numbers"
                    )

        mode =
            Decode.string
                |> Decode.andThen
                    (\name ->
                        case name of
                            "triangles" ->
                                Decode.succeed Triangles

                            "triangleStrip" ->
                                Decode.succeed TriangleStrip

                            "triangleFan" ->
                                Decode.succeed TriangleFan

                            "lines" ->
                                Decode.succeed Lines

                            "lineStrip" ->
                                Decode.succeed LineStrip

                            "points" ->
                                Decode.succeed Points

                            other ->
                                Decode.fail ("unknown mesh mode " ++ other)
                    )

        attribute =
            Decode.map3 Attribute (Decode.field "name" Decode.string) (Decode.field "size" Decode.int) (Decode.field "data" (Decode.list Decode.float))

        mesh =
            Decode.map3 Mesh (Decode.field "mode" mode) (Decode.field "vertices" Decode.int) (Decode.field "attributes" (Decode.list attribute))

        value kind values =
            case ( kind, values ) of
                ( "float", [ a ] ) ->
                    Decode.succeed (Float a)

                ( "vec2", [ a, b ] ) ->
                    Decode.succeed (Vec2 a b)

                ( "vec3", [ a, b, c ] ) ->
                    Decode.succeed (Vec3 a b c)

                ( "vec4", [ a, b, c, d ] ) ->
                    Decode.succeed (Vec4 a b c d)

                ( "mat4", _ ) ->
                    if List.length values == 16 then
                        Decode.succeed (Mat4 values)

                    else
                        Decode.fail "a mat4 uniform without 16 numbers"

                ( "time", [] ) ->
                    Decode.succeed Time

                _ ->
                    Decode.fail ("a " ++ kind ++ " uniform with " ++ String.fromInt (List.length values) ++ " numbers")

        uniform =
            Decode.map2 Uniform
                (Decode.field "name" Decode.string)
                (Decode.map2 Tuple.pair (Decode.field "kind" Decode.string) (Decode.field "values" (Decode.list Decode.float)) |> Decode.andThen (\( kind, values ) -> value kind values))

        segment =
            Decode.map2 Tuple.pair (Decode.index 0 Decode.string) (Decode.list Decode.value)
                |> Decode.andThen
                    (\( tag, items ) ->
                        case ( tag, Decode.decodeValue (Decode.list Decode.float) (Encode.list identity (List.drop 1 items)) ) of
                            ( "move", Ok [ x, y ] ) ->
                                Decode.succeed (MoveTo x y)

                            ( "line", Ok [ x, y ] ) ->
                                Decode.succeed (LineTo x y)

                            ( "quad", Ok [ cx, cy, x, y ] ) ->
                                Decode.succeed (QuadTo cx cy x y)

                            ( "cubic", Ok [ ax, ay, bx, by, x, y ] ) ->
                                Decode.succeed (CubicTo ax ay bx by x y)

                            ( "arc", Ok [ x, y, radius, from, to ] ) ->
                                Decode.succeed (Arc { x = x, y = y, radius = radius, from = from, to = to })

                            ( "close", Ok [] ) ->
                                Decode.succeed Close

                            _ ->
                                Decode.fail ("a path segment " ++ tag ++ " with other numbers than it takes")
                    )

        shape =
            Decode.oneOf
                [ Decode.map3 (\segments fill stroke -> Path { segments = segments, fill = fill, stroke = stroke })
                    (Decode.field "path" (Decode.list segment))
                    (Decode.field "fill" (Decode.nullable color))
                    (Decode.field "stroke" (Decode.nullable (Decode.map2 (\shade width -> { color = shade, width = width }) (Decode.field "color" color) (Decode.field "width" Decode.float))))
                , Decode.field "text"
                    (Decode.map5 (\x y words size shade -> Text { x = x, y = y, text = words, size = size, color = shade })
                        (Decode.field "x" Decode.float)
                        (Decode.field "y" Decode.float)
                        (Decode.field "text" Decode.string)
                        (Decode.field "size" Decode.float)
                        (Decode.field "color" color)
                    )
                , Decode.field "image"
                    (Decode.map5 (\x y width height source -> Image { x = x, y = y, width = width, height = height, source = source })
                        (Decode.field "x" Decode.float)
                        (Decode.field "y" Decode.float)
                        (Decode.field "width" Decode.float)
                        (Decode.field "height" Decode.float)
                        (Decode.field "source" Decode.string)
                    )
                ]

        picture =
            Decode.oneOf
                [ Decode.map4 (\vertex fragment meshes uniforms -> Gl { vertex = vertex, fragment = fragment, meshes = meshes, uniforms = uniforms })
                    (Decode.field "vertex" Decode.string)
                    (Decode.field "fragment" Decode.string)
                    (Decode.field "meshes" (Decode.list mesh))
                    (Decode.field "uniforms" (Decode.list uniform))
                , Decode.map Drawn (Decode.field "shapes" (Decode.list shape))
                ]

        step =
            Decode.oneOf [ Decode.map Encode.int Decode.int, Decode.map Encode.string Decode.string ]
    in
    Decode.map4 (\width height drawn pointer -> Drawing { width = width, height = height, picture = drawn, pointer = pointer })
        (Decode.field "width" Decode.int)
        (Decode.field "height" Decode.int)
        (Decode.field "picture" picture)
        (Decode.field "pointer" (Decode.nullable (Decode.list step)))


encode : Drawing -> Encode.Value
encode (Drawing drawing) =
    let
        floats values =
            Encode.list Encode.float values

        color shade =
            floats [ shade.red, shade.green, shade.blue, shade.alpha ]

        modeName mode =
            case mode of
                Triangles ->
                    "triangles"

                TriangleStrip ->
                    "triangleStrip"

                TriangleFan ->
                    "triangleFan"

                Lines ->
                    "lines"

                LineStrip ->
                    "lineStrip"

                Points ->
                    "points"

        uniform each =
            let
                ( kind, values ) =
                    case each.value of
                        Float a ->
                            ( "float", [ a ] )

                        Vec2 a b ->
                            ( "vec2", [ a, b ] )

                        Vec3 a b c ->
                            ( "vec3", [ a, b, c ] )

                        Vec4 a b c d ->
                            ( "vec4", [ a, b, c, d ] )

                        Mat4 all ->
                            ( "mat4", all )

                        Time ->
                            ( "time", [] )
            in
            Encode.object [ ( "name", Encode.string each.name ), ( "kind", Encode.string kind ), ( "values", floats values ) ]

        segment each =
            case each of
                MoveTo x y ->
                    Encode.list identity (Encode.string "move" :: List.map Encode.float [ x, y ])

                LineTo x y ->
                    Encode.list identity (Encode.string "line" :: List.map Encode.float [ x, y ])

                QuadTo cx cy x y ->
                    Encode.list identity (Encode.string "quad" :: List.map Encode.float [ cx, cy, x, y ])

                CubicTo ax ay bx by x y ->
                    Encode.list identity (Encode.string "cubic" :: List.map Encode.float [ ax, ay, bx, by, x, y ])

                Arc arc ->
                    Encode.list identity (Encode.string "arc" :: List.map Encode.float [ arc.x, arc.y, arc.radius, arc.from, arc.to ])

                Close ->
                    Encode.list Encode.string [ "close" ]

        shape each =
            case each of
                Path path ->
                    Encode.object
                        [ ( "path", Encode.list segment path.segments )
                        , ( "fill", Maybe.withDefault Encode.null (Maybe.map color path.fill) )
                        , ( "stroke", Maybe.withDefault Encode.null (Maybe.map (\stroke -> Encode.object [ ( "color", color stroke.color ), ( "width", Encode.float stroke.width ) ]) path.stroke) )
                        ]

                Text text ->
                    Encode.object [ ( "text", Encode.object [ ( "x", Encode.float text.x ), ( "y", Encode.float text.y ), ( "text", Encode.string text.text ), ( "size", Encode.float text.size ), ( "color", color text.color ) ] ) ]

                Image image ->
                    Encode.object [ ( "image", Encode.object [ ( "x", Encode.float image.x ), ( "y", Encode.float image.y ), ( "width", Encode.float image.width ), ( "height", Encode.float image.height ), ( "source", Encode.string image.source ) ] ) ]
    in
    Encode.object
        [ ( "width", Encode.int drawing.width )
        , ( "height", Encode.int drawing.height )
        , ( "pointer", Maybe.withDefault Encode.null (Maybe.map (Encode.list identity) drawing.pointer) )
        , ( "picture"
          , case drawing.picture of
                Gl gl ->
                    Encode.object
                        [ ( "vertex", Encode.string gl.vertex )
                        , ( "fragment", Encode.string gl.fragment )
                        , ( "meshes"
                          , Encode.list
                                (\mesh ->
                                    Encode.object
                                        [ ( "mode", Encode.string (modeName mesh.mode) )
                                        , ( "vertices", Encode.int mesh.vertices )
                                        , ( "attributes", Encode.list (\each -> Encode.object [ ( "name", Encode.string each.name ), ( "size", Encode.int each.size ), ( "data", floats each.data ) ]) mesh.attributes )
                                        ]
                                )
                                gl.meshes
                          )
                        , ( "uniforms", Encode.list uniform gl.uniforms )
                        ]

                Drawn shapes ->
                    Encode.object [ ( "shapes", Encode.list shape shapes ) ]
          )
        ]


handler : Drawing -> Maybe (List Encode.Value)
handler (Drawing drawing) =
    drawing.pointer


view : Drawing -> Maybe (Protocol.Pointer -> msg) -> Html msg
view drawing onPointer =
    Html.node "x-drawing"
        (class "w-drawing"
            :: property "drawing" (encode drawing)
            :: Maybe.withDefault [] (Maybe.map (\toMsg -> [ Html.Events.on "drawing-pointer" (Decode.map toMsg (Decode.field "detail" Protocol.pointerDecoder)) ]) onPointer)
        )
        []
