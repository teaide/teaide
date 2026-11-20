module GoogleDrive exposing (main)

import Feed
import Gdrive
import Json.Decode
import Json.Encode
import Live
import Widget


type alias File =
    { id : String, title : String, kind : Kind, owner : String, modified : String, snippet : String, url : String }


{-| What a Drive entry is.
-}
type Kind
    = Folder
    | Document
    | Sheet
    | Other String


type alias Permission =
    { role : String, who : String }


{-| What the list shows: a folder's entries (the path from My Drive to it), search results, or recent files.
-}
type Listing
    = In (List File)
    | Matching String
    | Recent


{-| The file opened beside the list.
-}
type Opened
    = Nothing_
    | Reading File (Feed.Feed String) (Feed.Feed (List Permission))


{-| The new file being typed and how saving it went.
-}
type Draft
    = Closed
    | Typing { title : String, text : String }
    | Saving String
    | Refused String


type alias Model =
    { listing : Listing, files : Feed.Feed (List File), opened : Opened, draft : Draft }


type Msg
    = GotFiles Json.Decode.Value
    | GotContent Json.Decode.Value
    | GotPermissions Json.Decode.Value
    | Enter File
    | Climb Int
    | Open File
    | Find String
    | Show String
    | Compose
    | Title String
    | Body String
    | Save
    | Saved (Result String Json.Decode.Value)
    | Cancel


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { listing = In [], files = Feed.Waiting, opened = Nothing_, draft = Closed }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


file : Json.Decode.Decoder File
file =
    Json.Decode.map7 File
        (Json.Decode.field "id" Json.Decode.string)
        (Json.Decode.field "title" Json.Decode.string)
        (Json.Decode.map
            (\mime ->
                case mime of
                    "application/vnd.google-apps.folder" ->
                        Folder

                    "application/vnd.google-apps.document" ->
                        Document

                    "application/vnd.google-apps.spreadsheet" ->
                        Sheet

                    other ->
                        Other other
            )
            (Json.Decode.oneOf [ Json.Decode.field "mimeType" Json.Decode.string, Json.Decode.succeed "" ])
        )
        (Json.Decode.oneOf [ Json.Decode.field "owner" Json.Decode.string, Json.Decode.succeed "" ])
        (Json.Decode.oneOf [ Json.Decode.field "modifiedTime" Json.Decode.string, Json.Decode.succeed "" ])
        (Json.Decode.oneOf [ Json.Decode.field "contentSnippet" Json.Decode.string, Json.Decode.succeed "" ])
        (Json.Decode.oneOf [ Json.Decode.field "viewUrl" Json.Decode.string, Json.Decode.succeed "" ])


