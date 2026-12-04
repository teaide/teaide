module Palette exposing (Access(..), Command, Context, Model, Msg, Outcome(..), Placement(..), Symbol, Tool, answered, catalog, listed, memorable, refused, skeleton, start, update, view)

{-| Quick Open and the command palette in one Carbon modal: files, then > commands and every integration tool, @ symbols of the open file, # workspace symbols and : a line.
-}

import Dict exposing (Dict)
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import Modal
import Ranking
import Protocol
import Skeleton


{-| Where the palette floats: centred as a Carbon modal over the built-in screens, or dropped from a workspace pack's command centre as a floating layer with key chips (visual.md 2.11).
-}
type Placement
    = Centred
    | Dropped


{-| A shell command listed after >: what it does, its stable id, its name and its keys.
-}
type alias Command action =
    { action : action, id : String, name : String, keys : String }


{-| How one argument of a tool is given.
-}
type Kind
    = Text
    | Number
    | Toggle
    | Choice (List String)
    | Strings
    | Json


{-| Whether a tool runs without the argument.
-}
type Need
    = Required
    | Optional


type alias Field =
    { name : String, kind : Kind, need : Need, about : String, default : Maybe Decode.Value }


{-| Whether a tool only reads, or changes something.
-}
type Access
    = Reads
    | Changes


{-| A tool of a connected integration, as the integrations source lists it.
-}
type alias Tool =
    { integration : String, title : String, name : String, about : String, access : Access, form : List Field }


{-| A definition: of the open file for @, or found by name in the workspace for #.
-}
type alias Symbol =
    { name : String, kind : String, path : String, line : Int, column : Int }


{-| What the palette searches, by the first character of the query; each carries the rest.
-}
type Mode
    = Files String
    | Commands String
    | Outline String
    | Workspace String
    | Line String


{-| A switch of the form.
-}
type Switch
    = On
    | Off


{-| What the person gave for one argument.
-}
type Answer
    = Written String
    | Switched Switch


{-| Why a form does not run yet, naming the argument.
-}
type Gap
    = Missing String
    | NotNumber String
    | NotJson String


{-| Whether the palette lists entries or asks for a tool's arguments.
-}
type Stage
    = Choosing
    | Filling { tool : Tool, answers : Dict String Answer, gaps : List Gap }


{-| What Enter does before the core answered the query.
-}
type Choice
    = Browsing
    | OpenFirstWhenAnswered


type alias Model =
    { query : String, answered : Maybe String, files : List String, symbols : List Symbol, chosen : Int, choice : Choice, stage : Stage }


{-| What the palette learns from the rest of the shell each time it draws or acts.
-}
type alias Context action =
    { commands : List (Command action), tools : List Tool, outline : List Symbol, active : Maybe String, recent : List String }


{-| One line of the list.
-}
type Entry action
    = Run (Command action)
    | Use Tool
    | Visit String
    | Jump Symbol
    | Reach Int


type Msg
    = Typed String
    | Moved Int
    | Picked Int
    | Submitted
    | Gave String Answer
    | Back
    | Ran
    | Dismissed


{-| What the shell does after a message: send commands and stay open, close, or act on the pick.
-}
type Outcome action
    = Stay (List Protocol.Command)
    | Dismiss
    | Act { id : String, action : action }
    | Go { path : String, at : Maybe { line : Int, column : Int } }
    | Call { integration : String, tool : String, arguments : Encode.Value }


start : String -> ( Model, List Protocol.Command )
start query =
    let
        model =
            { query = query, answered = Nothing, files = [], symbols = [], chosen = 0, choice = Browsing, stage = Choosing }
    in
    ( model, asked query )


memorable : Outcome action -> Maybe String
memorable outcome =
    case outcome of
        Stay _ ->
            Nothing

        Dismiss ->
            Nothing

        Act act ->
            Just ("command:" ++ act.id)

        Go go ->
            Just ("file:" ++ go.path)

        Call call ->
            Just ("tool:" ++ call.integration ++ "." ++ call.tool)


