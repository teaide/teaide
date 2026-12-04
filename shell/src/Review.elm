module Review exposing (Grouping(..), Handlers, Letter(..), Sheet, Sheeted, document, evidence, presentation, sheet, tally, title)

{-| The review of a staged diff or of a pull request from GitHub as a document of the editor area, and the agent's evidence beside it: system views the shell draws itself, because Accept is the person's decision and only the shell may offer it (docs/research/visual.md 2.12).
-}

import Arrange exposing (Arrangement, Change(..), Mark(..))
import Board exposing (Board, Diff, Phase(..), Resolution(..))
import Dict
import External
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, property)
import Html.Events
import Html.Keyed
import Json.Decode as Decode
import Json.Encode as Encode
import Protocol exposing (Author(..), CheckState(..), FileChange(..), NoteState(..), PullRuling(..))
import Widget exposing (Act(..), Ref(..), Ruling(..))


type alias Handlers msg =
    { arrange : Change -> msg
    , act : Act -> msg
    , ruled : Ruling -> Html msg
    }


{-| One file of a diff: its hunks, whether it is new, and the lines added and removed.
-}
type alias File =
    { path : String, hunks : List { header : String, before : String, after : String }, status : Status, added : Int, removed : Int }


{-| Whether a reviewed file is new or changed.
-}
type Status
    = New
    | Changed


title : Board -> String -> String
title board key =
    case ( Dict.get key board.diffs, Dict.get key board.pulls ) of
        ( Just found, _ ) ->
            "Review: " ++ found.claim

        ( Nothing, Just pull ) ->
            "Review: #" ++ String.fromInt pull.snapshot.number ++ " " ++ pull.snapshot.title

        ( Nothing, Nothing ) ->
            "Review " ++ key


