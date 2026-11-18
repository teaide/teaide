module Design exposing (main)

import Dict exposing (Dict)
import Figma
import Jira
import Json.Decode
import Json.Encode
import Live
import Miro
import Widget


type Feed a
    = Waiting
    | Ready a
    | Broken String


type Thread
    = Open
    | Resolved


type Outbox
    = Quiet
    | Sending String
    | Rejected String


type alias Named =
    { id : String, name : String }


type alias Comment =
    { author : String, message : String, frame : String, created : String, thread : Thread }


type alias Item =
    { id : String, kind : String, text : String, color : String, x : Int, y : Int, width : Int, height : Int }


type alias Issue =
    { key : String, summary : String, status : String, assignee : String, description : String }


type alias Model =
    { files : Feed (List Named)
    , frames : Feed (List String)
    , comments : Feed (List Comment)
    , boards : Feed (List Named)
    , items : Feed (List Item)
    , issues : Dict String Issue
    , frame : Maybe String
    , outbox : Outbox
    }


type Msg
    = GotFiles Json.Decode.Value
    | GotFrames Json.Decode.Value
    | GotComments Json.Decode.Value
    | GotBoards Json.Decode.Value
    | GotItems Json.Decode.Value
    | GotIssue Json.Decode.Value
    | Framed String
    | Remark String
    | Commented (Result String Json.Decode.Value)
    | Reread (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { files = Waiting
              , frames = Waiting
              , comments = Waiting
              , boards = Waiting
              , items = Waiting
              , issues = Dict.empty
              , frame = Nothing
              , outbox = Quiet
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    ([ Figma.getProjectFilesFeed (Json.Encode.object []) GotFiles
                     , Miro.boardListFeed (Json.Encode.object []) GotBoards
                     , Jira.getJiraIssueFeed (Json.Encode.object [ ( "issueIdOrKey", Json.Encode.string "KAI-105" ) ]) GotIssue
                     , Jira.getJiraIssueFeed (Json.Encode.object [ ( "issueIdOrKey", Json.Encode.string "KAI-112" ) ]) GotIssue
                     ]
                        ++ List.concatMap
                            (\file ->
                                [ Figma.getFileFeed (fileKey file) GotFrames
                                , Figma.getCommentsFeed (fileKey file) GotComments
                                ]
                            )
                            (onboarding model.files)
                        ++ List.map
                            (\board -> Miro.boardListItemsFeed (Json.Encode.object [ ( "board_id", Json.Encode.string board.id ) ]) GotItems)
                            (onboarding model.boards)
                    )
        }


onboarding : Feed (List Named) -> List Named
onboarding feed =
    case feed of
        Ready list ->
            List.take 1 (List.filter (\one -> String.contains "Онбординг" one.name) list)

        _ ->
            []


fileKey : Named -> Json.Encode.Value
fileKey file =
    Json.Encode.object [ ( "file_key", Json.Encode.string file.id ) ]


received : Json.Decode.Decoder a -> Json.Decode.Value -> Feed a
received decoder value =
    case Json.Decode.decodeValue decoder value of
        Ok data ->
            Ready data

        Err error ->
            Broken (Json.Decode.errorToString error)


text : String -> Json.Decode.Decoder String
text name =
    Json.Decode.field name Json.Decode.string


number : String -> Json.Decode.Decoder Int
number name =
    Json.Decode.field name Json.Decode.int


comments : Json.Decode.Decoder (List Comment)
comments =
    Json.Decode.field "comments"
        (Json.Decode.list
            (Json.Decode.map5 Comment
                (text "author")
                (text "message")
                (text "frame")
                (text "created_at")
                (Json.Decode.map
                    (\resolved ->
                        if resolved then
                            Resolved

                        else
                            Open
                    )
                    (Json.Decode.field "resolved" Json.Decode.bool)
                )
            )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotFiles value ->
            ( { model | files = received (Json.Decode.field "files" (Json.Decode.list (Json.Decode.map2 Named (text "key") (text "name")))) value }
            , Cmd.none
            )

        GotFrames value ->
            let
                frames =
                    received
                        (Json.Decode.map List.concat
                            (Json.Decode.field "pages" (Json.Decode.list (Json.Decode.field "frames" (Json.Decode.list Json.Decode.string))))
                        )
                        value
            in
            ( { model
                | frames = frames
                , frame =
                    case ( model.frame, frames ) of
                        ( Nothing, Ready list ) ->
                            List.head list

                        _ ->
                            model.frame
              }
            , Cmd.none
            )

        GotComments value ->
            ( { model | comments = received comments value }, Cmd.none )

        GotBoards value ->
            ( { model | boards = received (Json.Decode.field "boards" (Json.Decode.list (Json.Decode.map2 Named (text "id") (text "name")))) value }
            , Cmd.none
            )

        GotItems value ->
            ( { model
                | items =
                    received
                        (Json.Decode.field "items"
                            (Json.Decode.list
                                (Json.Decode.map8 Item
                                    (text "id")
                                    (text "type")
                                    (text "text")
                                    (text "color")
                                    (number "x")
                                    (number "y")
                                    (number "width")
                                    (number "height")
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotIssue value ->
            ( Result.withDefault model
                (Result.map (\issue -> { model | issues = Dict.insert issue.key issue model.issues })
                    (Json.Decode.decodeValue
                        (Json.Decode.map5 Issue (text "key") (text "summary") (text "status") (text "assignee") (text "description"))
                        value
                    )
                )
            , Cmd.none
            )

        Framed frame ->
            ( { model | frame = Just frame }, Cmd.none )

        Remark message ->
            case ( String.trim message, onboarding model.files ) of
                ( "", _ ) ->
                    ( model, Cmd.none )

                ( _, file :: _ ) ->
                    ( { model | outbox = Sending message }
                    , Live.attempt Commented
                        (Figma.postComment
                            (Json.Encode.object
                                ([ ( "file_key", Json.Encode.string file.id )
                                 , ( "message", Json.Encode.string message )
                                 ]
                                    ++ Maybe.withDefault [] (Maybe.map (\frame -> [ ( "frame", Json.Encode.string frame ) ]) model.frame)
                                )
                            )
                        )
                    )

                ( _, [] ) ->
                    ( { model | outbox = Rejected "Файл онбординга в Figma не найден" }, Cmd.none )

        Commented (Ok _) ->
            ( { model | outbox = Quiet }
            , Maybe.withDefault Cmd.none
                (Maybe.map (\file -> Live.attempt Reread (Figma.getComments (fileKey file))) (List.head (onboarding model.files)))
            )

        Commented (Err error) ->
            ( { model | outbox = Rejected error }, Cmd.none )

        Reread (Ok value) ->
            ( { model | comments = received comments value }, Cmd.none )

        Reread (Err _) ->
            ( model, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        notes =
            case model.comments of
                Ready list ->
                    list

                _ ->
                    []

        stickies =
            case model.items of
                Ready list ->
                    list

                _ ->
                    []

        open =
            List.filter (\note -> note.thread == Open) notes

        title feed fallback =
            Maybe.withDefault fallback (Maybe.map .name (List.head (onboarding feed)))

        board =
            case model.items of
                Waiting ->
                    Widget.skeleton 6

                Broken error ->
                    Widget.notification Widget.Error "Доску Miro не прочитать" error

                Ready items ->
                    Widget.canvas
                        (List.map
                            (\item ->
                                { id = item.id
                                , x = item.x
                                , y = item.y
                                , width = item.width
                                , height = item.height
                                , body =
                                    case ( item.kind, item.color ) of
                                        ( "frame", _ ) ->
                                            Widget.tile [ Widget.label item.text ]

                                        ( _, "green" ) ->
                                            Widget.sticky Widget.Success item.text

                                        ( _, "red" ) ->
                                            Widget.sticky Widget.Error item.text

                                        ( _, "blue" ) ->
                                            Widget.sticky Widget.Info item.text

                                        _ ->
                                            Widget.sticky Widget.Warning item.text
                                }
                            )
                            items
                        )
                        []

        issue key =
            Maybe.withDefault (Widget.tile [ Widget.toned Widget.Accent key, Widget.skeleton 2 ])
                (Maybe.map
                    (\found ->
                        let
                            echoes =
                                List.map (\note -> Widget.line [ Widget.tag Widget.Purple "Figma", Widget.muted (note.author ++ ": " ++ note.message) ])
                                    (List.filter (\note -> String.contains key note.message) notes)
                                    ++ List.map (\item -> Widget.line [ Widget.tag Widget.Teal "Miro", Widget.muted item.text ])
                                        (List.filter (\item -> String.contains key item.text) stickies)
                        in
                        Widget.tile
                            ([ Widget.line [ Widget.tag Widget.Blue "Jira", Widget.toned Widget.Accent found.key, Widget.tag Widget.CoolGray found.status ]
                             , Widget.text found.summary
                             , Widget.line [ Widget.avatar found.assignee, Widget.muted found.assignee ]
                             , Widget.muted found.description
                             ]
                                ++ (if List.isEmpty echoes then
                                        []

                                    else
                                        [ Widget.label "Упоминания", Widget.column echoes ]
                                   )
                            )
                    )
                    (Dict.get key model.issues)
                )

        thread note =
            [ Widget.tag Widget.Purple note.frame
            , Widget.line [ Widget.avatar note.author, Widget.text note.author ]
            , Widget.text note.message
            , case note.thread of
                Open ->
                    Widget.tag Widget.Magenta "открыт"

                Resolved ->
                    Widget.tag Widget.Green "решён"
            ]

        discussion =
            case model.comments of
                Waiting ->
                    Widget.skeleton 4

                Broken error ->
                    Widget.notification Widget.Error "Комментарии Figma не прочитать" error

                Ready list ->
                    Widget.structuredList [ "Фрейм", "Кто", "Комментарий", "" ] (List.map thread (List.sortBy .frame list))

        outbox =
            case model.outbox of
                Quiet ->
                    []

                Sending message ->
                    [ Widget.loading Widget.Active ("Отправляю в Figma: " ++ message) ]

                Rejected error ->
                    [ Widget.notification Widget.Warning "Комментарий не отправлен" error ]

        frames =
            case model.frames of
                Ready list ->
                    list

                _ ->
                    []
    in
    Widget.panel "Дизайн онбординга"
        ([ Widget.columns
            [ Widget.stat "Открытых комментариев в Figma" (String.fromInt (List.length open))
            , Widget.stat "Стикеров в Miro" (String.fromInt (List.length (List.filter (\item -> item.kind == "sticky") stickies)))
            , Widget.stat "Задач в Jira" (String.fromInt (Dict.size model.issues))
            ]
         , Widget.grid
            [ ( 10, Widget.tile [ Widget.label ("Miro · " ++ title model.boards "доска онбординга"), board ] )
            , ( 6, Widget.column [ issue "KAI-105", issue "KAI-112" ] )
            ]
         , Widget.label ("Figma · " ++ title model.files "файл онбординга")
         , discussion
         ]
            ++ outbox
            ++ [ Widget.line
                    [ Widget.dropdown "Фрейм" frames (Maybe.withDefault "" model.frame) Framed
                    , Widget.field "Комментарий к фрейму" Remark
                    ]
               ]
        )