catalog : Decode.Value -> List Tool
catalog value =
    let
        kind =
            Decode.field "kind" Decode.string
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "text" ->
                                Decode.succeed Text

                            "number" ->
                                Decode.succeed Number

                            "toggle" ->
                                Decode.succeed Toggle

                            "choice" ->
                                Decode.map Choice (Decode.field "options" (Decode.list Decode.string))

                            "strings" ->
                                Decode.succeed Strings

                            "json" ->
                                Decode.succeed Json

                            other ->
                                Decode.fail other
                    )

        field =
            Decode.map5 Field
                (Decode.field "name" Decode.string)
                kind
                (Decode.field "need" Decode.string
                    |> Decode.map
                        (\need ->
                            if need == "required" then
                                Required

                            else
                                Optional
                        )
                )
                (Decode.oneOf [ Decode.field "about" Decode.string, Decode.succeed "" ])
                (Decode.maybe (Decode.field "default" Decode.value))

        tool integration title =
            Decode.map4 (\name about access form -> { integration = integration, title = title, name = name, about = about, access = access, form = form })
                (Decode.field "name" Decode.string)
                (Decode.oneOf [ Decode.field "about" Decode.string, Decode.succeed "" ])
                (Decode.field "access" Decode.string
                    |> Decode.map
                        (\access ->
                            if access == "reads" then
                                Reads

                            else
                                Changes
                        )
                )
                (Decode.oneOf [ Decode.field "form" (Decode.list field), Decode.succeed [] ])

        integration =
            Decode.map2 Tuple.pair (Decode.field "name" Decode.string) (Decode.field "title" Decode.string)
                |> Decode.andThen (\( name, title ) -> Decode.field "tools" (Decode.list (tool name title)))
    in
    Result.withDefault [] (Decode.decodeValue (Decode.map List.concat (Decode.list integration)) value)


mode : String -> Mode
mode query =
    case String.uncons query of
        Just ( '>', rest ) ->
            Commands (String.trim rest)

        Just ( '@', rest ) ->
            Outline (String.trim rest)

        Just ( '#', rest ) ->
            Workspace (String.trim rest)

        Just ( ':', rest ) ->
            Line (String.trim rest)

        _ ->
            Files (String.trim query)


asked : String -> List Protocol.Command
asked query =
    case mode query of
        Files wanted ->
            [ Protocol.FileList { query = wanted } ]

        Workspace wanted ->
            [ Protocol.ToolCall { call = "symbols:" ++ query, integration = "lsp", tool = "lsp_workspace_symbols", arguments = Encode.object [ ( "query", Encode.string wanted ) ] } ]

        Commands _ ->
            []

        Outline _ ->
            []

        Line _ ->
            []


entries : Context action -> Model -> List (Entry action)
entries context model =
    let
        inProject path =
            if String.startsWith "/" path || String.startsWith "~" path || List.member ".." (String.split "/" path) then
                Nothing

            else
                Just path

        ranked recent key text wanted items =
            let
                recency item =
                    Maybe.withDefault 1000
                        (List.head
                            (List.filterMap identity
                                (List.indexedMap
                                    (\at known ->
                                        if known == key item then
                                            Just at

                                        else
                                            Nothing
                                    )
                                    recent
                                )
                            )
                        )
            in
            items
                |> List.filterMap (\item -> Maybe.map (\( tier, points ) -> ( item, Ranking.order tier, points )) (Ranking.matched wanted (text item)))
                |> List.sortBy (\( item, tier, points ) -> ( tier, recency item, negate points ))
                |> List.map (\( item, _, _ ) -> item)
    in
    case mode model.query of
        Files wanted ->
            if model.answered == Just model.query then
                let
                    remembered =
                        List.filterMap
                            (\key ->
                                if String.startsWith "file:" key then
                                    inProject (String.dropLeft 5 key)

                                else
                                    Nothing
                            )
                            context.recent

                    listing =
                        if String.isEmpty wanted then
                            remembered ++ List.filter (\path -> not (List.member path remembered)) model.files

                        else
                            model.files
                in
                List.map Visit (ranked context.recent (\path -> "file:" ++ path) identity wanted listing)

            else
                []

        Commands wanted ->
            ranked context.recent
                (\entry ->
                    case entry of
                        Run command ->
                            "command:" ++ command.id

                        Use tool ->
                            "tool:" ++ tool.integration ++ "." ++ tool.name

                        _ ->
                            ""
                )
                (\entry ->
                    case entry of
                        Run command ->
                            command.name

                        Use tool ->
                            tool.integration ++ ": " ++ tool.name

                        _ ->
                            ""
                )
                wanted
                (List.map Run context.commands ++ List.map Use context.tools)

        Outline wanted ->
            List.map Jump (ranked [] .name .name wanted context.outline)

        Workspace _ ->
            if model.answered == Just model.query then
                List.filterMap (\symbol -> Maybe.map (\_ -> Jump symbol) (inProject symbol.path)) model.symbols

            else
                []

        Line wanted ->
            case ( String.toInt wanted, context.active ) of
                ( Just number, Just _ ) ->
                    [ Reach number ]

                _ ->
                    []


