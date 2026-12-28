module Surface exposing (Context, Device(..), Model, Msg, Opening(..), Reach(..), answered, focus, open, refused, settled, shown, update, view, width)

{-| The editor surface a chat opens beside it (board H4): Edited X opens X's diff, Read X opens X, Changed N files opens Changes with the first file's diff. A rail holds Files and Search (the checkout the chat works in, read by the core of the chat's project, whichever project the window is on) and Changes (what the chat's agents changed, accepted or discarded here, all at once or file by file; or a pull request's files, with the comments of the chat's review under their lines, sent to GitHub at once). The trail of views is `Trail`: Esc walks back one view, and the first view's step back is the chat.
-}

import Dict exposing (Dict)
import Html exposing (Html)
import Json.Decode as Decode
import Json.Encode as Encode
import Protocol
import Trail exposing (Shown(..), Trail)
import Ui.Editor exposing (Looking(..))
import Unified


{-| The panel beside the editor column.
-}
type Panel
    = FilesPanel
    | SearchPanel
    | ChangesPanel


{-| How a diff is laid out.
-}
type Layout
    = Unified
    | Split


{-| What a call for the surface brought: still asked, answered, or why not.
-}
type Answer a
    = Asked
    | Answered a
    | Unanswered String


{-| A comment being written: on a line of a file, in place of an unsent one or new, and whether the core has it.
-}
type alias Note =
    { path : String, line : Protocol.PullLine, remark : Maybe Protocol.RemarkId, text : String, sending : Ui.Editor.Sending }


{-| The review as the person is about to send it.
-}
type alias Letter =
    { answer : Protocol.ReviewAnswer, words : String, sending : Ui.Editor.Sending }


{-| The diff row picked by a click: its place in the diff, the file line it opens, and the line of the pull request a comment on it stands on.
-}
type alias Picked =
    { key : String, line : Int, at : Maybe Protocol.PullLine }


{-| The views and panels shown, the diff's layout, the hunk j and k stand on, the picked row, what the checkout's tree, the latest search (by its number) and the files read answered, the comment being written, the review being sent, and the stamp that scrolls the file to its line.
-}
type alias Model =
    { trail : Trail, panel : Maybe Panel, width : Ui.Editor.Width, layout : Layout, hunk : Int, picked : Maybe Picked, tree : Maybe (Answer Protocol.ChatTree), query : String, searches : Int, hits : Maybe (Answer (List Protocol.ChatHit)), texts : Dict String (Answer String), note : Maybe Note, letter : Maybe Letter, stamp : Int }


{-| What the chat asks the surface to show: an edited file's diff, a file read, the chat's changes, or its review of a pull request.
-}
type Opening
    = ToDiff { diff : String, path : String }
    | ToFile { path : String, line : Int }
    | ToChanges
    | ToReview


{-| The screen the surface is drawn on: a phone takes the whole screen, a desk shares it with the chat.
-}
type Device
    = Phone
    | Desk


{-| Whether the chat has a checkout to read (Files, Search and files read), or why not.
-}
type Reach
    = Served
    | Unserved String


{-| Whether a hunk's lines read so far are all context before its first change.
-}
type Leading
    = Lead
    | Past


{-| Which side of a split diff a line is drawn on.
-}
type Side
    = Before
    | After


{-| Where a key was pressed: in a field that takes words, or elsewhere on the surface.
-}
type Focus
    = InField
    | OnSurface


{-| Whether a key came with ⌘ (or Ctrl), with ⌘ and Shift, or alone.
-}
type Chord
    = Alone
    | Commanded
    | CommandedShifted


