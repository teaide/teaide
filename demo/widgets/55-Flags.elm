module Flags exposing (main)

import Jira
import Json.Decode as Decode
import Json.Encode as Encode
import Launchdarkly
import Live
import Widget


{-| A feed as it arrives: not yet, parsed, or unreadable.
-}
type Feed a
    = Waiting
    | Ready a
    | Broken String


type alias Flag =
    { key : String, name : String, state : Widget.Switch, rollout : Int, maintainer : String, issue : String, updated : String }


type alias Issue =
    { key : String, kind : String, summary : String, status : String, assignee : String, priority : String }


{-| Which flag the detail shows: the first one, or one the person picked.
-}
type Focus
    = First
    | Picked String


{-| What the person asked LaunchDarkly to change.
-}
type Change
    = Flip String Widget.Switch
    | Roll String Int


{-| The last change and how it ended.
-}
type Outcome
    = Quiet
    | Asking Change
    | Did Change
    | Refused Change String


type alias Model =
    { flags : Feed (List Flag)
    , issues : Feed (List Issue)
    , focus : Focus
    , about : Feed String
    , outcome : Outcome
    }


type Msg
    = GotFlags (Feed (List Flag))
    | GotIssues (Feed (List Issue))
    | GotAbout (Feed String)
    | Pick String
    | Run Change
    | Ran Change (Result String Decode.Value)


