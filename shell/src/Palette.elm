module Palette exposing (Access(..), Command, Context, Model, Msg, Outcome(..), Symbol, Thing, Tool, answered, catalog, listed, memorable, refused, skeleton, start, update, view)

{-| One search for everything (board Q): chats, files, servers, projects and actions, and the words to an agent. Typed first, > lists the actions with every integration tool, @ the symbols of the open file, # the workspace's symbols and : goes to a line.
-}

import Dict exposing (Dict)
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import Protocol
import Ranking
import Skeleton
import Ui.Find


{-| A shell command: what it does, its stable id, its name, its keys and its icon.
-}
type alias Command action =
    { action : action, id : String, name : String, keys : String, icon : String }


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
    = Everything String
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


{-| `chosen` is the key of the row the person moved to; until they move, the first row is the one Enter opens.
-}
type alias Model =
    { query : String, answered : Maybe String, files : List String, symbols : List Symbol, chosen : Maybe String, choice : Choice, stage : Stage }


{-| What the palette learns from the rest of the shell each time it draws or acts.
-}
type alias Context action =
    { starters : List (Command action)
    , commands : List (Command action)
    , chats : List (Thing action)
    , servers : List (Thing action)
    , projects : List (Thing action)
    , ask : String -> action
    , tools : List Tool
    , outline : List Symbol
    , active : Maybe String
    , recent : List String
    , hint : String
    }


{-| A chat, a server or a project the person has, found by its title and its detail.
-}
type alias Thing action =
    { key : String, icon : String, title : String, detail : String, aside : Ui.Find.Aside, action : action }


{-| Rows of one kind under their title.
-}
type alias Section action =
    { title : String, entries : List (Entry action) }


{-| One line of the list.
-}
type Entry action
    = Run (Command action)
    | Meet (Thing action)
    | Ask String
    | Use Tool
    | Visit String
    | Jump Symbol
    | Reach Int


type Msg
    = Typed String
    | Pressed Ui.Find.Key
    | Picked String
    | Gave String Answer
    | Back
    | Ran


{-| What the shell does after a message: send commands and stay open, close, or act on the pick.
-}
type Outcome action
    = Stay (List Protocol.Command)
    | Act { remembered : Maybe String, action : action }
    | Go { path : String, at : Maybe { line : Int, column : Int } }
    | Call { integration : String, tool : String, arguments : Encode.Value }


start : String -> ( Model, List Protocol.Command )
start query =
    let
        model =
            { query = query, answered = Nothing, files = [], symbols = [], chosen = Nothing, choice = Browsing, stage = Choosing }
    in
    ( model, asked query )


memorable : Outcome action -> Maybe String
memorable outcome =
    case outcome of
        Stay _ ->
            Nothing

        Act act ->
            act.remembered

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
            Everything (String.trim query)


asked : String -> List Protocol.Command
asked query =
    case mode query of
        Everything "" ->
            []

        Everything wanted ->
            [ Protocol.FileList { query = wanted } ]

        Workspace wanted ->
            [ Protocol.ToolCall { call = "symbols:" ++ query, integration = "lsp", tool = "lsp_workspace_symbols", arguments = Encode.object [ ( "query", Encode.string wanted ) ] } ]

        Commands _ ->
            []

        Outline _ ->
            []

        Line _ ->
            []


keyOf : Entry action -> String
keyOf entry =
    case entry of
        Run command ->
            "command:" ++ command.id

        Meet thing ->
            thing.key

        Ask _ ->
            "ask"

        Use tool ->
            "tool:" ++ tool.integration ++ "." ++ tool.name

        Visit path ->
            "file:" ++ path

        Jump symbol ->
            "symbol:" ++ symbol.path ++ ":" ++ String.fromInt symbol.line ++ ":" ++ String.fromInt symbol.column ++ ":" ++ symbol.name

        Reach line ->
            "line:" ++ String.fromInt line