folderId : List File -> String
folderId path =
    Maybe.withDefault "root" (Maybe.map .id (List.head (List.reverse path)))


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        search query =
            Gdrive.searchFilesFeed (Json.Encode.object [ ( "query", Json.Encode.string query ) ]) GotFiles

        quoted value =
            "'" ++ String.replace "'" "\\'" value ++ "'"
    in
    Sub.batch
        ((case model.listing of
            In path ->
                search ("parentId = " ++ quoted (folderId path))

            Matching words ->
                search ("fullText contains " ++ quoted words)

            Recent ->
                Gdrive.listRecentFilesFeed (Json.Encode.object [ ( "pageSize", Json.Encode.int 20 ) ]) GotFiles
         )
            :: (case model.opened of
                    Reading one _ _ ->
                        [ Gdrive.readFileContentFeed (Json.Encode.object [ ( "fileId", Json.Encode.string one.id ) ]) GotContent
                        , Gdrive.getFilePermissionsFeed (Json.Encode.object [ ( "fileId", Json.Encode.string one.id ) ]) GotPermissions
                        ]

                    Nothing_ ->
                        []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotFiles value ->
            ( { model | files = Feed.decode (Json.Decode.field "files" (Json.Decode.list file)) value }, Cmd.none )

        GotContent value ->
            case model.opened of
                Reading one _ permissions ->
                    ( { model | opened = Reading one (Feed.decode (Json.Decode.oneOf [ Json.Decode.field "fileContent" Json.Decode.string, Json.Decode.succeed "" ]) value) permissions }
                    , Cmd.none
                    )

                Nothing_ ->
                    ( model, Cmd.none )

        GotPermissions value ->
            case model.opened of
                Reading one content _ ->
                    ( { model
                        | opened =
                            Reading one
                                content
                                (Feed.decode
                                    (Json.Decode.field "permissions"
                                        (Json.Decode.list
                                            (Json.Decode.map2 Permission
                                                (Json.Decode.field "role" Json.Decode.string)
                                                (Json.Decode.oneOf
                                                    [ Json.Decode.field "displayName" Json.Decode.string
                                                    , Json.Decode.field "emailAddress" Json.Decode.string
                                                    , Json.Decode.field "type" Json.Decode.string
                                                    ]
                                                )
                                            )
                                        )
                                    )
                                    value
                                )
                      }
                    , Cmd.none
                    )

                Nothing_ ->
                    ( model, Cmd.none )

        Enter folder ->
            case model.listing of
                In path ->
                    ( { model | listing = In (path ++ [ folder ]), files = Feed.Waiting }, Cmd.none )

                _ ->
                    ( { model | listing = In [ folder ], files = Feed.Waiting }, Cmd.none )

        Climb depth ->
            case model.listing of
                In path ->
                    ( { model | listing = In (List.take depth path), files = Feed.Waiting }, Cmd.none )

                _ ->
                    ( { model | listing = In [], files = Feed.Waiting }, Cmd.none )

        Open one ->
            ( { model | opened = Reading one Feed.Waiting Feed.Waiting }, Cmd.none )

        Find words ->
            case String.trim words of
                "" ->
                    ( { model | listing = In [], files = Feed.Waiting }, Cmd.none )

                query ->
                    ( { model | listing = Matching query, files = Feed.Waiting }, Cmd.none )

        Show "Recent" ->
            ( { model | listing = Recent, files = Feed.Waiting }, Cmd.none )

        Show _ ->
            ( { model | listing = In [], files = Feed.Waiting }, Cmd.none )

        Compose ->
            ( { model | draft = Typing { title = "", text = "" } }, Cmd.none )

        Title title ->
            case model.draft of
                Typing draft ->
                    ( { model | draft = Typing { draft | title = title } }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        Body text ->
            case model.draft of
                Typing draft ->
                    ( { model | draft = Typing { draft | text = text } }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        Save ->
            case model.draft of
                Typing draft ->
                    if String.trim draft.title == "" then
                        ( model, Cmd.none )

                    else
                        ( { model | draft = Saving draft.title }
                        , Live.attempt Saved
                            (Gdrive.createFile
                                (Json.Encode.object
                                    [ ( "title", Json.Encode.string (String.trim draft.title) )
                                    , ( "textContent", Json.Encode.string draft.text )
                                    , ( "contentMimeType", Json.Encode.string "text/plain" )
                                    , ( "parentId"
                                      , Json.Encode.string
                                            (case model.listing of
                                                In path ->
                                                    folderId path

                                                _ ->
                                                    "root"
                                            )
                                      )
                                    ]
                                )
                            )
                        )

                _ ->
                    ( model, Cmd.none )

        Saved (Ok value) ->
            ( { model
                | draft = Closed
                , opened = Result.withDefault model.opened (Result.map (\one -> Reading one Feed.Waiting Feed.Waiting) (Json.Decode.decodeValue file value))
                , files =
                    case ( model.files, Json.Decode.decodeValue file value ) of
                        ( Feed.Ready files, Ok one ) ->
                            Feed.Ready (files ++ [ one ])

                        _ ->
                            model.files
              }
            , Cmd.none
            )

        Saved (Err error) ->
            ( { model | draft = Refused error }, Cmd.none )

        Cancel ->
            ( { model | draft = Closed }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        shown draw feed =
            case feed of
                Feed.Waiting ->
                    Widget.skeleton 4

                Feed.Ready data ->
                    draw data

                Feed.Refused error ->
                    Widget.notification Widget.Error "Drive refused" (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error "Could not read Drive's answer" report

        kind one =
            case one.kind of
                Folder ->
                    Widget.icon Widget.FolderIcon

                Document ->
                    Widget.tag Widget.Blue "Doc"

                Sheet ->
                    Widget.tag Widget.Green "Sheet"

                Other mime ->
                    Widget.tag Widget.Gray mime

        row one =
            [ kind one
            , case one.kind of
                Folder ->
                    Widget.link one.title (Enter one)

                _ ->
                    Widget.link one.title (Open one)
            , Widget.column [ Widget.muted one.owner, Widget.muted (String.left 10 one.modified) ]
            ]

        place =
            case model.listing of
                In path ->
                    Widget.breadcrumb (( "My Drive", Climb 0 ) :: List.indexedMap (\depth folder -> ( folder.title, Climb (depth + 1) )) path)

                Matching words ->
                    Widget.line [ Widget.muted ("Results for “" ++ words ++ "”"), Widget.link "Back to My Drive" (Climb 0) ]

                Recent ->
                    Widget.muted "Most recently changed first"

        draft =
            case model.draft of
                Closed ->
                    []

                Typing _ ->
                    [ Widget.form
                        [ Widget.textInput "Title" "Untitled document" Title
                        , Widget.textInput "Text" "What the document says" Body
                        ]
                        "Create"
                        Save
                    , Widget.link "Cancel" Cancel
                    ]

                Saving title ->
                    [ Widget.loading Widget.Active ("Creating " ++ title) ]

                Refused error ->
                    [ Widget.notification Widget.Error "Not created" error, Widget.link "Dismiss" Cancel ]
    in
    Widget.panel "Google Drive"
        [ Widget.toolbar
            [ Widget.search "Search in Drive" Find
            , Widget.switcherOn [ ( "My Drive", Widget.none ), ( "Recent", Widget.none ) ] Show
            , Widget.button "New file" Compose
            ]
        , Widget.column draft
        , Widget.masterDetail
            (Widget.column
                [ place
                , shown
                    (\files ->
                        case files of
                            [] ->
                                Widget.emptyState Widget.NoData "Nothing here" "This folder is empty, or nothing matches" []

                            _ ->
                                Widget.structuredList [ "", "Name", "Owner, modified" ] (List.map row files)
                    )
                    model.files
                ]
            )
            (case model.opened of
                Nothing_ ->
                    Widget.emptyState Widget.NoData "Pick a file" "Its content and sharing show here" []

                Reading one content permissions ->
                    Widget.card one.title
                        (Widget.column
                            [ Widget.keyValue [ ( "Owner", one.owner ), ( "Modified", String.replace "T" " " (String.left 16 one.modified) ) ]
                            , shown
                                (\text ->
                                    case ( one.kind, text ) of
                                        ( _, "" ) ->
                                            Widget.muted "No text content"

                                        ( Sheet, _ ) ->
                                            case List.map (String.split ",") (String.lines text) of
                                                header :: rows ->
                                                    Widget.table header (List.map (List.map Widget.text) rows)

                                                [] ->
                                                    Widget.none

                                        _ ->
                                            Widget.text text
                                )
                                content
                            , Widget.label "Shared with"
                            , shown (\list -> Widget.keyValue (List.map (\permission -> ( permission.who, permission.role )) list)) permissions
                            ]
                        )
                        (if one.url == "" then
                            []

                         else
                            [ Widget.externalLink "Open in Drive" one.url ]
                        )
            )
        ]
