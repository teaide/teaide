module JiraCreate exposing (main)

import Feed
import Jira
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Person =
    { account : String, name : String }


type alias Sprint =
    { id : Int, name : String }


type alias Known =
    { assignee : Maybe Person, sprint : Maybe Sprint }


type alias Draft =
    { project : String, kind : String, summary : String, description : String, assignee : String, sprint : String }


{-| The last issue asked for and how it ended.
-}
type Outcome
    = Quiet
    | Pending String
    | Succeeded String
    | Failed String String


type alias Model =
    { sites : List String, projects : Feed.Feed (List String), known : List Known, draft : Draft, outcome : Outcome }


type Msg
    = GotSites Json.Decode.Value
    | GotProjects Json.Decode.Value
    | GotKnown Json.Decode.Value
    | Draw Draft
    | Create
    | Created (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { sites = []
              , projects = Feed.Waiting
              , known = []
              , draft = { project = "", kind = "Task", summary = "", description = "", assignee = "Unassigned", sprint = "Backlog" }
              , outcome = Quiet
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Jira.getAccessibleAtlassianResourcesFeed (Json.Encode.object []) GotSites
                        :: List.concatMap
                            (\cloud ->
                                [ Jira.listJiraProjectsFeed (Json.Encode.object [ ( "cloudId", Json.Encode.string cloud ) ]) GotProjects
                                , Jira.searchJiraIssuesUsingJqlFeed
                                    (Json.Encode.object
                                        [ ( "cloudId", Json.Encode.string cloud )
                                        , ( "jql", Json.Encode.string "sprint in openSprints() ORDER BY rank" )
                                        , ( "fields", Json.Encode.list Json.Encode.string [ "assignee", "customfield_10020" ] )
                                        , ( "maxResults", Json.Encode.int 100 )
                                        ]
                                    )
                                    GotKnown
                                ]
                            )
                            model.sites
                    )
        }


people : Model -> List Person
people model =
    List.foldl
        (\one seen ->
            if List.any (\other -> other.account == one.account) seen then
                seen

            else
                seen ++ [ one ]
        )
        []
        (List.filterMap .assignee model.known)


sprints : Model -> List Sprint
sprints model =
    List.foldl
        (\one seen ->
            if List.any (\other -> other.id == one.id) seen then
                seen

            else
                seen ++ [ one ]
        )
        []
        (List.filterMap .sprint model.known)


project : Model -> String
project model =
    if String.isEmpty model.draft.project then
        Maybe.withDefault "" (List.head (Feed.withDefault [] model.projects))

    else
        model.draft.project


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotSites value ->
            ( { model | sites = List.take 1 (Result.withDefault [] (Json.Decode.decodeValue (Json.Decode.list (Json.Decode.field "id" Json.Decode.string)) value)) }, Cmd.none )

        GotProjects value ->
            ( { model | projects = Feed.decode (Json.Decode.field "values" (Json.Decode.list (Json.Decode.field "key" Json.Decode.string))) value }, Cmd.none )

        GotKnown value ->
            ( { model
                | known =
                    Result.withDefault model.known
                        (Json.Decode.decodeValue
                            (Json.Decode.field "issues"
                                (Json.Decode.list
                                    (Json.Decode.map2 Known
                                        (Json.Decode.oneOf
                                            [ Json.Decode.at [ "fields", "assignee" ]
                                                (Json.Decode.nullable (Json.Decode.map2 Person (Json.Decode.field "accountId" Json.Decode.string) (Json.Decode.field "displayName" Json.Decode.string)))
                                            , Json.Decode.succeed Nothing
                                            ]
                                        )
                                        (Json.Decode.oneOf
                                            [ Json.Decode.at [ "fields", "customfield_10020" ]
                                                (Json.Decode.nullable
                                                    (Json.Decode.list
                                                        (Json.Decode.map3 (\id name state -> ( Sprint id name, state ))
                                                            (Json.Decode.field "id" Json.Decode.int)
                                                            (Json.Decode.field "name" Json.Decode.string)
                                                            (Json.Decode.field "state" Json.Decode.string)
                                                        )
                                                    )
                                                )
                                                |> Json.Decode.map (Maybe.withDefault [] >> List.filter (\( _, state ) -> state /= "closed") >> List.reverse >> List.head >> Maybe.map Tuple.first)
                                            , Json.Decode.succeed Nothing
                                            ]
                                        )
                                    )
                                )
                            )
                            value
                        )
              }
            , Cmd.none
            )

        Draw draft ->
            ( { model | draft = draft }, Cmd.none )

        Create ->
            let
                draft =
                    model.draft
            in
            if String.isEmpty (String.trim draft.summary) then
                ( { model | outcome = Failed "Not created" "An issue needs a summary" }, Cmd.none )

            else
                ( { model | outcome = Pending ("Creating " ++ draft.summary) }
                , Live.attempt Created
                    (Jira.createJiraIssue
                        (Json.Encode.object
                            (List.map (\cloud -> ( "cloudId", Json.Encode.string cloud )) model.sites
                                ++ [ ( "projectKey", Json.Encode.string (project model) )
                                   , ( "issueTypeName", Json.Encode.string draft.kind )
                                   , ( "summary", Json.Encode.string draft.summary )
                                   , ( "description", Json.Encode.string draft.description )
                                   , ( "additional_fields"
                                     , Json.Encode.object (sprints model |> List.filter (\one -> one.name == draft.sprint) |> List.map (\one -> ( "customfield_10020", Json.Encode.int one.id )))
                                     )
                                   ]
                                ++ (people model |> List.filter (\one -> one.name == draft.assignee) |> List.map (\one -> ( "assignee_account_id", Json.Encode.string one.account )))
                            )
                        )
                    )
                )

        Created (Ok value) ->
            ( { model
                | outcome = Succeeded (Result.withDefault "Created" (Json.Decode.decodeValue (Json.Decode.field "key" Json.Decode.string) value) ++ " · " ++ model.draft.summary)
                , draft = { project = model.draft.project, kind = model.draft.kind, summary = "", description = "", assignee = "Unassigned", sprint = "Backlog" }
              }
            , Cmd.none
            )

        Created (Err error) ->
            ( { model | outcome = Failed ("Not created: " ++ model.draft.summary) error }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        draft =
            model.draft
    in
    Widget.panel "Create Jira issue"
        ((case model.outcome of
            Quiet ->
                []

            Pending label ->
                [ Widget.loading Widget.Active label ]

            Succeeded label ->
                [ Widget.notification Widget.Success "Created" label ]

            Failed label error ->
                [ Widget.notification Widget.Error label error ]
         )
            ++ [ Widget.form
                    [ Widget.dropdown "Project" (Feed.withDefault [] model.projects) (project model) (\choice -> Draw { draft | project = choice })
                    , Widget.dropdown "Issue type" [ "Story", "Task", "Bug" ] draft.kind (\choice -> Draw { draft | kind = choice })
                    , Widget.textInput "Summary" "What needs doing" (\typed -> Draw { draft | summary = typed })
                    , Widget.textInput "Description" "Details, steps, links" (\typed -> Draw { draft | description = typed })
                    , Widget.dropdown "Assignee" ("Unassigned" :: List.map .name (people model)) draft.assignee (\choice -> Draw { draft | assignee = choice })
                    , Widget.dropdown "Sprint" (List.map .name (sprints model) ++ [ "Backlog" ]) draft.sprint (\choice -> Draw { draft | sprint = choice })
                    ]
                    "Create"
                    Create
               ]
        )
