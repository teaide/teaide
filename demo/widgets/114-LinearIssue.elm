module LinearIssue exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Linear
import Live
import Widget


type alias Pick =
    { id : String, title : String }


type alias Detail =
    { id : String, title : String, status : String, priority : Int, assignee : Maybe String, project : Maybe String, cycle : Maybe String, description : String }


type alias Note =
    { author : String, created : String, body : String }


{-| Which issue the page shows: the most urgent open one, or one the person picked.
-}
type Focus
    = Urgent
    | Picked String


{-| The last change asked of Linear and how it ended.
-}
type Outcome
    = Quiet
    | Pending String
    | Succeeded String
    | Failed String String


type alias Model =
    { teams : List String
    , open : List Pick
    , statuses : List String
    , users : List String
    , focus : Focus
    , detail : Feed.Feed Detail
    , notes : Feed.Feed (List Note)
    , outcome : Outcome
    }


type Msg
    = GotTeams Json.Decode.Value
    | GotOpen Json.Decode.Value
    | GotStatuses Json.Decode.Value
    | GotUsers Json.Decode.Value
    | GotDetail Json.Decode.Value
    | GotNotes Json.Decode.Value
    | Focus String
    | Save String String (List ( String, Json.Encode.Value ))
    | Reply String String
    | Changed String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { teams = [], open = [], statuses = [], users = [], focus = Urgent, detail = Feed.Waiting, notes = Feed.Waiting, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Linear.listTeamsFeed (Json.Encode.object []) GotTeams
                        :: Linear.listUsersFeed (Json.Encode.object []) GotUsers
                        :: List.concatMap
                            (\team ->
                                [ Linear.listIssueStatusesFeed (Json.Encode.object [ ( "team", Json.Encode.string team ) ]) GotStatuses
                                , Linear.listIssuesFeed (Json.Encode.object [ ( "team", Json.Encode.string team ), ( "limit", Json.Encode.int 100 ) ]) GotOpen
                                ]
                            )
                            model.teams
                        ++ List.concatMap
                            (\id ->
                                [ Linear.getIssueFeed (Json.Encode.object [ ( "id", Json.Encode.string id ) ]) GotDetail
                                , Linear.listCommentsFeed (Json.Encode.object [ ( "issueId", Json.Encode.string id ) ]) GotNotes
                                ]
                            )
                            (List.filterMap identity [ focused model ])
                    )
        }


focused : Model -> Maybe String
focused model =
    case model.focus of
        Picked id ->
            Just id

        Urgent ->
            List.head (List.map .id model.open)


many : String -> Json.Decode.Decoder a -> Json.Decode.Decoder (List a)
many name decoder =
    Json.Decode.oneOf [ Json.Decode.field name (Json.Decode.list decoder), Json.Decode.list decoder ]


