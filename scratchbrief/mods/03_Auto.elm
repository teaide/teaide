module Auto exposing
    ( Argument
    , Json(..)
    , Model
    , Msg
    , across
    , action
    , bus
    , choice
    , feed
    , json
    , number
    , parse
    , query
    , render
    , required
    , text
    , toggle
    , tool
    , values
    , view
    )

{-| Any data as a Carbon widget, with no view to write.
-}

import Agent exposing (Task)
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Widget exposing (Widget)


{-| A JSON value read to the end, with object keys in their order.
-}
type Json
    = Object (List ( String, Json ))
    | Array (List Json)
    | Text String
    | Number Float
    | Truth Bool
    | Null


{-| Whether a value holds other values.
-}
type Shape
    = Leaf
    | Nest


{-| Whether a tool cannot run without an argument.
-}
type Need
    = Required
    | Optional


{-| How a person edits one argument, and its value now.
-}
type Input
    = TextInput String
    | QueryInput String
    | NumberInput (Maybe Float)
    | ToggleInput Widget.Switch
    | ChoiceInput (List String) String
    | JsonInput String
    | ListInput (List String)


{-| One argument of a tool, editable in the widget's form.
-}
type Argument
    = Argument { name : String, need : Need, input : Input }


{-| What one live source has sent so far.
-}
type Arrival
    = Pending
    | Arrived Json


{-| Where a call run by hand stands.
-}
type Outcome
    = NotYet
    | Underway
    | Done Json
    | Refused String


{-| What the widget shows: one live source, one source per value of an argument, or a call run by hand.
-}
type Data
    = Listening Arrival
    | Merging (List ( String, Arrival ))
    | Calling Outcome


type Model
    = Model { arguments : List Argument, filter : String, picked : String, data : Data }


type Msg
    = Got Decode.Value
    | GotPart String Decode.Value
    | Set String String
    | Flipped String Widget.Switch
    | Filtered String
    | Picked String
    | Run
    | Answered (Result String Decode.Value)


{-| What a drawing can send back: the row filter and the picked tree node, when the widget keeps them.
-}
type alias Look msg =
    { filter : String, picked : String, onFilter : Maybe (String -> msg), onPick : Maybe (String -> msg) }


{-| What a key means; it decides where its column goes and how its value is drawn.
-}
type Role
    = Identity
    | Heading
    | Status
    | Person
    | Plain
    | Moment
    | Prose


text : String -> String -> Argument
text name value =
    Argument { name = name, need = Optional, input = TextInput value }


query : String -> String -> Argument
query name value =
    Argument { name = name, need = Optional, input = QueryInput value }


number : String -> Maybe Float -> Argument
number name value =
    Argument { name = name, need = Optional, input = NumberInput value }


toggle : String -> Widget.Switch -> Argument
toggle name state =
    Argument { name = name, need = Optional, input = ToggleInput state }


choice : String -> List String -> String -> Argument
choice name options chosen =
    Argument { name = name, need = Optional, input = ChoiceInput options chosen }


json : String -> String -> Argument
json name value =
    Argument { name = name, need = Optional, input = JsonInput value }


values : String -> List String -> Argument
values name items =
    Argument { name = name, need = Optional, input = ListInput items }


required : Argument -> Argument
required (Argument argument) =
    Argument { argument | need = Required }


feed : String -> ((Decode.Value -> Msg) -> Sub Msg) -> Live.Program Model Msg (Widget Msg)
feed title listen =
    tool title [] (\_ -> listen)


bus : String -> String -> Live.Program Model Msg (Widget Msg)
bus title source =
    feed title (Live.listen source)


tool : String -> List Argument -> (Encode.Value -> (Decode.Value -> Msg) -> Sub Msg) -> Live.Program Model Msg (Widget Msg)
tool title arguments listen =
    Live.program
        { init = ( Model { arguments = arguments, filter = "", picked = "", data = Listening Pending }, Cmd.none )
        , update = update
        , view = page title []
        , subscriptions =
            \(Model model) ->
                case missing model.arguments of
                    [] ->
                        listen (encoded model.arguments) Got

                    _ ->
                        Sub.none
        }


across : String -> String -> List String -> List Argument -> (Encode.Value -> (Decode.Value -> Msg) -> Sub Msg) -> Live.Program Model Msg (Widget Msg)
across title name items arguments listen =
    Live.program
        { init =
            ( Model
                { arguments = Argument { name = name, need = Required, input = ListInput items } :: arguments
                , filter = ""
                , picked = ""
                , data = Merging (List.map (\item -> ( item, Pending )) items)
                }
            , Cmd.none
            )
        , update = update
        , view = page title []
        , subscriptions =
            \(Model model) ->
                case ( missing model.arguments, model.data ) of
                    ( [], Merging parts ) ->
                        Sub.batch
                            (List.map
                                (\( item, _ ) ->
                                    listen
                                        (encoded
                                            (List.map
                                                (\(Argument argument) ->
                                                    if argument.name == name then
                                                        Argument { argument | input = TextInput item }

                                                    else
                                                        Argument argument
                                                )
                                                model.arguments
                                            )
                                        )
                                        (GotPart item)
                                )
                                parts
                            )

                    _ ->
                        Sub.none
        }


