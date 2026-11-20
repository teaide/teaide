module LinearCycles exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Linear
import Live
import Widget


{-| Whether an issue's status counts as finished.
-}
type Progress
    = Open
    | Finished


{-| Whether a cycle is the one the team works in now.
-}
type Timing
    = Running
    | Elsewhen


type alias Issue =
    { id : String, title : String, status : String, progress : Progress, assignee : Maybe String, cycle : Maybe String }


type alias Cycle =
    { name : String, starts : String, ends : String, timing : Timing }


type alias Model =
    { teams : List String, cycles : Feed.Feed (List Cycle), issues : List Issue }


type Msg
    = GotTeams Json.Decode.Value
    | GotCycles Json.Decode.Value
    | GotIssues Json.Decode.Value


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { teams = [], cycles = Feed.Waiting, issues = [] }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Linear.listTeamsFeed (Json.Encode.object []) GotTeams
                        :: List.concatMap
                            (\team ->
                                [ Linear.listCyclesFeed (Json.Encode.object [ ( "teamId", Json.Encode.string team ) ]) GotCycles
                                , Linear.listIssuesFeed (Json.Encode.object [ ( "team", Json.Encode.string team ), ( "limit", Json.Encode.int 100 ) ]) GotIssues
                                ]
                            )
                            model.teams
                    )
        }


many : String -> Json.Decode.Decoder a -> Json.Decode.Decoder (List a)
many name decoder =
    Json.Decode.oneOf [ Json.Decode.field name (Json.Decode.list decoder), Json.Decode.list decoder ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        text name =
            Json.Decode.field name Json.Decode.string

        optional name =
            Json.Decode.oneOf [ Json.Decode.field name (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ]
    in
    case msg of
        GotTeams value ->
            ( { model | teams = List.take 1 (Result.withDefault [] (Json.Decode.decodeValue (many "teams" (text "id")) value)) }, Cmd.none )

        GotCycles value ->
            ( { model
                | cycles =
                    Feed.decode
                        (many "cycles"
                            (Json.Decode.map4 Cycle
                                (Json.Decode.oneOf [ text "name", Json.Decode.map (\number -> "Cycle " ++ String.fromInt number) (Json.Decode.field "number" Json.Decode.int) ])
                                (text "startsAt")
                                (text "endsAt")
                                (Json.Decode.oneOf
                                    [ Json.Decode.field "isActive" Json.Decode.bool
                                        |> Json.Decode.map
                                            (\active ->
                                                if active then
                                                    Running

                                                else
                                                    Elsewhen
                                            )
                                    , Json.Decode.succeed Elsewhen
                                    ]
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotIssues value ->
            ( { model
                | issues =
                    Result.withDefault model.issues
                        (Json.Decode.decodeValue
                            (many "issues"
                                (Json.Decode.map6 Issue
                                    (Json.Decode.oneOf [ text "identifier", text "id" ])
                                    (text "title")
                                    (text "status")
                                    (Json.Decode.oneOf
                                        [ text "statusType"
                                            |> Json.Decode.map
                                                (\kind ->
                                                    if kind == "completed" then
                                                        Finished

                                                    else
                                                        Open
                                                )
                                        , Json.Decode.succeed Open
                                        ]
                                    )
                                    (optional "assignee")
                                    (optional "cycle")
                                )
                            )
                            value
                        )
              }
            , Cmd.none
            )


view : Model -> Widget.Widget Msg
view model =
    Widget.panel "Linear cycles"
        [ case model.cycles of
            Feed.Waiting ->
                Widget.skeleton 4

            Feed.Ready cycles ->
                Widget.accordionWith
                    (List.map
                        (\cycle ->
                            let
                                inside =
                                    List.filter (\one -> one.cycle == Just cycle.name) model.issues

                                done =
                                    List.length (List.filter (\one -> one.progress == Finished) inside)
                            in
                            { label =
                                cycle.name
                                    ++ (case cycle.timing of
                                            Running ->
                                                " · current"

                                            Elsewhen ->
                                                ""
                                       )
                            , aside = [ Widget.tag Widget.Gray (String.fromInt done ++ " of " ++ String.fromInt (List.length inside) ++ " done") ]
                            , body =
                                Widget.column
                                    [ Widget.muted (String.left 10 cycle.starts ++ " – " ++ String.left 10 cycle.ends)
                                    , Widget.progress "Completed" done (List.length inside)
                                    , Widget.table [ "Issue", "Title", "Status", "Assignee" ]
                                        (List.map
                                            (\one -> [ Widget.toned Widget.Accent one.id, Widget.text one.title, Widget.tag Widget.Blue one.status, Widget.text (Maybe.withDefault "Unassigned" one.assignee) ])
                                            inside
                                        )
                                    ]
                            }
                        )
                        cycles
                    )

            Feed.Refused error ->
                Widget.notification Widget.Error "Linear refused" (Json.Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "Linear answered something unexpected" report
        ]
