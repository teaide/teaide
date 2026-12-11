module Chats exposing (Event(..), Model, Refusal(..), WorkspaceFeedback(..), actionStarted, answered, arrived, back, doIt, place, changed, takeWorkspace, empty, key, modelReady, opened, picked, refused, say, sources, started, togglePanel, workspaceFeedback, workspaceFolder, told, trusted, selectedChat, view, wrote)

{-| The Chats app (the mock-ups G and the phone): every goal and Ask thread as one chat, as the core lists them (`agents.chats`), each with its icon and word, and the chat picked in a column in the middle as the core reads it (`agents.chat`): the person's turns as bubbles, the answers as text, the steps done as one line, the step being taken live, the decision its agent waits on as G's card, a widget made with Pin to home, and a composer at the bottom whose words the core routes (a question to Ask, anything else as the command line routes it). What stops a chat from starting is said in place, with the way out. On a phone the list and the thread are two screens, the thread pushed in from the right with a way back.
-}

import Agents
import Dict exposing (Dict)
import Html exposing (Html)
import Json.Decode as Decode
import Json.Encode as Encode
import Markdown
import Protocol exposing (ChatEntry(..), ChatRow, ChatState(..), ChatThread, ModelSetup(..), QuestionFault(..), SessionRef(..))
import Ui.Chat


{-| What the person's last words did: nothing sent, sent and waiting for the core, or refused, with why.
-}
type Saying
    = Writing
    | Sending String
    | Refused String Refusal


{-| Why the core did not start a chat: no model it can use, a folder it has not trusted with what it would run, or its own words.
-}
type Refusal
    = Unconfigured ModelSetup
    | Untrusted (List String)
    | Said String


{-| What the thread column shows: no chat, a new one, or a chat the core holds and its thread once read.
-}
type Pane
    = Unpicked
    | Fresh Saying
    | Showing { session : SessionRef, thread : Maybe ChatThread, saying : Saying }


type WorkspaceFeedback
    = OpeningWorkspace
    | WorkspaceOpened
    | WorkspaceProblem String


type Arrival
    = NewConversation
    | OpenedWorkspace


{-| The chats the core lists, the pane, the composer's words, and the decisions answered here that the core has not settled yet (decision and choice).
-}
type alias Model =
    { rows : List ChatRow, pane : Pane, panel : Ui.Chat.Panel, arrival : Arrival, draft : String, folder : String, workspaceRequest : Maybe { session : SessionRef, text : String, from : Int }, workspaceStatus : Maybe ( SessionRef, WorkspaceFeedback ), drafts : Dict String String, answering : List ( String, String ) }


{-| What the person did in Chats: picked a chat, went back to the list, started a new chat, wrote in the composer, sent it, answered a decision, pinned a widget to home or took it off, trusted the folder.
-}
type Event
    = Picked SessionRef
    | Back
    | ModelNeeded
    | Started
    | StartedHere
    | Wrote String
    | Sent Protocol.ChatDelivery
    | TogglePanel
    | OpenedDiff Protocol.DiffId
    | OpenWorkspace String
    | WorkspaceFolder String
    | Answered String String
    | OpenedWidget String
    | Pinned String
    | Unpinned String
    | ReviewTrust
    | StopQuestion Protocol.QuestionId
    | StopGoal Protocol.GoalId
    | Trusted (List String)
    | DidIt String


empty : Model
empty =
    { rows = [], pane = Unpicked, panel = Ui.Chat.PanelOpen, arrival = NewConversation, draft = "", folder = "", workspaceRequest = Nothing, workspaceStatus = Nothing, drafts = Dict.empty, answering = [] }


key : SessionRef -> String
key session =
    case session of
        GoalSession goal ->
            "goal:" ++ Protocol.goalIdToString goal.goal

        ThreadSession thread ->
            "thread:" ++ Protocol.conversationIdToString thread.conversation


listSource : String
listSource =
    "mcp:agents/chats?" ++ Encode.encode 0 (Encode.object [])


threadSource : SessionRef -> String
threadSource session =
    "mcp:agents/chat?"
        ++ Encode.encode 0
            (Encode.object
                (case session of
                    GoalSession goal ->
                        [ ( "goal", Encode.string (Protocol.goalIdToString goal.goal) ) ]

                    ThreadSession thread ->
                        [ ( "thread", Encode.string (Protocol.conversationIdToString thread.conversation) ) ]
                )
            )


