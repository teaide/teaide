module Sprint exposing (main)

import Jira
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Widget


type alias Issue =
    { key : String, summary : String, status : String, assignee : String }


type Msg
    = Got Decode.Value
    | Moved (Result String Decode.Value)
    | Done String


main =
    Live.program
        { init = ( [], Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Jira.searchJiraIssuesUsingJqlFeed (Encode.object []) Got
        }


update msg model =
    case msg of
        Got value ->
            ( Result.withDefault [] (Decode.decodeValue issues value), Cmd.none )

        Moved _ ->
            ( model, Cmd.none )

        Done key ->
            ( model
            , Live.attempt Moved
                (Jira.transitionJiraIssue
                    (Encode.object [ ( "issueIdOrKey", Encode.string key ), ( "status", Encode.string "Готово" ) ])
                )
            )


issues =
    Decode.field "issues"
        (Decode.list
            (Decode.map4 Issue
                (Decode.field "key" Decode.string)
                (Decode.field "summary" Decode.string)
                (Decode.field "status" Decode.string)
                (Decode.field "assignee" Decode.string)
            )
        )


view model =
    Widget.panel "Спринт 14"
        [ Widget.table [ "Задача", "Статус", "Кто", "" ]
            (List.map
                (\issue ->
                    [ Widget.text (issue.key ++ " " ++ issue.summary)
                    , Widget.muted issue.status
                    , Widget.muted issue.assignee
                    , Widget.button "Готово" (Done issue.key)
                    ]
                )
                model
            )
        ]
