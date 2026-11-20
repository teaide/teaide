module NotionPage exposing (main)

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




{-| Which page the widget shows: the most recent one, or one the person opened.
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
    , page : Feed.Feed Document
    , mode : Mode
    , draft : Draft
    , outcome : Outcome
    }


type Msg
    = GotListing Json.Decode.Value
    | Choose String
    | Go Focus
    | GotPage Json.Decode.Value
    | SetMode Mode
    | Tick Piece Widget.Switch
    | Remove Piece
    | Append String
    | Edit Draft
    | Type Slot String
    | Confirm
    | Ran String (Result String Json.Decode.Value)
    | Created (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { listing = Feed.Waiting, focus = Home, page = Feed.Waiting, mode = Reading, draft = Closed, outcome = Quiet }, Cmd.none )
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




pages : Model -> List Entry
pages model =
    List.filter (\entry -> entry.kind == PageKind) (Feed.withDefault [] model.listing)


current : Model -> Maybe String
current model =
    case model.focus of
        Home ->
            Maybe.map .id (List.head (pages model))

        OnPage id ->
            Just id

        OnDatabase _ ->
            Nothing


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        (Notion.notionListRecentPagesFeed (Json.Encode.object [ ( "limit", Json.Encode.int 25 ) ]) GotListing
            :: Maybe.withDefault [] (Maybe.map (\id -> [ Notion.notionFetchFeed (Json.Encode.object [ ( "id", Json.Encode.string id ) ]) GotPage ]) (current model))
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
            Maybe.withDefault ( model, Cmd.none ) (Maybe.map act (current model))
    in
    case msg of
        GotListing value ->
            ( { model | listing = Feed.decode entries value }, Cmd.none )

        Choose title ->
            Maybe.withDefault ( model, Cmd.none )
                (Maybe.map (\entry -> update (Go (OnPage entry.id)) model) (List.head (List.filter (\entry -> entry.title == title) (pages model))))

        Go focus ->
            ( { model | focus = focus, page = Feed.Waiting, mode = Reading, draft = Closed }, Cmd.none )

        GotPage value ->
            ( { model | page = Feed.decode document value }, Cmd.none )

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
                    onPage
                        (\id ->
                            ( { model | outcome = Working "Create the page", draft = Closed }
                            , Live.attempt Created
                                (Notion.notionCreatePages
                                    (Json.Encode.object
                                        [ ( "parent", Json.Encode.object [ ( "page_id", Json.Encode.string id ) ] )
                                        , ( "pages"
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

        Ran label (Ok _) ->
            ( { model | outcome = Done label }, Cmd.none )

        Ran label (Err why) ->
            ( { model | outcome = Failed label why }, Cmd.none )

        Created (Ok value) ->
            case Json.Decode.decodeValue (Json.Decode.field "pages" (Json.Decode.index 0 (Json.Decode.field "url" Json.Decode.string))) value of
                Ok url ->
                    let
                        ( moved, _ ) =
                            update (Go (OnPage (key url))) model
                    in
                    ( { moved | outcome = Done "Created" }, Cmd.none )

                Err _ ->
                    ( { model | outcome = Done "Created" }, Cmd.none )

        Created (Err why) ->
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
            case model.page of
                Feed.Ready page ->
                    page.title

                _ ->
                    ""

        dialog =
            case model.draft of
                Closed ->
                    []

                NewPage fresh ->
                    [ Widget.dialog
                        { title = "New subpage"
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

        body =
            case model.focus of
                OnDatabase _ ->
                    Widget.column
                        [ Widget.notification Widget.Info "A database" "Open it in the Notion screen or pin NotionDatabase."
                        , Widget.button "Back" (Go Home)
                        ]

                _ ->
                    shown
                        (\page ->
                            Widget.column
                                ([ Widget.breadcrumb
                                    (List.map
                                        (\crumb ->
                                            ( crumb.title
                                            , case crumb.kind of
                                                PageKind ->
                                                    Go (OnPage crumb.id)

                                                DatabaseKind ->
                                                    Go (OnDatabase crumb.id)
                                            )
                                        )
                                        (List.reverse page.ancestors)
                                        ++ [ ( page.title, Go model.focus ) ]
                                    )
                                 , Widget.muted ("Edited " ++ when page.edited)
                                 ]
                                    ++ (case model.mode of
                                            Reading ->
                                                reading page.pieces

                                            Editing ->
                                                editing page.pieces
                                       )
                                )
                        )
                        model.page
    in
    Widget.card ("Notion · " ++ heading)
        (Widget.column
            (Widget.dropdown "Page" (List.map .title (pages model)) heading Choose
                :: outcome
                ++ dialog
                ++ [ body ]
            )
        )
        [ Widget.button "New subpage" (Edit (NewPage { title = "", text = "" }))
        , Widget.button "Rename" (Edit (Rename ""))
        , case model.mode of
            Reading ->
                Widget.button "Edit blocks" (SetMode Editing)

            Editing ->
                Widget.button "Done editing" (SetMode Reading)
        ]
