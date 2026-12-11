module Changes exposing (Action(..), Call, Changes, Event(..), File, Hunk, Part, Sides(..), Status(..), Texts(..), Tree(..), answered, branch, changedFile, count, empty, received, refused, source, update, view)

{-| The person's own changes in the working tree, the second section of the Diff canvas: git_changes read file by file with each side apart (what is staged for the next commit, what is not yet), staged and unstaged by file or by hunk, discarded after a confirmation (the file goes to .teaide/trash first), and committed with a message. The agents' worktrees never show here: they live under .teaide/worktrees, which git ignores.
-}

import Arrange exposing (Change)
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import Review
import Ui.Content
import Widget exposing (Act(..), Ref(..))


{-| A side's text at both of its ends, or why it is not drawn: a binary file, a file too large, or one past git_changes' limit.
-}
type Texts
    = Shown { before : String, after : String }
    | Binary
    | Large
    | Omitted


{-| A hunk as git_hunks numbers it: its place, its header (the core refuses a stale one) and the lines it adds and removes.
-}
type alias Hunk =
    { index : Int, header : String, added : Int, removed : Int }


{-| One side of a file's change: its hunks and the file at both of its ends.
-}
type alias Part =
    { hunks : List Hunk, texts : Texts }


type Status
    = Modified
    | Added
    | Deleted
    | Renamed
    | Untracked
    | Conflicted


{-| Which sides of a file changed: the staged one, the unstaged one, both, or neither while a merge conflict waits.
-}
type Sides
    = StagedOnly Part
    | UnstagedOnly Part
    | Both Part Part
    | Unresolved


type alias File =
    { path : String, status : Status, sides : Sides }


{-| The working tree as git_changes last told it.
-}
type Tree
    = Unread
    | Read { branch : String, files : List File, leftOut : List String }
    | Unreadable String


{-| What the person can do to their changes.
-}
type Action
    = Stage String
    | Unstage String
    | Discard String
    | StageHunk String Hunk
    | UnstageHunk String Hunk
    | DiscardHunk String Hunk
    | Commit String


{-| How the last action stands.
-}
type Outcome
    = Quiet
    | Working Action
    | Refused String
    | Committed { hash : String, subject : String }


{-| The section: the tree, the commit message being written, the discard waiting for a yes, and the last action.
-}
type alias Changes =
    { tree : Tree, message : String, confirming : Maybe Discarding, outcome : Outcome }


{-| A discard waiting for the person's yes: a whole file, or one hunk of it.
-}
type Discarding
    = WholeFile String
    | OneHunk String Hunk


{-| What the section sends the git integration: the call's tool and its arguments.
-}
type alias Call =
    { tool : String, arguments : Encode.Value }


type Event
    = Asked Action
    | Confirmed
    | Cancelled
    | Typed String


empty : Changes
empty =
    { tree = Unread, message = "", confirming = Nothing, outcome = Quiet }


source : String
source =
    "mcp:git/git_changes?{}"




