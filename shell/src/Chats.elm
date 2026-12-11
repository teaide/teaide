module Chats exposing (Event(..), Model, Refusal(..), WorkspaceFeedback(..), actionStarted, answered, arrived, attached, back, doIt, place, changed, takeWorkspace, empty, key, modelReady, opened, picked, refused, say, sources, started, togglePanel, trustAsked, trustLater, trustReview, unattached, workspaceFeedback, workspaceFolder, told, trusted, selectedChat, view, wrote)

{-| The Chats app (the mock-ups G, the phone and Chats across projects): every goal and Ask thread as one chat, as the core lists them (`agents.chats`), each with the mark of the model that answered it and where it runs, and the chat picked in a column in the middle as the core reads it (`agents.chat`), read like a conversation: the person's words and pictures as bubbles, the answers as text, each action as one plain line that opens to its output or diff, one live line while it works, the decision its agent waits on as G's card, a widget made with Pin to home, and a composer at the bottom (Attach, the microphone, the model chip and Send) whose words the core routes. What stops a chat from starting is said in place, with the way out; running the project's code is asked in the thread. On a phone the list and the thread are two screens, the thread pushed in from the right with a way back.
-}

import Agents
import Dict exposing (Dict)
import Html exposing (Html)
import Json.Decode as Decode
import Json.Encode as Encode
import Markdown
import Protocol exposing (ChatEntry(..), ChatRow, ChatState(..), ChatThread, ModelSetup(..), QuestionFault(..), SessionRef(..))
import Ui.Chat


{-| The person's words and the files that go with them.
-}
type alias Message =
    { text : String, uploads : List Protocol.ChatUpload }


{-| What the person's last words did: nothing sent, sent and waiting for the core, or refused, with why.
-}
type Saying
    = Writing
    | Sending Message
    | Refused Message Refusal


{-| Why the core did not start a chat: no model it can use, a folder it has not trusted with what it would run and where, or its own words.
-}
type Refusal
    = Unconfigured ModelSetup
    | Untrusted { runs : List String, folder : String }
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


{-| The chats the core lists, the pane, the composer's words and files, and the decisions answered here that the core has not settled yet (decision and choice).
-}
type alias Model =
    { rows : List ChatRow, pane : Pane, panel : Ui.Chat.Panel, arrival : Arrival, draft : String, attached : List Protocol.ChatUpload, folder : String, workspaceRequest : Maybe { session : SessionRef, text : String, from : Int }, workspaceStatus : Maybe ( SessionRef, WorkspaceFeedback ), drafts : Dict String String, answering : List ( String, String ) }


{-| What the person did in Chats: picked a chat, went back to the list, started a new chat, wrote in the composer, attached a file or took one off, sent it, answered a decision, pinned a widget to home or took it off, allowed running the project's code or put it off.
-}
type Event
    = Picked SessionRef
    | Back
    | ModelNeeded
    | Started
    | StartedHere
    | Wrote String
    | Attached Protocol.ChatUpload
    | Unattached Int
    | Sent Protocol.ChatDelivery
    | TogglePanel
    | OpenedDiff Protocol.DiffId
    | OpenWorkspace String
    | WorkspaceFolder String
    | Answered String String
    | OpenedWidget String
    | Pinned String
    | Unpinned String
    | StopQuestion Protocol.QuestionId
    | StopGoal Protocol.GoalId
    | Trusted (List String)
    | DidIt String
    | TrustLater


empty : Model
empty =
    { rows = [], pane = Unpicked, panel = Ui.Chat.PanelOpen, arrival = NewConversation, draft = "", attached = [], folder = "", workspaceRequest = Nothing, workspaceStatus = Nothing, drafts = Dict.empty, answering = [] }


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
    { model | pane = Fresh Writing, arrival = NewConversation, draft = "", attached = [], folder = "", workspaceRequest = Nothing }


arrived : Model -> Model
arrived model =
    { model | pane = Fresh Writing, arrival = OpenedWorkspace }