sections : Context action -> Model -> List (Section action)
sections context model =
    let
        inProject path =
            if String.startsWith "/" path || String.startsWith "~" path || List.member ".." (String.split "/" path) then
                Nothing

            else
                Just path

        recency entry =
            Maybe.withDefault (List.length context.recent)
                (List.head
                    (List.filterMap
                        (\( at, known ) ->
                            if known == keyOf entry then
                                Just at

                            else
                                Nothing
                        )
                        (List.indexedMap Tuple.pair context.recent)
                    )
                )

        scattered wanted text =
            Maybe.map (\( tier, points ) -> ( Ranking.order tier, negate points )) (Ranking.matched wanted text)

        named wanted text =
            List.foldl
                (\word found ->
                    case ( found, Ranking.matched word text ) of
                        ( Just ( worst, sum ), Just ( tier, points ) ) ->
                            if tier == Ranking.Scattered then
                                Nothing

                            else
                                Just ( max worst (Ranking.order tier), sum - points )

                        _ ->
                            Nothing
                )
                (Just ( 0, 0 ))
                (String.words wanted)

        ranked matching items =
            items
                |> List.filterMap (\( text, entry ) -> Maybe.map (\( tier, points ) -> ( ( tier, recency entry, points ), entry )) (matching text))
                |> List.sortBy Tuple.first

        only title entries =
            if List.isEmpty entries then
                []

            else
                [ { title = title, entries = entries } ]

        thing one =
            ( one.title ++ " " ++ one.detail, Meet one )

        command one =
            ( one.name, Run one )
    in
    case mode model.query of
        Everything "" ->
            let
                things =
                    context.chats ++ context.servers ++ context.projects

                ( waiting, resting ) =
                    List.partition (\chat -> chat.aside == Ui.Find.Needs) context.chats

                remembered =
                    List.filterMap
                        (\key ->
                            if String.startsWith "file:" key then
                                Maybe.map Visit (inProject (String.dropLeft 5 key))

                            else
                                Maybe.map Meet (List.head (List.filter (\one -> one.key == key) things))
                        )
                        context.recent

                once entries =
                    List.foldl
                        (\entry kept ->
                            if List.member (keyOf entry) (List.map keyOf kept) then
                                kept

                            else
                                kept ++ [ entry ]
                        )
                        []
                        entries

                latest =
                    List.take 3 (once (List.map Meet waiting ++ remembered ++ List.map Meet resting))
            in
            only "Recent" (List.take 4 (once (latest ++ List.map Meet context.projects))) ++ only "Actions" (List.map Run context.starters)

        Everything wanted ->
            let
                kinds =
                    [ ( "Chats", 5, ranked (named wanted) (List.map thing context.chats) )
                    , ( "Files"
                      , 8
                      , if model.answered == Just model.query then
                            ranked (scattered wanted) (List.map (\path -> ( path, Visit path )) (List.filterMap inProject model.files))

                        else
                            []
                      )
                    , ( "Servers", 5, ranked (named wanted) (List.map thing context.servers) )
                    , ( "Projects", 5, ranked (named wanted) (List.map thing context.projects) )
                    , ( "Actions", 5, ranked (named wanted) (List.map command (context.starters ++ context.commands)) )
                    ]
            in
            (kinds
                |> List.indexedMap (\at ( title, most, found ) -> Maybe.map (\( ( tier, _, _ ), _ ) -> ( ( tier, at ), { title = title, entries = List.map Tuple.second (List.take most found) } )) (List.head found))
                |> List.filterMap identity
                |> List.sortBy Tuple.first
                |> List.map Tuple.second
            )
                ++ [ { title = "Ask an agent", entries = [ Ask wanted ] } ]

        Commands wanted ->
            only "Actions"
                (List.take 60
                    (List.map Tuple.second
                        (ranked (scattered wanted)
                            (List.map command (context.starters ++ context.commands) ++ List.map (\tool -> ( tool.integration ++ ": " ++ tool.name, Use tool )) context.tools)
                        )
                    )
                )

        Outline wanted ->
            only "Symbols in this file" (List.take 60 (List.map Tuple.second (ranked (scattered wanted) (List.map (\symbol -> ( symbol.name, Jump symbol )) context.outline))))

        Workspace _ ->
            if model.answered == Just model.query then
                only "Symbols in the project" (List.take 60 (List.filterMap (\symbol -> Maybe.map (\_ -> Jump symbol) (inProject symbol.path)) model.symbols))

            else
                []

        Line wanted ->
            Maybe.withDefault [] (Maybe.map2 (\number path -> only path [ Reach number ]) (String.toInt wanted) context.active)