action : String -> List Argument -> (Encode.Value -> Task String Decode.Value) -> Live.Program Model Msg (Widget Msg)
action title arguments call =
    Live.program
        { init = ( Model { arguments = arguments, filter = "", picked = "", data = Calling NotYet }, Cmd.none )
        , update =
            \msg (Model model) ->
                case ( msg, missing model.arguments ) of
                    ( Run, [] ) ->
                        ( Model { model | data = Calling Underway }, Live.attempt Answered (call (encoded model.arguments)) )

                    _ ->
                        update msg (Model model)
        , view = page title [ Widget.button "Run" Run ]
        , subscriptions = \_ -> Sub.none
        }


view : Decode.Value -> Widget msg
view value =
    render (parse value)


render : Json -> Widget msg
render data =
    drawn { filter = "", picked = "", onFilter = Nothing, onPick = Nothing } data


parse : Decode.Value -> Json
parse value =
    let
        scalar =
            Decode.oneOf
                [ Decode.map Text Decode.string
                , Decode.map Number Decode.float
                , Decode.map Truth Decode.bool
                , Decode.null Null
                ]

        trailing piece =
            if String.endsWith "\\" piece then
                1 + trailing (String.dropRight 1 piece)

            else
                0

        quoted prefix segments =
            case segments of
                [] ->
                    Nothing

                piece :: rest ->
                    case modBy 2 (trailing piece) of
                        1 ->
                            quoted (prefix ++ piece ++ "\"") rest

                        _ ->
                            Just ( prefix ++ piece, rest )

        nesting outside =
            String.foldl
                (\c depth ->
                    case c of
                        '{' ->
                            depth + 1

                        '[' ->
                            depth + 1

                        '}' ->
                            depth - 1

                        ']' ->
                            depth - 1

                        _ ->
                            depth
                )
                0
                outside

        unescaped raw =
            if String.contains "\\" raw then
                Result.withDefault raw (Decode.decodeString Decode.string ("\"" ++ raw ++ "\""))

            else
                raw

        walk depth segments found =
            case segments of
                [] ->
                    List.reverse found

                outside :: rest ->
                    let
                        level =
                            depth + nesting outside
                    in
                    case quoted "" rest of
                        Just ( raw, after ) ->
                            if level == 1 && String.startsWith ":" (Maybe.withDefault "" (List.head after)) then
                                walk level after (unescaped raw :: found)

                            else
                                walk level after found

                        Nothing ->
                            List.reverse found

        go current =
            case Decode.decodeValue scalar current of
                Ok found ->
                    found

                Err _ ->
                    case Decode.decodeValue (Decode.list Decode.value) current of
                        Ok items ->
                            Array (List.map go (List.take 500 items))

                        Err _ ->
                            Object
                                (List.map
                                    (\key -> ( key, go (Result.withDefault Encode.null (Decode.decodeValue (Decode.field key Decode.value) current)) ))
                                    (walk 0 (String.split "\"" (Encode.encode 0 current)) [])
                                )
    in
    go value


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    let
        changed arguments =
            let
                fixed list =
                    Encode.encode 0
                        (encoded
                            (List.filterMap
                                (\(Argument argument) ->
                                    case argument.input of
                                        ListInput _ ->
                                            Nothing

                                        _ ->
                                            Just (Argument argument)
                                )
                                list
                            )
                        )

                kept known =
                    if fixed model.arguments == fixed arguments then
                        known

                    else
                        Pending
            in
            Model
                { model
                    | arguments = arguments
                    , data =
                        case model.data of
                            Listening arrival ->
                                Listening (kept arrival)

                            Merging parts ->
                                Merging
                                    (List.map
                                        (\item ->
                                            ( item
                                            , kept (Maybe.withDefault Pending (List.head (List.filterMap (\( known, arrival ) -> if known == item then Just arrival else Nothing) parts)))
                                            )
                                        )
                                        (List.concatMap
                                            (\(Argument argument) ->
                                                case argument.input of
                                                    ListInput listed ->
                                                        listed

                                                    _ ->
                                                        []
                                            )
                                            arguments
                                        )
                                    )

                            Calling outcome ->
                                Calling outcome
                }
    in
    case msg of
        Got value ->
            ( Model { model | data = Listening (Arrived (parse value)) }, Cmd.none )

        GotPart part value ->
            case model.data of
                Merging parts ->
                    ( Model
                        { model
                            | data =
                                Merging
                                    (List.map
                                        (\( item, arrival ) ->
                                            if item == part then
                                                ( item, Arrived (parse value) )

                                            else
                                                ( item, arrival )
                                        )
                                        parts
                                    )
                        }
                    , Cmd.none
                    )

                _ ->
                    ( Model model, Cmd.none )

        Set name raw ->
            ( changed
                (List.map
                    (\(Argument argument) ->
                        if argument.name == name then
                            Argument
                                { argument
                                    | input =
                                        case argument.input of
                                            TextInput _ ->
                                                TextInput (String.trim raw)

                                            QueryInput _ ->
                                                QueryInput raw

                                            NumberInput _ ->
                                                NumberInput (String.toFloat (String.trim raw))

                                            ToggleInput state ->
                                                ToggleInput state

                                            ChoiceInput options _ ->
                                                ChoiceInput options raw

                                            JsonInput _ ->
                                                JsonInput (String.trim raw)

                                            ListInput _ ->
                                                ListInput (List.filter (\item -> item /= "") (List.map String.trim (String.split "," raw)))
                                }

                        else
                            Argument argument
                    )
                    model.arguments
                )
            , Cmd.none
            )

        Flipped name state ->
            ( changed
                (List.map
                    (\(Argument argument) ->
                        case argument.input of
                            ToggleInput _ ->
                                if argument.name == name then
                                    Argument { argument | input = ToggleInput state }

                                else
                                    Argument argument

                            _ ->
                                Argument argument
                    )
                    model.arguments
                )
            , Cmd.none
            )

        Filtered filter ->
            ( Model { model | filter = filter }, Cmd.none )

        Picked id ->
            ( Model { model | picked = id }, Cmd.none )

        Run ->
            ( Model model, Cmd.none )

        Answered (Ok value) ->
            ( Model { model | data = Calling (Done (parse value)) }, Cmd.none )

        Answered (Err reason) ->
            ( Model { model | data = Calling (Refused reason) }, Cmd.none )


