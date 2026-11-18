module Board exposing (main)

import Jira
import Json.Decode
import Json.Encode
import Live
import Widget


type Feed a
    = Waiting
    | Ready a
    | Broken String


type Move
    = Still
    | Moving String String
    | Refused String String


type alias Issue =
    { key : String
    , kind : String
    , summary : String
    , status : String
    , assignee : String
    , priority : String
    , points : Int
    }


type alias Model =
    { issues : Feed (List Issue), move : Move }


type Msg
    = Got Json.Decode.Value
    | Move String String
    | Moved (Result String Json.Decode.Value)
    | Reread (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { issues = Waiting, move = Still }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Jira.searchJiraIssuesUsingJqlFeed (Json.Encode.object []) Got
        }


statuses : List String
statuses =
    [ "К работе", "В работе", "Ревью", "Тест", "Готово" ]


received : Json.Decode.Value -> Feed (List Issue)
received value =
    case
        Json.Decode.decodeValue
            (Json.Decode.field "issues"
                (Json.Decode.list
                    (Json.Decode.map7 Issue
                        (Json.Decode.field "key" Json.Decode.string)
                        (Json.Decode.field "type" Json.Decode.string)
                        (Json.Decode.field "summary" Json.Decode.string)
                        (Json.Decode.field "status" Json.Decode.string)
                        (Json.Decode.field "assignee" Json.Decode.string)
                        (Json.Decode.field "priority" Json.Decode.string)
                        (Json.Decode.field "points" Json.Decode.int)
                    )
                )
            )
            value
    of
        Ok issues ->
            Ready issues

        Err error ->
            Broken (Json.Decode.errorToString error)


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Got value ->
            ( { model | issues = received value }, Cmd.none )

        Move key status ->
            let
                moved =
                    case model.issues of
                        Ready issues ->
                            Ready
                                (List.map
                                    (\issue ->
                                        if issue.key == key then
                                            { issue | status = status }

                                        else
                                            issue
                                    )
                                    issues
                                )

                        other ->
                            other
            in
            ( { model | issues = moved, move = Moving key status }
            , Live.attempt Moved
                (Jira.transitionJiraIssue
                    (Json.Encode.object
                        [ ( "issueIdOrKey", Json.Encode.string key )
                        , ( "status", Json.Encode.string status )
                        ]
                    )
                )
            )

        Moved (Ok _) ->
            ( { model | move = Still }, Live.attempt Reread (Jira.searchJiraIssuesUsingJql (Json.Encode.object [])) )

        Moved (Err error) ->
            case model.move of
                Moving key _ ->
                    ( { model | move = Refused ("Не перенесено " ++ key) error }
                    , Live.attempt Reread (Jira.searchJiraIssuesUsingJql (Json.Encode.object []))
                    )

                _ ->
                    ( { model | move = Refused "Не перенесено" error }, Cmd.none )

        Reread (Ok value) ->
            ( { model | issues = received value }, Cmd.none )

        Reread (Err _) ->
            ( model, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    case model.issues of
        Waiting ->
            Widget.panel "Доска спринта" [ Widget.skeleton 6 ]

        Broken error ->
            Widget.panel "Доска спринта" [ Widget.notification Widget.Error "Jira не ответила" error ]

        Ready issues ->
            let
                kindTag kind =
                    case kind of
                        "Bug" ->
                            Widget.tag Widget.Red "Баг"

                        "Story" ->
                            Widget.tag Widget.Green "История"

                        _ ->
                            Widget.tag Widget.Blue "Задача"

                priorityTag priority =
                    case priority of
                        "Критичный" ->
                            [ Widget.tag Widget.Magenta priority ]

                        "Высокий" ->
                            [ Widget.tag Widget.Purple priority ]

                        _ ->
                            []

                card issue =
                    Widget.tile
                        [ Widget.line ([ kindTag issue.kind, Widget.toned Widget.Accent issue.key ] ++ priorityTag issue.priority)
                        , Widget.text issue.summary
                        , Widget.line [ Widget.avatar issue.assignee, Widget.muted (issue.assignee ++ " · " ++ String.fromInt issue.points ++ " SP") ]
                        , Widget.dropdown "Статус" statuses issue.status (Move issue.key)
                        ]

                lane status =
                    let
                        cards =
                            List.filter (\issue -> issue.status == status) issues

                        points =
                            List.sum (List.map .points cards)
                    in
                    Widget.column
                        (Widget.label (status ++ " · " ++ String.fromInt (List.length cards) ++ " · " ++ String.fromInt points ++ " SP")
                            :: (if List.isEmpty cards then
                                    [ Widget.muted "пусто" ]

                                else
                                    List.map card cards
                               )
                        )

                done =
                    List.sum (List.map .points (List.filter (\issue -> issue.status == "Готово") issues))

                total =
                    List.sum (List.map .points issues)

                banner =
                    case model.move of
                        Still ->
                            []

                        Moving key status ->
                            [ Widget.loading Widget.Active (key ++ " → " ++ status) ]

                        Refused title error ->
                            [ Widget.notification Widget.Warning title error ]
            in
            Widget.panel "Доска спринта"
                ([ Widget.progress "Сделано" done total ]
                    ++ banner
                    ++ [ Widget.columns (List.map lane statuses) ]
                )