priorities : List String
priorities =
    [ "No priority", "Urgent", "High", "Medium", "Low" ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        text name =
            Json.Decode.field name Json.Decode.string

        optional name =
            Json.Decode.oneOf [ Json.Decode.field name (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ]

        identifier =
            Json.Decode.oneOf [ text "identifier", text "id" ]

        priority =
            Json.Decode.oneOf [ Json.Decode.at [ "priority", "value" ] Json.Decode.int, Json.Decode.field "priority" Json.Decode.int, Json.Decode.succeed 0 ]

        listed decoder fallback value =
            Result.withDefault fallback (Json.Decode.decodeValue decoder value)
    in
    case msg of
        GotTeams value ->
            ( { model | teams = List.take 1 (listed (many "teams" (text "id")) [] value) }, Cmd.none )

        GotOpen value ->
            ( { model
                | open =
                    listed
                        (many "issues"
                            (Json.Decode.map4 (\id title rank kind -> ( ( kind, rank ), Pick id title ))
                                identifier
                                (text "title")
                                (Json.Decode.map
                                    (\value_ ->
                                        if value_ == 0 then
                                            5

                                        else
                                            value_
                                    )
                                    priority
                                )
                                (Json.Decode.oneOf [ text "statusType", Json.Decode.succeed "unstarted" ])
                            )
                        )
                        []
                        value
                        |> List.filter (\( ( kind, _ ), _ ) -> kind /= "completed" && kind /= "canceled")
                        |> List.sortBy (\( ( _, rank ), _ ) -> rank)
                        |> List.map Tuple.second
              }
            , Cmd.none
            )

        GotStatuses value ->
            ( { model | statuses = listed (many "statuses" (text "name")) model.statuses value }, Cmd.none )

        GotUsers value ->
            ( { model | users = listed (many "users" (text "name")) model.users value }, Cmd.none )

        GotDetail value ->
            ( { model
                | detail =
                    Feed.decode
                        (Json.Decode.map8 Detail
                            identifier
                            (text "title")
                            (text "status")
                            priority
                            (optional "assignee")
                            (optional "project")
                            (optional "cycle")
                            (Json.Decode.oneOf [ text "description", Json.Decode.succeed "" ])
                        )
                        value
              }
            , Cmd.none
            )

        GotNotes value ->
            ( { model
                | notes =
                    Feed.decode
                        (many "comments"
                            (Json.Decode.map3 Note
                                (Json.Decode.oneOf [ Json.Decode.at [ "author", "name" ] Json.Decode.string, Json.Decode.at [ "user", "name" ] Json.Decode.string, text "author", Json.Decode.succeed "" ])
                                (text "createdAt")
                                (text "body")
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Focus id ->
            ( { model | focus = Picked id, detail = Feed.Waiting, notes = Feed.Waiting }, Cmd.none )

        Save id label changes ->
            ( { model | outcome = Pending label }
            , Live.attempt (Changed label) (Linear.saveIssue (Json.Encode.object (( "id", Json.Encode.string id ) :: changes)))
            )

        Reply id body ->
            ( { model | outcome = Pending ("Comment on " ++ id) }
            , Live.attempt (Changed ("Comment on " ++ id)) (Linear.saveComment (Json.Encode.object [ ( "issueId", Json.Encode.string id ), ( "body", Json.Encode.string body ) ]))
            )

        Changed label (Ok _) ->
            ( { model | outcome = Succeeded label }, Cmd.none )

        Changed label (Err error) ->
            ( { model | outcome = Failed label error }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        label one =
            one.id ++ " · " ++ one.title

        page one =
            Widget.column
                [ Widget.heading (one.id ++ " · " ++ one.title)
                , Widget.dropdown "Status" model.statuses one.status (\choice -> Save one.id (one.id ++ " → " ++ choice) [ ( "state", Json.Encode.string choice ) ])
                , Widget.dropdown "Priority"
                    priorities
                    (Maybe.withDefault "No priority" (List.head (List.drop one.priority priorities)))
                    (\choice ->
                        Save one.id
                            (one.id ++ " priority → " ++ choice)
                            [ ( "priority"
                              , Json.Encode.int (List.indexedMap Tuple.pair priorities |> List.filter (\( _, name ) -> name == choice) |> List.map Tuple.first |> List.head |> Maybe.withDefault 0)
                              )
                            ]
                    )
                , Widget.dropdown "Assignee"
                    ("Unassigned" :: model.users)
                    (Maybe.withDefault "Unassigned" one.assignee)
                    (\choice ->
                        Save one.id
                            (one.id ++ " assignee → " ++ choice)
                            [ ( "assignee"
                              , if choice == "Unassigned" then
                                    Json.Encode.null

                                else
                                    Json.Encode.string choice
                              )
                            ]
                    )
                , Widget.keyValue [ ( "Project", Maybe.withDefault "–" one.project ), ( "Cycle", Maybe.withDefault "–" one.cycle ) ]
                , Widget.details "Description" (Widget.column (List.map Widget.text (String.lines one.description)))
                , Widget.label "Comments"
                , case model.notes of
                    Feed.Ready notes ->
                        Widget.feed (List.map (\note -> { title = note.author, text = note.body, meta = String.left 16 (String.replace "T" " " note.created) }) notes)

                    _ ->
                        Widget.skeleton 2
                , Widget.textArea "Leave a comment, ⌘↵ to send" (Reply one.id)
                ]
    in
    Widget.panel "Linear issue"
        ((case model.outcome of
            Quiet ->
                []

            Pending text ->
                [ Widget.loading Widget.Active text ]

            Succeeded text ->
                [ Widget.notification Widget.Success "Saved" text ]

            Failed text error ->
                [ Widget.notification Widget.Error text error ]
         )
            ++ [ Widget.comboBox "Issue"
                    (List.map label model.open)
                    (focused model |> Maybe.map (\id -> List.filter (\one -> one.id == id) model.open |> List.head |> Maybe.map label |> Maybe.withDefault id) |> Maybe.withDefault "")
                    (\choice -> Focus (Maybe.withDefault choice (List.head (String.split " · " choice))))
               , case model.detail of
                    Feed.Waiting ->
                        Widget.skeleton 6

                    Feed.Ready one ->
                        page one

                    Feed.Refused error ->
                        Widget.notification Widget.Error "Linear refused" (Json.Encode.encode 0 error)

                    Feed.Garbled report ->
                        Widget.notification Widget.Error "Linear answered something unexpected" report
               ]
        )