picked : Context action -> Model -> Entry action -> ( Model, Outcome action )
picked context model entry =
    case entry of
        Run command ->
            ( model, Act { id = command.id, action = command.action } )

        Use tool ->
            ( { model | stage = Filling { tool = tool, answers = Dict.empty, gaps = [] } }, Stay [] )

        Visit path ->
            ( model, Go { path = path, at = Nothing } )

        Jump symbol ->
            ( model, Go { path = symbol.path, at = Just { line = symbol.line, column = symbol.column } } )

        Reach line ->
            ( model, Go { path = Maybe.withDefault "" context.active, at = Just { line = line, column = 1 } } )


listed : Context action -> String -> List String -> Model -> ( Model, Outcome action )
listed context query paths model =
    if Files (String.trim query) == mode model.query && model.answered /= Just model.query then
        settled context { model | answered = Just model.query, files = paths, chosen = 0 }

    else
        ( model, Stay [] )


answered : Context action -> String -> Decode.Value -> Model -> Maybe ( Model, Outcome action )
answered context call result model =
    if call == "symbols:" ++ model.query then
        Just
            (settled context
                { model
                    | answered = Just model.query
                    , chosen = 0
                    , symbols =
                        Result.withDefault []
                            (Decode.decodeValue
                                (Decode.field "symbols"
                                    (Decode.list
                                        (Decode.map5 Symbol
                                            (Decode.field "name" Decode.string)
                                            (Decode.field "kind" Decode.string)
                                            (Decode.field "path" Decode.string)
                                            (Decode.field "line" Decode.int)
                                            (Decode.field "column" Decode.int)
                                        )
                                    )
                                )
                                result
                            )
                }
            )

    else
        Nothing


refused : String -> Model -> Maybe Model
refused call model =
    if call == "symbols:" ++ model.query then
        Just { model | answered = Just model.query, symbols = [], chosen = 0, choice = Browsing }

    else
        Nothing


settled : Context action -> Model -> ( Model, Outcome action )
settled context model =
    case ( model.choice, List.head (entries context model) ) of
        ( OpenFirstWhenAnswered, Just first ) ->
            picked context { model | choice = Browsing } first

        _ ->
            ( { model | choice = Browsing }, Stay [] )


