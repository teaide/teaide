module Browse exposing (Aim(..), At(..), Box, Chat(..), Crumb, Driver(..), Frame, Go(..), Happened, Input(..), Line, Logged, Mark, Outline, Part(..), Pick, Pinned, PinState(..), Pointer, Problem(..), Request, Site, Take(..), Target(..), copy, fit, forget, go, handBack, hover, input, listen, logs, look, open, pick, pin, pins, resolve)

{-| The project's shared browser (board I), as the person running the widget, with that person's rights: one Chrome
the people and the agent of a chat watch and drive together. `Browse.look after` waits up to 2 s for a frame newer
than `after` (a JPEG data URL, with who drives, the others' pointers, where the open pins' elements are now and the
counts of console lines and requests); `Browse.fit` lays the page out for a window of a size, for everyone;
`Browse.open`, `Browse.input` and `Browse.go` drive the page and take it from the agent, `Browse.handBack` gives it
back; `Browse.hover` shares the pointer and tells what is under it; `Browse.pick` picks an element or a region
(selector, HTML, styles, crop, source); `Browse.pin` sends the last pick to a chat with words, `Browse.resolve`
resolves a pin; `Browse.pins` reads every pin; `Browse.logs` reads the console, the requests and the signed-in sites, `Browse.forget` signs out of
one site or all. `Browse.listen` gives the journal's `browser.pinned`, `browser.pin_resolved` and `browser.driven`.
It needs `"browse": "acts"` in app.json's rights.modules, and `"listen": "reads"` to listen.

    update msg model =
        case msg of
            Looked (Ok frame) ->
                ( { model | frame = Just frame }, Live.attempt Looked (Browse.look frame.seq) )

-}

import Agent exposing (Task)
import Feed
import Json.Decode as Decode
import Json.Encode as Encode
import Live


{-| A box on the page, in its CSS pixels: a frame's width and height say how many there are.
-}
type alias Box =
    { x : Float, y : Float, width : Float, height : Float }


{-| An outline drawn over the page with its tag, such as `button "Publish" · 96 × 44`.
-}
type alias Outline =
    { box : Box, tag : String }


{-| Someone else's pointer on the page, by their handle and name.
-}
type alias Pointer =
    { person : String, name : String, x : Float, y : Float, outline : Maybe Outline }


{-| Where an open pin's element is on the page now.
-}
type alias Mark =
    { pin : Int, box : Box }


{-| A pin someone put on a page: its number, who by, the page, what it points at and the words.
-}
type alias Pinned =
    { pin : Int, by : String, url : String, selector : String, words : String, state : PinState }


{-| Whether a pin still waits.
-}
type PinState
    = Open
    | Resolved


{-| Who drives the page.
-}
type Driver
    = Nobody
    | AgentDrives String
    | PersonDrives { person : String, name : String }


{-| One frame of the page; `image` is `Nothing` when nothing newer came.
-}
type alias Frame =
    { seq : Int, image : Maybe String, width : Int, height : Int, url : String, title : String, driver : Driver, pointers : List Pointer, marks : List Mark, console : Int, network : Int }


{-| What a person does on the page.
-}
type Input
    = Down Float Float
    | Up Float Float
    | Move Float Float
    | Wheel Float Float Float Float
    | Text String
    | Key String
    | SelectAll
    | Undo
    | Redo


{-| Whether selected text stays on the page or is taken out of its field.
-}
type Take
    = Copy
    | Cut


{-| Back, forward or reload.
-}
type Go
    = Back
    | Forward
    | Reload


{-| What the pointer does: points, picks an element, or draws a band.
-}
type Aim
    = Pointing
    | Picking
    | Banding Box


{-| What to pick: the element at a point, the elements in a band, or a node a crumb names.
-}
type At
    = AtPoint Float Float
    | AtRegion Box
    | AtNode Int


{-| What a pick took: one element, or a region of several.
-}
type Target
    = Element Int
    | Region Int


{-| An ancestor of a picked element, outermost first, such as `form › header`.
-}
type alias Crumb =
    { node : Int, label : String }


{-| A pick; `crop` is a PNG data URL, `source` the file and line when the page's framework tells.
-}
type alias Pick =
    { target : Target, selector : String, tag : String, box : Box, html : String, styles : String, crop : String, source : Maybe String, path : List Crumb, url : String }


{-| A part of a pick that a pin sends.
-}
type Part
    = SelectorPart
    | HtmlPart
    | StylesPart
    | CropPart
    | SourcePart


{-| The chat a pin goes to.
-}
type Chat
    = Thread String
    | Goal String


{-| A console line.
-}
type alias Line =
    { level : String, text : String }


{-| A network request.
-}
type alias Request =
    { verb : String, status : Int, path : String, ms : Int }


