port module Main exposing (main)

import Agents
import Board exposing (Board, Diff, Hosted, Pending(..), Shown(..))
import Browser
import Browser.Dom
import Browser.Events
import Code
import Debugging
import Dict exposing (Dict)
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Html.Lazy
import Json.Decode as Decode
import Json.Encode as Encode
import Palette
import Pin
import Portal exposing (Edits(..), File(..), Portal)
import Protocol exposing (Command(..), ConsentId, DecisionId, DiffId, Grant(..), Inbound(..), Reply(..), Side(..), WidgetId, widgetIdToString)
import Queue
import Task
import Widget exposing (Access(..), Direction(..), Tone(..), Widget(..))


port inbound : (Decode.Value -> msg) -> Sub msg


port outbound : Encode.Value -> Cmd msg


port reconnect : () -> Cmd msg


type Connection
    = Connecting
    | Live
    | Lost


type Overlay
    = Bare
    | Reviewing Int
    | Searching Palette.Model
    | Viewing Portal


{-| What fills the screen under the header: the agents board, the widgets, the code editor or a screen widget.
-}
type Place
    = OnBoard
    | OnWidgets
    | OnCode
    | OnScreen WidgetId


{-| A hosted widget as drawn: a node on the canvas, or a page of its own when its root is a screen.
-}
type Hosting
    = Card Hosted
    | Page { id : WidgetId, title : String }


{-| Whether a widget card came near the viewport and draws its widget.
-}
type Sight
    = Unseen
    | Seen


type Socket
    = Opened
    | Dropped
    | Received Inbound
    | Garbled String


type Hotkey
    = Next
    | Previous
    | AcceptCurrent
    | ReturnCurrent
    | Leave
    | Summon String
    | OpenCurrentFile
    | StartEditing
    | Invoke Action


{-| Whether a key came with Shift held.
-}
type Shift
    = Shifted
    | Unshifted


{-| What a command of the palette does.
-}
type Action
    = Navigate Place
    | Order Code.Order
    | Arranged Code.Grouping
    | Changes Code.Against
    | DiffLayout
    | Blame
    | Problems
    | Terminal
    | Debug Debugging.Move
    | Prefix String
    | InFiles Field
    | Reopen


{-| Which field of the find-in-files screen a command focuses.
-}
type Field
    = FindField
    | ReplaceField


type Focus
    = InField
    | Elsewhere


{-| Whether a key came with Command (or Control) held.
-}
type Chord
    = Plain
    | Command


{-| How a toast reads: news, a caution about what the person did, or a failure.
-}
type Severity
    = News
    | Caution
    | Fault


{-| A toast notification, numbered so a closed one is dropped by its number.
-}
type alias Toast =
    { number : Int, severity : Severity, text : String }


type alias Model =
    { board : Board
    , draft : String
    , note : String
    , overlay : Overlay
    , place : Place
    , connection : Connection
    , toasts : List Toast
    , told : Int
    , revealed : List WidgetId
    , embedding : List WidgetId
    , pins : Pin.Pins
    , code : Code.Model
    , folds : Dict String Widget.Fold
    , catalog : Decode.Value
    , tools : List Palette.Tool
    , recent : List String
    , arguments : Dict String Decode.Value
    , closed : List String
    , focusing : Maybe { id : String, frames : Int }
    }


type Msg
    = FromSocket Socket
    | Drafted String
    | Submitted
    | OpenQueue Int
    | CloseQueue
    | Browse Int
    | Accept DiffId
    | Return DiffId
    | Answer DecisionId String
    | Consent ConsentId Grant
    | Resolve DiffId Side
    | Noted String
    | Pressing Hotkey
    | Focused
    | Paletted Palette.Msg
    | Peek String
    | Saved String
    | Changed
    | External
    | Interacted WidgetId (List Encode.Value) (Maybe String)
    | Go Place
    | Revealed WidgetId
    | ShowStaged
    | FromBoard Agents.Event
    | Dismissed Int
    | Pinned Pin.Msg
    | Followed { screen : String, file : Maybe String }
    | FromCode Code.Msg
    | OpenFile String (Maybe Int) (Maybe Int)
    | Folded String Widget.Fold
    | ShowProblems
    | Refocus


