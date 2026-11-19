module NotionApp exposing (main)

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


{-| One block of a page, as Notion-flavored Markdown has it.
-}
type Block
    = Heading Int String
    | Paragraph String
    | Bullet String
    | Numbered String
    | Todo Widget.Switch String
    | Quote String
    | Callout String
    | Code String
    | Table (List (List String))
    | Child Kind String String
    | Divider


{-| Whether a block can be retyped: a single-line block keeps its Markdown marker.
-}
type Editable
    = Fixed
    | Marked String


type alias Piece =
    { block : Block, source : String, editable : Editable }


type alias Crumb =
    { id : String, kind : Kind, title : String }


type alias Document =
    { title : String, ancestors : List Crumb, properties : List ( String, String ), pieces : List Piece, edited : String }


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


{-| Whether a discussion still waits for an answer.
-}
type Resolution
    = Open
    | Resolved


type alias Remark =
    { author : String, created : String, text : String }


type alias Thread =
    { id : String, anchor : String, state : Resolution, remarks : List Remark }


{-| What the main area shows.
-}
type Focus
    = Home
    | OnPage String
    | OnDatabase String


{-| Whether the page's blocks are read or edited one by one.
-}
type Mode
    = Reading
    | Editing


{-| The dialog that is open and what has been typed into it.
-}
type Draft
    = Closed
    | NewPage { title : String, text : String }
    | Rename String
    | Retype Piece String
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
    { query : String
    , listing : Feed.Feed (List Entry)
    , focus : Focus
    , page : Feed.Feed Document
    , threads : Feed.Feed (List Thread)
    , base : Feed.Feed Base
    , rows : Feed.Feed (List Row)
    , mode : Mode
    , draft : Draft
    , outcome : Outcome
    }


type Msg
    = Search String
    | GotListing Json.Decode.Value
    | Pick String
    | Go Focus
    | GotPage Json.Decode.Value
    | GotThreads Json.Decode.Value
    | GotBase Json.Decode.Value
    | GotRows Json.Decode.Value
    | SetMode Mode
    | Tick Piece Widget.Switch
    | Remove Piece
    | Append String
    | Edit Draft
    | Type Slot String
    | Confirm
    | Comment String
    | Reply String String
    | Settle String Resolution
    | Move String String String
    | Ran String (Result String Json.Decode.Value)
    | Created Kind (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { query = ""
              , listing = Feed.Waiting
              , focus = Home
              , page = Feed.Waiting
              , threads = Feed.Waiting
              , base = Feed.Waiting
              , rows = Feed.Waiting
              , mode = Reading
              , draft = Closed
              , outcome = Quiet
              }
            , Cmd.none
            )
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


when : String -> String
when iso =
    if String.length iso >= 16 then
        String.left 10 iso ++ " " ++ String.slice 11 16 iso

    else
        iso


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


pairs : String -> List ( String, String )
pairs json =
    let
        walk parts =
            case parts of
                name :: glue :: rest ->
                    if String.trim glue == ":" then
                        case rest of
                            value :: more ->
                                ( name, value ) :: walk (List.drop 1 more)

                            [] ->
                                [ ( name, "" ) ]

                    else
                        ( name, String.trim (String.replace "}" "" (String.replace "," "" (String.replace ":" "" glue))) ) :: walk rest

                _ ->
                    []
    in
    walk (List.drop 1 (String.split "\"" (String.trim json)))