encoded : List Argument -> Encode.Value
encoded arguments =
    Encode.object
        (List.filterMap
            (\(Argument argument) ->
                Maybe.map (\value -> ( argument.name, value ))
                    (case argument.input of
                        TextInput "" ->
                            Nothing

                        TextInput value ->
                            Just (Encode.string value)

                        QueryInput "" ->
                            Nothing

                        QueryInput value ->
                            Just (Encode.string value)

                        NumberInput value ->
                            Maybe.map Encode.float value

                        ToggleInput Widget.On ->
                            Just (Encode.bool True)

                        ToggleInput Widget.Off ->
                            Just (Encode.bool False)

                        ChoiceInput _ "" ->
                            Nothing

                        ChoiceInput _ value ->
                            Just (Encode.string value)

                        JsonInput value ->
                            Result.toMaybe (Decode.decodeString Decode.value value)

                        ListInput items ->
                            Just (Encode.list Encode.string items)
                    )
            )
            arguments
        )


missing : List Argument -> List String
missing arguments =
    List.filterMap
        (\(Argument argument) ->
            case ( argument.need, argument.input ) of
                ( Required, TextInput "" ) ->
                    Just argument.name

                ( Required, QueryInput "" ) ->
                    Just argument.name

                ( Required, NumberInput Nothing ) ->
                    Just argument.name

                ( Required, ChoiceInput _ "" ) ->
                    Just argument.name

                ( Required, JsonInput "" ) ->
                    Just argument.name

                ( Required, ListInput [] ) ->
                    Just argument.name

                _ ->
                    Nothing
        )
        arguments


