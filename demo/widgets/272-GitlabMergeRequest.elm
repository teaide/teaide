module GitlabMergeRequest exposing (main)

import Feed
import Gitlab
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Pick =
    { iid : Int, title : String }


type alias Edit =
    { path : String, patch : String }


type alias Note =
    { author : String, created : String, body : String }


type alias Review =
    { iid : Int, title : String, author : String, source : String, status : String, sha : String, description : String, rest : Rest }


type alias Rest =
    { edits : List Edit, notes : List Note, approvers : List String }


{-| Which merge request is shown: the first open one, or one the person picked.
-}
type Focus
    = First
    | Picked Int


{-| What the person asks GitLab to do with the merge request.
-}
type Change
    = Approve String
    | Merge String
    | Remark String


{-| The last change asked of GitLab and how it ended.
-}
type Outcome
    = Quiet
    | Pending String
    | Succeeded String
    | Failed String String


type alias Model =
    { projects : List String, open : List Pick, focus : Focus, review : Feed.Feed Review, outcome : Outcome }


type Msg
    = GotProjects Json.Decode.Value
    | GotOpen Json.Decode.Value
    | GotReview Json.Decode.Value
    | Focus String
    | Do Int Change
    | Done String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { projects = [], open = [], focus = First, review = Feed.Waiting, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Gitlab.listProjectsFeed (Json.Encode.object []) GotProjects
                        :: List.concatMap
                            (\project ->
                                Gitlab.listMergeRequestsFeed (Json.Encode.object [ ( "project_id", Json.Encode.string project ), ( "state", Json.Encode.string "opened" ) ]) GotOpen
                                    :: List.map
                                        (\iid ->
                                            Gitlab.getMergeRequestFeed
                                                (Json.Encode.object
                                                    [ ( "project_id", Json.Encode.string project )
                                                    , ( "merge_request_iid", Json.Encode.int iid )
                                                    , ( "include", Json.Encode.list Json.Encode.string [ "diffs", "notes", "approvals" ] )
                                                    , ( "detail", Json.Encode.string "full_patch" )
                                                    ]
                                                )
                                                GotReview
                                        )
                                        (List.filterMap identity [ focused model ])
                            )
                            model.projects
                    )
        }


focused : Model -> Maybe Int
focused model =
    case model.focus of
        Picked iid ->
            Just iid

        First ->
            List.head (List.map .iid model.open)


