module GitHubKit exposing (Calls, Model, Msg, Place(..), Scope(..), program)

{-| GitHub reproduced natively: repository home, code, issues, pull requests with review, Actions, releases, discussions, the project board, notifications and search, as GitHub's own screens laid out with Carbon.

It reads and acts only through tools named as the official GitHub MCP server names them, so the same widget runs on the demo server and on github.com. A widget hands it the calls (the interpreter of its requests):

    main =
        GitHubKit.program
            { start = GitHubKit.PullList
            , scope = GitHubKit.Alone "PR review"
            , calls =
                { github = \tool -> case tool of
                    "pull_request_read" -> Github.pullRequestRead
                    ...
                , watch = \tool -> case tool of
                    "pull_request_read" -> Github.pullRequestReadFeed
                    ...
                , git = ..., gitWatch = ..., open = Teaide.openFile
                }
            }

A tool the widget does not map fails as `unknown_tool`, and its screen says so.

-}

import Agent exposing (Task)
import Bus
import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Widget exposing (Widget)


{-| The integrations the screens act through, by tool name: GitHub's calls and live sources, git's (remotes, status, blame, checkout and tags), and opening a file in the Code screen.
-}
type alias Calls =
    { github : String -> Encode.Value -> Task String Decode.Value
    , watch : String -> Encode.Value -> (Decode.Value -> Msg) -> Sub Msg
    , git : String -> Encode.Value -> Task String Decode.Value
    , gitWatch : String -> Encode.Value -> (Decode.Value -> Msg) -> Sub Msg
    , open : Encode.Value -> Task String Decode.Value
    }


{-| Whether the widget is the whole repository with its navigation, or one screen standing alone.
-}
type Scope
    = Workspace
    | Alone String


{-| Where the person is.
-}
type Place
    = Home
    | Folder String
    | Blob String
    | Blamed String
    | Logged String
    | IssueList
    | IssueAt Int
    | IssueNew
    | PullList
    | PullAt Int
    | PullNew
    | RunList
    | RunAt Int (Maybe Int)
    | ReleaseList
    | ReleaseDraft
    | DiscussionList
    | DiscussionAt Int
    | Board
    | Inbox
    | Finder


type alias Meta =
    { full : String, description : String, homepage : String, stars : Int, forks : Int, watchers : Maybe Int, topics : List String, defaultBranch : String, language : String, openIssues : Int }


type alias Repository =
    { owner : String, name : String, meta : Meta }


{-| How the repository was found: from the project's GitHub remote, else the person's own repositories.
-}
type Repo
    = Locating
    | Searching String
    | Found Repository
    | Lost String


type alias Commit =
    { sha : String, message : String, author : String, date : String }


type alias Entry =
    { path : String, folder : Bool, size : Int }


type alias Label =
    { name : String, color : String, description : String }


type alias Issue =
    { number : Int, title : String, body : String, state : String, reason : String, author : String, labels : List String, assignees : List String, milestone : String, comments : Int, created : String, updated : String, closedAt : String, closedBy : String }


type alias Ref =
    { number : Int, title : String, state : String }


type alias Comment =
    { id : Int, author : String, body : String, at : String }


type alias Pull =
    { number : Int, title : String, body : String, state : String, draft : Bool, merged : Bool, mergeable : String, author : String, labels : List String, assignees : List String, reviewers : List String, head : String, base : String, additions : Int, deletions : Int, files : Int, commits : Int, created : String, updated : String, mergedAt : String, mergedBy : String }


type alias Review =
    { reviewer : String, state : String, body : String, at : String }


type alias ThreadComment =
    { id : Int, author : String, body : String, at : String, line : Int, side : String, path : String }


type alias Thread =
    { id : String, resolved : Bool, comments : List ThreadComment }


type alias Changed =
    { path : String, status : String, additions : Int, deletions : Int, patch : String }


type alias Check =
    { id : Int, name : String, status : String, conclusion : String }


type alias Run =
    { id : Int, name : String, title : String, workflow : Int, number : Int, attempt : Int, event : String, status : String, conclusion : String, branch : String, actor : String, started : String, updated : String, pulls : List Int }


type alias Step =
    { name : String, status : String, conclusion : String, number : Int }


type alias Job =
    { id : Int, name : String, status : String, conclusion : String, steps : List Step }


type alias Workflow =
    { id : Int, name : String, path : String }


type alias Artifact =
    { id : Int, name : String, size : Int }


type alias Release =
    { tag : String, name : String, body : String, draft : Bool, prerelease : Bool, published : String, author : String }


type alias Notice =
    { id : String, title : String, kind : String, url : String, reason : String, unread : Bool, updated : String }


type alias Topic =
    { number : Int, title : String, author : String, category : String, updated : String }


type alias Discussion =
    { number : Int, title : String, body : String, category : String, author : String, created : String, answered : Bool }


type alias Answer =
    { id : String, body : String, author : String, at : String, chosen : Bool, replies : List Comment }


type alias Card =
    { item : Int, kind : String, number : Int, title : String, state : String, assignees : List String, status : String, priority : String }


type alias Hit =
    { path : String, fragment : String }


type alias Blame =
    { line : Int, hash : String, author : String, date : String, text : String }


{-| Everything the screens have read, each from its live source.
-}
type alias Data =
    { readme : Feed String
    , branches : Feed (List ( String, Bool ))
    , tags : Feed (List String)
    , history : Feed (List Commit)
    , tree : Feed (List Entry)
    , file : Feed String
    , blame : Feed (List Blame)
    , fileHistory : Feed (List Commit)
    , issues : Feed (List Issue)
    , labels : Feed (List Label)
    , people : Feed (List String)
    , issue : Feed ( Issue, List Ref )
    , issueComments : Feed (List Comment)
    , pulls : Feed (List Pull)
    , pull : Feed Pull
    , pullComments : Feed (List Comment)
    , reviews : Feed (List Review)
    , threads : Feed (List Thread)
    , changed : Feed (List Changed)
    , commits : Feed (List Commit)
    , checks : Feed (List Check)
    , workflows : Feed (List Workflow)
    , runs : Feed (List Run)
    , run : Feed Run
    , jobs : Feed (List Job)
    , artifacts : Feed (List Artifact)
    , log : Feed String
    , releases : Feed (List Release)
    , merged : Feed (List Pull)
    , notices : Feed (List Notice)
    , topics : Feed (List Topic)
    , categories : Feed (List String)
    , discussion : Feed Discussion
    , answers : Feed (List Answer)
    , cards : Feed (List Card)
    , codeHits : Feed (List Hit)
    , issueHits : Feed (List Issue)
    , pullHits : Feed (List Pull)
    }


{-| Which live source an answer came from.
-}
type Source
    = Remotes
    | Me
    | Repos
    | Status
    | Readme
    | Branches
    | Tags
    | History
    | Tree
    | File
    | BlameOf
    | FileHistory
    | Issues
    | Labels
    | People
    | IssueOne
    | IssueComments
    | Pulls
    | PullOne
    | PullComments
    | Reviews
    | Threads
    | ChangedFiles
    | PullCommits
    | Checks
    | Workflows
    | Runs
    | RunOne
    | Jobs
    | Artifacts
    | Log
    | Releases
    | Merged
    | Notices
    | Topics
    | Categories
    | DiscussionOne
    | Answers
    | Cards
    | CodeHits
    | IssueHits
    | PullHits


type alias Filters =
    { issueState : String
    , issueLabel : String
    , issueAssignee : String
    , issueMilestone : String
    , issueQuery : String
    , pullState : String
    , pullQuery : String
    , workflow : String
    , runStatus : String
    , runBranch : String
    , ref : String
    , inbox : String
    , category : String
    , query : String
    , kind : String
    , method : String
    , verdict : String
    , base : String
    , head : String
    }


{-| A filter or choice the person changed.
-}
type Filter
    = IssueState String
    | IssueLabel String
    | IssueAssignee String
    | IssueMilestone String
    | IssueQuery String
    | PullState String
    | PullQuery String
    | WorkflowOf String
    | RunStatus String
    | RunBranch String
    | RefOf String
    | InboxOf String
    | CategoryOf String
    | Query String
    | Kind String
    | Method String
    | Verdict String
    | Base String
    | Head String


{-| A one-line text the person types before acting.
-}
type Field
    = IssueTitle
    | PullTitle
    | TagName


{-| A place on a diff to comment on.
-}
type alias Anchor =
    { path : String, side : Widget.Side, line : Int }


{-| A review comment written but not yet submitted.
-}
type alias Pending =
    { path : String, side : Widget.Side, line : Int, body : String }


{-| What a change asks of GitHub (or of git, or of the Code screen).
-}
type Action
    = CommentOn Int String
    | SetState Int String String
    | SetLabels Int (List String)
    | SetAssignees Int (List String)
    | CreateIssue String String
    | SubmitReview Int String String
    | AddLineComment Int Anchor String
    | DiscardReview Int
    | Resolve Int String
    | Unresolve Int String
    | Reply Int Int String
    | Merge Int String
    | CreatePull String String String String Widget.Switch
    | ReadyForReview Int
    | ClosePull Int
    | Checkout Int String
    | RerunAll Int
    | RerunFailed Int
    | Cancel Int
    | Dismiss String String
    | MarkAllRead
    | Discuss Int String
    | ReplyInDiscussion String String
    | MoveCard Int String
    | TagRelease String String
    | OpenFile String Int


{-| How the last change went.
-}
type Outcome
    = Idle
    | Busy Action
    | Succeeded Action
    | Failed Action String


type Model
    = Model State


{-| What the screens hold: where the person is, the repository, what was read and what is being written.
-}
type alias State =
    { scope : Scope
    , place : Place
    , repo : Repo
    , me : String
    , remote : Maybe ( String, String )
    , branch : String
    , data : Data
    , filters : Filters
    , issueTitle : String
    , pullTitle : String
    , tagName : String
    , viewed : List String
    , anchor : Maybe Anchor
    , suggesting : Widget.Switch
    , drafting : Widget.Switch
    , pending : List Pending
    , outcome : Outcome
    , confirming : Maybe Action
    , replying : Maybe String
    }


type Msg
    = Got Source Decode.Value
    | Go Place
    | Tab String
    | Filtered Filter
    | Typed Field String
    | Viewed String Widget.Switch
    | Aim String Widget.Side Int
    | Unaim
    | Suggest Widget.Switch
    | Draft Widget.Switch
    | ReplyTo String
    | Confirm Action
    | Unconfirm
    | Act Action
    | Did Action (Result String Decode.Value)


program : { start : Place, scope : Scope, calls : Calls } -> Live.Program Model Msg (Widget Msg)
program config =
    Live.program
        { init = ( Model (initial config.scope config.start), Cmd.none )
        , update =
            \msg (Model state) ->
                let
                    ( next, command ) =
                        update config.calls msg state
                in
                ( Model next, command )
        , view = \(Model state) -> tiled state (view state)
        , subscriptions = \(Model state) -> subscriptions config.calls state
        }


tiled : State -> Widget Msg -> Widget Msg
tiled model body =
    let
        framed per lines =
            List.filter (not << List.isEmpty) (List.map (\at -> List.take per (List.drop (per * at) lines)) [ 0, 1, 2 ])
                |> List.map Widget.column

        faces ( brief, figures ) lines =
            [ ( Widget.Small, [ brief ] )
            , ( Widget.Medium, brief :: framed 1 lines )
            , ( Widget.Wide, figures :: framed 2 lines )
            , ( Widget.Large, [ Widget.column (figures :: List.take 4 lines) ] )
            ]

        counted count =
            if count > 0 then
                Just count

            else
                Nothing
    in
    case ( model.data.runs, model.data.pulls ) of
        ( Ready runs, _ ) ->
            let
                recent =
                    List.take 12 runs

                failing =
                    List.length (List.filter (\run -> run.conclusion == "failure") recent)

                passing =
                    List.length (List.filter (\run -> run.conclusion == "success") recent)

                running =
                    List.length (List.filter (\run -> run.status == "in_progress" || run.status == "queued") recent)

                failed =
                    Widget.tonedStat
                        (if failing > 0 then
                            Widget.Danger

                         else
                            Widget.Good
                        )
                        "failing"
                        (String.fromInt failing)

                figures =
                    ( Widget.column [ failed, Widget.muted (String.fromInt passing ++ " passed") ]
                    , Widget.column [ failed, Widget.muted (String.fromInt passing ++ " passed · " ++ String.fromInt running ++ " running") ]
                    )

                lines =
                    List.map
                        (\run ->
                            Widget.column
                                [ Widget.label (run.name ++ " #" ++ String.fromInt run.number)
                                , Widget.muted
                                    (run.branch
                                        ++ " · "
                                        ++ (if String.isEmpty run.conclusion then
                                                run.status

                                            else
                                                run.conclusion
                                           )
                                    )
                                ]
                        )
                        recent
            in
            Widget.liveTile { badge = counted failing, faces = faces figures lines } body

        ( _, Ready pulls ) ->
            let
                open =
                    List.filter (\pull -> pull.state == "open") pulls

                stated =
                    Widget.column
                        [ Widget.tonedStat Widget.Normal "open pull requests" (String.fromInt (List.length open))
                        , Widget.muted
                            (if List.isEmpty open then
                                "None open"

                             else
                                String.fromInt (List.length (List.filter .draft open)) ++ " drafts"
                            )
                        ]

                lines =
                    List.map (\pull -> Widget.column [ Widget.label ("#" ++ String.fromInt pull.number ++ " " ++ pull.title), Widget.muted (pull.author ++ " · +" ++ String.fromInt pull.additions ++ " −" ++ String.fromInt pull.deletions) ]) open
            in
            Widget.liveTile { badge = counted (List.length open), faces = faces ( stated, stated ) lines } body

        _ ->
            body


initial : Scope -> Place -> State
initial scope place =
    { scope = scope
    , place = place
    , repo = Locating
    , me = ""
    , remote = Nothing
    , branch = ""
    , data = blank
    , filters =
        { issueState = "open"
        , issueLabel = "Any label"
        , issueAssignee = "Anyone"
        , issueMilestone = "Any milestone"
        , issueQuery = ""
        , pullState = "open"
        , pullQuery = ""
        , workflow = "All workflows"
        , runStatus = "Any status"
        , runBranch = "Any branch"
        , ref = ""
        , inbox = "Unread"
        , category = "All categories"
        , query = ""
        , kind = "Code"
        , method = "Squash and merge"
        , verdict = "Comment"
        , base = ""
        , head = ""
        }
    , issueTitle = ""
    , pullTitle = ""
    , tagName = ""
    , viewed = []
    , anchor = Nothing
    , suggesting = Widget.Off
    , drafting = Widget.Off
    , pending = []
    , outcome = Idle
    , confirming = Nothing
    , replying = Nothing
    }


