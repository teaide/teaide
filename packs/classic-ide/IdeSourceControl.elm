module IdeSourceControl exposing (main)

import Action
import Agent
import Feed exposing (Feed(..))
import Git
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Teaide
import Widget


{-| Which side of the index a change sits on.
-}
type Side
    = Staged
    | Unstaged
    | Conflicted


{-| What happened to a file.
-}
type Change
    = Modified
    | Added
    | Deleted
    | Renamed
    | Untracked
    | Unmerged


{-| One changed file on one side.
-}
type Entry
    = Entry { path : String, change : Change, side : Side }


{-| The branch this working tree tracks, and how far apart they are.
-}
type Upstream
    = Tracking { name : String, ahead : Int, behind : Int }
    | Gone String
    | Unpublished


{-| Where HEAD points.
-}
type Head
    = OnBranch String Upstream
    | Detached
    | Unborn String


{-| The working tree as git_status last sent it.
-}
type Status
    = Status { head : Head, entries : List Entry }


{-| The local and remote branches.
-}
type Branches
    = Branches { current : String, local : List String }


{-| What Ctrl+Enter in the message does.
-}
type Mode
    = Plain
    | AndPush
    | Amend


{-| A change the person asked for.
-}
type Action
    = Stage (List String)
    | Unstage (List String)
    | Discard (List String)
    | Commit Mode String
    | Checkout String
    | Branch String
    | Fetch
    | Pull
    | Push


{-| A typed refusal: the tool's code and its short text.
-}
type Problem
    = Problem { code : String, text : String }


{-| The last action and how it ended.
-}
type Outcome
    = Quiet
    | Asking Action
    | Declined Action Problem
    | Done String


{-| The commit message box, or the commit it just made.
-}
type Composer
    = Composing
    | Committed String


{-| The file whose diff the person opened last, on one side; the diff itself opens in the main area.
-}
type Selection
    = NothingSelected
    | Selected String Side


type Model
    = Model
        { status : Feed Status
        , branches : Feed Branches
        , selection : Selection
        , mode : Mode
        , signoff : Widget.Switch
        , outcome : Outcome
        , composer : Composer
        , confirming : Maybe Action
        }