selectedChat : Model -> Maybe { session : SessionRef, title : String }
selectedChat model =
    case model.pane of
        Showing shown ->
            let
                title =
                    Maybe.withDefault
                        (Maybe.map .title (List.head (List.filter (\row -> row.session == shown.session) model.rows)))
                        (Maybe.map (Just << .title) shown.thread)
            in
            Maybe.map (\words -> { session = shown.session, title = words }) title

        _ ->
            Nothing


sources : Model -> List String
sources model =
    case model.pane of
        Showing shown ->
            [ listSource, threadSource shown.session ]

        Unpicked ->
            [ listSource ]

        Fresh _ ->
            [ listSource ]


changed : { source : String, value : Decode.Value } -> Model -> Maybe Model
changed source model =
    if source.source == listSource then
        Maybe.map (\rows -> { model | rows = rows }) (Result.toMaybe (Decode.decodeValue (Decode.field "chats" (Decode.list Protocol.chatRowDecoder)) source.value))

    else
        case model.pane of
            Showing shown ->
                if source.source == threadSource shown.session then
                    Maybe.map (\thread -> { model | pane = Showing { shown | thread = Just thread } }) (Result.toMaybe (Decode.decodeValue Protocol.chatThreadDecoder source.value))

                else
                    Nothing

            _ ->
                Nothing


picked : SessionRef -> Model -> Model
picked session model =
    let
        kept =
            case model.pane of
                Showing shown ->
                    if shown.session == session then
                        shown.thread

                    else
                        Nothing

                _ ->
                    Nothing
    in
    { model
        | pane = Showing { session = session, thread = kept, saying = Writing }
        , workspaceRequest = Nothing
        , folder = ""
        , draft = Maybe.withDefault "" (Dict.get (key session) model.drafts)
    }


started : Model -> Model
started model =
    { model | pane = Fresh Writing, arrival = NewConversation, draft = "", folder = "", workspaceRequest = Nothing }


arrived : Model -> Model
arrived model =
    { model | pane = Fresh Writing, arrival = OpenedWorkspace }


actionStarted : String -> Model -> Model
actionStarted title model =
    { model | pane = Fresh (Sending title) }


wrote : String -> Model -> Model
wrote text model =
    case model.pane of
        Showing shown ->
            { model | draft = text, drafts = Dict.insert (key shown.session) text model.drafts }

        _ ->
            { model | draft = text }


say : Protocol.ChatDelivery -> Model -> Maybe ( Model, Protocol.Command )
say delivery model =
    let
        text =
            String.trim model.draft

        turning shown =
            { model
                | pane = Showing { shown | saying = Sending text }
                , workspaceRequest = Just { session = shown.session, text = text, from = Maybe.withDefault 0 (Maybe.map (List.length << .entries) shown.thread) }
                , workspaceStatus = Nothing
            }

        sent session =
            Protocol.ChatSay
                { text = text
                , session = session
                , delivery =
                    case ( delivery, model.pane ) of
                        ( Protocol.AfterTurn, Showing shown ) ->
                            case Maybe.map .state shown.thread of
                                Just (ChatWorking _) ->
                                    Just Protocol.AfterTurn
                                Just (ChatNeedsYou asked) ->
                                    if List.isEmpty asked.options then Nothing else Just Protocol.AfterTurn
                                _ ->
                                    Nothing
                        ( Protocol.SendNow, Showing _ ) ->
                            Just Protocol.SendNow
                        _ ->
                            Nothing
                }
    in
    if String.isEmpty text then
        case ( delivery, model.pane ) of
            ( Protocol.SendNow, Showing shown ) ->
                case Maybe.map .state shown.thread of
                    Just (ChatWorking _) ->
                        let
                            number =
                                shown.thread |> Maybe.andThen .queued |> Maybe.andThen List.head |> Maybe.map .number
                        in
                        Just ( model, Protocol.ChatSay { text = "", session = Just shown.session, delivery = Just (Protocol.SendQueued { number = number }) } )

                    _ ->
                        Nothing

            _ ->
                Nothing

    else
        Just
            (case model.pane of
                Showing shown ->
                    case Maybe.map .state shown.thread of
                        Just (ChatNeedsYou asked) ->
                            if List.isEmpty asked.options then
                                ( wrote "" { model | answering = ( Protocol.decisionIdToString asked.decision, text ) :: model.answering }, Protocol.DecisionAnswer { decision = asked.decision, choice = text } )

                            else
                                ( wrote "" (turning shown), sent (Just shown.session) )

                        _ ->
                            ( wrote "" (turning shown), sent (Just shown.session) )

                Unpicked ->
                    ( { model | draft = "", pane = Fresh (Sending text) }, sent Nothing )

                Fresh _ ->
                    ( { model | draft = "", pane = Fresh (Sending text) }, sent Nothing )
            )