blank : Data
blank =
    { readme = Waiting
    , branches = Waiting
    , tags = Waiting
    , history = Waiting
    , tree = Waiting
    , file = Waiting
    , blame = Waiting
    , fileHistory = Waiting
    , issues = Waiting
    , labels = Waiting
    , people = Waiting
    , issue = Waiting
    , issueComments = Waiting
    , pulls = Waiting
    , pull = Waiting
    , pullComments = Waiting
    , reviews = Waiting
    , threads = Waiting
    , changed = Waiting
    , commits = Waiting
    , checks = Waiting
    , workflows = Waiting
    , runs = Waiting
    , run = Waiting
    , jobs = Waiting
    , artifacts = Waiting
    , log = Waiting
    , releases = Waiting
    , merged = Waiting
    , notices = Waiting
    , topics = Waiting
    , categories = Waiting
    , discussion = Waiting
    , answers = Waiting
    , cards = Waiting
    , codeHits = Waiting
    , issueHits = Waiting
    , pullHits = Waiting
    }



-- Decoding the official server's answers


with : Decode.Decoder a -> Decode.Decoder (a -> b) -> Decode.Decoder b
with =
    Decode.map2 (|>)


optional : String -> Decode.Decoder a -> a -> Decode.Decoder a
optional key decoder fallback =
    Decode.oneOf [ Decode.field key (Decode.oneOf [ decoder, Decode.null fallback ]), Decode.succeed fallback ]


login : Decode.Decoder String
login =
    Decode.oneOf [ Decode.string, Decode.field "login" Decode.string ]


names : Decode.Decoder (List String)
names =
    Decode.list (Decode.oneOf [ Decode.string, Decode.field "name" Decode.string, Decode.field "login" Decode.string ])


listed : String -> Decode.Decoder a -> Decode.Decoder (List a)
listed key item =
    Decode.oneOf [ Decode.list item, Decode.field key (Decode.list item), Decode.field key (Decode.field key (Decode.list item)) ]


commit : Decode.Decoder Commit
commit =
    Decode.succeed Commit
        |> with (Decode.field "sha" Decode.string)
        |> with (Decode.oneOf [ Decode.at [ "commit", "message" ] Decode.string, Decode.field "message" Decode.string ])
        |> with (Decode.oneOf [ Decode.at [ "author", "login" ] Decode.string, Decode.at [ "commit", "author", "name" ] Decode.string, Decode.at [ "author", "name" ] Decode.string, Decode.succeed "" ])
        |> with (Decode.oneOf [ Decode.at [ "commit", "author", "date" ] Decode.string, Decode.at [ "author", "date" ] Decode.string, Decode.succeed "" ])


issueOf : Decode.Decoder Issue
issueOf =
    Decode.succeed Issue
        |> with (Decode.field "number" Decode.int)
        |> with (Decode.field "title" Decode.string)
        |> with (optional "body" Decode.string "")
        |> with (Decode.map String.toLower (optional "state" Decode.string "open"))
        |> with (optional "state_reason" Decode.string "")
        |> with (optional "user" login "")
        |> with (optional "labels" names [])
        |> with (optional "assignees" names [])
        |> with (optional "milestone" (Decode.oneOf [ Decode.string, Decode.field "title" Decode.string ]) "")
        |> with (optional "comments" Decode.int 0)
        |> with (optional "created_at" Decode.string "")
        |> with (optional "updated_at" Decode.string "")
        |> with (optional "closed_at" Decode.string "")
        |> with (optional "closed_by" login "")


pullOf : Decode.Decoder Pull
pullOf =
    Decode.succeed Pull
        |> with (Decode.field "number" Decode.int)
        |> with (Decode.field "title" Decode.string)
        |> with (optional "body" Decode.string "")
        |> with (Decode.map String.toLower (optional "state" Decode.string "open"))
        |> with (optional "draft" Decode.bool False)
        |> with (Decode.oneOf [ Decode.field "merged" Decode.bool, Decode.map (\at -> at /= "") (optional "merged_at" Decode.string ""), Decode.succeed False ])
        |> with (optional "mergeable_state" Decode.string "")
        |> with (optional "user" login "")
        |> with (optional "labels" names [])
        |> with (optional "assignees" names [])
        |> with (optional "requested_reviewers" names [])
        |> with (optional "head" (Decode.field "ref" Decode.string) "")
        |> with (optional "base" (Decode.field "ref" Decode.string) "")
        |> with (optional "additions" Decode.int 0)
        |> with (optional "deletions" Decode.int 0)
        |> with (optional "changed_files" Decode.int 0)
        |> with (optional "commits" Decode.int 0)
        |> with (optional "created_at" Decode.string "")
        |> with (optional "updated_at" Decode.string "")
        |> with (optional "merged_at" Decode.string "")
        |> with (optional "merged_by" login "")


commentOf : Decode.Decoder Comment
commentOf =
    Decode.map4 Comment
        (optional "id" Decode.int 0)
        (Decode.oneOf [ Decode.field "user" login, Decode.field "author" login, Decode.succeed "" ])
        (optional "body" Decode.string "")
        (Decode.oneOf [ Decode.field "created_at" Decode.string, Decode.field "createdAt" Decode.string, Decode.succeed "" ])


runOf : Decode.Decoder Run
runOf =
    Decode.succeed Run
        |> with (Decode.field "id" Decode.int)
        |> with (optional "name" Decode.string "")
        |> with (Decode.oneOf [ Decode.field "display_title" Decode.string, Decode.at [ "head_commit", "message" ] Decode.string, Decode.succeed "" ])
        |> with (optional "workflow_id" Decode.int 0)
        |> with (optional "run_number" Decode.int 0)
        |> with (optional "run_attempt" Decode.int 1)
        |> with (optional "event" Decode.string "")
        |> with (optional "status" Decode.string "")
        |> with (optional "conclusion" Decode.string "")
        |> with (optional "head_branch" Decode.string "")
        |> with (optional "actor" login "")
        |> with (Decode.oneOf [ Decode.field "run_started_at" Decode.string, Decode.field "created_at" Decode.string, Decode.succeed "" ])
        |> with (optional "updated_at" Decode.string "")
        |> with (optional "pull_requests" (Decode.list (Decode.oneOf [ Decode.int, Decode.field "number" Decode.int ])) [])


decoderOf : Source -> Data -> Decode.Value -> Data
decoderOf source data value =
    let
        fed decoder =
            Feed.decode decoder value

        threadOf =
            Decode.map3 Thread
                (Decode.field "id" Decode.string)
                (optional "is_resolved" Decode.bool False)
                (Decode.field "comments"
                    (Decode.list
                        (Decode.succeed ThreadComment
                            |> with
                                (Decode.oneOf
                                    [ Decode.field "id" Decode.int
                                    , Decode.map
                                        (\url -> String.split "#discussion_r" url |> List.drop 1 |> List.head |> Maybe.andThen String.toInt |> Maybe.withDefault 0)
                                        (Decode.field "html_url" Decode.string)
                                    , Decode.succeed 0
                                    ]
                                )
                            |> with (Decode.oneOf [ Decode.field "author" login, Decode.field "user" login, Decode.succeed "" ])
                            |> with (optional "body" Decode.string "")
                            |> with (optional "created_at" Decode.string "")
                            |> with (Decode.oneOf [ Decode.field "line" Decode.int, Decode.field "original_line" Decode.int, Decode.succeed 0 ])
                            |> with (optional "side" Decode.string "RIGHT")
                            |> with (optional "path" Decode.string "")
                        )
                    )
                )

        jobOf =
            Decode.map5 Job
                (Decode.field "id" Decode.int)
                (optional "name" Decode.string "")
                (optional "status" Decode.string "")
                (optional "conclusion" Decode.string "")
                (optional "steps" (Decode.list (Decode.map4 Step (optional "name" Decode.string "") (optional "status" Decode.string "") (optional "conclusion" Decode.string "") (optional "number" Decode.int 0))) [])

        cardOf =
            let
                field name =
                    optional "fields"
                        (Decode.map (\found -> List.head found |> Maybe.withDefault "")
                            (Decode.list
                                (Decode.field "name" Decode.string
                                    |> Decode.andThen
                                        (\named ->
                                            if named == name then
                                                Decode.field "value" (Decode.oneOf [ Decode.string, Decode.field "name" Decode.string ])

                                            else
                                                Decode.succeed ""
                                        )
                                )
                                |> Decode.map (List.filter (\v -> v /= ""))
                            )
                        )
                        ""
            in
            Decode.succeed Card
                |> with (Decode.field "id" Decode.int)
                |> with (optional "content_type" Decode.string "")
                |> with (Decode.oneOf [ Decode.at [ "content", "number" ] Decode.int, Decode.succeed 0 ])
                |> with (Decode.oneOf [ Decode.at [ "content", "title" ] Decode.string, Decode.succeed "" ])
                |> with (Decode.oneOf [ Decode.at [ "content", "state" ] Decode.string, Decode.succeed "" ])
                |> with (Decode.oneOf [ Decode.at [ "content", "assignees" ] names, Decode.succeed [] ])
                |> with (field "Status")
                |> with (field "Priority")
    in
    case source of
        Readme ->
            { data | readme = fed (Decode.oneOf [ Decode.field "resources" (Decode.index 0 (Decode.field "text" Decode.string)), Decode.field "content" Decode.string ]) }

        Branches ->
            { data | branches = fed (Decode.list (Decode.map2 Tuple.pair (Decode.field "name" Decode.string) (optional "protected" Decode.bool False))) }

        Tags ->
            { data | tags = fed (Decode.list (Decode.field "name" Decode.string)) }

        History ->
            { data | history = fed (Decode.list commit) }

        Tree ->
            { data | tree = fed (Decode.field "tree" (Decode.list (Decode.map3 Entry (Decode.field "path" Decode.string) (Decode.map (\kind -> kind == "tree") (Decode.field "type" Decode.string)) (optional "size" Decode.int 0)))) }

        File ->
            { data | file = fed (Decode.oneOf [ Decode.field "resources" (Decode.index 0 (Decode.field "text" Decode.string)), Decode.field "content" Decode.string ]) }

        BlameOf ->
            { data | blame = fed (Decode.field "lines" (Decode.list (Decode.map5 Blame (Decode.field "line" Decode.int) (Decode.field "hash" Decode.string) (Decode.field "author" Decode.string) (Decode.field "date" Decode.string) (Decode.field "text" Decode.string)))) }

        FileHistory ->
            { data | fileHistory = fed (Decode.list commit) }

        Issues ->
            { data | issues = fed (listed "issues" issueOf) }

        Labels ->
            { data | labels = fed (listed "labels" (Decode.map3 Label (Decode.field "name" Decode.string) (optional "color" Decode.string "") (optional "description" Decode.string ""))) }

        People ->
            { data | people = fed (Decode.list (Decode.field "login" Decode.string)) }

        IssueOne ->
            { data
                | issue =
                    fed
                        (Decode.map2 Tuple.pair
                            issueOf
                            (optional "closed_by_pull_requests"
                                (Decode.field "references" (Decode.list (Decode.map3 Ref (Decode.field "number" Decode.int) (optional "title" Decode.string "") (Decode.map String.toLower (optional "state" Decode.string "")))))
                                []
                            )
                        )
            }

        IssueComments ->
            { data | issueComments = fed (Decode.list commentOf) }

        Pulls ->
            { data | pulls = fed (listed "items" pullOf) }

        PullOne ->
            { data | pull = fed pullOf }

        PullComments ->
            { data | pullComments = fed (Decode.list commentOf) }

        Reviews ->
            { data | reviews = fed (Decode.list (Decode.map4 Review (optional "user" login "") (optional "state" Decode.string "") (optional "body" Decode.string "") (optional "submitted_at" Decode.string ""))) }

        Threads ->
            { data | threads = fed (listed "review_threads" threadOf) }

        ChangedFiles ->
            { data | changed = fed (Decode.list (Decode.map5 Changed (Decode.field "filename" Decode.string) (optional "status" Decode.string "modified") (optional "additions" Decode.int 0) (optional "deletions" Decode.int 0) (optional "patch" Decode.string ""))) }

        PullCommits ->
            { data | commits = fed (Decode.list commit) }

        Checks ->
            { data | checks = fed (listed "check_runs" (Decode.map4 Check (Decode.field "id" Decode.int) (optional "name" Decode.string "") (optional "status" Decode.string "") (optional "conclusion" Decode.string ""))) }

        Workflows ->
            { data | workflows = fed (listed "workflows" (Decode.map3 Workflow (Decode.field "id" Decode.int) (optional "name" Decode.string "") (optional "path" Decode.string ""))) }

        Runs ->
            { data | runs = fed (listed "workflow_runs" runOf) }

        RunOne ->
            { data | run = fed (Decode.oneOf [ Decode.field "workflow_run" runOf, runOf ]) }

        Jobs ->
            { data | jobs = fed (Decode.oneOf [ Decode.field "jobs" (Decode.list jobOf), Decode.field "workflow_jobs" (Decode.field "jobs" (Decode.list jobOf)) ]) }

        Artifacts ->
            { data | artifacts = fed (listed "artifacts" (Decode.map3 Artifact (Decode.field "id" Decode.int) (optional "name" Decode.string "") (optional "size_in_bytes" Decode.int 0))) }

        Log ->
            { data | log = fed (Decode.oneOf [ Decode.field "logs_content" Decode.string, Decode.field "logs" (Decode.index 0 (Decode.field "logs_content" Decode.string)) ]) }

        Releases ->
            { data
                | releases =
                    fed
                        (Decode.list
                            (Decode.succeed Release
                                |> with (Decode.field "tag_name" Decode.string)
                                |> with (optional "name" Decode.string "")
                                |> with (optional "body" Decode.string "")
                                |> with (optional "draft" Decode.bool False)
                                |> with (optional "prerelease" Decode.bool False)
                                |> with (optional "published_at" Decode.string "")
                                |> with (optional "author" login "")
                            )
                        )
            }

        Merged ->
            { data | merged = fed (listed "items" pullOf) }

        Notices ->
            { data
                | notices =
                    fed
                        (Decode.list
                            (Decode.succeed Notice
                                |> with (Decode.field "id" Decode.string)
                                |> with (Decode.oneOf [ Decode.at [ "subject", "title" ] Decode.string, Decode.succeed "" ])
                                |> with (Decode.oneOf [ Decode.at [ "subject", "type" ] Decode.string, Decode.succeed "" ])
                                |> with (Decode.oneOf [ Decode.at [ "subject", "url" ] Decode.string, Decode.succeed "" ])
                                |> with (optional "reason" Decode.string "")
                                |> with (optional "unread" Decode.bool False)
                                |> with (optional "updated_at" Decode.string "")
                            )
                        )
            }

        Topics ->
            { data | topics = fed (listed "discussions" (Decode.map5 Topic (Decode.field "number" Decode.int) (optional "title" Decode.string "") (optional "author" login "") (optional "category" (Decode.oneOf [ Decode.string, Decode.field "name" Decode.string ]) "") (optional "updated_at" Decode.string ""))) }

        Categories ->
            { data | categories = fed (listed "categories" (Decode.field "name" Decode.string)) }

        DiscussionOne ->
            { data
                | discussion =
                    fed
                        (Decode.succeed Discussion
                            |> with (Decode.field "number" Decode.int)
                            |> with (optional "title" Decode.string "")
                            |> with (optional "body" Decode.string "")
                            |> with (optional "category" (Decode.oneOf [ Decode.field "name" Decode.string, Decode.string ]) "")
                            |> with (optional "author" login "")
                            |> with (Decode.oneOf [ Decode.field "createdAt" Decode.string, Decode.field "created_at" Decode.string, Decode.succeed "" ])
                            |> with (optional "isAnswered" Decode.bool False)
                        )
            }

        Answers ->
            { data
                | answers =
                    fed
                        (listed "comments"
                            (Decode.succeed Answer
                                |> with (Decode.field "id" Decode.string)
                                |> with (optional "body" Decode.string "")
                                |> with (optional "author" login "")
                                |> with (optional "created_at" Decode.string "")
                                |> with (optional "isAnswer" Decode.bool False)
                                |> with (optional "replies" (Decode.list (Decode.map4 Comment (Decode.succeed 0) (optional "author" login "") (optional "body" Decode.string "") (optional "created_at" Decode.string ""))) [])
                            )
                        )
            }

        Cards ->
            { data | cards = fed (listed "items" cardOf) }

        CodeHits ->
            { data | codeHits = fed (Decode.field "items" (Decode.list (Decode.map2 Hit (Decode.field "path" Decode.string) (optional "text_matches" (Decode.map (String.join "\n") (Decode.list (optional "fragment" Decode.string ""))) "")))) }

        IssueHits ->
            { data | issueHits = fed (Decode.field "items" (Decode.list issueOf)) }

        PullHits ->
            { data | pullHits = fed (Decode.field "items" (Decode.list pullOf)) }

        _ ->
            data