received : Decode.Value -> Changes -> Changes
received value changes =
    let
        decode =
            let
                texts =
                    Decode.field "tag" Decode.string
                        |> Decode.andThen
                            (\tag ->
                                case tag of
                                    "shown" ->
                                        Decode.map2 (\before after -> Shown { before = before, after = after }) (Decode.field "before" Decode.string) (Decode.field "after" Decode.string)

                                    "binary" ->
                                        Decode.succeed Binary

                                    "large" ->
                                        Decode.succeed Large

                                    _ ->
                                        Decode.succeed Omitted
                            )

                counted kind =
                    Decode.map (List.length << List.filter (\each -> each == kind)) (Decode.field "lines" (Decode.list (Decode.field "kind" Decode.string)))

                hunk =
                    Decode.map4 Hunk (Decode.field "index" Decode.int) (Decode.field "header" Decode.string) (counted "added") (counted "removed")

                part =
                    Decode.nullable (Decode.map2 Part (Decode.field "hunks" (Decode.list hunk)) (Decode.field "texts" texts))

                status =
                    Decode.map
                        (\named ->
                            case named of
                                "added" ->
                                    Added

                                "deleted" ->
                                    Deleted

                                "renamed" ->
                                    Renamed

                                "untracked" ->
                                    Untracked

                                "conflicted" ->
                                    Conflicted

                                _ ->
                                    Modified
                        )
                        Decode.string

                sides inIndex inTree =
                    case ( inIndex, inTree ) of
                        ( Just index, Just tree ) ->
                            Both index tree

                        ( Just index, Nothing ) ->
                            StagedOnly index

                        ( Nothing, Just tree ) ->
                            UnstagedOnly tree

                        ( Nothing, Nothing ) ->
                            Unresolved

                file =
                    Decode.map4 (\path named index tree -> { path = path, status = named, sides = sides index tree })
                        (Decode.field "path" Decode.string)
                        (Decode.field "status" status)
                        (Decode.field "staged" part)
                        (Decode.field "unstaged" part)
            in
            Decode.oneOf
                [ Decode.map3 (\branch files leftOut -> Read { branch = branch, files = files, leftOut = leftOut })
                    (Decode.field "branch" Decode.string)
                    (Decode.field "files" (Decode.list file))
                    (Decode.oneOf [ Decode.field "left_out" (Decode.list Decode.string), Decode.succeed [] ])
                , Decode.map Unreadable (Decode.field "error" (Decode.oneOf [ Decode.string, Decode.field "text" Decode.string, Decode.succeed "git_changes failed" ]))
                ]
    in
    { changes | tree = Result.withDefault (Unreadable "git_changes answered in a shape the shell does not read") (Decode.decodeValue decode value) }


changedFile : String -> Changes -> Maybe File
changedFile path changes =
    case changes.tree of
        Read read ->
            List.head (List.filter (\file -> file.path == path) read.files)

        Unread ->
            Nothing

        Unreadable _ ->
            Nothing


branch : Changes -> Maybe String
branch model =
    case model.tree of
        Read tree ->
            Just tree.branch
        _ ->
            Nothing


count : Changes -> Int
count changes =
    case changes.tree of
        Read read ->
            List.length read.files

        Unread ->
            0

        Unreadable _ ->
            0




update : Event -> Changes -> ( Changes, Maybe Call )
update event changes =
    let
        paths path =
            Encode.object [ ( "paths", Encode.list Encode.string [ path ] ) ]

        hunk path h =
            Encode.object [ ( "path", Encode.string path ), ( "index", Encode.int h.index ), ( "header", Encode.string h.header ) ]

        call action =
            case action of
                Stage path ->
                    { tool = "git_stage", arguments = paths path }

                Unstage path ->
                    { tool = "git_unstage", arguments = paths path }

                Discard path ->
                    { tool = "git_discard", arguments = paths path }

                StageHunk path h ->
                    { tool = "git_stage_hunk", arguments = hunk path h }

                UnstageHunk path h ->
                    { tool = "git_unstage_hunk", arguments = hunk path h }

                DiscardHunk path h ->
                    { tool = "git_discard_hunk", arguments = hunk path h }

                Commit message ->
                    { tool = "git_commit", arguments = Encode.object [ ( "message", Encode.string message ) ] }

        run action =
            ( { changes | confirming = Nothing, outcome = Working action }, Just (call action) )
    in
    case event of
        Asked (Discard path) ->
            ( { changes | confirming = Just (WholeFile path) }, Nothing )

        Asked (DiscardHunk path h) ->
            ( { changes | confirming = Just (OneHunk path h) }, Nothing )

        Asked (Commit message) ->
            if String.isEmpty (String.trim message) then
                ( { changes | outcome = Refused "Write a commit message first." }, Nothing )

            else
                run (Commit (String.trim message))

        Asked action ->
            run action

        Confirmed ->
            Maybe.withDefault ( changes, Nothing )
                (Maybe.map
                    (\discarding ->
                        case discarding of
                            WholeFile path ->
                                run (Discard path)

                            OneHunk path h ->
                                run (DiscardHunk path h)
                    )
                    changes.confirming
                )

        Cancelled ->
            ( { changes | confirming = Nothing }, Nothing )

        Typed text ->
            ( { changes | message = text }, Nothing )


