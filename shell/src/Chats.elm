module Chats exposing (Event(..), Model, Refusal(..), answered, back, changed, empty, modelReady, opened, picked, refused, say, sources, started, told, trusted, view, wrote)

{-| The Chats app (the mock-ups G and the phone): every goal and Ask thread as one chat, as the core lists them (`agents.chats`), each with its icon and word, and the chat picked in a column in the middle as the core reads it (`agents.chat`): the person's turns as bubbles, the answers as text, the steps done as one line, the step being taken live, the decision its agent waits on as G's card, a widget made with Pin to home, and a composer at the bottom whose words the core routes (a question to Ask, anything else as the command line routes it). What stops a chat from starting is said in place, with the way out. On a phone the list and the thread are two screens, the thread pushed in from the right with a way back.
-}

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


{-| The chats the core lists, the pane, the composer's words, and the decisions answered here that the core has not settled yet (decision and choice).
-}
type alias Model =
    { rows : List ChatRow, pane : Pane, draft : String, drafts : Dict String String, answering : List ( String, String ) }


{-| What the person did in Chats: picked a chat, went back to the list, started a new chat, wrote in the composer, sent it, answered a decision, pinned a widget to home or took it off, trusted the folder.
-}
type Event
    = Picked SessionRef
    | Back
    | ModelNeeded
    | Started
    | Wrote String
    | Sent
    | Answered String String
    | Pinned String
    | Unpinned String
    | Trusted (List String)


empty : Model
empty =
    { rows = [], pane = Unpicked, draft = "", drafts = Dict.empty, answering = [] }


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
        , draft = Maybe.withDefault "" (Dict.get (key session) model.drafts)
    }


started : Model -> Model
started model =
    { model | pane = Fresh Writing, draft = "" }


wrote : String -> Model -> Model
wrote text model =
    case model.pane of
        Showing shown ->
            { model | draft = text, drafts = Dict.insert (key shown.session) text model.drafts }

        _ ->
            { model | draft = text }


say : Model -> Maybe ( Model, Protocol.Command )
say model =
    let
        text =
            String.trim model.draft

        sent session =
            Protocol.ChatSay { text = text, session = session }
    in
    if String.isEmpty text then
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
                                ( wrote "" { model | pane = Showing { shown | saying = Sending text } }, sent (Just shown.session) )

                        _ ->
                            ( wrote "" { model | pane = Showing { shown | saying = Sending text } }, sent (Just shown.session) )

                Unpicked ->
                    ( { model | draft = "", pane = Fresh (Sending text) }, sent Nothing )

                Fresh _ ->
                    ( { model | draft = "", pane = Fresh (Sending text) }, sent Nothing )
            )


opened : SessionRef -> Model -> Model
opened session model =
    case model.pane of
        Fresh (Sending _) ->
            picked session model

        Showing shown ->
            case shown.saying of
                Sending _ ->
                    if shown.session == session then
                        { model | pane = Showing { shown | saying = Writing } }

                    else
                        picked session model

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


back : Model -> Model
back model =
    { model | pane = Unpicked }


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


trusted : Model -> Model
trusted model =
    case model.pane of
        Fresh (Refused text _) ->
            { model | pane = Fresh Writing, draft = text }

        Showing shown ->
            case shown.saying of
                Refused text _ ->
                    wrote text { model | pane = Showing { shown | saying = Writing } }

                _ ->
                    model

        _ ->
            model


answered : String -> String -> Model -> Model
answered decision choice model =
    { model | answering = ( decision, choice ) :: model.answering }


view : (Event -> msg) -> { chats : Model, home : List String, modelChip : Maybe SessionRef -> Html msg, modelPicker : Html msg } -> List (Html msg)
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
                    Ui.Chat.Done

                ChatFailed ->
                    Ui.Chat.Failed

                ChatIdle ->
                    Ui.Chat.Idle

        faultText fault =
            case fault of
                AskNeverCompiled _ ->
                    "its program never compiled"

                AskUnreachable _ ->
                    "the model could not be reached"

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
                    Ui.Chat.Broke ("Not answered: " ++ faultText unanswered.fault)

                ChatMade made ->
                    let
                        name =
                            Protocol.widgetIdToString made.widget

                        tile =
                            "tab:doc:widget:" ++ name
                    in
                    Ui.Chat.Made
                        { name = name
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
                    [ Ui.Chat.Doing (Maybe.withDefault "Starting" working.step) ]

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
                    Ui.Chat.Blocked { title = "This folder is not trusted yet", body = "TeaIDE reads the project's model file once you trust the folder.", snippets = [], way = Nothing }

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

        invitation =
            Ui.Chat.Invitation "What should we do? Ask about the project, or tell an agent what to change or make."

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
                        (Maybe.map (\thread -> ( thread.title, List.map entry thread.entries ++ stood thread.state ++ sayingTurns shown.saying )) shown.thread)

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
                Ui.Chat.ThreadShown
        )
        { list =
            Ui.Chat.list
                { picked = pickedKey
                , rows = List.map (\row -> { key = key row.session, title = row.title, standing = standing row.state, onPick = event (Picked row.session) }) model.rows
                , onNew = event Started
                }
        , thread =
            Ui.Chat.thread
                { title = title
                , onBack = event Back
                , turns = turns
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
                        , onSend = event Sent
                        }
                }
        }
    ]