-- Updating


update : Calls -> Msg -> State -> ( State, Cmd Msg )
update calls msg model =
    case msg of
        Got source value ->
            received calls source value model

        Go place ->
            ( { model | place = place, anchor = Nothing, replying = Nothing, outcome = Idle, data = cleared model.place place model.data }, Cmd.none )

        Tab label ->
            ( { model | place = Maybe.withDefault model.place (List.head (List.filterMap (\( name, place ) -> if name == label then Just place else Nothing) tabs)), anchor = Nothing, outcome = Idle }, Cmd.none )

        Filtered filter ->
            ( { model | filters = filtered filter model.filters }, Cmd.none )

        Typed field text ->
            case field of
                IssueTitle ->
                    ( { model | issueTitle = text }, Cmd.none )

                PullTitle ->
                    ( { model | pullTitle = text }, Cmd.none )

                TagName ->
                    ( { model | tagName = text }, Cmd.none )

        Viewed path switch ->
            ( { model
                | viewed =
                    case switch of
                        Widget.On ->
                            path :: List.filter (\p -> p /= path) model.viewed

                        Widget.Off ->
                            List.filter (\p -> p /= path) model.viewed
              }
            , Cmd.none
            )

        Aim path side line ->
            ( { model | anchor = Just { path = path, side = side, line = line } }, Cmd.none )

        Unaim ->
            ( { model | anchor = Nothing }, Cmd.none )

        Suggest switch ->
            ( { model | suggesting = switch }, Cmd.none )

        Draft switch ->
            ( { model | drafting = switch }, Cmd.none )

        ReplyTo node ->
            ( { model | replying = Just node }, Cmd.none )

        Confirm action ->
            ( { model | confirming = Just action }, Cmd.none )

        Unconfirm ->
            ( { model | confirming = Nothing }, Cmd.none )

        Act action ->
            case model.repo of
                Found repo ->
                    ( { model | outcome = Busy action, confirming = Nothing }, Live.attempt (Did action) (perform calls repo model action) )

                _ ->
                    ( model, Cmd.none )

        Did action result ->
            let
                settled =
                    case result of
                        Ok _ ->
                            Succeeded action

                        Err problem ->
                            Failed action problem
            in
            case ( action, result ) of
                ( AddLineComment _ anchor body, Ok _ ) ->
                    ( { model | outcome = settled, anchor = Nothing, pending = model.pending ++ [ { path = anchor.path, side = anchor.side, line = anchor.line, body = body } ] }, Cmd.none )

                ( SubmitReview _ _ _, Ok _ ) ->
                    ( { model | outcome = settled, pending = [] }, Cmd.none )

                ( DiscardReview _, Ok _ ) ->
                    ( { model | outcome = settled, pending = [] }, Cmd.none )

                ( CreateIssue _ _, Ok answer ) ->
                    ( { model | outcome = settled, issueTitle = "", place = Maybe.withDefault IssueList (Maybe.map IssueAt (numberIn answer)) }, Cmd.none )

                ( CreatePull _ _ _ _ _, Ok answer ) ->
                    ( { model | outcome = settled, pullTitle = "", place = Maybe.withDefault PullList (Maybe.map PullAt (numberIn answer)) }, Cmd.none )

                ( ReplyInDiscussion _ _, Ok _ ) ->
                    ( { model | outcome = settled, replying = Nothing }, Cmd.none )

                ( Reply _ _ _, Ok _ ) ->
                    ( { model | outcome = settled, replying = Nothing }, Cmd.none )

                _ ->
                    ( { model | outcome = settled }, Cmd.none )


numberIn : Decode.Value -> Maybe Int
numberIn answer =
    Result.toMaybe
        (Decode.decodeValue
            (Decode.oneOf
                [ Decode.field "number" Decode.int
                , Decode.field "url" Decode.string |> Decode.andThen (\url -> String.split "/" url |> List.reverse |> List.head |> Maybe.andThen String.toInt |> Maybe.map Decode.succeed |> Maybe.withDefault (Decode.fail url))
                ]
            )
            answer
        )