page : String -> List (Widget Msg) -> Model -> Widget Msg
page title actions (Model model) =
    let
        look =
            { filter = model.filter
            , picked = model.picked
            , onFilter =
                case
                    List.filterMap
                        (\(Argument argument) ->
                            case argument.input of
                                QueryInput _ ->
                                    Just argument.name

                                _ ->
                                    Nothing
                        )
                        model.arguments
                of
                    [] ->
                        Just Filtered

                    _ ->
                        Nothing
            , onPick = Just Picked
            }

        field (Argument argument) =
            let
                label =
                    humanize argument.name
                        ++ (case argument.need of
                                Required ->
                                    " *"

                                Optional ->
                                    ""
                           )

                shown current =
                    if current == "" then
                        label

                    else
                        label ++ ": " ++ current
            in
            case argument.input of
                TextInput value ->
                    Widget.field (shown value) (Set argument.name)

                QueryInput value ->
                    Widget.search (shown value) (Set argument.name)

                NumberInput (Just value) ->
                    Widget.number label { value = value, min = -1000000000, max = 1000000000, step = 1 } (\chosen -> Set argument.name (String.fromFloat chosen))

                NumberInput Nothing ->
                    Widget.field label (Set argument.name)

                ToggleInput state ->
                    Widget.toggle label state (Flipped argument.name)

                ChoiceInput options chosen ->
                    Widget.select label
                        (case argument.need of
                            Required ->
                                options

                            Optional ->
                                "" :: options
                        )
                        chosen
                        (Set argument.name)

                JsonInput value ->
                    Widget.field (shown value) (Set argument.name)

                ListInput items ->
                    Widget.field (shown (String.join ", " items)) (Set argument.name)

        merged name parts =
            let
                objects items =
                    List.filterMap
                        (\item ->
                            case item of
                                Object fields ->
                                    Just fields

                                _ ->
                                    Nothing
                        )
                        items

                rowsOf data =
                    case data of
                        Array items ->
                            objects items

                        Object fields ->
                            Maybe.withDefault []
                                (List.head
                                    (List.filterMap
                                        (\( _, value ) ->
                                            case value of
                                                Array items ->
                                                    Just (objects items)

                                                _ ->
                                                    Nothing
                                        )
                                        fields
                                    )
                                )

                        _ ->
                            []

                failure data =
                    case data of
                        Object fields ->
                            List.head (List.filterMap (textAt "error") fields)

                        _ ->
                            Nothing

                everyRow =
                    List.concatMap
                        (\( _, arrival ) ->
                            case arrival of
                                Arrived data ->
                                    rowsOf data

                                Pending ->
                                    []
                        )
                        parts

                statusKey =
                    List.head (List.filter (\key -> role key == Status) (List.concatMap (List.map Tuple.first) (List.take 1 everyRow)))

                counted rows =
                    Maybe.withDefault []
                        (Maybe.map
                            (\key ->
                                List.foldl
                                    (\row acc ->
                                        case List.head (List.filterMap (textAt key) row) of
                                            Just found ->
                                                if List.any (\( seen, _ ) -> seen == found) acc then
                                                    List.map
                                                        (\( seen, n ) ->
                                                            if seen == found then
                                                                ( seen, n + 1 )

                                                            else
                                                                ( seen, n )
                                                        )
                                                        acc

                                                else
                                                    acc ++ [ ( found, 1 ) ]

                                            Nothing ->
                                                acc
                                    )
                                    []
                                    rows
                            )
                            statusKey
                        )

                summary =
                    Widget.dashboard
                        (Widget.metric (humanize name ++ "s") (toFloat (List.length parts))
                            :: (case counted everyRow of
                                    [] ->
                                        [ Widget.metric "Items" (toFloat (List.length everyRow)) ]

                                    counts ->
                                        List.map (\( found, n ) -> Widget.metric (humanize found) (toFloat n)) counts
                               )
                        )

                panel ( item, arrival ) =
                    case arrival of
                        Pending ->
                            { label = item, aside = [ Widget.loading Widget.Active "" ], body = Widget.skeleton 2 }

                        Arrived data ->
                            case ( failure data, rowsOf data ) of
                                ( Just reason, _ ) ->
                                    { label = item, aside = [ Widget.tag Widget.Red "failed" ], body = Widget.notification Widget.Error "The source failed" reason }

                                ( Nothing, [] ) ->
                                    { label = item, aside = [ Widget.tag Widget.Green "0" ], body = Widget.muted "Nothing here." }

                                ( Nothing, rows ) ->
                                    { label = item
                                    , aside =
                                        case counted rows of
                                            [] ->
                                                [ Widget.tag Widget.Gray (String.fromInt (List.length rows)) ]

                                            counts ->
                                                List.map (\( found, n ) -> Widget.tag (tone found) (String.fromInt n ++ " " ++ found)) counts
                                    , body = table look item rows
                                    }
            in
            Widget.column [ summary, Widget.accordionWith (List.map panel parts) ]

        body =
            case ( missing model.arguments, model.data ) of
                ( first :: rest, _ ) ->
                    Widget.emptyState Widget.NoData "Fill in the arguments" ("Needed: " ++ String.join ", " (List.map humanize (first :: rest))) []

                ( [], Listening Pending ) ->
                    Widget.skeleton 4

                ( [], Listening (Arrived data) ) ->
                    drawn look data

                ( [], Merging parts ) ->
                    merged
                        (Maybe.withDefault "item"
                            (List.head
                                (List.filterMap
                                    (\(Argument argument) ->
                                        case argument.input of
                                            ListInput _ ->
                                                Just argument.name

                                            _ ->
                                                Nothing
                                    )
                                    model.arguments
                                )
                            )
                        )
                        parts

                ( [], Calling NotYet ) ->
                    Widget.muted "Fill in the arguments and press Run."

                ( [], Calling Underway ) ->
                    Widget.loading Widget.Active "Running…"

                ( [], Calling (Done data) ) ->
                    drawn look data

                ( [], Calling (Refused reason) ) ->
                    Widget.notification Widget.Error "The call failed" reason
    in
    Widget.panel title (List.map field model.arguments ++ actions ++ [ body ])


