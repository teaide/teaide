module ConfluencePage exposing (main)

import Confluence
import Feed
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Leaf =
    { id : String, title : String, updated : String }


type alias Page =
    { id : String, title : String, author : String, updated : String, body : String }


type alias Note =
    { author : String, created : String, body : String }


{-| Which page is shown: the one changed last, or one the person picked.
-}
type Focus
    = Latest
    | Picked String


{-| The last change asked of Confluence and how it ended.
-}
type Outcome
    = Quiet
    | Pending String
    | Succeeded String
    | Failed String String


type alias Model =
    { sites : List String, leaves : List Leaf, focus : Focus, page : Feed.Feed Page, notes : Feed.Feed (List Note), outcome : Outcome }


type Msg
    = GotSites Json.Decode.Value
    | GotLeaves Json.Decode.Value
    | GotPage Json.Decode.Value
    | GotNotes Json.Decode.Value
    | Focus String
    | Rewrite String String (List ( String, Json.Encode.Value ))
    | Reply String String
    | Changed String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { sites = [], leaves = [], focus = Latest, page = Feed.Waiting, notes = Feed.Waiting, outcome = Quiet }, Cmd.none )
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
                                Confluence.searchConfluenceFeed (with cloud [ ( "cql", Json.Encode.string "type = page" ), ( "limit", Json.Encode.int 100 ) ]) GotLeaves
                                    :: List.concatMap
                                        (\id ->
                                            [ Confluence.getConfluenceContentFeed (with cloud [ ( "contentId", Json.Encode.string id ) ]) GotPage
                                            , Confluence.listConfluenceCommentsFeed (with cloud [ ( "contentId", Json.Encode.string id ) ]) GotNotes
                                            ]
                                        )
                                        (List.filterMap identity [ focused model ])
                            )
                            model.sites
                    )
        }


focused : Model -> Maybe String
focused model =
    case model.focus of
        Picked id ->
            Just id

        Latest ->
            List.head (List.map .id (List.reverse (List.sortBy .updated model.leaves)))


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        text name =
            Json.Decode.field name Json.Decode.string

        site =
            List.map (\cloud -> ( "cloudId", Json.Encode.string cloud )) model.sites
    in
    case msg of
        GotSites value ->
            ( { model | sites = List.take 1 (Result.withDefault [] (Json.Decode.decodeValue (Json.Decode.list (text "id")) value)) }, Cmd.none )

        GotLeaves value ->
            ( { model
                | leaves =
                    Result.withDefault model.leaves
                        (Json.Decode.decodeValue
                            (Json.Decode.field "results"
                                (Json.Decode.list
                                    (Json.Decode.map3 Leaf
                                        (Json.Decode.at [ "content", "id" ] Json.Decode.string)
                                        (Json.Decode.oneOf [ text "title", Json.Decode.at [ "content", "title" ] Json.Decode.string ])
                                        (Json.Decode.oneOf [ text "lastModified", Json.Decode.succeed "" ])
                                    )
                                )
                            )
                            value
                        )
              }
            , Cmd.none
            )

        GotPage value ->
            ( { model
                | page =
                    Feed.decode
                        (Json.Decode.map5 Page
                            (text "id")
                            (text "title")
                            (Json.Decode.oneOf [ Json.Decode.at [ "author", "displayName" ] Json.Decode.string, Json.Decode.succeed "" ])
                            (Json.Decode.oneOf [ Json.Decode.at [ "version", "createdAt" ] Json.Decode.string, Json.Decode.succeed "" ])
                            (Json.Decode.oneOf [ text "body", Json.Decode.succeed "" ])
                        )
                        value
              }
            , Cmd.none
            )

        GotNotes value ->
            ( { model
                | notes =
                    Feed.decode
                        (Json.Decode.field "results"
                            (Json.Decode.list
                                (Json.Decode.map3 Note
                                    (Json.Decode.oneOf [ Json.Decode.at [ "author", "displayName" ] Json.Decode.string, Json.Decode.succeed "" ])
                                    (Json.Decode.oneOf [ text "createdAt", Json.Decode.succeed "" ])
                                    (Json.Decode.oneOf [ text "body", Json.Decode.succeed "" ])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Focus id ->
            ( { model | focus = Picked id, page = Feed.Waiting, notes = Feed.Waiting }, Cmd.none )

        Rewrite id label changes ->
            ( { model | outcome = Pending label }
            , Live.attempt (Changed label) (Confluence.updateConfluenceContent (Json.Encode.object (site ++ ( "contentId", Json.Encode.string id ) :: changes)))
            )

        Reply id body ->
            ( { model | outcome = Pending "Comment" }
            , Live.attempt (Changed "Comment added")
                (Confluence.createConfluenceComment (Json.Encode.object (site ++ [ ( "contentId", Json.Encode.string id ), ( "body", Json.Encode.string body ) ])))
            )

        Changed label (Ok _) ->
            ( { model | outcome = Succeeded label }, Cmd.none )

        Changed label (Err error) ->
            ( { model | outcome = Failed label error }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        reading page =
            Widget.column
                [ Widget.heading page.title
                , Widget.muted (page.author ++ " · updated " ++ String.left 10 page.updated)
                , Widget.column (List.map Widget.text (String.lines page.body))
                , Widget.details "Edit page"
                    (Widget.column
                        [ Widget.field ("Rename: " ++ page.title) (\title -> Rewrite page.id ("Renamed to " ++ title) [ ( "title", Json.Encode.string title ) ])
                        , Widget.textArea "New body in Markdown, ⌘↵ to save" (\body -> Rewrite page.id ("Saved " ++ page.title) [ ( "body", Json.Encode.string body ) ])
                        ]
                    )
                , Widget.label "Comments"
                , case model.notes of
                    Feed.Ready notes ->
                        Widget.feed (List.map (\note -> { title = note.author, text = note.body, meta = String.left 16 (String.replace "T" " " note.created) }) notes)

                    _ ->
                        Widget.skeleton 2
                , Widget.textArea "Add a comment, ⌘↵ to send" (Reply page.id)
                ]
    in
    Widget.panel "Confluence page"
        ((case model.outcome of
            Quiet ->
                []

            Pending label ->
                [ Widget.loading Widget.Active label ]

            Succeeded label ->
                [ Widget.notification Widget.Success "Done" label ]

            Failed label error ->
                [ Widget.notification Widget.Error label error ]
         )
            ++ [ Widget.comboBox "Page"
                    (List.map .title model.leaves)
                    (focused model |> Maybe.andThen (\id -> List.head (List.filter (\leaf -> leaf.id == id) model.leaves)) |> Maybe.map .title |> Maybe.withDefault "")
                    (\choice -> Focus (Maybe.withDefault choice (List.head (List.map .id (List.filter (\leaf -> leaf.title == choice) model.leaves)))))
               , case model.page of
                    Feed.Waiting ->
                        Widget.skeleton 6

                    Feed.Ready page ->
                        reading page

                    Feed.Refused error ->
                        Widget.notification Widget.Error "Confluence refused" (Json.Encode.encode 0 error)

                    Feed.Garbled report ->
                        Widget.notification Widget.Error "Confluence answered something unexpected" report
               ]
        )