document : Handlers msg -> String -> Arrangement -> Board -> String -> Html msg
document handlers layout arrangement board key =
    let
        thread author kind text =
            Html.div [ class "wb-thread" ]
                [ Html.div [ class "wb-thread-post" ]
                    [ Html.span [ class "cds--type-heading-compact-01" ] [ Html.text author ]
                    , Html.span [ class "cds--type-label-01 tone-muted" ] [ Html.text kind ]
                    , Html.p [ class "cds--type-body-compact-01" ] [ Html.text text ]
                    ]
                ]
    in
    case ( Dict.get key board.diffs, Dict.get key board.pulls ) of
        ( Just diff, _ ) ->
            let
                changed =
                    List.foldl
                        (\hunk found ->
                            let
                                ( added, removed ) =
                                    tally hunk
                            in
                            if List.any (\file -> file.path == hunk.file) found then
                                List.map
                                    (\file ->
                                        if file.path == hunk.file then
                                            { file | hunks = file.hunks ++ [ { header = "", before = hunk.before, after = hunk.after } ], added = file.added + added, removed = file.removed + removed }

                                        else
                                            file
                                    )
                                    found

                            else
                                found
                                    ++ [ { path = hunk.file
                                         , hunks = [ { header = "", before = hunk.before, after = hunk.after } ]
                                         , status =
                                            if String.isEmpty hunk.before then
                                                New

                                            else
                                                Changed
                                         , added = added
                                         , removed = removed
                                         }
                                       ]
                        )
                        []
                        diff.hunks
                        ++ List.map (\file -> { path = file.file, hunks = [], status = Changed, added = 0, removed = 0 }) diff.unshown

                returned =
                    List.filterMap
                        (\earlier ->
                            case ( earlier.resolution, earlier.author, diff.author ) of
                                ( Returned note, ByAgent before, ByAgent now ) ->
                                    if Protocol.agentIdToString before == Protocol.agentIdToString now && Protocol.diffIdToString earlier.id /= key then
                                        Just note

                                    else
                                        Nothing

                                _ ->
                                    Nothing
                        )
                        (Dict.values board.diffs)

                threads index path =
                    List.filterMap
                        (\file ->
                            if file.file == path then
                                Just (Html.p [ class "cds--type-body-compact-01 tone-muted" ] [ Html.text (Board.unshownText file) ])

                            else
                                Nothing
                        )
                        diff.unshown
                        ++ (if index == 0 then
                        List.map
                            (\note ->
                                Html.div [ class "wb-thread" ]
                                    [ Html.div [ class "wb-thread-post" ]
                                        [ Html.span [ class "cds--type-heading-compact-01" ] [ Html.text "You" ]
                                        , Html.span [ class "cds--type-label-01 tone-muted" ] [ Html.text " · asked for changes" ]
                                        , Html.p [ class "cds--type-body-compact-01" ] [ Html.text note ]
                                        ]
                                    , Html.div [ class "wb-thread-post" ]
                                        [ Widget.icon "bot" [ class "wb-thread-icon" ]
                                        , Html.span [ class "cds--type-label-01 tone-muted" ] [ Html.text "The agent reworked the change; this is the new version." ]
                                        ]
                                    ]
                            )
                            returned

                            else
                                []
                           )
            in
            page handlers layout arrangement key changed threads [ Return key, Accept key ]

        ( Nothing, Just pull ) ->
            let
                changed =
                    List.map
                        (\file ->
                            { path = file.path
                            , hunks = External.hunks file.patch
                            , status =
                                case file.change of
                                    FileAdded ->
                                        New

                                    _ ->
                                        Changed
                            , added = file.additions
                            , removed = file.deletions
                            }
                        )
                        pull.snapshot.files

                threads index path =
                    List.map
                        (\note ->
                            thread note.author
                                (" · "
                                    ++ Maybe.withDefault "on the file" (Maybe.map (\line -> "line " ++ String.fromInt line) note.line)
                                    ++ (case note.state of
                                            NoteResolved ->
                                                " · resolved"

                                            NoteOpen ->
                                                ""
                                       )
                                )
                                note.text
                        )
                        (List.filter (\note -> note.path == path) pull.snapshot.notes)
                        ++ (if index == 0 then
                                List.filterMap
                                    (\ruled ->
                                        case ruled.ruling of
                                            AskChanges asked ->
                                                Just (thread ruled.name " · asked for changes on GitHub" asked.note)

                                            CommentPull said ->
                                                Just (thread ruled.name " · commented on GitHub" said.note)

                                            ApprovePull ->
                                                Nothing
                                    )
                                    pull.rulings

                            else
                                []
                           )
            in
            page handlers layout arrangement key changed threads [ ReturnPull key, AcceptPull key ]

        ( Nothing, Nothing ) ->
            Html.div [ class "wb-review-missing" ] [ Html.p [ class "cds--type-body-compact-01 tone-muted" ] [ Html.text "This review is not in the log any more." ] ]


tally : { a | before : String, after : String } -> ( Int, Int )
tally hunk =
    let
        before =
            String.lines hunk.before

        after =
            String.lines hunk.after

        common left right =
            case ( left, right ) of
                ( x :: xs, y :: ys ) ->
                    if x == y then
                        1 + common xs ys

                    else
                        0

                _ ->
                    0

        head =
            common before after

        tail =
            min (common (List.reverse before) (List.reverse after)) (min (List.length before) (List.length after) - head)
    in
    ( if String.isEmpty hunk.after then
        0

      else
        List.length after - head - tail
    , if String.isEmpty hunk.before then
        0

      else
        List.length before - head - tail
    )