{-| A site the browser is signed in to, by its cookies.
-}
type alias Site =
    { origin : String, cookies : Int }


{-| The page's logs.
-}
type alias Logged =
    { console : List Line, network : List Request, sites : List Site }


{-| An event of the journal: `browser.pinned`, `browser.pin_resolved` or `browser.driven`.
-}
type alias Happened =
    { seq : Int, kind : String, payload : Decode.Value }


{-| Why a call did not happen.
-}
type Problem
    = NotAllowed
    | NobodyPressed
    | Declined
    | NotGranted
    | Failed String


replied : String -> Decode.Decoder a -> Decode.Value -> Task Problem a
replied kind decoder answer =
    case Decode.decodeValue (Decode.index 0 (Decode.field "kind" Decode.string |> Decode.andThen (\said -> if said == kind then Decode.field "payload" decoder else Decode.fail said))) answer of
        Ok told ->
            Agent.succeed told

        Err _ ->
            Agent.fail (Failed ("no " ++ kind ++ " came back"))


carrying : String -> List ( String, Encode.Value ) -> Encode.Value
carrying word fields =
    Encode.list identity [ Encode.string word, Encode.object fields ]


boxValue : Box -> Encode.Value
boxValue box =
    Encode.object [ ( "x", Encode.float box.x ), ( "y", Encode.float box.y ), ( "width", Encode.float box.width ), ( "height", Encode.float box.height ) ]


boxDecoder : Decode.Decoder Box
boxDecoder =
    Decode.map4 Box (Decode.field "x" Decode.float) (Decode.field "y" Decode.float) (Decode.field "width" Decode.float) (Decode.field "height" Decode.float)


outlineDecoder : Decode.Decoder Outline
outlineDecoder =
    Decode.map2 Outline (Decode.field "box" boxDecoder) (Decode.field "tag" Decode.string)


maybeField : String -> Decode.Decoder a -> Decode.Decoder (Maybe a)
maybeField name decoder =
    Decode.oneOf [ Decode.field name (Decode.nullable decoder), Decode.succeed Nothing ]


look : Int -> Task Problem Frame
look after =
    let
        driver =
            Feed.constructor
                |> Decode.andThen
                    (\word ->
                        case word of
                            "agent" ->
                                Decode.index 1 (Decode.map AgentDrives (Decode.field "agent" Decode.string))

                            "person" ->
                                Decode.index 1 (Decode.map PersonDrives (Decode.field "by" (Decode.map2 (\person name -> { person = person, name = name }) (Decode.field "person" Decode.string) (Decode.field "name" Decode.string))))

                            _ ->
                                Decode.succeed Nobody
                    )

        pointer =
            Decode.map5 Pointer
                (Decode.field "person" Decode.string)
                (Decode.field "name" Decode.string)
                (Decode.field "x" Decode.float)
                (Decode.field "y" Decode.float)
                (maybeField "outline" outlineDecoder)

        frame =
            Decode.map8 (\seq image width height url title driven pointers -> \marks console network -> { seq = seq, image = image, width = width, height = height, url = url, title = title, driver = driven, pointers = pointers, marks = marks, console = console, network = network })
                (Decode.field "seq" Decode.int)
                (maybeField "image" Decode.string)
                (Decode.field "width" Decode.int)
                (Decode.field "height" Decode.int)
                (Decode.field "url" Decode.string)
                (Decode.field "title" Decode.string)
                (Decode.field "driver" driver)
                (Decode.field "pointers" (Decode.list pointer))
                |> Decode.andThen (\made -> Decode.map3 made (Decode.field "marks" (Decode.list (Decode.map2 Mark (Decode.field "pin" Decode.int) (Decode.field "box" boxDecoder)))) (Decode.field "console" Decode.int) (Decode.field "network" Decode.int))
    in
    (Elm.Kernel.Agent.call "browse.look" (Encode.object [ ( "kind", Encode.string "browser.look" ), ( "payload", Encode.object [ ( "after", Encode.int after ) ] ) ]) |> Agent.mapErr problem) |> Agent.andThen (replied "browser.frame" frame)


fit : Int -> Int -> Task Problem ()
fit width height =
    (Elm.Kernel.Agent.call "browse.fit" (Encode.object [ ( "kind", Encode.string "browser.fit" ), ( "payload", Encode.object [ ( "width", Encode.int width ), ( "height", Encode.int height ) ] ) ]) |> Agent.mapErr problem) |> Agent.map (\_ -> ())


open : String -> Task Problem ()
open url =
    (Elm.Kernel.Agent.call "browse.open" (Encode.object [ ( "kind", Encode.string "browser.open" ), ( "payload", Encode.object [ ( "url", Encode.string url ) ] ) ]) |> Agent.mapErr problem) |> Agent.map (\_ -> ())