update : Context action -> Msg -> Model -> ( Model, Outcome action )
update context msg model =
    let
        arguments tool answers =
            let
                given field =
                    case ( field.kind, Dict.get field.name answers ) of
                        ( Toggle, Just (Switched On) ) ->
                            Ok (Just (Encode.bool True))

                        ( Toggle, Just (Switched Off) ) ->
                            Ok (Just (Encode.bool False))

                        ( Toggle, _ ) ->
                            Ok field.default

                        ( _, Just (Written text) ) ->
                            if String.isEmpty (String.trim text) then
                                Ok Nothing

                            else
                                case field.kind of
                                    Number ->
                                        Maybe.withDefault (Err (NotNumber field.name)) (Maybe.map (\number -> Ok (Just (Encode.float number))) (String.toFloat (String.trim text)))

                                    Strings ->
                                        Ok (Just (Encode.list Encode.string (List.filter (\line -> not (String.isEmpty line)) (List.map String.trim (String.lines text)))))

                                    Json ->
                                        Result.mapError (\_ -> NotJson field.name) (Result.map Just (Decode.decodeString Decode.value text))

                                    _ ->
                                        Ok (Just (Encode.string text))

                        ( _, _ ) ->
                            Ok field.default

                checked field =
                    case ( given field, field.need ) of
                        ( Ok Nothing, Required ) ->
                            Err (Missing field.name)

                        ( Ok value, _ ) ->
                            Ok (Maybe.map (\found -> ( field.name, found )) value)

                        ( Err gap, _ ) ->
                            Err gap

                results =
                    List.map checked tool.form

                gaps =
                    List.filterMap
                        (\result ->
                            case result of
                                Err gap ->
                                    Just gap

                                Ok _ ->
                                    Nothing
                        )
                        results
            in
            if List.isEmpty gaps then
                Ok (Encode.object (List.filterMap (Result.withDefault Nothing) results))

            else
                Err gaps
    in
    case msg of
        Typed query ->
            ( { model | query = query, chosen = 0, choice = Browsing }, Stay (asked query) )

        Moved delta ->
            ( { model | chosen = clamp 0 (max 0 (List.length (entries context model) - 1)) (model.chosen + delta) }, Stay [] )

        Picked index ->
            Maybe.withDefault ( model, Stay [] ) (Maybe.map (picked context model) (List.head (List.drop index (entries context model))))

        Submitted ->
            case List.head (List.drop model.chosen (entries context model)) of
                Just entry ->
                    picked context model entry

                Nothing ->
                    case mode model.query of
                        Files _ ->
                            ( { model | choice = OpenFirstWhenAnswered }, Stay [] )

                        Workspace _ ->
                            ( { model | choice = OpenFirstWhenAnswered }, Stay [] )

                        _ ->
                            ( model, Stay [] )

        Gave name answer ->
            case model.stage of
                Filling filling ->
                    ( { model | stage = Filling { filling | answers = Dict.insert name answer filling.answers, gaps = [] } }, Stay [] )

                Choosing ->
                    ( model, Stay [] )

        Back ->
            ( { model | stage = Choosing }, Stay [] )

        Dismissed ->
            ( model, Dismiss )

        Ran ->
            case model.stage of
                Filling filling ->
                    case arguments filling.tool filling.answers of
                        Ok given ->
                            ( model, Call { integration = filling.tool.integration, tool = filling.tool.name, arguments = given } )

                        Err gaps ->
                            ( { model | stage = Filling { filling | gaps = gaps } }, Stay [] )

                Choosing ->
                    ( model, Stay [] )


{-| One result of the list with its place in it, so a row compares itself with the chosen place.
-}
type alias Numbered action =
    { index : Int, entry : Entry action }