main : Program () Model Msg
main =
    let
        observed before ( after, command ) =
            let
                open =
                    Code.openPaths after.code

                closed =
                    List.filter (\path -> not (List.member path open)) (Code.openPaths before.code)

                active =
                    Code.activePath after.code
            in
            if active == Code.activePath before.code && List.isEmpty closed then
                ( after, command )

            else
                ( { after
                    | closed = List.take 20 (closed ++ List.filter (\path -> not (List.member path open || List.member path closed)) after.closed)
                    , recent =
                        Maybe.withDefault after.recent
                            (Maybe.map (\path -> List.take 30 (("file:" ++ path) :: List.filter (\known -> known /= "file:" ++ path) after.recent)) active)
                  }
                , Cmd.batch [ command, send (EditorFocused { path = active }) ]
                )
    in
    Browser.element
        { init =
            \_ ->
                ( { board = Board.empty
                  , draft = ""
                  , note = ""
                  , overlay = Bare
                  , place = OnBoard
                  , connection = Connecting
                  , toasts = []
                  , told = 0
                  , revealed = []
                  , embedding = []
                  , pins = Pin.empty
                  , code = Code.empty
                  , folds = Dict.empty
                  , catalog = Encode.list identity []
                  , tools = []
                  , recent = []
                  , arguments = Dict.empty
                  , closed = []
                  , focusing = Nothing
                  }
                , Cmd.none
                )
        , update = \msg model -> observed model (update msg model)
        , view = view
        , subscriptions = subscriptions
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        FromSocket Opened ->
            ( { model | connection = Live }
            , Cmd.batch
                [ send (LogSince { seq = model.board.last })
                , send (SourceWatch { sources = [ "integrations", Debugging.stateSource, Debugging.breakpointsSource ] })
                , send (EditorFocused { path = Code.activePath model.code })
                ]
            )

        FromSocket (Received (Replied (SourceChanged changed))) ->
            if changed.source == "integrations" then
                ( { model
                    | catalog = changed.value
                    , tools =
                        case model.overlay of
                            Searching _ ->
                                Palette.catalog changed.value

                            _ ->
                                model.tools
                  }
                , Cmd.none
                )

            else if changed.source == Debugging.stateSource then
                let
                    ( code, commands ) =
                        Code.paused (Debugging.state changed.value) model.code
                in
                ( { model | code = code }, Cmd.batch (List.map send commands) )

            else if changed.source == Debugging.breakpointsSource then
                ( { model | code = Code.placed (Debugging.breakpoints changed.value) model.code }, Cmd.none )

            else
                ( model, Cmd.none )

        FromSocket (Received (Replied (AutoViewed viewed))) ->
            if String.startsWith "consent:" viewed.call then
                ( { model | arguments = Dict.insert viewed.call viewed.tree model.arguments }, Cmd.none )

            else
                ( { model | pins = Pin.drawn viewed.call viewed.tree model.pins }, Cmd.none )

        FromSocket Dropped ->
            ( { model | connection = Lost }, reconnect () )

        FromSocket (Received (Logged event)) ->
            ( { model
                | board = Board.apply event model.board
                , embedding =
                    case event.body of
                        Protocol.WidgetTree drawn ->
                            if String.contains "[\"Embed\"," (Encode.encode 0 drawn.tree) then
                                drawn.widget :: List.filter (\widget -> widget /= drawn.widget) model.embedding

                            else
                                List.filter (\widget -> widget /= drawn.widget) model.embedding

                        _ ->
                            model.embedding
              }
            , case event.body of
                Protocol.ConsentAsked asked ->
                    case asked.call of
                        Protocol.IntegrationCall call ->
                            send (AutoView { call = "consent:" ++ Protocol.consentIdToString asked.consent, value = call.arguments })

                        Protocol.TeagentQuestion _ ->
                            Cmd.none

                _ ->
                    Cmd.none
            )

        FromSocket (Received (Replied (Problem reply))) ->
            let
                unopened =
                    case reply.problem of
                        Protocol.FileMissing p ->
                            Just p.path

                        Protocol.FileBinary p ->
                            Just p.path

                        Protocol.FileTooLarge p ->
                            Just p.path

                        Protocol.PathOutside p ->
                            Just p.path

                        _ ->
                            Nothing

                code =
                    Maybe.withDefault model.code (Maybe.map (\path -> Code.unopenable path (problemText reply.problem) model.code) unopened)

                pins =
                    case reply.problem of
                        Protocol.ViewFailed failed ->
                            Pin.undrawn failed.call model.pins

                        _ ->
                            model.pins
            in
            Tuple.mapFirst (\next -> { next | code = code, pins = pins }) <|
            case model.overlay of
                Viewing portal ->
                    case portal.file of
                        Loading ->
                            ( notice (severity reply.problem) (problemText reply.problem)
                                { model
                                    | overlay =
                                        Viewing
                                            { portal
                                                | file =
                                                    Missing
                                                        { reason = problemText reply.problem
                                                        , staged =
                                                            List.head
                                                                (List.filterMap
                                                                    (\hunk ->
                                                                        if hunk.file == portal.path then
                                                                            Just hunk.after

                                                                        else
                                                                            Nothing
                                                                    )
                                                                    (List.concatMap .hunks (Dict.values model.board.diffs))
                                                                )
                                                        }
                                            }
                                }
                            , Cmd.none
                            )

                        _ ->
                            ( notice (severity reply.problem) (problemText reply.problem) model, Cmd.none )

                _ ->
                    ( notice (severity reply.problem) (problemText reply.problem) model, Cmd.none )

        FromSocket (Received (Replied (Info reply))) ->
            ( notice News (infoText reply.info) model, Cmd.none )

        FromSocket (Received (Replied (ToolAnswered answered))) ->
            case Code.answered answered.call answered.result model.code of
                Just code ->
                    ( { model | code = code }, Cmd.none )

                Nothing ->
                    case Maybe.andThen (Palette.answered (paletteContext model) answered.call answered.result) (searching model) of
                        Just ( palette, outcome ) ->
                            paletted outcome { model | overlay = Searching palette }

                        Nothing ->
                            Maybe.withDefault ( model, Cmd.none )
                                (Maybe.map (\( pins, command ) -> ( { model | pins = pins }, send command ))
                                    (Pin.answered answered.call answered.result model.pins)
                                )

        FromSocket (Received (Replied (EditorOpen opening))) ->
            case opening.changes of
                Nothing ->
                    update (OpenFile opening.path opening.line opening.column) model

                Just baseline ->
                    let
                        ( code, commands ) =
                            case baseline of
                                Protocol.Head ->
                                    Code.openChanges opening.path Code.Head model.code

                                Protocol.Index ->
                                    Code.openChanges opening.path Code.Index model.code

                                Protocol.Commit commit ->
                                    Code.openCommit opening.path commit.hash model.code
                    in
                    ( { model | code = code, place = OnCode }, Cmd.batch (List.map send commands) )

        OpenFile path line column ->
            let
                ( code, commands ) =
                    Code.open
                        (if String.startsWith "./" path then
                            String.dropLeft 2 path

                         else
                            path
                        )
                        (Maybe.map (\at -> { line = at, column = Maybe.withDefault 1 column }) line)
                        model.code
            in
            ( { model | code = code, place = OnCode }, Cmd.batch (List.map send commands) )

        FromSocket (Received (Replied (PersonAdmitted _))) ->
            ( model, Cmd.none )

        FromSocket (Received (Replied (InviteMinted _))) ->
            ( model, Cmd.none )

        FromSocket (Received (Replied (ToolRefused refused))) ->
            case ( Code.refused refused.call refused.problem model.code, refused.problem ) of
                ( Just code, Protocol.VersionConflict _ ) ->
                    ( { model | code = code }, Cmd.none )

                ( Just code, _ ) ->
                    ( notice (severity refused.problem) (problemText refused.problem) { model | code = code }, Cmd.none )

                ( Nothing, _ ) ->
                    ( notice (severity refused.problem)
                        (problemText refused.problem)
                        { model
                            | overlay = Maybe.withDefault model.overlay (Maybe.map Searching (Maybe.andThen (Palette.refused refused.call) (searching model)))
                            , pins = Maybe.withDefault model.pins (Pin.refused refused.call model.pins)
                        }
                    , Cmd.none
                    )

        FromSocket (Received (Replied (FileListed listed))) ->
            Maybe.withDefault ( model, Cmd.none )
                (Maybe.map
                    (\palette ->
                        let
                            ( next, outcome ) =
                                Palette.listed (paletteContext model) listed.query listed.paths palette
                        in
                        paletted outcome { model | overlay = Searching next }
                    )
                    (searching model)
                )

        FromSocket (Received (Replied (FileOpened opened))) ->
            Tuple.mapFirst (\next -> { next | code = Code.opened opened model.code }) <|
            case model.overlay of
                Viewing portal ->
                    if portal.path == opened.path then
                        ( { model | overlay = Viewing { portal | file = Loaded { text = opened.text, version = opened.version }, edits = Clean } }
                        , Cmd.none
                        )

                    else
                        ( model, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        FromSocket (Garbled reason) ->
            ( notice Fault ("Could not read a frame from the core: " ++ reason) model, Cmd.none )

        Drafted text ->
            ( { model | draft = text }, Cmd.none )

        Submitted ->
            if String.isEmpty (String.trim model.draft) then
                ( model, Cmd.none )

            else
                case Pin.asked (String.trim model.draft) model.pins of
                    Just ( pins, command ) ->
                        ( { model | draft = "", pins = pins }, send command )

                    Nothing ->
                        ( { model | draft = "" }, send (InputSubmit { text = String.trim model.draft }) )

        Pinned pinning ->
            let
                ( pins, command ) =
                    Pin.update pinning model.pins
            in
            ( { model | pins = pins }, Maybe.withDefault Cmd.none (Maybe.map send command) )

        OpenQueue position ->
            ( { model | overlay = Reviewing position, note = "" }, Cmd.none )

        CloseQueue ->
            ( { model | overlay = Bare }, Cmd.none )

        Browse delta ->
            ( browse delta model, Cmd.none )

        Accept diff ->
            ( model, send (DiffAccept { diff = diff }) )

        Return diff ->
            if String.isEmpty (String.trim model.note) then
                ( notice Caution "To return a diff, write the agent a note first." model, focusNote )

            else
                ( { model | note = "" }, send (DiffReturn { diff = diff, note = String.trim model.note }) )

        Answer decision choice ->
            ( model, send (DecisionAnswer { decision = decision, choice = choice }) )

        Consent consent grant ->
            ( model
            , send
                (ConsentAnswer
                    { consent = consent
                    , grant =
                        case grant of
                            Once ->
                                "once"

                            Always ->
                                "always"

                            Deny ->
                                "deny"
                    }
                )
            )

        Resolve diff side ->
            ( model
            , send
                (MergeResolve
                    { diff = diff
                    , side =
                        case side of
                            Theirs ->
                                "theirs"

                            Ours ->
                                "ours"
                    }
                )
            )

        Noted text ->
            ( { model | note = text }, Cmd.none )

        Pressing Next ->
            ( browse 1 model, Cmd.none )

        Pressing Previous ->
            ( browse -1 model, Cmd.none )

        Pressing AcceptCurrent ->
            ( model, Maybe.withDefault Cmd.none (Maybe.map (\diff -> send (DiffAccept { diff = diff })) (currentDiff model)) )

        Pressing ReturnCurrent ->
            ( model, Maybe.withDefault Cmd.none (Maybe.map (\_ -> focusNote) (currentDiff model)) )

        Pressing Leave ->
            case model.overlay of
                Viewing portal ->
                    case ( portal.access, portal.edits ) of
                        ( Writable, Dirty ) ->
                            ( { model | overlay = Viewing { portal | edits = Warned } }, Cmd.none )

                        _ ->
                            ( { model | overlay = Bare }, Cmd.none )

                _ ->
                    ( { model | overlay = Bare }, Cmd.none )

        Pressing (Summon prefix) ->
            summoned prefix model

        Pressing (Invoke action) ->
            perform action model

        Pressing OpenCurrentFile ->
            case Maybe.andThen (\diff -> List.head diff.hunks) (currentReview model) of
                Just hunk ->
                    update (Peek hunk.file) model

                Nothing ->
                    ( model, Cmd.none )

        Pressing StartEditing ->
            case model.overlay of
                Viewing portal ->
                    ( { model | overlay = Viewing { portal | access = Writable } }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        Focused ->
            ( model, Cmd.none )

        Paletted message ->
            Maybe.withDefault ( model, Cmd.none )
                (Maybe.map
                    (\palette ->
                        let
                            ( next, outcome ) =
                                Palette.update (paletteContext model) message palette
                        in
                        paletted outcome { model | overlay = Searching next }
                    )
                    (searching model)
                )

        ShowProblems ->
            perform Problems model

        Refocus ->
            Maybe.withDefault ( model, Cmd.none )
                (Maybe.map
                    (\focusing ->
                        ( { model
                            | focusing =
                                if focusing.frames > 1 then
                                    Just { focusing | frames = focusing.frames - 1 }

                                else
                                    Nothing
                          }
                        , focus focusing.id
                        )
                    )
                    model.focusing
                )

        Peek path ->
            ( { model | overlay = Viewing { path = path, file = Loading, access = ReadOnly, edits = Clean } }
            , send (FileOpen { path = path })
            )

        FromCode coding ->
            let
                ( code, effect ) =
                    Code.update coding model.code
            in
            case effect of
                Code.Commands commands ->
                    ( { model | code = code }, Cmd.batch (List.map send commands) )

                Code.FindSymbols ->
                    summoned "#" { model | code = code }

                Code.FindFiles folder ->
                    summoned folder { model | code = code }

        Folded key fold ->
            ( { model | folds = Dict.insert key fold model.folds }, Cmd.none )

        Saved text ->
            case model.overlay of
                Viewing portal ->
                    case portal.file of
                        Loaded file ->
                            ( { model | overlay = Viewing { portal | edits = Clean } }
                            , send (FileSave { path = portal.path, base = file.version, text = text })
                            )

                        _ ->
                            ( model, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        Changed ->
            case model.overlay of
                Viewing portal ->
                    ( { model | overlay = Viewing { portal | edits = Dirty } }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        External ->
            case model.overlay of
                Viewing portal ->
                    ( model, send (FileExternal { path = portal.path }) )

                _ ->
                    ( model, Cmd.none )

        Interacted widget path text ->
            ( model, send (Protocol.WidgetEvent { widget = widget, path = Encode.list identity path, text = text }) )

        Go place ->
            ( { model | place = place }, Cmd.none )

        Revealed widget ->
            ( { model | revealed = widget :: List.filter (\seen -> seen /= widget) model.revealed }, Cmd.none )

        ShowStaged ->
            case model.overlay of
                Viewing portal ->
                    case portal.file of
                        Missing missing ->
                            ( { model | overlay = Viewing { portal | file = Maybe.withDefault portal.file (Maybe.map Staged missing.staged), access = ReadOnly } }, Cmd.none )

                        _ ->
                            ( model, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        FromBoard (Agents.Answered decision choice) ->
            update (Answer decision choice) model

        FromBoard (Agents.Reviewed position) ->
            update (OpenQueue position) model

        FromBoard (Agents.Accepted diff) ->
            update (Accept diff) model

        FromBoard (Agents.Consented consent grant) ->
            update (Consent consent grant) model

        FromBoard (Agents.StoppedGoal goal) ->
            ( model, send (GoalStop { goal = goal }) )

        FromBoard (Agents.StoppedAgent agent) ->
            ( model, send (AgentStop { agent = agent }) )

        Dismissed number ->
            ( { model | toasts = List.filter (\toast -> toast.number /= number) model.toasts }, Cmd.none )

        Followed followed ->
            let
                moved =
                    { model
                        | place =
                            if followed.screen == "widgets" then
                                OnWidgets

                            else if followed.screen == "code" then
                                OnCode

                            else if String.startsWith "widget:" followed.screen then
                                OnScreen (Protocol.WidgetId (String.dropLeft 7 followed.screen))

                            else
                                OnBoard
                    }
            in
            case ( followed.file, model.overlay, moved.place ) of
                ( Just path, _, OnCode ) ->
                    if Code.activePath model.code == Just path then
                        ( moved, Cmd.none )

                    else
                        let
                            ( code, commands ) =
                                Code.open path Nothing moved.code
                        in
                        ( { moved | code = code }, Cmd.batch (List.map send commands) )

                ( Just path, Viewing portal, _ ) ->
                    if portal.path == path then
                        ( moved, Cmd.none )

                    else
                        update (Peek path) moved

                ( Just path, _, _ ) ->
                    update (Peek path) moved

                ( Nothing, Viewing portal, _ ) ->
                    if portal.edits == Clean then
                        ( { moved | overlay = Bare }, Cmd.none )

                    else
                        ( moved, Cmd.none )

                ( Nothing, _, _ ) ->
                    ( moved, Cmd.none )


searching : Model -> Maybe Palette.Model
searching model =
    case model.overlay of
        Searching palette ->
            Just palette

        _ ->
            Nothing


summoned : String -> Model -> ( Model, Cmd Msg )
summoned prefix model =
    let
        ( palette, commands ) =
            Palette.start prefix
    in
    ( { model | overlay = Searching palette, tools = Palette.catalog model.catalog }, Cmd.batch (focus "file-search" :: List.map send commands) )


paletted : Palette.Outcome Action -> Model -> ( Model, Cmd Msg )
paletted outcome model =
    let
        remembered =
            { model
                | recent =
                    Maybe.withDefault model.recent
                        (Maybe.map (\key -> List.take 30 (key :: List.filter (\known -> known /= key) model.recent)) (Palette.memorable outcome))
            }
    in
    case outcome of
        Palette.Stay commands ->
            ( model, Cmd.batch (List.map send commands) )

        Palette.Dismiss ->
            ( { model | overlay = Bare }, Cmd.none )

        Palette.Act act ->
            perform act.action { remembered | overlay = Bare }

        Palette.Go target ->
            update (OpenFile target.path (Maybe.map .line target.at) (Maybe.map .column target.at)) { remembered | overlay = Bare }

        Palette.Call call ->
            let
                ( pins, command ) =
                    Pin.ran call model.pins
            in
            ( { remembered | overlay = Bare, pins = pins }, send command )


perform : Action -> Model -> ( Model, Cmd Msg )
perform action model =
    case action of
        Navigate place ->
            ( { model | place = place }, Cmd.none )

        Order order ->
            ( { model | code = Code.ordered order model.code, place = OnCode }, Cmd.none )

        Arranged grouping ->
            ( { model | code = Code.grouped grouping model.code, place = OnCode }, Cmd.none )

        Changes against ->
            case Code.activePath model.code of
                Just path ->
                    let
                        ( code, commands ) =
                            Code.openChanges path against model.code
                    in
                    ( { model | code = code, place = OnCode }, Cmd.batch (List.map send commands) )

                Nothing ->
                    ( notice Caution "Open a file first: its changes open beside it." model, Cmd.none )

        DiffLayout ->
            ( { model | code = Code.toggleLayout model.code, place = OnCode }, Cmd.none )

        Blame ->
            ( { model | code = Code.toggleBlame model.code }, Cmd.none )

        Problems ->
            ( { model | code = Code.showProblems model.code, place = OnCode }, Cmd.none )

        Terminal ->
            let
                terminals =
                    List.filterMap
                        (\screen ->
                            if String.contains "[\"Terminal\"," (Encode.encode 0 screen.tree) then
                                Just screen.id

                            else
                                Nothing
                        )
                        (screens model.board)
            in
            case ( terminals, model.place ) of
                ( first :: _, OnScreen current ) ->
                    if List.member current terminals then
                        ( { model | place = OnCode }, Cmd.none )

                    else
                        ( { model | place = OnScreen first }, Cmd.none )

                ( first :: _, _ ) ->
                    ( { model | place = OnScreen first }, Cmd.none )

                ( [], _ ) ->
                    ( notice Caution "No screen shows a terminal yet: add a widget with Widget.terminal, such as demo/widgets/72-Terminals.elm." model, Cmd.none )

        Debug move ->
            let
                ( code, commands ) =
                    Code.step move model.code
            in
            ( { model | code = code }, Cmd.batch (List.map send commands) )

        Prefix prefix ->
            summoned prefix model

        InFiles field ->
            case List.filter (\screen -> String.contains "[\"FindInFiles\"," (Encode.encode 0 screen.tree)) (screens model.board) of
                first :: _ ->
                    ( { model
                        | place = OnScreen first.id
                        , overlay = Bare
                        , focusing =
                            Just
                                { id =
                                    case field of
                                        FindField ->
                                            "find-in-files"

                                        ReplaceField ->
                                            "replace-in-files"
                                , frames = 12
                                }
                      }
                    , Cmd.none
                    )

                [] ->
                    ( notice Caution "No screen finds in files yet: add a widget with Widget.findInFiles, such as demo/widgets/24-Search.elm." model, Cmd.none )

        Reopen ->
            case model.closed of
                path :: rest ->
                    update (OpenFile path Nothing Nothing) { model | closed = rest }

                [] ->
                    ( notice Caution "No closed editor to reopen." model, Cmd.none )


{-| The widgets whose root is a screen, with their titles and trees.
-}
screens : Board -> List { id : WidgetId, title : String, tree : Encode.Value }
screens board =
    List.filterMap
        (\hosted ->
            case hosted.shown of
                Drawn tree ->
                    case Decode.decodeValue (Decode.map2 Tuple.pair (Decode.index 0 Decode.string) (Decode.index 1 (Decode.field "title" Decode.string))) tree of
                        Ok ( "Screen", title ) ->
                            Just { id = hosted.id, title = title, tree = tree }

                        _ ->
                            Nothing

                _ ->
                    Nothing
        )
        (Board.widgets board)


paletteContext : Model -> Palette.Context Action
paletteContext model =
    let
        command id name keys action =
            { id = id, name = name, keys = keys, action = action }

        stepping =
            [ command "debug-continue" "Debug: Continue" "F5" (Debug Debugging.Continue)
            , command "debug-step-over" "Debug: Step over" "F10" (Debug Debugging.StepOver)
            , command "debug-step-in" "Debug: Step into" "F11" (Debug Debugging.StepIn)
            , command "debug-step-out" "Debug: Step out" "⇧F11" (Debug Debugging.StepOut)
            , command "debug-pause" "Debug: Pause" "F6" (Debug Debugging.Pause)
            , command "debug-stop" "Debug: Stop" "⇧F5" (Debug Debugging.Stop)
            ]
    in
    { commands =
        [ command "files" "Go to file" "Space · ⌘P" (Prefix "")
        , command "outline" "Go to symbol in the file" "@" (Prefix "@")
        , command "symbols" "Go to symbol in the workspace" "⌘T · #" (Prefix "#")
        , command "line" "Go to line" ":" (Prefix ":")
        , command "save" "Save the file" "⌘S" (Order Code.Save)
        , command "format" "Format the document" "⇧⌥F" (Order Code.Format)
        , command "breakpoint" "Toggle a breakpoint on the current line" "F9" (Order Code.ToggleBreakpoint)
        , command "split-right" "Split the editor right" "⌘\\" (Arranged Code.SplitRight)
        , command "split-down" "Split the editor down" "" (Arranged Code.SplitDown)
        , command "group-1" "Focus the first editor group" "⌘1" (Arranged (Code.FocusGroup 1))
        , command "group-2" "Focus the second editor group" "⌘2" (Arranged (Code.FocusGroup 2))
        , command "group-3" "Focus the third editor group" "⌘3" (Arranged (Code.FocusGroup 3))
        , command "move-next" "Move the editor to the next group" "⌃⌘→" (Arranged Code.MoveToNext)
        , command "move-previous" "Move the editor to the previous group" "⌃⌘←" (Arranged Code.MoveToPrevious)
        , command "changes-head" "Open changes against HEAD" "" (Changes Code.Head)
        , command "changes-index" "Open changes against the index" "" (Changes Code.Index)
        , command "diff-layout" "Toggle the inline diff" "" DiffLayout
        , command "next-occurrence" "Add the next occurrence to the selection" "⌘D" (Order Code.NextOccurrence)
        , command "all-occurrences" "Select all occurrences" "⌘⇧L" (Order Code.AllOccurrences)
        , command "cursor-above" "Add a cursor above" "⌥⌘↑" (Order Code.CursorAbove)
        , command "cursor-below" "Add a cursor below" "⌥⌘↓" (Order Code.CursorBelow)
        , command "matching-bracket" "Go to the matching bracket" "⇧⌘\\" (Order Code.MatchingBracket)
        , command "fold-all" "Fold all" "⌘K ⌘0" (Order Code.FoldAll)
        , command "unfold-all" "Unfold all" "⌘K ⌘J" (Order Code.UnfoldAll)
        , command "type-definition" "Go to type definition" "" (Order Code.TypeDefinition)
        , command "implementation" "Go to implementations" "⌘F12" (Order Code.Implementation)
        , command "peek-definition" "Peek definition" "⌥F12" (Order Code.PeekDefinition)
        , command "peek-references" "Peek references" "⇧⌥F12" (Order Code.PeekReferences)
        , command "callers" "Show call hierarchy: callers" "⇧⌥H" (Order Code.ShowCallers)
        , command "callees" "Show call hierarchy: calls" "" (Order Code.ShowCallees)
        , command "supertypes" "Show type hierarchy: supertypes" "" (Order Code.ShowSupertypes)
        , command "subtypes" "Show type hierarchy: subtypes" "" (Order Code.ShowSubtypes)
        , command "inlay-hints" "Toggle inlay hints" "" (Order Code.InlayHints)
        , command "switch-file" "Switch between implementation and interface (.ml, .mli)" "⌥O" (Order Code.SwitchFile)
        , command "blame" "Toggle inline blame" "" Blame
        , command "problems" "Show problems" "" Problems
        , command "terminal" "Toggle the terminal" "" Terminal
        , command "find-in-files" "Find in files" "⌘⇧F" (InFiles FindField)
        , command "replace-in-files" "Replace in files" "" (InFiles ReplaceField)
        , command "reopen-editor" "Reopen closed editor" "⌘⇧T" Reopen
        , command "agents" "Show Agents" "" (Navigate OnBoard)
        , command "widgets" "Show Widgets" "" (Navigate OnWidgets)
        , command "code" "Show Code" "" (Navigate OnCode)
        ]
            ++ List.map (\screen -> command ("screen:" ++ widgetIdToString screen.id) ("Show " ++ screen.title) "" (Navigate (OnScreen screen.id))) (screens model.board)
            ++ stepping
    , tools = model.tools
    , outline = Code.outline model.code
    , active = Code.activePath model.code
    , recent = model.recent
    }


here : Model -> Place -> Encode.Value
here model current =
    let
        item =
            case model.overlay of
                Reviewing position ->
                    case List.head (List.drop (clamp 0 (max 0 (List.length (Board.queue model.board) - 1)) position) (Board.queue model.board)) of
                        Just (Board.Question decision) ->
                            Encode.string ("decision:" ++ Protocol.decisionIdToString decision.id)

                        Just (Board.Review diff) ->
                            Encode.string ("diff:" ++ Protocol.diffIdToString diff.id)

                        Just (Board.Permission consent) ->
                            Encode.string ("consent:" ++ Protocol.consentIdToString consent.id)

                        Just (Board.Clash conflict) ->
                            Encode.string ("conflict:" ++ Protocol.diffIdToString conflict.diff)

                        Nothing ->
                            Encode.null

                _ ->
                    Encode.null
    in
    Encode.object
        [ ( "screen"
          , Encode.string
                (case current of
                    OnBoard ->
                        "board"

                    OnWidgets ->
                        "widgets"

                    OnCode ->
                        "code"

                    OnScreen widget ->
                        "widget:" ++ widgetIdToString widget
                )
          )
        , ( "file"
          , case ( model.overlay, current ) of
                ( Viewing portal, _ ) ->
                    Encode.string portal.path

                ( _, OnCode ) ->
                    Maybe.withDefault Encode.null (Maybe.map Encode.string (Code.activePath model.code))

                _ ->
                    Encode.null
          )
        , ( "item", item )
        , ( "doing"
          , Encode.string
                (if String.isEmpty (String.trim model.note) then
                    "looking"

                 else
                    "answering"
                )
          )
        ]


notice : Severity -> String -> Model -> Model
notice severity text model =
    { model | toasts = List.take 3 ({ number = model.told, severity = severity, text = text } :: model.toasts), told = model.told + 1 }


severity : Protocol.Problem -> Severity
severity problem =
    case problem of
        Protocol.DiffSettled _ ->
            Caution

        Protocol.DecisionSettled _ ->
            Caution

        Protocol.NoChanges _ ->
            Caution

        Protocol.FileChanged _ ->
            Caution

        Protocol.VersionConflict _ ->
            Caution

        Protocol.DiffOutdated _ ->
            Caution

        Protocol.RouterNotConnected ->
            Caution

        Protocol.ModelNotConfigured _ ->
            Caution

        Protocol.WidgetExists _ ->
            Caution

        _ ->
            Fault


problemText : Protocol.Problem -> String
problemText problem =
    let
        widget id =
            "The widget " ++ widgetIdToString id
    in
    case problem of
        Protocol.CommandNotJson p ->
            "The core could not read the command as JSON: " ++ p.report

        Protocol.CommandUnreadable _ ->
            "The core did not understand the command."

        Protocol.RouterNotConnected ->
            "The router is not connected yet."

        Protocol.DiffNotFound _ ->
            "There is no such diff in the log."

        Protocol.DiffSettled _ ->
            "This diff is already settled."

        Protocol.DiffOutdated p ->
            "The file changed after the edit, the diff was not applied: " ++ p.path

        Protocol.DecisionNotFound _ ->
            "There is no such question in the log."

        Protocol.DecisionSettled _ ->
            "This question is already answered."

        Protocol.PathOutside p ->
            "The path is outside the project: " ++ p.path

        Protocol.FileMissing p ->
            "No such file: " ++ p.path

        Protocol.FileBinary p ->
            "A binary file, not opened: " ++ p.path

        Protocol.FileTooLarge p ->
            "The file is over 2 MB (" ++ String.fromInt p.size ++ " bytes), open it outside."

        Protocol.FileChanged _ ->
            "The file changed while you were editing it. Open it again."

        Protocol.NoChanges _ ->
            "No changes."

        Protocol.WidgetRejectedEvent p ->
            widget p.widget ++ " did not take the event: " ++ failureText p.failure

        Protocol.WidgetPathUnreadable p ->
            widget p.widget ++ " got an event path it cannot read."

        Protocol.WidgetNotRunning p ->
            widget p.widget ++ " is not running."

        Protocol.IntegrationUnknown p ->
            "No integration " ++ p.integration ++ "."

        Protocol.IntegrationUnavailable p ->
            p.integration ++ " is not connected."

        Protocol.IntegrationNeedsLogin p ->
            p.integration ++ " needs you to sign in: open Integrations and press Connect."

        Protocol.IntegrationNeedsSecrets p ->
            p.integration ++ " needs " ++ String.join ", " p.variables ++ ": set them in Integrations."

        Protocol.ToolFailed p ->
            p.integration ++ "." ++ p.tool ++ ": " ++ p.report

        Protocol.ModelNotConfigured _ ->
            "No model is set up for agents and widgets: see .teaide/model.json."

        Protocol.ModelFailed _ ->
            "The model did not answer."

        Protocol.ModelSentNoModule p ->
            "The model sent no module in " ++ String.fromInt p.attempts ++ " attempts. No widget was made."

        Protocol.WidgetUnanswered p ->
            widget p.widget ++ " was written, but the core did not answer in " ++ String.fromInt p.seconds ++ " s."

        Protocol.WidgetBuildFailed p ->
            widget p.widget ++ " did not build in " ++ String.fromInt p.attempts ++ " attempts, the error is on the canvas."

        Protocol.WidgetNameInvalid p ->
            "A widget name starts with a capital letter and has only letters, numbers and underscores: " ++ p.name

        Protocol.WidgetNameReserved p ->
            "The name " ++ p.name ++ " belongs to a library or an integration module."

        Protocol.WidgetExists p ->
            widget p.widget ++ " already exists."

        Protocol.WidgetUnwritable p ->
            widget p.widget ++ " could not be written to the widgets folder."

        Protocol.ToolUnknown p ->
            p.integration ++ " has no tool " ++ p.tool ++ "."

        Protocol.SourceUnknown p ->
            "The Bus has no source " ++ p.source ++ "."

        Protocol.WrongChannel p ->
            "The command " ++ p.kind ++ " goes over the collaboration feed, not this socket."

        Protocol.CommentEmpty ->
            "The comment is empty."

        Protocol.CommentTooLong p ->
            "The comment is too long (" ++ String.fromInt p.length ++ " bytes)."

        Protocol.ThreadNotFound _ ->
            "There is no such thread."

        Protocol.ThreadClosed _ ->
            "This thread is already resolved."

        Protocol.RoomInvalid p ->
            "Not a shared file: " ++ p.room

        Protocol.TargetInvalid p ->
            "Nothing to comment on at " ++ p.target

        Protocol.NameEmpty ->
            "The name is empty."

        Protocol.NameTooLong p ->
            "The name is too long: " ++ p.name

        Protocol.NameNotText p ->
            "The name has characters that cannot be shown: " ++ p.name

        Protocol.OwnerOnly ->
            "Only the owner of the session can do that."

        Protocol.VersionConflict p ->
            "The file changed on disk after you opened it: " ++ p.path

        Protocol.ViewFailed p ->
            "Auto could not draw the result, it shows as JSON: " ++ failureText p.failure

        Protocol.ConsentNotFound _ ->
            "There is no such consent request in the log."

        Protocol.ConsentSettled _ ->
            "This call is already allowed or denied."

        Protocol.ConflictNotFound _ ->
            "There is no such merge conflict in the log."

        Protocol.ConflictSettled _ ->
            "This merge conflict is already resolved."

        Protocol.GoalNotRunning _ ->
            "This goal is not running."

        Protocol.AgentNotRunning _ ->
            "This agent is not running."


infoText : Protocol.Info -> String
infoText info =
    case info of
        Protocol.EditStaged _ ->
            "The edit went to the decision queue as a diff."

        Protocol.OpenedExternally p ->
            "Opened in the external editor: " ++ p.path

        Protocol.WidgetRequested p ->
            "The model is writing a widget: " ++ p.model

        Protocol.WidgetRetrying p ->
            "The widget " ++ widgetIdToString p.widget ++ " did not build, the model is fixing it (attempt " ++ String.fromInt p.attempt ++ ")."

        Protocol.WidgetReady p ->
            "The widget " ++ widgetIdToString p.widget ++ " is ready (attempt " ++ String.fromInt p.attempt ++ ")."

        Protocol.GoalStarted _ ->
            "A goal was created."

        Protocol.WidgetCreated p ->
            "The widget " ++ widgetIdToString p.widget ++ " was created."


failureText : Protocol.WidgetFailure -> String
failureText failure =
    case failure of
        Protocol.CompileFailed p ->
            p.report

        Protocol.NameTaken ->
            "This module name is reserved."

        Protocol.BudgetExhausted ->
            "The widget ran out of its step budget and was stopped."

        Protocol.Crashed p ->
            "The widget crashed: " ++ p.report

        Protocol.InterpreterStuck p ->
            "The interpreter failed: " ++ p.report

        Protocol.Undeclared p ->
            "No declaration of " ++ p.moduleName ++ "." ++ p.name

        Protocol.Misshaped p ->
            p.report

        Protocol.TaskFailed ->
            "A task of the widget ended in an error."

        Protocol.CallsExhausted ->
            "The widget ran out of its call budget."

        Protocol.CallBlocked ->
            "The policy blocked a call of the widget."

        Protocol.HoleReached ->
            "The widget reached a hole in the program."

        Protocol.EndlessCommands ->
            "The widget keeps producing commands."

        Protocol.RestlessSubscriptions ->
            "The widget's subscriptions never settle."


send : Command -> Cmd Msg
send command =
    outbound (Protocol.encodeCommand command)


focusNote : Cmd Msg
focusNote =
    focus "return-note"


focus : String -> Cmd Msg
focus name =
    Task.attempt (\_ -> Focused) (Browser.Dom.focus name)


browse : Int -> Model -> Model
browse delta model =
    case model.overlay of
        Reviewing position ->
            { model | overlay = Reviewing (clamp 0 (max 0 (List.length (Board.queue model.board) - 1)) (position + delta)), note = "" }

        _ ->
            model


currentDiff : Model -> Maybe DiffId
currentDiff model =
    Maybe.map .id (currentReview model)


currentReview : Model -> Maybe Diff
currentReview model =
    case model.overlay of
        Reviewing position ->
            case List.head (List.drop position (Board.queue model.board)) of
                Just (Review diff) ->
                    Just diff

                _ ->
                    Nothing

        _ ->
            Nothing


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        socket value =
            FromSocket
                (case Decode.decodeValue frame value of
                    Ok decoded ->
                        decoded

                    Err error ->
                        Garbled (Decode.errorToString error)
                )

    in
    Sub.batch
        (inbound socket
            :: Browser.Events.onKeyDown (Decode.map Pressing (hotkey model.overlay))
            :: Maybe.withDefault [] (Maybe.map (\_ -> [ Browser.Events.onAnimationFrame (\_ -> Refocus) ]) model.focusing)
        )


hotkey : Overlay -> Decode.Decoder Hotkey
hotkey overlay =
    Decode.map5
        (\key tag editable held shifted ->
            { key = key
            , chord =
                if held then
                    Command

                else
                    Plain
            , shift =
                if shifted then
                    Shifted

                else
                    Unshifted
            , focus =
                if List.member tag [ "INPUT", "TEXTAREA", "CDS-TEXT-INPUT", "CDS-SEARCH", "CDS-TEXTAREA", "CDS-NUMBER-INPUT", "CDS-COMBO-BOX", "CDS-MULTI-SELECT", "CDS-DATE-PICKER", "CDS-DATE-PICKER-INPUT", "X-EDITOR" ] || editable then
                    InField

                else
                    Elsewhere
            }
        )
        (Decode.field "key" Decode.string)
        (Decode.at [ "target", "tagName" ] Decode.string)
        (Decode.oneOf [ Decode.at [ "target", "isContentEditable" ] Decode.bool, Decode.succeed False ])
        (Decode.map2 (||) (Decode.oneOf [ Decode.field "metaKey" Decode.bool, Decode.succeed False ]) (Decode.oneOf [ Decode.field "ctrlKey" Decode.bool, Decode.succeed False ]))
        (Decode.oneOf [ Decode.field "shiftKey" Decode.bool, Decode.succeed False ])
        |> Decode.andThen
            (\press ->
                let
                    plain chosen =
                        case press.focus of
                            InField ->
                                Decode.fail "typing"

                            Elsewhere ->
                                Decode.succeed chosen
                in
                case ( overlay, String.toLower press.key, ( press.chord, press.shift ) ) of
                    ( Bare, "p", ( Command, Shifted ) ) ->
                        Decode.succeed (Summon ">")

                    ( Searching _, "p", ( Command, Shifted ) ) ->
                        Decode.succeed (Summon ">")

                    ( Bare, "p", ( Command, Unshifted ) ) ->
                        Decode.succeed (Summon "")

                    ( Searching _, "p", ( Command, Unshifted ) ) ->
                        Decode.succeed (Summon "")

                    ( Bare, "t", ( Command, Shifted ) ) ->
                        Decode.succeed (Invoke Reopen)

                    ( Bare, "t", ( Command, Unshifted ) ) ->
                        plain (Summon "#")

                    ( Bare, "f", ( Command, Shifted ) ) ->
                        Decode.succeed (Invoke (InFiles FindField))

                    ( Bare, "\\", ( Command, Unshifted ) ) ->
                        Decode.succeed (Invoke (Arranged Code.SplitRight))

                    ( Bare, "1", ( Command, Unshifted ) ) ->
                        Decode.succeed (Invoke (Arranged (Code.FocusGroup 1)))

                    ( Bare, "2", ( Command, Unshifted ) ) ->
                        Decode.succeed (Invoke (Arranged (Code.FocusGroup 2)))

                    ( Bare, "3", ( Command, Unshifted ) ) ->
                        Decode.succeed (Invoke (Arranged (Code.FocusGroup 3)))

                    ( Bare, " ", ( Plain, _ ) ) ->
                        plain (Summon "")

                    ( Reviewing _, "j", ( Plain, _ ) ) ->
                        plain Next

                    ( Reviewing _, "k", ( Plain, _ ) ) ->
                        plain Previous

                    ( Reviewing _, "a", ( Plain, _ ) ) ->
                        plain AcceptCurrent

                    ( Reviewing _, "r", ( Plain, _ ) ) ->
                        plain ReturnCurrent

                    ( Reviewing _, " ", ( Plain, _ ) ) ->
                        plain OpenCurrentFile

                    ( Viewing _, "e", ( Plain, _ ) ) ->
                        plain StartEditing

                    _ ->
                        Decode.fail press.key
            )


frame : Decode.Decoder Socket
frame =
    Decode.field "tag" Decode.string
        |> Decode.andThen
            (\tag ->
                case tag of
                    "open" ->
                        Decode.succeed Opened

                    "closed" ->
                        Decode.succeed Dropped

                    "frame" ->
                        Decode.map Received (Decode.field "frame" Protocol.inboundDecoder)

                    _ ->
                        Decode.fail ("unknown tag " ++ tag)
            )


view : Model -> Html Msg
view model =
    let
        waiting =
            List.length (Board.queue model.board)

        screened =
            screens model.board

        hostings =
            List.map
                (\hosted ->
                    Maybe.withDefault (Card hosted)
                        (Maybe.map (\screen -> Page { id = screen.id, title = screen.title })
                            (List.head (List.filter (\screen -> screen.id == hosted.id) screened))
                        )
                )
                (Board.widgets model.board)

        pages =
            List.filterMap
                (\hosting ->
                    case hosting of
                        Page page ->
                            Just page

                        Card _ ->
                            Nothing
                )
                hostings

        cards =
            List.filterMap
                (\hosting ->
                    case hosting of
                        Card hosted ->
                            Just hosted

                        Page _ ->
                            Nothing
                )
                hostings

        shown =
            case model.place of
                OnBoard ->
                    Nothing

                OnWidgets ->
                    Nothing

                OnCode ->
                    Nothing

                OnScreen widget ->
                    List.head (List.filter (\page -> page.id == widget) pages)

        current =
            case ( model.place, shown ) of
                ( OnWidgets, _ ) ->
                    OnWidgets

                ( OnCode, _ ) ->
                    OnCode

                ( _, Just page ) ->
                    OnScreen page.id

                _ ->
                    OnBoard

        globalAction name glyph extra badges =
            Html.node "cds-header-global-action"
                ([ attribute "aria-label" name, attribute "tooltip-text" name, attribute "tooltip-alignment" "right" ] ++ extra)
                (Widget.glyph glyph :: badges)

        badge count =
            if count == 0 then
                []

            else
                [ Html.node "cds-badge-indicator" [ attribute "count" (String.fromInt count) ] [] ]

        navLink name place =
            Html.node "cds-side-nav-link"
                (attribute "href" "#"
                    :: Html.Events.preventDefaultOn "click" (Decode.succeed ( Go place, True ))
                    :: (if place == current then
                            [ attribute "active" "" ]

                        else
                            []
                       )
                )
                [ Html.text name ]

        tally =
            Agents.tally model.board

        ( built, broken ) =
            List.foldl
                (\hosted ( live, failed ) ->
                    case hosted.shown of
                        Drawn _ ->
                            ( live + 1, failed )

                        Broken _ ->
                            ( live, failed + 1 )

                        Building ->
                            ( live, failed )
                )
                ( 0, 0 )
                cards
    in
    Html.div
        [ class "app"
        , Html.Events.on "teaide-open-file"
            (Decode.map3 OpenFile
                (Decode.at [ "detail", "path" ] Decode.string)
                (Decode.oneOf [ Decode.at [ "detail", "line" ] (Decode.nullable Decode.int), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.at [ "detail", "column" ] (Decode.nullable Decode.int), Decode.succeed Nothing ])
            )
        ]
        ([ Html.node "cds-header"
            [ attribute "aria-label" "TeaIDE" ]
            [ Html.node "cds-header-menu-button" [ attribute "button-label-active" "Close navigation", attribute "button-label-inactive" "Open navigation" ] []
            , Html.node "cds-header-name" [ attribute "prefix" "", attribute "href" "#" ] [ Html.text "TeaIDE" ]
            , Html.div [ class "header-command" ]
                [ Html.node "cds-search"
                    [ id "command-line"
                    , attribute "size" "lg"
                    , attribute "label-text" "Goal for the agents"
                    , attribute "placeholder" "Give the agents a goal and press Enter"
                    , attribute "close-button-label-text" "Clear"
                    , property "value" (Encode.string model.draft)
                    , Html.Events.on "cds-search-input" (Decode.map Drafted (Decode.at [ "detail", "value" ] Decode.string))
                    , Html.Events.on "keydown"
                        (Decode.field "key" Decode.string
                            |> Decode.andThen
                                (\key ->
                                    if key == "Enter" then
                                        Decode.succeed Submitted

                                    else
                                        Decode.fail key
                                )
                        )
                    ]
                    []
                ]
            , Html.div [ class "header-actions" ]
                [ Html.node "x-people"
                    [ id "people"
                    , property "here" (here model current)
                    , Html.Events.on "people-follow"
                        (Decode.map2 (\screen file -> Followed { screen = screen, file = file })
                            (Decode.at [ "detail", "screen" ] Decode.string)
                            (Decode.at [ "detail", "file" ] (Decode.nullable Decode.string))
                        )
                    ]
                    []
                , globalAction "Find a file or a command (Space, ⌘⇧P)" "search/20" [ id "find-action", Html.Events.onClick (Pressing (Summon "")) ] []
                , let
                    counts =
                        Code.tally model.code
                  in
                  globalAction
                    ("Problems in open files: "
                        ++ String.fromInt counts.errors
                        ++ " errors · "
                        ++ String.fromInt counts.warnings
                        ++ " warnings"
                    )
                    "error--outline/20"
                    [ id "problems-action", Html.Events.onClick ShowProblems ]
                    (badge (counts.errors + counts.warnings))
                , globalAction
                    ("Agents: "
                        ++ String.fromInt tally.running
                        ++ " running · "
                        ++ String.fromInt tally.done
                        ++ " done · "
                        ++ String.fromInt tally.failed
                        ++ " failed"
                    )
                    "bot/20"
                    [ id "agents", Html.Events.onClick (Go OnBoard) ]
                    (badge tally.running)
                , globalAction ("Tokens spent: " ++ String.fromInt model.board.tokens) "meter/20" [ id "tokens" ] []
                , globalAction
                    (case model.connection of
                        Connecting ->
                            "Connecting to the core"

                        Live ->
                            "Connected to the core"

                        Lost ->
                            "Connection to the core lost"
                    )
                    (case model.connection of
                        Lost ->
                            "warning--alt/20"

                        Connecting ->
                            "connect/20"

                        Live ->
                            "connect/20"
                    )
                    [ id "connection" ]
                    []
                , globalAction ("Waiting for you: " ++ String.fromInt waiting) "notification/20" [ id "queue-action", Html.Events.onClick (OpenQueue 0) ] (badge waiting)
                ]
            , Html.node "cds-side-nav"
                [ attribute "aria-label" "Screens", id "screens" ]
                [ Html.node "cds-side-nav-items"
                    []
                    (navLink "Agents" OnBoard
                        :: navLink "Widgets" OnWidgets
                        :: navLink "Code" OnCode
                        :: (if List.isEmpty pages then
                                []

                            else
                                Html.node "cds-side-nav-divider" [] [] :: List.map (\page -> navLink page.title (OnScreen page.id)) pages
                           )
                    )
                ]
            ]
         , Html.div [ class "place", id "board" ]
            [ Html.map FromBoard (Agents.header model.board)
            , Html.map FromBoard (Html.Lazy.lazy7 Agents.canvas model.board.goals model.board.agents model.board.diffs model.board.decisions model.board.consents model.board.conflicts model.board.order)
            ]
         , Html.div
            (class "place code"
                :: id "code"
                :: (if current == OnCode then
                        []

                    else
                        [ attribute "hidden" "" ]
                   )
            )
            [ Html.map FromCode (Html.Lazy.lazy Code.view model.code) ]
         , Html.div [ class "place screen", id "screen" ]
            (case ( current, shown ) of
                ( OnWidgets, _ ) ->
                    [ Html.div [ class "w-page" ]
                        [ Widget.pageHeader
                            { title = "Widgets"
                            , description = "Live widgets from widgets/*.elm. Saving a file rebuilds its widget."
                            , aside =
                                List.filterMap
                                    (\( state, count, word ) ->
                                        if count == 0 then
                                            Nothing

                                        else
                                            Just (Widget.statusTag state (String.fromInt count ++ " " ++ word))
                                    )
                                    [ ( Widget.Done, built, "live" ), ( Widget.Running, List.length cards - built - broken, "building" ), ( Widget.Failed, broken, "failed" ) ]
                            , actions = []
                            }
                        , if List.isEmpty cards then
                            Html.div [ class "board-empty" ]
                                [ Html.node "clabs-empty-state"
                                    [ attribute "title" "No widgets yet"
                                    , attribute "subtitle" "Put an .elm file into widgets/ or type “widget: …” in the command bar, and the model writes one. Screens appear in the side navigation."
                                    , attribute "kind" "noData"
                                    , attribute "size" "lg"
                                    ]
                                    []
                                ]

                          else
                            Html.div [ class "cds--css-grid cds--css-grid--full-width cds--css-grid--narrow w-page-body" ]
                                [ Html.div [ class "cds--css-grid-column cds--sm:col-span-4 cds--md:col-span-8 cds--lg:col-span-16" ]
                                    [ Html.div [ class "cds--subgrid cds--subgrid--narrow cds--subgrid--with-row-gap w-grid" ]
                                        (List.map
                                            (\hosted ->
                                                Html.Lazy.lazy4 card
                                                    model.folds
                                                    (if List.member hosted.id model.embedding then
                                                        model.board.hosted

                                                     else
                                                        Dict.empty
                                                    )
                                                    (if List.member hosted.id model.revealed then
                                                        Seen

                                                     else
                                                        Unseen
                                                    )
                                                    hosted
                                            )
                                            cards
                                        )
                                    ]
                                ]
                        ]
                    ]

                ( _, Just page ) ->
                    [ Html.Lazy.lazy3 screenBody model.folds model.board.hosted page.id ]

                _ ->
                    []
            )
         , Html.Keyed.node "div"
            [ id "notices" ]
            (List.map
                (\toast ->
                    ( String.fromInt toast.number
                    , Html.node "cds-toast-notification"
                        [ class "notice"
                        , attribute "kind"
                            (case toast.severity of
                                News ->
                                    "info"

                                Caution ->
                                    "warning"

                                Fault ->
                                    "error"
                            )
                        , attribute "title"
                            (case toast.severity of
                                News ->
                                    "From the core"

                                Caution ->
                                    "Check this"

                                Fault ->
                                    "Error"
                            )
                        , attribute "subtitle" toast.text
                        , attribute "low-contrast" ""
                        , attribute "close-button-label" "Close"
                        , attribute "timeout"
                            (case toast.severity of
                                News ->
                                    "8000"

                                Caution ->
                                    "8000"

                                Fault ->
                                    "0"
                            )
                        , Html.Events.on "cds-notification-closed" (Decode.succeed (Dismissed toast.number))
                        ]
                        []
                    )
                )
                model.toasts
            )
         ]
            ++ (case model.overlay of
                    Reviewing position ->
                        [ Queue.view
                            { close = CloseQueue
                            , browse = Browse
                            , accept = Accept
                            , return = Return
                            , answer = Answer
                            , consent = Consent
                            , resolve = Resolve
                            , ignored = Focused
                            , noted = Noted
                            }
                            { position = position, note = model.note }
                            model.arguments
                            model.board
                        ]

                    Searching palette ->
                        [ Palette.view (paletteContext model) { close = Pressing Leave, wrap = Paletted } palette ]

                    Viewing portal ->
                        [ Portal.view
                            { close = Pressing Leave
                            , edit = Pressing StartEditing
                            , save = Saved
                            , changed = Changed
                            , external = External
                            , staged = ShowStaged
                            }
                            portal
                        ]

                    Bare ->
                        []
               )
            ++ List.map (Html.map Pinned) (Pin.view model.pins)
        )


card : Dict String Widget.Fold -> Dict String Hosted -> Sight -> Hosted -> Html Msg
card folds all sight hosted =
    let
        ( title, content ) =
            case sight of
                Seen ->
                    case drawn folds all [] ("w-" ++ Protocol.widgetIdToString hosted.id) hosted of
                        Stack Column ((Label label) :: rest) ->
                            ( label, Widget.view (Stack Column rest) )

                        widget ->
                            ( hosted.title, Widget.view widget )

                Unseen ->
                    ( hosted.title
                    , Html.node "x-lazy"
                        [ Html.Events.on "lazy-visible" (Decode.succeed (Revealed hosted.id)) ]
                        [ Html.div [ class "w-unseen" ] [] ]
                    )
    in
    Html.div
        [ class "cds--css-grid-column cds--sm:col-span-4 cds--md:col-span-8 cds--lg:col-span-8" ]
        [ Html.div
            [ class "cds--tile w-tile hosted", id ("w-" ++ Protocol.widgetIdToString hosted.id) ]
            [ Html.div [ class "cds--layer-two cds--stack-vertical cds--stack-scale-5" ]
                [ Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ]
                    (Html.h3 [ class "cds--type-heading-compact-02" ] [ Html.text title ]
                        :: List.map
                            (\source -> Html.div [ class "cds--tag cds--tag--sm cds--tag--outline" ] [ Html.span [ class "cds--tag__label" ] [ Html.text source ] ])
                            (List.filter (\source -> not (String.isEmpty source)) (List.map String.trim (String.split "," hosted.source)))
                        ++ [ Html.node "x-comments" [ property "target" (Encode.string ("widget:" ++ Protocol.widgetIdToString hosted.id)) ] [] ]
                    )
                , Html.div [ class "w-card-scroll" ] [ content ]
                ]
            ]
        ]


screenBody : Dict String Widget.Fold -> Dict String Hosted -> WidgetId -> Html Msg
screenBody folds all widget =
    Maybe.withDefault (Html.text "")
        (Maybe.map (\hosted -> Widget.page (drawn folds all [] ("w-" ++ Protocol.widgetIdToString hosted.id) hosted))
            (Dict.get (Protocol.widgetIdToString widget) all)
        )


drawn : Dict String Widget.Fold -> Dict String Hosted -> List WidgetId -> String -> Hosted -> Widget Msg
drawn folds all visited scope hosted =
    case hosted.shown of
        Building ->
            Skeleton 4

        Drawn tree ->
            case
                Decode.decodeValue
                    (Widget.fromWire
                        { scope = scope
                        , press = \path -> Interacted hosted.id path Nothing
                        , submit = \path text -> Interacted hosted.id path (Just text)
                        , folds = folds
                        , fold = Folded
                        , embed =
                            \site name ->
                                Maybe.withDefault (Status Widget.Failed ("No widget named " ++ name))
                                    (Maybe.map
                                        (\embedded ->
                                            if List.member embedded.id (hosted.id :: visited) then
                                                Status Widget.Failed ("Widget " ++ name ++ " embeds itself")

                                            else
                                                Widget.compact (drawn folds all (hosted.id :: visited) (site ++ "~" ++ name) embedded)
                                        )
                                        (Dict.get name all)
                                    )
                        }
                        []
                    )
                    tree
            of
                Ok widget ->
                    widget

                Err error ->
                    Code (Decode.errorToString error)

        Broken failure ->
            case failure of
                Protocol.CompileFailed compiled ->
                    Stack Column
                        [ Notification { kind = Widget.Error, title = "The widget did not build", subtitle = "Fix the file and save it; the compiler report is below." }
                        , Code compiled.report
                        ]

                _ ->
                    Notification { kind = Widget.Error, title = "The widget stopped", subtitle = failureText failure }