actionStarted : String -> Model -> Model
actionStarted title model =
    { model | pane = Fresh (Sending { text = title, uploads = [] }) }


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

        message =
            { text = text, uploads = model.attached }

        attachments =
            if List.isEmpty model.attached then
                Nothing

            else
                Just model.attached

        cleared next =
            wrote "" { next | attached = [] }

        turning shown =
            { model
                | pane = Showing { shown | saying = Sending message }
                , workspaceRequest = Just { session = shown.session, text = text, from = Maybe.withDefault 0 (Maybe.map (List.length << .entries) shown.thread) }
                , workspaceStatus = Nothing
            }

        sent session =
            Protocol.ChatSay
                { text = text
                , session = session
                , attachments = attachments
                , delivery =
                    case ( delivery, model.pane ) of
                        ( Protocol.AfterTurn, Showing shown ) ->
                            case Maybe.map .state shown.thread of
                                Just (ChatWorking _) ->
                                    Just Protocol.AfterTurn

                                Just (ChatNeedsYou asked) ->
                                    if List.isEmpty asked.options then
                                        Nothing

                                    else
                                        Just Protocol.AfterTurn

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
                        Just ( model, Protocol.ChatSay { text = "", session = Just shown.session, attachments = Nothing, delivery = Just (Protocol.SendQueued { number = number }) } )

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
                                ( cleared (turning shown), sent (Just shown.session) )

                        _ ->
                            ( cleared (turning shown), sent (Just shown.session) )

                Unpicked ->
                    ( cleared { model | pane = Fresh (Sending message) }, sent Nothing )

                Fresh _ ->
                    ( cleared { model | pane = Fresh (Sending message) }, sent Nothing )
            )


attached : Protocol.ChatUpload -> Model -> Model
attached upload model =
    { model | attached = model.attached ++ [ upload ] }


unattached : Int -> Model -> Model
unattached index model =
    { model | attached = List.take index model.attached ++ List.drop (index + 1) model.attached }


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
                seen =
                    wrote model.draft (picked session model)
            in
            case session of
                GoalSession _ ->
                    { seen | workspaceRequest = Just { session = session, text = text, from = 0 } }

                _ ->
                    seen
    in
    case model.pane of
        Fresh (Sending message) ->
            showSent message.text

        Showing shown ->
            case shown.saying of
                Sending message ->
                    if shown.session == session then
                        { model | pane = Showing { shown | saying = Writing } }

                    else
                        showSent message.text

                _ ->
                    model

        _ ->
            model


refused : Refusal -> Model -> Maybe Model
refused refusal model =
    case model.pane of
        Fresh (Sending message) ->
            Just { model | pane = Fresh (Refused message refusal) }

        Showing shown ->
            case shown.saying of
                Sending message ->
                    Just { model | pane = Showing { shown | saying = Refused message refusal } }

                _ ->
                    Nothing

        _ ->
            Nothing


trustAsked : { runs : List String, folder : String } -> Model -> Maybe Model
trustAsked asked model =
    let
        asking saying =
            case saying of
                Sending message ->
                    Just (Refused message (Untrusted asked))

                Refused message (Unconfigured SetupUntrusted) ->
                    Just (Refused message (Untrusted asked))

                Refused message (Untrusted _) ->
                    Just (Refused message (Untrusted asked))

                _ ->
                    Nothing
    in
    case model.pane of
        Fresh saying ->
            Maybe.map (\next -> { model | pane = Fresh next }) (asking saying)

        Showing shown ->
            Maybe.map (\next -> { model | pane = Showing { shown | saying = next } }) (asking shown.saying)

        Unpicked ->
            Nothing


trustLater : Model -> Model
trustLater model =
    let
        restored message next =
            wrote (String.trim (message.text ++ " " ++ model.draft)) { next | attached = message.uploads ++ model.attached }
    in
    case model.pane of
        Fresh (Refused message (Untrusted _)) ->
            restored message { model | pane = Fresh Writing }

        Showing shown ->
            case shown.saying of
                Refused message (Untrusted _) ->
                    restored message { model | pane = Showing { shown | saying = Writing } }

                _ ->
                    model

        _ ->
            model


trustReview : Model -> Maybe Protocol.Command
trustReview model =
    let
        review saying session =
            case saying of
                Refused _ (Unconfigured SetupUntrusted) ->
                    Just (Protocol.TrustReview { session = session })

                _ ->
                    Nothing
    in
    case model.pane of
        Fresh saying ->
            review saying Nothing

        Showing shown ->
            review shown.saying (Just shown.session)

        Unpicked ->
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
                        List.head
                            (List.filterMap
                                (\entry ->
                                    case entry of
                                        ChatSaid said ->
                                            Just said.text

                                        _ ->
                                            Nothing
                                )
                                recent
                            )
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
                    Just ( { model | pane = Showing { shown | saying = Sending { text = "Do it", uploads = [] } } }, Protocol.ChatStart { conversation = thread.conversation, text = text } )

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
        restored message next =
            if String.isEmpty model.draft then
                wrote message.text { next | attached = message.uploads }

            else
                next
    in
    case model.pane of
        Fresh (Refused message (Unconfigured _)) ->
            restored message { model | pane = Fresh Writing }

        Showing shown ->
            case shown.saying of
                Refused message (Unconfigured _) ->
                    restored message { model | pane = Showing { shown | saying = Writing } }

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
                Refused message (Untrusted _) ->
                    Just message

                Refused message (Unconfigured SetupUntrusted) ->
                    Just message

                _ ->
                    Nothing
    in
    Maybe.andThen
        (\message -> Maybe.map (Tuple.mapFirst (\next -> wrote model.draft { next | attached = model.attached })) (say Protocol.AfterTurn { model | draft = message.text, attached = message.uploads }))
        (case model.pane of
            Fresh saying ->
                retry saying

            Showing shown ->
                retry shown.saying

            Unpicked ->
                Nothing
        )