parse : List String -> List Piece
parse lines =
    case lines of
        [] ->
            []

        line :: rest ->
            let
                trimmed =
                    String.trim line

                indent =
                    String.left (String.length line - String.length (String.trimLeft line)) line

                upTo closing remaining =
                    let
                        inside =
                            List.foldl
                                (\next found ->
                                    case found of
                                        ( collected, Nothing ) ->
                                            if String.contains closing next then
                                                ( collected, Just next )

                                            else
                                                ( collected ++ [ next ], Nothing )

                                        _ ->
                                            found
                                )
                                ( [], Nothing )
                                remaining
                    in
                    case inside of
                        ( collected, Just last ) ->
                            { inside = collected, closing = last, after = List.drop (List.length collected + 1) remaining }

                        ( collected, Nothing ) ->
                            { inside = collected, closing = "", after = [] }

                single block marker =
                    { block = block, source = line, editable = Marked (indent ++ marker) } :: parse rest

                tagged name build =
                    if String.contains ("</" ++ name ++ ">") trimmed || String.endsWith "/>" trimmed then
                        build trimmed line :: parse rest

                    else
                        let
                            span =
                                upTo ("</" ++ name ++ ">") rest

                            whole =
                                String.join "\n" ((line :: span.inside) ++ [ span.closing ])
                        in
                        build whole whole :: parse span.after
            in
            if String.startsWith "```" trimmed then
                let
                    span =
                        upTo "```" rest
                in
                { block = Code (String.join "\n" span.inside), source = String.join "\n" ((line :: span.inside) ++ [ span.closing ]), editable = Fixed } :: parse span.after

            else if String.startsWith "<callout" trimmed then
                tagged "callout" (\whole source -> { block = Callout (plain whole), source = source, editable = Fixed })

            else if String.startsWith "<page" trimmed then
                tagged "page" (\whole source -> { block = Child PageKind (key (attribute "url" whole)) (titled (plain whole)), source = source, editable = Fixed })

            else if String.startsWith "<database" trimmed then
                tagged "database" (\whole source -> { block = Child DatabaseKind (key (attribute "url" whole)) (titled (plain whole)), source = source, editable = Fixed })

            else if String.startsWith "<table" trimmed then
                tagged "table"
                    (\whole source ->
                        { block =
                            Table
                                (List.filter (\cells -> not (List.isEmpty cells))
                                    (List.map
                                        (\chunk -> List.map plain (List.filter (\cell -> String.contains "<t" cell) (String.split "</td>" (String.replace "</th>" "</td>" chunk))))
                                        (String.split "</tr>" whole)
                                    )
                                )
                        , source = source
                        , editable = Fixed
                        }
                    )

            else if String.startsWith "|" trimmed then
                let
                    leading remaining =
                        case remaining of
                            next :: more ->
                                if String.startsWith "|" (String.trim next) then
                                    1 + leading more

                                else
                                    0

                            [] ->
                                0

                    run =
                        leading rest

                    lines_ =
                        line :: List.take run rest

                    rows =
                        List.map (\next -> List.map String.trim (List.drop 1 (List.reverse (List.drop 1 (List.reverse (String.split "|" (String.trim next))))))) lines_
                in
                { block = Table (List.filter (\cells -> not (List.all (\text -> String.startsWith "---" text) cells)) rows)
                , source = String.join "\n" lines_
                , editable = Fixed
                }
                    :: parse (List.drop run rest)

            else if String.isEmpty trimmed || (String.startsWith "<" trimmed && String.isEmpty (plain trimmed)) then
                parse rest

            else if trimmed == "---" then
                { block = Divider, source = line, editable = Fixed } :: parse rest

            else if String.startsWith "### " trimmed then
                single (Heading 3 (plain (String.dropLeft 4 trimmed))) "### "

            else if String.startsWith "## " trimmed then
                single (Heading 2 (plain (String.dropLeft 3 trimmed))) "## "

            else if String.startsWith "# " trimmed then
                single (Heading 1 (plain (String.dropLeft 2 trimmed))) "# "

            else if String.startsWith "- [ ] " trimmed then
                single (Todo Widget.Off (plain (String.dropLeft 6 trimmed))) "- [ ] "

            else if String.startsWith "- [x] " trimmed then
                single (Todo Widget.On (plain (String.dropLeft 6 trimmed))) "- [x] "

            else if String.startsWith "- " trimmed || String.startsWith "* " trimmed then
                single (Bullet (plain (String.dropLeft 2 trimmed))) (String.left 2 trimmed)

            else if String.startsWith "> " trimmed then
                single (Quote (plain (String.dropLeft 2 trimmed))) "> "

            else
                case String.split ". " trimmed of
                    first :: more ->
                        if String.toInt first /= Nothing && not (List.isEmpty more) then
                            single (Numbered (plain (String.join ". " more))) (first ++ ". ")

                        else
                            single (Paragraph (plain trimmed)) ""

                    [] ->
                        single (Paragraph (plain trimmed)) ""


