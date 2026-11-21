module NotionDatabase exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Live
import Notion
import Widget


{-| A page or a database, as Notion lists them.
-}
type Kind
    = PageKind
    | DatabaseKind


type alias Entry =
    { id : String, title : String, kind : Kind, note : String }


type alias Crumb =
    { id : String, kind : Kind, title : String }


type alias Groups =
    { toDo : List String, inProgress : List String, complete : List String }


{-| A database column and what it holds.
-}
type Column
    = TitleColumn String
    | StatusColumn String Groups
    | SelectColumn String (List String)
    | DateColumn String
    | PlainColumn String


type alias Base =
    { title : String, source : String, ancestors : List Crumb, columns : List Column }


type alias Row =
    { id : String, cells : Json.Decode.Value }




{-| Which database the widget shows: the most recent one, or one the person picked.
-}
type Focus
    = Home
    | OnDatabase String
    | OnPage String


{-| The new row being typed, when its dialog is open.
-}
type Draft
    = Closed
    | NewRow { title : String, status : String }


{-| Which input of the open dialog the person typed into.
-}
type Slot
    = TitleSlot
    | TextSlot
    | StatusSlot


{-| The last change sent to Notion and how it ended.
-}
type Outcome
    = Quiet
    | Working String
    | Done String
    | Failed String String




type alias Model =
    { listing : Feed.Feed (List Entry)
    , focus : Focus
    , base : Feed.Feed Base
    , rows : Feed.Feed (List Row)
    , draft : Draft
    , outcome : Outcome
    }