page : Handlers msg -> String -> Arrangement -> String -> List File -> (Int -> String -> List (Html msg)) -> List Ruling -> Html msg
page handlers layout arrangement reviewId changed threads rulings =
    let
        key =
            "review:" ++ reviewId

        viewed =
            Arrange.marked layout key arrangement

        sheeted index file =
            let
                mark =
                    if List.member file.path viewed then
                        Viewed

                    else
                        Unviewed
            in
            { path = file.path
            , letter =
                case file.status of
                    New ->
                        AddedFile

                    Changed ->
                        ModifiedFile
            , added = file.added
            , removed = file.removed
            , actions =
                [ Html.node "cds-checkbox"
                    ([ attribute "label-text" "Viewed"
                     , class "wb-review-viewed"
                     , Html.Events.on "cds-checkbox-changed"
                        (Decode.map
                            (\checked ->
                                handlers.arrange
                                    (Marked key
                                        file.path
                                        (if checked then
                                            Viewed

                                         else
                                            Unviewed
                                        )
                                    )
                            )
                            (Decode.at [ "detail", "checked" ] Decode.bool)
                        )
                     ]
                        ++ (case mark of
                                Viewed ->
                                    [ attribute "checked" "" ]

                                Unviewed ->
                                    []
                           )
                    )
                    []
                , Html.node "cds-icon-button"
                    [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom-right", class "wb-review-open", Html.Events.onClick (handlers.act (OpenRef (FileRef file.path))) ]
                    [ Widget.icon "launch" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text "Open the file" ] ]
                ]
            , above = []
            , diffs =
                case mark of
                    Viewed ->
                        []

                    Unviewed ->
                        file.hunks
            , below = threads index file.path
            }
    in
    sheet
        { id = reviewId
        , arrange = handlers.arrange
        , act = handlers.act
        , presentation = presentation layout arrangement
        , lead = []
        , decision = List.map handlers.ruled rulings
        , files = Ungrouped (List.indexedMap sheeted changed)
        }


presentation : String -> Arrangement -> String
presentation layout arrangement =
    Maybe.withDefault "unified" (Arrange.picked layout "review/layout" arrangement)


{-| A change drawn file by file the way every review is: the bar with its counts, the steps between changes (F7) and the layout, what stands at its right edge (the decision), then what leads the files, and the files, under headings or not.
-}
type alias Sheet msg =
    { id : String
    , arrange : Change -> msg
    , act : Act -> msg
    , presentation : String
    , lead : List (Html msg)
    , decision : List (Html msg)
    , files : Grouping msg
    }


{-| The files of a sheet: one run, or runs under headings (the same path may stand under two).
-}
type Grouping msg
    = Ungrouped (List (Sheeted msg))
    | Grouped (List { heading : String, files : List (Sheeted msg) })


{-| One file of a sheet: its path and letter, the lines it adds and removes, the actions in its header, what stands above its diffs, its diffs, and what follows them.
-}
type alias Sheeted msg =
    { path : String, letter : Letter, added : Int, removed : Int, actions : List (Html msg), above : List (Html msg), diffs : List { header : String, before : String, after : String }, below : List (Html msg) }


{-| What happened to a file, as its letter says it.
-}
type Letter
    = AddedFile
    | ModifiedFile
    | DeletedFile
    | RenamedFile
    | UntrackedFile
    | ConflictedFile


