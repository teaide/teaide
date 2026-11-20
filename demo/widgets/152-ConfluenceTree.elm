module ConfluenceTree exposing (main)

import Confluence
import Feed
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Space =
    { id : String, name : String, home : Maybe String }


type alias Leaf =
    { id : String, title : String, parent : Maybe String }


type alias Page =
    { title : String, author : String, body : String }


type alias Model =
    { sites : List String, spaces : List Space, leaves : Feed.Feed (List Leaf), picked : Maybe String, page : Feed.Feed Page }


type Msg
    = GotSites Json.Decode.Value
    | GotSpaces Json.Decode.Value
    | GotLeaves Json.Decode.Value
    | GotPage Json.Decode.Value
    | Open String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { sites = [], spaces = [], leaves = Feed.Waiting, picked = Nothing, page = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                let
                    with cloud pairs =
                        Json.Encode.object (( "cloudId", Json.Encode.string cloud ) :: pairs)
                in
                Sub.batch
                    (Confluence.getAccessibleAtlassianResourcesFeed (Json.Encode.object []) GotSites
                        :: List.concatMap
                            (\cloud ->
                                Confluence.listConfluenceSpacesFeed (with cloud []) GotSpaces
                                    :: List.concatMap
                                        (\space ->
                                            Confluence.listConfluenceContentFeed (with cloud [ ( "spaceId", Json.Encode.string space.id ), ( "contentType", Json.Encode.string "page" ) ]) GotLeaves
                                                :: List.map (\id -> Confluence.getConfluenceContentFeed (with cloud [ ( "contentId", Json.Encode.string id ) ]) GotPage)
                                                    (List.take 1 (List.filterMap identity [ model.picked, space.home ]))
                                        )
                                        (List.take 1 model.spaces)
                            )
                            model.sites
                    )
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        text name =
            Json.Decode.field name Json.Decode.string

        optional name =
            Json.Decode.oneOf [ Json.Decode.field name (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ]
    in
    case msg of
        GotSites value ->
            ( { model | sites = List.take 1 (Result.withDefault [] (Json.Decode.decodeValue (Json.Decode.list (text "id")) value)) }, Cmd.none )

        GotSpaces value ->
            ( { model
                | spaces =
                    Result.withDefault model.spaces
                        (Json.Decode.decodeValue (Json.Decode.field "results" (Json.Decode.list (Json.Decode.map3 Space (text "id") (text "name") (optional "homepageId")))) value)
              }
            , Cmd.none
            )

        GotLeaves value ->
            ( { model | leaves = Feed.decode (Json.Decode.field "results" (Json.Decode.list (Json.Decode.map3 Leaf (text "id") (text "title") (optional "parentId")))) value }
            , Cmd.none
            )

        GotPage value ->
            ( { model
                | page =
                    Feed.decode
                        (Json.Decode.map3 Page
                            (text "title")
                            (Json.Decode.oneOf [ Json.Decode.at [ "author", "displayName" ] Json.Decode.string, Json.Decode.succeed "" ])
                            (Json.Decode.oneOf [ text "body", Json.Decode.succeed "" ])
                        )
                        value
              }
            , Cmd.none
            )

        Open id ->
            ( { model | picked = Just id, page = Feed.Waiting }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        branches leaves parent =
            List.map (\leaf -> Widget.iconBranch Widget.DocumentIcon Widget.Expanded leaf.id leaf.title (branches leaves (Just leaf.id))) (List.filter (\leaf -> leaf.parent == parent) leaves)
    in
    Widget.panel ("Confluence pages" ++ Maybe.withDefault "" (Maybe.map (\space -> " · " ++ space.name) (List.head model.spaces)))
        [ case model.leaves of
            Feed.Waiting ->
                Widget.skeleton 5

            Feed.Ready leaves ->
                Widget.masterDetail (Widget.tree "Pages" (branches leaves Nothing) Open)
                    (case model.page of
                        Feed.Ready page ->
                            Widget.column (Widget.heading page.title :: Widget.muted page.author :: List.map Widget.text (String.lines page.body))

                        _ ->
                            Widget.skeleton 4
                    )

            Feed.Refused error ->
                Widget.notification Widget.Error "Confluence refused" (Json.Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "Confluence answered something unexpected" report
        ]