type Msg
    = GotListing Json.Decode.Value
    | Choose String
    | Go Focus
    | GotBase Json.Decode.Value
    | GotRows Json.Decode.Value
    | Edit Draft
    | Type Slot String
    | Confirm
    | Move String String String
    | Ran String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { listing = Feed.Waiting, focus = Home, base = Feed.Waiting, rows = Feed.Waiting, draft = Closed, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


key : String -> String
key raw =
    let
        bare =
            Maybe.withDefault "" (List.head (String.split "?" (String.replace "}}" "" (String.replace "{{" "" (String.trim raw)))))
    in
    if String.startsWith "collection://" bare then
        bare

    else
        String.replace "-" "" (Maybe.withDefault bare (List.head (List.reverse (String.split "/" bare))))


between : String -> String -> String -> String
between open close text =
    case String.split open text of
        _ :: rest ->
            if List.isEmpty rest then
                ""

            else
                Maybe.withDefault "" (List.head (String.split close (String.join open rest)))

        [] ->
            ""


attribute : String -> String -> String
attribute name tag =
    between (" " ++ name ++ "=\"") "\"" tag


plain : String -> String
plain text =
    let
        stripped =
            String.concat
                (List.indexedMap
                    (\index part ->
                        if index == 0 then
                            part

                        else
                            String.join ">" (List.drop 1 (String.split ">" part))
                    )
                    (String.split "<" text)
                )
    in
    String.trim
        (String.replace "&amp;" "&"
            (String.replace "&quot;" "\""
                (String.replace "&gt;" ">"
                    (String.replace "&lt;" "<" (String.replace "**" "" (String.replace "`" "" stripped)))
                )
            )
        )


kindOf : String -> Kind
kindOf name =
    if name == "database" || name == "data_source" then
        DatabaseKind

    else
        PageKind


titled : String -> String
titled title =
    if String.isEmpty (String.trim title) then
        "Untitled"

    else
        String.trim title


crumbs : String -> List Crumb
crumbs path =
    List.filterMap
        (\line ->
            let
                url =
                    attribute "url" line
            in
            if String.isEmpty url then
                Nothing

            else
                Just
                    { id = key url
                    , kind =
                        if String.contains "-database " line then
                            DatabaseKind

                        else
                            PageKind
                    , title = titled (plain (attribute "title" line))
                    }
        )
        (String.lines path)


base : Json.Decode.Decoder Base
base =
    Json.Decode.map2
        (\title text ->
            let
                schema =
                    Result.withDefault Json.Encode.null (Json.Decode.decodeString (Json.Decode.field "schema" Json.Decode.value) (between "<data-source-state>" "</data-source-state>" text))

                shown =
                    Result.withDefault []
                        (Json.Decode.decodeString (Json.Decode.field "displayProperties" (Json.Decode.list Json.Decode.string))
                            (String.join ">" (List.drop 1 (String.split ">" (between "<view " "</view>" text))))
                        )

                names field =
                    Json.Decode.oneOf [ Json.Decode.at [ "groups", field ] (Json.Decode.list (Json.Decode.field "name" Json.Decode.string)), Json.Decode.succeed [] ]

                column name =
                    Result.withDefault (PlainColumn name)
                        (Json.Decode.decodeValue
                            (Json.Decode.field name
                                (Json.Decode.field "type" Json.Decode.string
                                    |> Json.Decode.andThen
                                        (\kind ->
                                            case kind of
                                                "title" ->
                                                    Json.Decode.succeed (TitleColumn name)

                                                "status" ->
                                                    Json.Decode.map (StatusColumn name) (Json.Decode.map3 Groups (names "to_do") (names "in_progress") (names "complete"))

                                                "select" ->
                                                    Json.Decode.map (SelectColumn name) (Json.Decode.oneOf [ Json.Decode.field "options" (Json.Decode.list (Json.Decode.field "name" Json.Decode.string)), Json.Decode.succeed [] ])

                                                "date" ->
                                                    Json.Decode.succeed (DateColumn name)

                                                _ ->
                                                    Json.Decode.succeed (PlainColumn name)
                                        )
                                )
                            )
                            schema
                        )
            in
            { title = titled title
            , source = key (between "<data-source url=\"" "\"" text)
            , ancestors = crumbs (between "<ancestor-path>" "</ancestor-path>" text)
            , columns = List.map column shown
            }
        )
        (Json.Decode.field "title" Json.Decode.string)
        (Json.Decode.field "text" Json.Decode.string)


entries : Json.Decode.Decoder (List Entry)
entries =
    Json.Decode.field "results"
        (Json.Decode.list
            (Json.Decode.map4 (\url title kind note -> { id = key url, title = titled title, kind = kind, note = note })
                (Json.Decode.field "url" Json.Decode.string)
                (Json.Decode.oneOf [ Json.Decode.field "title" Json.Decode.string, Json.Decode.succeed "" ])
                (Json.Decode.map kindOf (Json.Decode.oneOf [ Json.Decode.field "type" Json.Decode.string, Json.Decode.succeed "page" ]))
                (Json.Decode.oneOf [ Json.Decode.field "highlight" Json.Decode.string, Json.Decode.succeed "" ])
            )
        )


rowsOf : Json.Decode.Decoder (List Row)
rowsOf =
    Json.Decode.field "results" (Json.Decode.list (Json.Decode.map2 Row (Json.Decode.map key (Json.Decode.field "url" Json.Decode.string)) Json.Decode.value))


cell : String -> Row -> String
cell name row =
    Result.withDefault ""
        (Json.Decode.decodeValue
            (Json.Decode.field name
                (Json.Decode.oneOf
                    [ Json.Decode.string
                    , Json.Decode.map String.fromInt Json.Decode.int
                    , Json.Decode.map String.fromFloat Json.Decode.float
                    , Json.Decode.succeed ""
                    ]
                )
            )
            row.cells
        )




databases : Model -> List Entry
databases model =
    List.filter (\entry -> entry.kind == DatabaseKind) (Feed.withDefault [] model.listing)


current : Model -> Maybe String
current model =
    case model.focus of
        Home ->
            Maybe.map .id (List.head (databases model))

        OnDatabase id ->
            Just id

        OnPage _ ->
            Nothing


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        (Notion.notionListRecentPagesFeed (Json.Encode.object [ ( "limit", Json.Encode.int 50 ) ]) GotListing
            :: Maybe.withDefault []
                (Maybe.map
                    (\id ->
                        Notion.notionFetchFeed (Json.Encode.object [ ( "id", Json.Encode.string id ) ]) GotBase
                            :: (case model.base of
                                    Feed.Ready known ->
                                        [ Notion.notionQueryDataSourcesFeed
                                            (Json.Encode.object
                                                [ ( "data"
                                                  , Json.Encode.object
                                                        [ ( "mode", Json.Encode.string "rows" )
                                                        , ( "data_source_url", Json.Encode.string known.source )
                                                        , ( "limit", Json.Encode.int 100 )
                                                        ]
                                                  )
                                                ]
                                            )
                                            GotRows
                                        ]

                                    _ ->
                                        []
                               )
                    )
                    (current model)
                )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotListing value ->
            ( { model | listing = Feed.decode entries value }, Cmd.none )

        Choose title ->
            Maybe.withDefault ( model, Cmd.none )
                (Maybe.map (\entry -> update (Go (OnDatabase entry.id)) model) (List.head (List.filter (\entry -> entry.title == title) (databases model))))

        Go focus ->
            ( { model | focus = focus, base = Feed.Waiting, rows = Feed.Waiting, draft = Closed }, Cmd.none )

        GotBase value ->
            ( { model | base = Feed.decode base value }, Cmd.none )

        GotRows value ->
            ( { model | rows = Feed.decode rowsOf value }, Cmd.none )

        Edit draft ->
            ( { model | draft = draft }, Cmd.none )

        Type slot typed ->
            ( { model
                | draft =
                    case ( model.draft, slot ) of
                        ( NewRow fresh, StatusSlot ) ->
                            NewRow { fresh | status = typed }

                        ( NewRow fresh, _ ) ->
                            NewRow { fresh | title = typed }

                        ( Closed, _ ) ->
                            Closed
              }
            , Cmd.none
            )

        Confirm ->
            case ( model.draft, model.base ) of
                ( NewRow fresh, Feed.Ready known ) ->
                    let
                        named pick =
                            List.head (List.filterMap pick known.columns)

                        nameColumn =
                            Maybe.withDefault "Name"
                                (named
                                    (\column ->
                                        case column of
                                            TitleColumn name ->
                                                Just name

                                            _ ->
                                                Nothing
                                    )
                                )

                        statusColumn =
                            named
                                (\column ->
                                    case column of
                                        StatusColumn name _ ->
                                            Just name

                                        SelectColumn name _ ->
                                            Just name

                                        _ ->
                                            Nothing
                                )
                    in
                    ( { model | outcome = Working "Add the row", draft = Closed }
                    , Live.attempt (Ran "Add the row")
                        (Notion.notionCreatePages
                            (Json.Encode.object
                                [ ( "parent", Json.Encode.object [ ( "data_source_id", Json.Encode.string (String.replace "collection://" "" known.source) ) ] )
                                , ( "pages"
                                  , Json.Encode.list identity
                                        [ Json.Encode.object
                                            [ ( "properties"
                                              , Json.Encode.object
                                                    (( nameColumn, Json.Encode.string (titled fresh.title) )
                                                        :: Maybe.withDefault [] (Maybe.map (\name -> [ ( name, Json.Encode.string fresh.status ) ]) statusColumn)
                                                    )
                                              )
                                            ]
                                        ]
                                  )
                                ]
                            )
                        )
                    )

                _ ->
                    ( { model | draft = Closed }, Cmd.none )

        Move id column option ->
            ( { model | outcome = Working ("Move to " ++ option) }
            , Live.attempt (Ran ("Move to " ++ option))
                (Notion.notionUpdatePage
                    (Json.Encode.object
                        [ ( "page_id", Json.Encode.string id )
                        , ( "command", Json.Encode.string "update_properties" )
                        , ( "properties", Json.Encode.object [ ( column, Json.Encode.string option ) ] )
                        ]
                    )
                )
            )

        Ran label (Ok _) ->
            ( { model | outcome = Done label }, Cmd.none )

        Ran label (Err why) ->
            ( { model | outcome = Failed label why }, Cmd.none )


shown : (a -> Widget.Widget Msg) -> Feed.Feed a -> Widget.Widget Msg
shown draw feed =
    case feed of
        Feed.Waiting ->
            Widget.skeleton 4

        Feed.Ready value ->
            draw value

        Feed.Refused error ->
            Widget.notification Widget.Error "Notion refused" (Json.Encode.encode 0 error)

        Feed.Garbled report ->
            Widget.notification Widget.Error "Unexpected answer from Notion" report


tableView : Base -> List Row -> Widget.Widget Msg
tableView known rows =
    let
        name column =
            case column of
                TitleColumn named ->
                    named

                StatusColumn named _ ->
                    named

                SelectColumn named _ ->
                    named

                DateColumn named ->
                    named

                PlainColumn named ->
                    named
    in
    if List.isEmpty rows then
        Widget.emptyState Widget.NoData "No rows yet" "Add the first row with New row." []

    else
        let
            facts row =
                List.filter (\fact -> not (String.isEmpty fact))
                    (List.filterMap
                        (\column ->
                            case column of
                                PlainColumn named ->
                                    Just (cell named row)

                                DateColumn named ->
                                    Just (cell ("date:" ++ named ++ ":start") row)

                                _ ->
                                    Nothing
                        )
                        known.columns
                    )

            own =
                List.filterMap
                    (\column ->
                        case column of
                            PlainColumn _ ->
                                Nothing

                            DateColumn _ ->
                                Nothing

                            _ ->
                                Just column
                    )
                    known.columns
        in
        Widget.table (List.map name own)
            (List.map
                (\row ->
                    List.map
                        (\column ->
                            case ( column, facts row ) of
                                ( TitleColumn _, [] ) ->
                                    cellView column row

                                ( TitleColumn _, stacked ) ->
                                    Widget.column [ cellView column row, Widget.muted (String.join " · " stacked) ]

                                _ ->
                                    cellView column row
                        )
                        own
                )
                rows
            )


cellView : Column -> Row -> Widget.Widget Msg
cellView column row =
    case column of
        TitleColumn name ->
            Widget.link (titled (cell name row)) (Go (OnPage row.id))

        StatusColumn name groups ->
            statusTag groups (cell name row)

        SelectColumn name _ ->
            if String.isEmpty (cell name row) then
                Widget.muted ""

            else
                Widget.tag Widget.CoolGray (cell name row)

        DateColumn name ->
            Widget.muted (cell ("date:" ++ name ++ ":start") row)

        PlainColumn name ->
            Widget.muted (cell name row)


statusTag : Groups -> String -> Widget.Widget Msg
statusTag groups value =
    if List.member value groups.complete then
        Widget.tag Widget.Green value

    else if List.member value groups.inProgress then
        Widget.tag Widget.Blue value

    else if String.isEmpty value then
        Widget.muted ""

    else
        Widget.tag Widget.Gray value


boardView : Base -> List Row -> Widget.Widget Msg
boardView known rows =
    let
        grouping =
            List.head
                (List.filterMap
                    (\column ->
                        case column of
                            StatusColumn name groups ->
                                Just ( name, groups.toDo ++ groups.inProgress ++ groups.complete )

                            SelectColumn name options ->
                                Just ( name, options )

                            _ ->
                                Nothing
                    )
                    known.columns
                )

        title row =
            titled
                (Maybe.withDefault ""
                    (List.head
                        (List.filterMap
                            (\column ->
                                case column of
                                    TitleColumn name ->
                                        Just (cell name row)

                                    _ ->
                                        Nothing
                            )
                            known.columns
                        )
                    )
                )

        details row =
            String.join " · "
                (List.filter (\text -> not (String.isEmpty text))
                    (List.map
                        (\column ->
                            case column of
                                SelectColumn name _ ->
                                    cell name row

                                DateColumn name ->
                                    cell ("date:" ++ name ++ ":start") row

                                PlainColumn name ->
                                    cell name row

                                _ ->
                                    ""
                        )
                        known.columns
                    )
                )
    in
    case grouping of
        Just ( column, options ) ->
            Widget.kanban
                (List.map
                    (\option ->
                        { title = option
                        , cards =
                            List.map
                                (\row ->
                                    Widget.tile
                                        [ Widget.link (title row) (Go (OnPage row.id))
                                        , Widget.muted (details row)
                                        , Widget.menu (List.map (\other -> ( "Move to " ++ other, Move row.id column other )) (List.filter (\other -> other /= option) options))
                                        ]
                                )
                                (List.filter (\row -> cell column row == option) rows)
                        }
                    )
                    options
                )

        Nothing ->
            Widget.emptyState Widget.NoData "No status column" "A board groups rows by a status or select column." []




view : Model -> Widget.Widget Msg
view model =
    let
        outcome =
            case model.outcome of
                Quiet ->
                    []

                Working label ->
                    [ Widget.loading Widget.Active (label ++ "…") ]

                Done label ->
                    [ Widget.notification Widget.Success label "Saved in Notion" ]

                Failed label why ->
                    [ Widget.notification Widget.Error (label ++ " did not happen") why ]

        heading =
            case model.base of
                Feed.Ready known ->
                    known.title

                _ ->
                    ""

        statusOptions =
            case model.base of
                Feed.Ready known ->
                    Maybe.withDefault []
                        (List.head
                            (List.filterMap
                                (\column ->
                                    case column of
                                        StatusColumn _ groups ->
                                            Just (groups.toDo ++ groups.inProgress ++ groups.complete)

                                        SelectColumn _ options ->
                                            Just options

                                        _ ->
                                            Nothing
                                )
                                known.columns
                            )
                        )

                _ ->
                    []

        dialog =
            case model.draft of
                Closed ->
                    []

                NewRow fresh ->
                    [ Widget.dialog
                        { title = "New row"
                        , open = Widget.On
                        , body =
                            Widget.column
                                [ Widget.textInput "Name" "Untitled" (Type TitleSlot)
                                , Widget.dropdown "Status" statusOptions fresh.status (Type StatusSlot)
                                ]
                        , confirm = "Add"
                        , onConfirm = Confirm
                        , onClose = Edit Closed
                        }
                    ]

        body =
            case model.focus of
                OnPage _ ->
                    Widget.column
                        [ Widget.notification Widget.Info "A row page" "Open it in the Notion screen or pin NotionPage."
                        , Widget.button "Back" (Go Home)
                        ]

                _ ->
                    shown (\known -> shown (\rows -> Widget.tabs [ ( "Table", tableView known rows ), ( "Board", boardView known rows ) ]) model.rows) model.base
    in
    Widget.card ("Notion · " ++ heading)
        (Widget.column (Widget.dropdown "Database" (List.map .title (databases model)) heading Choose :: outcome ++ dialog ++ [ body ]))
        [ Widget.tonedButton Widget.Accent "New row" (Edit (NewRow { title = "", status = "" })) ]