main =
    Live.program
        { init = ( { flags = Waiting, issues = Waiting, focus = First, about = Waiting, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


feed : Decode.Decoder a -> Decode.Value -> Feed a
feed decoder value =
    case Decode.decodeValue decoder value of
        Ok data ->
            Ready data

        Err problem ->
            Broken (Decode.errorToString problem)


flag : Decode.Decoder Flag
flag =
    Decode.map7 Flag
        (Decode.field "key" Decode.string)
        (Decode.field "name" Decode.string)
        (Decode.field "on"
            (Decode.bool
                |> Decode.map
                    (\on ->
                        if on then
                            Widget.On

                        else
                            Widget.Off
                    )
            )
        )
        (Decode.field "rollout" Decode.int)
        (Decode.field "maintainer" Decode.string)
        (Decode.field "issue" Decode.string)
        (Decode.field "updated" Decode.string)


focused : Model -> Maybe Flag
focused model =
    case model.flags of
        Ready flags ->
            case model.focus of
                First ->
                    List.head flags

                Picked key ->
                    flags |> List.filter (\one -> one.key == key) |> List.head

        _ ->
            Nothing


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        ([ Launchdarkly.listFeatureFlagsFeed (Encode.object []) (\value -> GotFlags (feed (Decode.field "flags" (Decode.list flag)) value))
         , Jira.searchJiraIssuesUsingJqlFeed (Encode.object [])
            (\value ->
                GotIssues
                    (feed
                        (Decode.field "issues"
                            (Decode.list
                                (Decode.map6 Issue
                                    (Decode.field "key" Decode.string)
                                    (Decode.field "type" Decode.string)
                                    (Decode.field "summary" Decode.string)
                                    (Decode.field "status" Decode.string)
                                    (Decode.field "assignee" Decode.string)
                                    (Decode.field "priority" Decode.string)
                                )
                            )
                        )
                        value
                    )
            )
         ]
            ++ (focused model
                    |> Maybe.map
                        (\one ->
                            [ Launchdarkly.getFeatureFlagFeed (Encode.object [ ( "flagKey", Encode.string one.key ) ])
                                (\value -> GotAbout (feed (Decode.field "description" Decode.string) value))
                            ]
                        )
                    |> Maybe.withDefault []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotFlags flags ->
            ( { model | flags = flags }, Cmd.none )

        GotIssues issues ->
            ( { model | issues = issues }, Cmd.none )

        GotAbout about ->
            ( { model | about = about }, Cmd.none )

        Pick key ->
            ( { model | focus = Picked key, about = Waiting }, Cmd.none )

        Run change ->
            ( { model | outcome = Asking change }
            , Live.attempt (Ran change)
                (Launchdarkly.patchFeatureFlag
                    (Encode.object
                        (case change of
                            Flip key Widget.On ->
                                [ ( "flagKey", Encode.string key ), ( "state", Encode.string "on" ) ]

                            Flip key Widget.Off ->
                                [ ( "flagKey", Encode.string key ), ( "state", Encode.string "off" ) ]

                            Roll key percent ->
                                [ ( "flagKey", Encode.string key ), ( "rollout", Encode.int percent ) ]
                        )
                    )
                )
            )

        Ran change (Ok value) ->
            ( { model
                | outcome = Did change
                , flags =
                    case ( model.flags, Decode.decodeValue flag value ) of
                        ( Ready flags, Ok changed ) ->
                            Ready
                                (List.map
                                    (\one ->
                                        if one.key == changed.key then
                                            changed

                                        else
                                            one
                                    )
                                    flags
                                )

                        _ ->
                            model.flags
              }
            , Cmd.none
            )

        Ran change (Err why) ->
            ( { model | outcome = Refused change why }, Cmd.none )


shown : (a -> Widget.Widget Msg) -> Feed a -> Widget.Widget Msg
shown draw data =
    case data of
        Waiting ->
            Widget.skeleton 3

        Ready value ->
            draw value

        Broken why ->
            Widget.emptyState Widget.Unexpected "Не удалось прочитать" why []


view : Model -> Widget.Widget Msg
view model =
    let
        described change =
            case change of
                Flip key Widget.On ->
                    "Включить " ++ key

                Flip key Widget.Off ->
                    "Выключить " ++ key

                Roll key percent ->
                    "Раскатить " ++ key ++ " на " ++ String.fromInt percent ++ " %"

        outcome =
            case model.outcome of
                Quiet ->
                    []

                Asking change ->
                    [ Widget.loading Widget.Active (described change ++ ": ждёт подтверждения") ]

                Did change ->
                    [ Widget.notification Widget.Success "LaunchDarkly" (described change ++ ": готово") ]

                Refused change why ->
                    [ Widget.notification Widget.Error (described change) why ]

        linked one =
            case model.issues of
                Ready issues ->
                    issues |> List.filter (\issue -> issue.key == one.issue) |> List.head

                _ ->
                    Nothing

        rollout one =
            case one.state of
                Widget.Off ->
                    Widget.tag Widget.Gray "выключен"

                Widget.On ->
                    if one.rollout < 100 then
                        Widget.tag Widget.Purple (String.fromInt one.rollout ++ " %")

                    else
                        Widget.tag Widget.Green "100 %"

        counted flags pick =
            toFloat (List.length (List.filter pick flags))
    in
    Widget.screen "Флаги"
        (Widget.page
            { title = "Фича-флаги"
            , subtitle = "LaunchDarkly · kaiten · production"
            , actions = []
            , body =
                Widget.column
                    (outcome
                        ++ [ shown
                                (\flags ->
                                    Widget.dashboard
                                        [ Widget.metric "Флагов" (toFloat (List.length flags))
                                        , Widget.metric "Включено на всех" (counted flags (\one -> one.state == Widget.On && one.rollout == 100))
                                        , Widget.metric "Частичная раскатка" (counted flags (\one -> one.state == Widget.On && one.rollout < 100))
                                        , Widget.metric "Выключено" (counted flags (\one -> one.state == Widget.Off))
                                        ]
                                )
                                model.flags
                           , Widget.grid
                                [ ( 10
                                  , Widget.card "Флаги"
                                        (shown
                                            (\flags ->
                                                Widget.table [ "", "Флаг", "Раскатка", "Задача", "Статус задачи", "Изменён" ]
                                                    (List.map
                                                        (\one ->
                                                            [ Widget.toggle "" one.state (\state -> Run (Flip one.key state))
                                                            , Widget.column [ Widget.link one.name (Pick one.key), Widget.code one.key ]
                                                            , rollout one
                                                            , Widget.column
                                                                [ Widget.text one.issue
                                                                , linked one |> Maybe.map (\issue -> Widget.muted issue.summary) |> Maybe.withDefault (Widget.muted "")
                                                                ]
                                                            , linked one |> Maybe.map (\issue -> Widget.tag Widget.Blue issue.status) |> Maybe.withDefault (Widget.muted "—")
                                                            , Widget.muted one.updated
                                                            ]
                                                        )
                                                        flags
                                                    )
                                            )
                                            model.flags
                                        )
                                        []
                                  )
                                , ( 6
                                  , focused model
                                        |> Maybe.map
                                            (\one ->
                                                Widget.card one.name
                                                    (Widget.column
                                                        [ shown Widget.text model.about
                                                        , Widget.keyValue
                                                            [ ( "Ключ", one.key )
                                                            , ( "Раскатка", String.fromInt one.rollout ++ " %" )
                                                            , ( "Отвечает", one.maintainer )
                                                            , ( "Изменён", one.updated )
                                                            ]
                                                        , Widget.label ("Jira " ++ one.issue)
                                                        , linked one
                                                            |> Maybe.map
                                                                (\issue ->
                                                                    Widget.keyValue
                                                                        [ ( "Задача", issue.summary )
                                                                        , ( "Тип", issue.kind )
                                                                        , ( "Статус", issue.status )
                                                                        , ( "Исполнитель", issue.assignee )
                                                                        , ( "Приоритет", issue.priority )
                                                                        ]
                                                                )
                                                            |> Maybe.withDefault (Widget.emptyState Widget.NotFound one.issue "Задачи нет в спринте" [])
                                                        ]
                                                    )
                                                    [ Widget.toggle "Флаг" one.state (\state -> Run (Flip one.key state))
                                                    , Widget.menuButton "Раскатка"
                                                        (List.map (\percent -> ( String.fromInt percent ++ " %", Run (Roll one.key percent) )) [ 0, 10, 20, 50, 100 ])
                                                    ]
                                            )
                                        |> Maybe.withDefault (Widget.skeleton 6)
                                  )
                                ]
                           ]
                    )
            }
        )
