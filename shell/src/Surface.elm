module Surface exposing (Context, Device(..), Model, Msg, Opening(..), Reach(..), answered, open, shown, update, view, width)

{-| The editor surface a chat opens beside it (board H4): Edited X opens X's diff, Read X opens X, Changed N files opens Changes with the first file's diff. A rail holds Files and Search (the checkout the chat works in, read by the core of the chat's project, whichever project the window is on) and Changes (what the chat's agents changed, accepted or discarded here, all at once or file by file). The trail of views is `Trail`: Esc walks back one view, and the first view's step back is the chat.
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


{-| The diff row picked by a click: its place in the diff and the file line it opens.
-}
type alias Picked =
    { key : String, line : Int }


{-| The views and panels shown, the diff's layout, the hunk j and k stand on, the picked row, what the checkout's tree, the latest search (by its number) and the files read answered, and the stamp that scrolls the file to its line.
-}
type alias Model =
    { trail : Trail, panel : Maybe Panel, width : Ui.Editor.Width, layout : Layout, hunk : Int, picked : Maybe Picked, tree : Maybe (Answer Protocol.ChatTree), query : String, searches : Int, hits : Maybe (Answer (List Protocol.ChatHit)), texts : Dict String (Answer String), stamp : Int }


{-| What the chat asks the surface to show: an edited file's diff, a file read, or the chat's changes.
-}
type Opening
    = ToDiff { diff : String, path : String }
    | ToFile { path : String, line : Int }
    | ToChanges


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


{-| What the surface is drawn for: the chat, its changes and whether they are looked at file by file or trusted, its place, its title and base branch, the screen, and whether it has a checkout to read.
-}
type alias Context =
    { session : Protocol.SessionRef, changes : List Protocol.ChatChange, review : Protocol.EditsReview, place : Ui.Editor.Place, title : String, base : String, device : Device, reach : Reach }


{-| What the person did on the surface: a rail item, the place switcher (it shows the place's changes), hid the panel, Full width, closed it, Esc, j or k, ← or →, opened a view, File | Diff, picked a diff row, opened the file at a line or at the picked row, the diff's layout, searched, ruled a file or every file still open, or chose to review the chat's edits or trust them.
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


listed : Protocol.EditsReview -> List Protocol.ChatChange -> List Protocol.ChatChange
listed review changes =
    case review of
        Protocol.EditsTrustedChat ->
            List.filter (\change -> change.standing /= Protocol.ChangeDiscarded) changes

        Protocol.EditsTrustedAll ->
            List.filter (\change -> change.standing /= Protocol.ChangeDiscarded) changes

        _ ->
            undecided changes ++ List.filter (\change -> change.standing == Protocol.ChangeAccepted) changes ++ uncommitted changes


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
                    Just { trail = Trail.start first, panel = panel, width = Ui.Editor.Beside, layout = Unified, hunk = 0, picked = Nothing, tree = Nothing, query = "", searches = 0, hits = Nothing, texts = Dict.empty, stamp = 0 }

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

        lookedIf found =
            if found then
                Looked

            else
                Unlooked

        reviewBar =
            let
                bar files done offered =
                    let
                        sum =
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
                    in
                    Ui.Editor.review { files = List.length files, added = sum.added, removed = sum.removed, base = context.base, done = done, acts = offered }

                trustedBar scope =
                    bar (listed context.review context.changes) ("trusted " ++ scope) (Ui.Editor.Trusting (Chose Protocol.EditsReviewEach))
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
                , looking = lookedIf (diffOf change == now)
                , onOpen = Went (diffOf change)
                , acts =
                    case ( context.device, change.standing ) of
                        ( Phone, Protocol.ChangeUndecided ) ->
                            Ui.Editor.Elsewhere

                        ( _, Protocol.ChangeUncommitted ) ->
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
                                                        , mark = Maybe.map statusLetter (List.head (List.filter (\change -> change.file == entry.path) (open_ ++ accepted)))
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
                                    (if List.isEmpty context.changes then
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
                            case listed context.review context.changes of
                                [] ->
                                    [ Ui.Editor.note ("No changes against " ++ context.base ++ " yet.") ]

                                kept ->
                                    List.map changeRow kept
                    in
                    Ui.Editor.panel
                        { title = "Changes"
                        , onHide = Hid
                        , sub =
                            Ui.Editor.sub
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
                                }
                                :: (case ( context.review, List.filter (\change -> change.standing /= Protocol.ChangeUncommitted) context.changes ) of
                                        ( Protocol.EditsAsked, _ :: _ ) ->
                                            [ Ui.Editor.trust { review = Chose Protocol.EditsReviewEach, trustChat = Chose Protocol.EditsTrustChat, trustAll = Chose Protocol.EditsTrustAll } ]

                                        _ ->
                                            []
                                   )
                                ++ (case ( context.device, context.changes ) of
                                        ( Phone, _ :: _ ) ->
                                            [ reviewBar ]

                                        _ ->
                                            []
                                   )
                        , body =
                            case context.review of
                                Protocol.EditsTrustedChat ->
                                    trusted

                                Protocol.EditsTrustedAll ->
                                    trusted

                                _ ->
                                    reviewed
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

                        target hunk index =
                            Maybe.withDefault (hunk.new + max 0 (hunk.newCount - 1)) (List.head (List.filterMap newLine (List.drop index hunk.lines)))

                        cellOf hunkIndex hunk ( index, line ) side =
                            let
                                key =
                                    String.fromInt hunkIndex ++ ":" ++ String.fromInt index

                                at =
                                    target hunk index

                                made number kind text =
                                    { number = number, kind = kind, text = text, looking = lookingAt key, onPick = PickedRow { key = key, line = at }, onOpen = OpenedAt at }
                            in
                            case ( line, side ) of
                                ( Unified.Same old _ text, Before ) ->
                                    made old Ui.Editor.Kept text

                                ( Unified.Same _ new text, After ) ->
                                    made new Ui.Editor.Kept text

                                ( Unified.Gone old text, _ ) ->
                                    made old Ui.Editor.Removed text

                                ( Unified.Came new text, _ ) ->
                                    made new Ui.Editor.Added text

                        unifiedRows hunkIndex hunk =
                            List.indexedMap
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
                                        , onPick = PickedRow { key = key, line = target hunk index }
                                        , onOpen = OpenedAt (target hunk index)
                                        }
                                )
                                hunk.lines

                        splitRows hunkIndex hunk =
                            let
                                paired rows built =
                                    case rows of
                                        [] ->
                                            List.reverse built

                                        (( _, Unified.Same _ _ _ ) as kept) :: rest ->
                                            paired rest ({ left = Just (cellOf hunkIndex hunk kept Before), right = Just (cellOf hunkIndex hunk kept After) } :: built)

                                        _ ->
                                            let
                                                run =
                                                    changedRun rows

                                                gone =
                                                    List.filterMap
                                                        (\( index, line ) ->
                                                            case line of
                                                                Unified.Gone _ _ ->
                                                                    Just (cellOf hunkIndex hunk ( index, line ) Before)

                                                                _ ->
                                                                    Nothing
                                                        )
                                                        run

                                                came =
                                                    List.filterMap
                                                        (\( index, line ) ->
                                                            case line of
                                                                Unified.Came _ _ ->
                                                                    Just (cellOf hunkIndex hunk ( index, line ) After)

                                                                _ ->
                                                                    Nothing
                                                        )
                                                        run

                                                height =
                                                    max (List.length gone) (List.length came)

                                                padded cells =
                                                    List.map Just cells ++ List.repeat (height - List.length cells) Nothing
                                            in
                                            paired (List.drop (List.length run) rows) (List.reverse (List.map2 (\left right -> { left = left, right = right }) (padded gone) (padded came)) ++ built)

                                changedRun rows =
                                    case rows of
                                        ( _, Unified.Same _ _ _ ) :: _ ->
                                            []

                                        first :: rest ->
                                            first :: changedRun rest

                                        [] ->
                                            []
                            in
                            List.map Ui.Editor.splitRow (paired (List.indexedMap Tuple.pair hunk.lines) [])
                    in
                    (case context.device of
                        Desk ->
                            [ reviewBar ]

                        Phone ->
                            []
                    )
                        ++ [ Ui.Editor.diff
                                { label = "Diff of " ++ found.path
                                , rows =
                                    List.concat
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
                           , Ui.Editor.hints [ "j k hunks", "← → files", "↵ open file at this line", "⌘D file", escHint ]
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
                (\key chord focus -> { key = key, chord = chord, focus = focus })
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
                    (\tag editable ->
                        if tag == "INPUT" || tag == "TEXTAREA" || editable then
                            InField

                        else
                            OnSurface
                    )
                    (Decode.oneOf [ Decode.at [ "target", "tagName" ] Decode.string, Decode.succeed "" ])
                    (Decode.oneOf [ Decode.at [ "target", "isContentEditable" ] Decode.bool, Decode.succeed False ])
                )
                |> Decode.andThen
                    (\pressed ->
                        case ( String.toLower pressed.key, pressed.chord, ( pressed.focus, now ) ) of
                            ( "escape", _, _ ) ->
                                Decode.succeed ( Escaped, True )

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

        desk shown =
            case context.device of
                Desk ->
                    shown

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
                    (if List.isEmpty open_ then
                        Nothing

                     else
                        Just (List.length open_)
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
        }
