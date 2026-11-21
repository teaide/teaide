module ConfluenceSearch exposing (main)

import Confluence
import Feed
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Hit =
    { title : String, space : String, excerpt : String, modified : String }


type alias Model =
    { sites : List String, query : String, hits : Feed.Feed (List Hit) }


type Msg
    = GotSites Json.Decode.Value
    | GotHits Json.Decode.Value
    | Search String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { sites = [], query = "", hits = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Confluence.getAccessibleAtlassianResourcesFeed (Json.Encode.object []) GotSites
                        :: List.map
                            (\cloud ->
                                Confluence.searchConfluenceFeed
                                    (Json.Encode.object
                                        [ ( "cloudId", Json.Encode.string cloud )
                                        , ( "cql"
                                          , Json.Encode.string
                                                (if String.isEmpty model.query then
                                                    "type = page"

                                                 else
                                                    "text ~ \"" ++ String.replace "\"" "" model.query ++ "\""
                                                )
                                          )
                                        ]
                                    )
                                    GotHits
                            )
                            model.sites
                    )
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        text name =
            Json.Decode.field name Json.Decode.string
    in
    case msg of
        GotSites value ->
            ( { model | sites = List.take 1 (Result.withDefault [] (Json.Decode.decodeValue (Json.Decode.list (text "id")) value)) }, Cmd.none )

        GotHits value ->
            ( { model
                | hits =
                    Feed.decode
                        (Json.Decode.field "results"
                            (Json.Decode.list
                                (Json.Decode.map4 Hit
                                    (Json.Decode.oneOf [ text "title", Json.Decode.at [ "content", "title" ] Json.Decode.string ])
                                    (Json.Decode.oneOf [ Json.Decode.at [ "content", "space", "key" ] Json.Decode.string, Json.Decode.succeed "" ])
                                    (Json.Decode.oneOf [ text "excerpt", Json.Decode.succeed "" ])
                                    (Json.Decode.oneOf [ text "lastModified", Json.Decode.succeed "" ])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Search query ->
            ( { model | query = query, hits = Feed.Waiting }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    Widget.panel "Confluence search"
        [ Widget.search "Search Confluence" Search
        , case model.hits of
            Feed.Waiting ->
                Widget.skeleton 4

            Feed.Ready [] ->
                Widget.emptyState Widget.NotFound "Nothing found" "No page matches the search." []

            Feed.Ready hits ->
                Widget.table [ "Page", "Space", "Excerpt" ]
                    (List.map (\hit -> [ Widget.column [ Widget.text hit.title, Widget.muted ("Updated " ++ String.left 10 hit.modified) ], Widget.tag Widget.Blue hit.space, Widget.muted hit.excerpt ]) hits)

            Feed.Refused error ->
                Widget.notification Widget.Error "Confluence refused" (Json.Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "Confluence answered something unexpected" report
        ]