received : Calls -> Source -> Decode.Value -> State -> ( State, Cmd Msg )
received calls source value model =
    case source of
        Remotes ->
            let
                parsed url =
                    let
                        rest =
                            String.split "github.com" url |> List.drop 1 |> List.head |> Maybe.withDefault ""

                        parts =
                            String.split "/" (String.dropLeft 1 rest) |> List.filter (\p -> p /= "")
                    in
                    case parts of
                        owner :: name :: _ ->
                            Just ( owner, if String.endsWith ".git" name then String.dropRight 4 name else name )

                        _ ->
                            Nothing

                found =
                    Decode.decodeValue (Decode.field "remotes" (Decode.list (Decode.field "url" Decode.string))) value
                        |> Result.withDefault []
                        |> List.filterMap parsed
                        |> List.head
            in
            case ( found, model.repo ) of
                ( Just ( owner, name ), Locating ) ->
                    ( { model | remote = Just ( owner, name ), repo = Searching ("repo:" ++ owner ++ "/" ++ name) }, Cmd.none )

                ( Nothing, Locating ) ->
                    ( { model | repo = Searching "" }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        Me ->
            let
                me =
                    Result.withDefault "" (Decode.decodeValue (Decode.field "login" Decode.string) value)
            in
            case model.repo of
                Searching "" ->
                    ( { model | me = me, repo = if me == "" then Searching "" else Searching ("user:" ++ me) }, Cmd.none )

                _ ->
                    ( { model | me = me }, Cmd.none )

        Repos ->
            let
                meta =
                    Decode.succeed Meta
                        |> with (Decode.field "full_name" Decode.string)
                        |> with (optional "description" Decode.string "")
                        |> with (optional "homepage" Decode.string "")
                        |> with (optional "stargazers_count" Decode.int 0)
                        |> with (optional "forks_count" Decode.int 0)
                        |> with (Decode.maybe (Decode.field "subscribers_count" Decode.int))
                        |> with (optional "topics" (Decode.list Decode.string) [])
                        |> with (optional "default_branch" Decode.string "main")
                        |> with (optional "language" Decode.string "")
                        |> with (optional "open_issues_count" Decode.int 0)
            in
            case ( Decode.decodeValue (Decode.field "items" (Decode.list meta)) value, model.repo ) of
                ( Ok (first :: _), Searching _ ) ->
                    case String.split "/" first.full of
                        [ owner, name ] ->
                            ( { model | repo = Found { owner = owner, name = name, meta = first }, filters = (\f -> { f | ref = first.defaultBranch, base = first.defaultBranch }) model.filters }, Cmd.none )

                        _ ->
                            ( { model | repo = Lost first.full }, Cmd.none )

                ( Ok [], Searching query ) ->
                    ( { model | repo = Lost query }, Cmd.none )

                ( Ok (first :: _), Found repo ) ->
                    ( { model | repo = Found { repo | meta = first } }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        Status ->
            ( { model | branch = Result.withDefault "" (Decode.decodeValue (Decode.field "branch" Decode.string) value) }, Cmd.none )

        _ ->
            ( { model | data = decoderOf source model.data value }, Cmd.none )


cleared : Place -> Place -> Data -> Data
cleared from place data =
    case ( from, place ) of
        ( RunAt before _, RunAt run _ ) ->
            if before == run then
                { data | log = Waiting }

            else
                { data | run = Waiting, jobs = Waiting, artifacts = Waiting, log = Waiting }

        ( _, RunAt _ _ ) ->
            { data | run = Waiting, jobs = Waiting, artifacts = Waiting, log = Waiting }

        ( _, Blob _ ) ->
            if from == place then
                data

            else
                { data | file = Waiting }

        ( _, Blamed _ ) ->
            if from == place then
                data

            else
                { data | blame = Waiting }

        ( _, Logged _ ) ->
            if from == place then
                data

            else
                { data | fileHistory = Waiting }

        ( _, IssueAt _ ) ->
            if from == place then
                data

            else
                { data | issue = Waiting, issueComments = Waiting }

        ( _, PullAt _ ) ->
            if from == place then
                data

            else
                { data | pull = Waiting, pullComments = Waiting, reviews = Waiting, threads = Waiting, changed = Waiting, commits = Waiting, checks = Waiting }

        ( _, DiscussionAt _ ) ->
            if from == place then
                data

            else
                { data | discussion = Waiting, answers = Waiting }

        _ ->
            data


filtered : Filter -> Filters -> Filters
filtered filter f =
    case filter of
        IssueState v ->
            { f | issueState = v }

        IssueLabel v ->
            { f | issueLabel = v }

        IssueAssignee v ->
            { f | issueAssignee = v }

        IssueMilestone v ->
            { f | issueMilestone = v }

        IssueQuery v ->
            { f | issueQuery = v }

        PullState v ->
            { f | pullState = v }

        PullQuery v ->
            { f | pullQuery = v }

        WorkflowOf v ->
            { f | workflow = v }

        RunStatus v ->
            { f | runStatus = v }

        RunBranch v ->
            { f | runBranch = v }

        RefOf v ->
            { f | ref = v }

        InboxOf v ->
            { f | inbox = v }

        CategoryOf v ->
            { f | category = v }

        Query v ->
            { f | query = v }

        Kind v ->
            { f | kind = v }

        Method v ->
            { f | method = v }

        Verdict v ->
            { f | verdict = v }

        Base v ->
            { f | base = v }

        Head v ->
            { f | head = v }


perform : Calls -> Repository -> State -> Action -> Task String Decode.Value
perform calls repo model action =
    let
        github tool fields =
            calls.github tool (Encode.object ([ ( "owner", Encode.string repo.owner ), ( "repo", Encode.string repo.name ) ] ++ fields))

        number n =
            Encode.int n

        event verdict =
            case verdict of
                "Approve" ->
                    "APPROVE"

                "Request changes" ->
                    "REQUEST_CHANGES"

                _ ->
                    "COMMENT"

        sideName side =
            case side of
                Widget.Before ->
                    "LEFT"

                Widget.After ->
                    "RIGHT"
    in
    case action of
        CommentOn n body ->
            github "add_issue_comment" [ ( "issue_number", number n ), ( "body", Encode.string body ) ]

        SetState n state reason ->
            github "issue_write" ([ ( "method", Encode.string "update" ), ( "issue_number", number n ), ( "state", Encode.string state ) ] ++ (if reason == "" then [] else [ ( "state_reason", Encode.string reason ) ]))

        SetLabels n chosen ->
            github "issue_write" [ ( "method", Encode.string "update" ), ( "issue_number", number n ), ( "labels", Encode.list Encode.string chosen ) ]

        SetAssignees n chosen ->
            github "issue_write" [ ( "method", Encode.string "update" ), ( "issue_number", number n ), ( "assignees", Encode.list Encode.string chosen ) ]

        CreateIssue title body ->
            github "issue_write" [ ( "method", Encode.string "create" ), ( "title", Encode.string title ), ( "body", Encode.string body ) ]

        SubmitReview n verdict body ->
            if List.isEmpty model.pending then
                github "pull_request_review_write" [ ( "method", Encode.string "create" ), ( "pullNumber", number n ), ( "event", Encode.string (event verdict) ), ( "body", Encode.string body ) ]

            else
                github "pull_request_review_write" [ ( "method", Encode.string "submit_pending" ), ( "pullNumber", number n ), ( "event", Encode.string (event verdict) ), ( "body", Encode.string body ) ]

        AddLineComment n anchor body ->
            let
                comment =
                    github "add_comment_to_pending_review"
                        [ ( "pullNumber", number n )
                        , ( "path", Encode.string anchor.path )
                        , ( "body", Encode.string body )
                        , ( "subjectType", Encode.string "LINE" )
                        , ( "line", number anchor.line )
                        , ( "side", Encode.string (sideName anchor.side) )
                        ]
            in
            if List.isEmpty model.pending then
                github "pull_request_review_write" [ ( "method", Encode.string "create" ), ( "pullNumber", number n ) ] |> Agent.andThen (\_ -> comment)

            else
                comment

        DiscardReview n ->
            github "pull_request_review_write" [ ( "method", Encode.string "delete_pending" ), ( "pullNumber", number n ) ]

        Resolve n thread ->
            github "pull_request_review_write" [ ( "method", Encode.string "resolve_thread" ), ( "pullNumber", number n ), ( "threadId", Encode.string thread ) ]

        Unresolve n thread ->
            github "pull_request_review_write" [ ( "method", Encode.string "unresolve_thread" ), ( "pullNumber", number n ), ( "threadId", Encode.string thread ) ]

        Reply n comment body ->
            github "add_reply_to_pull_request_comment" [ ( "pullNumber", number n ), ( "commentId", number comment ), ( "body", Encode.string body ) ]

        Merge n method ->
            github "merge_pull_request"
                [ ( "pullNumber", number n )
                , ( "merge_method"
                  , Encode.string
                        (case method of
                            "Create a merge commit" ->
                                "merge"

                            "Rebase and merge" ->
                                "rebase"

                            _ ->
                                "squash"
                        )
                  )
                ]

        CreatePull title body head base draft ->
            github "create_pull_request" [ ( "title", Encode.string title ), ( "body", Encode.string body ), ( "head", Encode.string head ), ( "base", Encode.string base ), ( "draft", Encode.bool (draft == Widget.On) ) ]

        ReadyForReview n ->
            github "update_pull_request" [ ( "pullNumber", number n ), ( "draft", Encode.bool False ) ]

        ClosePull n ->
            github "update_pull_request" [ ( "pullNumber", number n ), ( "state", Encode.string "closed" ) ]

        Checkout n branch ->
            calls.git "git_checkout_pull_request" (Encode.object [ ( "number", number n ), ( "branch", Encode.string branch ) ])

        RerunAll run ->
            github "actions_run_trigger" [ ( "method", Encode.string "rerun_workflow_run" ), ( "run_id", number run ) ]

        RerunFailed run ->
            github "actions_run_trigger" [ ( "method", Encode.string "rerun_failed_jobs" ), ( "run_id", number run ) ]

        Cancel run ->
            github "actions_run_trigger" [ ( "method", Encode.string "cancel_workflow_run" ), ( "run_id", number run ) ]

        Dismiss thread state ->
            calls.github "dismiss_notification" (Encode.object [ ( "threadID", Encode.string thread ), ( "state", Encode.string state ) ])

        MarkAllRead ->
            github "mark_all_notifications_read" []

        Discuss n body ->
            github "discussion_comment_write" [ ( "method", Encode.string "add" ), ( "discussionNumber", number n ), ( "body", Encode.string body ) ]

        ReplyInDiscussion node body ->
            github "discussion_comment_write" [ ( "method", Encode.string "reply" ), ( "commentNodeID", Encode.string node ), ( "body", Encode.string body ) ]

        MoveCard item status ->
            calls.github "projects_write"
                (Encode.object
                    [ ( "method", Encode.string "update_project_item" )
                    , ( "owner", Encode.string repo.owner )
                    , ( "project_number", number 1 )
                    , ( "item_id", number item )
                    , ( "updated_field", Encode.object [ ( "name", Encode.string "Status" ), ( "value", Encode.string status ) ] )
                    ]
                )

        TagRelease name notes ->
            calls.git "git_tag_create" (Encode.object [ ( "name", Encode.string name ), ( "message", Encode.string notes ) ])

        OpenFile path line ->
            calls.open (Encode.object [ ( "path", Encode.string path ), ( "line", Encode.int line ) ])



-- Live sources


subscriptions : Calls -> State -> Sub Msg
subscriptions calls model =
    let
        none =
            Encode.object []
    in
    case model.repo of
        Locating ->
            Sub.batch [ calls.gitWatch "git_remotes" none (Got Remotes) ]

        Searching "" ->
            calls.watch "get_me" none (Got Me)

        Searching query ->
            calls.watch "search_repositories" (Encode.object [ ( "query", Encode.string query ), ( "minimal_output", Encode.bool False ) ]) (Got Repos)

        Lost _ ->
            Sub.none

        Found repo ->
            Sub.batch (sources calls repo model)


sources : Calls -> Repository -> State -> List (Sub Msg)
sources calls repo model =
    let
        args fields =
            Encode.object ([ ( "owner", Encode.string repo.owner ), ( "repo", Encode.string repo.name ) ] ++ fields)

        watch tool fields source =
            calls.watch tool (args fields) (Got source)

        f =
            model.filters

        ref =
            if f.ref == "" then
                repo.meta.defaultBranch

            else
                f.ref

        pullRead n method source =
            watch "pull_request_read" [ ( "method", Encode.string method ), ( "pullNumber", Encode.int n ) ] source

        selectedJob =
            case model.place of
                RunAt _ (Just job) ->
                    Just job

                _ ->
                    Nothing
    in
    (watch "get_me" [] Me :: Maybe.withDefault [] (Maybe.map (\_ -> [ calls.gitWatch "git_status" (Encode.object []) (Got Status) ]) model.remote))
        ++ (case model.place of
                Home ->
                    [ watch "get_file_contents" [ ( "path", Encode.string "README.md" ), ( "ref", Encode.string ref ) ] Readme
                    , watch "list_branches" [ ( "perPage", Encode.int 100 ) ] Branches
                    , watch "list_tags" [] Tags
                    , watch "list_commits" [ ( "sha", Encode.string ref ), ( "perPage", Encode.int 100 ) ] History
                    , watch "get_repository_tree" [ ( "tree_sha", Encode.string ref ), ( "recursive", Encode.bool True ) ] Tree
                    , watch "list_releases" [] Releases
                    , calls.watch "search_repositories" (Encode.object [ ( "query", Encode.string ("repo:" ++ repo.meta.full) ), ( "minimal_output", Encode.bool False ) ]) (Got Repos)
                    ]

                Folder _ ->
                    [ watch "get_repository_tree" [ ( "tree_sha", Encode.string ref ), ( "recursive", Encode.bool True ) ] Tree, watch "list_branches" [ ( "perPage", Encode.int 100 ) ] Branches, watch "list_tags" [] Tags ]

                Blob path ->
                    [ watch "get_file_contents" [ ( "path", Encode.string path ), ( "ref", Encode.string ref ) ] File, watch "list_branches" [ ( "perPage", Encode.int 100 ) ] Branches, watch "list_tags" [] Tags ]

                Blamed path ->
                    [ calls.gitWatch "git_blame" (Encode.object [ ( "path", Encode.string path ) ]) (Got BlameOf) ]

                Logged path ->
                    [ watch "list_commits" [ ( "sha", Encode.string ref ), ( "path", Encode.string path ), ( "perPage", Encode.int 50 ) ] FileHistory ]

                IssueList ->
                    [ if f.issueQuery == "" then
                        watch "list_issues" ([ ( "state", Encode.string (String.toUpper f.issueState) ) ] ++ (if f.issueLabel == "Any label" then [] else [ ( "labels", Encode.list Encode.string [ f.issueLabel ] ) ])) Issues

                      else
                        watch "search_issues" [ ( "query", Encode.string ("repo:" ++ repo.meta.full ++ " is:" ++ f.issueState ++ " " ++ f.issueQuery) ) ] IssueHits
                    , watch "list_label" [] Labels
                    , watch "list_repository_collaborators" [] People
                    ]

                IssueAt n ->
                    [ watch "issue_read" [ ( "method", Encode.string "get" ), ( "issue_number", Encode.int n ) ] IssueOne
                    , watch "issue_read" [ ( "method", Encode.string "get_comments" ), ( "issue_number", Encode.int n ) ] IssueComments
                    , watch "list_label" [] Labels
                    , watch "list_repository_collaborators" [] People
                    ]

                IssueNew ->
                    []

                PullList ->
                    [ if f.pullQuery == "" then
                        watch "list_pull_requests" [ ( "state", Encode.string f.pullState ), ( "perPage", Encode.int 50 ) ] Pulls

                      else
                        watch "search_pull_requests" [ ( "query", Encode.string ("repo:" ++ repo.meta.full ++ " is:" ++ f.pullState ++ " " ++ f.pullQuery) ) ] PullHits
                    , watch "list_label" [] Labels
                    , watch "list_pull_requests" [ ( "state", Encode.string "open" ), ( "head", Encode.string (repo.owner ++ ":" ++ model.branch) ) ] Merged
                    ]

                PullAt n ->
                    [ pullRead n "get" PullOne
                    , pullRead n "get_comments" PullComments
                    , pullRead n "get_reviews" Reviews
                    , pullRead n "get_review_comments" Threads
                    , pullRead n "get_files" ChangedFiles
                    , pullRead n "get_commits" PullCommits
                    , pullRead n "get_check_runs" Checks
                    , watch "list_label" [] Labels
                    , watch "list_repository_collaborators" [] People
                    ]

                PullNew ->
                    [ watch "list_branches" [ ( "perPage", Encode.int 100 ) ] Branches ]

                RunList ->
                    [ watch "actions_list" [ ( "method", Encode.string "list_workflows" ) ] Workflows
                    , watch "actions_list"
                        ([ ( "method", Encode.string "list_workflow_runs" ), ( "perPage", Encode.int 50 ) ]
                            ++ (case List.filter (\w -> w.name == f.workflow) (Feed.withDefault [] model.data.workflows) of
                                    w :: _ ->
                                        [ ( "resource_id", Encode.string (String.fromInt w.id) ) ]

                                    [] ->
                                        []
                               )
                            ++ [ ( "workflow_runs_filter"
                                 , Encode.object
                                    ((if f.runStatus == "Any status" then [] else [ ( "status", Encode.string (String.toLower (String.replace " " "_" f.runStatus)) ) ])
                                        ++ (if f.runBranch == "Any branch" then [] else [ ( "branch", Encode.string f.runBranch ) ])
                                    )
                                 )
                               ]
                        )
                        Runs
                    ]

                RunAt run _ ->
                    [ watch "actions_get" [ ( "method", Encode.string "get_workflow_run" ), ( "resource_id", Encode.string (String.fromInt run) ) ] RunOne
                    , watch "actions_list" [ ( "method", Encode.string "list_workflow_jobs" ), ( "resource_id", Encode.string (String.fromInt run) ) ] Jobs
                    , watch "actions_list" [ ( "method", Encode.string "list_workflow_run_artifacts" ), ( "resource_id", Encode.string (String.fromInt run) ) ] Artifacts
                    ]
                        ++ Maybe.withDefault [] (Maybe.map (\job -> [ watch "get_job_logs" [ ( "job_id", Encode.int job ), ( "return_content", Encode.bool True ) ] Log ]) selectedJob)

                ReleaseList ->
                    [ watch "list_releases" [] Releases, watch "list_tags" [] Tags ]

                ReleaseDraft ->
                    [ watch "list_releases" [] Releases, watch "list_pull_requests" [ ( "state", Encode.string "closed" ), ( "perPage", Encode.int 100 ) ] Merged ]

                DiscussionList ->
                    [ watch "list_discussions" [] Topics, watch "list_discussion_categories" [] Categories ]

                DiscussionAt n ->
                    [ watch "get_discussion" [ ( "discussionNumber", Encode.int n ) ] DiscussionOne
                    , watch "get_discussion_comments" [ ( "discussionNumber", Encode.int n ), ( "includeReplies", Encode.bool True ) ] Answers
                    ]

                Board ->
                    [ calls.watch "projects_list" (Encode.object [ ( "method", Encode.string "list_project_items" ), ( "owner", Encode.string repo.owner ), ( "project_number", Encode.int 1 ), ( "field_names", Encode.list Encode.string [ "Status", "Priority" ] ) ]) (Got Cards) ]

                Inbox ->
                    [ calls.watch "list_notifications"
                        (Encode.object
                            [ ( "filter"
                              , Encode.string
                                    (case f.inbox of
                                        "All" ->
                                            "include_read_notifications"

                                        "Participating" ->
                                            "only_participating"

                                        _ ->
                                            "default"
                                    )
                              )
                            ]
                        )
                        (Got Notices)
                    ]

                Finder ->
                    if String.trim f.query == "" then
                        []

                    else
                        case f.kind of
                            "Issues" ->
                                [ calls.watch "search_issues" (Encode.object [ ( "query", Encode.string ("repo:" ++ repo.meta.full ++ " " ++ f.query) ) ]) (Got IssueHits) ]

                            "Pull requests" ->
                                [ calls.watch "search_pull_requests" (Encode.object [ ( "query", Encode.string ("repo:" ++ repo.meta.full ++ " " ++ f.query) ) ]) (Got PullHits) ]

                            _ ->
                                [ calls.watch "search_code" (Encode.object [ ( "query", Encode.string (f.query ++ " repo:" ++ repo.meta.full) ) ]) (Got CodeHits) ]
           )



-- Drawing


tabs : List ( String, Place )
tabs =
    [ ( "Code", Home )
    , ( "Issues", IssueList )
    , ( "Pull requests", PullList )
    , ( "Discussions", DiscussionList )
    , ( "Actions", RunList )
    , ( "Projects", Board )
    , ( "Releases", ReleaseList )
    , ( "Notifications", Inbox )
    , ( "Search", Finder )
    ]


tabOf : Place -> String
tabOf place =
    case place of
        Home ->
            "Code"

        Folder _ ->
            "Code"

        Blob _ ->
            "Code"

        Blamed _ ->
            "Code"

        Logged _ ->
            "Code"

        IssueList ->
            "Issues"

        IssueAt _ ->
            "Issues"

        IssueNew ->
            "Issues"

        PullList ->
            "Pull requests"

        PullAt _ ->
            "Pull requests"

        PullNew ->
            "Pull requests"

        RunList ->
            "Actions"

        RunAt _ _ ->
            "Actions"

        ReleaseList ->
            "Releases"

        ReleaseDraft ->
            "Releases"

        DiscussionList ->
            "Discussions"

        DiscussionAt _ ->
            "Discussions"

        Board ->
            "Projects"

        Inbox ->
            "Notifications"

        Finder ->
            "Search"


when : String -> String
when iso =
    String.replace "T" " " (String.left 16 iso)


short : String -> String
short sha =
    String.left 7 sha


firstLine : String -> String
firstLine text =
    Maybe.withDefault "" (List.head (String.lines text))


plural : Int -> String -> String
plural count word =
    String.fromInt count
        ++ " "
        ++ (if count == 1 then
                word

            else
                word ++ "s"
           )


feedOr : Feed a -> (a -> Widget Msg) -> Widget Msg
feedOr feed draw =
    case feed of
        Waiting ->
            Widget.skeleton 3

        Ready value ->
            draw value

        Refused error ->
            Widget.notification Widget.Error "GitHub refused" (Encode.encode 0 error)

        Garbled report ->
            Widget.notification Widget.Error "The answer did not read as expected" report


runState : String -> String -> Widget Msg
runState status conclusion =
    case ( status, conclusion ) of
        ( "queued", _ ) ->
            Widget.status Bus.Queued "Queued"

        ( "waiting", _ ) ->
            Widget.status Bus.Queued "Waiting"

        ( "in_progress", _ ) ->
            Widget.status Bus.Running "In progress"

        ( _, "success" ) ->
            Widget.status Bus.Done "Success"

        ( _, "failure" ) ->
            Widget.status Bus.Failed "Failure"

        ( _, "cancelled" ) ->
            Widget.status Bus.Stopped "Cancelled"

        ( _, "skipped" ) ->
            Widget.status Bus.Stopped "Skipped"

        _ ->
            Widget.status Bus.Queued status


pullTag : Pull -> Widget Msg
pullTag pull =
    if pull.merged then
        Widget.tag Widget.Purple "Merged"

    else if pull.state == "closed" then
        Widget.tag Widget.Red "Closed"

    else if pull.draft then
        Widget.tag Widget.Gray "Draft"

    else
        Widget.tag Widget.Green "Open"


issueTag : Issue -> Widget Msg
issueTag issue =
    if issue.state == "open" then
        Widget.tag Widget.Green "Open"

    else if issue.reason == "not_planned" then
        Widget.tag Widget.Gray "Closed as not planned"

    else
        Widget.tag Widget.Purple "Closed"


chips : State -> List String -> Widget Msg
chips model chosen =
    let
        known =
            Feed.withDefault [] model.data.labels

        colorOf name =
            Maybe.withDefault "8d8d8d" (List.head (List.filterMap (\l -> if l.name == name then Just l.color else Nothing) known))
    in
    Widget.line (List.map (\name -> Widget.labelTag name (colorOf name)) chosen)


view : State -> Widget Msg
view model =
    case model.repo of
        Locating ->
            Widget.screen (named model) (Widget.page { title = named model, subtitle = "Finding the repository from the project's remotes", actions = [], body = Widget.skeleton 4 })

        Searching query ->
            Widget.screen (named model) (Widget.page { title = named model, subtitle = "Looking up " ++ query, actions = [], body = Widget.skeleton 4 })

        Lost query ->
            Widget.screen (named model)
                (Widget.page
                    { title = named model
                    , subtitle = "No repository"
                    , actions = []
                    , body = Widget.emptyState Widget.NotFound "No GitHub repository found" ("Nothing answered " ++ (if query == "" then "for this project: add a github.com remote." else query)) []
                    }
                )

        Found repo ->
            let
                page =
                    screenOf model repo

                outcome =
                    case model.outcome of
                        Idle ->
                            []

                        Busy action ->
                            [ Widget.loading Widget.Active (describe action) ]

                        Succeeded action ->
                            [ Widget.notification Widget.Success "Done" (describe action) ]

                        Failed action problem ->
                            [ Widget.notification Widget.Error ("Could not " ++ String.toLower (describe action)) problem ]

                confirm =
                    case model.confirming of
                        Just action ->
                            [ Widget.dialog { title = describe action ++ "?", open = Widget.On, body = Widget.text (repo.meta.full ++ ": this changes the repository on GitHub."), confirm = describe action, onConfirm = Act action, onClose = Unconfirm } ]

                        Nothing ->
                            []

                body =
                    Widget.column (outcome ++ confirm ++ [ page.body ])
            in
            case model.scope of
                Workspace ->
                    Widget.screen "GitHub"
                        (Widget.page
                            { title = repo.meta.full
                            , subtitle = repo.meta.description
                            , actions = page.actions
                            , body =
                                Widget.column
                                    [ Widget.line
                                        ([ Widget.tag Widget.Gray "Public"
                                         , Widget.tag Widget.CoolGray ("★ " ++ String.fromInt repo.meta.stars ++ " stars")
                                         , Widget.tag Widget.CoolGray (plural repo.meta.forks "fork")
                                         ]
                                            ++ Maybe.withDefault [] (Maybe.map (\w -> [ Widget.tag Widget.CoolGray (plural w "watcher") ]) repo.meta.watchers)
                                        )
                                    , Widget.tabNav (List.map Tuple.first tabs) (tabOf model.place) Tab
                                    , Widget.line [ Widget.heading page.title, Widget.muted page.subtitle ]
                                    , body
                                    ]
                            }
                        )

                Alone title ->
                    Widget.screen title (Widget.page { title = page.title, subtitle = page.subtitle ++ " · " ++ repo.meta.full, actions = page.actions, body = body })


named : State -> String
named model =
    case model.scope of
        Workspace ->
            "GitHub"

        Alone title ->
            title


describe : Action -> String
describe action =
    case action of
        CommentOn n _ ->
            "Comment on #" ++ String.fromInt n

        SetState n state _ ->
            (if state == "closed" then "Close #" else "Reopen #") ++ String.fromInt n

        SetLabels n _ ->
            "Set the labels of #" ++ String.fromInt n

        SetAssignees n _ ->
            "Set the assignees of #" ++ String.fromInt n

        CreateIssue title _ ->
            "Create issue " ++ title

        SubmitReview n verdict _ ->
            verdict ++ " on #" ++ String.fromInt n

        AddLineComment _ anchor _ ->
            "Add a review comment on " ++ anchor.path ++ ":" ++ String.fromInt anchor.line

        DiscardReview n ->
            "Discard the pending review of #" ++ String.fromInt n

        Resolve _ _ ->
            "Resolve conversation"

        Unresolve _ _ ->
            "Unresolve conversation"

        Reply _ _ _ ->
            "Reply"

        Merge n method ->
            method ++ " #" ++ String.fromInt n

        CreatePull title _ _ _ _ ->
            "Create pull request " ++ title

        ReadyForReview n ->
            "Mark #" ++ String.fromInt n ++ " ready for review"

        ClosePull n ->
            "Close pull request #" ++ String.fromInt n

        Checkout n branch ->
            "Check out #" ++ String.fromInt n ++ " as " ++ branch

        RerunAll run ->
            "Re-run all jobs of run " ++ String.fromInt run

        RerunFailed run ->
            "Re-run failed jobs of run " ++ String.fromInt run

        Cancel run ->
            "Cancel run " ++ String.fromInt run

        Dismiss _ state ->
            if state == "done" then
                "Mark as done"

            else
                "Mark as read"

        MarkAllRead ->
            "Mark all as read"

        Discuss n _ ->
            "Comment on discussion #" ++ String.fromInt n

        ReplyInDiscussion _ _ ->
            "Reply in the discussion"

        MoveCard _ status ->
            "Move to " ++ status

        TagRelease name _ ->
            "Create tag " ++ name

        OpenFile path _ ->
            "Open " ++ path


type alias Page =
    { title : String, subtitle : String, actions : List (Widget Msg), body : Widget Msg }


screenOf : State -> Repository -> Page
screenOf model repo =
    case model.place of
        Home ->
            homePage model repo

        Folder path ->
            codePage model repo path

        Blob path ->
            blobPage model repo path

        Blamed path ->
            blamePage model path

        Logged path ->
            historyPage model path

        IssueList ->
            issuesPage model

        IssueAt n ->
            issuePage model n

        IssueNew ->
            newIssuePage model

        PullList ->
            pullsPage model repo

        PullAt n ->
            pullPage model n

        PullNew ->
            newPullPage model repo

        RunList ->
            runsPage model

        RunAt run job ->
            runPage model run job

        ReleaseList ->
            releasesPage model

        ReleaseDraft ->
            draftPage model

        DiscussionList ->
            discussionsPage model

        DiscussionAt n ->
            discussionPage model n

        Board ->
            boardPage model

        Inbox ->
            inboxPage model

        Finder ->
            searchPage model



-- Repository home and code


refPicker : State -> Repository -> Widget Msg
refPicker model repo =
    let
        branches =
            List.map Tuple.first (Feed.withDefault [] model.data.branches)

        tags =
            Feed.withDefault [] model.data.tags

        current =
            if model.filters.ref == "" then
                repo.meta.defaultBranch

            else
                model.filters.ref
    in
    Widget.dropdown "Branch or tag" (branches ++ tags) current (\picked -> Filtered (RefOf picked))


listing : State -> String -> Widget Msg
listing model folder =
    feedOr model.data.tree
        (\entries ->
            let
                prefix =
                    if folder == "" then
                        ""

                    else
                        folder ++ "/"

                inside =
                    List.filter
                        (\entry -> String.startsWith prefix entry.path && entry.path /= folder && not (String.contains "/" (String.dropLeft (String.length prefix) entry.path)))
                        entries

                ordered =
                    List.filter .folder inside ++ List.filter (\e -> not e.folder) inside

                row entry =
                    let
                        name =
                            String.dropLeft (String.length prefix) entry.path
                    in
                    if entry.folder then
                        [ Widget.line [ Widget.icon Widget.FolderIcon, Widget.link name (Go (Folder entry.path)) ], Widget.muted "" ]

                    else
                        [ Widget.line [ Widget.icon Widget.DocumentIcon, Widget.link name (Go (Blob entry.path)) ], Widget.muted (size entry.size) ]
            in
            if List.isEmpty ordered then
                Widget.emptyState Widget.NoData "Empty folder" "Nothing here on this branch." []

            else
                Widget.structuredList [ "Name", "Size" ] (List.map row ordered)
        )


size : Int -> String
size bytes =
    if bytes >= 1048576 then
        String.fromInt (bytes // 1048576) ++ " MB"

    else if bytes >= 1024 then
        String.fromInt (bytes // 1024) ++ " KB"

    else
        String.fromInt bytes ++ " B"


crumbs : String -> Widget Msg
crumbs path =
    let
        parts =
            String.split "/" path |> List.filter (\p -> p /= "")

        prefixes =
            List.indexedMap (\i part -> ( part, String.join "/" (List.take (i + 1) parts) )) parts
    in
    Widget.breadcrumb (( "Code", Go Home ) :: List.map (\( part, at ) -> ( part, Go (Folder at) )) prefixes)


homePage : State -> Repository -> Page
homePage model repo =
    let
        latest =
            feedOr model.data.history
                (\history ->
                    case history of
                        c :: _ ->
                            Widget.tile [ Widget.line [ Widget.avatar c.author, Widget.label c.author, Widget.text (firstLine c.message), Widget.code (short c.sha), Widget.muted (when c.date) ], Widget.muted (plural (List.length history) "commit") ]

                        [] ->
                            Widget.muted "No commits"
                )

        contributors =
            feedOr model.data.history
                (\history ->
                    let
                        counted =
                            List.foldl
                                (\c acc ->
                                    if c.author == "" then
                                        acc

                                    else if List.any (\( who, _ ) -> who == c.author) acc then
                                        List.map (\( who, n ) -> if who == c.author then ( who, n + 1 ) else ( who, n )) acc

                                    else
                                        acc ++ [ ( c.author, 1 ) ]
                                )
                                []
                                history
                                |> List.sortBy (\( _, n ) -> negate n)
                    in
                    Widget.column [ Widget.label (plural (List.length counted) "contributor"), Widget.structuredList [] (List.map (\( who, n ) -> [ Widget.line [ Widget.avatar who, Widget.text who ], Widget.muted (plural n "commit") ]) (List.take 8 counted)) ]
                )

        languages =
            feedOr model.data.tree
                (\entries ->
                    let
                        languageOf path =
                            let
                                extension =
                                    String.split "." path |> List.reverse |> List.head |> Maybe.withDefault ""
                            in
                            case extension of
                                "ts" ->
                                    "TypeScript"

                                "tsx" ->
                                    "TypeScript"

                                "js" ->
                                    "JavaScript"

                                "mjs" ->
                                    "JavaScript"

                                "jsx" ->
                                    "JavaScript"

                                "css" ->
                                    "CSS"

                                "mdx" ->
                                    "MDX"

                                "prisma" ->
                                    "Prisma"

                                "ml" ->
                                    "OCaml"

                                "py" ->
                                    "Python"

                                "go" ->
                                    "Go"

                                "rs" ->
                                    "Rust"

                                _ ->
                                    ""

                        totals =
                            List.foldl
                                (\entry acc ->
                                    let
                                        lang =
                                            languageOf entry.path
                                    in
                                    if entry.folder || lang == "" then
                                        acc

                                    else if List.any (\( l, _ ) -> l == lang) acc then
                                        List.map (\( l, n ) -> if l == lang then ( l, n + entry.size ) else ( l, n )) acc

                                    else
                                        acc ++ [ ( lang, entry.size ) ]
                                )
                                []
                                entries
                                |> List.sortBy (\( _, n ) -> negate n)

                        whole =
                            max 1 (List.sum (List.map Tuple.second totals))
                    in
                    Widget.column
                        [ Widget.chart Widget.MeterChart "Languages" (List.map (\( lang, n ) -> { group = lang, key = "Languages", value = toFloat (round (toFloat n * 1000 / toFloat whole)) / 10 }) totals)
                        , Widget.structuredList [] (List.map (\( lang, n ) -> [ Widget.text lang, Widget.muted (String.fromFloat (toFloat (round (toFloat n * 1000 / toFloat whole)) / 10) ++ " %") ]) totals)
                        ]
                )

        about =
            Widget.card "About"
                (Widget.column
                    ([ Widget.text repo.meta.description ]
                        ++ (if repo.meta.homepage == "" then [] else [ Widget.externalLink repo.meta.homepage repo.meta.homepage ])
                        ++ [ Widget.muted (String.join " · " repo.meta.topics)
                           , Widget.keyValue
                                ([ ( "Stars", String.fromInt repo.meta.stars ), ( "Forks", String.fromInt repo.meta.forks ) ]
                                    ++ Maybe.withDefault [] (Maybe.map (\w -> [ ( "Watchers", String.fromInt w ) ]) repo.meta.watchers)
                                    ++ [ ( "Open issues and pull requests", String.fromInt repo.meta.openIssues ) ]
                                )
                           ]
                    )
                )
                []

        refs =
            Widget.card "Branches and tags"
                (Widget.column
                    [ Widget.keyValue [ ( "Branches", String.fromInt (List.length (Feed.withDefault [] model.data.branches)) ), ( "Tags", String.fromInt (List.length (Feed.withDefault [] model.data.tags)) ) ]
                    , Widget.line (List.map (\( name, protected ) -> Widget.tag (if protected then Widget.Teal else Widget.Gray) name) (List.take 8 (Feed.withDefault [] model.data.branches)))
                    ]
                )
                []

        release =
            Widget.card "Releases"
                (feedOr model.data.releases
                    (\releases ->
                        case List.filter (\r -> not r.draft && not r.prerelease) releases of
                            latestRelease :: _ ->
                                Widget.column [ Widget.line [ Widget.link latestRelease.name (Go ReleaseList), Widget.tag Widget.Green "Latest" ], Widget.muted (latestRelease.tag ++ " · " ++ when latestRelease.published), Widget.muted (plural (List.length releases) "release") ]

                            [] ->
                                Widget.muted "No releases published"
                    )
                )
                []
    in
    { title = "Code"
    , subtitle = "Branch " ++ (if model.filters.ref == "" then repo.meta.defaultBranch else model.filters.ref)
    , actions = []
    , body =
        Widget.grid
            [ ( 11
              , Widget.column
                    [ Widget.line [ refPicker model repo, Widget.tonedButton Widget.Muted "Go to file" (Go Finder) ]
                    , latest
                    , listing model ""
                    , Widget.card "README.md" (feedOr model.data.readme Widget.markdown) []
                    ]
              )
            , ( 5, Widget.column [ about, release, refs, Widget.card "Contributors" contributors [], Widget.card "Languages" languages [] ] )
            ]
    }


codePage : State -> Repository -> String -> Page
codePage model repo path =
    { title = path
    , subtitle = "Folder"
    , actions = []
    , body = Widget.column [ Widget.line [ refPicker model repo ], crumbs path, listing model path ]
    }


blobPage : State -> Repository -> String -> Page
blobPage model repo path =
    { title = path
    , subtitle = "File on " ++ (if model.filters.ref == "" then repo.meta.defaultBranch else model.filters.ref)
    , actions = [ Widget.button "Open in Code" (Act (OpenFile path 1)), Widget.button "Blame" (Go (Blamed path)), Widget.button "History" (Go (Logged path)) ]
    , body =
        Widget.column
            [ Widget.line [ refPicker model repo ]
            , crumbs path
            , feedOr model.data.file (\text -> Widget.column [ Widget.muted (plural (List.length (String.lines text)) "line"), Widget.editor path "" text ])
            ]
    }


blamePage : State -> String -> Page
blamePage model path =
    { title = path
    , subtitle = "Blame from the project's git"
    , actions = [ Widget.button "Open in Code" (Act (OpenFile path 1)), Widget.button "History" (Go (Logged path)), Widget.button "View file" (Go (Blob path)) ]
    , body =
        Widget.column
            [ crumbs path
            , Widget.muted "GitHub's MCP server has no blame tool: the lines come from git blame of the local checkout."
            , feedOr model.data.blame
                (\lines ->
                    Widget.table [ "Commit", "Author", "Date", "Line", "Code" ]
                        (List.map (\b -> [ Widget.code b.hash, Widget.muted b.author, Widget.muted b.date, Widget.link (String.fromInt b.line) (Act (OpenFile path b.line)), Widget.code b.text ]) lines)
                )
            ]
    }


historyPage : State -> String -> Page
historyPage model path =
    { title = path
    , subtitle = "History"
    , actions = [ Widget.button "View file" (Go (Blob path)), Widget.button "Blame" (Go (Blamed path)) ]
    , body =
        Widget.column
            [ crumbs path
            , feedOr model.data.fileHistory
                (\commits ->
                    if List.isEmpty commits then
                        Widget.emptyState Widget.NoData "No history" "No commit touched this file." []

                    else
                        Widget.structuredList [ "Commit", "Message", "Author", "Date" ] (List.map (\c -> [ Widget.code (short c.sha), Widget.text (firstLine c.message), Widget.muted c.author, Widget.muted (when c.date) ]) commits)
                )
            ]
    }



-- Issues


issuesPage : State -> Page
issuesPage model =
    let
        f =
            model.filters

        all =
            if f.issueQuery == "" then
                model.data.issues

            else
                model.data.issueHits

        keep issue =
            (f.issueAssignee == "Anyone" || List.member f.issueAssignee issue.assignees)
                && (f.issueMilestone == "Any milestone" || issue.milestone == f.issueMilestone)
                && (f.issueLabel == "Any label" || List.member f.issueLabel issue.labels)

        milestones =
            Feed.withDefault [] model.data.issues |> List.map .milestone |> List.filter (\m -> m /= "") |> List.foldl (\m acc -> if List.member m acc then acc else acc ++ [ m ]) []
    in
    { title = "Issues"
    , subtitle = "Open and closed issues"
    , actions = [ Widget.button "New issue" (Go IssueNew) ]
    , body =
        Widget.column
            [ Widget.line
                [ Widget.switcherOn [ ( "Open", Widget.none ), ( "Closed", Widget.none ) ] (\picked -> Filtered (IssueState (String.toLower picked)))
                , Widget.dropdown "Label" ("Any label" :: List.map .name (Feed.withDefault [] model.data.labels)) f.issueLabel (\v -> Filtered (IssueLabel v))
                , Widget.dropdown "Assignee" ("Anyone" :: Feed.withDefault [] model.data.people) f.issueAssignee (\v -> Filtered (IssueAssignee v))
                , Widget.dropdown "Milestone" ("Any milestone" :: milestones) f.issueMilestone (\v -> Filtered (IssueMilestone v))
                ]
            , Widget.search "Search all issues" (\v -> Filtered (IssueQuery v))
            , feedOr all
                (\issues ->
                    case List.filter keep issues of
                        [] ->
                            Widget.emptyState Widget.NotFound "No issues match" "Change the filters or the search." []

                        kept ->
                            Widget.table [ "#", "Title", "Labels", "Assignees", "Milestone", "Comments", "Updated" ]
                                (List.map
                                    (\issue ->
                                        [ Widget.muted ("#" ++ String.fromInt issue.number)
                                        , Widget.link issue.title (Go (IssueAt issue.number))
                                        , chips model issue.labels
                                        , Widget.muted (String.join ", " issue.assignees)
                                        , Widget.muted issue.milestone
                                        , Widget.muted (String.fromInt issue.comments)
                                        , Widget.muted (when issue.updated)
                                        ]
                                    )
                                    kept
                                )
                )
            ]
    }


composer : String -> (String -> Msg) -> Outcome -> Widget Msg
composer placeholder submit outcome =
    case outcome of
        Busy _ ->
            Widget.loading Widget.Active "Sending"

        _ ->
            Widget.column [ Widget.textArea placeholder submit, Widget.muted "Markdown is supported. Ctrl+Enter sends." ]


issuePage : State -> Int -> Page
issuePage model n =
    case model.data.issue of
        Ready ( issue, refs ) ->
            if issue.number /= n then
                { title = "#" ++ String.fromInt n, subtitle = "", actions = [], body = Widget.skeleton 4 }

            else
                let
                    opened =
                        Widget.Said { author = issue.author, at = "opened " ++ when issue.created, body = Widget.markdown issue.body, aside = [] }

                    comments =
                        List.map (\c -> Widget.Said { author = c.author, at = when c.at, body = Widget.markdown c.body, aside = [] }) (Feed.withDefault [] model.data.issueComments)

                    referenced =
                        List.map (\r -> Widget.Happened { icon = Widget.CodeIcon, text = "Linked pull request #" ++ String.fromInt r.number ++ " " ++ r.title ++ " (" ++ r.state ++ ")", at = "" }) refs

                    closed =
                        if issue.state == "closed" then
                            [ Widget.Happened { icon = Widget.CheckIcon, text = issue.closedBy ++ " closed this as " ++ (if issue.reason == "not_planned" then "not planned" else "completed"), at = when issue.closedAt } ]

                        else
                            []

                    stateActions =
                        if issue.state == "open" then
                            [ Widget.button "Close issue" (Act (SetState n "closed" "completed")), Widget.button "Close as not planned" (Act (SetState n "closed" "not_planned")) ]

                        else
                            [ Widget.button "Reopen issue" (Act (SetState n "open" "")) ]

                    sidebar =
                        Widget.column
                            [ Widget.multiSelect "Assignees" (Feed.withDefault [] model.data.people) issue.assignees (\chosen -> Act (SetAssignees n chosen))
                            , Widget.multiSelect "Labels" (List.map .name (Feed.withDefault [] model.data.labels)) issue.labels (\chosen -> Act (SetLabels n chosen))
                            , chips model issue.labels
                            , Widget.keyValue [ ( "Milestone", if issue.milestone == "" then "None" else issue.milestone ) ]
                            , Widget.label "Development"
                            , if List.isEmpty refs then
                                Widget.muted "No linked pull requests"

                              else
                                Widget.column (List.map (\r -> Widget.line [ Widget.link ("#" ++ String.fromInt r.number ++ " " ++ r.title) (Go (PullAt r.number)), Widget.tag (if r.state == "merged" then Widget.Purple else if r.state == "open" then Widget.Green else Widget.Gray) r.state ]) refs)
                            ]
                in
                { title = issue.title ++ " #" ++ String.fromInt n
                , subtitle = issue.author ++ " opened this issue " ++ when issue.created ++ " · " ++ plural issue.comments "comment"
                , actions = stateActions
                , body =
                    Widget.column
                        [ Widget.breadcrumb [ ( "Issues", Go IssueList ), ( "#" ++ String.fromInt n, Go (IssueAt n) ) ]
                        , Widget.line [ issueTag issue, chips model issue.labels ]
                        , Widget.grid
                            [ ( 11, Widget.column [ Widget.conversation ([ opened ] ++ comments ++ referenced ++ closed), composer "Leave a comment" (\body -> Act (CommentOn n body)) model.outcome ] )
                            , ( 5, sidebar )
                            ]
                        ]
                }

        other ->
            { title = "#" ++ String.fromInt n, subtitle = "", actions = [], body = feedOr (Feed.map (\_ -> ()) other) (\_ -> Widget.none) }


newIssuePage : State -> Page
newIssuePage model =
    { title = "New issue"
    , subtitle = "Title, then the description; Ctrl+Enter creates it"
    , actions = []
    , body =
        Widget.column
            [ Widget.breadcrumb [ ( "Issues", Go IssueList ), ( "New", Go IssueNew ) ]
            , Widget.textInput "Title" "Title" (Typed IssueTitle)
            , if String.trim model.issueTitle == "" then
                Widget.muted "Type a title first."

              else
                composer "Description" (\body -> Act (CreateIssue model.issueTitle body)) model.outcome
            ]
    }



-- Pull requests


pullsPage : State -> Repository -> Page
pullsPage model repo =
    let
        f =
            model.filters

        all =
            if f.pullQuery == "" then
                model.data.pulls

            else
                model.data.pullHits

        compare =
            case model.data.merged of
                Ready [] ->
                    if model.branch /= "" && model.branch /= repo.meta.defaultBranch then
                        [ Widget.notification Widget.Info ("Your branch " ++ model.branch ++ " has no pull request") "Compare it with the default branch and open one.", Widget.button "Compare & pull request" (Go PullNew) ]

                    else
                        []

                _ ->
                    []
    in
    { title = "Pull requests"
    , subtitle = "Open, merged and closed pull requests"
    , actions = [ Widget.button "New pull request" (Go PullNew) ]
    , body =
        Widget.column
            (compare
                ++ [ Widget.line [ Widget.switcherOn [ ( "Open", Widget.none ), ( "Closed", Widget.none ), ( "All", Widget.none ) ] (\picked -> Filtered (PullState (String.toLower picked))) ]
                   , Widget.search "Search pull requests, e.g. review:required or status:failure" (\v -> Filtered (PullQuery v))
                   , feedOr all
                        (\pulls ->
                            if List.isEmpty pulls then
                                Widget.emptyState Widget.NotFound "No pull requests match" "Change the filter or the search." []

                            else
                                Widget.table [ "#", "Title", "State", "Labels", "Author", "Branch", "Updated" ]
                                    (List.map
                                        (\pull ->
                                            [ Widget.muted ("#" ++ String.fromInt pull.number)
                                            , Widget.link pull.title (Go (PullAt pull.number))
                                            , pullTag pull
                                            , chips model pull.labels
                                            , Widget.muted pull.author
                                            , Widget.code pull.head
                                            , Widget.muted (when pull.updated)
                                            ]
                                        )
                                        pulls
                                    )
                        )
                   ]
            )
    }


pullPage : State -> Int -> Page
pullPage model n =
    case model.data.pull of
        Ready pull ->
            if pull.number /= n then
                { title = "#" ++ String.fromInt n, subtitle = "", actions = [], body = Widget.skeleton 4 }

            else
                let
                    actions =
                        (if pull.state == "open" && model.remote /= Nothing then
                            [ Widget.button "Check out locally" (Act (Checkout n pull.head)) ]

                         else
                            []
                        )
                            ++ (if pull.draft && pull.state == "open" then
                                    [ Widget.button "Ready for review" (Act (ReadyForReview n)) ]

                                else
                                    []
                               )
                            ++ (if pull.state == "open" then
                                    [ Widget.tonedButton Widget.Danger "Close pull request" (Act (ClosePull n)) ]

                                else
                                    []
                               )

                    threads =
                        Feed.withDefault [] model.data.threads

                    unresolved =
                        List.length (List.filter (\t -> not t.resolved) threads)
                in
                { title = pull.title ++ " #" ++ String.fromInt n
                , subtitle =
                    pull.author
                        ++ (if pull.merged then " merged " else " wants to merge ")
                        ++ plural pull.commits "commit"
                        ++ " into "
                        ++ pull.base
                        ++ " from "
                        ++ pull.head
                , actions = actions
                , body =
                    Widget.column
                        [ Widget.breadcrumb [ ( "Pull requests", Go PullList ), ( "#" ++ String.fromInt n, Go (PullAt n) ) ]
                        , Widget.line [ pullTag pull, chips model pull.labels, Widget.tag Widget.Green ("+" ++ String.fromInt pull.additions), Widget.tag Widget.Red ("−" ++ String.fromInt pull.deletions), Widget.muted (plural unresolved "unresolved conversation") ]
                        , Widget.tabs
                            [ ( "Conversation", conversationTab model pull )
                            , ( "Commits " ++ String.fromInt pull.commits, commitsTab model )
                            , ( "Checks " ++ String.fromInt (List.length (Feed.withDefault [] model.data.checks)), checksTab model )
                            , ( "Files changed " ++ String.fromInt pull.files, filesTab model pull )
                            ]
                        ]
                }

        other ->
            { title = "#" ++ String.fromInt n, subtitle = "", actions = [], body = feedOr (Feed.map (\_ -> ()) other) (\_ -> Widget.none) }


conversationTab : State -> Pull -> Widget Msg
conversationTab model pull =
    let
        n =
            pull.number

        reviews =
            Feed.withDefault [] model.data.reviews

        verdicts =
            List.foldl (\r acc -> ( r.reviewer, r.state ) :: List.filter (\( who, _ ) -> who /= r.reviewer) acc) [] reviews

        approvals =
            List.length (List.filter (\( _, state ) -> state == "APPROVED") verdicts)

        checks =
            Feed.withDefault [] model.data.checks

        failing =
            List.filter (\c -> c.conclusion == "failure" || c.conclusion == "cancelled") checks

        running =
            List.filter (\c -> c.status /= "completed") checks

        posts =
            Widget.Said { author = pull.author, at = "opened " ++ when pull.created, body = Widget.markdown pull.body, aside = [] }
                :: List.map
                    (\r ->
                        Widget.Said
                            { author = r.reviewer
                            , at = when r.at
                            , body = if r.body == "" then Widget.muted "No comment" else Widget.markdown r.body
                            , aside =
                                [ case r.state of
                                    "APPROVED" ->
                                        Widget.tag Widget.Green "Approved"

                                    "CHANGES_REQUESTED" ->
                                        Widget.tag Widget.Red "Changes requested"

                                    _ ->
                                        Widget.tag Widget.Gray "Reviewed"
                                ]
                            }
                    )
                    reviews
                ++ List.map (\c -> Widget.Said { author = c.author, at = when c.at, body = Widget.markdown c.body, aside = [] }) (Feed.withDefault [] model.data.pullComments)
                ++ (if pull.merged then
                        [ Widget.Happened { icon = Widget.SuccessIcon, text = pull.mergedBy ++ " merged this pull request", at = when pull.mergedAt } ]

                    else
                        []
                   )

        mergeBox =
            if pull.merged || pull.state /= "open" then
                Widget.none

            else
                Widget.tile
                    [ Widget.statusList
                        [ { label = "Checks"
                          , state =
                                if not (List.isEmpty failing) then
                                    Bus.Failed

                                else if not (List.isEmpty running) || List.isEmpty checks then
                                    Bus.Running

                                else
                                    Bus.Done
                          , note =
                                if not (List.isEmpty failing) then
                                    plural (List.length failing) "failing check"

                                else if not (List.isEmpty running) then
                                    plural (List.length running) "check" ++ " in progress"

                                else
                                    "All checks have passed"
                          }
                        , { label = "Review"
                          , state = if approvals >= 2 then Bus.Done else Bus.NeedsYou
                          , note = plural approvals "approval" ++ (if List.isEmpty pull.reviewers then "" else ", waiting for " ++ String.join ", " pull.reviewers)
                          }
                        , { label = "Merge"
                          , state = if pull.mergeable == "clean" then Bus.Done else Bus.Queued
                          , note =
                                case pull.mergeable of
                                    "clean" ->
                                        "This branch has no conflicts with the base branch"

                                    "draft" ->
                                        "This pull request is still a draft"

                                    "blocked" ->
                                        "Merging is blocked until the required reviews and checks pass"

                                    other ->
                                        other
                          }
                        ]
                    , Widget.line
                        [ Widget.select "Merge method" [ "Squash and merge", "Create a merge commit", "Rebase and merge" ] model.filters.method (\v -> Filtered (Method v))
                        , if pull.mergeable == "clean" then
                            Widget.tonedButton Widget.Accent model.filters.method (Confirm (Merge n model.filters.method))

                          else
                            Widget.muted "Merge becomes available when the branch is clean."
                        ]
                    ]
    in
    Widget.column [ Widget.conversation posts, mergeBox, composer "Leave a comment" (\body -> Act (CommentOn n body)) model.outcome ]


commitsTab : State -> Widget Msg
commitsTab model =
    feedOr model.data.commits
        (\commits ->
            Widget.structuredList [ "Commit", "Message", "Author", "Date" ] (List.map (\c -> [ Widget.code (short c.sha), Widget.text (firstLine c.message), Widget.muted c.author, Widget.muted (when c.date) ]) commits)
        )


checksTab : State -> Widget Msg
checksTab model =
    feedOr model.data.checks
        (\checks ->
            if List.isEmpty checks then
                Widget.emptyState Widget.NoData "No checks" "No workflow ran on the head commit." []

            else
                Widget.table [ "Check", "Status" ] (List.map (\c -> [ Widget.text c.name, runState c.status c.conclusion ]) checks)
        )


filesTab : State -> Pull -> Widget Msg
filesTab model pull =
    let
        n =
            pull.number

        threads =
            Feed.withDefault [] model.data.threads

        threadBody thread =
            let
                firstId =
                    Maybe.withDefault 0 (Maybe.map .id (List.head thread.comments))
            in
            Widget.column
                [ Widget.line
                    [ if thread.resolved then
                        Widget.tag Widget.Green "Resolved"

                      else
                        Widget.tag Widget.Magenta "Unresolved"
                    , if thread.resolved then
                        Widget.tonedButton Widget.Muted "Unresolve conversation" (Act (Unresolve n thread.id))

                      else
                        Widget.tonedButton Widget.Muted "Resolve conversation" (Act (Resolve n thread.id))
                    , Widget.tonedButton Widget.Muted "Reply" (ReplyTo thread.id)
                    ]
                , Widget.conversation (List.map (\c -> Widget.Said { author = c.author, at = when c.at, body = Widget.markdown c.body, aside = [] }) thread.comments)
                , if model.replying == Just thread.id then
                    composer "Reply" (\body -> Act (Reply n firstId body)) model.outcome

                  else
                    Widget.none
                ]

        sideOf name =
            if name == "LEFT" then
                Widget.Before

            else
                Widget.After

        file changed =
            let
                viewed =
                    List.member changed.path model.viewed

                existing =
                    threads
                        |> List.filterMap
                            (\t ->
                                case t.comments of
                                    c :: _ ->
                                        if c.path == changed.path then
                                            Just { side = sideOf c.side, line = c.line, body = threadBody t }

                                        else
                                            Nothing

                                    [] ->
                                        Nothing
                            )

                pending =
                    model.pending
                        |> List.filter (\p -> p.path == changed.path)
                        |> List.map (\p -> { side = p.side, line = p.line, body = Widget.conversation [ Widget.Said { author = model.me, at = "Pending", body = Widget.markdown p.body, aside = [ Widget.tag Widget.Gray "Pending" ] } ] })

                composing =
                    case model.anchor of
                        Just anchor ->
                            if anchor.path == changed.path then
                                [ { side = anchor.side
                                  , line = anchor.line
                                  , body =
                                        Widget.column
                                            [ Widget.label ("Comment on line " ++ String.fromInt anchor.line)
                                            , Widget.checkbox "Suggest a change (the text replaces the line)" model.suggesting Suggest
                                            , composer "Add a review comment"
                                                (\body ->
                                                    Act
                                                        (AddLineComment n
                                                            anchor
                                                            (if model.suggesting == Widget.On then
                                                                "```suggestion\n" ++ body ++ "\n```"

                                                             else
                                                                body
                                                            )
                                                        )
                                                )
                                                model.outcome
                                            , Widget.tonedButton Widget.Muted "Cancel" Unaim
                                            ]
                                  }
                                ]

                            else
                                []

                        Nothing ->
                            []
            in
            Widget.tile
                [ Widget.line
                    [ Widget.label changed.path
                    , Widget.tag Widget.Green ("+" ++ String.fromInt changed.additions)
                    , Widget.tag Widget.Red ("−" ++ String.fromInt changed.deletions)
                    , Widget.checkbox "Viewed" (if viewed then Widget.On else Widget.Off) (Viewed changed.path)
                    , Widget.tonedButton Widget.Muted "Open in Code" (Act (OpenFile changed.path 1))
                    ]
                , if viewed then
                    Widget.muted "Viewed: collapsed."

                  else
                    Widget.reviewDiff { path = changed.path, patch = changed.patch, threads = existing ++ pending ++ composing, onLine = Aim changed.path }
                ]

        files =
            Feed.withDefault [] model.data.changed

        reviewBox =
            Widget.tile
                [ Widget.label
                    ("Review changes"
                        ++ (if List.isEmpty model.pending then
                                ""

                            else
                                " · " ++ plural (List.length model.pending) "pending comment"
                           )
                    )
                , Widget.radio "Verdict" [ "Comment", "Approve", "Request changes" ] model.filters.verdict (\v -> Filtered (Verdict v))
                , composer ("Leave a review summary (Ctrl+Enter submits: " ++ model.filters.verdict ++ ")") (\body -> Act (SubmitReview n model.filters.verdict body)) model.outcome
                , if List.isEmpty model.pending then
                    Widget.none

                  else
                    Widget.button "Discard pending review" (Act (DiscardReview n))
                ]
    in
    feedOr model.data.changed
        (\_ ->
            Widget.column
                ([ Widget.line [ Widget.muted (String.fromInt (List.length (List.filter (\f -> List.member f.path model.viewed) files)) ++ " of " ++ plural (List.length files) "file" ++ " viewed"), Widget.muted "Press a line number to comment on it." ]
                 , reviewBox
                 ]
                    ++ List.map file files
                )
        )


newPullPage : State -> Repository -> Page
newPullPage model repo =
    let
        base =
            if model.filters.base == "" then
                repo.meta.defaultBranch

            else
                model.filters.base

        branches =
            List.map Tuple.first (Feed.withDefault [] model.data.branches)

        head =
            List.filter (\named -> named /= "") [ model.filters.head, model.branch ]
                ++ List.filter (\named -> named /= base) branches
                |> List.head
                |> Maybe.withDefault base
    in
    { title = "Open a pull request"
    , subtitle = "Pick the branch with your changes and where it goes"
    , actions = []
    , body =
        Widget.column
            [ Widget.breadcrumb [ ( "Pull requests", Go PullList ), ( "New", Go PullNew ) ]
            , Widget.line [ Widget.dropdown "Base" (if List.member base branches then branches else base :: branches) base (\v -> Filtered (Base v)), Widget.dropdown "From" (if List.member head branches then branches else head :: branches) head (\v -> Filtered (Head v)) ]
            , if head == base then
                Widget.notification Widget.Warning "Nothing to compare" "Pick another branch: both sides are the same."

              else
                Widget.column
                    [ Widget.textInput "Title" "Title" (Typed PullTitle)
                    , Widget.checkbox "Create as draft" model.drafting Draft
                    , if String.trim model.pullTitle == "" then
                        Widget.muted "Type a title first."

                      else
                        composer "Description (Ctrl+Enter creates the pull request)" (\body -> Act (CreatePull model.pullTitle body head base model.drafting)) model.outcome
                    ]
            ]
    }



-- Actions


runsPage : State -> Page
runsPage model =
    let
        f =
            model.filters

        workflows =
            Feed.withDefault [] model.data.workflows

        branches =
            Feed.withDefault [] model.data.runs |> List.map .branch |> List.foldl (\b acc -> if List.member b acc then acc else acc ++ [ b ]) []
    in
    { title = "Actions"
    , subtitle = "Workflow runs"
    , actions = []
    , body =
        Widget.grid
            [ ( 4
              , Widget.column
                    [ Widget.label "Workflows"
                    , Widget.radio "Workflow" ("All workflows" :: List.map .name workflows) f.workflow (\v -> Filtered (WorkflowOf v))
                    ]
              )
            , ( 12
              , Widget.column
                    [ Widget.line
                        [ Widget.dropdown "Status" [ "Any status", "Queued", "In progress", "Success", "Failure", "Cancelled" ] f.runStatus (\v -> Filtered (RunStatus v))
                        , Widget.dropdown "Branch" ("Any branch" :: branches) f.runBranch (\v -> Filtered (RunBranch v))
                        ]
                    , feedOr model.data.runs
                        (\runs ->
                            if List.isEmpty runs then
                                Widget.emptyState Widget.NotFound "No runs match" "Change the filters." []

                            else
                                Widget.table [ "Status", "Run", "Branch", "Trigger" ]
                                    (List.map
                                        (\run ->
                                            [ runState run.status run.conclusion
                                            , Widget.column [ Widget.link run.title (Go (RunAt run.id Nothing)), Widget.muted (run.name ++ " #" ++ String.fromInt run.number) ]
                                            , Widget.code run.branch
                                            , Widget.muted (run.event ++ " by " ++ run.actor ++ ", " ++ when run.started)
                                            ]
                                        )
                                        runs
                                    )
                        )
                    ]
              )
            ]
    }


runPage : State -> Int -> Maybe Int -> Page
runPage model id selected =
    case model.data.run of
        Ready run ->
            let
                actions =
                    case run.status of
                        "completed" ->
                            [ Widget.button "Re-run all jobs" (Act (RerunAll id)) ]
                                ++ (if run.conclusion == "failure" || run.conclusion == "cancelled" then
                                        [ Widget.button "Re-run failed jobs" (Act (RerunFailed id)) ]

                                    else
                                        []
                                   )

                        _ ->
                            [ Widget.tonedButton Widget.Danger "Cancel workflow" (Act (Cancel id)) ]

                jobs =
                    Feed.withDefault [] model.data.jobs

                jobList =
                    Widget.column
                        (Widget.label "Jobs"
                            :: List.map (\job -> Widget.line [ runState job.status job.conclusion, Widget.link job.name (Go (RunAt id (Just job.id))) ]) jobs
                        )

                logOf job =
                    let
                        groups =
                            feedOr model.data.log
                                (\text ->
                                    let
                                        lines =
                                            String.lines text
                                                |> List.map
                                                    (\line ->
                                                        if String.length line > 29 && String.slice 4 5 line == "-" && String.slice 10 11 line == "T" then
                                                            String.dropLeft 29 line

                                                        else
                                                            line
                                                    )

                                        split remaining current acc =
                                            case remaining of
                                                [] ->
                                                    List.reverse (List.reverse current :: acc)

                                                line :: rest ->
                                                    if String.startsWith "##[group]" line then
                                                        split rest [ line ] (List.reverse current :: acc)

                                                    else if String.startsWith "##[endgroup]" line then
                                                        split rest current acc

                                                    else
                                                        split rest (line :: current) acc

                                        sections =
                                            split lines [] [] |> List.filter (\s -> not (List.isEmpty s))

                                        named section =
                                            case section of
                                                first :: rest ->
                                                    if String.startsWith "##[group]" first then
                                                        ( String.dropLeft 9 first, rest )

                                                    else
                                                        ( "Output", section )

                                                [] ->
                                                    ( "Output", [] )

                                        stepOf name =
                                            List.head (List.filter (\s -> s.name == name) job.steps)
                                    in
                                    Widget.accordionWith
                                        (List.map
                                            (\section ->
                                                let
                                                    ( name, body ) =
                                                        named section
                                                in
                                                { label = name
                                                , aside = Maybe.withDefault [] (Maybe.map (\s -> [ runState s.status s.conclusion ]) (stepOf name))
                                                , body = Widget.code (String.join "\n" body)
                                                }
                                            )
                                            sections
                                        )
                                )
                    in
                    Widget.column [ Widget.line [ Widget.heading job.name, runState job.status job.conclusion ], groups ]

                detail =
                    case List.filter (\job -> Just job.id == selected) jobs of
                        job :: _ ->
                            logOf job

                        [] ->
                            Widget.column
                                [ Widget.muted "Pick a job to see its steps and their logs."
                                , Widget.table [ "Job", "Status", "Steps" ] (List.map (\job -> [ Widget.link job.name (Go (RunAt id (Just job.id))), runState job.status job.conclusion, Widget.muted (plural (List.length job.steps) "step") ]) jobs)
                                ]

                artifacts =
                    feedOr model.data.artifacts
                        (\found ->
                            if List.isEmpty found then
                                Widget.muted "No artifacts"

                            else
                                Widget.structuredList [ "Artifact", "Size" ] (List.map (\a -> [ Widget.text a.name, Widget.muted (size a.size) ]) found)
                        )
            in
            { title = run.title
            , subtitle = run.name ++ " #" ++ String.fromInt run.number ++ " · attempt " ++ String.fromInt run.attempt ++ " · " ++ run.branch ++ " · " ++ run.event ++ " by " ++ run.actor
            , actions = actions
            , body =
                Widget.column
                    [ Widget.breadcrumb [ ( "Actions", Go RunList ), ( run.name ++ " #" ++ String.fromInt run.number, Go (RunAt id Nothing) ) ]
                    , Widget.line ([ runState run.status run.conclusion, Widget.muted ("Started " ++ when run.started) ] ++ List.map (\p -> Widget.link ("#" ++ String.fromInt p) (Go (PullAt p))) run.pulls)
                    , Widget.grid [ ( 4, jobList ), ( 12, detail ) ]
                    , Widget.card "Artifacts" artifacts []
                    ]
            }

        other ->
            { title = "Run " ++ String.fromInt id, subtitle = "", actions = [], body = feedOr (Feed.map (\_ -> ()) other) (\_ -> Widget.none) }



-- Releases


releasesPage : State -> Page
releasesPage model =
    { title = "Releases"
    , subtitle = "Releases and tags"
    , actions = [ Widget.button "Draft a new release" (Go ReleaseDraft) ]
    , body =
        Widget.column
            [ feedOr model.data.releases
                (\releases ->
                    Widget.column
                        (List.map
                            (\r ->
                                Widget.card (if r.name == "" then r.tag else r.name)
                                    (Widget.column
                                        [ Widget.line
                                            ([ Widget.code r.tag ]
                                                ++ (if r.draft then
                                                        [ Widget.tag Widget.Gray "Draft" ]

                                                    else if r.prerelease then
                                                        [ Widget.tag Widget.Magenta "Pre-release" ]

                                                    else
                                                        []
                                                   )
                                                ++ [ Widget.muted (r.author ++ (if r.published == "" then "" else " released " ++ when r.published)) ]
                                            )
                                        , Widget.markdown r.body
                                        ]
                                    )
                                    []
                            )
                            releases
                        )
                )
            , Widget.card "Tags" (feedOr model.data.tags (\tags -> Widget.line (List.map Widget.code tags))) []
            ]
    }


draftPage : State -> Page
draftPage model =
    let
        latest =
            Feed.withDefault [] model.data.releases |> List.filter (\r -> not r.draft) |> List.head

        since =
            Maybe.withDefault "" (Maybe.map .published latest)

        mergedSince =
            Feed.withDefault [] model.data.merged |> List.filter (\p -> p.merged && p.mergedAt > since)

        notes =
            String.join "\n"
                ([ "## What's changed" ]
                    ++ List.map (\p -> "- " ++ p.title ++ " by @" ++ p.author ++ " in #" ++ String.fromInt p.number) mergedSince
                    ++ (case latest of
                            Just r ->
                                [ "", "**Full changelog**: " ++ r.tag ++ "..." ++ (if model.tagName == "" then "HEAD" else model.tagName) ]

                            Nothing ->
                                []
                       )
                )
    in
    { title = "Draft a new release"
    , subtitle = "Release notes from the pull requests merged since " ++ Maybe.withDefault "the beginning" (Maybe.map .tag latest)
    , actions = []
    , body =
        Widget.column
            [ Widget.breadcrumb [ ( "Releases", Go ReleaseList ), ( "Draft", Go ReleaseDraft ) ]
            , Widget.notification Widget.Info "Saved as an annotated tag" "GitHub's MCP server has no tool that writes releases, so the notes go into an annotated git tag in the project; push the tag and publish the release on GitHub."
            , Widget.textInput "Tag" "v1.4.0" (Typed TagName)
            , Widget.card "Release notes" (Widget.markdown notes) []
            , if String.trim model.tagName == "" then
                Widget.muted "Type the tag to create."

              else
                Widget.tonedButton Widget.Accent ("Create tag " ++ model.tagName) (Act (TagRelease model.tagName notes))
            ]
    }



-- Discussions, projects, notifications and search


discussionsPage : State -> Page
discussionsPage model =
    { title = "Discussions"
    , subtitle = "Announcements, questions and ideas"
    , actions = []
    , body =
        Widget.column
            [ Widget.dropdown "Category" ("All categories" :: Feed.withDefault [] model.data.categories) model.filters.category (\v -> Filtered (CategoryOf v))
            , feedOr model.data.topics
                (\topics ->
                    Widget.table [ "#", "Title", "Category", "Author", "Updated" ]
                        (topics
                            |> List.filter (\t -> model.filters.category == "All categories" || t.category == model.filters.category)
                            |> List.map (\t -> [ Widget.muted ("#" ++ String.fromInt t.number), Widget.link t.title (Go (DiscussionAt t.number)), Widget.tag Widget.Blue t.category, Widget.muted t.author, Widget.muted (when t.updated) ])
                        )
                )
            ]
    }


discussionPage : State -> Int -> Page
discussionPage model n =
    case model.data.discussion of
        Ready d ->
            let
                answer a =
                    Widget.Said
                        { author = a.author
                        , at = when a.at
                        , body =
                            Widget.column
                                [ Widget.markdown a.body
                                , Widget.conversation (List.map (\r -> Widget.Said { author = r.author, at = when r.at, body = Widget.markdown r.body, aside = [] }) a.replies)
                                , if model.replying == Just a.id then
                                    composer "Reply" (\body -> Act (ReplyInDiscussion a.id body)) model.outcome

                                  else
                                    Widget.tonedButton Widget.Muted "Reply" (ReplyTo a.id)
                                ]
                        , aside = if a.chosen then [ Widget.tag Widget.Green "Answer" ] else []
                        }
            in
            { title = d.title ++ " #" ++ String.fromInt d.number
            , subtitle = d.author ++ " started this discussion in " ++ d.category ++ " · " ++ when d.created
            , actions = []
            , body =
                Widget.column
                    [ Widget.breadcrumb [ ( "Discussions", Go DiscussionList ), ( "#" ++ String.fromInt n, Go (DiscussionAt n) ) ]
                    , Widget.line ([ Widget.tag Widget.Blue d.category ] ++ (if d.answered then [ Widget.tag Widget.Green "Answered" ] else []))
                    , Widget.conversation (Widget.Said { author = d.author, at = when d.created, body = Widget.markdown d.body, aside = [] } :: List.map answer (Feed.withDefault [] model.data.answers))
                    , composer "Write a comment" (\body -> Act (Discuss n body)) model.outcome
                    ]
            }

        other ->
            { title = "#" ++ String.fromInt n, subtitle = "", actions = [], body = feedOr (Feed.map (\_ -> ()) other) (\_ -> Widget.none) }


boardPage : State -> Page
boardPage model =
    { title = "Projects"
    , subtitle = "Project board, grouped by Status"
    , actions = []
    , body =
        feedOr model.data.cards
            (\cards ->
                let
                    statuses =
                        List.foldl (\c acc -> if List.member c.status acc || c.status == "" then acc else acc ++ [ c.status ]) [] cards

                    ordered =
                        List.filter (\s -> List.member s statuses) [ "Todo", "In progress", "In review", "Done" ] ++ List.filter (\s -> not (List.member s [ "Todo", "In progress", "In review", "Done" ])) statuses
                in
                Widget.kanban
                    (List.map
                        (\status ->
                            { title = status
                            , cards =
                                cards
                                    |> List.filter (\c -> c.status == status)
                                    |> List.map
                                        (\c ->
                                            Widget.tile
                                                [ Widget.link c.title (Go (if c.kind == "PullRequest" then PullAt c.number else IssueAt c.number))
                                                , Widget.line [ Widget.muted ("#" ++ String.fromInt c.number), Widget.tag (if c.priority == "P0" then Widget.Red else Widget.Gray) c.priority, Widget.muted (String.join ", " c.assignees) ]
                                                , Widget.select "Status" ordered c.status (\v -> Act (MoveCard c.item v))
                                                ]
                                        )
                            }
                        )
                        ordered
                    )
            )
    }


inboxPage : State -> Page
inboxPage model =
    let
        target notice =
            let
                last =
                    String.split "/" notice.url |> List.reverse |> List.head |> Maybe.andThen String.toInt
            in
            case ( notice.kind, last ) of
                ( "PullRequest", Just n ) ->
                    Go (PullAt n)

                ( "Issue", Just n ) ->
                    Go (IssueAt n)

                ( "CheckSuite", Just n ) ->
                    Go (RunAt n Nothing)

                ( "Discussion", Just n ) ->
                    Go (DiscussionAt n)

                _ ->
                    Go ReleaseList

        kind notice =
            case notice.kind of
                "PullRequest" ->
                    Widget.tag Widget.Green "Pull request"

                "Issue" ->
                    Widget.tag Widget.Blue "Issue"

                "CheckSuite" ->
                    Widget.tag Widget.Red "Workflow run"

                "Discussion" ->
                    Widget.tag Widget.Purple "Discussion"

                other ->
                    Widget.tag Widget.Gray other
    in
    { title = "Notifications"
    , subtitle = "Your inbox for this repository"
    , actions = [ Widget.button "Mark all as read" (Act MarkAllRead) ]
    , body =
        Widget.column
            [ Widget.switcherOn [ ( "Unread", Widget.none ), ( "Participating", Widget.none ), ( "All", Widget.none ) ] (\v -> Filtered (InboxOf v))
            , feedOr model.data.notices
                (\notices ->
                    if List.isEmpty notices then
                        Widget.emptyState Widget.NoNotifications "All caught up" "Nothing new here." []

                    else
                        Widget.table [ "Type", "Title", "Reason", "Updated", "" ]
                            (List.map
                                (\notice ->
                                    [ kind notice
                                    , Widget.line [ Widget.link notice.title (target notice), if notice.unread then Widget.tag Widget.Blue "Unread" else Widget.none ]
                                    , Widget.muted (String.replace "_" " " notice.reason)
                                    , Widget.muted (when notice.updated)
                                    , Widget.line ((if notice.unread then [ Widget.button "Mark as read" (Act (Dismiss notice.id "read")) ] else []) ++ [ Widget.button "Done" (Act (Dismiss notice.id "done")) ])
                                    ]
                                )
                                notices
                            )
                )
            ]
    }


searchPage : State -> Page
searchPage model =
    let
        f =
            model.filters

        results =
            if String.trim f.query == "" then
                Widget.muted "Type to search code, issues or pull requests. Qualifiers such as path:, language:, label: and is: work."

            else
                case f.kind of
                    "Issues" ->
                        feedOr model.data.issueHits
                            (\issues -> Widget.table [ "#", "Title", "State" ] (List.map (\i -> [ Widget.muted ("#" ++ String.fromInt i.number), Widget.link i.title (Go (IssueAt i.number)), issueTag i ]) issues))

                    "Pull requests" ->
                        feedOr model.data.pullHits
                            (\pulls -> Widget.table [ "#", "Title", "State" ] (List.map (\p -> [ Widget.muted ("#" ++ String.fromInt p.number), Widget.link p.title (Go (PullAt p.number)), pullTag p ]) pulls))

                    _ ->
                        feedOr model.data.codeHits
                            (\hits ->
                                if List.isEmpty hits then
                                    Widget.emptyState Widget.NotFound "No code matches" "Try other words or qualifiers." []

                                else
                                    Widget.column
                                        (Widget.muted (plural (List.length hits) "file")
                                            :: List.map (\hit -> Widget.tile [ Widget.line [ Widget.link hit.path (Go (Blob hit.path)), Widget.tonedButton Widget.Muted "Open in Code" (Act (OpenFile hit.path 1)) ], Widget.code hit.fragment ]) hits
                                        )
                            )
    in
    { title = "Search"
    , subtitle = "Code, issues and pull requests in this repository"
    , actions = []
    , body =
        Widget.column
            [ Widget.search "Search this repository" (\v -> Filtered (Query v))
            , Widget.switcherOn [ ( "Code", Widget.none ), ( "Issues", Widget.none ), ( "Pull requests", Widget.none ) ] (\v -> Filtered (Kind v))
            , results
            ]
    }
