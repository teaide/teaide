module LinearIssues exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Linear
import Live
import Widget


type alias Issue =
    { id : String, title : String, status : String, priority : Int, assignee : Maybe String }


{-| The last status change asked of Linear and how it ended.
-}
type Outcome
    = Quiet
    | Pending String
    | Succeeded String
    | Failed String String


type alias Model =
    { teams : List String, statuses : Feed.Feed (List String), issues : Feed.Feed (List Issue), mine : Feed.Feed (List Issue), outcome : Outcome }


type Msg
    = GotTeams Json.Decode.Value
    | GotStatuses Json.Decode.Value
    | GotIssues Json.Decode.Value
    | GotMine Json.Decode.Value
    | Move String String
    | Changed String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { teams = [], statuses = Feed.Waiting, issues = Feed.Waiting, mine = Feed.Waiting, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Linear.listTeamsFeed (Json.Encode.object []) GotTeams
                        :: Linear.listIssuesFeed (Json.Encode.object [ ( "assignee", Json.Encode.string "me" ), ( "limit", Json.Encode.int 100 ) ]) GotMine
                        :: List.concatMap
                            (\team ->
                                [ Linear.listIssueStatusesFeed (Json.Encode.object [ ( "team", Json.Encode.string team ) ]) GotStatuses
                                , Linear.listIssuesFeed (Json.Encode.object [ ( "team", Json.Encode.string team ), ( "limit", Json.Encode.int 100 ) ]) GotIssues
                                ]
                            )
                            model.teams
                    )
        }


many : String -> Json.Decode.Decoder a -> Json.Decode.Decoder (List a)
many name decoder =
    Json.Decode.oneOf [ Json.Decode.field name (Json.Decode.list decoder), Json.Decode.list decoder ]


issues : Json.Decode.Value -> Feed.Feed (List Issue)
issues value =
    Feed.decode
        (many "issues"
            (Json.Decode.map5 Issue
                (Json.Decode.oneOf [ Json.Decode.field "identifier" Json.Decode.string, Json.Decode.field "id" Json.Decode.string ])
                (Json.Decode.field "title" Json.Decode.string)
                (Json.Decode.field "status" Json.Decode.string)
                (Json.Decode.oneOf [ Json.Decode.at [ "priority", "value" ] Json.Decode.int, Json.Decode.field "priority" Json.Decode.int, Json.Decode.succeed 0 ])
                (Json.Decode.oneOf [ Json.Decode.field "assignee" (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ])
            )
        )
        value


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotTeams value ->
            ( { model | teams = List.take 1 (Result.withDefault [] (Json.Decode.decodeValue (many "teams" (Json.Decode.field "id" Json.Decode.string)) value)) }, Cmd.none )

        GotStatuses value ->
            ( { model | statuses = Feed.decode (many "statuses" (Json.Decode.field "name" Json.Decode.string)) value }, Cmd.none )

        GotIssues value ->
            ( { model | issues = issues value }, Cmd.none )

        GotMine value ->
            ( { model | mine = issues value }, Cmd.none )

        Move id status ->
            ( { model | outcome = Pending (id ++ " → " ++ status) }
            , Live.attempt (Changed (id ++ " → " ++ status)) (Linear.saveIssue (Json.Encode.object [ ( "id", Json.Encode.string id ), ( "state", Json.Encode.string status ) ]))
            )

        Changed label (Ok _) ->
            ( { model | outcome = Succeeded label }, Cmd.none )

        Changed label (Err error) ->
            ( { model | outcome = Failed label error }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        priorityTag value =
            case value of
                1 ->
                    [ Widget.tag Widget.Red "Urgent" ]

                2 ->
                    [ Widget.tag Widget.Magenta "High" ]

                _ ->
                    []

        statuses =
            Feed.withDefault [] model.statuses

        card one =
            Widget.tile
                [ Widget.line (Widget.toned Widget.Accent one.id :: priorityTag one.priority)
                , Widget.text one.title
                , Widget.muted (Maybe.withDefault "Unassigned" one.assignee)
                , Widget.dropdown "Status" statuses one.status (Move one.id)
                ]

        shown draw feed =
            case feed of
                Feed.Waiting ->
                    Widget.skeleton 4

                Feed.Ready data ->
                    draw data

                Feed.Refused error ->
                    Widget.notification Widget.Error "Linear refused" (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error "Linear answered something unexpected" report
    in
    Widget.panel "Linear issues"
        ((case model.outcome of
            Quiet ->
                []

            Pending label ->
                [ Widget.loading Widget.Active label ]

            Succeeded label ->
                [ Widget.notification Widget.Success "Moved" label ]

            Failed label error ->
                [ Widget.notification Widget.Error label error ]
         )
            ++ [ Widget.tabs
                    [ ( "My issues"
                      , shown
                            (\list ->
                                Widget.table [ "Issue", "Title", "Status", "" ]
                                    (List.map (\one -> [ Widget.toned Widget.Accent one.id, Widget.text one.title, Widget.tag Widget.Blue one.status, Widget.line (priorityTag one.priority) ]) list)
                            )
                            model.mine
                      )
                    , ( "Team by status"
                      , shown
                            (\list ->
                                Widget.kanban
                                    (List.filterMap
                                        (\status ->
                                            case List.filter (\one -> one.status == status) list of
                                                [] ->
                                                    Nothing

                                                inside ->
                                                    Just { title = status, cards = List.map card inside }
                                        )
                                        statuses
                                    )
                            )
                            model.issues
                      )
                    ]
               ]
        )