type Msg
    = GotStatus Decode.Value
    | GotBranches Decode.Value
    | Select String Side
    | PickMode String
    | Signoff Widget.Switch
    | Confirm Action
    | Dismiss
    | Run Action
    | Ran Action (Result String Decode.Value)
    | Compose
    | Open String Int
    | OpenChanges String Side
    | Opened (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( Model
                { status = Waiting
                , branches = Waiting
                , selection = NothingSelected
                , mode = Plain
                , signoff = Widget.Off
                , outcome = Quiet
                , composer = Composing
                , confirming = Nothing
                }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


subscriptions : Model -> Sub Msg
subscriptions _ =
    Sub.batch
        [ Git.gitStatusFeed (Encode.object []) GotStatus
        , Git.gitBranchesFeed (Encode.object []) GotBranches
        ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        Open path line ->
            ( Model model
            , Live.attempt Opened (Teaide.openFile (Encode.object [ ( "path", Encode.string path ), ( "line", Encode.int line ) ]))
            )

        OpenChanges path side ->
            ( Model model
            , Live.attempt Opened
                (Teaide.openFile
                    (Encode.object
                        [ ( "path", Encode.string path )
                        , ( "changes"
                          , Encode.string
                                (case side of
                                    Unstaged ->
                                        "index"

                                    _ ->
                                        "head"
                                )
                          )
                        ]
                    )
                )
            )

        Opened _ ->
            ( Model model, Cmd.none )

        GotStatus value ->
            let
                change =
                    Decode.string
                        |> Decode.andThen
                            (\tag ->
                                case tag of
                                    "modified" ->
                                        Decode.succeed Modified

                                    "added" ->
                                        Decode.succeed Added

                                    "deleted" ->
                                        Decode.succeed Deleted

                                    "renamed" ->
                                        Decode.succeed Renamed

                                    "untracked" ->
                                        Decode.succeed Untracked

                                    "conflicted" ->
                                        Decode.succeed Unmerged

                                    _ ->
                                        Decode.fail tag
                            )

                entry =
                    Decode.map3
                        (\path found staged ->
                            Entry
                                { path = path
                                , change = found
                                , side =
                                    if found == Unmerged then
                                        Conflicted

                                    else if staged == "yes" then
                                        Staged

                                    else
                                        Unstaged
                                }
                        )
                        (Decode.field "path" Decode.string)
                        (Decode.field "status" change)
                        (Decode.field "staged" Decode.string)

                upstream =
                    Decode.oneOf
                        [ Decode.null Unpublished
                        , Decode.field "state" Decode.string
                            |> Decode.andThen
                                (\state ->
                                    case state of
                                        "gone" ->
                                            Decode.map Gone (Decode.field "name" Decode.string)

                                        _ ->
                                            Decode.map3 (\name ahead behind -> Tracking { name = name, ahead = ahead, behind = behind })
                                                (Decode.field "name" Decode.string)
                                                (Decode.field "ahead" Decode.int)
                                                (Decode.field "behind" Decode.int)
                                )
                        ]

                head =
                    Decode.field "head" Decode.string
                        |> Decode.andThen
                            (\kind ->
                                case kind of
                                    "detached" ->
                                        Decode.succeed Detached

                                    "unborn" ->
                                        Decode.map Unborn (Decode.field "branch" Decode.string)

                                    _ ->
                                        Decode.map2 OnBranch (Decode.field "branch" Decode.string) (Decode.field "upstream" upstream)
                            )

                status =
                    Feed.decode (Decode.map2 (\found entries -> Status { head = found, entries = entries }) head (Decode.field "files" (Decode.list entry))) value

                present path side =
                    case status of
                        Ready (Status now) ->
                            List.any (\(Entry e) -> e.path == path && e.side == side) now.entries

                        _ ->
                            True

                selection =
                    case model.selection of
                        NothingSelected ->
                            NothingSelected

                        Selected path side ->
                            if present path side then
                                model.selection

                            else if present path Staged then
                                Selected path Staged

                            else if present path Unstaged then
                                Selected path Unstaged

                            else
                                NothingSelected
            in
            ( Model
                { model
                    | status = status
                    , selection = selection
                }
            , Cmd.none
            )

        GotBranches value ->
            ( Model
                { model
                    | branches =
                        Feed.decode
                            (Decode.map2 (\current local -> Branches { current = current, local = local })
                                (Decode.field "current" Decode.string)
                                (Decode.field "branches" (Decode.list Decode.string))
                            )
                            value
                }
            , Cmd.none
            )

        Select path side ->
            update (OpenChanges path side) (Model { model | selection = Selected path side })

        PickMode label ->
            ( Model
                { model
                    | mode =
                        case label of
                            "Commit & Push" ->
                                AndPush

                            "Amend" ->
                                Amend

                            _ ->
                                Plain
                }
            , Cmd.none
            )

        Signoff switch ->
            ( Model { model | signoff = switch }, Cmd.none )

        Confirm action ->
            ( Model { model | confirming = Just action }, Cmd.none )

        Dismiss ->
            ( Model { model | confirming = Nothing }, Cmd.none )

        Compose ->
            ( Model { model | composer = Composing, outcome = Quiet }, Cmd.none )

        Run action ->
            let
                paths list =
                    Encode.object [ ( "paths", Encode.list Encode.string list ) ]

                commit mode message =
                    Git.gitCommit
                        (Encode.object
                            [ ( "message", Encode.string message )
                            , ( "amend", Encode.bool (mode == Amend) )
                            , ( "signoff", Encode.bool (model.signoff == Widget.On) )
                            ]
                        )

                named key value =
                    Encode.object [ ( key, Encode.string value ) ]

                task =
                    case action of
                        Stage list ->
                            Git.gitStage (paths list)

                        Unstage list ->
                            Git.gitUnstage (paths list)

                        Discard list ->
                            Git.gitDiscard (paths list)

                        Commit AndPush message ->
                            commit AndPush message |> Agent.andThen (\_ -> Git.gitPush (Encode.object []))

                        Commit mode message ->
                            commit mode message

                        Checkout name ->
                            Git.gitCheckout (named "branch" name)

                        Branch name ->
                            Git.gitCreateBranch (named "name" name)

                        Fetch ->
                            Git.gitFetch (Encode.object [])

                        Pull ->
                            Git.gitPull (Encode.object [])

                        Push ->
                            Git.gitPush (Encode.object [])
            in
            ( Model { model | outcome = Asking action, confirming = Nothing }, Live.attempt (Ran action) task )

        Ran (Commit _ _) (Ok value) ->
            let
                made =
                    Result.withDefault "Committed"
                        (Decode.decodeValue
                            (Decode.oneOf
                                [ Decode.map2 (\hash subject -> "Committed " ++ hash ++ " " ++ subject) (Decode.field "hash" Decode.string) (Decode.field "subject" Decode.string)
                                , Decode.map (\branch -> "Committed and pushed " ++ branch) (Decode.field "branch" Decode.string)
                                ]
                            )
                            value
                        )
            in
            ( Model { model | outcome = Quiet, composer = Committed made }, Cmd.none )

        Ran Fetch (Ok _) ->
            ( Model { model | outcome = Done "Fetched" }, Cmd.none )

        Ran Pull (Ok _) ->
            ( Model { model | outcome = Done "Pulled" }, Cmd.none )

        Ran Push (Ok _) ->
            ( Model { model | outcome = Done "Pushed" }, Cmd.none )

        Ran _ (Ok _) ->
            ( Model { model | outcome = Quiet }, Cmd.none )

        Ran action (Err why) ->
            let
                problem =
                    case
                        Decode.decodeString
                            (Decode.map2 (\code text -> Problem { code = code, text = text })
                                (Decode.at [ "detail", "code" ] Decode.string)
                                (Decode.oneOf [ Decode.field "text" Decode.string, Decode.succeed "" ])
                            )
                            why
                    of
                        Ok found ->
                            found

                        Err _ ->
                            Problem { code = "refused", text = why }
            in
            ( Model { model | outcome = Declined action problem }, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        described action =
            case action of
                Stage list ->
                    "Stage " ++ String.join ", " list

                Unstage list ->
                    "Unstage " ++ String.join ", " list

                Discard list ->
                    "Discard " ++ String.join ", " list

                Commit Plain _ ->
                    "Commit"

                Commit AndPush _ ->
                    "Commit & Push"

                Commit Amend _ ->
                    "Amend"

                Checkout name ->
                    "Switch to " ++ name

                Branch name ->
                    "Create branch " ++ name

                Fetch ->
                    "Fetch"

                Pull ->
                    "Pull"

                Push ->
                    "Push"

        outcome =
            case model.outcome of
                Quiet ->
                    []

                Asking action ->
                    [ Widget.loading Widget.Active (described action) ]

                Declined action (Problem p) ->
                    [ Widget.notification Widget.Error (described action) (p.text ++ " (" ++ p.code ++ ")") ]

                Done said ->
                    [ Widget.notification Widget.Success said "" ]

        broken title feed =
            case feed of
                Refused error ->
                    Widget.notification Widget.Error title (Encode.encode 0 error)

                Garbled report ->
                    Widget.notification Widget.Error title report

                _ ->
                    Widget.skeleton 3

        badge change =
            case change of
                Modified ->
                    Widget.tag Widget.Blue "M"

                Added ->
                    Widget.tag Widget.Green "A"

                Deleted ->
                    Widget.tag Widget.Red "D"

                Renamed ->
                    Widget.tag Widget.Purple "R"

                Untracked ->
                    Widget.tag Widget.Gray "U"

                Unmerged ->
                    Widget.tag Widget.Magenta "!"

        discard list =
            Confirm (Discard list)

        rowActions (Entry e) =
            Widget.iconButton Widget.CompareIcon "Open changes" (Action.Tell (Select e.path e.side))
                :: (case e.side of
                        Staged ->
                            [ Widget.iconButton Widget.RemoveIcon "Unstage" (Action.Tell (Run (Unstage [ e.path ]))) ]

                        Unstaged ->
                            [ Widget.iconButton Widget.RevertIcon "Discard" (Action.Tell (discard [ e.path ])), Widget.iconButton Widget.AddIcon "Stage" (Action.Tell (Run (Stage [ e.path ]))) ]

                        Conflicted ->
                            [ Widget.iconButton Widget.CheckIcon "Mark resolved" (Action.Tell (Run (Stage [ e.path ]))) ]
                   )

        group title side groupActions entries =
            case List.filter (\(Entry e) -> e.side == side) entries of
                [] ->
                    []

                found ->
                    [ Widget.line (Widget.label title :: Widget.tag Widget.Gray (String.fromInt (List.length found)) :: groupActions (List.map (\(Entry e) -> e.path) found))
                    , Widget.table [ "File", "", "" ]
                        (List.map
                            (\(Entry e) ->
                                [ if model.selection == Selected e.path side then
                                    Widget.text e.path

                                  else
                                    Widget.link e.path (Select e.path side)
                                , badge e.change
                                , Widget.line (rowActions (Entry e))
                                ]
                            )
                            found
                        )
                    ]

        sync head =
            case head of
                OnBranch branch (Tracking t) ->
                    Widget.line
                        [ Widget.tag Widget.Teal branch
                        , Widget.muted ("tracks " ++ t.name)
                        , Widget.tag
                            (if t.ahead > 0 then
                                Widget.Blue

                             else
                                Widget.Gray
                            )
                            (String.fromInt t.ahead ++ " ahead")
                        , Widget.tag
                            (if t.behind > 0 then
                                Widget.Magenta

                             else
                                Widget.Gray
                            )
                            (String.fromInt t.behind ++ " behind")
                        ]

                OnBranch branch (Gone name) ->
                    Widget.line [ Widget.tag Widget.Teal branch, Widget.tag Widget.Red (name ++ " is gone") ]

                OnBranch branch Unpublished ->
                    Widget.line [ Widget.tag Widget.Teal branch, Widget.muted "not published" ]

                Detached ->
                    Widget.line [ Widget.tag Widget.Red "detached HEAD" ]

                Unborn branch ->
                    Widget.line [ Widget.tag Widget.Teal branch, Widget.muted "no commits yet" ]

        remote =
            Widget.line
                [ Widget.tonedButton Widget.Muted "Fetch" (Run Fetch)
                , Widget.tonedButton Widget.Muted "Pull" (Run Pull)
                , Widget.tonedButton Widget.Muted "Push" (Run Push)
                ]

        branchPicker =
            case model.branches of
                Ready (Branches b) ->
                    Widget.column
                        [ Widget.line
                            [ Widget.dropdown "Branch" (List.filter (\name -> name == b.current || not (String.startsWith "teaide/" name)) b.local) b.current (Run << Checkout)
                            , Widget.field "New branch" (Run << Branch)
                            ]
                        , Widget.act (Action.Show "branches") "The agents' branches"
                        ]

                other ->
                    broken "Could not list the branches" other

        header =
            case model.status of
                Ready (Status s) ->
                    [ Widget.line [ sync s.head ], Widget.line [ branchPicker, remote ] ]

                other ->
                    [ broken "Could not read the status" other ]

        composer =
            case model.composer of
                Composing ->
                    Widget.column
                        [ Widget.textArea
                            (case model.mode of
                                Plain ->
                                    "Message (Ctrl+Enter to commit)"

                                AndPush ->
                                    "Message (Ctrl+Enter to commit and push)"

                                Amend ->
                                    "Message (Ctrl+Enter to amend; empty keeps the last message)"
                            )
                            (Run << Commit model.mode)
                        , Widget.line
                            [ Widget.dropdown "On Ctrl+Enter"
                                [ "Commit", "Commit & Push", "Amend" ]
                                (case model.mode of
                                    Plain ->
                                        "Commit"

                                    AndPush ->
                                        "Commit & Push"

                                    Amend ->
                                        "Amend"
                                )
                                PickMode
                            , Widget.checkbox "Sign off" model.signoff Signoff
                            , Widget.tonedButton Widget.Muted "Amend, keep message" (Run (Commit Amend ""))
                            ]
                        ]

                Committed said ->
                    Widget.column
                        [ Widget.notification Widget.Success said ""
                        , Widget.button "Write the next message" Compose
                        ]

        groups =
            case model.status of
                Ready (Status s) ->
                    case s.entries of
                        [] ->
                            [ Widget.emptyState Widget.NoData "Working tree clean" "Nothing to commit: edit a file to see it here." [] ]

                        entries ->
                            List.concat
                                [ group "Merge changes" Conflicted (\_ -> []) entries
                                , group "Staged changes" Staged (\all -> [ Widget.tonedButton Widget.Muted "Unstage all" (Run (Unstage all)) ]) entries
                                , group "Changes"
                                    Unstaged
                                    (\all -> [ Widget.tonedButton Widget.Muted "Discard all" (discard all), Widget.tonedButton Widget.Muted "Stage all" (Run (Stage all)) ])
                                    entries
                                ]

                _ ->
                    []

        confirm =
            case model.confirming of
                Just action ->
                    [ Widget.dialog
                        { title = described action
                        , open = Widget.On
                        , body = Widget.text "The current file goes to .teaide/trash first, so it can be brought back."
                        , confirm = "Discard"
                        , onConfirm = Run action
                        , onClose = Dismiss
                        }
                    ]

                Nothing ->
                    []
    in
    Widget.panel "Source control"
        (header
            ++ outcome
            ++ confirm
            ++ (composer :: groups)
        )