drawn : Look msg -> Json -> Widget msg
drawn look data =
    case data of
        Object fields ->
            object look fields

        Array items ->
            array look "items" items

        Text value ->
            Widget.text value

        Number value ->
            Widget.metric "" value

        Truth value ->
            cell "" (Truth value)

        Null ->
            Widget.emptyState Widget.NoData "Nothing here" "The source sent no data." []


object : Look msg -> List ( String, Json ) -> Widget msg
object look fields =
    let
        failure =
            case List.filter (\( key, _ ) -> key == "error") fields of
                [ ( _, Text reason ) ] ->
                    Just reason

                [ ( _, Object inner ) ] ->
                    case ( List.head (List.filterMap (textAt "message") inner), List.head (List.filterMap (textAt "code") inner) ) of
                        ( Just message, _ ) ->
                            Just message

                        ( Nothing, Just code ) ->
                            Just
                                (String.join " "
                                    (humanize code
                                        :: List.filterMap
                                            (\( key, value ) ->
                                                if key == "code" || shape value == Nest then
                                                    Nothing

                                                else
                                                    Just (written value)
                                            )
                                            inner
                                    )
                                )

                        _ ->
                            Nothing

                _ ->
                    Nothing

        numbers =
            List.filterMap
                (\( key, value ) ->
                    case value of
                        Number n ->
                            Just ( key, n )

                        _ ->
                            Nothing
                )
                fields

        metrics =
            if List.length fields <= 6 then
                numbers

            else
                []

        pairs =
            List.filter (\( key, value ) -> shape value == Leaf && not (List.any (\( metric, _ ) -> metric == key) metrics)) fields

        lists =
            List.filterMap
                (\( key, value ) ->
                    case value of
                        Array items ->
                            Just ( key, items )

                        _ ->
                            Nothing
                )
                fields

        nested =
            List.filterMap
                (\( key, value ) ->
                    case value of
                        Object _ ->
                            Just ( key, value )

                        _ ->
                            Nothing
                )
                fields
    in
    case ( failure, fields ) of
        ( Just reason, _ ) ->
            Widget.notification Widget.Error "The source failed" reason

        ( Nothing, [ ( key, Array items ) ] ) ->
            array look key items

        ( Nothing, [ ( key, Object inner ) ] ) ->
            Widget.panel (humanize key) [ object look inner ]

        _ ->
            Widget.column
                (List.concat
                    [ case metrics of
                        [] ->
                            []

                        _ ->
                            [ Widget.dashboard (List.map (\( key, n ) -> Widget.metric (humanize key) n) metrics) ]
                    , case pairs of
                        [] ->
                            []

                        _ ->
                            [ Widget.keyValueWith (List.map (\( key, value ) -> ( humanize key, cell key value )) pairs) ]
                    , List.map (\( key, items ) -> Widget.panel (humanize key) [ array look key items ]) lists
                    , case nested of
                        [] ->
                            []

                        _ ->
                            [ Widget.accordion (List.map (\( key, value ) -> ( humanize key, drawn look value )) nested) ]
                    ]
                )


textAt : String -> ( String, Json ) -> Maybe String
textAt wanted ( key, value ) =
    case value of
        Text found ->
            if key == wanted then
                Just found

            else
                Nothing

        _ ->
            Nothing


shape : Json -> Shape
shape value =
    case value of
        Object _ ->
            Nest

        Array _ ->
            Nest

        _ ->
            Leaf


array : Look msg -> String -> List Json -> Widget msg
array look key items =
    let
        rows =
            List.foldr
                (\item acc ->
                    case item of
                        Object fields ->
                            Maybe.map ((::) fields) acc

                        _ ->
                            Nothing
                )
                (Just [])
                items
    in
    case ( items, rows ) of
        ( [], _ ) ->
            Widget.emptyState Widget.NoData "Nothing here" ("No " ++ String.toLower (humanize key) ++ " yet.") []

        ( _, Just objects ) ->
            case diffed items of
                Just ( before, after ) ->
                    Widget.diff "" before after

                Nothing ->
                    table look key objects

        ( _, Nothing ) ->
            if List.all (\item -> shape item == Leaf) items then
                Widget.bullets (List.map (cell key) (List.take 100 items))

            else
                Widget.column (List.map (drawn look) (List.take 50 items))