input : Input -> Task Problem ()
input given =
    let
        point word x y =
            carrying word [ ( "x", Encode.float x ), ( "y", Encode.float y ) ]

        edit word =
            carrying "edit" [ ( "edit", Encode.string word ) ]

        value =
            case given of
                Down x y ->
                    point "down" x y

                Up x y ->
                    point "up" x y

                Move x y ->
                    point "move" x y

                Wheel x y dx dy ->
                    carrying "wheel" [ ( "x", Encode.float x ), ( "y", Encode.float y ), ( "dx", Encode.float dx ), ( "dy", Encode.float dy ) ]

                Text text ->
                    carrying "text" [ ( "text", Encode.string text ) ]

                Key key ->
                    carrying "key" [ ( "key", Encode.string key ) ]

                SelectAll ->
                    edit "select_all"

                Undo ->
                    edit "undo"

                Redo ->
                    edit "redo"
    in
    (Elm.Kernel.Agent.call "browse.input" (Encode.object [ ( "kind", Encode.string "browser.input" ), ( "payload", Encode.object [ ( "input", value ) ] ) ]) |> Agent.mapErr problem) |> Agent.map (\_ -> ())


go : Go -> Task Problem ()
go where_ =
    let
        named =
            case where_ of
                Back ->
                    "back"

                Forward ->
                    "forward"

                Reload ->
                    "reload"
    in
    (Elm.Kernel.Agent.call "browse.go" (Encode.object [ ( "kind", Encode.string "browser.go" ), ( "payload", Encode.object [ ( "go", Encode.string named ) ] ) ]) |> Agent.mapErr problem)
        |> Agent.map (\_ -> ())


copy : Take -> Task Problem String
copy take =
    let
        named =
            case take of
                Copy ->
                    "copy"

                Cut ->
                    "cut"
    in
    (Elm.Kernel.Agent.call "browse.copy" (Encode.object [ ( "kind", Encode.string "browser.copy" ), ( "payload", Encode.object [ ( "take", Encode.string named ) ] ) ]) |> Agent.mapErr problem)
        |> Agent.andThen (replied "browser.copied" (Decode.field "text" Decode.string))


handBack : Task Problem ()
handBack =
    (Elm.Kernel.Agent.call "browse.hand_back" (Encode.object [ ( "kind", Encode.string "browser.hand_back" ), ( "payload", Encode.object [] ) ]) |> Agent.mapErr problem) |> Agent.map (\_ -> ())


hover : Float -> Float -> Aim -> Task Problem (Maybe Outline)
hover x y aim =
    let
        aimed =
            case aim of
                Pointing ->
                    Encode.string "pointing"

                Picking ->
                    Encode.string "picking"

                Banding box ->
                    carrying "banding" [ ( "box", boxValue box ) ]
    in
    (Elm.Kernel.Agent.call "browse.hover" (Encode.object [ ( "kind", Encode.string "browser.hover" ), ( "payload", Encode.object [ ( "x", Encode.float x ), ( "y", Encode.float y ), ( "aim", aimed ) ] ) ]) |> Agent.mapErr problem)
        |> Agent.andThen (replied "browser.hit" (maybeField "outline" outlineDecoder))


pick : At -> Task Problem Pick
pick at =
    let
        aimed =
            case at of
                AtPoint x y ->
                    carrying "point" [ ( "x", Encode.float x ), ( "y", Encode.float y ) ]

                AtRegion box ->
                    carrying "region" [ ( "box", boxValue box ) ]

                AtNode node ->
                    carrying "node" [ ( "node", Encode.int node ) ]

        target =
            Feed.constructor
                |> Decode.andThen
                    (\word ->
                        if word == "region" then
                            Decode.index 1 (Decode.map Region (Decode.field "count" Decode.int))

                        else
                            Decode.index 1 (Decode.map Element (Decode.field "node" Decode.int))
                    )

        picked =
            Decode.map8 (\aimedAt selector tagged box html styles crop source -> \path url -> { target = aimedAt, selector = selector, tag = tagged, box = box, html = html, styles = styles, crop = crop, source = source, path = path, url = url })
                (Decode.field "target" target)
                (Decode.field "selector" Decode.string)
                (Decode.field "tag" Decode.string)
                (Decode.field "box" boxDecoder)
                (Decode.field "html" Decode.string)
                (Decode.field "styles" Decode.string)
                (Decode.field "crop" Decode.string)
                (maybeField "source" Decode.string)
                |> Decode.andThen (\made -> Decode.map2 made (Decode.field "path" (Decode.list (Decode.map2 Crumb (Decode.field "node" Decode.int) (Decode.field "label" Decode.string)))) (Decode.field "url" Decode.string))
    in
    (Elm.Kernel.Agent.call "browse.pick" (Encode.object [ ( "kind", Encode.string "browser.pick" ), ( "payload", Encode.object [ ( "at", aimed ) ] ) ]) |> Agent.mapErr problem) |> Agent.andThen (replied "browser.picked" (Decode.field "pick" picked))