rows : List String -> Json.Decode.Decoder a -> Json.Decode.Decoder (List a)
rows names decoder =
    Json.Decode.oneOf (List.map (\name -> Json.Decode.field name (Json.Decode.list decoder)) names ++ [ Json.Decode.list decoder ])


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        either camel snake =
            Json.Decode.oneOf [ Json.Decode.field camel Json.Decode.string, Json.Decode.field snake Json.Decode.string, Json.Decode.succeed "" ]

        person =
            Json.Decode.oneOf [ Json.Decode.field "name" Json.Decode.string, Json.Decode.field "username" Json.Decode.string, Json.Decode.string ]

        facet name decoder fallback =
            Json.Decode.oneOf [ Json.Decode.field name decoder, Json.Decode.succeed fallback ]
    in
    case msg of
        GotProjects value ->
            ( { model
                | projects =
                    List.take 1
                        (Result.withDefault []
                            (Json.Decode.decodeValue
                                (rows [ "projects", "nodes" ] (Json.Decode.oneOf [ Json.Decode.field "fullPath" Json.Decode.string, Json.Decode.field "path_with_namespace" Json.Decode.string ]))
                                value
                            )
                        )
              }
            , Cmd.none
            )

        GotOpen value ->
            ( { model
                | open =
                    Result.withDefault model.open
                        (Json.Decode.decodeValue
                            (rows [ "merge_requests", "nodes" ] (Json.Decode.map2 Pick (Json.Decode.field "iid" (Json.Decode.oneOf [ Json.Decode.int, Json.Decode.string |> Json.Decode.map (String.toInt >> Maybe.withDefault 0) ])) (Json.Decode.field "title" Json.Decode.string)))
                            value
                        )
              }
            , Cmd.none
            )

        GotReview value ->
            ( { model
                | review =
                    Feed.decode
                        (Json.Decode.map8 Review
                            (Json.Decode.field "iid" (Json.Decode.oneOf [ Json.Decode.int, Json.Decode.string |> Json.Decode.map (String.toInt >> Maybe.withDefault 0) ]))
                            (Json.Decode.field "title" Json.Decode.string)
                            (facet "author" person "")
                            (either "sourceBranch" "source_branch")
                            (either "detailedMergeStatus" "detailed_merge_status")
                            (either "diffHeadSha" "diff_head_sha")
                            (facet "description" Json.Decode.string "")
                            (Json.Decode.map3 Rest
                                (facet "diffs" (rows [ "nodes" ] (Json.Decode.map2 Edit (either "new_path" "newPath") (facet "diff" Json.Decode.string ""))) [])
                                (facet "notes" (rows [ "nodes" ] (Json.Decode.map3 Note (facet "author" person "") (either "createdAt" "created_at") (Json.Decode.field "body" Json.Decode.string))) [])
                                (Json.Decode.oneOf [ Json.Decode.at [ "approvals", "approvedBy" ] (rows [ "nodes" ] person), Json.Decode.succeed [] ])
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Focus choice ->
            ( { model | focus = Maybe.withDefault model.focus (Maybe.map Picked (String.toInt (String.dropLeft 1 (Maybe.withDefault "" (List.head (String.words choice)))))), review = Feed.Waiting }
            , Cmd.none
            )

        Do iid change ->
            let
                about more =
                    Json.Encode.object
                        (List.map (\project -> ( "project_id", Json.Encode.string project )) model.projects
                            ++ ( "merge_request_iid", Json.Encode.int iid )
                            :: List.map (\( key, value ) -> ( key, Json.Encode.string value )) more
                        )

                mark =
                    "!" ++ String.fromInt iid
            in
            case change of
                Approve sha ->
                    ( { model | outcome = Pending ("Approve " ++ mark) }
                    , Live.attempt (Done ("Approve " ++ mark)) (Gitlab.saveMergeRequestReview (about [ ( "method", "approve" ), ( "sha", sha ) ]))
                    )

                Merge sha ->
                    ( { model | outcome = Pending ("Merge " ++ mark) }, Live.attempt (Done ("Merge " ++ mark)) (Gitlab.acceptMergeRequest (about [ ( "sha", sha ) ])) )

                Remark body ->
                    ( { model | outcome = Pending ("Comment on " ++ mark) }
                    , Live.attempt (Done ("Comment on " ++ mark)) (Gitlab.saveMergeRequestReview (about [ ( "method", "create_note" ), ( "body", body ) ]))
                    )

        Done label (Ok _) ->
            ( { model | outcome = Succeeded label }, Cmd.none )

        Done label (Err error) ->
            ( { model | outcome = Failed label error }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        label one =
            "!" ++ String.fromInt one.iid ++ " " ++ one.title

        page review =
            Widget.column
                [ Widget.heading (label review)
                , Widget.line [ Widget.tag Widget.Purple review.status, Widget.muted review.author, Widget.code review.source ]
                , Widget.line
                    [ Widget.button "Approve" (Do review.iid (Approve review.sha))
                    , Widget.tonedButton Widget.Good "Merge" (Do review.iid (Merge review.sha))
                    ]
                , Widget.muted
                    (if List.isEmpty review.rest.approvers then
                        "Not approved yet"

                     else
                        "Approved by " ++ String.join ", " review.rest.approvers
                    )
                , Widget.column (List.map Widget.text (String.lines review.description))
                , Widget.tabs
                    [ ( "Changes", Widget.column (List.concatMap (\edit -> [ Widget.label edit.path, Widget.editor (edit.path ++ ".diff") "diff" edit.patch ]) review.rest.edits) )
                    , ( "Discussion"
                      , Widget.column
                            [ Widget.feed (List.map (\note -> { title = note.author, text = note.body, meta = String.left 16 (String.replace "T" " " note.created) }) review.rest.notes)
                            , Widget.textArea "Write a comment, ⌘↵ to send" (\body -> Do review.iid (Remark body))
                            ]
                      )
                    ]
                ]
    in
    Widget.panel "Merge request"
        ((case model.outcome of
            Quiet ->
                []

            Pending text ->
                [ Widget.loading Widget.Active text ]

            Succeeded text ->
                [ Widget.notification Widget.Success "Done" text ]

            Failed text error ->
                [ Widget.notification Widget.Error text error ]
         )
            ++ [ Widget.comboBox "Merge request"
                    (List.map label model.open)
                    (focused model |> Maybe.andThen (\iid -> List.head (List.filter (\one -> one.iid == iid) model.open)) |> Maybe.map label |> Maybe.withDefault "")
                    Focus
               , case model.review of
                    Feed.Waiting ->
                        Widget.skeleton 6

                    Feed.Ready review ->
                        page review

                    Feed.Refused error ->
                        Widget.notification Widget.Error "GitLab refused" (Json.Encode.encode 0 error)

                    Feed.Garbled report ->
                        Widget.notification Widget.Error "GitLab answered something unexpected" report
               ]
        )