document : Json.Decode.Decoder Document
document =
    Json.Decode.map3
        (\title text edited ->
            { title = titled title
            , ancestors = crumbs (between "<ancestor-path>" "</ancestor-path>" text)
            , properties = pairs (between "<properties>" "</properties>" text)
            , pieces = parse (String.lines (between "<content>" "</content>" text))
            , edited = edited
            }
        )
        (Json.Decode.field "title" Json.Decode.string)
        (Json.Decode.field "text" Json.Decode.string)
        (Json.Decode.oneOf [ Json.Decode.field "page_last_edited_at" Json.Decode.string, Json.Decode.succeed "" ])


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


threads : Json.Decode.Value -> Feed.Feed (List Thread)
threads value =
    let
        xml =
            String.replace "\\\\" "\\" (String.replace "\\\"" "\"" (String.replace "\\n" "\n" (Json.Encode.encode 0 value)))

        remark chunk =
            { author = titled (plain (attribute "author" (" " ++ chunk)))
            , created = attribute "created" (" " ++ chunk)
            , text = plain (between ">" "</comment>" chunk)
            }

        thread chunk =
            { id = attribute "id" (" " ++ chunk)
            , anchor = plain (between "<context>" "</context>" chunk)
            , state =
                if attribute "resolved" (" " ++ chunk) == "true" then
                    Resolved

                else
                    Open
            , remarks = List.map remark (List.drop 1 (String.split "<comment " chunk))
            }
    in
    case Json.Decode.decodeValue (Json.Decode.field "error" Json.Decode.value) value of
        Ok error ->
            Feed.Refused error

        Err _ ->
            Feed.Ready (List.map thread (List.drop 1 (String.split "<discussion " xml)))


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


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        ((if String.isEmpty (String.trim model.query) then
            Notion.notionListRecentPagesFeed (Json.Encode.object [ ( "limit", Json.Encode.int 25 ) ]) GotListing

          else
            Notion.notionSearchFeed (Json.Encode.object [ ( "query", Json.Encode.string model.query ), ( "page_size", Json.Encode.int 25 ) ]) GotListing
         )
            :: (case model.focus of
                    Home ->
                        []

                    OnPage id ->
                        [ Notion.notionFetchFeed (Json.Encode.object [ ( "id", Json.Encode.string id ) ]) GotPage
                        , Notion.notionGetCommentsFeed (Json.Encode.object [ ( "page_id", Json.Encode.string id ), ( "include_resolved", Json.Encode.bool True ) ]) GotThreads
                        ]

                    OnDatabase id ->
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
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        run label task =
            ( { model | outcome = Working label, draft = Closed }, Live.attempt (Ran label) task )

        updatePage id command fields =
            Notion.notionUpdatePage (Json.Encode.object ([ ( "page_id", Json.Encode.string id ), ( "command", Json.Encode.string command ) ] ++ fields))

        replace id old new =
            updatePage id "update_content" [ ( "content_updates", Json.Encode.list identity [ Json.Encode.object [ ( "old_str", Json.Encode.string old ), ( "new_str", Json.Encode.string new ) ] ] ) ]

        onPage act =
            case model.focus of
                OnPage id ->
                    act id

                _ ->
                    ( model, Cmd.none )
    in
    case msg of
        Search query ->
            ( { model | query = query }, Cmd.none )

        GotListing value ->
            ( { model | listing = Feed.decode entries value }, Cmd.none )

        Pick tagged ->
            case String.split ":" tagged of
                [ "database", id ] ->
                    update (Go (OnDatabase id)) model

                [ _, id ] ->
                    update (Go (OnPage id)) model

                _ ->
                    ( model, Cmd.none )

        Go focus ->
            ( { model | focus = focus, page = Feed.Waiting, threads = Feed.Waiting, base = Feed.Waiting, rows = Feed.Waiting, mode = Reading, draft = Closed }, Cmd.none )

        GotPage value ->
            ( { model | page = Feed.decode document value }, Cmd.none )

        GotThreads value ->
            ( { model | threads = threads value }, Cmd.none )

        GotBase value ->
            ( { model | base = Feed.decode base value }, Cmd.none )

        GotRows value ->
            ( { model | rows = Feed.decode rowsOf value }, Cmd.none )

        SetMode mode ->
            ( { model | mode = mode }, Cmd.none )

        Tick piece state ->
            onPage
                (\id ->
                    run "Update the to-do"
                        (replace id
                            piece.source
                            (case state of
                                Widget.On ->
                                    String.replace "- [ ] " "- [x] " piece.source

                                Widget.Off ->
                                    String.replace "- [x] " "- [ ] " piece.source
                            )
                        )
                )

        Remove piece ->
            onPage (\id -> run "Delete the block" (replace id piece.source ""))

        Append text ->
            onPage
                (\id ->
                    if String.isEmpty (String.trim text) then
                        ( model, Cmd.none )

                    else
                        run "Add a block" (updatePage id "insert_content" [ ( "content", Json.Encode.string text ), ( "position", Json.Encode.object [ ( "type", Json.Encode.string "end" ) ] ) ])
                )

        Edit draft ->
            ( { model | draft = draft }, Cmd.none )

        Type slot typed ->
            ( { model
                | draft =
                    case ( model.draft, slot ) of
                        ( NewPage fresh, TitleSlot ) ->
                            NewPage { fresh | title = typed }

                        ( NewPage fresh, _ ) ->
                            NewPage { fresh | text = typed }

                        ( Rename _, _ ) ->
                            Rename typed

                        ( Retype piece _, _ ) ->
                            Retype piece typed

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
            case model.draft of
                Closed ->
                    ( model, Cmd.none )

                NewPage fresh ->
                    ( { model | outcome = Working "Create the page", draft = Closed }
                    , Live.attempt (Created PageKind)
                        (Notion.notionCreatePages
                            (Json.Encode.object
                                ((case model.focus of
                                    OnPage id ->
                                        [ ( "parent", Json.Encode.object [ ( "page_id", Json.Encode.string id ) ] ) ]

                                    _ ->
                                        []
                                 )
                                    ++ [ ( "pages"
                                         , Json.Encode.list identity
                                            [ Json.Encode.object
                                                [ ( "properties", Json.Encode.object [ ( "title", Json.Encode.string (titled fresh.title) ) ] )
                                                , ( "content", Json.Encode.string fresh.text )
                                                ]
                                            ]
                                         )
                                       ]
                                )
                            )
                        )
                    )

                Rename title ->
                    onPage
                        (\id ->
                            let
                                field =
                                    case model.page of
                                        Feed.Ready known ->
                                            Maybe.withDefault "title" (Maybe.map Tuple.first (List.head (List.filter (\( _, value ) -> titled value == known.title) known.properties)))

                                        _ ->
                                            "title"
                            in
                            run "Rename the page" (updatePage id "update_properties" [ ( "properties", Json.Encode.object [ ( field, Json.Encode.string (titled title) ) ] ) ])
                        )

                Retype piece text ->
                    case piece.editable of
                        Marked marker ->
                            onPage (\id -> run "Edit the block" (replace id piece.source (marker ++ text)))

                        Fixed ->
                            ( { model | draft = Closed }, Cmd.none )

                NewRow fresh ->
                    case model.base of
                        Feed.Ready known ->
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
                            , Live.attempt (Created PageKind)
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

        Comment text ->
            onPage
                (\id ->
                    if String.isEmpty (String.trim text) then
                        ( model, Cmd.none )

                    else
                        run "Comment" (Notion.notionCreateComment (Json.Encode.object [ ( "page_id", Json.Encode.string id ), ( "markdown", Json.Encode.string text ) ]))
                )

        Reply discussion text ->
            onPage
                (\id ->
                    if String.isEmpty (String.trim text) then
                        ( model, Cmd.none )

                    else
                        run "Reply"
                            (Notion.notionCreateComment
                                (Json.Encode.object [ ( "page_id", Json.Encode.string id ), ( "discussion_id", Json.Encode.string discussion ), ( "markdown", Json.Encode.string text ) ])
                            )
                )

        Settle discussion state ->
            run
                (case state of
                    Resolved ->
                        "Resolve the discussion"

                    Open ->
                        "Reopen the discussion"
                )
                (Notion.notionSetDiscussionResolved
                    (Json.Encode.object
                        [ ( "discussion_id", Json.Encode.string discussion )
                        , ( "resolved", Json.Encode.bool (state == Resolved) )
                        ]
                    )
                )

        Move id column option ->
            run ("Move to " ++ option) (updatePage id "update_properties" [ ( "properties", Json.Encode.object [ ( column, Json.Encode.string option ) ] ) ])

        Ran label (Ok _) ->
            ( { model | outcome = Done label }, Cmd.none )

        Ran label (Err why) ->
            ( { model | outcome = Failed label why }, Cmd.none )

        Created _ (Ok value) ->
            case Json.Decode.decodeValue (Json.Decode.field "pages" (Json.Decode.index 0 (Json.Decode.field "url" Json.Decode.string))) value of
                Ok url ->
                    let
                        ( moved, _ ) =
                            update (Go (OnPage (key url))) model
                    in
                    ( { moved | outcome = Done "Created" }, Cmd.none )

                Err _ ->
                    ( { model | outcome = Done "Created" }, Cmd.none )

        Created _ (Err why) ->
            ( { model | outcome = Failed "Create" why }, Cmd.none )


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


blockView : Piece -> Widget.Widget Msg
blockView piece =
    case piece.block of
        Heading level text ->
            if level <= 2 then
                Widget.heading text

            else
                Widget.label text

        Paragraph text ->
            Widget.text text

        Bullet text ->
            Widget.bullets [ Widget.text text ]

        Numbered text ->
            Widget.numbered [ Widget.text text ]

        Todo state text ->
            Widget.checkbox text state (Tick piece)

        Quote text ->
            Widget.toned Widget.Muted text

        Callout text ->
            Widget.notification Widget.Info "" text

        Code text ->
            Widget.code text

        Table rows ->
            case rows of
                header :: body ->
                    Widget.table header (List.map (List.map Widget.text) body)

                [] ->
                    Widget.none

        Child PageKind id title ->
            Widget.line [ Widget.icon Widget.DocumentIcon, Widget.link title (Go (OnPage id)) ]

        Child DatabaseKind id title ->
            Widget.line [ Widget.icon Widget.ChartIcon, Widget.link title (Go (OnDatabase id)) ]

        Divider ->
            Widget.none


reading : List Piece -> List (Widget.Widget Msg)
reading pieces =
    let
        grouped =
            List.foldr
                (\piece groups ->
                    case ( piece.block, groups ) of
                        ( Bullet text, ( "bullet", items ) :: rest ) ->
                            ( "bullet", Widget.text text :: items ) :: rest

                        ( Bullet text, _ ) ->
                            ( "bullet", [ Widget.text text ] ) :: groups

                        ( Numbered text, ( "numbered", items ) :: rest ) ->
                            ( "numbered", Widget.text text :: items ) :: rest

                        ( Numbered text, _ ) ->
                            ( "numbered", [ Widget.text text ] ) :: groups

                        _ ->
                            ( "block", [ blockView piece ] ) :: groups
                )
                []
                pieces
    in
    List.concatMap
        (\( kind, items ) ->
            case kind of
                "bullet" ->
                    [ Widget.bullets items ]

                "numbered" ->
                    [ Widget.numbered items ]

                _ ->
                    items
        )
        grouped


editing : List Piece -> List (Widget.Widget Msg)
editing pieces =
    List.map
        (\piece ->
            Widget.line
                [ blockView piece
                , Widget.menu
                    ((case piece.editable of
                        Marked _ ->
                            [ ( "Edit", Edit (Retype piece "") ) ]

                        Fixed ->
                            []
                     )
                        ++ [ ( "Delete", Remove piece ) ]
                    )
                ]
        )
        pieces
        ++ [ Widget.textArea "Add a block: Markdown, ⌘↵ to add" Append ]


threadsView : List Thread -> Widget.Widget Msg
threadsView all =
    let
        tile thread =
            Widget.tile
                ((if String.isEmpty thread.anchor then
                    [ Widget.label "On the page" ]

                  else
                    [ Widget.toned Widget.Muted ("“" ++ thread.anchor ++ "”") ]
                 )
                    ++ [ Widget.feed (List.map (\remark -> { title = remark.author, text = remark.text, meta = when remark.created }) thread.remarks) ]
                    ++ (case thread.state of
                            Open ->
                                [ Widget.field "Reply" (Reply thread.id), Widget.tonedButton Widget.Muted "Resolve" (Settle thread.id Resolved) ]

                            Resolved ->
                                [ Widget.tonedButton Widget.Muted "Reopen" (Settle thread.id Open) ]
                       )
                )

        ( open, resolved ) =
            List.partition (\thread -> thread.state == Open) all
    in
    Widget.column
        (List.map tile open
            ++ [ Widget.field "Add a comment" Comment ]
            ++ (if List.isEmpty resolved then
                    []

                else
                    [ Widget.details ("Resolved (" ++ String.fromInt (List.length resolved) ++ ")") (Widget.column (List.map tile resolved)) ]
               )
        )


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
        Widget.table (List.map name known.columns) (List.map (\row -> List.map (\column -> cellView column row) known.columns) rows)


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
        tagged entry =
            case entry.kind of
                PageKind ->
                    "page:" ++ entry.id

                DatabaseKind ->
                    "database:" ++ entry.id

        focusedId =
            case model.focus of
                Home ->
                    ""

                OnPage id ->
                    id

                OnDatabase id ->
                    id

        branchOf entry below =
            Widget.iconBranch
                (case entry.kind of
                    PageKind ->
                        Widget.DocumentIcon

                    DatabaseKind ->
                        Widget.ChartIcon
                )
                (if List.isEmpty below then
                    Widget.Collapsed

                 else
                    Widget.Expanded
                )
                (tagged entry)
                entry.title
                below

        children =
            case ( model.focus, model.page ) of
                ( OnPage _, Feed.Ready known ) ->
                    List.filterMap
                        (\piece ->
                            case piece.block of
                                Child kind id title ->
                                    Just (branchOf { id = id, title = title, kind = kind, note = "" } [])

                                _ ->
                                    Nothing
                        )
                        known.pieces

                _ ->
                    []

        sidebar =
            Widget.column
                [ Widget.search "Search pages" Search
                , shown
                    (\listed ->
                        let
                            known =
                                List.any (\entry -> entry.id == focusedId) listed

                            focusedTitle =
                                case ( model.page, model.base ) of
                                    ( Feed.Ready page, _ ) ->
                                        page.title

                                    ( _, Feed.Ready database ) ->
                                        database.title

                                    _ ->
                                        "…"

                            extra =
                                case model.focus of
                                    OnPage id ->
                                        if known then
                                            []

                                        else
                                            [ branchOf { id = id, title = focusedTitle, kind = PageKind, note = "" } children ]

                                    OnDatabase id ->
                                        if known then
                                            []

                                        else
                                            [ branchOf { id = id, title = focusedTitle, kind = DatabaseKind, note = "" } [] ]

                                    Home ->
                                        []
                        in
                        if List.isEmpty listed && List.isEmpty extra then
                            Widget.emptyState Widget.NotFound "Nothing found" "Try other words." []

                        else
                            Widget.tree
                                (if String.isEmpty (String.trim model.query) then
                                    "Recent"

                                 else
                                    "Results"
                                )
                                (extra
                                    ++ List.map
                                        (\entry ->
                                            branchOf entry
                                                (if entry.id == focusedId then
                                                    children

                                                 else
                                                    []
                                                )
                                        )
                                        listed
                                )
                                Pick
                    )
                    model.listing
                ]

        trail ancestors current =
            Widget.breadcrumb
                (( "Workspace", Go Home )
                    :: List.map
                        (\crumb ->
                            ( crumb.title
                            , case crumb.kind of
                                PageKind ->
                                    Go (OnPage crumb.id)

                                DatabaseKind ->
                                    Go (OnDatabase crumb.id)
                            )
                        )
                        (List.reverse ancestors)
                    ++ [ ( current, Go model.focus ) ]
                )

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

        main_ =
            case model.focus of
                Home ->
                    shown
                        (\listed ->
                            Widget.grid
                                (List.map
                                    (\entry ->
                                        ( 4
                                        , Widget.clickableTile
                                            (case entry.kind of
                                                PageKind ->
                                                    Go (OnPage entry.id)

                                                DatabaseKind ->
                                                    Go (OnDatabase entry.id)
                                            )
                                            [ Widget.icon
                                                (case entry.kind of
                                                    PageKind ->
                                                        Widget.DocumentIcon

                                                    DatabaseKind ->
                                                        Widget.ChartIcon
                                                )
                                            , Widget.label entry.title
                                            , Widget.muted entry.note
                                            ]
                                        )
                                    )
                                    listed
                                )
                        )
                        model.listing

                OnPage _ ->
                    shown
                        (\page ->
                            Widget.column
                                ([ trail page.ancestors page.title ]
                                    ++ (if List.isEmpty page.properties || page.properties == [ ( "title", page.title ) ] then
                                            []

                                        else
                                            [ Widget.keyValue (List.filter (\( name, _ ) -> name /= "title") page.properties) ]
                                       )
                                    ++ (case model.mode of
                                            Reading ->
                                                reading page.pieces

                                            Editing ->
                                                editing page.pieces
                                       )
                                    ++ [ Widget.heading "Comments", shown threadsView model.threads ]
                                )
                        )
                        model.page

                OnDatabase _ ->
                    shown
                        (\known ->
                            Widget.column
                                [ trail known.ancestors known.title
                                , shown (\rows -> Widget.tabs [ ( "Table", tableView known rows ), ( "Board", boardView known rows ) ]) model.rows
                                ]
                        )
                        model.base

        ( heading, subtitle ) =
            case ( model.focus, model.page, model.base ) of
                ( OnPage _, Feed.Ready page, _ ) ->
                    ( page.title, "Edited " ++ when page.edited )

                ( OnDatabase _, _, Feed.Ready known ) ->
                    ( known.title, "Database · " ++ known.source )

                ( Home, _, _ ) ->
                    ( "Notion", "Recent pages and databases" )

                _ ->
                    ( "Notion", "" )

        actions =
            case model.focus of
                Home ->
                    [ Widget.tonedButton Widget.Accent "New page" (Edit (NewPage { title = "", text = "" })) ]

                OnPage _ ->
                    [ Widget.tonedButton Widget.Accent "New subpage" (Edit (NewPage { title = "", text = "" }))
                    , Widget.button "Rename" (Edit (Rename ""))
                    , case model.mode of
                        Reading ->
                            Widget.button "Edit blocks" (SetMode Editing)

                        Editing ->
                            Widget.button "Done editing" (SetMode Reading)
                    ]

                OnDatabase _ ->
                    [ Widget.tonedButton Widget.Accent "New row" (Edit (NewRow { title = "", status = "" })) ]

        statusOptions =
            case model.base of
                Feed.Ready known ->
                    Maybe.withDefault [] (List.head (List.filterMap
                        (\column ->
                            case column of
                                StatusColumn _ groups ->
                                    Just (groups.toDo ++ groups.inProgress ++ groups.complete)

                                SelectColumn _ options ->
                                    Just options

                                _ ->
                                    Nothing
                        )
                        known.columns))

                _ ->
                    []

        dialog =
            case model.draft of
                Closed ->
                    []

                NewPage fresh ->
                    [ Widget.dialog
                        { title = "New page"
                        , open = Widget.On
                        , body =
                            Widget.column
                                [ Widget.textInput "Title" "Untitled" (Type TitleSlot)
                                , Widget.textInput "First paragraph" "Optional" (Type TextSlot)
                                ]
                        , confirm = "Create"
                        , onConfirm = Confirm
                        , onClose = Edit Closed
                        }
                    ]

                Rename _ ->
                    [ Widget.dialog
                        { title = "Rename the page"
                        , open = Widget.On
                        , body = Widget.textInput "Title" heading (Type TitleSlot)
                        , confirm = "Rename"
                        , onConfirm = Confirm
                        , onClose = Edit Closed
                        }
                    ]

                Retype piece _ ->
                    [ Widget.dialog
                        { title = "Edit the block"
                        , open = Widget.On
                        , body = Widget.textInput "Text" (plain piece.source) (Type TextSlot)
                        , confirm = "Save"
                        , onConfirm = Confirm
                        , onClose = Edit Closed
                        }
                    ]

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
    in
    Widget.screen "Notion"
        (Widget.page
            { title = heading
            , subtitle = subtitle
            , actions = actions
            , body = Widget.column (outcome ++ dialog ++ [ Widget.masterDetail sidebar main_ ])
            }
        )
