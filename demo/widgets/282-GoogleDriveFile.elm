module GoogleDriveFile exposing (main)

import Feed
import Gdrive
import Json.Decode
import Json.Encode
import Live
import Widget


type alias File =
    { id : String, title : String, owner : String, modified : String, url : String }


type alias Permission =
    { role : String, who : String }


{-| Which file shows: the most recently changed one until the person picks another.
-}
type Choice
    = Latest
    | Picked String


type alias Model =
    { recent : Feed.Feed (List File), choice : Choice, content : Feed.Feed String, permissions : Feed.Feed (List Permission) }


type Msg
    = GotRecent Json.Decode.Value
    | GotContent Json.Decode.Value
    | GotPermissions Json.Decode.Value
    | Pick String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { recent = Feed.Waiting, choice = Latest, content = Feed.Waiting, permissions = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Gdrive.listRecentFilesFeed (Json.Encode.object [ ( "pageSize", Json.Encode.int 10 ) ]) GotRecent
                        :: List.concatMap
                            (\one ->
                                [ Gdrive.readFileContentFeed (Json.Encode.object [ ( "fileId", Json.Encode.string one.id ) ]) GotContent
                                , Gdrive.getFilePermissionsFeed (Json.Encode.object [ ( "fileId", Json.Encode.string one.id ) ]) GotPermissions
                                ]
                            )
                            (List.filterMap identity [ opened model ])
                    )
        }


opened : Model -> Maybe File
opened model =
    case ( model.recent, model.choice ) of
        ( Feed.Ready files, Latest ) ->
            List.head files

        ( Feed.Ready files, Picked id ) ->
            List.head (List.filter (\one -> one.id == id) files)

        _ ->
            Nothing


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotRecent value ->
            ( { model
                | recent =
                    Feed.decode
                        (Json.Decode.field "files"
                            (Json.Decode.list
                                (Json.Decode.map5 File
                                    (Json.Decode.field "id" Json.Decode.string)
                                    (Json.Decode.field "title" Json.Decode.string)
                                    (Json.Decode.oneOf [ Json.Decode.field "owner" Json.Decode.string, Json.Decode.succeed "" ])
                                    (Json.Decode.oneOf [ Json.Decode.field "modifiedTime" Json.Decode.string, Json.Decode.succeed "" ])
                                    (Json.Decode.oneOf [ Json.Decode.field "viewUrl" Json.Decode.string, Json.Decode.succeed "" ])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotContent value ->
            ( { model | content = Feed.decode (Json.Decode.oneOf [ Json.Decode.field "fileContent" Json.Decode.string, Json.Decode.succeed "" ]) value }, Cmd.none )

        GotPermissions value ->
            ( { model
                | permissions =
                    Feed.decode
                        (Json.Decode.field "permissions"
                            (Json.Decode.list
                                (Json.Decode.map2 Permission
                                    (Json.Decode.field "role" Json.Decode.string)
                                    (Json.Decode.oneOf
                                        [ Json.Decode.field "displayName" Json.Decode.string, Json.Decode.field "emailAddress" Json.Decode.string, Json.Decode.field "type" Json.Decode.string ]
                                    )
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Pick title ->
            ( case model.recent of
                Feed.Ready files ->
                    Maybe.withDefault model
                        (Maybe.map (\one -> { model | choice = Picked one.id, content = Feed.Waiting, permissions = Feed.Waiting }) (List.head (List.filter (\one -> one.title == title) files)))

                _ ->
                    model
            , Cmd.none
            )


view : Model -> Widget.Widget Msg
view model =
    let
        shown draw feed =
            case feed of
                Feed.Waiting ->
                    Widget.skeleton 3

                Feed.Ready data ->
                    draw data

                Feed.Refused error ->
                    Widget.notification Widget.Error "Drive refused" (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error "Could not read Drive's answer" report
    in
    Widget.panel "Drive file"
        [ shown
            (\files -> Widget.dropdown "Recent file" (List.map .title files) (Maybe.withDefault "" (Maybe.map .title (opened model))) Pick)
            model.recent
        , Maybe.withDefault (Widget.skeleton 4)
            (Maybe.map
                (\one ->
                    Widget.column
                        [ Widget.keyValue [ ( "Owner", one.owner ), ( "Modified", String.replace "T" " " (String.left 16 one.modified) ) ]
                        , shown
                            (\text ->
                                if text == "" then
                                    Widget.muted "No text content"

                                else
                                    Widget.text text
                            )
                            model.content
                        , Widget.label "Shared with"
                        , shown (\list -> Widget.keyValue (List.map (\permission -> ( permission.who, permission.role )) list)) model.permissions
                        , if one.url == "" then
                            Widget.none

                          else
                            Widget.externalLink "Open in Drive" one.url
                        ]
                )
                (opened model)
            )
        ]