option : Placement -> String -> Int -> Numbered action -> Html Msg
option placement wanted chosen numbered =
    let
        query =
            String.toLower (String.replace " " "" wanted)

        marked text =
            let
                lowered =
                    String.toLower text

                chars =
                    String.toList text

                spans from rest left =
                    case left of
                        [] ->
                            if String.isEmpty rest then
                                []

                            else
                                [ Html.text rest ]

                        first :: _ ->
                            let
                                stretch length =
                                    if List.member (first + length) left then
                                        stretch (length + 1)

                                    else
                                        length

                                run =
                                    stretch 1

                                plain =
                                    String.left (first - from) rest
                            in
                            (if String.isEmpty plain then
                                []

                             else
                                [ Html.text plain ]
                            )
                                ++ Html.mark [ class "palette-hit" ] [ Html.text (String.slice (first - from) (first - from + run) rest) ]
                                :: spans (first + run) (String.dropLeft (first - from + run) rest) (List.filter (\at -> at >= first + run) left)

                scattered =
                    List.foldl
                        (\( at, char ) ( needles, hits ) ->
                            case needles of
                                needle :: rest ->
                                    if Char.toLower char == needle then
                                        ( rest, at :: hits )

                                    else
                                        ( needles, hits )

                                [] ->
                                    ( needles, hits )
                        )
                        ( String.toList query, [] )
                        (List.indexedMap Tuple.pair chars)

                hits =
                    if String.isEmpty query then
                        []

                    else
                        case List.reverse (String.indexes query lowered) of
                            last :: _ ->
                                List.range last (last + String.length query - 1)

                            [] ->
                                case scattered of
                                    ( [], found ) ->
                                        found

                                    _ ->
                                        []
            in
            spans 0 text (List.sort hits)

        split path =
            case List.reverse (String.split "/" path) of
                name :: folders ->
                    ( name, List.reverse folders )

                [] ->
                    ( path, [] )

        located path =
            let
                ( name, folders ) =
                    split path

                ( head, tail ) =
                    case List.reverse folders of
                        last :: before ->
                            ( String.join "/" (List.reverse before), last )

                        [] ->
                            ( "", "" )
            in
            Html.span [ class "palette-file" ]
                [ Html.span [ class "cds--type-body-compact-01 palette-name" ] (marked name)
                , if List.isEmpty folders then
                    Html.text ""

                  else
                    Html.span [ class "cds--type-code-01 palette-folder", attribute "title" (String.join "/" folders) ]
                        [ Html.span [ class "palette-folder-head" ]
                            (if String.isEmpty head then
                                []

                             else
                                marked (head ++ "/")
                            )
                        , Html.span [ class "palette-folder-tail" ] (marked tail)
                        ]
                ]

        chips keys =
            Html.span [ class "palette-keys" ]
                (List.concatMap
                    (\chord ->
                        let
                            modifiers =
                                List.filter (\glyph -> List.member glyph [ "⌘", "⇧", "⌥", "⌃" ]) (List.map String.fromChar (String.toList chord))

                            rest =
                                String.dropLeft (List.length modifiers) chord
                        in
                        List.map (\key -> Html.kbd [ class "wb-key cds--type-label-01" ] [ Html.text key ])
                            (modifiers
                                ++ (if String.isEmpty rest then
                                        []

                                    else
                                        [ rest ]
                                   )
                            )
                    )
                    (String.words (Maybe.withDefault "" (List.head (String.split " · " keys))))
                )

        tag tone text =
            Html.div [ class ("cds--tag cds--tag--sm cds--tag--" ++ tone) ] [ Html.span [ class "cds--tag__label" ] [ Html.text text ] ]

        muted text =
            Html.span [ class "cds--type-label-01 tone-muted palette-detail" ] [ Html.text text ]

        line entry =
            case entry of
                Run command ->
                    case placement of
                        Centred ->
                            [ Html.span [ class "cds--type-body-compact-01 palette-name" ] (marked command.name), muted command.keys ]

                        Dropped ->
                            [ Html.span [ class "cds--type-body-compact-01 palette-name" ] (marked command.name), chips command.keys ]

                Use tool ->
                    [ Html.span [ class "cds--type-body-compact-01 palette-name" ] (marked tool.name)
                    , tag "outline" tool.integration
                    , case tool.access of
                        Reads ->
                            tag "green" "reads"

                        Changes ->
                            tag "magenta" "changes"
                    , muted tool.about
                    ]

                Visit path ->
                    [ located path ]

                Jump symbol ->
                    [ Html.span [ class "cds--type-body-compact-01 palette-name" ] (marked symbol.name)
                    , let
                        ( name, folders ) =
                            split symbol.path
                      in
                      Html.span [ class "cds--type-code-01 palette-folder", attribute "title" (symbol.path ++ ":" ++ String.fromInt symbol.line) ]
                        [ Html.span [ class "palette-folder-head" ] [ Html.text (symbol.kind ++ " · " ++ String.concat (List.map (\folder -> folder ++ "/") folders)) ]
                        , Html.span [ class "palette-folder-tail" ] [ Html.text (name ++ ":" ++ String.fromInt symbol.line) ]
                        ]
                    ]

                Reach number ->
                    [ Html.span [ class "cds--type-body-compact-01" ] [ Html.text ("Line " ++ String.fromInt number) ] ]
    in
    Html.div
        [ class
            (if chosen == numbered.index then
                "cds--list-box__menu-item cds--list-box__menu-item--highlighted"

             else
                "cds--list-box__menu-item"
            )
        , attribute "role" "option"
        , attribute "id" ("palette-option-" ++ String.fromInt numbered.index)
        , attribute "aria-selected"
            (if chosen == numbered.index then
                "true"

             else
                "false"
            )
        , attribute "data-command"
            (case numbered.entry of
                Run command ->
                    command.id

                Use _ ->
                    ""

                Visit _ ->
                    ""

                Jump _ ->
                    ""

                Reach _ ->
                    ""
            )
        , Html.Events.onClick (Picked numbered.index)
        ]
        [ Html.div [ class "cds--list-box__menu-item__option palette-option" ] (line numbered.entry) ]


skeleton : { close : msg, placement : Placement } -> Html msg
skeleton wiring =
    let
        body =
            [ Html.div [ class "cds--stack-vertical cds--stack-scale-5 palette-skeleton" ]
                [ Skeleton.field
                , Skeleton.rows 8
                , Skeleton.line Skeleton.ThreeQuarters
                ]
            ]
    in
    case wiring.placement of
        Centred ->
            Modal.view { name = "finder-loading", label = "Palette", heading = "Loading", size = Modal.Medium, close = wiring.close } body []

        Dropped ->
            Html.div [ class "wb-palette-layer" ]
                [ Html.div [ class "wb-palette-scrim", Html.Events.onClick wiring.close ] []
                , Html.div [ id "finder-loading", class "wb-palette", attribute "role" "dialog", attribute "aria-label" "Palette", attribute "aria-busy" "true" ] body
                ]


