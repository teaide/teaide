port module Main exposing (main)

import Board exposing (Agent, Board, Diff, Goal, Hosted, Pending(..), Phase(..), Shown(..))
import Browser
import Browser.Dom
import Browser.Events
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
import Widget exposing (Access(..), Direction(..), State(..), Tone(..), Widget(..))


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


{-| What fills the screen under the header: the agents board or a screen widget.
-}
type Place
    = OnBoard
    | OnWidgets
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


type Focus
    = InField
    | Elsewhere


type alias Model =
    { board : Board
    , draft : String
    , note : String
    , overlay : Overlay
    , place : Place
    , connection : Connection
    , notices : List String
    , revealed : List WidgetId
    , embedding : List WidgetId
    , pins : Pin.Pins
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
    | Pick String
    | Saved String
    | Changed
    | External
    | Chose
    | Interacted WidgetId (List Encode.Value) (Maybe String)
    | Go Place
    | Revealed WidgetId
    | ShowStaged
    | Pinned Pin.Msg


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
                  , notices = []
                  , revealed = []
                  , embedding = []
                  , pins = Pin.empty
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
            case model.overlay of
                Viewing portal ->
                    case portal.file of
                        Loading ->
                            ( notice (problemText reply.problem)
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
                            ( notice (problemText reply.problem) model, Cmd.none )

                _ ->
                    ( notice (problemText reply.problem) model, Cmd.none )

        FromSocket (Received (Replied (Info reply))) ->
            ( notice (infoText reply.info) model, Cmd.none )

        FromSocket (Received (Replied (ToolAnswered answered))) ->
            ( { model | pins = Pin.answered answered.call answered.result model.pins }, Cmd.none )

        FromSocket (Received (Replied (ToolRefused refused))) ->
            ( notice (problemText refused.problem) model, Cmd.none )

        FromSocket (Received (Replied (FileListed listed))) ->
            case model.overlay of
                Searching finder ->
                    if finder.query == listed.query then
                        case ( finder.choice, listed.paths ) of
                            ( Finder.OpenFirstWhenAnswered, first :: _ ) ->
                                update (Pick first) model

                            _ ->
                                ( { model | overlay = Searching { finder | answered = Just listed.query, paths = listed.paths, chosen = 0, choice = Finder.Browsing } }, Cmd.none )

                    else
                        ( model, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        FromSocket (Received (Replied (FileOpened opened))) ->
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
            ( notice ("Не разобран кадр от ядра: " ++ reason) model, Cmd.none )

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
                ( notice "Чтобы вернуть дифф, напиши агенту замечание." model, focusNote )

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
            ( { model | overlay = Searching { query = "", answered = Nothing, paths = [], chosen = 0, choice = Finder.Browsing } }
            , Cmd.batch [ send (FileList { query = "" }), focus "file-search" ]
            )

        Pressing OpenCurrentFile ->
            case Maybe.andThen (\diff -> List.head diff.hunks) (currentReview model) of
                Just hunk ->
                    update (Pick hunk.file) model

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
                    ( { model | overlay = Searching { finder | query = query } }, send (FileList { query = query }) )

                _ ->
                    ( model, Cmd.none )

        Pick path ->
            ( { model | overlay = Viewing { path = path, file = Loading, access = ReadOnly, edits = Clean } }
            , send (FileOpen { path = path })
            )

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

        Chose ->
            case model.overlay of
                Searching finder ->
                    case Finder.chosenPath finder of
                        Just path ->
                            update (Pick path) model

                        Nothing ->
                            ( { model | overlay = Searching { finder | choice = Finder.OpenFirstWhenAnswered } }, Cmd.none )

                _ ->
                    ( model, Cmd.none )


notice : String -> Model -> Model
notice text model =
    { model | notices = List.take 3 (text :: model.notices) }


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
            { model | overlay = Searching { finder | chosen = clamp 0 (max 0 (List.length finder.paths - 1)) (finder.chosen + delta) } }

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
    Decode.map3
        (\key tag editable ->
            { key = key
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
                case ( overlay, press.key ) of
                    ( Bare, " " ) ->
                        plain Find

                    ( Reviewing _, "j" ) ->
                        plain Next

                    ( Reviewing _, "k" ) ->
                        plain Previous

                    ( Reviewing _, "a" ) ->
                        plain AcceptCurrent

                    ( Reviewing _, "r" ) ->
                        plain ReturnCurrent

                    ( Reviewing _, " " ) ->
                        plain OpenCurrentFile

                    ( Searching _, "ArrowDown" ) ->
                        Decode.succeed ChooseNext

                    ( Searching _, "ArrowUp" ) ->
                        Decode.succeed ChoosePrevious

                    ( Viewing _, "e" ) ->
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

                OnScreen widget ->
                    List.head (List.filter (\page -> page.id == widget) pages)

        current =
            case ( model.place, shown ) of
                ( OnWidgets, _ ) ->
                    OnWidgets

                ( _, Just page ) ->
                    OnScreen page.id

                _ ->
                    OnBoard

        globalAction name glyph extra badges =
            Html.node "cds-header-global-action"
                ([ attribute "aria-label" name, attribute "tooltip-text" name, attribute "tooltip-alignment" "right" ] ++ extra)
                (Widget.glyph glyph :: badges)

        navItem name place =
            Html.node "cds-header-nav-item"
                (attribute "href" "#"
                    :: Html.Events.preventDefaultOn "click" (Decode.succeed ( Go place, True ))
                    :: (if place == current then
                            [ attribute "is-active" "" ]

                        else
                            []
                       )
                )
                [ Html.text name ]

        agents =
            List.concatMap (\goal -> Board.agentsOf goal model.board) model.board.goals

        count state =
            List.length (List.filter (\agent -> phaseState agent.phase == state) agents)
    in
    Html.div [ class "app" ]
        ([ Html.node "cds-header"
            [ attribute "aria-label" "TeaIDE" ]
            [ Html.node "cds-header-name" [ attribute "prefix" "", attribute "href" "#" ] [ Html.text "TeaIDE" ]
            , Html.node "cds-header-nav"
                [ attribute "menu-bar-label" "Экраны", id "screens" ]
                (navItem "Агенты" OnBoard :: navItem "Виджеты" OnWidgets :: List.map (\page -> navItem page.title (OnScreen page.id)) pages)
            , Html.div [ class "header-status" ]
                [ Html.node "cds-search"
                    [ id "command-line"
                    , attribute "size" "lg"
                    , attribute "label-text" "Команда"
                    , attribute "placeholder" "Сделай X… (Enter) · Space — найти файл"
                    , attribute "close-button-label-text" "Очистить"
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
                , globalAction
                    (case model.connection of
                        Connecting ->
                            "связь: подключаюсь"

                        Live ->
                            "связь · seq " ++ String.fromInt model.board.last

                        Lost ->
                            "нет связи с ядром"
                    )
                    (case model.connection of
                        Lost ->
                            "warning--alt"

                        Connecting ->
                            "connect"

                        Live ->
                            "connect"
                    )
                    [ id "connection" ]
                    []
                , globalAction
                    ("работают " ++ String.fromInt (count Running) ++ " · готово " ++ String.fromInt (count Done) ++ " · упали " ++ String.fromInt (count Widget.Failed))
                    "bot"
                    [ id "agents" ]
                    [ Html.node "cds-badge-indicator" [ attribute "count" (String.fromInt (count Running)) ] [] ]
                , globalAction ("токены " ++ String.fromInt model.board.tokens) "meter" [ id "tokens" ] []
                , globalAction ("ждёт тебя: " ++ String.fromInt waiting)
                    "notification"
                    [ id "queue-action", Html.Events.onClick (OpenQueue 0) ]
                    (if waiting == 0 then
                        []

                     else
                        [ Html.node "cds-badge-indicator" [ attribute "count" (String.fromInt waiting) ] [] ]
                    )
                ]
            ]
         , Html.Lazy.lazy5 agentsBoard model.board.goals model.board.agents model.board.diffs model.board.decisions model.board.order
         , Html.div [ class "screen", id "screen" ]
            (case ( current, shown ) of
                ( OnWidgets, _ ) ->
                    [ Html.div
                        [ class "cds--css-grid cds--css-grid--full-width" ]
                        (List.map
                            (\hosted ->
                                Html.Lazy.lazy3 card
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

                ( _, Just page ) ->
                    [ Html.Lazy.lazy2 screenBody model.board.hosted page.id ]

                _ ->
                    []
            )
         , Html.div
            [ class "cds--stack-vertical cds--stack-scale-2", id "notices" ]
            (List.map
                (\text ->
                    Html.node "cds-toast-notification"
                        [ class "notice", attribute "kind" "info", attribute "hide-close-button" "", attribute "title" text, attribute "timeout" "0" ]
                        []
                )
                model.notices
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


type alias Placed =
    { key : String, width : Int, height : Int, kind : String, widget : Widget Msg }


agentsBoard : List Goal -> Dict String Agent -> Dict String Diff -> Dict String Board.Decision -> List Pending -> Html Msg
agentsBoard goals agents diffs decisions order =
    let
        ( nodes, edges ) =
            placed { last = 0, goals = goals, agents = agents, tokens = 0, diffs = diffs, decisions = decisions, order = order, hosted = Dict.empty, hostedOrder = [] }
    in
    Html.Keyed.node "x-canvas"
        [ class "canvas", id "canvas", attribute "minimap" "", property "scene" (scene nodes edges) ]
        (canvasNodes nodes)


placed : Board -> ( List Placed, List ( String, String ) )
placed board =
    let
        goalKey goal =
            "g-" ++ Protocol.goalIdToString goal

        agentKey agent =
            "a-" ++ Protocol.agentIdToString agent

        goals =
            List.concatMap
                (\goal ->
                    let
                        agents =
                            Board.agentsOf goal board
                    in
                    { key = goalKey goal.id, width = 300, height = 120, kind = "goal", widget = goalWidget goal agents }
                        :: List.map (\agent -> { key = agentKey agent.id, width = 300, height = 176, kind = agentKind agent board, widget = agentWidget agent board }) agents
                )
                board.goals

        edges =
            List.concatMap
                (\goal ->
                    List.map
                        (\agent ->
                            ( Maybe.withDefault (goalKey goal.id) (Maybe.map agentKey agent.parent), agentKey agent.id )
                        )
                        (Board.agentsOf goal board)
                )
                board.goals
    in
    ( goals, edges )


scene : List Placed -> List ( String, String ) -> Encode.Value
scene nodes edges =
    Encode.object
        [ ( "stamp", Encode.string (String.join " " (List.map .key nodes) ++ "/" ++ String.join " " (List.map (\( from, to ) -> from ++ ">" ++ to) edges)) )
        , ( "nodes", Encode.list (\node -> Encode.object [ ( "id", Encode.string node.key ), ( "width", Encode.int node.width ), ( "height", Encode.int node.height ) ]) nodes )
        , ( "edges", Encode.list (\( from, to ) -> Encode.object [ ( "source", Encode.string from ), ( "target", Encode.string to ) ]) edges )
        ]


canvasNodes : List Placed -> List ( String, Html Msg )
canvasNodes nodes =
    List.map
        (\node ->
            ( node.key
            , Html.node "cds-tile"
                [ attribute "slot" ("node-" ++ node.key), class ("node " ++ node.kind), id node.key ]
                [ Widget.view node.widget ]
            )
        )
        nodes


card : Dict String Hosted -> Sight -> Hosted -> Html Msg
card all sight hosted =
    Html.div
        [ class "cds--css-grid-column cds--sm:col-span-4 cds--md:col-span-8 cds--lg:col-span-8" ]
        [ Html.div
            [ class "cds--tile hosted", id ("w-" ++ Protocol.widgetIdToString hosted.id) ]
            [ Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ]
                [ Html.span [ class "cds--type-heading-compact-01" ] [ Html.text hosted.title ]
                , Html.span [ class "cds--type-label-01 tone-muted" ] [ Html.text hosted.source ]
                ]
            , case sight of
                Seen ->
                    Widget.view (drawn all [] ("w-" ++ Protocol.widgetIdToString hosted.id) hosted)

                Unseen ->
                    Html.node "x-lazy"
                        [ Html.Events.on "lazy-visible" (Decode.succeed (Revealed hosted.id)) ]
                        [ Html.div [] (List.repeat 4 (Html.p [ class "cds--skeleton__text" ] [])) ]
            ]
        ]


screenBody : Dict String Hosted -> WidgetId -> Html Msg
screenBody all widget =
    Maybe.withDefault (Html.text "")
        (Maybe.map
            (\hosted ->
                Widget.view
                    (case drawn all [] ("w-" ++ Protocol.widgetIdToString hosted.id) hosted of
                        Screen screen ->
                            screen.body

                        other ->
                            other
                    )
            )
            (Dict.get (Protocol.widgetIdToString widget) all)
        )


drawn : Dict String Hosted -> List WidgetId -> String -> Hosted -> Widget Msg
drawn all visited scope hosted =
    case hosted.shown of
        Building ->
            Text Muted "собираю…"

        Drawn tree ->
            case
                Decode.decodeValue
                    (Widget.fromWire
                        { scope = scope
                        , press = \path -> Interacted hosted.id path Nothing
                        , submit = \path text -> Interacted hosted.id path (Just text)
                        , embed =
                            \site name ->
                                Maybe.withDefault (Status Widget.Failed ("нет виджета " ++ name))
                                    (Maybe.map
                                        (\embedded ->
                                            if List.member embedded.id (hosted.id :: visited) then
                                                Status Widget.Failed ("виджет " ++ name ++ " встраивает сам себя")

                                            else
                                                Widget.compact (drawn all (hosted.id :: visited) (site ++ "~" ++ name) embedded)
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
            Stack Column [ Status Widget.Failed "виджет не собрался", Code (failureText failure) ]


goalWidget : Goal -> List Agent -> Widget Msg
goalWidget goal agents =
    Stack Column
        [ Text Muted "цель"
        , Label goal.text
        , Text Muted ("агентов: " ++ String.fromInt (List.length agents))
        ]


agentKind : Agent -> Board -> String
agentKind agent board =
    if List.isEmpty (Board.pendingFor agent.id board) then
        "agent"

    else
        "agent needs-you"


agentWidget : Agent -> Board -> Widget Msg
agentWidget agent board =
    let
        positionOf pending =
            Maybe.withDefault 0
                (List.head
                    (List.filterMap
                        (\( index, candidate ) ->
                            if candidate == pending then
                                Just index

                            else
                                Nothing
                        )
                        (List.indexedMap Tuple.pair (Board.queue board))
                    )
                )
    in
    case Board.pendingFor agent.id board of
        (Question decision) :: _ ->
            Stack Column
                [ Label agent.task
                , Status NeedsYou ""
                , Text Normal decision.question
                , Choices (List.map (\option -> { label = option, onPress = Answer decision.id option }) decision.options)
                ]

        (Review diff) :: _ ->
            Stack Column
                [ Label agent.task
                , Status NeedsYou ""
                , Text Normal ("дифф: " ++ diff.claim)
                , Choices
                    [ { label = "Посмотреть", onPress = OpenQueue (positionOf (Review diff)) }
                    , { label = "Принять", onPress = Accept diff.id }
                    ]
                ]

        [] ->
            Stack Column
                [ Label agent.task
                , Status (phaseState agent.phase) (phaseText agent.phase)
                , Stat { label = "токены", value = String.fromInt agent.tokens, tone = Muted }
                ]


phaseState : Phase -> State
phaseState phase =
    case phase of
        Spawned ->
            Queued

        Working _ ->
            Running

        Finished _ ->
            Done

        Board.Failed _ ->
            Widget.Failed


phaseText : Phase -> String
phaseText phase =
    case phase of
        Spawned ->
            ""

        Working working ->
            "шаг " ++ String.fromInt working.step ++ " · " ++ working.doing

        Finished summary ->
            summary

        Board.Failed reason ->
            reason



