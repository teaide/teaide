module Sprint exposing (main)

import Jira
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Issue =
    { key : String, summary : String, status : String, assignee : String }


type alias Model =
    { sites : List String, issues : List Issue }


type Msg
    = GotSites Json.Decode.Value
    | Got Json.Decode.Value
    | Done String
    | Offered String (Result String Json.Decode.Value)
    | Moved (Result String Json.Decode.Value)


main =
    Live.program
        { init = ( { sites = [], issues = [] }, Cmd.none )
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
                                        , ( "fields", Json.Encode.list Json.Encode.string [ "summary", "status", "assignee" ] )
                                        ]
                                    )
                                    Got
                            )
                            (List.take 1 model.sites)
                    )
        }


site : Model -> List ( String, Json.Encode.Value )
site model =
    List.map (\cloud -> ( "cloudId", Json.Encode.string cloud )) (List.take 1 model.sites)


update msg model =
    case msg of
        GotSites value ->
            ( { model | sites = Result.withDefault [] (Json.Decode.decodeValue (Json.Decode.list (Json.Decode.field "id" Json.Decode.string)) value) }, Cmd.none )

        Got value ->
            ( { model
                | issues =
                    Result.withDefault []
                        (Json.Decode.decodeValue
                            (Json.Decode.field "issues"
                                (Json.Decode.list
                                    (Json.Decode.map4 Issue
                                        (Json.Decode.field "key" Json.Decode.string)
                                        (Json.Decode.at [ "fields", "summary" ] Json.Decode.string)
                                        (Json.Decode.at [ "fields", "status", "name" ] Json.Decode.string)
                                        (Json.Decode.at [ "fields", "assignee" ] (Json.Decode.nullable (Json.Decode.field "displayName" Json.Decode.string)) |> Json.Decode.map (Maybe.withDefault "Unassigned"))
                                    )
                                )
                            )
                            value
                        )
              }
            , Cmd.none
            )

        Done key ->
            ( model, Live.attempt (Offered key) (Jira.listJiraIssueTransitions (Json.Encode.object (site model ++ [ ( "issueIdOrKey", Json.Encode.string key ) ]))) )

        Offered key (Ok value) ->
            ( model
            , Json.Decode.decodeValue
                (Json.Decode.field "transitions" (Json.Decode.list (Json.Decode.map2 Tuple.pair (Json.Decode.field "id" Json.Decode.string) (Json.Decode.at [ "to", "statusCategory", "key" ] Json.Decode.string))))
                value
                |> Result.withDefault []
                |> List.filter (\( _, category ) -> category == "done")
                |> List.head
                |> Maybe.map
                    (\( id, _ ) ->
                        Live.attempt Moved
                            (Jira.transitionJiraIssue
                                (Json.Encode.object (site model ++ [ ( "issueIdOrKey", Json.Encode.string key ), ( "transition", Json.Encode.object [ ( "id", Json.Encode.string id ) ] ) ]))
                            )
                    )
                |> Maybe.withDefault Cmd.none
            )

        Offered _ (Err _) ->
            ( model, Cmd.none )

        Moved _ ->
            ( model, Cmd.none )


view model =
    Widget.panel "Sprint"
        [ Widget.table [ "Issue", "Status", "Who", "" ]
            (List.map
                (\issue ->
                    [ Widget.text (issue.key ++ " " ++ issue.summary)
                    , Widget.muted issue.status
                    , Widget.muted issue.assignee
                    , Widget.button "Done" (Done issue.key)
                    ]
                )
                model.issues
            )
        ]