view : Context action -> { close : msg, wrap : Msg -> msg, placement : Placement } -> Model -> Html msg
view context wiring model =
    let
        choosing =
            let
                shown =
                    entries context model

                wantedOf query =
                    case mode query of
                        Files wanted ->
                            wanted

                        Commands wanted ->
                            wanted

                        Outline wanted ->
                            wanted

                        Workspace wanted ->
                            wanted

                        Line _ ->
                            ""

                empty title =
                    Html.node "clabs-empty-state" [ attribute "title" title, attribute "subtitle" "Try a shorter or different part of the name.", attribute "kind" "notFound", attribute "size" "sm" ] []
            in
            Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                [ Html.node "cds-search"
                    [ id "file-search"
                    , attribute "size"
                        (case wiring.placement of
                            Centred ->
                                "md"

                            Dropped ->
                                "sm"
                        )
                    , attribute "label-text" "Path, or > @ # : first"
                    , attribute "placeholder" "Search files by name…"
                    , attribute "close-button-label-text" "Clear"
                    , attribute "data-modal-primary-focus" ""
                    , property "value" (Encode.string model.query)
                    , Html.Events.on "cds-search-input" (Decode.map Typed (Decode.at [ "detail", "value" ] Decode.string))
                    , Html.Events.preventDefaultOn "keydown"
                        (Decode.field "key" Decode.string
                            |> Decode.andThen
                                (\key ->
                                    case key of
                                        "Enter" ->
                                            Decode.succeed ( Submitted, True )

                                        "ArrowDown" ->
                                            Decode.succeed ( Moved 1, True )

                                        "ArrowUp" ->
                                            Decode.succeed ( Moved -1, True )

                                        _ ->
                                            Decode.fail key
                                )
                        )
                    , Html.Events.on "keyup"
                        (Decode.field "key" Decode.string
                            |> Decode.andThen
                                (\key ->
                                    if key == "Escape" then
                                        Decode.succeed Dismissed

                                    else
                                        Decode.fail key
                                )
                        )
                    ]
                    []
                , case ( shown, mode model.query ) of
                    ( [], Files _ ) ->
                        if model.answered == Just model.query then
                            empty "No matching files"

                        else
                            Html.text ""

                    ( [], Workspace _ ) ->
                        if model.answered == Just model.query then
                            empty "No matching symbols"

                        else
                            Html.text ""

                    ( [], Commands _ ) ->
                        empty "No matching commands or tools"

                    ( [], Outline _ ) ->
                        empty "No matching symbols in the file"

                    ( [], Line _ ) ->
                        Html.text ""

                    _ ->
                        Html.div [ class "cds--list-box cds--list-box--expanded w-results palette-results" ]
                            [ Html.div
                                [ class "cds--list-box__menu"
                                , attribute "role" "listbox"
                                , attribute "aria-label" "Results"
                                , attribute "tabindex" "0"
                                , attribute "aria-activedescendant" ("palette-option-" ++ String.fromInt (clamp 0 (min 60 (List.length shown) - 1) model.chosen))
                                , Html.Events.preventDefaultOn "keydown"
                                    (Decode.field "key" Decode.string
                                        |> Decode.andThen
                                            (\key ->
                                                case key of
                                                    "Enter" ->
                                                        Decode.succeed ( Submitted, True )

                                                    "ArrowDown" ->
                                                        Decode.succeed ( Moved 1, True )

                                                    "ArrowUp" ->
                                                        Decode.succeed ( Moved -1, True )

                                                    _ ->
                                                        Decode.fail key
                                            )
                                    )
                                ]
                                (List.map (option wiring.placement (wantedOf model.query) model.chosen) (List.indexedMap (\index entry -> { index = index, entry = entry }) (List.take 60 shown))) ]
                , Html.p [ class "cds--type-helper-text-01 tone-muted palette-hints" ]
                    (List.concatMap
                        (\( key, what ) -> [ Html.kbd [ class "wb-key cds--type-label-01" ] [ Html.text key ], Html.span [] [ Html.text what ] ])
                        [ ( "↑↓", "choose" ), ( "↵", "open" ), ( ">", "commands" ), ( "@", "symbols here" ), ( "#", "everywhere" ), ( ":", "line" ) ]
                    )
                ]

        form filling =
            let
                gapOf name =
                    List.head
                        (List.filterMap
                            (\gap ->
                                case gap of
                                    Missing missing ->
                                        if missing == name then
                                            Just "Required"

                                        else
                                            Nothing

                                    NotNumber field ->
                                        if field == name then
                                            Just "Not a number"

                                        else
                                            Nothing

                                    NotJson field ->
                                        if field == name then
                                            Just "Not JSON"

                                        else
                                            Nothing
                            )
                            filling.gaps
                        )

                written name =
                    case Dict.get name filling.answers of
                        Just (Written text) ->
                            text

                        _ ->
                            ""

                shownDefault field =
                    Maybe.withDefault ""
                        (Maybe.map
                            (\value ->
                                case Decode.decodeValue Decode.string value of
                                    Ok text ->
                                        text

                                    Err _ ->
                                        Encode.encode 0 value
                            )
                            field.default
                        )

                label field =
                    field.name
                        ++ (case field.need of
                                Required ->
                                    " (required)"

                                Optional ->
                                    ""
                           )

                invalid field =
                    Maybe.withDefault [] (Maybe.map (\text -> [ attribute "invalid" "", attribute "invalid-text" text ]) (gapOf field.name))

                typed field =
                    Html.Events.on "input" (Decode.map (\text -> Gave field.name (Written text)) (Decode.at [ "target", "value" ] Decode.string))

                submitOnEnter =
                    Html.Events.on "keydown"
                        (Decode.field "key" Decode.string
                            |> Decode.andThen
                                (\key ->
                                    if key == "Enter" then
                                        Decode.succeed Ran

                                    else
                                        Decode.fail key
                                )
                        )

                input field =
                    case field.kind of
                        Toggle ->
                            Html.node "cds-toggle"
                                [ attribute "label-text" (label field)
                                , attribute "label-a" "On"
                                , attribute "label-b" "Off"
                                , attribute "data-field" field.name
                                , property "toggled"
                                    (Encode.bool
                                        (case Dict.get field.name filling.answers of
                                            Just (Switched On) ->
                                                True

                                            Just (Switched Off) ->
                                                False

                                            _ ->
                                                field.default == Just (Encode.bool True)
                                        )
                                    )
                                , Html.Events.on "cds-toggle-changed"
                                    (Decode.map
                                        (\toggled ->
                                            Gave field.name
                                                (Switched
                                                    (if toggled then
                                                        On

                                                     else
                                                        Off
                                                    )
                                                )
                                        )
                                        (Decode.at [ "detail", "toggled" ] Decode.bool)
                                    )
                                ]
                                []

                        Choice options ->
                            Html.node "cds-select"
                                ([ attribute "label-text" (label field)
                                 , attribute "helper-text" field.about
                                 , attribute "size" "md"
                                 , attribute "data-field" field.name
                                 , attribute "value" (written field.name)
                                 , Html.Events.on "cds-select-selected" (Decode.map (\value -> Gave field.name (Written value)) (Decode.at [ "detail", "value" ] Decode.string))
                                 ]
                                    ++ invalid field
                                )
                                (Html.node "cds-select-item" [ attribute "value" "", attribute "label" "—" ] []
                                    :: List.map (\option -> Html.node "cds-select-item" [ attribute "value" option, attribute "label" option ] []) options
                                )

                        Strings ->
                            area field "One per line"

                        Json ->
                            area field (Maybe.withDefault "JSON" (Maybe.map (Encode.encode 0) field.default))

                        Number ->
                            Html.node "cds-text-input"
                                ([ attribute "label" (label field)
                                 , attribute "helper-text" field.about
                                 , attribute "placeholder" (shownDefault field)
                                 , attribute "type" "number"
                                 , attribute "size" "md"
                                 , attribute "data-field" field.name
                                 , property "value" (Encode.string (written field.name))
                                 , typed field
                                 , submitOnEnter
                                 ]
                                    ++ invalid field
                                )
                                []

                        Text ->
                            Html.node "cds-text-input"
                                ([ attribute "label" (label field)
                                 , attribute "helper-text" field.about
                                 , attribute "placeholder" (shownDefault field)
                                 , attribute "size" "md"
                                 , attribute "data-field" field.name
                                 , property "value" (Encode.string (written field.name))
                                 , typed field
                                 , submitOnEnter
                                 ]
                                    ++ invalid field
                                )
                                []

                area field placeholder =
                    Html.node "cds-textarea"
                        ([ attribute "label" (label field)
                         , attribute "helper-text" field.about
                         , attribute "placeholder" placeholder
                         , attribute "rows" "3"
                         , attribute "data-field" field.name
                         , property "value" (Encode.string (written field.name))
                         , typed field
                         ]
                            ++ invalid field
                        )
                        []
            in
            Html.div [ class "cds--stack-vertical cds--stack-scale-5 palette-form" ]
                ([ Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ]
                    [ Html.div [ class "cds--tag cds--tag--sm cds--tag--outline" ] [ Html.span [ class "cds--tag__label" ] [ Html.text filling.tool.integration ] ]
                    , case filling.tool.access of
                        Reads ->
                            Html.div [ class "cds--tag cds--tag--sm cds--tag--green" ] [ Html.span [ class "cds--tag__label" ] [ Html.text "reads" ] ]

                        Changes ->
                            Html.div [ class "cds--tag cds--tag--sm cds--tag--magenta" ] [ Html.span [ class "cds--tag__label" ] [ Html.text "changes" ] ]
                    ]
                 , Html.p [ class "cds--type-body-compact-01" ] [ Html.text filling.tool.about ]
                 ]
                    ++ (if List.isEmpty filling.tool.form then
                            [ Html.p [ class "cds--type-helper-text-01 tone-muted" ] [ Html.text "This tool takes no arguments." ] ]

                        else
                            List.map input filling.tool.form
                       )
                    ++ [ Html.p [ class "cds--type-helper-text-01 tone-muted" ] [ Html.text "Enter in a field runs the tool · Esc to close" ] ]
                )

    in
    let
        floating name label heading escaping body footer =
            case wiring.placement of
                Centred ->
                    Modal.view { name = name, label = label, heading = heading, size = Modal.Medium, close = wiring.close } body footer

                Dropped ->
                    Html.div [ class "wb-palette-layer" ]
                        [ Html.div [ class "wb-palette-scrim", Html.Events.onClick wiring.close ] []
                        , Html.div
                            (id name
                                :: class "wb-palette"
                                :: attribute "role" "dialog"
                                :: attribute "aria-label" (label ++ ": " ++ heading)
                                :: escaping
                            )
                            (body
                                ++ (if List.isEmpty footer then
                                        []

                                    else
                                        [ Html.div [ class "wb-palette-footer" ] footer ]
                                   )
                            )
                        ]

        footerButton kind label attributes message =
            case wiring.placement of
                Centred ->
                    Html.node "cds-modal-footer-button" (attribute "kind" kind :: Html.Events.onClick message :: attributes) [ Html.text label ]

                Dropped ->
                    Html.node "cds-button" (attribute "kind" kind :: attribute "size" "sm" :: Html.Events.onClick message :: attributes) [ Html.text label ]
    in
    case model.stage of
        Choosing ->
            let
                ( label, heading ) =
                    case mode model.query of
                        Files _ ->
                            ( "Project files", "Go to a file" )

                        Commands _ ->
                            ( "Commands and tools", "Command palette" )

                        Outline _ ->
                            ( "Symbols in " ++ Maybe.withDefault "no open file" context.active, "Go to a symbol in the file" )

                        Workspace _ ->
                            ( "Workspace symbols", "Go to a symbol" )

                        Line _ ->
                            ( Maybe.withDefault "No open file" context.active, "Go to a line" )
            in
            floating "finder" label heading [] [ Html.map wiring.wrap choosing ] []

        Filling filling ->
            floating "palette-tool"
                (filling.tool.title ++ " · tool")
                filling.tool.name
                [ Html.Events.on "keyup"
                    (Decode.field "key" Decode.string
                        |> Decode.andThen
                            (\key ->
                                if key == "Escape" then
                                    Decode.succeed wiring.close

                                else
                                    Decode.fail key
                            )
                    )
                ]
                [ Html.map wiring.wrap (form filling) ]
                [ footerButton "secondary" "Back" [] (wiring.wrap Back)
                , footerButton "primary" "Run" [ id "palette-run" ] (wiring.wrap Ran)
                ]