answered : String -> String -> Model -> Model
answered decision choice model =
    { model | answering = ( decision, choice ) :: model.answering }


view :
    (Event -> msg)
    ->
        { chats : Model
        , home : List String
        , modelChip : Maybe SessionRef -> Html msg
        , modelPicker : Html msg
        , chosen : SessionRef -> Maybe Protocol.ConfiguredModel
        , workspace : Maybe SessionRef -> Maybe Ui.Chat.Workspace
        , files : Protocol.DiffId -> List Protocol.Hunk
        , here : Maybe Ui.Chat.Workspace
        }
    -> List (Html msg)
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

        mark row =
            let
                named model_ =
                    let
                        lowered =
                            String.toLower model_

                        program =
                            lowered |> String.words |> List.head |> Maybe.withDefault "" |> String.split "/" |> List.reverse |> List.head |> Maybe.withDefault ""
                    in
                    if program == "codex" || String.startsWith "gpt-" lowered then
                        Ui.Chat.Brand { brand = "openai", model = model_ }

                    else if program == "claude" || String.startsWith "claude-" lowered then
                        Ui.Chat.Brand { brand = "claude", model = model_ }

                    else if String.startsWith "qwen" lowered then
                        Ui.Chat.Brand { brand = "qwen", model = model_ }

                    else
                        Ui.Chat.Plain
            in
            case drawn.chosen row.session of
                Just (Protocol.CodexModel chosen) ->
                    Ui.Chat.Brand { brand = "openai", model = chosen.model }

                Just (Protocol.ClaudeModel chosen) ->
                    Ui.Chat.Brand { brand = "claude", model = chosen.model }

                Just (Protocol.AnthropicModel chosen) ->
                    Ui.Chat.Brand { brand = "claude", model = chosen.model }

                Just (Protocol.ReplayModel _) ->
                    Ui.Chat.Plain

                Nothing ->
                    Maybe.withDefault Ui.Chat.Plain (Maybe.map named row.lastModel)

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

        kept attachments =
            List.map (\attachment -> { name = attachment.name, media = attachment.media, picture = Ui.Chat.Kept attachment.file }) (Maybe.withDefault [] attachments)

        drafted uploads =
            List.map (\upload -> { name = upload.name, media = upload.media, picture = Ui.Chat.Drafted upload.data }) uploads

        acted action =
            case action of
                Protocol.ActionRead read ->
                    { verb = "Read"
                    , target = read.path
                    , result =
                        Maybe.withDefault "read"
                            (Maybe.map
                                (\lines ->
                                    if lines == 1 then
                                        "1 line"

                                    else
                                        String.fromInt lines ++ " lines"
                                )
                                read.lines
                            )
                    , output = ""
                    }

                Protocol.ActionSearched searched ->
                    { verb = "Searched"
                    , target = "\"" ++ searched.pattern ++ "\""
                    , result =
                        if searched.matches == 1 then
                            "1 match"

                        else
                            String.fromInt searched.matches ++ " matches"
                    , output = ""
                    }

                Protocol.ActionRan ran ->
                    { verb = "Ran"
                    , target = ran.command
                    , result =
                        case ran.outcome of
                            Protocol.RanDone done ->
                                if done.seconds < 1 then
                                    "done"

                                else
                                    "done in " ++ String.fromInt (round done.seconds) ++ " s"

                            Protocol.RanFailed failed ->
                                "failed, exit " ++ String.fromInt failed.code
                    , output = ran.output
                    }

        entry found =
            case found of
                ChatSaid said ->
                    Ui.Chat.You { text = said.text, attached = kept said.attachments }

                ChatAnswered answer ->
                    Ui.Chat.Answer (Markdown.view (\_ -> Nothing) answer.text)

                ChatActed done ->
                    Ui.Chat.Acted (acted done.action)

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
                        (Maybe.map (\( _, choice ) -> [ Ui.Chat.You { text = choice, attached = [] }, Ui.Chat.Doing "Sending your answer" ]) (List.head (List.filter (\( decision, _ ) -> decision == id) model.answering)))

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
                                        GoalSession goal ->
                                            Ui.Chat.Reading { step = step, stop = event (StopGoal goal.goal), stopLabel = "Stop request" }

                                        ThreadSession _ ->
                                            Ui.Chat.Doing step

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
                    Ui.Chat.Doing "Asking to run code from this project"

                Unconfigured (SetupUnreadable unreadable) ->
                    Ui.Chat.Blocked { title = "The model file needs a look", body = ".teaide/model.json could not be read: " ++ unreadable.report, snippets = [], way = Nothing }

                Unconfigured (ProviderUnknown unknown) ->
                    Ui.Chat.Blocked { title = "The model file needs a look", body = ".teaide/model.json names a provider TeaIDE does not know: " ++ unknown.provider ++ ".", snippets = [], way = Nothing }

                Unconfigured ProviderMissing ->
                    Ui.Chat.Blocked { title = "The model file needs a look", body = ".teaide/model.json names no provider.", snippets = [], way = Nothing }

                Unconfigured CommandMissing ->
                    Ui.Chat.Blocked { title = "The model file needs a look", body = ".teaide/model.json names the command provider but no command.", snippets = [], way = Nothing }

                Untrusted asked ->
                    Ui.Chat.Trust
                        { project = Maybe.withDefault "this project" (Maybe.map .name drawn.here)
                        , folder = asked.folder
                        , runs = asked.runs
                        , allow = event (Trusted asked.runs)
                        , later = event TrustLater
                        }

                Said words ->
                    Ui.Chat.Blocked { title = "Not started", body = words, snippets = [], way = Nothing }

        sayingTurns saying =
            case saying of
                Writing ->
                    []

                Sending message ->
                    [ Ui.Chat.You { text = message.text, attached = drafted message.uploads }, Ui.Chat.Doing "Sending" ]

                Refused message refusal ->
                    [ Ui.Chat.You { text = message.text, attached = drafted message.uploads }, blocked refusal ]

        arrivalWorkspace =
            case model.arrival of
                OpenedWorkspace ->
                    drawn.here

                NewConversation ->
                    Nothing

        invitation =
            case arrivalWorkspace of
                Just workspace ->
                    Ui.Chat.Invitation ("Opened " ++ workspace.name ++ ". Ask a question about this workspace or start work here.")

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
                            OpeningWorkspace ->
                                Ui.Chat.Doing "Opening workspace"

                            WorkspaceOpened ->
                                Ui.Chat.Invitation "Workspace is open."

                            WorkspaceProblem reason ->
                                Ui.Chat.Broke reason
                        ]

                    else
                        []

                _ ->
                    []

        pickedSession =
            case model.pane of
                Showing shown ->
                    Just shown.session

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
                { picked = Maybe.map key pickedSession
                , rows = List.map (\row -> { key = key row.session, title = row.title, standing = standing row.state, workspace = drawn.workspace (Just row.session), mark = mark row, onPick = event (Picked row.session) }) model.rows
                , onNew = event Started
                , onNewHere = event StartedHere
                , here = drawn.here
                , panel =
                    case model.pane of
                        Unpicked ->
                            Ui.Chat.ListShown

                        _ ->
                            Ui.Chat.ThreadShown model.panel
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
                        , attached = drafted model.attached
                        , model = drawn.modelChip pickedSession
                        , picker = drawn.modelPicker
                        , onInput = \text -> event (Wrote text)
                        , onSend = event (Sent Protocol.AfterTurn)
                        , onAttach = event << Attached
                        , onRemove = event << Unattached
                        , runs = currentWorkspace
                        , delivery =
                            case model.pane of
                                Showing shown ->
                                    Maybe.withDefault Ui.Chat.Ordinary
                                        (Maybe.map
                                            (\thread ->
                                                let
                                                    queued =
                                                        List.map .text (Maybe.withDefault [] thread.queued)
                                                in
                                                case thread.state of
                                                    ChatWorking _ ->
                                                        Ui.Chat.DuringWork queued (event (Sent Protocol.SendNow))

                                                    _ ->
                                                        Ui.Chat.WaitingQueue queued
                                            )
                                            shown.thread
                                        )

                                _ ->
                                    Ui.Chat.Ordinary
                        }
                }
        }
    ]
