module JiraBoard exposing (main)

import Feed
import Jira
import Json.Decode
import Json.Encode
import Live
import Widget


{-| Jira's status categories, which order a board's columns.
-}
type Category
    = Fresh
    | Underway
    | Finished


type alias Status =
    { name : String, category : Category }


type alias Issue =
    { key : String, summary : String, kind : String, status : Status, priority : String, assignee : String, points : Maybe Float }


type alias Transition =
    { id : String, to : String }


{-| The last move asked of Jira and how it ended.
-}
type Outcome
    = Quiet
    | Pending String
    | Succeeded String
    | Failed String String


type alias Model =
    { sites : List String, board : Feed.Feed (List Issue), outcome : Outcome }


type Msg
    = GotSites Json.Decode.Value
    | GotBoard Json.Decode.Value
    | Move String String
    | Offered String String (Result String Json.Decode.Value)
    | Changed String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { sites = [], board = Feed.Waiting, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Jira.getAccessibleAtlassianResourcesFeed (Json.Encode.object []) GotSites
                        :: List.map
                            (\cloud ->
                                Jira.searchJiraIssuesUsingJqlFeed
                                    (Json.Encode.object
                                        [ ( "cloudId", Json.Encode.string cloud )
                                        , ( "jql", Json.Encode.string "sprint in openSprints() AND sprint not in futureSprints() ORDER BY rank" )
                                        , ( "fields", Json.Encode.list Json.Encode.string [ "summary", "status", "issuetype", "priority", "assignee", "customfield_10016" ] )
                                        , ( "maxResults", Json.Encode.int 100 )
                                        ]
                                    )
                                    GotBoard
                            )
                            model.sites
                    )
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        keyed key =
            List.map (\cloud -> ( "cloudId", Json.Encode.string cloud )) model.sites ++ [ ( "issueIdOrKey", Json.Encode.string key ) ]
    in
    case msg of
        GotSites value ->
            ( { model | sites = List.take 1 (Result.withDefault [] (Json.Decode.decodeValue (Json.Decode.list (Json.Decode.field "id" Json.Decode.string)) value)) }, Cmd.none )

        GotBoard value ->
            ( { model
                | board =
                    Feed.decode
                        (Json.Decode.field "issues"
                            (Json.Decode.list
                                (Json.Decode.map7 Issue
                                    (Json.Decode.field "key" Json.Decode.string)
                                    (Json.Decode.at [ "fields", "summary" ] Json.Decode.string)
                                    (Json.Decode.at [ "fields", "issuetype", "name" ] Json.Decode.string)
                                    (Json.Decode.at [ "fields", "status" ]
                                        (Json.Decode.map2 Status
                                            (Json.Decode.field "name" Json.Decode.string)
                                            (Json.Decode.at [ "statusCategory", "key" ] Json.Decode.string
                                                |> Json.Decode.map
                                                    (\key ->
                                                        case key of
                                                            "done" ->
                                                                Finished

                                                            "indeterminate" ->
                                                                Underway

                                                            _ ->
                                                                Fresh
                                                    )
                                            )
                                        )
                                    )
                                    (Json.Decode.oneOf [ Json.Decode.at [ "fields", "priority", "name" ] Json.Decode.string, Json.Decode.succeed "" ])
                                    (Json.Decode.oneOf
                                        [ Json.Decode.at [ "fields", "assignee" ] (Json.Decode.nullable (Json.Decode.field "displayName" Json.Decode.string))
                                            |> Json.Decode.map (Maybe.withDefault "Unassigned")
                                        , Json.Decode.succeed "Unassigned"
                                        ]
                                    )
                                    (Json.Decode.oneOf [ Json.Decode.at [ "fields", "customfield_10016" ] (Json.Decode.nullable Json.Decode.float), Json.Decode.succeed Nothing ])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Move key target ->
            ( { model | outcome = Pending (key ++ " → " ++ target) }, Live.attempt (Offered key target) (Jira.listJiraIssueTransitions (Json.Encode.object (keyed key))) )

        Offered key target (Ok value) ->
            case
                Json.Decode.decodeValue (Json.Decode.field "transitions" (Json.Decode.list (Json.Decode.map2 Transition (Json.Decode.field "id" Json.Decode.string) (Json.Decode.at [ "to", "name" ] Json.Decode.string)))) value
                    |> Result.withDefault []
                    |> List.filter (\transition -> transition.to == target)
                    |> List.head
            of
                Just transition ->
                    ( model
                    , Live.attempt (Changed (key ++ " → " ++ target))
                        (Jira.transitionJiraIssue (Json.Encode.object (keyed key ++ [ ( "transition", Json.Encode.object [ ( "id", Json.Encode.string transition.id ) ] ) ])))
                    )

                Nothing ->
                    ( { model | outcome = Failed (key ++ " → " ++ target) "No transition leads there" }, Cmd.none )

        Offered key target (Err error) ->
            ( { model | outcome = Failed (key ++ " → " ++ target) error }, Cmd.none )

        Changed label (Ok _) ->
            ( { model | outcome = Succeeded label }, Cmd.none )

        Changed label (Err error) ->
            ( { model | outcome = Failed label error }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        notice =
            case model.outcome of
                Quiet ->
                    []

                Pending label ->
                    [ Widget.loading Widget.Active label ]

                Succeeded label ->
                    [ Widget.notification Widget.Success "Moved" label ]

                Failed label error ->
                    [ Widget.notification Widget.Error label error ]

        kindTag kind =
            case kind of
                "Bug" ->
                    Widget.tag Widget.Red kind

                "Story" ->
                    Widget.tag Widget.Green kind

                _ ->
                    Widget.tag Widget.Blue kind

        priorityTag priority =
            case priority of
                "Critical" ->
                    [ Widget.tag Widget.Magenta priority ]

                "Highest" ->
                    [ Widget.tag Widget.Magenta priority ]

                "High" ->
                    [ Widget.tag Widget.Purple priority ]

                _ ->
                    []

        board list =
            let
                columns =
                    List.foldl
                        (\one seen ->
                            if List.any (\other -> other.name == one.status.name) seen then
                                seen

                            else
                                seen ++ [ one.status ]
                        )
                        []
                        list
                        |> List.sortBy
                            (\one ->
                                ( case one.category of
                                    Fresh ->
                                        0

                                    Underway ->
                                        1

                                    Finished ->
                                        2
                                , one.name
                                )
                            )

                card one =
                    Widget.tile
                        [ Widget.line ([ kindTag one.kind, Widget.toned Widget.Accent one.key ] ++ priorityTag one.priority)
                        , Widget.text one.summary
                        , Widget.line [ Widget.avatar one.assignee, Widget.muted (one.assignee ++ " · " ++ Maybe.withDefault "–" (Maybe.map (\value -> String.fromInt (round value)) one.points) ++ " pts") ]
                        , Widget.dropdown "Status" (List.map .name columns) one.status.name (Move one.key)
                        ]
            in
            Widget.column
                [ Widget.progress "Story points done"
                    (round (List.sum (List.filterMap .points (List.filter (\one -> one.status.category == Finished) list))))
                    (round (List.sum (List.filterMap .points list)))
                , Widget.kanban (List.map (\column -> { title = column.name, cards = List.map card (List.filter (\one -> one.status.name == column.name) list) }) columns)
                ]
    in
    Widget.panel "Jira board"
        (notice
            ++ [ case model.board of
                    Feed.Waiting ->
                        Widget.skeleton 6

                    Feed.Ready list ->
                        board list

                    Feed.Refused error ->
                        Widget.notification Widget.Error "Jira refused" (Json.Encode.encode 0 error)

                    Feed.Garbled report ->
                        Widget.notification Widget.Error "Jira answered something unexpected" report
               ]
        )