sheet : Sheet msg -> Html msg
sheet given =
    let
        everyFile =
            case given.files of
                Ungrouped files ->
                    files

                Grouped groups ->
                    List.concatMap .files groups

        totals =
            List.foldl (\file ( added, removed ) -> ( added + file.added, removed + file.removed )) ( 0, 0 ) everyFile

        paths =
            List.foldl
                (\file seen ->
                    if List.member file.path seen then
                        seen

                    else
                        seen ++ [ file.path ]
                )
                []
                everyFile

        toggle value icon label =
            Html.node "cds-icon-button"
                ([ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom", class "wb-review-layout", attribute "data-layout" value, Html.Events.onClick (given.arrange (Picked "review/layout" value)) ]
                    ++ (if given.presentation == value then
                            [ attribute "is-selected" "" ]

                        else
                            []
                       )
                )
                [ Widget.icon icon [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text label ] ]

        stepper direction icon label =
            Html.node "cds-icon-button"
                [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom", attribute "data-review" direction ]
                [ Widget.icon icon [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text label ] ]

        lettered letter =
            case letter of
                AddedFile ->
                    ( "A", "tone-good" )

                ModifiedFile ->
                    ( "M", "tone-caution" )

                DeletedFile ->
                    ( "D", "tone-danger" )

                RenamedFile ->
                    ( "R", "tone-caution" )

                UntrackedFile ->
                    ( "U", "tone-good" )

                ConflictedFile ->
                    ( "!", "tone-danger" )

        fileView heading file =
            let
                folders =
                    String.join "/" (List.reverse (List.drop 1 (List.reverse (String.split "/" file.path))))

                name =
                    Maybe.withDefault file.path (List.head (List.reverse (String.split "/" file.path)))

                ( letter, tone ) =
                    lettered file.letter
            in
            ( heading ++ "/" ++ file.path
            , Html.section [ class "wb-review-file", attribute "data-file" file.path ]
                (Html.div [ class "wb-review-file-header" ]
                    ([ Widget.icon "code" [ class "wb-review-file-icon" ]
                     , Html.span [ class "wb-review-path cds--type-code-01" ]
                        [ Html.span [ class "tone-muted" ]
                            [ Html.text
                                (if String.isEmpty folders then
                                    ""

                                 else
                                    folders ++ "/"
                                )
                            ]
                        , Html.strong [] [ Html.text name ]
                        ]
                     , Html.span [ class ("wb-review-letter cds--type-label-01 " ++ tone) ] [ Html.text letter ]
                     , Html.span [ class "wb-review-stat cds--type-code-01" ]
                        [ Html.span [ class "tone-good" ] [ Html.text ("+" ++ String.fromInt file.added) ]
                        , Html.text " "
                        , Html.span [ class "tone-danger" ] [ Html.text ("−" ++ String.fromInt file.removed) ]
                        ]
                     , Html.span [ class "wb-review-spacer" ] []
                     ]
                        ++ file.actions
                    )
                    :: file.above
                    ++ List.concatMap
                        (\hunk ->
                            (if String.isEmpty hunk.header then
                                []

                             else
                                [ Html.div [ class "wb-review-hunk cds--type-code-01" ] [ Html.text hunk.header ] ]
                            )
                                ++ [ Html.node "x-diff"
                                        [ class "wb-review-diff"
                                        , property "doc"
                                            (Encode.object
                                                [ ( "path", Encode.string file.path )
                                                , ( "language", Encode.string "" )
                                                , ( "before", Encode.string hunk.before )
                                                , ( "after", Encode.string hunk.after )
                                                , ( "layout", Encode.string given.presentation )
                                                ]
                                            )
                                        ]
                                        []
                                   ]
                        )
                        file.diffs
                    ++ file.below
                )
            )

        drawn =
            case given.files of
                Ungrouped files ->
                    List.map (fileView "") files

                Grouped groups ->
                    List.concatMap
                        (\group ->
                            ( "heading/" ++ group.heading
                            , Html.h4 [ class "wb-review-group cds--type-heading-compact-01", attribute "data-group" group.heading ] [ Html.text group.heading ]
                            )
                                :: List.map (fileView group.heading) group.files
                        )
                        groups
    in
    Html.node "x-review"
        [ class "wb-review"
        , attribute "data-review-id" given.id
        , Html.Events.on "editor-open"
            (Decode.map2 (\path line -> given.act (OpenRef (LineRef path line)))
                (Decode.at [ "detail", "path" ] Decode.string)
                (Decode.at [ "detail", "line" ] Decode.int)
            )
        ]
        ([ Html.div [ class "wb-review-bar" ]
            [ Html.span [ class "cds--type-body-compact-01 wb-review-count" ]
                [ Html.text
                    (String.fromInt (List.length paths)
                        ++ (if List.length paths == 1 then
                                " file"

                            else
                                " files"
                           )
                    )
                ]
            , Html.span [ class "wb-review-stat cds--type-code-01" ]
                [ Html.span [ class "tone-good" ] [ Html.text ("+" ++ String.fromInt (Tuple.first totals)) ]
                , Html.text " "
                , Html.span [ class "tone-danger" ] [ Html.text ("−" ++ String.fromInt (Tuple.second totals)) ]
                ]
            , Html.span [ class "wb-review-position cds--type-label-01", attribute "data-review" "position" ] []
            , stepper "previous" "arrow--up" "Previous change (⇧F7)"
            , stepper "next" "arrow--down" "Next change (F7)"
            , toggle "unified" "list" "Unified"
            , toggle "split" "column" "Side by side"
            , Html.span [ class "wb-review-spacer" ] []
            , Html.div [ class "wb-review-decision" ] given.decision
            ]
         ]
            ++ given.lead
            ++ [ Html.Keyed.node "div" [ class "wb-review-files", attribute "data-review" "files" ] drawn ]
        )


evidence : Board -> Maybe String -> Html msg
evidence board active =
    let
        row icon tone heading detail =
            Html.div [ class "w-row" ]
                [ Widget.icon icon [ class ("w-row-icon " ++ tone) ]
                , Html.div [ class "w-row-text" ]
                    (Html.span [ class "w-row-title cds--type-body-compact-01", attribute "title" heading ] [ Html.text heading ]
                        :: (if String.isEmpty detail then
                                []

                            else
                                [ Html.span [ class "w-row-detail cds--type-label-01", attribute "title" detail ] [ Html.text detail ] ]
                           )
                    )
                ]

        section heading body =
            Html.section [ class "wb-evidence-section" ] (Html.h3 [ class "cds--type-heading-compact-01" ] [ Html.text heading ] :: body)

        chosen =
            case Maybe.andThen (\diff -> Dict.get diff board.diffs) active of
                Just diff ->
                    Just diff

                Nothing ->
                    List.head (List.reverse (List.filter (\diff -> diff.resolution == Open) (Dict.values board.diffs)))
    in
    case ( Maybe.andThen (\key -> Dict.get key board.pulls) active, chosen ) of
        ( Just pull, _ ) ->
            let
                snapshot =
                    pull.snapshot

                attribution =
                    snapshot.attribution

                nothing text =
                    [ Html.p [ class "cds--type-helper-text-01" ] [ Html.text text ] ]
            in
            Html.div [ class "wb-evidence", attribute "data-pull" (Protocol.pullIdToString snapshot.pull) ]
                [ Html.div [ class "wb-evidence-head" ]
                    [ row
                        (case pull.resolution of
                            Open ->
                                "warning--alt--filled"

                            Accepted ->
                                "checkmark--filled"

                            _ ->
                                "pending--filled"
                        )
                        (case pull.resolution of
                            Open ->
                                "tone-caution"

                            Accepted ->
                                "tone-good"

                            _ ->
                                "tone-muted"
                        )
                        (Maybe.withDefault snapshot.title snapshot.task)
                        (String.join " · " [ snapshot.repository ++ "#" ++ String.fromInt snapshot.number, snapshot.head ++ " → " ++ snapshot.base ])
                    , Html.node "cds-ai-label" [ attribute "size" "mini", attribute "kind" "inline", attribute "aria-label" ("Written by " ++ External.vendorName attribution.vendor), class "wb-ai-label" ] []
                    ]
                , Html.div [ class "wb-evidence-vendor" ] [ External.vendorTag attribution.vendor, External.checksLine snapshot.checks ]
                , Html.p [ class "cds--type-body-01 wb-evidence-claim" ] [ Html.text snapshot.title ]
                , section "Written by"
                    (row "bot" "" (External.vendorName attribution.vendor) ("detected from " ++ External.signalText attribution.signal)
                        :: List.map (\signal -> row "checkmark" "tone-muted" (External.signalText signal) "agrees") attribution.also
                    )
                , section "Asked"
                    ([ row "user" "" (Maybe.withDefault "Not stated" snapshot.askedBy) "who asked for it"
                     , row "task" "" (Maybe.withDefault "Not stated" snapshot.task) (Maybe.withDefault "" snapshot.taskLink)
                     ]
                        ++ List.filterMap
                            (\issue ->
                                let
                                    named =
                                        "#" ++ String.fromInt issue.number ++ " " ++ issue.title
                                in
                                if Just named == snapshot.task then
                                    Nothing

                                else
                                    Just (row "document" "" named "a linked issue")
                            )
                            snapshot.issues
                    )
                , section "Checked"
                    (if List.isEmpty snapshot.checks then
                        nothing "GitHub reports no checks on this revision."

                     else
                        List.map
                            (\check ->
                                case check.state of
                                    CheckPassed ->
                                        row "checkmark--filled" "tone-good" check.name check.app

                                    CheckFailed ->
                                        row "error--filled" "tone-danger" check.name check.app

                                    CheckPending ->
                                        row "pending--filled" "tone-caution" check.name check.app

                                    CheckNeutral ->
                                        row "subtract" "tone-muted" check.name check.app
                            )
                            snapshot.checks
                    )
                , section "Decided"
                    (case ( pull.rulings, snapshot.notes ) of
                        ( [], [] ) ->
                            nothing "Nothing yet."

                        ( rulings, notes ) ->
                            List.map
                                (\ruled ->
                                    case ruled.ruling of
                                        ApprovePull ->
                                            row "checkmark--filled" "tone-good" (ruled.name ++ " approved") ("on " ++ String.left 7 ruled.revision)

                                        AskChanges asked ->
                                            row "edit" "tone-caution" (ruled.name ++ " asked for changes") asked.note

                                        CommentPull said ->
                                            row "chat" "" (ruled.name ++ " commented") said.note
                                )
                                rulings
                                ++ List.map (\note -> row "chat" "" note.author (note.path ++ ": " ++ note.text)) notes
                    )
                , section "Commits" (List.map (\commit -> row "commit" "tone-muted" commit.headline (String.left 7 commit.sha ++ " · " ++ commit.author)) snapshot.commits)
                ]

        ( Nothing, Nothing ) ->
            Html.div [ class "wb-empty" ]
                [ Html.p [ class "cds--type-heading-compact-01" ] [ Html.text "Nothing to review" ]
                , Html.p [ class "cds--type-helper-text-01" ] [ Html.text "When an agent stages a change, what it claims and what was checked shows here." ]
                ]

        ( Nothing, Just diff ) ->
            let
                agent =
                    case diff.author of
                        ByAgent id ->
                            Dict.get (Protocol.agentIdToString id) board.agents

                        ByPerson ->
                            Nothing

                goal =
                    Maybe.andThen (\found -> List.head (List.filter (\each -> Protocol.goalIdToString each.id == Protocol.goalIdToString found.goal) board.goals)) agent

                answers =
                    Maybe.withDefault []
                        (Maybe.map
                            (\found ->
                                List.filterMap
                                    (\decision ->
                                        case decision.resolution of
                                            Answered choice ->
                                                if Protocol.agentIdToString decision.agent == Protocol.agentIdToString found.id then
                                                    Just ( decision.question, choice )

                                                else
                                                    Nothing

                                            _ ->
                                                Nothing
                                    )
                                    (Dict.values board.decisions)
                            )
                            agent
                        )

                checks =
                    List.filter
                        (\step ->
                            List.any (\word -> String.contains word (String.toLower step)) [ "test", "build", "check", "tsc", "lint", "type" ]
                        )
                        (Maybe.withDefault [] (Maybe.map .steps agent))

            in
            Html.div [ class "wb-evidence", attribute "data-diff" (Protocol.diffIdToString diff.id) ]
                [ Html.div [ class "wb-evidence-head" ]
                    [ row
                        (case diff.resolution of
                            Open ->
                                "warning--alt--filled"

                            Accepted ->
                                "checkmark--filled"

                            _ ->
                                "pending--filled"
                        )
                        (case diff.resolution of
                            Open ->
                                "tone-caution"

                            Accepted ->
                                "tone-good"

                            _ ->
                                "tone-muted"
                        )
                        (Maybe.withDefault diff.claim (Maybe.map .task agent))
                        (String.join " · "
                            (List.filter (not << String.isEmpty)
                                [ Maybe.withDefault ""
                                    (Maybe.andThen
                                        (\found ->
                                            case found.course of
                                                Board.Launched launched ->
                                                    Just launched.branch

                                                Board.Ended ended _ ->
                                                    Just ended.branch

                                                Board.Written ->
                                                    Nothing
                                        )
                                        goal
                                    )
                                , Maybe.withDefault "" (Maybe.map (\found -> String.fromInt found.tokens ++ " tokens") agent)
                                ]
                            )
                        )
                    , Html.node "cds-ai-label" [ attribute "size" "mini", attribute "kind" "inline", attribute "aria-label" "Written by an agent", class "wb-ai-label" ] []
                    ]
                , Html.p [ class "cds--type-body-01 wb-evidence-claim" ] [ Html.text diff.claim ]
                , section "Checked"
                    (if List.isEmpty checks then
                        [ Html.p [ class "cds--type-helper-text-01" ] [ Html.text "The agent ran no build or test step it named." ] ]

                     else
                        List.map (\step -> row "checkmark--filled" "tone-good" step "a step the agent took before staging") checks
                    )
                , let
                    shots =
                        case agent of
                            Just found ->
                                List.filter (\shot -> shot.agent == Just found.id) board.shots

                            Nothing ->
                                []
                  in
                  if List.isEmpty shots then
                    Html.text ""

                  else
                    section "Design"
                        (List.map
                            (\shot ->
                                let
                                    findings =
                                        Maybe.withDefault [] (Maybe.map .findings shot.critique)

                                    counted severity =
                                        List.length (List.filter (\finding -> finding.severity == severity) findings)

                                    where_ =
                                        case shot.target of
                                            Protocol.ShotOfPage page ->
                                                page.url

                                            Protocol.ShotOfFile file ->
                                                file.path

                                            Protocol.ShotOfWidget widget ->
                                                "widget " ++ widget.widget
                                in
                                Html.figure [ class "wb-shot", attribute "data-shot" (Protocol.shotIdToString shot.id) ]
                                    (Html.node "x-shot" [ attribute "shot" (Protocol.shotIdToString shot.id), attribute "label" shot.label ] []
                                        :: Html.figcaption [ class "cds--type-label-01" ]
                                            [ Html.text
                                                (String.join " · "
                                                    (List.filter (not << String.isEmpty)
                                                        [ shot.label, String.fromInt shot.width ++ "×" ++ String.fromInt shot.height, where_ ]
                                                    )
                                                )
                                            ]
                                        :: (case shot.critique of
                                                Nothing ->
                                                    []

                                                Just critique ->
                                                    Html.p [ class "cds--type-helper-text-01 wb-shot-tally" ]
                                                        [ Html.text
                                                            (String.join ", "
                                                                [ String.fromInt (counted Protocol.MustFix) ++ " must fix"
                                                                , String.fromInt (counted Protocol.ShouldFix) ++ " should fix"
                                                                , String.fromInt (counted Protocol.ConsiderFixing) ++ " to consider"
                                                                ]
                                                                ++ " against the "
                                                                ++ critique.scale
                                                                ++ " scale"
                                                            )
                                                        ]
                                                        :: List.map
                                                            (\finding ->
                                                                case finding.severity of
                                                                    Protocol.MustFix ->
                                                                        row "error--filled" "tone-danger" finding.summary (String.join ", " finding.places)

                                                                    Protocol.ShouldFix ->
                                                                        row "warning--alt--filled" "tone-caution" finding.summary (String.join ", " finding.places)

                                                                    Protocol.ConsiderFixing ->
                                                                        row "information" "tone-muted" finding.summary (String.join ", " finding.places)

                                                                    Protocol.VerifyYourself ->
                                                                        row "view" "tone-muted" finding.summary ""
                                                            )
                                                            critique.findings
                                           )
                                    )
                            )
                            shots
                        )
                , section "Decided with you"
                    (List.map (\( question, choice ) -> row "user" "" choice question) answers
                        ++ List.map (\rule -> row "rule" "" rule.path "a rule it was given") (Maybe.withDefault [] (Maybe.map .rules agent))
                        ++ (if List.isEmpty answers && List.isEmpty (Maybe.withDefault [] (Maybe.map .rules agent)) then
                                [ Html.p [ class "cds--type-helper-text-01" ] [ Html.text "Nothing yet." ] ]

                            else
                                []
                           )
                    )
                , section "Steps" (List.map (\step -> row "dot-mark" "tone-muted" step "") (Maybe.withDefault [] (Maybe.map .steps agent)))
                ]