chosenEntry : Context action -> Model -> Maybe (Entry action)
chosenEntry context model =
    let
        shown =
            List.concatMap .entries (sections context model)
    in
    case List.filter (\entry -> Just (keyOf entry) == model.chosen) shown of
        entry :: _ ->
            Just entry

        [] ->
            List.head shown


picked : Context action -> Model -> Entry action -> ( Model, Outcome action )
picked context model entry =
    case entry of
        Run command ->
            ( model, Act { remembered = Just (keyOf entry), action = command.action } )

        Meet thing ->
            ( model, Act { remembered = Just thing.key, action = thing.action } )

        Ask words ->
            ( model, Act { remembered = Nothing, action = context.ask words } )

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
    if Everything (String.trim query) == mode model.query && model.answered /= Just model.query then
        settled context { model | answered = Just model.query, files = paths }

    else
        ( model, Stay [] )


answered : Context action -> String -> Decode.Value -> Model -> Maybe ( Model, Outcome action )
answered context call result model =
    if call == "symbols:" ++ model.query then
        Just
            (settled context
                { model
                    | answered = Just model.query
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
        Just { model | answered = Just model.query, symbols = [], choice = Browsing }

    else
        Nothing


settled : Context action -> Model -> ( Model, Outcome action )
settled context model =
    case ( model.choice, chosenEntry context model ) of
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
            ( { model | query = query, chosen = Nothing, choice = Browsing }, Stay (asked query) )

        Picked key ->
            Maybe.withDefault ( model, Stay [] )
                (Maybe.map (picked context model) (List.head (List.filter (\entry -> keyOf entry == key) (List.concatMap .entries (sections context model)))))

        Pressed Ui.Find.Enter ->
            let
                opened =
                    Maybe.withDefault ( model, Stay [] ) (Maybe.map (picked context model) (chosenEntry context model))

                onceAnswered =
                    if model.answered == Just model.query || model.chosen /= Nothing then
                        opened

                    else
                        ( { model | choice = OpenFirstWhenAnswered }, Stay [] )
            in
            case mode model.query of
                Everything "" ->
                    opened

                Everything _ ->
                    onceAnswered

                Workspace _ ->
                    onceAnswered

                _ ->
                    opened

        Pressed key ->
            let
                groups =
                    List.map (\section -> List.map keyOf section.entries) (sections context model)

                rows =
                    List.concat groups

                current =
                    Maybe.withDefault "" (Maybe.map keyOf (chosenEntry context model))

                placed fits items =
                    Maybe.withDefault 0
                        (List.head
                            (List.filterMap
                                (\( at, item ) ->
                                    if fits item then
                                        Just at

                                    else
                                        Nothing
                                )
                                (List.indexedMap Tuple.pair items)
                            )
                        )

                row by =
                    List.head (List.drop (clamp 0 (List.length rows - 1) (placed ((==) current) rows + by)) rows)

                group by =
                    Maybe.andThen List.head (List.head (List.drop (modBy (max 1 (List.length groups)) (placed (List.member current) groups + by)) groups))
            in
            ( { model
                | choice = Browsing
                , chosen =
                    case key of
                        Ui.Find.Down ->
                            row 1

                        Ui.Find.Up ->
                            row -1

                        Ui.Find.NextGroup ->
                            group 1

                        Ui.Find.PreviousGroup ->
                            group -1

                        Ui.Find.Enter ->
                            model.chosen
              }
            , Stay []
            )

        Gave name answer ->
            case model.stage of
                Filling filling ->
                    ( { model | stage = Filling { filling | answers = Dict.insert name answer filling.answers, gaps = [] } }, Stay [] )

                Choosing ->
                    ( model, Stay [] )

        Back ->
            ( { model | stage = Choosing }, Stay [] )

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


skeleton : msg -> Html msg
skeleton close =
    Ui.Find.waiting close [ Skeleton.rows 8 ]


view : Context action -> { close : msg, wrap : Msg -> msg } -> Model -> Html msg
view context wiring model =
    let
        choosing =
            let
                shown =
                    sections context model

                name path =
                    Maybe.withDefault path (List.head (List.reverse (String.split "/" path)))

                folder path =
                    String.join "/" (List.reverse (List.drop 1 (List.reverse (String.split "/" path))))

                row entry =
                    let
                        said icon title detail aside =
                            { key = keyOf entry, icon = icon, title = title, detail = detail, aside = aside, onPress = wiring.wrap (Picked (keyOf entry)) }
                    in
                    case entry of
                        Run command ->
                            said command.icon command.name "" (Ui.Find.Keys (Maybe.withDefault "" (List.head (String.split " · " command.keys))))

                        Meet thing ->
                            said thing.icon thing.title thing.detail thing.aside

                        Ask words ->
                            said "send" ("“" ++ words ++ "”") "in a new chat" Ui.Find.Quiet

                        Use tool ->
                            said "plug"
                                tool.name
                                (tool.integration ++ " · " ++ tool.about)
                                (Ui.Find.Said
                                    (case tool.access of
                                        Reads ->
                                            "reads"

                                        Changes ->
                                            "changes"
                                    )
                                )

                        Visit path ->
                            said "code" (name path) (folder path) Ui.Find.Quiet

                        Jump symbol ->
                            said "code" symbol.name (symbol.kind ++ " · " ++ symbol.path ++ ":" ++ String.fromInt symbol.line) Ui.Find.Quiet

                        Reach number ->
                            said "arrow--right" ("Line " ++ String.fromInt number) "" Ui.Find.Quiet

                nothing =
                    let
                        found =
                            List.concatMap .entries shown

                        missing =
                            Just "Nothing here has this name."
                    in
                    case ( mode model.query, found, model.answered == Just model.query ) of
                        ( Everything "", _, _ ) ->
                            Nothing

                        ( Everything _, [ Ask _ ], True ) ->
                            missing

                        ( Workspace _, [], True ) ->
                            missing

                        ( Commands _, [], _ ) ->
                            missing

                        ( Outline _, [], _ ) ->
                            missing

                        _ ->
                            Nothing
            in
            Ui.Find.view
                { hint = context.hint
                , words = model.query
                , chosen = Maybe.map keyOf (chosenEntry context model)
                , said = nothing
                , groups = List.map (\section -> { title = section.title, rows = List.map row section.entries }) shown
                , onWords = wiring.wrap << Typed
                , onKey = wiring.wrap << Pressed
                , onClose = wiring.close
                }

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

        act kind label attributes message =
            Html.node "cds-button" (attribute "kind" kind :: attribute "size" "md" :: Html.Events.onClick message :: attributes) [ Html.text label ]
    in
    case model.stage of
        Choosing ->
            choosing

        Filling filling ->
            Ui.Find.form
                { name = "palette-tool"
                , title = filling.tool.name
                , onClose = wiring.close
                , body = [ Html.map wiring.wrap (form filling) ]
                , acts = [ act "secondary" "Back" [] (wiring.wrap Back), act "primary" "Run" [ id "palette-run" ] (wiring.wrap Ran) ]
                }
