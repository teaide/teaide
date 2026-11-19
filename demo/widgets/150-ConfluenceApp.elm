module ConfluenceApp exposing (main)

import Confluence
import Feed
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Space =
    { id : String, key : String, name : String, home : Maybe String }


type alias Leaf =
    { id : String, title : String, parent : Maybe String }


type alias Page =
    { id : String, title : String, author : String, updated : String, body : String }


type alias Note =
    { author : String, created : String, body : String }


type alias Hit =
    { id : String, title : String, excerpt : String }


{-| What the right side shows: the picked page (the space's home until one is picked), or the new page form.
-}
type Place
    = Reading (Maybe String)
    | Writing


{-| The last change asked of Confluence and how it ended.
-}
type Outcome
    = Quiet
    | Pending String
    | Succeeded String
    | Failed String String


type alias Model =
    { sites : List String
    , spaces : Feed.Feed (List Space)
    , space : Maybe String
    , leaves : Feed.Feed (List Leaf)
    , place : Place
    , page : Feed.Feed Page
    , notes : Feed.Feed (List Note)
    , query : String
    , hits : Feed.Feed (List Hit)
    , title : String
    , outcome : Outcome
    }


type Msg
    = GotSites Json.Decode.Value
    | GotSpaces Json.Decode.Value
    | GotLeaves Json.Decode.Value
    | GotPage Json.Decode.Value
    | GotNotes Json.Decode.Value
    | GotHits Json.Decode.Value
    | Enter String
    | Open String
    | Search String
    | Compose
    | Title String
    | Publish String
    | Published (Result String Json.Decode.Value)
    | Rewrite String String (List ( String, Json.Encode.Value ))
    | Reply String String
    | Changed String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { sites = []
              , spaces = Feed.Waiting
              , space = Nothing
              , leaves = Feed.Waiting
              , place = Reading Nothing
              , page = Feed.Waiting
              , notes = Feed.Waiting
              , query = ""
              , hits = Feed.Waiting
              , title = ""
              , outcome = Quiet
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                let
                    with cloud pairs =
                        Json.Encode.object (( "cloudId", Json.Encode.string cloud ) :: pairs)

                    opened =
                        case model.place of
                            Reading (Just id) ->
                                Just id

                            Reading Nothing ->
                                Maybe.andThen .home (current model)

                            Writing ->
                                Nothing
                in
                Sub.batch
                    (Confluence.getAccessibleAtlassianResourcesFeed (Json.Encode.object []) GotSites
                        :: List.concatMap
                            (\cloud ->
                                Confluence.listConfluenceSpacesFeed (with cloud []) GotSpaces
                                    :: List.map (\space -> Confluence.listConfluenceContentFeed (with cloud [ ( "spaceId", Json.Encode.string space.id ), ( "contentType", Json.Encode.string "page" ) ]) GotLeaves)
                                        (List.filterMap identity [ current model ])
                                    ++ List.concatMap
                                        (\id ->
                                            [ Confluence.getConfluenceContentFeed (with cloud [ ( "contentId", Json.Encode.string id ) ]) GotPage
                                            , Confluence.listConfluenceCommentsFeed (with cloud [ ( "contentId", Json.Encode.string id ) ]) GotNotes
                                            ]
                                        )
                                        (List.filterMap identity [ opened ])
                                    ++ (if String.isEmpty model.query then
                                            []

                                        else
                                            [ Confluence.searchConfluenceFeed (with cloud [ ( "cql", Json.Encode.string ("text ~ \"" ++ String.replace "\"" "" model.query ++ "\"") ) ]) GotHits ]
                                       )
                            )
                            model.sites
                    )
        }


current : Model -> Maybe Space
current model =
    let
        spaces =
            Feed.withDefault [] model.spaces
    in
    List.head (List.filter (\space -> Just space.key == model.space) spaces ++ spaces)


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        text name =
            Json.Decode.field name Json.Decode.string

        site =
            List.map (\cloud -> ( "cloudId", Json.Encode.string cloud )) model.sites

        cleared =
            { model | page = Feed.Waiting, notes = Feed.Waiting }
    in
    case msg of
        GotSites value ->
            ( { model | sites = List.take 1 (Result.withDefault [] (Json.Decode.decodeValue (Json.Decode.list (text "id")) value)) }, Cmd.none )

        GotSpaces value ->
            ( { model
                | spaces =
                    Feed.decode
                        (Json.Decode.field "results"
                            (Json.Decode.list
                                (Json.Decode.map4 Space
                                    (text "id")
                                    (text "key")
                                    (text "name")
                                    (Json.Decode.oneOf [ Json.Decode.field "homepageId" (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotLeaves value ->
            ( { model
                | leaves =
                    Feed.decode
                        (Json.Decode.field "results"
                            (Json.Decode.list
                                (Json.Decode.map3 Leaf
                                    (text "id")
                                    (text "title")
                                    (Json.Decode.oneOf [ Json.Decode.field "parentId" (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ])
                                )
                            )
                        )
                        value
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

        GotHits value ->
            ( { model
                | hits =
                    Feed.decode
                        (Json.Decode.field "results"
                            (Json.Decode.list
                                (Json.Decode.map3 Hit
                                    (Json.Decode.at [ "content", "id" ] Json.Decode.string)
                                    (Json.Decode.oneOf [ text "title", Json.Decode.at [ "content", "title" ] Json.Decode.string ])
                                    (Json.Decode.oneOf [ text "excerpt", Json.Decode.succeed "" ])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Enter name ->
            ( { cleared
                | space = List.head (List.map .key (List.filter (\space -> space.name == name) (Feed.withDefault [] model.spaces)))
                , place = Reading Nothing
                , leaves = Feed.Waiting
              }
            , Cmd.none
            )

        Open id ->
            ( { cleared | place = Reading (Just id) }, Cmd.none )

        Search query ->
            ( { model | query = query, hits = Feed.Waiting }, Cmd.none )

        Compose ->
            ( { model | place = Writing, title = "" }, Cmd.none )

        Title typed ->
            ( { model | title = typed }, Cmd.none )

        Publish body ->
            if String.isEmpty (String.trim model.title) then
                ( { model | outcome = Failed "Not published" "A page needs a title" }, Cmd.none )

            else
                ( { model | outcome = Pending ("Publish " ++ model.title) }
                , Live.attempt Published
                    (Confluence.createConfluenceContent
                        (Json.Encode.object
                            (site
                                ++ List.map (\space -> ( "spaceId", Json.Encode.string space.id )) (List.filterMap identity [ current model ])
                                ++ List.map (\home -> ( "parentId", Json.Encode.string home )) (List.filterMap identity [ Maybe.andThen .home (current model) ])
                                ++ [ ( "contentType", Json.Encode.string "page" ), ( "title", Json.Encode.string model.title ), ( "body", Json.Encode.string body ) ]
                            )
                        )
                    )
                )

        Published (Ok value) ->
            case Json.Decode.decodeValue (text "id") value of
                Ok id ->
                    ( { cleared | outcome = Succeeded ("Published " ++ model.title), place = Reading (Just id) }, Cmd.none )

                Err error ->
                    ( { model | outcome = Failed "Publish" (Json.Decode.errorToString error) }, Cmd.none )

        Published (Err error) ->
            ( { model | outcome = Failed ("Publish " ++ model.title) error }, Cmd.none )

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
        spaces =
            Feed.withDefault [] model.spaces

        leaves =
            Feed.withDefault [] model.leaves

        spaceName =
            Maybe.withDefault "Confluence" (Maybe.map .name (current model))

        branches parent =
            List.map (\leaf -> Widget.iconBranch Widget.DocumentIcon Widget.Expanded leaf.id leaf.title (branches (Just leaf.id))) (List.filter (\leaf -> leaf.parent == parent) leaves)

        trail id =
            case List.head (List.filter (\leaf -> leaf.id == id) leaves) of
                Just leaf ->
                    Maybe.withDefault [] (Maybe.map trail leaf.parent) ++ [ ( leaf.title, Open leaf.id ) ]

                Nothing ->
                    []

        shown draw feed =
            case feed of
                Feed.Waiting ->
                    Widget.skeleton 4

                Feed.Ready data ->
                    draw data

                Feed.Refused error ->
                    Widget.notification Widget.Error "Confluence refused" (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error "Confluence answered something unexpected" report

        reading page =
            Widget.column
                [ Widget.breadcrumb (( spaceName, Enter spaceName ) :: trail page.id)
                , Widget.heading page.title
                , Widget.line [ Widget.avatar page.author, Widget.muted (page.author ++ " · updated " ++ String.left 10 page.updated) ]
                , Widget.column (List.map Widget.text (String.lines page.body))
                , Widget.details "Edit page"
                    (Widget.column
                        [ Widget.field ("Rename: " ++ page.title) (\title -> Rewrite page.id ("Renamed to " ++ title) [ ( "title", Json.Encode.string title ) ])
                        , Widget.textArea "New body in Markdown, ⌘↵ to save" (\body -> Rewrite page.id ("Saved " ++ page.title) [ ( "body", Json.Encode.string body ) ])
                        ]
                    )
                , Widget.card "Comments"
                    (shown
                        (\notes ->
                            if List.isEmpty notes then
                                Widget.muted "No comments yet"

                            else
                                Widget.feed (List.map (\note -> { title = note.author, text = note.body, meta = String.left 16 (String.replace "T" " " note.created) }) notes)
                        )
                        model.notes
                    )
                    [ Widget.textArea "Add a comment, ⌘↵ to send" (Reply page.id) ]
                ]
    in
    Widget.screen "Confluence"
        (Widget.page
            { title = spaceName
            , subtitle = "Confluence"
            , actions = [ Widget.button "Create page" Compose ]
            , body =
                Widget.column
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
                        ++ [ Widget.masterDetail
                                (Widget.column
                                    [ Widget.dropdown "Space" (List.map .name spaces) spaceName Enter
                                    , Widget.search "Search pages" Search
                                    , if String.isEmpty model.query then
                                        shown (\_ -> Widget.tree "Pages" (branches Nothing) Open) model.leaves

                                      else
                                        shown
                                            (\hits ->
                                                if List.isEmpty hits then
                                                    Widget.muted "Nothing found"

                                                else
                                                    Widget.list "Results" (List.map (\hit -> Widget.column [ Widget.link hit.title (Open hit.id), Widget.muted hit.excerpt ]) hits)
                                            )
                                            model.hits
                                    ]
                                )
                                (case model.place of
                                    Reading _ ->
                                        shown reading model.page

                                    Writing ->
                                        Widget.column
                                            [ Widget.heading ("New page in " ++ spaceName)
                                            , Widget.textInput "Title" "Page title" Title
                                            , Widget.textArea "Body in Markdown, ⌘↵ to publish" Publish
                                            ]
                                )
                           ]
                    )
            }
        )