table : Look msg -> String -> List (List ( String, Json )) -> Widget msg
table look key rows =
    let
        rank meaning =
            case meaning of
                Identity ->
                    0

                Heading ->
                    1

                Status ->
                    2

                Person ->
                    3

                Plain ->
                    4

                Moment ->
                    5

                Prose ->
                    6

        find name row =
            List.head
                (List.filterMap
                    (\( known, value ) ->
                        if known == name then
                            Just value

                        else
                            Nothing
                    )
                    row
                )

        sample =
            List.take 50 rows

        first =
            Maybe.withDefault [] (List.head rows)

        firstKeys =
            List.map Tuple.first first

        among candidates =
            List.head (List.filter (\candidate -> List.member candidate firstKeys) candidates)

        timeKey =
            among [ "time", "timestamp", "date", "ts", "t", "at", "when", "period", "bucket", "day", "hour", "minute", "x" ]

        measured =
            List.filterMap
                (\( name, value ) ->
                    case value of
                        Number _ ->
                            if Just name == timeKey || List.member name [ "depth", "id", "line", "column", "endLine", "endColumn" ] then
                                Nothing

                            else
                                Just name

                        _ ->
                            Nothing
                )
                first

        groupKey =
            among [ "group", "series", "metric", "host", "service" ]

        labelKey =
            among [ "name", "title", "label", "summary", "path", "key", "text", "id" ]

        statusOf row =
            List.head
                (List.filterMap
                    (\( name, value ) ->
                        if role name == Status then
                            Just (written value)

                        else
                            Nothing
                    )
                    row
                )

        depths =
            List.foldr
                (\row acc ->
                    case find "depth" row of
                        Just (Number n) ->
                            Maybe.map ((::) ( round n, row )) acc

                        _ ->
                            Nothing
                )
                (Just [])
                rows

        flattened depth list =
            List.concatMap
                (\row ->
                    ( depth, List.filter (\( name, _ ) -> name /= "children") row )
                        :: (case find "children" row of
                                Just (Array kids) ->
                                    flattened (depth + 1)
                                        (List.filterMap
                                            (\kid ->
                                                case kid of
                                                    Object inner ->
                                                        Just inner

                                                    _ ->
                                                        Nothing
                                            )
                                            kids
                                        )

                                _ ->
                                    []
                           )
                )
                list

        outline =
            case ( labelKey, depths, find "children" first ) of
                ( Nothing, _, _ ) ->
                    Nothing

                ( Just _, Just entries, _ ) ->
                    Just entries

                ( Just _, Nothing, Just (Array _) ) ->
                    Just (flattened 0 rows)

                _ ->
                    Nothing

        named row =
            String.join " · "
                (Maybe.withDefault "" (Maybe.map written (Maybe.andThen (\name -> find name row) labelKey))
                    :: List.filterMap identity [ statusOf row, Maybe.map (\at -> "line " ++ written at) (find "line" row) ]
                )

        details row =
            Widget.keyValueWith
                (List.map (\( name, value ) -> ( humanize name, cell name value ))
                    (List.filter (\( name, value ) -> name /= "depth" && shape value == Leaf) row)
                )

        chart time =
            Widget.chart Widget.LineChart
                ""
                (List.concatMap
                    (\row ->
                        List.filterMap
                            (\name ->
                                case find name row of
                                    Just (Number amount) ->
                                        Just
                                            { group =
                                                case ( Maybe.andThen (\group -> find group row) groupKey, measured ) of
                                                    ( Just (Text group), [ _ ] ) ->
                                                        group

                                                    ( Just (Text group), _ ) ->
                                                        group ++ " " ++ humanize name

                                                    _ ->
                                                        humanize name
                                            , key = written (Maybe.withDefault Null (find time row))
                                            , value = amount
                                            }

                                    _ ->
                                        Nothing
                            )
                            measured
                    )
                    rows
                )

        tree entries =
            let
                indexed =
                    List.indexedMap (\index ( depth, row ) -> ( key ++ "/" ++ String.fromInt index, depth, row )) entries

                grow depth list =
                    case list of
                        [] ->
                            ( [], [] )

                        ( id, level, row ) :: rest ->
                            if level < depth then
                                ( [], list )

                            else
                                let
                                    ( children, after ) =
                                        grow (level + 1) rest

                                    ( siblings, remaining ) =
                                        grow depth after

                                    label =
                                        Maybe.withDefault "" (Maybe.map written (Maybe.andThen (\name -> find name row) labelKey))

                                    node =
                                        case Maybe.map String.toLower (statusOf row) of
                                            Just "directory" ->
                                                Widget.folder id label children

                                            Just "folder" ->
                                                Widget.folder id label children

                                            Just "file" ->
                                                Widget.file id label

                                            _ ->
                                                Widget.branch id (named row) children
                                in
                                ( node :: siblings, remaining )

                picked =
                    List.head
                        (List.filterMap
                            (\( id, _, row ) ->
                                if id == look.picked then
                                    Just row

                                else
                                    Nothing
                            )
                            indexed
                        )
            in
            case look.onPick of
                Just onPick ->
                    Widget.column
                        (Widget.tree (humanize key) (Tuple.first (grow 0 indexed)) onPick
                            :: Maybe.withDefault [] (Maybe.map (\row -> [ Widget.card (named row) (details row) [] ]) picked)
                        )

                Nothing ->
                    Widget.bullets (List.map (\( _, depth, row ) -> Widget.text (String.repeat (depth * 2) " " ++ named row)) indexed)

        grid () =
            let
                seen =
                    List.foldl
                        (\row acc ->
                            List.foldl
                                (\( name, _ ) known ->
                                    if List.member name known then
                                        known

                                    else
                                        known ++ [ name ]
                                )
                                acc
                                row
                        )
                        []
                        sample

                filled =
                    List.filter
                        (\name ->
                            List.any
                                (\row ->
                                    case find name row of
                                        Just (Text "") ->
                                            False

                                        Just Null ->
                                            False

                                        Just _ ->
                                            True

                                        Nothing ->
                                            False
                                )
                                sample
                        )
                        seen

                flat =
                    List.filter (\name -> List.any (\row -> Maybe.map shape (find name row) == Just Leaf) sample) filled

                columns =
                    (if List.length flat >= 2 then
                        flat

                     else
                        filled
                    )
                        |> List.indexedMap Tuple.pair
                        |> List.sortBy (\( index, name ) -> rank (role name) * 1000 + index)
                        |> List.map Tuple.second
                        |> List.take 7

                wanted =
                    String.toLower (String.trim look.filter)

                matching =
                    if wanted == "" then
                        rows

                    else
                        List.filter (\row -> List.any (\( _, value ) -> String.contains wanted (String.toLower (written value))) row) rows
            in
            Widget.column
                (List.concat
                    [ case look.onFilter of
                        Just onFilter ->
                            if List.length rows > 8 then
                                [ Widget.search ("Filter " ++ String.toLower (humanize key)) onFilter ]

                            else
                                []

                        Nothing ->
                            []
                    , [ let
                            shown =
                                List.take 100 matching

                            keys =
                                List.filterMap
                                    (\row ->
                                        case find "id" row of
                                            Just (Text id) ->
                                                Just id

                                            Just (Number id) ->
                                                Just (String.fromFloat id)

                                            _ ->
                                                Nothing
                                    )
                                    shown

                            cells row =
                                List.map (\name -> cell name (Maybe.withDefault Null (find name row))) columns
                        in
                        if List.length keys == List.length shown && List.all (\key -> List.length (List.filter ((==) key) keys) == 1) keys then
                            Widget.keyedTable (List.map humanize columns) (List.map2 (\key row -> ( key, cells row )) keys shown)

                        else
                            Widget.table (List.map humanize columns) (List.map cells shown)
                      ]
                    , if List.length matching > 100 then
                        [ Widget.muted ("Showing 100 of " ++ String.fromInt (List.length matching)) ]

                      else
                        []
                    ]
                )

        hunks =
            List.foldr
                (\row acc ->
                    Maybe.map2 (::)
                        (Maybe.map (\pair -> ( row, pair ))
                            (case find "lines" row of
                                Just (Array lines) ->
                                    diffed lines

                                _ ->
                                    Nothing
                            )
                        )
                        acc
                )
                (Just [])
                rows
    in
    case ( hunks, ( timeKey, measured, outline ) ) of
        ( Just ((_ :: _) as cards), _ ) ->
            Widget.column
                (List.map
                    (\( row, ( before, after ) ) ->
                        Widget.card
                            (Maybe.withDefault (named row) (Maybe.map written (find "header" row)))
                            (Widget.diff "" before after)
                            []
                    )
                    cards
                )

        ( _, ( Just time, _ :: _, _ ) ) ->
            if List.length rows >= 2 then
                chart time

            else
                grid ()

        ( _, ( _, _, Just entries ) ) ->
            tree entries

        _ ->
            grid ()


