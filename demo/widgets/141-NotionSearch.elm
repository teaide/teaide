module NotionSearch exposing (main)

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




type alias Preview =
    { title : String, ancestors : List Crumb, lines : List String, edited : String }


{-| Which result the preview shows.
-}
type Focus
    = Unpicked
    | Picked String


type alias Model =
    { query : String, listing : Feed.Feed (List Entry), focus : Focus, preview : Feed.Feed Preview }


type Msg
    = Search String
    | GotListing Json.Decode.Value
    | Pick String
    | GotPreview Json.Decode.Value


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { query = "", listing = Feed.Waiting, focus = Unpicked, preview = Feed.Waiting }, Cmd.none )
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




subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        ((if String.isEmpty (String.trim model.query) then
            Notion.notionListRecentPagesFeed (Json.Encode.object [ ( "limit", Json.Encode.int 25 ) ]) GotListing

          else
            Notion.notionSearchFeed (Json.Encode.object [ ( "query", Json.Encode.string model.query ), ( "page_size", Json.Encode.int 25 ) ]) GotListing
         )
            :: (case model.focus of
                    Picked id ->
                        [ Notion.notionFetchFeed (Json.Encode.object [ ( "id", Json.Encode.string id ) ]) GotPreview ]

                    Unpicked ->
                        []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Search query ->
            ( { model | query = query }, Cmd.none )

        GotListing value ->
            ( { model | listing = Feed.decode entries value }, Cmd.none )

        Pick tagged ->
            ( { model | focus = Picked (Maybe.withDefault tagged (List.head (List.reverse (String.split ":" tagged)))), preview = Feed.Waiting }, Cmd.none )

        GotPreview value ->
            ( { model
                | preview =
                    Feed.decode
                        (Json.Decode.map3
                            (\title text edited ->
                                { title = titled title
                                , ancestors = crumbs (between "<ancestor-path>" "</ancestor-path>" text)
                                , lines =
                                    List.take 8
                                        (List.filter (\line -> not (String.isEmpty line))
                                            (List.map plain
                                                (String.lines
                                                    (if String.contains "<content>" text then
                                                        between "<content>" "</content>" text

                                                     else
                                                        String.join " · " (List.map (\line -> String.dropLeft (String.length "The title of this ") line) (List.filter (String.startsWith "The title of this ") (String.lines text)))
                                                    )
                                                )
                                            )
                                        )
                                , edited = edited
                                }
                            )
                            (Json.Decode.field "title" Json.Decode.string)
                            (Json.Decode.field "text" Json.Decode.string)
                            (Json.Decode.oneOf [ Json.Decode.field "page_last_edited_at" Json.Decode.string, Json.Decode.succeed "" ])
                        )
                        value
              }
            , Cmd.none
            )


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




view : Model -> Widget.Widget Msg
view model =
    let
        tagged entry =
            case entry.kind of
                PageKind ->
                    "page:" ++ entry.id

                DatabaseKind ->
                    "database:" ++ entry.id

        icon entry =
            case entry.kind of
                PageKind ->
                    Widget.DocumentIcon

                DatabaseKind ->
                    Widget.ChartIcon
    in
    Widget.card "Notion search"
        (Widget.column
            [ Widget.search "Search Notion" Search
            , shown
                (\listed ->
                    if List.isEmpty listed then
                        Widget.emptyState Widget.NotFound "Nothing found" "Try other words." []

                    else if String.isEmpty (String.trim model.query) then
                        Widget.tree "Recent" (List.map (\entry -> Widget.iconBranch (icon entry) Widget.Collapsed (tagged entry) entry.title []) listed) Pick

                    else
                        Widget.structuredList [ "Result", "Where it matches" ]
                            (List.map (\entry -> [ Widget.line [ Widget.icon (icon entry), Widget.link entry.title (Pick (tagged entry)) ], Widget.muted (plain entry.note) ]) listed)
                )
                model.listing
            , case model.focus of
                Unpicked ->
                    Widget.none

                Picked _ ->
                    shown
                        (\preview ->
                            Widget.tile
                                ([ Widget.label preview.title
                                 , Widget.muted (String.join " / " (List.map .title (List.reverse preview.ancestors)) ++ "  ·  " ++ when preview.edited)
                                 ]
                                    ++ List.map Widget.text preview.lines
                                )
                        )
                        model.preview
            ]
        )
        []