workspaceFolder : String -> Model -> Model
workspaceFolder folder model =
    { model | folder = folder }


workspaceFeedback : SessionRef -> WorkspaceFeedback -> Model -> Model
workspaceFeedback session feedback model =
    { model | workspaceStatus = Just ( session, feedback ) }


togglePanel : Model -> Model
togglePanel model =
    { model
        | panel =
            case model.panel of
                Ui.Chat.PanelOpen ->
                    Ui.Chat.PanelClosed
                Ui.Chat.PanelClosed ->
                    Ui.Chat.PanelOpen
    }


opened : SessionRef -> Model -> Model
opened session model =
    let
        showSent text =
            let
                seen = wrote model.draft (picked session model)
            in
            case session of
                GoalSession _ ->
                    { seen | workspaceRequest = Just { session = session, text = text, from = 0 } }
                _ ->
                    seen
    in
    case model.pane of
        Fresh (Sending text) ->
            showSent text

        Showing shown ->
            case shown.saying of
                Sending text ->
                    if shown.session == session then
                        { model | pane = Showing { shown | saying = Writing } }

                    else
                        showSent text

                _ ->
                    model

        _ ->
            model


refused : Refusal -> Model -> Maybe Model
refused refusal model =
    case model.pane of
        Fresh (Sending text) ->
            Just { model | pane = Fresh (Refused text refusal) }

        Showing shown ->
            case shown.saying of
                Sending text ->
                    Just { model | pane = Showing { shown | saying = Refused text refusal } }

                _ ->
                    Nothing

        _ ->
            Nothing


takeWorkspace : Model -> ( Model, Maybe String )
takeWorkspace model =
    case ( model.pane, model.workspaceRequest ) of
        ( Showing shown, Just request ) ->
            if shown.session /= request.session then
                ( model, Nothing )
            else
                let
                    recent =
                        List.reverse
                            (List.drop request.from
                                (Maybe.withDefault [] (Maybe.map .entries shown.thread))
                            )

                    lastWords =
                        List.head (List.filterMap (\entry ->
                            case entry of
                                ChatSaid said -> Just said.text
                                _ -> Nothing
                        ) recent)
                in
                case ( lastWords, List.head recent ) of
                    ( Just text, Just (ChatWorkspaces found) ) ->
                        if text == request.text then
                            ( { model | workspaceRequest = Nothing }, found.direct )
                        else
                            ( model, Nothing )
                    _ ->
                        ( model, Nothing )
        _ ->
            ( model, Nothing )


doIt : String -> Model -> Maybe ( Model, Protocol.Command )
doIt text model =
    case model.pane of
        Showing shown ->
            case shown.session of
                ThreadSession thread ->
                    Just ( { model | pane = Showing { shown | saying = Sending "Do it" } }, Protocol.ChatStart { conversation = thread.conversation, text = text } )

                GoalSession _ ->
                    Nothing

        Unpicked ->
            Nothing

        Fresh _ ->
            Nothing


back : Model -> Model
back model =
    { model | pane = Unpicked }


place : Model -> Maybe SessionRef
place model =
    case model.pane of
        Showing shown ->
            Just shown.session

        Unpicked ->
            Nothing

        Fresh _ ->
            Nothing


modelReady : Model -> Model
modelReady model =
    let
        restored text =
            if String.isEmpty model.draft then
                text

            else
                model.draft
    in
    case model.pane of
        Fresh (Refused text (Unconfigured _)) ->
            { model | pane = Fresh Writing, draft = restored text }

        Showing shown ->
            case shown.saying of
                Refused text (Unconfigured _) ->
                    wrote (restored text) { model | pane = Showing { shown | saying = Writing } }

                _ ->
                    model

        _ ->
            model


