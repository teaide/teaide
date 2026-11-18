port module Main exposing (main)

import Agents
import Board exposing (Board, Diff, Hosted, Pending(..), Shown(..))
import Browser
import Browser.Dom
import Browser.Events
import Code
import Dict exposing (Dict)
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Html.Lazy
import Json.Decode as Decode
import Json.Encode as Encode
import Finder exposing (Finder)
import Pin
import Portal exposing (Edits(..), File(..), Portal)
import Protocol exposing (Command(..), DecisionId, DiffId, Inbound(..), Reply(..), WidgetId, widgetIdToString)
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
    | Searching Finder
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
    | Find
    | OpenCurrentFile
    | ChooseNext
    | ChoosePrevious
    | StartEditing
    | FindSymbol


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
    | Noted String
    | Pressing Hotkey
    | Focused
    | Typed String
    | Pick Finder.Target
    | Peek String
    | Saved String
    | Changed
    | External
    | Chose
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


main : Program () Model Msg
main =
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
                  }
                , Cmd.none
                )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        FromSocket Opened ->
            ( { model | connection = Live }, send (LogSince { seq = model.board.last }) )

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
            , Cmd.none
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
            in
            Tuple.mapFirst (\next -> { next | code = code }) <|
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
            case ( Code.answered answered.call answered.result model.code, model.overlay ) of
                ( Just code, _ ) ->
                    ( { model | code = code }, Cmd.none )

                ( Nothing, Searching finder ) ->
                    if answered.call == "symbols:" ++ finder.query then
                        case Decode.decodeValue Finder.symbolsDecoder answered.result of
                            Ok found ->
                                case ( finder.choice, Finder.chosen { finder | found = found, answered = Just finder.query, chosen = 0 } ) of
                                    ( Finder.OpenFirstWhenAnswered, Just target ) ->
                                        update (Pick target) model

                                    _ ->
                                        ( { model | overlay = Searching { finder | answered = Just finder.query, found = found, chosen = 0, choice = Finder.Browsing } }, Cmd.none )

                            Err _ ->
                                ( { model | overlay = Searching { finder | answered = Just finder.query, found = Finder.Symbols [], chosen = 0 } }, Cmd.none )

                    else
                        ( { model | pins = Pin.answered answered.call answered.result model.pins }, Cmd.none )

                ( Nothing, _ ) ->
                    ( { model | pins = Pin.answered answered.call answered.result model.pins }, Cmd.none )

        FromSocket (Received (Replied (EditorOpen opening))) ->
            update (OpenFile opening.path opening.line opening.column) model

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
                    case model.overlay of
                        Searching finder ->
                            if refused.call == "symbols:" ++ finder.query then
                                ( notice (severity refused.problem) (problemText refused.problem) { model | overlay = Searching { finder | answered = Just finder.query, found = Finder.Symbols [], chosen = 0 } }, Cmd.none )

                            else
                                ( notice (severity refused.problem) (problemText refused.problem) model, Cmd.none )

                        _ ->
                            ( notice (severity refused.problem) (problemText refused.problem) model, Cmd.none )

        FromSocket (Received (Replied (FileListed listed))) ->
            case model.overlay of
                Searching finder ->
                    if finder.query == listed.query then
                        case ( finder.choice, listed.paths ) of
                            ( Finder.OpenFirstWhenAnswered, first :: _ ) ->
                                update (Pick { path = first, at = Nothing }) model

                            _ ->
                                ( { model | overlay = Searching { finder | answered = Just listed.query, found = Finder.Paths listed.paths, chosen = 0, choice = Finder.Browsing } }, Cmd.none )

                    else
                        ( model, Cmd.none )

                _ ->
                    ( model, Cmd.none )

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

        Pressing Find ->
            ( { model | overlay = Searching { query = "", answered = Nothing, found = Finder.Paths [], chosen = 0, choice = Finder.Browsing } }
            , Cmd.batch [ send (FileList { query = "" }), focus "file-search" ]
            )

        Pressing FindSymbol ->
            ( { model | overlay = Searching { query = "#", answered = Nothing, found = Finder.Symbols [], chosen = 0, choice = Finder.Browsing } }
            , focus "file-search"
            )

        Pressing OpenCurrentFile ->
            case Maybe.andThen (\diff -> List.head diff.hunks) (currentReview model) of
                Just hunk ->
                    update (Peek hunk.file) model

                Nothing ->
                    ( model, Cmd.none )

        Pressing ChooseNext ->
            ( choose 1 model, Cmd.none )

        Pressing ChoosePrevious ->
            ( choose -1 model, Cmd.none )

        Pressing StartEditing ->
            case model.overlay of
                Viewing portal ->
                    ( { model | overlay = Viewing { portal | access = Writable } }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        Focused ->
            ( model, Cmd.none )

        Typed query ->
            case model.overlay of
                Searching finder ->
                    ( { model | overlay = Searching { finder | query = query } }
                    , if String.startsWith "#" query then
                        send (ToolCall { call = "symbols:" ++ query, integration = "lsp", tool = "lsp_workspace_symbols", arguments = Encode.object [ ( "query", Encode.string (String.dropLeft 1 query) ) ] })

                      else
                        send (FileList { query = query })
                    )

                _ ->
                    ( model, Cmd.none )

        Pick target ->
            let
                ( code, commands ) =
                    Code.open target.path target.at model.code
            in
            ( { model | overlay = Bare, code = code, place = OnCode }, Cmd.batch (List.map send commands) )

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
                    update (Pressing FindSymbol) { model | code = code }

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

        Dismissed number ->
            ( { model | toasts = List.filter (\toast -> toast.number /= number) model.toasts }, Cmd.none )

        Chose ->
            case model.overlay of
                Searching finder ->
                    case Finder.chosen finder of
                        Just target ->
                            update (Pick target) model

                        Nothing ->
                            ( { model | overlay = Searching { finder | choice = Finder.OpenFirstWhenAnswered } }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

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
            "No model is set up to write widgets: see .teaide/model.json."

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


choose : Int -> Model -> Model
choose delta model =
    case model.overlay of
        Searching finder ->
            { model | overlay = Searching { finder | chosen = clamp 0 (max 0 (Finder.count finder - 1)) (finder.chosen + delta) } }

        _ ->
            model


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
    Sub.batch [ inbound socket, Browser.Events.onKeyDown (Decode.map Pressing (hotkey model.overlay)) ]


hotkey : Overlay -> Decode.Decoder Hotkey
hotkey overlay =
    Decode.map4
        (\key tag editable held ->
            { key = key
            , chord =
                if held then
                    Command

                else
                    Plain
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
                case ( overlay, press.key, press.chord ) of
                    ( Bare, "t", Command ) ->
                        plain FindSymbol

                    ( Bare, " ", Plain ) ->
                        plain Find

                    ( Reviewing _, "j", Plain ) ->
                        plain Next

                    ( Reviewing _, "k", Plain ) ->
                        plain Previous

                    ( Reviewing _, "a", Plain ) ->
                        plain AcceptCurrent

                    ( Reviewing _, "r", Plain ) ->
                        plain ReturnCurrent

                    ( Reviewing _, " ", Plain ) ->
                        plain OpenCurrentFile

                    ( Searching _, "ArrowDown", _ ) ->
                        Decode.succeed ChooseNext

                    ( Searching _, "ArrowUp", _ ) ->
                        Decode.succeed ChoosePrevious

                    ( Viewing _, "e", Plain ) ->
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

        hostings =
            List.map
                (\hosted ->
                    case hosted.shown of
                        Drawn tree ->
                            case Decode.decodeValue (Decode.map2 Tuple.pair (Decode.index 0 Decode.string) (Decode.index 1 (Decode.field "title" Decode.string))) tree of
                                Ok ( "Screen", title ) ->
                                    Page { id = hosted.id, title = title }

                                _ ->
                                    Card hosted

                        _ ->
                            Card hosted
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
                , globalAction "Find a file (Space)" "search/20" [ id "find-action", Html.Events.onClick (Pressing Find) ] []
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
            , Html.map FromBoard (Html.Lazy.lazy5 Agents.canvas model.board.goals model.board.agents model.board.diffs model.board.decisions model.board.order)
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
                            , noted = Noted
                            }
                            { position = position, note = model.note }
                            model.board
                        ]

                    Searching finder ->
                        [ Finder.view { typed = Typed, pick = Pick, close = Pressing Leave, submit = Chose } finder ]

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
    Html.div
        [ class "cds--css-grid-column cds--sm:col-span-4 cds--md:col-span-8 cds--lg:col-span-8" ]
        [ Html.div
            [ class "cds--tile w-tile hosted", id ("w-" ++ Protocol.widgetIdToString hosted.id) ]
            [ Html.div [ class "cds--layer-two cds--stack-vertical cds--stack-scale-5" ]
                [ Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ]
                    (Html.h3 [ class "cds--type-heading-compact-02" ] [ Html.text hosted.title ]
                        :: List.map
                            (\source -> Html.div [ class "cds--tag cds--tag--sm cds--tag--outline" ] [ Html.span [ class "cds--tag__label" ] [ Html.text source ] ])
                            (List.filter (\source -> not (String.isEmpty source)) (List.map String.trim (String.split "," hosted.source)))
                        ++ [ Html.node "x-comments" [ property "target" (Encode.string ("widget:" ++ Protocol.widgetIdToString hosted.id)) ] [] ]
                    )
                , case sight of
                    Seen ->
                        Widget.view (drawn folds all [] ("w-" ++ Protocol.widgetIdToString hosted.id) hosted)

                    Unseen ->
                        Html.node "x-lazy"
                            [ Html.Events.on "lazy-visible" (Decode.succeed (Revealed hosted.id)) ]
                            [ Html.div [ class "w-unseen" ] [] ]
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