diffed : List Json -> Maybe ( String, String )
diffed lines =
    case lines of
        [] ->
            Nothing

        _ ->
            List.foldr
                (\line acc ->
                    case ( line, acc ) of
                        ( Object fields, Just ( before, after ) ) ->
                            case ( List.filterMap (textAt "kind") fields, List.filterMap (textAt "text") fields ) of
                                ( [ "context" ], [ text ] ) ->
                                    Just ( text :: before, text :: after )

                                ( [ "added" ], [ text ] ) ->
                                    Just ( before, text :: after )

                                ( [ "removed" ], [ text ] ) ->
                                    Just ( text :: before, after )

                                _ ->
                                    Nothing

                        _ ->
                            Nothing
                )
                (Just ( [], [] ))
                lines
                |> Maybe.map (\( before, after ) -> ( String.join "\n" before, String.join "\n" after ))


cell : String -> Json -> Widget msg
cell key value =
    let
        clip limit full =
            if String.length full > limit then
                String.left (limit - 1) full ++ "…"

            else
                full
    in
    case ( role key, value ) of
        ( _, Text "" ) ->
            Widget.muted "—"

        ( Status, Text found ) ->
            Widget.tag (tone found) found

        ( _, Text found ) ->
            if String.startsWith "http://" found || String.startsWith "https://" found then
                Widget.externalLink (clip 48 found) found

            else
                Widget.text (clip 160 found)

        ( _, Number n ) ->
            Widget.text (figure n)

        ( _, Truth True ) ->
            Widget.tag Widget.Green "yes"

        ( _, Truth False ) ->
            Widget.tag Widget.Gray "no"

        ( _, Null ) ->
            Widget.muted "—"

        ( _, Array items ) ->
            Widget.muted (String.fromInt (List.length items) ++ " items")

        ( _, Object fields ) ->
            Widget.muted (clip 80 (String.join ", " (List.map Tuple.first fields)))