told : Model -> Model
told model =
    case model.pane of
        Fresh (Sending _) ->
            { model | pane = Fresh Writing }

        Showing shown ->
            case shown.saying of
                Sending _ ->
                    { model | pane = Showing { shown | saying = Writing } }

                _ ->
                    model

        _ ->
            model


trusted : Model -> Maybe ( Model, Protocol.Command )
trusted model =
    let
        retry saying =
            case saying of
                Refused text (Untrusted _) -> Just text
                Refused text (Unconfigured SetupUntrusted) -> Just text
                _ -> Nothing
    in
    Maybe.andThen
        (\text -> Maybe.map (Tuple.mapFirst (wrote model.draft)) (say Protocol.AfterTurn { model | draft = text }))
        (case model.pane of
            Fresh saying -> retry saying
            Showing shown -> retry shown.saying
            Unpicked -> Nothing
        )


answered : String -> String -> Model -> Model
answered decision choice model =
    { model | answering = ( decision, choice ) :: model.answering }


view : (Event -> msg) -> { chats : Model, home : List String, modelChip : Maybe SessionRef -> Html msg, modelPicker : Html msg, workspace : Maybe SessionRef -> Maybe Ui.Chat.Workspace, files : Protocol.DiffId -> List Protocol.Hunk, here : Maybe Ui.Chat.Workspace } -> List (Html msg)
view event drawn =
    let
        model =
            drawn.chats

        standing state =
            case state of
                ChatNeedsYou _ ->
                    Ui.Chat.NeedsYou

                ChatWorking _ ->
                    Ui.Chat.Working

                ChatDone ->
                    Ui.Chat.Idle

                ChatFailed ->
                    Ui.Chat.Failed

                ChatIdle ->
                    Ui.Chat.Idle

        faultText fault =
            case fault of
                AskNeverCompiled _ ->
                    "its program never compiled"

                AskUnreachable failed ->
                    Agents.modelFaultText failed.fault

                AskExhausted ->
                    "it wrote too many programs without an answer"

                AskUnanswered ->
                    "the model gave no answer"

                AskHoleOpen hole ->
                    "it left a question open: " ++ hole.question

                AskStopped _ ->
                    "it was stopped"

                AskCrashed crashed ->
                    "it broke while it worked: " ++ crashed.reason

        entry found =
            case found of
                ChatSaid said ->
                    Ui.Chat.You said.text

                ChatAnswered answer ->
                    Ui.Chat.Answer (Markdown.view (\_ -> Nothing) answer.text)

                ChatSteps steps ->
                    Ui.Chat.Finished steps.steps

                ChatUnanswered unanswered ->
                    case unanswered.fault of
                        AskStopped { cause } ->
                            case cause of
                                Protocol.PersonStopped ->
                                    Ui.Chat.Stopped

                                _ ->
                                    Ui.Chat.Broke ("Not answered: " ++ faultText unanswered.fault)

                        other ->
                            Ui.Chat.Broke ("Not answered: " ++ faultText other)

                ChatFailedReply failed ->
                    Ui.Chat.Broke failed.reason

                ChatWorkspaces found ->
                    Ui.Chat.WorkspaceChoices
                        { project = found.project
                        , choices = List.map (\target -> { label = target.label, path = target.path, open = event (OpenWorkspace target.path) }) found.choices
                        , folder = model.folder
                        , onFolder = event << WorkspaceFolder
                        , openFolder = event (OpenWorkspace model.folder)
                        }

                ChatEdited edited ->
                    Ui.Chat.Edited
                        { files = drawn.files edited.diff
                        , open = event (OpenedDiff edited.diff)
                        }

                ChatOffered offered ->
                    Ui.Chat.Offer { label = "Do it", onPress = event (DidIt offered.text) }

                ChatMade made ->
                    let
                        name =
                            Protocol.widgetIdToString made.widget

                        tile =
                            "tab:doc:widget:" ++ name
                    in
                    Ui.Chat.Made
                        { widget = name
                        , name = Maybe.withDefault name made.title
                        , open = event (OpenedWidget tile)
                        , pin =
                            Maybe.withDefault (Ui.Chat.OffHome (event (Pinned tile)))
                                (Maybe.map (\_ -> Ui.Chat.OnHome (event (Unpinned tile))) (List.head (List.filter ((==) tile) drawn.home)))
                        }

        stood state =
            case state of
                ChatNeedsYou asked ->
                    let
                        id =
                            Protocol.decisionIdToString asked.decision
                    in
                    Maybe.withDefault
                        [ Ui.Chat.Decision
                            { id = id
                            , question = asked.question
                            , choices = List.map (\option -> { label = option, onPress = event (Answered id option) }) (List.take 3 asked.options)
                            }
                        ]
                        (Maybe.map (\( _, choice ) -> [ Ui.Chat.You choice, Ui.Chat.Doing "Sending your answer" ]) (List.head (List.filter (\( decision, _ ) -> decision == id) model.answering)))

                ChatWorking working ->
                    let
                        step =
                            Maybe.withDefault "Preparing the request" working.step

                        stopping =
                            case ( working.question, selectedChat model ) of
                                ( Just question, _ ) ->
                                    Ui.Chat.Reading { step = step, stop = event (StopQuestion question), stopLabel = "Stop answer" }
                                ( Nothing, Just { session } ) ->
                                    case session of
                                        GoalSession goal -> Ui.Chat.Reading { step = step, stop = event (StopGoal goal.goal), stopLabel = "Stop request" }
                                        ThreadSession _ -> Ui.Chat.Doing step
                                ( Nothing, Nothing ) ->
                                    Ui.Chat.Doing step
                    in
                    [ stopping ]

                ChatDone ->
                    []

                ChatFailed ->
                    []

                ChatIdle ->
                    []

        blocked refusal =
            case refusal of
                Unconfigured (SetupMissing _) ->
                    Ui.Chat.Blocked
                        { title = "No model yet"
                        , body = "Choose a project default to send your message."
                        , snippets = []
                        , way = Just { label = "Set up a model", onPress = event ModelNeeded }
                        }

                Unconfigured (KeyMissing missing) ->
                    Ui.Chat.Blocked { title = missing.variable ++ " is not set", body = "Export it in the shell you start TeaIDE from, then start TeaIDE again.", snippets = [], way = Nothing }

                Unconfigured SetupUntrusted ->
                    Ui.Chat.Blocked
                        { title = "This folder is not trusted yet"
                        , body = "Review what TeaIDE will run before trusting this folder."
                        , snippets = []
                        , way = Just { label = "Review folder trust", onPress = event ReviewTrust }
                        }

                Unconfigured (SetupUnreadable unreadable) ->
                    Ui.Chat.Blocked { title = "The model file needs a look", body = ".teaide/model.json could not be read: " ++ unreadable.report, snippets = [], way = Nothing }

                Unconfigured (ProviderUnknown unknown) ->
                    Ui.Chat.Blocked { title = "The model file needs a look", body = ".teaide/model.json names a provider TeaIDE does not know: " ++ unknown.provider ++ ".", snippets = [], way = Nothing }

                Unconfigured ProviderMissing ->
                    Ui.Chat.Blocked { title = "The model file needs a look", body = ".teaide/model.json names no provider.", snippets = [], way = Nothing }

                Unconfigured CommandMissing ->
                    Ui.Chat.Blocked { title = "The model file needs a look", body = ".teaide/model.json names the command provider but no command.", snippets = [], way = Nothing }

                Untrusted runs ->
                    Ui.Chat.Blocked
                        { title = "This folder is not trusted yet"
                        , body = "TeaIDE has not run anything from this folder yet. Trusting it lets these run on this computer: " ++ String.join ", " runs ++ "."
                        , snippets = []
                        , way = Just { label = "Trust and run", onPress = event (Trusted runs) }
                        }

                Said words ->
                    Ui.Chat.Blocked { title = "Not started", body = words, snippets = [], way = Nothing }

        sayingTurns saying =
            case saying of
                Writing ->
                    []

                Sending text ->
                    [ Ui.Chat.You text, Ui.Chat.Doing "Sending" ]

                Refused text refusal ->
                    [ Ui.Chat.You text, blocked refusal ]

        arrivalWorkspace =
            case model.arrival of
                OpenedWorkspace -> drawn.here
                NewConversation -> Nothing

        invitation =
            case arrivalWorkspace of
                Just workspace ->
                    Ui.Chat.Invitation ("Opened " ++ workspace.name ++ Maybe.withDefault "" (Maybe.map (\checkout -> " · " ++ checkout) workspace.checkout) ++ ". Ask a question about this workspace or start work here.")

                Nothing ->
                    Ui.Chat.Invitation "Ask a question, open a workspace, or tell an agent what to do."

        ( title, turns ) =
            case model.pane of
                Unpicked ->
                    ( "New chat", [ invitation ] )

                Fresh Writing ->
                    ( "New chat", [ invitation ] )

                Fresh saying ->
                    ( "New chat", sayingTurns saying )

                Showing shown ->
                    Maybe.withDefault
                        ( Maybe.withDefault "Chat" (Maybe.map .title (List.head (List.filter (\row -> row.session == shown.session) model.rows))), Ui.Chat.Doing "Opening the chat" :: sayingTurns shown.saying )
                        (Maybe.map
                            (\thread ->
                                ( thread.title
                                , List.map entry
                                    (List.filter
                                        (\found ->
                                            case ( found, shown.saying ) of
                                                ( ChatOffered _, Writing ) ->
                                                    True

                                                ( ChatOffered _, _ ) ->
                                                    False

                                                _ ->
                                                    True
                                        )
                                        thread.entries
                                    )
                                    ++ stood thread.state
                                    ++ sayingTurns shown.saying
                                )
                            )
                            shown.thread
                        )

        currentWorkspace =
            case model.pane of
                Showing shown ->
                    drawn.workspace (Just shown.session)
                _ ->
                    arrivalWorkspace

        navigation =
            case ( selectedChat model, model.workspaceStatus ) of
                ( Just chat, Just ( session, feedback ) ) ->
                    if chat.session == session then
                        [ case feedback of
                            OpeningWorkspace -> Ui.Chat.Doing "Opening workspace"
                            WorkspaceOpened -> Ui.Chat.Invitation "Workspace is open."
                            WorkspaceProblem reason -> Ui.Chat.Broke reason
                        ]
                    else
                        []

                _ ->
                    []

        pickedKey =
            case model.pane of
                Showing shown ->
                    Just (key shown.session)

                _ ->
                    Nothing
    in
    [ Ui.Chat.view
        (case model.pane of
            Unpicked ->
                Ui.Chat.ListShown

            _ ->
                Ui.Chat.ThreadShown model.panel
        )
        { list =
            Ui.Chat.list
                { picked = pickedKey
                , rows = List.map (\row -> { key = key row.session, title = row.title, standing = standing row.state, workspace = drawn.workspace (Just row.session), lastModel = row.lastModel, onPick = event (Picked row.session) }) model.rows
                , onNew = event Started
                , onNewHere = event StartedHere
                , here = drawn.here
                , panel = case model.pane of
                    Unpicked -> Ui.Chat.ListShown
                    _ -> Ui.Chat.ThreadShown model.panel
                , onBack = event Back
                }
        , thread =
            Ui.Chat.thread
                { title = title
                , onBack = event Back
                , onToggle = event TogglePanel
                , panel = model.panel
                , workspace = currentWorkspace
                , turns = turns ++ navigation
                , composer =
                    Ui.Chat.composer
                        { draft = model.draft
                        , model = drawn.modelChip (case model.pane of
                            Showing shown ->
                                Just shown.session

                            _ ->
                                Nothing
                          )
                        , picker = drawn.modelPicker
                        , onInput = \text -> event (Wrote text)
                        , onSend = event (Sent Protocol.AfterTurn)
                        , delivery =
                            case model.pane of
                                Showing shown ->
                                    Maybe.withDefault Ui.Chat.Ordinary
                                        (Maybe.map (\thread ->
                                            let
                                                queued = List.map .text (Maybe.withDefault [] thread.queued)
                                            in
                                            case thread.state of
                                                ChatWorking _ ->
                                                    Ui.Chat.DuringWork queued (event (Sent Protocol.SendNow))
                                                _ ->
                                                    Ui.Chat.WaitingQueue queued
                                        ) shown.thread)
                                _ ->
                                    Ui.Chat.Ordinary
                        }
                }
        }
    ]
