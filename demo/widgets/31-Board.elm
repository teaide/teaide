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
    { sites : List String, issues : Feed (List Issue), move : Move }


type Msg
    = GotSites Json.Decode.Value
    | Got Json.Decode.Value
    | Move String String
    | Offered String String (Result String Json.Decode.Value)
    | Moved (Result String Json.Decode.Value)
    | Reread (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { sites = [], issues = Waiting, move = Still }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Jira.getAccessibleAtlassianResourcesFeed (Json.Encode.object []) GotSites
                        :: List.map (\cloud -> Jira.searchJiraIssuesUsingJqlFeed (sprint cloud) Got) (List.take 1 model.sites)
                    )
        }


sprint : String -> Json.Encode.Value
sprint cloud =
    Json.Encode.object
        [ ( "cloudId", Json.Encode.string cloud )
        , ( "jql", Json.Encode.string "sprint in openSprints() AND sprint not in futureSprints() ORDER BY rank" )
        , ( "fields", Json.Encode.list Json.Encode.string [ "summary", "status", "issuetype", "priority", "assignee", "customfield_10016" ] )
        , ( "maxResults", Json.Encode.int 100 )
        ]


site : Model -> List ( String, Json.Encode.Value )
site model =
    List.map (\cloud -> ( "cloudId", Json.Encode.string cloud )) (List.take 1 model.sites)


reread : Model -> Cmd Msg
reread model =
    Cmd.batch (List.map (\cloud -> Live.attempt Reread (Jira.searchJiraIssuesUsingJql (sprint cloud))) (List.take 1 model.sites))


statuses : List String
statuses =
    [ "To Do", "In Progress", "In Review", "Testing", "Done" ]


received : Json.Decode.Value -> Feed (List Issue)
received value =
    case
        Json.Decode.decodeValue
            (Json.Decode.field "issues"
                (Json.Decode.list
                    (Json.Decode.map7 Issue
                        (Json.Decode.field "key" Json.Decode.string)
                        (Json.Decode.at [ "fields", "issuetype", "name" ] Json.Decode.string)
                        (Json.Decode.at [ "fields", "summary" ] Json.Decode.string)
                        (Json.Decode.at [ "fields", "status", "name" ] Json.Decode.string)
                        (Json.Decode.at [ "fields", "assignee" ] (Json.Decode.nullable (Json.Decode.field "displayName" Json.Decode.string)) |> Json.Decode.map (Maybe.withDefault "Unassigned"))
                        (Json.Decode.at [ "fields", "priority", "name" ] Json.Decode.string)
                        (Json.Decode.at [ "fields", "customfield_10016" ] (Json.Decode.nullable Json.Decode.float) |> Json.Decode.map (Maybe.withDefault 0 >> round))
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
        GotSites value ->
            ( { model | sites = Result.withDefault [] (Json.Decode.decodeValue (Json.Decode.list (Json.Decode.field "id" Json.Decode.string)) value) }, Cmd.none )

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
            , Live.attempt (Offered key status) (Jira.listJiraIssueTransitions (Json.Encode.object (site model ++ [ ( "issueIdOrKey", Json.Encode.string key ) ])))
            )

        Offered key status (Ok value) ->
            case
                Json.Decode.decodeValue
                    (Json.Decode.field "transitions" (Json.Decode.list (Json.Decode.map2 Tuple.pair (Json.Decode.field "id" Json.Decode.string) (Json.Decode.at [ "to", "name" ] Json.Decode.string))))
                    value
                    |> Result.withDefault []
                    |> List.filter (\( _, target ) -> target == status)
                    |> List.head
            of
                Just ( id, _ ) ->
                    ( model
                    , Live.attempt Moved
                        (Jira.transitionJiraIssue
                            (Json.Encode.object (site model ++ [ ( "issueIdOrKey", Json.Encode.string key ), ( "transition", Json.Encode.object [ ( "id", Json.Encode.string id ) ] ) ]))
                        )
                    )

                Nothing ->
                    ( { model | move = Refused ("Not moved: " ++ key) ("no transition to " ++ status) }, reread model )

        Offered key _ (Err error) ->
            ( { model | move = Refused ("Not moved: " ++ key) error }, reread model )

        Moved (Ok _) ->
            ( { model | move = Still }, reread model )

        Moved (Err error) ->
            case model.move of
                Moving key _ ->
                    ( { model | move = Refused ("Not moved: " ++ key) error }, reread model )

                _ ->
                    ( { model | move = Refused "Not moved" error }, Cmd.none )

        Reread (Ok value) ->
            ( { model | issues = received value }, Cmd.none )

        Reread (Err _) ->
            ( model, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    case model.issues of
        Waiting ->
            Widget.panel "Sprint board" [ Widget.skeleton 6 ]

        Broken error ->
            Widget.panel "Sprint board" [ Widget.notification Widget.Error "Jira did not respond" error ]

        Ready issues ->
            let
                kindTag kind =
                    case kind of
                        "Bug" ->
                            Widget.tag Widget.Red "Bug"

                        "Story" ->
                            Widget.tag Widget.Green "Story"

                        _ ->
                            Widget.tag Widget.Blue "Task"

                priorityTag priority =
                    case priority of
                        "Critical" ->
                            [ Widget.tag Widget.Magenta priority ]

                        "High" ->
                            [ Widget.tag Widget.Purple priority ]

                        _ ->
                            []

                card issue =
                    Widget.tile
                        [ Widget.line ([ kindTag issue.kind, Widget.toned Widget.Accent issue.key ] ++ priorityTag issue.priority)
                        , Widget.text issue.summary
                        , Widget.line [ Widget.avatar issue.assignee, Widget.muted (issue.assignee ++ " · " ++ String.fromInt issue.points ++ " SP") ]
                        , Widget.dropdown "Status" statuses issue.status (Move issue.key)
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
                                    [ Widget.muted "empty" ]

                                else
                                    List.map card cards
                               )
                        )

                done =
                    List.sum (List.map .points (List.filter (\issue -> issue.status == "Done") issues))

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
            Widget.panel "Sprint board"
                ([ Widget.progress "Done" done total ]
                    ++ banner
                    ++ [ Widget.columns (List.map lane statuses) ]
                )