written : Json -> String
written value =
    case value of
        Text found ->
            found

        Number n ->
            figure n

        Truth True ->
            "yes"

        Truth False ->
            "no"

        _ ->
            ""


figure : Float -> String
figure n =
    if toFloat (round n) == n then
        String.fromInt (round n)

    else
        String.fromFloat (toFloat (round (n * 100)) / 100)


role : String -> Role
role key =
    let
        word =
            String.toLower key
    in
    [ ( Identity, [ "id", "key", "number", "ref", "sha", "hash", "uid" ] )
    , ( Heading, [ "name", "title", "summary", "subject", "label", "path", "file", "message", "query", "text", "question", "task", "goal" ] )
    , ( Status, [ "status", "state", "severity", "priority", "level", "urgency", "health", "result", "conclusion", "phase", "stage", "kind", "type", "category", "access", "mode", "outcome", "waiting", "tier" ] )
    , ( Person, [ "assignee", "owner", "author", "user", "reporter", "creator", "by", "from", "sender", "agent", "who" ] )
    , ( Moment, [ "time", "date", "created", "updated", "timestamp", "at", "when", "started", "finished", "due", "ts", "modified", "created_at", "updated_at", "createdat", "updatedat" ] )
    , ( Prose, [ "description", "body", "details", "topic", "note", "comment", "content", "url", "link", "docs", "about" ] )
    ]
        |> List.filter (\( _, words ) -> List.member word words)
        |> List.head
        |> Maybe.map Tuple.first
        |> Maybe.withDefault
            (if String.endsWith "status" word || String.endsWith "state" word then
                Status

             else if String.endsWith "_at" word then
                Moment

             else if String.endsWith "_id" word then
                Identity

             else
                Plain
            )


tone : String -> Widget.Color
tone value =
    let
        word =
            String.toLower (String.trim value)
    in
    [ ( Widget.Green, [ "done", "ok", "success", "succeeded", "successful", "passed", "pass", "resolved", "merged", "healthy", "completed", "complete", "ready", "approved", "up", "online", "enabled", "on", "green", "live", "available" ] )
    , ( Widget.Red, [ "error", "errors", "failed", "failure", "fail", "critical", "fatal", "down", "broken", "crashed", "triggered", "red", "blocker", "highest", "offline", "rejected", "declined", "alert", "firing", "urgent", "bug", "crashloopbackoff" ] )
    , ( Widget.Magenta, [ "needs-you", "high", "major", "warning", "warn", "degraded", "acknowledged" ] )
    , ( Widget.Purple, [ "pending", "waiting", "review", "in review", "needs review", "medium", "question", "draft" ] )
    , ( Widget.Blue, [ "running", "in progress", "in_progress", "inprogress", "started", "deploying", "building", "info", "progressing", "active", "open", "reads" ] )
    , ( Widget.Gray, [ "queued", "todo", "to do", "new", "backlog", "closed", "skipped", "cancelled", "canceled", "hint", "off", "disabled", "stopped", "paused", "low", "lowest", "minor", "inactive", "unknown", "none", "idle", "starting" ] )
    ]
        |> List.filter (\( _, words ) -> List.member word words)
        |> List.head
        |> Maybe.map Tuple.first
        |> Maybe.withDefault
            (Maybe.withDefault Widget.CoolGray
                (List.head (List.drop (modBy 6 (String.foldl (\c sum -> sum + Char.toCode c) 0 word)) [ Widget.Teal, Widget.Cyan, Widget.Purple, Widget.Blue, Widget.Magenta, Widget.WarmGray ]))
            )


humanize : String -> String
humanize key =
    let
        spaced =
            String.trim
                (Tuple.second
                    (String.foldl
                        (\c ( previous, acc ) ->
                            if c == '_' || c == '-' || c == '.' then
                                ( ' ', acc ++ " " )

                            else if Char.isUpper c && Char.isLower previous then
                                ( c, acc ++ " " ++ String.fromChar (Char.toLower c) )

                            else
                                ( c, acc ++ String.fromChar (Char.toLower c) )
                        )
                        ( ' ', "" )
                        key
                    )
                )
    in
    case String.uncons spaced of
        Just ( first, rest ) ->
            String.cons (Char.toUpper first) rest

        Nothing ->
            key