{-| What the surface is drawn for: the chat, its changes (a pull request's files first), its review of the pull request, how a message to it is delivered now, whether they are looked at file by file or trusted, its place, its title and base branch, the screen, and whether it has a checkout to read.
-}
type alias Context =
    { session : Protocol.SessionRef, changes : List Protocol.ChatChange, pull : Maybe Protocol.PullReview, delivery : Maybe Protocol.ChatDelivery, review : Protocol.EditsReview, place : Ui.Editor.Place, title : String, base : String, device : Device, reach : Reach }


{-| What the person did on the surface: a rail item, the place switcher (it shows the place's changes), hid the panel, Full width, closed it, Esc, j or k, ← or →, opened a view, File | Diff, picked a diff row, opened the file at a line or at the picked row, the diff's layout, searched, ruled a file or every file still open, chose to review the chat's edits or trust them, commented on a line or on the picked one (wrote, cancelled, asked the agent, added it to the review), edited or removed a comment, or opened the review to send it, answered, wrote its words, put it off or sent it.
-}
type Msg
    = Railed Panel
    | Placing
    | Hid
    | Widened
    | Closed
    | Escaped
    | Stepped Trail.Step
    | Turned Trail.Step
    | Went Shown
    | Swapped
    | PickedRow Picked
    | OpenedAt Int
    | OpenedPicked
    | Laid Layout
    | Searched String
    | Ruled Protocol.ChatChange Protocol.FileRuling
    | RuledAll Protocol.FileRuling
    | Chose Protocol.EditsChoice
    | Commented { path : String, line : Protocol.PullLine }
    | CommentedPicked
    | Noted String
    | Unnoted
    | AskedAgent
    | Added
    | Edited Protocol.PullRemark
    | Dropped Protocol.RemarkId
    | Composed Protocol.PullReview
    | Answering Protocol.ReviewAnswer
    | Worded String
    | Postponed
    | Delivered


shown : Model -> Shown
shown model =
    Trail.now model.trail


width : Model -> Ui.Editor.Width
width model =
    model.width


undecided : List Protocol.ChatChange -> List Protocol.ChatChange
undecided changes =
    List.filter (\change -> change.standing == Protocol.ChangeUndecided) changes


uncommitted : List Protocol.ChatChange -> List Protocol.ChatChange
uncommitted changes =
    List.filter (\change -> change.standing == Protocol.ChangeUncommitted) changes


pulled : List Protocol.ChatChange -> List Protocol.ChatChange
pulled changes =
    List.filter (\change -> change.standing == Protocol.ChangePulled) changes


unsent : Protocol.PullReview -> List Protocol.PullRemark
unsent review =
    List.filter (\remark -> remark.standing == Protocol.RemarkUnsent) review.remarks


focus : Model -> Maybe String
focus model =
    case ( model.letter, model.note ) of
        ( Just _, _ ) ->
            Just "ed-words"

        ( Nothing, Just _ ) ->
            Just "ed-comment"

        ( Nothing, Nothing ) ->
            Nothing


refused : Model -> Model
refused model =
    { model | note = Maybe.map (\note -> { note | sending = Ui.Editor.Writing }) model.note, letter = Maybe.map (\letter -> { letter | sending = Ui.Editor.Writing }) model.letter }


settled : Maybe Protocol.PullReview -> Model -> Model
settled pull model =
    let
        kept review =
            { model
                | note =
                    Maybe.andThen
                        (\note ->
                            if note.sending == Ui.Editor.Handed && List.any (\remark -> remark.path == note.path && remark.line == note.line && remark.text == String.trim note.text) review.remarks then
                                Nothing

                            else
                                Just note
                        )
                        model.note
                , letter =
                    Maybe.andThen
                        (\letter ->
                            case ( letter.sending, review.standing, unsent review ) of
                                ( Ui.Editor.Handed, Protocol.ReviewSent _, [] ) ->
                                    Nothing

                                _ ->
                                    Just letter
                        )
                        model.letter
            }
    in
    Maybe.withDefault { model | note = Nothing, letter = Nothing } (Maybe.map kept pull)


listed : Protocol.EditsReview -> List Protocol.ChatChange -> List Protocol.ChatChange
listed review changes =
    case review of
        Protocol.EditsTrustedChat ->
            List.filter (\change -> change.standing /= Protocol.ChangeDiscarded) changes

        Protocol.EditsTrustedAll ->
            List.filter (\change -> change.standing /= Protocol.ChangeDiscarded) changes

        _ ->
            pulled changes ++ undecided changes ++ List.filter (\change -> change.standing == Protocol.ChangeAccepted) changes ++ uncommitted changes


changeOf : List Protocol.ChatChange -> Shown -> Maybe Protocol.ChatChange
changeOf changes view_ =
    case view_ of
        DiffOf found ->
            List.head (List.filter (\change -> Protocol.diffIdToString change.diff == found.diff && change.file == found.path) changes)

        FileAt at ->
            List.head (List.filter (\change -> change.file == at.path && change.status /= Protocol.ChangeDeleted && change.standing /= Protocol.ChangeDiscarded) (List.reverse changes))


diffOf : Protocol.ChatChange -> Shown
diffOf change =
    DiffOf { diff = Protocol.diffIdToString change.diff, path = change.file }


checkoutCall : String -> String -> List ( String, Encode.Value ) -> Context -> Protocol.Command
checkoutCall call tool arguments context =
    Protocol.ToolCall
        { call = call
        , integration = "agents"
        , tool = tool
        , arguments =
            Encode.object
                ((case context.session of
                    Protocol.GoalSession goal ->
                        ( "goal", Encode.string (Protocol.goalIdToString goal.goal) )

                    Protocol.ThreadSession thread ->
                        ( "thread", Encode.string (Protocol.conversationIdToString thread.conversation) )
                 )
                    :: arguments
                )
        }


fetched : Context -> Model -> ( Model, List Protocol.Command )
fetched context model =
    case context.reach of
        Unserved _ ->
            ( model, [] )

        Served ->
            let
                ( withTree, treeCalls ) =
                    case ( model.panel, model.tree ) of
                        ( Just FilesPanel, Nothing ) ->
                            ( { model | tree = Just Asked }, [ checkoutCall "surface:tree" "chat_tree" [] context ] )

                        _ ->
                            ( model, [] )
            in
            case Trail.now withTree.trail of
                FileAt at ->
                    case ( changeOf context.changes (FileAt at), Dict.get at.path withTree.texts ) of
                        ( Nothing, Nothing ) ->
                            ( { withTree | texts = Dict.insert at.path Asked withTree.texts }
                            , checkoutCall ("surface:read:" ++ at.path) "chat_file" [ ( "path", Encode.string at.path ) ] context :: treeCalls
                            )

                        _ ->
                            ( withTree, treeCalls )

                DiffOf _ ->
                    ( withTree, treeCalls )


open : Opening -> Context -> Maybe Model -> Maybe ( Model, List Protocol.Command )
open opening context current =
    let
        target =
            case opening of
                ToDiff found ->
                    Just (DiffOf found)

                ToFile at ->
                    Just (FileAt at)

                ToChanges ->
                    Maybe.map diffOf (List.head (undecided context.changes ++ context.changes))

                ToReview ->
                    Maybe.map diffOf (List.head (pulled context.changes))

        panel =
            case ( opening, context.device ) of
                ( ToFile _, _ ) ->
                    Maybe.andThen .panel current

                ( ToDiff _, Phone ) ->
                    Nothing

                ( ToDiff _, Desk ) ->
                    Maybe.andThen .panel current

                ( ToChanges, _ ) ->
                    Just ChangesPanel

                ( ToReview, _ ) ->
                    Just ChangesPanel

        placed =
            case ( current, target ) of
                ( Just model, _ ) ->
                    Just
                        { model
                            | trail = Maybe.withDefault model.trail (Maybe.map (\next -> Trail.go next model.trail) target)
                            , panel = panel
                            , hunk = 0
                            , picked = Nothing
                            , stamp = model.stamp + 1
                        }

                ( Nothing, Just first ) ->
                    Just { trail = Trail.start first, panel = panel, width = Ui.Editor.Beside, layout = Unified, hunk = 0, picked = Nothing, tree = Nothing, query = "", searches = 0, hits = Nothing, texts = Dict.empty, note = Nothing, letter = Nothing, stamp = 0 }

                ( Nothing, Nothing ) ->
                    Nothing
    in
    Maybe.map (fetched context) placed


update : Msg -> Context -> Model -> ( Maybe Model, List Protocol.Command )
update msg context model =
    let
        kept next =
            Tuple.mapFirst Just (fetched context next)

        went panel next =
            { model | trail = Trail.go next model.trail, hunk = 0, picked = Nothing, stamp = model.stamp + 1, panel = panel }

        hidden =
            case context.device of
                Phone ->
                    Nothing

                Desk ->
                    model.panel

        hunks =
            Maybe.withDefault [] (Maybe.map (\change -> Unified.hunks change.before change.after) (changeOf context.changes (Trail.now model.trail)))

        walked =
            listed context.review context.changes

        nextAfter change =
            List.head (List.filter (\other -> other /= change) (undecided context.changes))

        openAt line =
            case Trail.now model.trail of
                DiffOf found ->
                    kept (went model.panel (FileAt { path = found.path, line = line }))

                FileAt _ ->
                    ( Just model, [] )

        written act =
            Maybe.withDefault ( Just model, [] )
                (Maybe.andThen
                    (\note ->
                        if String.isEmpty (String.trim note.text) || note.sending == Ui.Editor.Handed then
                            Nothing

                        else
                            Just (act note)
                    )
                    model.note
                )

        quoted note =
            let
                ( at, side ) =
                    case note.line of
                        Protocol.OldLine old ->
                            ( old.line, .before )

                        Protocol.NewLine new ->
                            ( new.line, .after )

                line =
                    Maybe.withDefault ""
                        (Maybe.andThen (\change -> List.head (List.drop (at - 1) (String.lines (side change)))) (List.head (List.filter (\change -> change.file == note.path) (pulled context.changes))))
            in
            note.path ++ ":" ++ String.fromInt at ++ "\n> " ++ line ++ "\n\n" ++ String.trim note.text

        firstChanged hunk =
            List.head
                (List.filterMap
                    (\line ->
                        case line of
                            Unified.Came at _ ->
                                Just at

                            _ ->
                                Nothing
                    )
                    hunk.lines
                )
    in
    case msg of
        Railed panel ->
            kept
                { model
                    | panel =
                        if model.panel == Just panel then
                            Nothing

                        else
                            Just panel
                }

        Placing ->
            kept { model | panel = Just ChangesPanel }

        Hid ->
            ( Just { model | panel = Nothing }, [] )

        Widened ->
            ( Just
                { model
                    | width =
                        case model.width of
                            Ui.Editor.Beside ->
                                Ui.Editor.Full

                            Ui.Editor.Full ->
                                Ui.Editor.Beside
                }
            , []
            )

        Closed ->
            ( Nothing, [] )

        Escaped ->
            case ( model.letter, model.note ) of
                ( Just _, _ ) ->
                    ( Just { model | letter = Nothing }, [] )

                ( Nothing, Just _ ) ->
                    ( Just { model | note = Nothing }, [] )

                ( Nothing, Nothing ) ->
                    ( Maybe.map (\trail -> { model | trail = trail, hunk = 0, picked = Nothing, stamp = model.stamp + 1 }) (Trail.back model.trail), [] )

        Stepped direction ->
            ( Just { model | hunk = Trail.step direction (List.length hunks) model.hunk, picked = Nothing }, [] )

        Turned direction ->
            let
                next =
                    Maybe.withDefault 0
                        (Maybe.map (Trail.step direction (List.length walked))
                            (List.head
                                (List.filterMap
                                    (\( index, change ) ->
                                        if diffOf change == Trail.now model.trail then
                                            Just index

                                        else
                                            Nothing
                                    )
                                    (List.indexedMap Tuple.pair walked)
                                )
                            )
                        )
            in
            Maybe.withDefault ( Just model, [] )
                (Maybe.map (\change -> kept { model | trail = Trail.swap (diffOf change) model.trail, hunk = 0, picked = Nothing }) (List.head (List.drop next walked)))

        Went next ->
            kept (went hidden next)

        Swapped ->
            case Trail.now model.trail of
                DiffOf found ->
                    let
                        line =
                            Maybe.withDefault 1
                                (Maybe.withDefault (Maybe.andThen firstChanged (List.head (List.drop model.hunk hunks)))
                                    (Maybe.map (\picked -> Just picked.line) model.picked)
                                )
                    in
                    kept { model | trail = Trail.swap (FileAt { path = found.path, line = line }) model.trail, stamp = model.stamp + 1 }

                FileAt at ->
                    Maybe.withDefault ( Just model, [] )
                        (Maybe.map
                            (\change ->
                                let
                                    within =
                                        List.filterMap
                                            (\( index, hunk ) ->
                                                if hunk.new <= at.line && at.line < hunk.new + max 1 hunk.newCount then
                                                    Just index

                                                else
                                                    Nothing
                                            )
                                            (List.indexedMap Tuple.pair (Unified.hunks change.before change.after))
                                in
                                ( Just { model | trail = Trail.swap (diffOf change) model.trail, hunk = Maybe.withDefault 0 (List.head within), picked = Nothing }, [] )
                            )
                            (changeOf context.changes (FileAt at))
                        )

        PickedRow picked ->
            ( Just { model | picked = Just picked }, [] )

        OpenedAt line ->
            openAt line

        OpenedPicked ->
            Maybe.withDefault ( Just model, [] )
                (Maybe.map openAt
                    (Maybe.withDefault (Maybe.andThen firstChanged (List.head (List.drop model.hunk hunks)))
                        (Maybe.map (\picked -> Just picked.line) model.picked)
                    )
                )

        Laid layout ->
            ( Just { model | layout = layout }, [] )

        Searched query ->
            if String.isEmpty (String.trim query) then
                ( Just { model | query = query, hits = Nothing }, [] )

            else
                case context.reach of
                    Served ->
                        ( Just { model | query = query, hits = Just Asked, searches = model.searches + 1 }
                        , [ checkoutCall ("surface:search:" ++ String.fromInt (model.searches + 1)) "chat_search" [ ( "query", Encode.string query ), ( "limit", Encode.int 200 ) ] context ]
                        )

                    Unserved _ ->
                        ( Just { model | query = query }, [] )

        Ruled change ruling ->
            ( Just
                (if diffOf change == Trail.now model.trail then
                    Maybe.withDefault model (Maybe.map (\next -> { model | trail = Trail.swap (diffOf next) model.trail, hunk = 0, picked = Nothing }) (nextAfter change))

                 else
                    model
                )
            , [ Protocol.DiffFileRule { diff = change.diff, file = change.file, ruling = ruling } ]
            )

        RuledAll ruling ->
            ( Just model, List.map (\change -> Protocol.DiffFileRule { diff = change.diff, file = change.file, ruling = ruling }) (List.reverse (undecided context.changes)) )

        Chose choice ->
            ( Just model, [ Protocol.ChatEditsChoose { session = context.session, choice = choice } ] )

        Commented at ->
            ( Just { model | note = Just { path = at.path, line = at.line, remark = Nothing, text = "", sending = Ui.Editor.Writing } }, [] )

        CommentedPicked ->
            case ( Trail.now model.trail, context.pull ) of
                ( DiffOf found, Just _ ) ->
                    ( Just
                        (Maybe.withDefault model
                            (Maybe.map (\at -> { model | note = Just { path = found.path, line = at, remark = Nothing, text = "", sending = Ui.Editor.Writing } })
                                (Maybe.withDefault (Maybe.andThen (Maybe.map (\line -> Protocol.NewLine { line = line }) << firstChanged) (List.head (List.drop model.hunk hunks))) (Maybe.map .at model.picked))
                            )
                        )
                    , []
                    )

                _ ->
                    ( Just model, [] )

        Noted text ->
            ( Just { model | note = Maybe.map (\note -> { note | text = text }) model.note }, [] )

        Unnoted ->
            ( Just { model | note = Nothing }, [] )

        AskedAgent ->
            written
                (\note ->
                    ( Just { model | note = Nothing }
                    , [ Protocol.ChatSay { text = quoted note, session = Just context.session, attachments = Nothing, delivery = context.delivery, addressed = Nothing, groomWith = Nothing } ]
                    )
                )

        Added ->
            written
                (\note ->
                    ( Just { model | note = Just { note | sending = Ui.Editor.Handed } }
                    , [ Protocol.ReviewRemark { session = context.session, remark = note.remark, path = note.path, line = note.line, text = String.trim note.text } ]
                    )
                )

        Edited remark ->
            ( Just { model | note = Just { path = remark.path, line = remark.line, remark = Just remark.remark, text = remark.text, sending = Ui.Editor.Writing } }, [] )

        Dropped remark ->
            ( Just model, [ Protocol.ReviewDrop { session = context.session, remark = remark } ] )

        Composed review ->
            ( Just { model | letter = Just { answer = review.answer, words = review.words, sending = Ui.Editor.Writing } }, [] )

        Answering answer ->
            ( Just { model | letter = Maybe.map (\letter -> { letter | answer = answer }) model.letter }, [] )

        Worded words ->
            ( Just { model | letter = Maybe.map (\letter -> { letter | words = words }) model.letter }, [] )

        Postponed ->
            ( Just { model | letter = Nothing }, [] )

        Delivered ->
            Maybe.withDefault ( Just model, [] )
                (Maybe.andThen
                    (\letter ->
                        case letter.sending of
                            Ui.Editor.Writing ->
                                Just
                                    ( Just { model | letter = Just { letter | sending = Ui.Editor.Handed } }
                                    , [ Protocol.ReviewSend { session = context.session, answer = letter.answer, words = String.trim letter.words } ]
                                    )

                            Ui.Editor.Handed ->
                                Nothing
                    )
                    model.letter
                )


answered : String -> Result String Decode.Value -> Model -> Model
answered call result model =
    let
        read decoder =
            case result of
                Ok value ->
                    Result.withDefault (Unanswered "The answer could not be read.") (Result.map Answered (Decode.decodeValue decoder value))

                Err why ->
                    Unanswered why
    in
    if call == "surface:tree" then
        { model | tree = Just (read Protocol.chatTreeDecoder) }

    else if String.startsWith "surface:read:" call then
        { model | texts = Dict.insert (String.dropLeft 13 call) (read (Decode.map .text Protocol.chatFileDecoder)) model.texts }

    else if call == "surface:search:" ++ String.fromInt model.searches then
        { model | hits = Just (read (Decode.map .hits Protocol.chatHitsDecoder)) }

    else
        model


view : Context -> Model -> Html Msg
view context model =
    let
        now =
            Trail.now model.trail

        current =
            changeOf context.changes now

        open_ =
            undecided context.changes

        accepted =
            List.filter (\change -> change.standing == Protocol.ChangeAccepted) context.changes

        discarded =
            List.filter (\change -> change.standing == Protocol.ChangeDiscarded) context.changes

        split path =
            case List.reverse (String.split "/" path) of
                name :: dirs ->
                    ( name
                    , if List.isEmpty dirs then
                        ""

                      else
                        String.join "/" (List.reverse dirs) ++ "/"
                    )

                [] ->
                    ( path, "" )

        acts change =
            case ( change.standing, context.review ) of
                ( Protocol.ChangeUndecided, Protocol.EditsTrustedChat ) ->
                    Ui.Editor.Discarding (Ruled change Protocol.FileDiscard)

                ( Protocol.ChangeUndecided, Protocol.EditsTrustedAll ) ->
                    Ui.Editor.Discarding (Ruled change Protocol.FileDiscard)

                ( Protocol.ChangeUndecided, _ ) ->
                    Ui.Editor.Deciding { accept = Ruled change Protocol.FileAccept, discard = Ruled change Protocol.FileDiscard }

                _ ->
                    Ui.Editor.Decided

        statusLetter change =
            case change.status of
                Protocol.ChangeAdded ->
                    "A"

                Protocol.ChangeModified ->
                    "M"

                Protocol.ChangeDeleted ->
                    "D"

        maybeIf : (a -> Bool) -> Maybe a -> Maybe a
        maybeIf fits found =
            Maybe.andThen
                (\each ->
                    if fits each then
                        Just each

                    else
                        Nothing
                )
                found

        lookedIf found =
            if found then
                Looked

            else
                Unlooked

        own =
            List.filter (\change -> change.standing /= Protocol.ChangePulled) context.changes

        editable remark =
            case remark.standing of
                Protocol.RemarkUnsent ->
                    Ui.Editor.Unsent { edit = Edited remark, remove = Dropped remark.remark }

                Protocol.RemarkSent ->
                    Ui.Editor.Sent

        remarkOn on remark =
            Ui.Editor.remark
                { by =
                    case remark.by of
                        Protocol.RemarkByPerson ->
                            "You"

                        Protocol.RemarkByModel by ->
                            by.name ++ " suggests"
                , on = on
                , text = remark.text
                , standing = editable remark
                }

        numberOf line =
            case line of
                Protocol.OldLine old ->
                    old.line

                Protocol.NewLine new ->
                    new.line

        noteBox note =
            Ui.Editor.commentBox { text = note.text, sending = note.sending, onInput = Noted, onCancel = Unnoted, onAsk = AskedAgent, onAdd = Added }

        summed files =
            List.foldl
                (\change total ->
                    let
                        counted =
                            Unified.counts change.before change.after
                    in
                    { added = total.added + counted.added, removed = total.removed + counted.removed }
                )
                { added = 0, removed = 0 }
                files

        pullBar review =
            let
                sum =
                    summed review.files
            in
            Ui.Editor.pullReview
                { files = List.length review.files + review.more
                , added = sum.added
                , removed = sum.removed
                , base = review.pull.base
                , bar =
                    case ( review.standing, unsent review ) of
                        ( Protocol.ReviewSent sent, [] ) ->
                            Ui.Editor.Delivered
                                { sent = List.length review.remarks
                                , said =
                                    case sent.answer of
                                        Protocol.ReviewComment ->
                                            "Only a comment"

                                        Protocol.ReviewApprove ->
                                            "Approved"

                                        Protocol.ReviewChanges ->
                                            "You asked for changes"
                                , link = sent.url
                                }

                        ( _, waiting ) ->
                            Ui.Editor.Draft { unsent = List.length waiting, onSend = Composed review }
                }

        reviewBar =
            let
                bar files done offered =
                    let
                        sum =
                            summed files
                    in
                    Ui.Editor.review { files = List.length files, added = sum.added, removed = sum.removed, base = context.base, done = done, acts = offered }

                trustedBar scope =
                    bar (listed context.review own) ("trusted " ++ scope) (Ui.Editor.Trusting (Chose Protocol.EditsReviewEach))
            in
            case context.review of
                Protocol.EditsTrustedChat ->
                    trustedBar "for this chat"

                Protocol.EditsTrustedAll ->
                    trustedBar "in all chats"

                _ ->
                    bar
                        (if List.isEmpty (open_ ++ accepted) then
                            uncommitted context.changes

                         else
                            open_
                        )
                        (String.join " · "
                            (List.filterMap identity
                                [ if List.isEmpty accepted then
                                    Nothing

                                  else
                                    Just (String.fromInt (List.length accepted) ++ " accepted")
                                , if List.isEmpty discarded then
                                    Nothing

                                  else
                                    Just (String.fromInt (List.length discarded) ++ " discarded")
                                ]
                            )
                        )
                        (if List.isEmpty open_ then
                            Ui.Editor.Ruled

                         else
                            Ui.Editor.Ruling { accept = RuledAll Protocol.FileAccept, discard = RuledAll Protocol.FileDiscard }
                        )

        toggle =
            Maybe.map
                (\_ ->
                    Ui.Editor.seg
                        { label = "File or diff, ⌘D"
                        , options =
                            case now of
                                FileAt _ ->
                                    [ { label = "File", looking = Looked, onPress = Went now }, { label = "Diff", looking = Unlooked, onPress = Swapped } ]

                                DiffOf _ ->
                                    [ { label = "File", looking = Unlooked, onPress = Swapped }, { label = "Diff", looking = Looked, onPress = Went now } ]
                        }
                )
                current

        changeRow change =
            let
                ( name, dir ) =
                    split change.file

                counted =
                    Unified.counts change.before change.after
            in
            Ui.Editor.change
                { path = change.file
                , status = statusLetter change
                , statusLabel =
                    case change.status of
                        Protocol.ChangeAdded ->
                            "Added"

                        Protocol.ChangeModified ->
                            "Modified"

                        Protocol.ChangeDeleted ->
                            "Deleted"
                , name = name
                , dir = dir
                , added = counted.added
                , removed = counted.removed
                , comments =
                    case change.standing of
                        Protocol.ChangePulled ->
                            List.length (List.filter (\remark -> remark.path == change.file) (Maybe.withDefault [] (Maybe.map .remarks context.pull)))

                        _ ->
                            0
                , looking = lookedIf (diffOf change == now)
                , onOpen = Went (diffOf change)
                , acts =
                    case ( context.device, change.standing ) of
                        ( Phone, Protocol.ChangeUndecided ) ->
                            Ui.Editor.Elsewhere

                        ( _, Protocol.ChangeUncommitted ) ->
                            Ui.Editor.Elsewhere

                        ( _, Protocol.ChangePulled ) ->
                            Ui.Editor.Elsewhere

                        _ ->
                            acts change
                }

        side panel =
            case panel of
                FilesPanel ->
                    Ui.Editor.panel
                        { title = "Files"
                        , onHide = Hid
                        , sub = []
                        , body =
                            case ( context.reach, model.tree ) of
                                ( Unserved why, _ ) ->
                                    [ Ui.Editor.note why ]

                                ( Served, Just (Answered tree) ) ->
                                    List.map
                                        (\entry ->
                                            case entry.kind of
                                                Protocol.TreeFolder ->
                                                    Ui.Editor.treeFolder { name = entry.name, depth = entry.depth }

                                                Protocol.TreeFile ->
                                                    Ui.Editor.treeFile
                                                        { path = entry.path
                                                        , name = entry.name
                                                        , depth = entry.depth
                                                        , mark = Maybe.map statusLetter (List.head (List.filter (\change -> change.file == entry.path) (pulled context.changes ++ open_ ++ accepted)))
                                                        , looking =
                                                            lookedIf
                                                                (case now of
                                                                    FileAt at ->
                                                                        at.path == entry.path

                                                                    DiffOf found ->
                                                                        found.path == entry.path
                                                                )
                                                        , onOpen = Went (FileAt { path = entry.path, line = 1 })
                                                        }
                                        )
                                        tree.entries
                                        ++ (if tree.more > 0 then
                                                [ Ui.Editor.note (String.fromInt tree.more ++ " more files are not listed. Search finds them.") ]

                                            else
                                                []
                                           )

                                ( Served, Just (Unanswered why) ) ->
                                    [ Ui.Editor.note ("The files could not be listed: " ++ why) ]

                                ( Served, _ ) ->
                                    [ Ui.Editor.note "Listing the files…" ]
                        }

                SearchPanel ->
                    let
                        where_ =
                            context.place.project ++ " · " ++ context.place.branch
                    in
                    Ui.Editor.panel
                        { title = "Search"
                        , onHide = Hid
                        , sub =
                            [ Ui.Editor.search { value = model.query, label = "Search in " ++ where_, onInput = Searched }
                            , Ui.Editor.sub
                                { lead = Nothing
                                , text =
                                    case ( context.reach, model.hits ) of
                                        ( Unserved why, _ ) ->
                                            why

                                        ( Served, Nothing ) ->
                                            "Searches every file of " ++ where_ ++ "."

                                        ( Served, Just Asked ) ->
                                            "Searching…"

                                        ( Served, Just (Unanswered why) ) ->
                                            "The search did not answer: " ++ why

                                        ( Served, Just (Answered []) ) ->
                                            "No results in " ++ where_

                                        ( Served, Just (Answered [ _ ]) ) ->
                                            "1 result in " ++ where_

                                        ( Served, Just (Answered found) ) ->
                                            String.fromInt (List.length found) ++ " results in " ++ where_
                                }
                            ]
                        , body =
                            case model.hits of
                                Just (Answered found) ->
                                    List.concatMap
                                        (\path ->
                                            let
                                                inFile =
                                                    List.filter (\each -> each.file == path) found

                                                ( name, dir ) =
                                                    split path
                                            in
                                            Ui.Editor.hitFile { name = name, dir = dir, count = List.length inFile }
                                                :: List.map (\each -> Ui.Editor.hit { line = each.line, text = each.snippet, query = model.query, onOpen = Went (FileAt { path = each.file, line = each.line }) }) inFile
                                        )
                                        (List.foldr
                                            (\each paths ->
                                                if List.member each.file paths then
                                                    paths

                                                else
                                                    each.file :: paths
                                            )
                                            []
                                            found
                                        )

                                _ ->
                                    []
                        }

                ChangesPanel ->
                    let
                        reviewed =
                            (if List.isEmpty open_ && not (List.isEmpty (uncommitted context.changes)) then
                                []

                             else if List.isEmpty open_ then
                                [ Ui.Editor.note
                                    (if List.isEmpty own then
                                        "No changes against " ++ context.base ++ " yet."

                                     else
                                        "Nothing left to decide."
                                    )
                                ]

                             else
                                List.map changeRow open_
                            )
                                ++ (if List.isEmpty accepted then
                                        []

                                    else
                                        Ui.Editor.group ("Accepted · " ++ String.fromInt (List.length accepted)) :: List.map changeRow accepted
                                   )
                                ++ (case uncommitted context.changes of
                                        [] ->
                                            []

                                        rest ->
                                            Ui.Editor.group ("Not committed · " ++ String.fromInt (List.length rest)) :: List.map changeRow rest
                                   )

                        trusted =
                            case listed context.review own of
                                [] ->
                                    [ Ui.Editor.note ("No changes against " ++ context.base ++ " yet.") ]

                                kept ->
                                    List.map changeRow kept

                        its =
                            case context.review of
                                Protocol.EditsTrustedChat ->
                                    trusted

                                Protocol.EditsTrustedAll ->
                                    trusted

                                _ ->
                                    reviewed

                        ofPull review =
                            List.map changeRow review.files
                                ++ (if review.more > 0 then
                                        [ Ui.Editor.note (String.fromInt review.more ++ " more files are not listed. Read them on GitHub.") ]

                                    else
                                        []
                                   )
                                ++ (case List.filter (\remark -> not (List.any (\change -> change.file == remark.path) review.files)) review.remarks of
                                        [] ->
                                            []

                                        lost ->
                                            Ui.Editor.group "On files not in the pull request now" :: List.map (\remark -> remarkOn (Just (remark.path ++ ":" ++ String.fromInt (numberOf remark.line))) remark) lost
                                   )
                                ++ (case own of
                                        [] ->
                                            []

                                        _ ->
                                            Ui.Editor.group "Changed in this chat" :: its
                                   )
                    in
                    Ui.Editor.panel
                        { title = "Changes"
                        , onHide = Hid
                        , sub =
                            Maybe.withDefault
                                (Ui.Editor.sub
                                { lead = Just context.title
                                , text =
                                    " · against "
                                        ++ context.base
                                        ++ (case context.review of
                                                Protocol.EditsTrustedChat ->
                                                    " · trusted"

                                                Protocol.EditsTrustedAll ->
                                                    " · trusted in all chats"

                                                _ ->
                                                    ""
                                           )
                                })
                                (Maybe.map (\review -> Ui.Editor.sub { lead = Just ("#" ++ String.fromInt review.pull.number ++ " " ++ review.pull.title), text = " · by " ++ review.pull.author }) context.pull)
                                :: (case ( context.review, List.filter (\change -> change.standing /= Protocol.ChangeUncommitted) own ) of
                                        ( Protocol.EditsAsked, _ :: _ ) ->
                                            [ Ui.Editor.trust { review = Chose Protocol.EditsReviewEach, trustChat = Chose Protocol.EditsTrustChat, trustAll = Chose Protocol.EditsTrustAll } ]

                                        _ ->
                                            []
                                   )
                                ++ (case context.device of
                                        Phone ->
                                            Maybe.withDefault [] (Maybe.map (\review -> [ pullBar review ]) context.pull)
                                                ++ (if List.isEmpty own then
                                                        []

                                                    else
                                                        [ reviewBar ]
                                                   )

                                        Desk ->
                                            []
                                   )
                        , body = Maybe.withDefault its (Maybe.map ofPull context.pull)
                        }

        ( fileName, fileDir ) =
            case now of
                DiffOf found ->
                    split found.path

                FileAt at ->
                    split at.path

        escHint =
            Maybe.withDefault "Esc back to chat"
                (Maybe.map
                    (\before ->
                        case Trail.now before of
                            DiffOf found ->
                                "Esc back to " ++ Tuple.first (split found.path) ++ " diff"

                            FileAt at ->
                                "Esc back to " ++ Tuple.first (split at.path) ++ ":" ++ String.fromInt at.line
                    )
                    (Trail.back model.trail)
                )

        body =
            case ( now, current ) of
                ( DiffOf found, Just change ) ->
                    let
                        lookingAt key =
                            lookedIf (Maybe.map .key model.picked == Just key)

                        newLine line =
                            case line of
                                Unified.Same _ at _ ->
                                    Just at

                                Unified.Came at _ ->
                                    Just at

                                Unified.Gone _ _ ->
                                    Nothing

                        spots line =
                            case line of
                                Unified.Same old new _ ->
                                    [ Protocol.NewLine { line = new }, Protocol.OldLine { line = old } ]

                                Unified.Gone old _ ->
                                    [ Protocol.OldLine { line = old } ]

                                Unified.Came new _ ->
                                    [ Protocol.NewLine { line = new } ]

                        reviewing =
                            case change.standing of
                                Protocol.ChangePulled ->
                                    context.pull

                                _ ->
                                    Nothing

                        remarks =
                            List.filter (\remark -> remark.path == found.path && Just remark.remark /= Maybe.andThen .remark model.note) (Maybe.withDefault [] (Maybe.map .remarks reviewing))

                        note =
                            Maybe.andThen (\_ -> maybeIf (\written -> written.path == found.path) model.note) reviewing

                        commentOn line =
                            Maybe.andThen (\_ -> Maybe.map (\at -> Commented { path = found.path, line = at }) (List.head (spots line))) reviewing

                        said lines =
                            let
                                at =
                                    List.concatMap spots lines
                            in
                            List.map (remarkOn Nothing) (List.filter (\remark -> List.member remark.line at) remarks)
                                ++ Maybe.withDefault [] (Maybe.map (List.singleton << noteBox) (maybeIf (\written -> List.member written.line at) note))

                        elsewhere =
                            let
                                drawn =
                                    List.concatMap (\hunk -> List.concatMap spots hunk.lines) (Unified.hunks change.before change.after)

                                unseen each =
                                    not (List.member each.line drawn)
                            in
                            List.map (\remark -> remarkOn (Just ("Line " ++ String.fromInt (numberOf remark.line))) remark) (List.filter unseen remarks)
                                ++ Maybe.withDefault [] (Maybe.map (List.singleton << noteBox) (maybeIf unseen note))

                        target hunk index =
                            Maybe.withDefault (hunk.new + max 0 (hunk.newCount - 1)) (List.head (List.filterMap newLine (List.drop index hunk.lines)))

                        cellOf hunkIndex hunk ( index, line ) half =
                            let
                                key =
                                    String.fromInt hunkIndex ++ ":" ++ String.fromInt index

                                at =
                                    target hunk index

                                made number kind text =
                                    { number = number, kind = kind, text = text, looking = lookingAt key, onPick = PickedRow { key = key, line = at, at = List.head (spots line) }, onOpen = OpenedAt at, onComment = commentOn line }
                            in
                            case ( line, half ) of
                                ( Unified.Same old _ text, Before ) ->
                                    made old Ui.Editor.Kept text

                                ( Unified.Same _ new text, After ) ->
                                    made new Ui.Editor.Kept text

                                ( Unified.Gone old text, _ ) ->
                                    made old Ui.Editor.Removed text

                                ( Unified.Came new text, _ ) ->
                                    made new Ui.Editor.Added text

                        unifiedRows hunkIndex hunk =
                            List.concat <| List.indexedMap
                                (\index line ->
                                    let
                                        key =
                                            String.fromInt hunkIndex ++ ":" ++ String.fromInt index

                                        ( old, new, ( kind, text ) ) =
                                            case line of
                                                Unified.Same a b words ->
                                                    ( Just a, Just b, ( Ui.Editor.Kept, words ) )

                                                Unified.Gone a words ->
                                                    ( Just a, Nothing, ( Ui.Editor.Removed, words ) )

                                                Unified.Came b words ->
                                                    ( Nothing, Just b, ( Ui.Editor.Added, words ) )
                                    in
                                    Ui.Editor.diffLine
                                        { old = old
                                        , new = new
                                        , kind = kind
                                        , text = text
                                        , looking = lookingAt key
                                        , onPick = PickedRow { key = key, line = target hunk index, at = List.head (spots line) }
                                        , onOpen = OpenedAt (target hunk index)
                                        , onComment = commentOn line
                                        }
                                        :: said [ line ]
                                )
                                hunk.lines

                        splitRows hunkIndex hunk =
                            let
                                paired rows built =
                                    case rows of
                                        [] ->
                                            List.reverse built

                                        (( _, Unified.Same _ _ _ ) as kept) :: rest ->
                                            paired rest (( [ Tuple.second kept ], { left = Just (cellOf hunkIndex hunk kept Before), right = Just (cellOf hunkIndex hunk kept After) } ) :: built)

                                        _ ->
                                            let
                                                run =
                                                    changedRun rows

                                                gone =
                                                    List.filterMap
                                                        (\( index, line ) ->
                                                            case line of
                                                                Unified.Gone _ _ ->
                                                                    Just ( line, cellOf hunkIndex hunk ( index, line ) Before )

                                                                _ ->
                                                                    Nothing
                                                        )
                                                        run

                                                came =
                                                    List.filterMap
                                                        (\( index, line ) ->
                                                            case line of
                                                                Unified.Came _ _ ->
                                                                    Just ( line, cellOf hunkIndex hunk ( index, line ) After )

                                                                _ ->
                                                                    Nothing
                                                        )
                                                        run

                                                height =
                                                    max (List.length gone) (List.length came)

                                                padded cells =
                                                    List.map Just cells ++ List.repeat (height - List.length cells) Nothing
                                            in
                                            paired (List.drop (List.length run) rows) (List.reverse (List.map2 (\left right -> ( List.filterMap (Maybe.map Tuple.first) [ left, right ], { left = Maybe.map Tuple.second left, right = Maybe.map Tuple.second right } )) (padded gone) (padded came)) ++ built)

                                changedRun rows =
                                    case rows of
                                        ( _, Unified.Same _ _ _ ) :: _ ->
                                            []

                                        first :: rest ->
                                            first :: changedRun rest

                                        [] ->
                                            []
                            in
                            List.concatMap (\( lines, row ) -> Ui.Editor.splitRow row :: said lines) (paired (List.indexedMap Tuple.pair hunk.lines) [])
                    in
                    (case context.device of
                        Desk ->
                            [ Maybe.withDefault reviewBar (Maybe.map pullBar reviewing) ]

                        Phone ->
                            []
                    )
                        ++ [ Ui.Editor.diff
                                { label = "Diff of " ++ found.path
                                , rows =
                                    elsewhere ++ List.concat
                                        (List.indexedMap
                                            (\index hunk ->
                                                Ui.Editor.hunkHead
                                                    { text = "@@ −" ++ String.fromInt hunk.old ++ "," ++ String.fromInt hunk.oldCount ++ " +" ++ String.fromInt hunk.new ++ "," ++ String.fromInt hunk.newCount ++ " @@"
                                                    , context =
                                                        List.head
                                                            (List.filter
                                                                (\line -> List.any (\opening -> String.startsWith opening line) [ "let ", "and ", "module ", "type ", "WITH ", "-- " ])
                                                                (List.reverse
                                                                    (List.take
                                                                        (hunk.new
                                                                            - 1
                                                                            + Tuple.first
                                                                                (List.foldl
                                                                                    (\line ( count, leading ) ->
                                                                                        case ( line, leading ) of
                                                                                            ( Unified.Same _ _ _, Lead ) ->
                                                                                                ( count + 1, Lead )

                                                                                            _ ->
                                                                                                ( count, Past )
                                                                                    )
                                                                                    ( 0, Lead )
                                                                                    hunk.lines
                                                                                )
                                                                        )
                                                                        (String.lines change.after)
                                                                    )
                                                                )
                                                            )
                                                    , looking = lookedIf (index == model.hunk)
                                                    }
                                                    :: (case ( model.layout, context.device ) of
                                                            ( Split, Desk ) ->
                                                                splitRows index hunk

                                                            _ ->
                                                                unifiedRows index hunk
                                                       )
                                            )
                                            (Unified.hunks change.before change.after)
                                        )
                                }
                           , Ui.Editor.hints (List.filterMap identity [ Just "j k hunks", Just "← → files", Just "↵ open file at this line", Just "⌘D file", Maybe.map (\_ -> "c comment") reviewing, Just escHint ])
                           ]

                ( DiffOf found, Nothing ) ->
                    [ Ui.Editor.empty { title = "No change to " ++ found.path, text = "The agent's change to this file is no longer listed. Changes lists what is left." } ]

                ( FileAt at, _ ) ->
                    case ( Maybe.withDefault (Dict.get at.path model.texts) (Maybe.map (\change -> Just (Answered change.after)) current), context.reach ) of
                        ( Just (Answered words), _ ) ->
                            [ Ui.Editor.fileView { path = at.path, text = words, version = Maybe.withDefault "disk" (Maybe.map (\change -> Protocol.diffIdToString change.diff) current), line = at.line, stamp = model.stamp }
                            , Ui.Editor.hints (List.filterMap identity [ Maybe.map (\_ -> "⌘D diff") current, Just escHint ])
                            ]

                        ( Just (Unanswered why), _ ) ->
                            [ Ui.Editor.empty { title = at.path ++ " could not be read", text = why } ]

                        ( _, Unserved why ) ->
                            [ Ui.Editor.empty { title = at.path, text = why } ]

                        ( _, Served ) ->
                            [ Ui.Editor.empty { title = at.path, text = "Reading the file…" } ]

        keys =
            Decode.map3
                (\key chord target -> { key = key, chord = chord, focus = target })
                (Decode.field "key" Decode.string)
                (Decode.map3
                    (\meta control shift ->
                        case ( meta || control, shift ) of
                            ( True, True ) ->
                                CommandedShifted

                            ( True, False ) ->
                                Commanded

                            ( False, _ ) ->
                                Alone
                    )
                    (Decode.field "metaKey" Decode.bool)
                    (Decode.field "ctrlKey" Decode.bool)
                    (Decode.field "shiftKey" Decode.bool)
                )
                (Decode.map2
                    (\tag typing ->
                        if tag == "INPUT" || tag == "TEXTAREA" || typing then
                            InField

                        else
                            OnSurface
                    )
                    (Decode.oneOf [ Decode.at [ "target", "tagName" ] Decode.string, Decode.succeed "" ])
                    (Decode.oneOf [ Decode.at [ "target", "isContentEditable" ] Decode.bool, Decode.succeed False ])
                )
                |> Decode.andThen
                    (\pressed ->
                        case ( String.toLower pressed.key, pressed.chord, ( Maybe.withDefault pressed.focus (Maybe.map (\_ -> InField) model.letter), now ) ) of
                            ( "escape", _, _ ) ->
                                Decode.succeed ( Escaped, True )

                            ( "enter", Commanded, ( InField, _ ) ) ->
                                case ( model.letter, model.note ) of
                                    ( Just _, _ ) ->
                                        Decode.succeed ( Delivered, True )

                                    ( Nothing, Just _ ) ->
                                        Decode.succeed ( Added, True )

                                    ( Nothing, Nothing ) ->
                                        Decode.fail "nothing is written"

                            ( "d", Commanded, _ ) ->
                                Decode.succeed ( Swapped, True )

                            ( "e", CommandedShifted, _ ) ->
                                Decode.succeed ( Railed FilesPanel, True )

                            ( "f", CommandedShifted, _ ) ->
                                Decode.succeed ( Railed SearchPanel, True )

                            ( "g", CommandedShifted, _ ) ->
                                Decode.succeed ( Railed ChangesPanel, True )

                            ( "j", Alone, ( OnSurface, DiffOf _ ) ) ->
                                Decode.succeed ( Stepped Trail.Down, True )

                            ( "k", Alone, ( OnSurface, DiffOf _ ) ) ->
                                Decode.succeed ( Stepped Trail.Up, True )

                            ( "c", Alone, ( OnSurface, DiffOf _ ) ) ->
                                case Maybe.map .standing current of
                                    Just Protocol.ChangePulled ->
                                        Decode.succeed ( CommentedPicked, True )

                                    _ ->
                                        Decode.fail "nothing to comment on"

                            ( "arrowright", Alone, ( OnSurface, DiffOf _ ) ) ->
                                Decode.succeed ( Turned Trail.Down, True )

                            ( "arrowleft", Alone, ( OnSurface, DiffOf _ ) ) ->
                                Decode.succeed ( Turned Trail.Up, True )

                            ( "enter", Alone, ( OnSurface, DiffOf _ ) ) ->
                                Decode.succeed ( OpenedPicked, True )

                            _ ->
                                Decode.fail "not the surface's key"
                    )

        railItem panel label keyName glyph count =
            { label = label, keys = keyName, glyph = glyph, looking = lookedIf (model.panel == Just panel), badge = count, onPress = Railed panel }

        desk screen =
            case context.device of
                Desk ->
                    screen

                Phone ->
                    Nothing
    in
    Ui.Editor.surface
        { width = model.width
        , keys = keys
        , head =
            Ui.Editor.head
                { place = Just context.place
                , onPlace = Placing
                , toggle =
                    case context.device of
                        Phone ->
                            toggle

                        Desk ->
                            Nothing
                , full = desk (Just { width = model.width, onPress = Widened })
                , onClose = Just Closed
                }
        , rail =
            Ui.Editor.rail
                [ railItem FilesPanel "Files" "⌘⇧E" "folder/20" Nothing
                , railItem SearchPanel "Search" "⌘⇧F" "search/20" Nothing
                , railItem ChangesPanel
                    "Changes"
                    "⌘⇧G"
                    "branch/20"
                    (case ( List.length (Maybe.withDefault [] (Maybe.map unsent context.pull)), List.length open_ ) of
                        ( 0, 0 ) ->
                            Nothing

                        ( 0, count ) ->
                            Just { count = count, said = "to decide" }

                        ( count, 0 ) ->
                            Just { count = count, said = "not sent yet" }

                        ( comments, files ) ->
                            Just { count = comments + files, said = "to look at" }
                    )
                ]
        , side = Maybe.map side model.panel
        , main =
            List.filterMap identity
                [ desk
                    (Just
                        (Ui.Editor.tabs
                            [ { name = fileName
                              , kind =
                                    case now of
                                        DiffOf _ ->
                                            Just "Diff"

                                        FileAt _ ->
                                            Nothing
                              , looking = Looked
                              , onPick = Went now
                              , onClose = Escaped
                              }
                            ]
                        )
                    )
                , Just
                    (Ui.Editor.fileBar
                        { dir = fileDir
                        , name = fileName
                        , counts = desk (Maybe.map (\change -> Unified.counts change.before change.after) current)
                        , layout =
                            case now of
                                DiffOf _ ->
                                    desk
                                        (Just
                                            (Ui.Editor.seg
                                                { label = "Diff layout"
                                                , options =
                                                    [ { label = "Unified", looking = lookedIf (model.layout == Unified), onPress = Laid Unified }
                                                    , { label = "Split", looking = lookedIf (model.layout == Split), onPress = Laid Split }
                                                    ]
                                                }
                                            )
                                        )

                                FileAt _ ->
                                    Nothing
                        , toggle = desk toggle
                        , acts =
                            case ( context.device, current ) of
                                ( Phone, Just change ) ->
                                    acts change

                                _ ->
                                    Ui.Editor.Decided
                        }
                    )
                ]
                ++ body
        , over =
            Maybe.map2
                (\review letter ->
                    Ui.Editor.sendReview
                                { number = review.pull.number
                                , author = review.pull.author
                                , unsent = List.length (unsent review)
                                , answers = List.map (\( answer, label ) -> { label = label, looking = lookedIf (letter.answer == answer), onPress = Answering answer }) [ ( Protocol.ReviewComment, "Only comment" ), ( Protocol.ReviewApprove, "Approve" ), ( Protocol.ReviewChanges, "Ask for changes" ) ]
                                , words = letter.words
                                , sending = letter.sending
                                , onWords = Worded
                                , onLater = Postponed
                                , onSend = Delivered
                                }
                )
                context.pull
                model.letter
        }