pin : Chat -> String -> List Part -> Maybe String -> Task Problem ()
pin chat words parts addressed =
    let
        session =
            case chat of
                Thread conversation ->
                    carrying "thread" [ ( "conversation", Encode.string conversation ) ]

                Goal goal ->
                    carrying "goal" [ ( "goal", Encode.string goal ) ]

        part given =
            Encode.string
                (case given of
                    SelectorPart ->
                        "selector"

                    HtmlPart ->
                        "html"

                    StylesPart ->
                        "styles"

                    CropPart ->
                        "crop"

                    SourcePart ->
                        "source"
                )
    in
    Elm.Kernel.Agent.call "browse.pin"
        (Encode.object
            [ ( "kind", Encode.string "browser.pin" )
            , ( "payload"
              , Encode.object
                    [ ( "words", Encode.string words )
                    , ( "parts", Encode.list part parts )
                    , ( "session", session )
                    , ( "addressed", Maybe.withDefault Encode.null (Maybe.map Encode.string addressed) )
                    ]
              )
            ]
        )
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


resolve : Int -> Task Problem ()
resolve number =
    (Elm.Kernel.Agent.call "browse.resolve" (Encode.object [ ( "kind", Encode.string "browser.resolve" ), ( "payload", Encode.object [ ( "pin", Encode.int number ) ] ) ]) |> Agent.mapErr problem) |> Agent.map (\_ -> ())


logs : Task Problem Logged
logs =
    (Elm.Kernel.Agent.call "browse.logs" (Encode.object [ ( "kind", Encode.string "browser.logs" ), ( "payload", Encode.object [] ) ]) |> Agent.mapErr problem)
        |> Agent.andThen
            (replied "browser.logged"
                (Decode.map3 Logged
                    (Decode.field "console" (Decode.list (Decode.map2 Line (Decode.field "level" Decode.string) (Decode.field "text" Decode.string))))
                    (Decode.field "network" (Decode.list (Decode.map4 Request (Decode.field "verb" Decode.string) (Decode.field "status" Decode.int) (Decode.field "path" Decode.string) (Decode.field "ms" Decode.int))))
                    (Decode.field "sites" (Decode.list (Decode.map2 Site (Decode.field "origin" Decode.string) (Decode.field "cookies" Decode.int))))
                )
            )


forget : Maybe String -> Task Problem ()
forget origin =
    (Elm.Kernel.Agent.call "browse.forget" (Encode.object [ ( "kind", Encode.string "browser.forget" ), ( "payload", Encode.object [ ( "origin", Maybe.withDefault Encode.null (Maybe.map Encode.string origin) ) ] ) ]) |> Agent.mapErr problem) |> Agent.map (\_ -> ())


pins : Task Problem (List Pinned)
pins =
    (Elm.Kernel.Agent.call "browse.pins" (Encode.object [ ( "kind", Encode.string "browser.pins" ), ( "payload", Encode.object [] ) ]) |> Agent.mapErr problem)
        |> Agent.andThen
            (replied "browser.pinned_all"
                (Decode.field "pins"
                    (Decode.list
                        (Decode.map2 (\made resolved -> made (Maybe.withDefault Open (Maybe.map (\_ -> Resolved) resolved)))
                            (Decode.field "pin"
                                (Decode.map5 (\number by url selector words -> Pinned number by url selector words)
                                    (Decode.field "pin" Decode.int)
                                    (Decode.field "by" (Decode.field "name" Decode.string))
                                    (Decode.field "url" Decode.string)
                                    (Decode.field "selector" Decode.string)
                                    (Decode.field "words" Decode.string)
                                )
                            )
                            (maybeField "resolved" Decode.value)
                        )
                    )
                )
            )


listen : (List Happened -> msg) -> Sub msg
listen toMsg =
    let
        happened =
            Decode.map3 (\seq kind payload -> { seq = seq, kind = kind, payload = payload })
                (Decode.field "seq" Decode.int)
                (Decode.field "kind" Decode.string)
                (Decode.field "payload" Decode.value)

        heard value =
            toMsg (Result.withDefault [] (Decode.decodeValue (Decode.list happened) value))
    in
    Sub.batch
        [ Live.listen "browser.pinned" heard
        , Live.listen "browser.pin_resolved" heard
        , Live.listen "browser.driven" heard
        ]


problem : String -> Problem
problem said =
    case said of
        "not_permitted" ->
            NotAllowed

        "unattended" ->
            NobodyPressed

        "declined" ->
            Declined

        _ ->
            if String.startsWith "the manifest does not grant" said then
                NotGranted

            else
                Failed said