answered : Decode.Value -> Changes -> Changes
answered value changes =
    case changes.outcome of
        Working (Commit _) ->
            { changes
                | message = ""
                , outcome =
                    Result.withDefault Quiet
                        (Decode.decodeValue (Decode.map2 (\hash subject -> Committed { hash = hash, subject = subject }) (Decode.field "hash" Decode.string) (Decode.field "subject" Decode.string)) value)
            }

        _ ->
            { changes | outcome = Quiet }


refused : String -> Changes -> Changes
refused text changes =
    { changes | outcome = Refused text }


view : { send : Event -> msg, arrange : Change -> msg, act : Act -> msg, presentation : String } -> Changes -> Html msg
view handlers changes =
    let
        tree read =
            let
                staged files =
                    List.filterMap
                        (\file ->
                            case file.sides of
                                StagedOnly part ->
                                    Just ( file, part )

                                Both part _ ->
                                    Just ( file, part )

                                UnstagedOnly _ ->
                                    Nothing

                                Unresolved ->
                                    Nothing
                        )
                        files

                icon glyph label action =
                    Html.node "cds-icon-button"
                        [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom-right", class "wb-changes-action", attribute "data-action" label, Html.Events.onClick (handlers.send (Asked action)) ]
                        [ Widget.icon glyph [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text label ] ]

                opened path =
                    Html.node "cds-icon-button"
                        [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom-right", class "wb-review-open", Html.Events.onClick (handlers.act (OpenRef (FileRef path))) ]
                        [ Widget.icon "launch" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text "Open the file" ] ]

                letter status =
                    case status of
                        Modified ->
                            Review.ModifiedFile

                        Added ->
                            Review.AddedFile

                        Deleted ->
                            Review.DeletedFile

                        Renamed ->
                            Review.RenamedFile

                        Untracked ->
                            Review.UntrackedFile

                        Conflicted ->
                            Review.ConflictedFile

                unheld texts =
                    case texts of
                        Shown _ ->
                            []

                        Binary ->
                            [ Html.p [ class "wb-changes-note cds--type-body-compact-01" ] [ Html.text "A binary file: its change is not drawn." ] ]

                        Large ->
                            [ Html.p [ class "wb-changes-note cds--type-body-compact-01" ] [ Html.text "Too large to draw here; open the file to read it." ] ]

                        Omitted ->
                            [ Html.p [ class "wb-changes-note cds--type-body-compact-01" ] [ Html.text "One of many changed files: open it to read its change." ] ]

                hunkRow path h actions =
                    Html.div [ class "wb-changes-hunk", attribute "data-hunk" (String.fromInt h.index) ]
                        ([ Html.span [ class "wb-changes-hunk-header cds--type-code-01" ] [ Html.text h.header ]
                         , Html.span [ class "wb-review-stat cds--type-code-01" ]
                            [ Html.span [ class "tone-good" ] [ Html.text ("+" ++ String.fromInt h.added) ]
                            , Html.text " "
                            , Html.span [ class "tone-danger" ] [ Html.text ("−" ++ String.fromInt h.removed) ]
                            ]
                         , Html.span [ class "wb-review-spacer" ] []
                         ]
                            ++ actions path h
                        )

                sheeted side file part =
                    let
                        ( fileActions, hunkActions ) =
                            case side of
                                InIndex ->
                                    ( [ icon "subtract" "Unstage" (Unstage file.path) ], \path h -> [ icon "subtract" "Unstage this hunk" (UnstageHunk path h) ] )

                                InTree ->
                                    ( [ icon "undo" "Discard…" (Discard file.path), icon "add" "Stage" (Stage file.path) ]
                                    , \path h -> [ icon "undo" "Discard this hunk…" (DiscardHunk path h), icon "add" "Stage this hunk" (StageHunk path h) ]
                                    )

                        totals =
                            List.foldl (\h ( added, removed ) -> ( added + h.added, removed + h.removed )) ( 0, 0 ) part.hunks
                    in
                    { path = file.path
                    , letter = letter file.status
                    , added = Tuple.first totals
                    , removed = Tuple.second totals
                    , actions = fileActions ++ [ opened file.path ]
                    , above =
                        (if List.length part.hunks > 1 then
                            [ Html.div [ class "wb-changes-hunks" ] (List.map (\h -> hunkRow file.path h hunkActions) part.hunks) ]

                         else
                            []
                        )
                            ++ unheld part.texts
                    , diffs =
                        case part.texts of
                            Shown shown ->
                                [ { header = "", before = shown.before, after = shown.after } ]

                            _ ->
                                []
                    , below = []
                    }

                conflicted =
                    List.filterMap
                        (\file ->
                            case file.sides of
                                Unresolved ->
                                    Just
                                        { path = file.path
                                        , letter = Review.ConflictedFile
                                        , added = 0
                                        , removed = 0
                                        , actions = [ opened file.path ]
                                        , above = [ Html.p [ class "wb-changes-note cds--type-body-compact-01" ] [ Html.text "A merge conflict: open the file, settle its markers, then stage it." ] ]
                                        , diffs = []
                                        , below = []
                                        }

                                _ ->
                                    Nothing
                        )
                        read.files

                inIndex =
                    List.map (\( file, part ) -> sheeted InIndex file part) (staged read.files)

                inTree =
                    List.filterMap
                        (\file ->
                            case file.sides of
                                UnstagedOnly part ->
                                    Just (sheeted InTree file part)

                                Both _ part ->
                                    Just (sheeted InTree file part)

                                StagedOnly _ ->
                                    Nothing

                                Unresolved ->
                                    Nothing
                        )
                        read.files

                groups =
                    List.filter (\group -> not (List.isEmpty group.files))
                        [ { heading = "Conflicts", files = conflicted }
                        , { heading = "Staged for the next commit", files = inIndex }
                        , { heading = "Not staged", files = inTree }
                        ]

                working =
                    case changes.outcome of
                        Working _ ->
                            [ attribute "data-working" "" ]

                        _ ->
                            []

                commitLabel =
                    case List.length inIndex of
                        0 ->
                            "Commit"

                        1 ->
                            "Commit 1 file"

                        many ->
                            "Commit " ++ String.fromInt many ++ " files"

                committing =
                    Html.div ([ class "wb-changes-commit", id "changes-commit" ] ++ working)
                        ([ Html.node "cds-text-input"
                            [ class "wb-changes-message"
                            , attribute "size" "sm"
                            , attribute "label" "Commit message"
                            , attribute "hide-label" ""
                            , attribute "placeholder"
                                (if List.isEmpty inIndex then
                                    "Stage a file or a hunk, then say what the commit does"

                                 else
                                    "What does this commit do? (⌘↵ commits on " ++ read.branch ++ ")"
                                )
                            , property "value" (Encode.string changes.message)
                            , Html.Events.on "input" (Decode.map (handlers.send << Typed) (Decode.at [ "target", "value" ] Decode.string))
                            , Html.Events.on "keydown"
                                (Decode.map3 (\key meta control -> ( key, meta, control )) (Decode.field "key" Decode.string) (Decode.field "metaKey" Decode.bool) (Decode.field "ctrlKey" Decode.bool)
                                    |> Decode.andThen
                                        (\pressed ->
                                            case pressed of
                                                ( "Enter", True, _ ) ->
                                                    Decode.succeed (handlers.send (Asked (Commit changes.message)))

                                                ( "Enter", _, True ) ->
                                                    Decode.succeed (handlers.send (Asked (Commit changes.message)))

                                                _ ->
                                                    Decode.fail "not ⌘↵"
                                        )
                                )
                            ]
                            []
                         , Html.node "cds-button"
                            ([ attribute "kind" "primary", attribute "size" "sm", class "wb-changes-commit-button", id "changes-commit-button", Html.Events.onClick (handlers.send (Asked (Commit changes.message))) ]
                                ++ (if List.isEmpty inIndex || String.isEmpty (String.trim changes.message) then
                                        [ attribute "disabled" "" ]

                                    else
                                        []
                                   )
                            )
                            [ Html.text commitLabel ]
                         ]
                            ++ (case changes.outcome of
                                    Refused text ->
                                        [ Html.p [ class "wb-changes-said cds--type-body-compact-01 tone-danger", attribute "role" "alert" ] [ Html.text text ] ]

                                    Committed done ->
                                        [ Html.p [ class "wb-changes-said cds--type-body-compact-01", attribute "data-committed" done.hash ] [ Html.text ("Committed " ++ done.hash ++ " on " ++ read.branch ++ ": " ++ done.subject) ] ]

                                    Working _ ->
                                        []

                                    Quiet ->
                                        []
                               )
                        )

                confirm =
                    Maybe.withDefault []
                        (Maybe.map
                            (\discarding ->
                                let
                                    ( heading, text ) =
                                        case discarding of
                                            OneHunk path h ->
                                                ( "Discard this hunk of " ++ path ++ "?", "The lines of " ++ h.header ++ " go back to how they were. A copy of the file as it is now goes to .teaide/trash." )

                                            WholeFile path ->
                                                ( "Discard your changes to " ++ path ++ "?", "The file goes back to how it was at its last commit (a new file is removed). A copy of it as it is now goes to .teaide/trash." )
                                in
                                [ Html.node "cds-modal"
                                    [ id "changes-discard", class "modal", attribute "open" "", attribute "size" "sm", attribute "danger" "", Html.Events.preventDefaultOn "cds-modal-beingclosed" (Decode.succeed ( handlers.send Cancelled, True )) ]
                                    [ Html.node "cds-modal-header"
                                        []
                                        [ Html.node "cds-modal-close-button" [] []
                                        , Html.node "cds-modal-label" [] [ Html.text "Your changes" ]
                                        , Html.node "cds-modal-heading" [] [ Html.text heading ]
                                        ]
                                    , Html.node "cds-modal-body" [] [ Html.p [ class "cds--type-body-01" ] [ Html.text text ] ]
                                    , Html.node "cds-modal-footer"
                                        []
                                        [ Html.node "cds-modal-footer-button" [ attribute "kind" "secondary", Html.Events.onClick (handlers.send Cancelled) ] [ Html.text "Cancel" ]
                                        , Html.node "cds-modal-footer-button" [ attribute "kind" "danger", id "changes-discard-confirm", Html.Events.onClick (handlers.send Confirmed) ] [ Html.text "Discard" ]
                                        ]
                                    ]
                                ]
                            )
                            changes.confirming
                        )
            in
            Html.div [ class "wb-changes" ]
                (Review.sheet
                    { id = "changes"
                    , maker = Ui.Content.Made
                    , arrange = handlers.arrange
                    , act = handlers.act
                    , presentation = handlers.presentation
                    , lead = [ committing, leftOutNote read.leftOut ]
                    , decision = []
                    , files = Review.Grouped groups
                    }
                    :: confirm
                )
    in
    case changes.tree of
        Unread ->
            Html.div [ class "wb-canvas-empty", attribute "data-changes-empty" "reading" ]
                [ Html.p [ class "cds--type-heading-compact-01" ] [ Html.text "Reading your changes…" ] ]

        Unreadable report ->
            Html.div [ class "wb-canvas-empty", attribute "data-changes-empty" "unreadable" ]
                [ Html.p [ class "cds--type-heading-compact-01" ] [ Html.text "Git did not say what changed" ]
                , Html.p [ class "cds--type-body-compact-01 wb-canvas-empty-text" ] [ Html.text report ]
                ]

        Read read ->
            if List.isEmpty read.files then
                Html.div [ class "wb-canvas-empty", attribute "data-changes-empty" "clean" ]
                    [ Html.p [ class "cds--type-heading-compact-01" ] [ Html.text "No changes of yours" ]
                    , Html.p [ class "cds--type-body-compact-01 wb-canvas-empty-text" ]
                        [ Html.text ("Your working tree matches " ++ read.branch ++ ". A file you edit shows here, ready to stage and commit. The agents write in worktrees of their own, never here.") ]
                    , leftOutNote read.leftOut
                    ]

            else
                tree read




leftOutNote : List String -> Html msg
leftOutNote folders =
    case folders of
        [] ->
            Html.text ""

        _ ->
            Html.p [ class "wb-changes-left-out cds--type-helper-text-01 tone-muted", attribute "data-left-out" (String.join " " folders) ]
                [ Html.text (String.join ", " folders ++ " left out: build output the repository's .gitignore does not cover.") ]


{-| Which side of a file a sheet draws: the index (staged) or the working tree (not staged).
-}
type Side
    = InIndex
    | InTree
