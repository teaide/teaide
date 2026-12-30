module Chats exposing (AddressAct(..), BringAct(..), Chat, Event(..), Lookup(..), Model, Recipient(..), Refusal(..), RoomAct, Roster, Route(..), Seat(..), WidgetDrawing(..), WorkspaceFeedback(..), actionStarted, addressing, aged, agent, answerRefused, answered, answering, attached, back, besideShown, bring, browsed, called, changeShown, changed, chatKey, commandShown, chatOf, consentFor, dictated, doIt, elsewhere, empty, findable, first, groomPicked, heardIn, heardOnly, inSurface, key, landed, listed, looked, lookup, markedOf, mentionShut, missingWords, modelReady, offered, offersAsked, openWithToggled, opened, helperShown, helperStopping, outputShown, permitted, picked, place, placeRefused, placing, readAgents, reconnected, refused, remoteFolder, removalAsked, removed, requeue, returned, returning, roomOffered, roomed, roster, route, routed, routedModel, say, sayNow, selectedChat, shownKey, shut, skipping, sources, started, startedIn, stayed, surfaceAnswered, reviewRefused, surfaceFocus, surfaceWidth, surfaced, switches, takeWorkspace, togglePanel, told, transcribed, trustAsked, trustLater, trustReview, trusted, typed, unattached, unheard, view, waitingAsked, worded, working, workspaceFeedback, wrote)

{-| The Chats app (the mock-ups G, the phone and Chats across projects): every goal and Ask thread as one chat, as the core lists them (`agents.chats`), grouped by project as folders (General first, then this project and the projects opened here, from `agents.projects`), each chat with the mark of the model that answered it and the checkout it runs in, and the chat picked in a column in the middle as the core reads it (`agents.chat`), read like a conversation: the person's words and pictures as bubbles, the answers as text, each action as one plain line that opens to its output or diff, one live line while it works, the decision its agent waits on as G's card, a widget made with Pin to home, and a composer at the bottom (Attach, the microphone, the model chip and Send) whose words the core routes. **New chat** at the top starts in General, and the model moves it into a project when its work is that project's; **Change** under the composer picks the checkout its next turns run in. What stops a chat from starting is said in place, with the way out; running the project's code is asked in the thread, naming the agent's commands. On a phone the list and the thread are two screens, the thread pushed in from the right with a way back.
-}

import Answers
import Agents
import Dict exposing (Dict)
import FolderFacts
import Html exposing (Html)
import Json.Decode as Decode
import Json.Encode as Encode
import Markdown
import Place
import Protocol exposing (ChatEntry(..), ChatRow, ChatState(..), ChatThread, ModelSetup(..), QuestionFault(..), SessionRef(..))
import Steps
import Suggestion
import Surface
import Trail
import Ui.Answer
import Ui.Chat
import Ui.Editor
import Ui.Find
import Ui.Groom
import Ui.ModelSettings
import Ui.Os
import Ui.Helpers
import Ui.Running
import Unified
import Waited


{-| The person's words and the files that go with them.
-}
type alias Message =
    { text : String, uploads : List Protocol.ChatUpload }


{-| What the person's last words did: nothing sent, sent and waiting for the core, sent as a new chat's first message its thread does not show yet, or refused, with why.
-}
type Saying
    = Writing
    | Sending Message
    | Starting Message
    | Refused Message Refusal


{-| Why the core did not start a chat: no model it can use, a folder it has not trusted with what it would run and where, a project whose core did not open, or its own words.
-}
type Refusal
    = Unconfigured ModelSetup
    | Untrusted { runs : List String, folder : String }
    | Unopened { key : String, project : String, cause : Protocol.UnopenedCause, report : String }
    | Said String


{-| Where a new chat starts: General (New chat at the top; the model moves it when the work is a project's), this project, or a project's folder.
-}
type Target
    = General
    | Here
    | Into String


{-| What the thread column shows: no chat, a new one with where it goes, or a chat the core holds with its thread and its changes once read (with whether they are reviewed or trusted), and the editor surface beside it when open.
-}
type Pane
    = Unpicked
    | Fresh { target : Target, saying : Saying }
    | Showing { session : SessionRef, project : String, thread : Maybe ChatThread, saying : Saying, changes : Maybe Protocol.ChatChanges, surface : Maybe Surface.Model }


{-| A chat as the window names it: the key of the project it is in and its session there.
-}
type alias Chat =
    { project : String, session : SessionRef }


{-| Something a project's core gave a number, such as a question: another project's core gives the same numbers to its own.
-}
type alias Numbered =
    { project : String, number : String }


{-| Who looks at the chats: one of the computer's own people, or a guest of a project's chats or of one chat, with the line they read while there is no chat to be in. A guest starts no chat; a guest of one chat sees no list.
-}
type Seat
    = AtHome
    | GuestOfProject String
    | GuestOfChat String


{-| A chat looked up by its key: in the list, not in it, or the list not read yet.
-}
type Lookup
    = Listed Chat
    | NotListed
    | Unread


{-| Which core a chat's commands go to: this window's own, or the core of the project with this key.
-}
type Route
    = InWindow
    | InProject String


type WorkspaceFeedback
    = OpeningWorkspace
    | WorkspaceProblem String


type Arrival
    = NewConversation
    | OpenedWorkspace


{-| The projects a chat can be in, as the core lists them: each with its checkouts, which one is this core's, and the person's home folder for showing paths with `~`.
-}
type alias Projects =
    { listed : List Protocol.ChatProject, this : String, home : String }


{-| The draft split where dictated words go.
-}
type alias Caret =
    { before : String, after : String }


{-| Dictation in the composer: none, asking the core which recogniser to use (with what the browser has), hearing with the browser's recogniser, streaming a take to the core (its id once the microphone opened), waiting for the take's whole words, or why it cannot listen.
-}
type Dictation
    = Silent
    | Preparing Caret Ui.Chat.Ear
    | Hearing Caret
    | Recording Caret (Maybe String)
    | Transcribing Caret String
    | Unable String


{-| Whether the Change menu under the composer is open.
-}
type Menu
    = MenuShut
    | MenuShown


{-| What is open over a room's thread: nothing, Reassign (or Assign…) for a task with the lease seen and the agent picked, or an agent's card.
-}
type RoomSheet
    = RoomBare
    | Giving { task : Int, lease : Maybe Int, agent : Maybe String }
    | Carded String


{-| Whether the @ picker may open over the composer: as the draft's @word asks, with the row the arrow keys point at, or shut by Escape for the @word after this text.
-}
type Mention
    = Offering Int
    | ShutAfter String


{-| Who the composer's words go to in a room: one of its agents, by its key, or everyone here, as the plan shares the work out.
-}
type Recipient
    = ToAgent String
    | ToEveryone


{-| What the person did with the To chip and the @ picker: pointed at a row of the chip's list (opening it), moved its pointer by a step, picked who answers, shut the list, or moved the @ picker's pointer by a step.
-}
type AddressAct
    = ToPointed Int
    | ToStepped Int
    | ToPicked Recipient
    | ToShut
    | MentionStepped Int


{-| The chat on show as Share → Agents lists it: the project it works in, the agents here (with the lane owner of each in a room), and the project's set-up agents not in it yet with what adding one does.
-}
type alias Roster msg =
    { project : String
    , here : List { face : Ui.Os.Face, name : String, lane : Maybe String, runs : Protocol.AgentRuns, brought : Maybe { device : String, skills : List String, state : Protocol.BroughtState, onPause : msg, onResume : msg, onRemove : msg } }
    , callable : List { face : Ui.Os.Face, name : String, runs : Protocol.AgentRuns, onAdd : msg }
    , bringing : Maybe { device : Maybe String, offers : List Protocol.AgentOffer, rules : Protocol.RoomAgents, terms : Protocol.BroughtTerms, runtime : Maybe Protocol.BroughtRuntime }
    , onBring : BringAct -> msg
    }


{-| What this person's own device offers to bring into the chat on show, the room's rule for brought agents, and the terms and runtime picked so far.
-}
type alias Brings =
    { offered : Maybe { conversation : Protocol.ConversationId, device : Maybe String, offers : List Protocol.AgentOffer, rules : Protocol.RoomAgents }, terms : Protocol.BroughtTerms, runtime : Maybe Protocol.BroughtRuntime }


{-| What the person did about brought agents: the room's owner set the rule, a guest set her terms or picked a runtime and brought it, or either paused, let work again or removed one.
-}
type BringAct
    = Ruled Protocol.RoomAgents
    | Termed Protocol.BroughtTerms
    | RuntimePicked Protocol.BroughtRuntime
    | Bring
    | PausedBrought String Protocol.BroughtState
    | RemovedBrought String


{-| What the person did in a room: showed or hid a checkpoint's git, opened Reassign for a task, picked its agent, gave it, opened an agent's card, closed a sheet, set an agent's roles or narrowed them here.
-}
type RoomAct
    = GitToggled String
    | GiveOpened { task : Int, lease : Maybe Int }
    | GivePicked String
    | Gave String
    | CardOpened String
    | SheetClosed
    | RolesSet { agent : String, roles : List Protocol.RoomRole }
    | Narrowed { agent : String, allowed : Maybe (List Protocol.RoomRole) }
    | ServingStopped String


{-| The chats of every project the window lists, the projects they can be in, the pane, the composer's words and files, the Change menu and the core's last refusal of a change, the decisions answered here that the core has not settled yet (decision and choice), the chat and draft Back to chat returns to after a project opened from it, the agents the project last read has set up, the @ picker, and who answers in each room chat with the To chip's list, the chat whose deletion is asked, and those deleted here that the core still lists.
-}
type alias Model =
    { rows : List ChatRow, projects : Maybe Projects, pane : Pane, waited : Waited.Waited, running : Maybe Running, helpers : { open : List Numbered, stopping : List Numbered }, panel : Ui.Chat.Panel, arrival : Arrival, draft : String, attached : List Protocol.ChatUpload, workspaceRequest : Maybe { session : SessionRef, text : String, from : Int }, workspaceStatus : Maybe ( SessionRef, WorkspaceFeedback ), drafts : Dict String String, answers : Answers.Answers Numbered, menu : Menu, refusal : Maybe String, return : Maybe { chat : Chat, draft : String }, dictation : Dictation, openWith : Maybe String, beside : Maybe String, roomSheet : RoomSheet, gits : List String, stopped : List String, callable : List Protocol.CallableAgent, mention : Mention, bringing : Brings, to : Dict String Recipient, toList : Ui.Chat.ToList, heard : Dict String String, removing : Maybe String, leaving : List String, picks : Dict ( String, Int ) Int }


{-| The commands the answer under way runs now, those the person ends with how long each had run at the press, and those whose output or whole line is open, by key.
-}
type alias Running =
    { question : Protocol.QuestionId, commands : List Protocol.LiveCommand, ending : Dict String Float, outputs : List String, lines : List String }


{-| What the person did in Chats: picked a chat, went back to the list, started a new chat (anywhere, or in a project's folder), wrote in the composer, attached a file or took one off, sent it, answered a decision, pinned a widget to home or took it off, opened or closed Change and picked where the chat runs, kept a chat in General, allowed running the project's code or put it off, called an agent into the room by name, shut the @ picker, chose who answers, asked to delete a chat, kept it or deleted it (with the element that takes the focus).
-}
type Event
    = Picked Chat
    | Back
    | RemovalAsked String
    | RemovalKept String
    | Removed { project : String, conversation : Protocol.ConversationId, focus : String }
    | ModelNeeded
    | ModelSwitch (Maybe SessionRef)
    | Started
    | StartedIn String
    | Wrote String
    | Attached Protocol.ChatUpload
    | Unattached Int
    | Sent Protocol.ChatDelivery
    | TogglePanel
    | Surfaced Surface.Opening
    | InSurface Surface.Msg
    | OpenWorkspace String
    | Answered String String
    | OpenedWidget String
    | UndidWidget Protocol.QuestionId Protocol.WidgetId
    | KeptWidgetPreview Protocol.QuestionId Protocol.WidgetRevision
    | RevisedWidgetPreview
    | Pinned String
    | Unpinned String
    | StopQuestion Protocol.QuestionId
    | SkippedCommand Protocol.QuestionId String
    | HelperShown Protocol.QuestionId Ui.Helpers.Fold
    | StopHelper Protocol.QuestionId
    | OutputShown String Ui.Running.Extent
    | CommandShown String Ui.Running.Extent
    | StopGoal Protocol.GoalId
    | ContinueGoal Protocol.GoalId Int
    | Trusted (List String)
    | RunAnswered Protocol.DecisionId Protocol.RunReply
    | CapabilityAnswered Protocol.DecisionId Protocol.CapabilityReply
    | ReviewConsent Route Protocol.ConsentId
    | ChangeOpened
    | ChangeClosed
    | Placed Protocol.PlaceChange
    | DidIt String
    | SaidNow String
    | TrustLater
    | Dictated Ui.Chat.Dictated
    | OpenWith String
    | OpenedWith { widget : String, subject : Protocol.ChatSubject }
    | AlwaysWith (Maybe String)
    | BesideClosed
    | Requeued Protocol.ChatDelivery
    | Roomed RoomAct
    | Called String
    | MentionShut
    | Bringing BringAct
    | Addressing AddressAct
    | GroomPicked Protocol.GroomId Int Int
    | GroomStepped Protocol.Groom Protocol.GroomStep


empty : Model
empty =
    { rows = [], projects = Nothing, pane = Unpicked, waited = Waited.none, running = Nothing, helpers = { open = [], stopping = [] }, panel = Ui.Chat.PanelOpen, arrival = NewConversation, draft = "", attached = [], workspaceRequest = Nothing, workspaceStatus = Nothing, drafts = Dict.empty, answers = Answers.none, menu = MenuShut, refusal = Nothing, return = Nothing, dictation = Silent, openWith = Nothing, beside = Nothing, roomSheet = RoomBare, gits = [], stopped = [], callable = [], mention = Offering 0, bringing = { offered = Nothing, terms = { sight = Protocol.SightThisChat, requests = Protocol.RequestsAskMe, skills = Protocol.SkillsUsedNotShown, spend = 50000, joining = Just Protocol.JoiningSummary }, runtime = Nothing }, to = Dict.empty, toList = Ui.Chat.ToShut, heard = Dict.empty, removing = Nothing, leaving = [], picks = Dict.empty }


roomed : RoomAct -> Model -> ( Model, Maybe Protocol.Command )
roomed act model =
    let
        calling tool fields =
            Maybe.andThen
                (\chat ->
                    case chat.session of
                        ThreadSession { conversation } ->
                            let
                                thread =
                                    Protocol.conversationIdToString conversation
                            in
                            Just
                                (Protocol.ToolCall
                                    { call = "room:" ++ tool ++ ":" ++ thread
                                    , integration = "room"
                                    , tool = tool
                                    , arguments = Encode.object (( "thread", Encode.string thread ) :: fields)
                                    }
                                )

                        GoalSession _ ->
                            Nothing
                )
                (selectedChat model)

        roles all =
            Encode.list
                (\role ->
                    Encode.string
                        (case role of
                            Protocol.RoomBuilder ->
                                "builder"

                            Protocol.RoomAnswerer ->
                                "answerer"

                            Protocol.RoomReviewer ->
                                "reviewer"

                            Protocol.RoomTester ->
                                "tester"
                        )
                )
                all
    in
    case act of
        GitToggled checkpoint ->
            ( { model
                | gits =
                    if List.member checkpoint model.gits then
                        List.filter ((/=) checkpoint) model.gits

                    else
                        checkpoint :: model.gits
              }
            , Nothing
            )

        GiveOpened task ->
            ( { model | roomSheet = Giving { task = task.task, lease = task.lease, agent = Nothing } }, Nothing )

        GivePicked agentKey ->
            case model.roomSheet of
                Giving giving ->
                    ( { model | roomSheet = Giving { giving | agent = Just agentKey } }, Nothing )

                _ ->
                    ( model, Nothing )

        Gave agentKey ->
            case model.roomSheet of
                Giving giving ->
                    ( { model | roomSheet = RoomBare }
                    , calling "give"
                        ([ ( "task", Encode.int giving.task ), ( "agent", Encode.string agentKey ) ]
                            ++ Maybe.withDefault [] (Maybe.map (\lease -> [ ( "lease", Encode.int lease ) ]) giving.lease)
                        )
                    )

                _ ->
                    ( model, Nothing )

        CardOpened agentKey ->
            ( { model | roomSheet = Carded agentKey }, Nothing )

        SheetClosed ->
            ( { model | roomSheet = RoomBare }, Nothing )

        RolesSet set ->
            ( model, calling "roles" [ ( "agent", Encode.string set.agent ), ( "roles", roles set.roles ) ] )

        Narrowed narrowed ->
            ( model, calling "narrow" (( "agent", Encode.string narrowed.agent ) :: Maybe.withDefault [] (Maybe.map (\allowed -> [ ( "allowed", roles allowed ) ]) narrowed.allowed)) )

        ServingStopped name ->
            ( { model | stopped = name :: model.stopped }
            , Just (Protocol.ToolCall { call = "serving:stop:" ++ name, integration = "terminal", tool = "stop_process", arguments = Encode.object [ ( "name", Encode.string name ) ] })
            )


openWithToggled : String -> Model -> Model
openWithToggled path model =
    { model
        | openWith =
            if model.openWith == Just path then
                Nothing

            else
                Just path
    }


besideShown : Maybe String -> Model -> Model
besideShown widget model =
    { model | beside = widget, openWith = Nothing }


key : SessionRef -> String
key session =
    case session of
        GoalSession goal ->
            "goal:" ++ Protocol.goalIdToString goal.goal

        ThreadSession thread ->
            "thread:" ++ Protocol.conversationIdToString thread.conversation


chatKey : { a | project : String, session : SessionRef } -> String
chatKey chat =
    case chat.session of
        GoalSession _ ->
            key chat.session ++ "@" ++ chat.project

        ThreadSession _ ->
            key chat.session


listSource : String
listSource =
    "mcp:agents/window?" ++ Encode.encode 0 (Encode.object [])


projectsSource : String
projectsSource =
    "mcp:agents/projects?" ++ Encode.encode 0 (Encode.object [])


routeOf : Model -> String -> Route
routeOf model project =
    Maybe.withDefault InWindow
        (Maybe.andThen
            (\projects ->
                if String.isEmpty project || project == projects.this then
                    Nothing

                else
                    Just (InProject project)
            )
            model.projects
        )


route : Model -> Route
route model =
    case model.pane of
        Showing shown ->
            routeOf model shown.project

        Fresh pending ->
            Maybe.withDefault InWindow (Maybe.map (routeOf model) (targetKey pending.target model))

        Unpicked ->
            InWindow


remoteFolder : Model -> String -> Maybe String
remoteFolder model project =
    model.projects
        |> Maybe.andThen (\projects -> List.head (List.filter (\found -> found.key == project) projects.listed))
        |> Maybe.map .folder


targetKey : Target -> Model -> Maybe String
targetKey target model =
    Maybe.andThen
        (\projects ->
            case target of
                General ->
                    Maybe.map .key (List.head (List.filter (\project -> project.kind == Protocol.GeneralProject) projects.listed))

                Here ->
                    Just projects.this

                Into folder ->
                    Maybe.map .key (List.head (List.filter (\project -> project.folder == folder) projects.listed))
        )
        model.projects


chatConsent : Model -> Maybe { route : Route, consent : Protocol.ChatConsent }
chatConsent model =
    case model.pane of
        Showing shown ->
            Maybe.map (\consent -> { route = routeOf model shown.project, consent = consent }) (Maybe.andThen .consent shown.thread)

        _ ->
            Nothing

consentFor : String -> Protocol.ConsentId -> Model -> Maybe Protocol.ChatConsent
consentFor project id model =
    Maybe.andThen
        (\pending ->
            if pending.route == InProject project && pending.consent.consent == id then
                Just pending.consent

            else
                Nothing
        )
        (chatConsent model)


chatSource : String -> Model -> { a | project : String, session : SessionRef } -> String
chatSource tool model chat =
    let
        local =
            "mcp:agents/"
                ++ tool
                ++ "?"
                ++ Encode.encode 0
                    (Encode.object
                        (case chat.session of
                            GoalSession goal ->
                                [ ( "goal", Encode.string (Protocol.goalIdToString goal.goal) ) ]

                            ThreadSession thread ->
                                [ ( "thread", Encode.string (Protocol.conversationIdToString thread.conversation) ) ]
                        )
                    )
    in
    case routeOf model chat.project of
        InWindow ->
            local

        InProject project ->
            "relay:" ++ Encode.encode 0 (Encode.object [ ( "project", Encode.string project ), ( "source", Encode.string local ) ])


routedModel : Model -> Protocol.Command -> Protocol.Command
routedModel model command =
    case ( route model, command ) of
        ( InProject project, Protocol.ModelSettings { session } ) ->
            case session of
                Nothing ->
                    Protocol.ChatRelay { project = project, command = Protocol.encodeCommand command }

                Just _ ->
                    routed model command

        ( InProject project, Protocol.ModelConfigure _ ) ->
            Protocol.ChatRelay { project = project, command = Protocol.encodeCommand command }

        _ ->
            routed model command


routed : Model -> Protocol.Command -> Protocol.Command
routed model command =
    case ( route model, model.pane ) of
        ( InProject project, Showing shown ) ->
            let
                relayed =
                    Protocol.ChatRelay { project = project, command = Protocol.encodeCommand command }

                about session =
                    if session == shown.session then
                        relayed

                    else
                        command
            in
            case command of
                Protocol.ChatSay said ->
                    Maybe.withDefault command (Maybe.map about said.session)

                Protocol.ChatPlace placed ->
                    about placed.session

                Protocol.ChatEditsChoose chosen ->
                    about chosen.session

                Protocol.ReviewRemark remarked ->
                    about remarked.session

                Protocol.ReviewDrop dropped ->
                    about dropped.session

                Protocol.ReviewSend sent ->
                    about sent.session

                Protocol.ChatModel chosen ->
                    about chosen.session

                Protocol.ModelSettings asked ->
                    Maybe.withDefault command (Maybe.map about asked.session)

                Protocol.TrustReview asked ->
                    Maybe.withDefault command (Maybe.map about asked.session)

                Protocol.ChatStart _ ->
                    relayed

                Protocol.GroomStep _ ->
                    relayed

                Protocol.RunAnswer _ ->
                    relayed

                Protocol.CapabilityAnswer _ ->
                    relayed

                Protocol.GoalStop _ ->
                    relayed

                Protocol.QuestionStop _ ->
                    relayed

                Protocol.DecisionAnswer _ ->
                    relayed

                Protocol.TrustGrant _ ->
                    relayed

                Protocol.DiffFileRule _ ->
                    relayed

                Protocol.ToolCall call ->
                    if call.integration == "agents" && List.member call.tool [ "chat_tree", "chat_file", "chat_search" ] then
                        relayed

                    else
                        command

                _ ->
                    command

        ( InProject project, Fresh _ ) ->
            case command of
                Protocol.ChatNew _ ->
                    Protocol.ChatRelay { project = project, command = Protocol.encodeCommand command }

                Protocol.TrustReview _ ->
                    Protocol.ChatRelay { project = project, command = Protocol.encodeCommand command }

                Protocol.TrustGrant _ ->
                    Protocol.ChatRelay { project = project, command = Protocol.encodeCommand command }

                _ ->
                    command

        _ ->
            command


chatOf : SessionRef -> Model -> Chat
chatOf session model =
    { session = session
    , project =
        Maybe.withDefault (Maybe.withDefault "" (Maybe.map .this model.projects))
            (List.head
                (List.filterMap
                    (\row ->
                        if row.session == session then
                            Maybe.map .project row.place

                        else
                            Nothing
                    )
                    model.rows
                )
            )
    }


first : Model -> Lookup
first model =
    case model.rows of
        [] ->
            Unread

        row :: _ ->
            Listed { project = Maybe.withDefault (Maybe.withDefault "" (Maybe.map .this model.projects)) (Maybe.map .project row.place), session = row.session }


lookup : String -> Model -> Lookup
lookup wanted model =
    case model.rows of
        [] ->
            Unread

        rows ->
            Maybe.withDefault NotListed
                (List.head
                    (List.filterMap
                        (\row ->
                            let
                                chat =
                                    { project = Maybe.withDefault (Maybe.withDefault "" (Maybe.map .this model.projects)) (Maybe.map .project row.place), session = row.session }
                            in
                            if chatKey chat == wanted then
                                Just (Listed chat)

                            else
                                Nothing
                        )
                        rows
                    )
                )


{-| The step the shown chat is at, while it works: which chat, and when the step began.
-}
working : Model -> Maybe { chat : String, since : Float }
working model =
    case model.pane of
        Showing shown ->
            case Maybe.map .state shown.thread of
                Just (ChatWorking step) ->
                    Maybe.map (\since -> { chat = chatKey shown, since = since }) step.since

                _ ->
                    Nothing

        _ ->
            Nothing


aged : Float -> Model -> Model
aged now model =
    Maybe.withDefault model
        (Maybe.map (\step -> { model | waited = Waited.ticked { chat = step.chat, since = step.since, now = now } model.waited }) (working model))


{-| The answer under way in the shown chat, whose command is worth a look.
-}
answering : Model -> Maybe Protocol.QuestionId
answering model =
    case model.pane of
        Showing shown ->
            case Maybe.map .state shown.thread of
                Just (ChatWorking step) ->
                    step.question

                _ ->
                    Nothing

        _ ->
            Nothing


looked : { question : Protocol.QuestionId, commands : List Protocol.LiveCommand } -> Model -> Model
looked seen model =
    let
        known =
            Maybe.withDefault { question = seen.question, commands = [], ending = Dict.empty, outputs = [], lines = [] } model.running

        patience =
            5

        held command_ pressed =
            List.any (\command -> command.key == command_ && command.seconds - pressed < patience) seen.commands
    in
    case seen.commands of
        [] ->
            { model | running = Nothing }

        commands ->
            { model | running = Just { known | question = seen.question, commands = commands, ending = Dict.filter held known.ending } }


{-| The person ends one command: its button says so until the command is gone, or some seconds pass and it still runs.
-}
skipping : String -> Model -> Model
skipping skipped model =
    { model
        | running =
            Maybe.map
                (\known ->
                    { known
                        | ending =
                            Dict.union known.ending
                                (Dict.fromList (List.filterMap (\command -> if command.key == skipped then Just ( skipped, command.seconds ) else Nothing) known.commands))
                    }
                )
                model.running
    }


numbered : String -> Model -> Numbered
numbered number model =
    { project =
        case model.pane of
            Showing shown ->
                shown.project

            _ ->
                ""
    , number = number
    }


helperShown : Protocol.QuestionId -> Ui.Helpers.Fold -> Model -> Model
helperShown helper fold model =
    let
        toggled =
            numbered (Protocol.questionIdToString helper) model

        helpers =
            model.helpers
    in
    case fold of
        Ui.Helpers.Open ->
            { model | helpers = { helpers | open = toggled :: helpers.open } }

        Ui.Helpers.Folded ->
            { model | helpers = { helpers | open = List.filter ((/=) toggled) helpers.open } }


helperStopping : Protocol.QuestionId -> Model -> Model
helperStopping helper model =
    let
        helpers =
            model.helpers
    in
    { model | helpers = { helpers | stopping = numbered (Protocol.questionIdToString helper) model :: helpers.stopping } }


outputShown : String -> Ui.Running.Extent -> Model -> Model
outputShown output extent model =
    { model | running = Maybe.map (\known -> { known | outputs = unfolded output extent known.outputs }) model.running }


commandShown : String -> Ui.Running.Extent -> Model -> Model
commandShown line extent model =
    { model | running = Maybe.map (\known -> { known | lines = unfolded line extent known.lines }) model.running }


unfolded : String -> Ui.Running.Extent -> List String -> List String
unfolded entry extent keys =
    case extent of
        Ui.Running.Whole ->
            entry :: keys

        Ui.Running.Brief ->
            List.filter ((/=) entry) keys


{-| How often the agents of the chat shown put it on another model, as its thread tells.
-}
switches : Model -> Int
switches model =
    case model.pane of
        Showing shown ->
            List.length
                (List.filter
                    (\entry ->
                        case entry of
                            ChatActed { action } ->
                                case action of
                                    Protocol.ActionModelSwitched _ ->
                                        True

                                    _ ->
                                        False

                            _ ->
                                False
                    )
                    (Maybe.withDefault [] (Maybe.map .entries shown.thread))
                )

        _ ->
            0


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


shownKey : Model -> Maybe String
shownKey model =
    case model.pane of
        Showing shown ->
            Just (chatKey shown)

        _ ->
            Nothing


listed : List String
listed =
    [ listSource, projectsSource ]


sources : Model -> List String
sources model =
    case model.pane of
        Showing shown ->
            listed ++ [ chatSource "chat" model shown, chatSource "changes" model shown ]

        Unpicked ->
            listed

        Fresh _ ->
            listed


findable : Model -> List { chat : Chat, title : String, project : String, aside : Ui.Find.Aside }
findable model =
    let
        since row =
            Maybe.withDefault Ui.Find.Quiet (Maybe.map Ui.Find.Since row.touched)
    in
    List.map
        (\row ->
            { chat = chatOf row.session model
            , title = row.title
            , project =
                Maybe.withDefault ""
                    (Maybe.andThen
                        (\place_ ->
                            if place_.kind == Protocol.GeneralProject then
                                Nothing

                            else
                                Just place_.name
                        )
                        row.place
                    )
            , aside =
                case row.state of
                    ChatNeedsYou _ ->
                        Ui.Find.Needs

                    ChatNeedsRun _ ->
                        Ui.Find.Needs

                    ChatNeedsCapability _ ->
                        Ui.Find.Needs

                    ChatNeedsConsent _ ->
                        Ui.Find.Needs

                    ChatWorking _ ->
                        Ui.Find.Said "Working"

                    ChatDone ->
                        since row

                    ChatFailed ->
                        since row

                    ChatIdle ->
                        since row
            }
        )
        model.rows


elsewhere : Model -> List { name : String, folder : String, at : String }
elsewhere model =
    Maybe.withDefault []
        (Maybe.map
            (\projects ->
                List.filterMap
                    (\project ->
                        if project.key == projects.this || project.kind == Protocol.GeneralProject then
                            Nothing

                        else
                            Just { name = project.name, folder = project.folder, at = FolderFacts.shown projects.home project.folder }
                    )
                    projects.listed
            )
            model.projects
        )


changed : { source : String, value : Decode.Value } -> Model -> Maybe Model
changed source model =
    if source.source == listSource then
        Maybe.map (\rows -> { model | rows = rows }) (Result.toMaybe (Decode.decodeValue (Decode.field "chats" (Decode.list Protocol.chatRowDecoder)) source.value))

    else if source.source == projectsSource then
        Maybe.map (\projects -> { model | projects = Just projects })
            (Result.toMaybe
                (Decode.decodeValue
                    (Decode.map3 Projects
                        (Decode.field "projects" (Decode.list Protocol.chatProjectDecoder))
                        (Decode.oneOf [ Decode.field "this" Decode.string, Decode.succeed "" ])
                        (Decode.oneOf [ Decode.field "home" Decode.string, Decode.succeed "" ])
                    )
                    source.value
                )
            )

    else
        case model.pane of
            Showing shown ->
                if source.source == chatSource "changes" model shown then
                    Maybe.map (\changes -> { model | pane = Showing { shown | changes = Just changes, surface = Maybe.map (Surface.settled changes.pull) shown.surface } })
                        (Result.toMaybe (Decode.decodeValue Protocol.chatChangesDecoder source.value))

                else if source.source == chatSource "chat" model shown then
                    Maybe.map
                        (\thread ->
                            let
                                said =
                                    List.any
                                        (\entry ->
                                            case entry of
                                                ChatSaid _ ->
                                                    True

                                                _ ->
                                                    False
                                        )
                                        thread.entries

                                saying =
                                    case ( shown.saying, said ) of
                                        ( Starting _, True ) ->
                                            Writing

                                        ( other, _ ) ->
                                            other

                                project =
                                    case thread.filing of
                                        Just (Protocol.FilingLeft left) ->
                                            left.into

                                        _ ->
                                            shown.project
                            in
                            { model | pane = Showing { shown | thread = Just thread, saying = saying, project = project } }
                        )
                        (Result.toMaybe (Decode.decodeValue Protocol.chatThreadDecoder source.value))

                else
                    Nothing

            _ ->
                Nothing


picked : Chat -> Model -> Model
picked chat model =
    let
        kept =
            case model.pane of
                Showing shown ->
                    if shown.session == chat.session && shown.project == chat.project then
                        Just shown

                    else
                        Nothing

                _ ->
                    Nothing
    in
    { model
        | running = Nothing
        , pane = Showing { session = chat.session, project = chat.project, thread = Maybe.andThen .thread kept, saying = Writing, changes = Maybe.andThen .changes kept, surface = Maybe.andThen .surface kept }
        , workspaceRequest = Nothing
        , draft = Maybe.withDefault "" (Dict.get (chatKey chat) model.drafts)
        , menu = MenuShut
        , refusal = Nothing
        , dictation = Silent
        , removing = Nothing
    }


started : Model -> Model
started model =
    { model | pane = Fresh { target = General, saying = Writing }, arrival = NewConversation, draft = "", attached = [], workspaceRequest = Nothing, menu = MenuShut, refusal = Nothing, return = Nothing, dictation = Silent }


startedIn : String -> Model -> Model
startedIn folder model =
    let
        fresh =
            started model
    in
    { fresh | pane = Fresh { target = Into folder, saying = Writing } }


{-| A project opened from a chat: a chat with earlier turns stays and the window goes to a new chat in the project, with Back to chat; a fresh chat goes into the project itself, so nothing changes here.
-}
landed : String -> Model -> Model
landed folder model =
    let
        movedThere entry =
            case entry of
                ChatMovedLine line ->
                    Just line.into == List.head (List.reverse (String.split "/" folder))

                _ ->
                    False

        earlier =
            case model.pane of
                Showing { thread } ->
                    Maybe.withDefault False (Maybe.map (\shown -> shown.history == Protocol.SpokenChat && not (List.any movedThere shown.entries)) thread)

                _ ->
                    False

        settled =
            { model | workspaceStatus = Nothing }
    in
    if earlier then
        let
            fresh =
                startedIn folder settled
        in
        { fresh | arrival = OpenedWorkspace, return = Maybe.map (\chat -> { chat = chat, draft = model.draft }) (place model) }

    else
        settled


returning : Model -> Maybe { chat : Chat, draft : String }
returning model =
    model.return


returned : Model -> Model
returned model =
    Maybe.withDefault model (Maybe.map (\back_ -> wrote back_.draft (picked back_.chat { model | return = Nothing })) model.return)


waitingAsked : String -> Model -> ( Model, Protocol.Command )
waitingAsked chat model =
    begun "" (Just chat) model


worded : String -> Model -> ( Model, Protocol.Command )
worded words model =
    begun words Nothing model


begun : String -> Maybe String -> Model -> ( Model, Protocol.Command )
begun words waiting model =
    let
        fresh =
            started model
    in
    ( { fresh | pane = Fresh { target = Here, saying = Sending { text = words, uploads = [] } } }
    , routed model (Protocol.ChatNew { text = words, place = newPlace Here model, attachments = Nothing, waiting = waiting, groomWith = Nothing })
    )


actionStarted : String -> Model -> Model
actionStarted title model =
    { model | pane = Fresh { target = Here, saying = Sending { text = title, uploads = [] } } }


wrote : String -> Model -> Model
wrote text model =
    case model.pane of
        Showing shown ->
            { model | draft = text, drafts = Dict.insert (chatKey shown) text model.drafts }

        _ ->
            { model | draft = text }


newPlace : Target -> Model -> Protocol.NewChatPlace
newPlace target model =
    case target of
        General ->
            Protocol.NewInGeneral

        Into folder ->
            Protocol.NewInProject { folder = folder }

        Here ->
            Maybe.withDefault Protocol.NewInGeneral
                (Maybe.andThen
                    (\projects -> Maybe.map (\this -> Protocol.NewInProject { folder = this.folder }) (List.head (List.filter (\project -> project.key == projects.this) projects.listed)))
                    model.projects
                )


requeue : Protocol.ChatDelivery -> Model -> Maybe Protocol.Command
requeue delivery model =
    Maybe.map (\chat -> Protocol.ChatSay { text = "", session = Just chat.session, attachments = Nothing, delivery = Just delivery, addressed = Nothing, groomWith = Nothing }) (selectedChat model)


groomPicked : Protocol.GroomId -> Int -> Int -> Model -> Model
groomPicked groom question option model =
    { model | picks = Dict.insert ( Protocol.groomIdToString groom, question ) option model.picks }


delivered : Protocol.ChatDelivery -> Pane -> Maybe Protocol.ChatDelivery
delivered delivery pane =
    case ( delivery, pane ) of
        ( Protocol.AfterTurn, Showing shown ) ->
            case Maybe.map .state shown.thread of
                Just (ChatWorking _) ->
                    Just Protocol.AfterTurn

                Just (ChatNeedsRun _) ->
                    Just Protocol.AfterTurn

                Just (ChatNeedsCapability _) ->
                    Just Protocol.AfterTurn

                Just (ChatNeedsConsent _) ->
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


say : String -> Protocol.ChatDelivery -> Maybe Protocol.ConfiguredModel -> Model -> Maybe ( Model, Protocol.Command )
say you delivery partner model =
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
            wrote "" { next | attached = [], dictation = Silent, toList = Ui.Chat.ToShut }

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
                , delivery = delivered delivery model.pane
                , addressed =
                    Maybe.andThen
                        (\found ->
                            case found.chosen of
                                ToAgent named ->
                                    Just named

                                ToEveryone ->
                                    Nothing
                        )
                        (addressees you model)
                , groomWith = partner
                }

        fresh target =
            ( cleared { model | pane = Fresh { target = target, saying = Sending message } }, Protocol.ChatNew { text = text, place = newPlace target model, attachments = attachments, waiting = Nothing, groomWith = partner } )
    in
    if String.isEmpty text then
        case model.pane of
            Showing shown ->
                shown.thread
                    |> Maybe.andThen .queued
                    |> Maybe.andThen List.head
                    |> Maybe.map (\queued -> ( model, Protocol.ChatSay { text = "", session = Just shown.session, attachments = Nothing, delivery = Just (Protocol.SendQueued { number = Just queued.number }), addressed = Nothing, groomWith = Nothing } ))

            _ ->
                Nothing

    else
        case model.pane of
            Showing shown ->
                case Maybe.map .state shown.thread of
                    Just (ChatNeedsYou asked) ->
                        Just ( wrote "" { model | answers = Answers.sent (numbered (Protocol.decisionIdToString asked.decision) model) (Just text) model.answers }, Protocol.DecisionAnswer { decision = asked.decision, choice = text } )

                    _ ->
                        Just ( cleared (turning shown), sent (Just shown.session) )

            Unpicked ->
                Just (fresh General)

            Fresh pending ->
                case pending.saying of
                    Sending _ ->
                        Nothing

                    Starting _ ->
                        Nothing

                    Writing ->
                        Just (fresh pending.target)

                    Refused _ _ ->
                        Just (fresh pending.target)


typed : String -> Model -> Model
typed text model =
    let
        lowered =
            String.toLower text

        mentioned =
            Maybe.andThen
                (\( _, ( leading, rest ) ) ->
                    List.head
                        (List.filterMap
                            (\candidate ->
                                let
                                    token =
                                        "@" ++ String.toLower candidate.name ++ " "
                                in
                                Maybe.map (\at -> { agent = candidate.key, at = at, length = String.length token })
                                    (List.head (List.filter (\at -> at == 0 || String.isEmpty (String.trim (String.slice (at - 1) at text))) (String.indexes token lowered)))
                            )
                            (leading :: rest)
                        )
                )
                (crowded model)

        mention =
            case ( atWord text, model.mention ) of
                ( Just _, ShutAfter _ ) ->
                    model.mention

                _ ->
                    Offering 0
    in
    Maybe.withDefault (wrote text { model | dictation = Silent, mention = mention })
        (Maybe.map
            (\found ->
                addressing (ToPicked (ToAgent found.agent))
                    (wrote (String.left found.at text ++ String.dropLeft (found.at + found.length) text) { model | dictation = Silent, mention = Offering 0 })
            )
            mentioned
        )


crowded : Model -> Maybe ( String, ( Protocol.RoomAgent, List Protocol.RoomAgent ) )
crowded model =
    case model.pane of
        Showing shown ->
            Maybe.andThen
                (\room ->
                    case room.agents of
                        leading :: second :: rest ->
                            Just ( chatKey shown, ( leading, second :: rest ) )

                        _ ->
                            Nothing
                )
                (Maybe.andThen .room shown.thread)

        _ ->
            Nothing


addressees : String -> Model -> Maybe { agents : ( Protocol.RoomAgent, List Protocol.RoomAgent ), chosen : Recipient }
addressees you model =
    Maybe.map
        (\( chat, ( leading, rest ) ) ->
            let
                agents =
                    leading :: rest

                present recipient =
                    case recipient of
                        ToAgent named ->
                            if List.any (\here -> here.key == named) agents then
                                Just recipient

                            else
                                Nothing

                        ToEveryone ->
                            Just recipient

                answeredLast =
                    case model.pane of
                        Showing shown ->
                            List.head
                                (List.filterMap
                                    (\entry ->
                                        case entry of
                                            ChatAgentSaid said ->
                                                present (ToAgent said.agent)

                                            _ ->
                                                Nothing
                                    )
                                    (List.reverse (Maybe.withDefault [] (Maybe.map .entries shown.thread)))
                                )

                        _ ->
                            Nothing

                ( owned, others ) =
                    List.partition (\member -> member.owner.name == you) agents

                yours =
                    Maybe.map (ToAgent << .key) (List.head owned)
            in
            { agents =
                case owned ++ others of
                    lead :: after ->
                        ( lead, after )

                    [] ->
                        ( leading, rest )
            , chosen =
                Maybe.withDefault (ToAgent leading.key)
                    (List.head (List.filterMap identity [ Maybe.andThen present (Dict.get chat model.to), yours, answeredLast ]))
            }
        )
        (crowded model)


addressing : AddressAct -> Model -> Model
addressing act model =
    case act of
        ToPointed at ->
            { model | toList = Ui.Chat.ToOpen at }

        ToPicked recipient ->
            { model | toList = Ui.Chat.ToShut, to = Maybe.withDefault model.to (Maybe.map (\( chat, _ ) -> Dict.insert chat recipient model.to) (crowded model)) }

        ToShut ->
            { model | toList = Ui.Chat.ToShut }

        ToStepped by ->
            case model.toList of
                Ui.Chat.ToOpen at ->
                    { model | toList = Ui.Chat.ToOpen (at + by) }

                Ui.Chat.ToShut ->
                    model

        MentionStepped by ->
            case model.mention of
                Offering at ->
                    { model | mention = Offering (at + by) }

                ShutAfter _ ->
                    model


atWord : String -> Maybe { stem : String, prefix : String }
atWord draft =
    Maybe.andThen
        (\at ->
            let
                stem =
                    String.left at draft

                prefix =
                    String.dropLeft (at + 1) draft
            in
            if String.concat (String.words prefix) == prefix && String.isEmpty (String.trim (String.right 1 stem)) then
                Just { stem = stem, prefix = prefix }

            else
                Nothing
        )
        (List.head (List.reverse (String.indexes "@" draft)))


mentionShut : Model -> Model
mentionShut model =
    { model | mention = Maybe.withDefault model.mention (Maybe.map (\word -> ShutAfter word.stem) (atWord model.draft)) }


readAgents : List Protocol.CallableAgent -> Model -> Model
readAgents agents model =
    { model | callable = agents }


shownConversation : Model -> Maybe Protocol.ConversationId
shownConversation model =
    Maybe.andThen
        (\chat ->
            case chat.session of
                Protocol.ThreadSession thread ->
                    Just thread.conversation

                Protocol.GoalSession _ ->
                    Nothing
        )
        (selectedChat model)


offersAsked : Model -> Maybe Protocol.Command
offersAsked model =
    Maybe.map (\conversation -> Protocol.RoomOffers { conversation = conversation }) (shownConversation model)


roomOffered : { conversation : Protocol.ConversationId, device : Maybe String, offers : List Protocol.AgentOffer, rules : Protocol.RoomAgents } -> Model -> Model
roomOffered offer model =
    let
        bringing =
            model.bringing
    in
    { model | bringing = { bringing | offered = Just offer } }


bring : BringAct -> Model -> ( Model, Maybe Protocol.Command )
bring act model =
    let
        bringing =
            model.bringing

        within command =
            Maybe.map command (shownConversation model)
    in
    case act of
        Ruled agents ->
            ( { model | bringing = { bringing | offered = Maybe.map (\offer -> { offer | rules = agents }) bringing.offered } }
            , within (\conversation -> Protocol.RoomAgentsRule { conversation = conversation, agents = agents })
            )

        Termed terms ->
            ( { model | bringing = { bringing | terms = terms } }, Nothing )

        RuntimePicked runtime ->
            ( { model | bringing = { bringing | runtime = Just runtime } }, Nothing )

        Bring ->
            ( model
            , Maybe.andThen
                (\runtime -> within (\conversation -> Protocol.RoomBring { conversation = conversation, runtime = runtime, terms = bringing.terms }))
                (Maybe.withDefault (Maybe.andThen (List.head << List.map .runtime << .offers) bringing.offered) (Maybe.map Just bringing.runtime))
            )

        PausedBrought brought state ->
            ( model, within (\conversation -> Protocol.RoomAgentPause { conversation = conversation, agent = brought, state = state }) )

        RemovedBrought brought ->
            ( model, within (\conversation -> Protocol.RoomAgentRemove { conversation = conversation, agent = brought }) )


called : String -> Model -> Maybe Protocol.Command
called name model =
    Maybe.map
        (\chat -> Protocol.ChatSay { text = "@" ++ name ++ " join us here", session = Just chat.session, attachments = Nothing, delivery = delivered Protocol.AfterTurn model.pane, addressed = Nothing, groomWith = Nothing })
        (selectedChat model)


markedOf : { a | name : String, brand : String } -> Ui.Os.Face
markedOf found =
    let
        person =
            { name = found.name
            , colour =
                case found.brand of
                    "claude" ->
                        Ui.Os.Cyan

                    "openai" ->
                        Ui.Os.Green

                    "qwen" ->
                        Ui.Os.Purple

                    _ ->
                        Ui.Os.Gray
            }
    in
    case found.brand of
        "claude" ->
            Ui.Os.Marked { person = person, mark = "claude" }

        "openai" ->
            Ui.Os.Marked { person = person, mark = "openai" }

        "qwen" ->
            Ui.Os.Marked { person = person, mark = "qwen" }

        _ ->
            Ui.Os.Lettered person


roster : (Event -> msg) -> (SessionRef -> Maybe Protocol.ConfiguredModel) -> Model -> Maybe (Roster msg)
roster event chosen model =
    case model.pane of
        Showing shown ->
            let
                runsOf name =
                    Maybe.withDefault Protocol.RunsWithKey (List.head (List.filterMap (\set -> if String.toLower set.name == String.toLower name then Just set.runs else Nothing) model.callable))

                here =
                    Maybe.withDefault
                        (List.map (\face -> { face = face, name = (Ui.Os.whose face).name, lane = Nothing, runs = runsOf (Ui.Os.whose face).name, brought = Nothing }) (Maybe.withDefault [] (Maybe.map List.singleton (agent chosen model))))
                        (Maybe.map
                            (\room ->
                                List.map
                                    (\found ->
                                        { face = markedOf found
                                        , name = found.name
                                        , lane = Just found.owner.name
                                        , runs = runsOf found.name
                                        , brought =
                                            Maybe.map
                                                (\host ->
                                                    { device = host.device
                                                    , skills = host.skills
                                                    , state = host.state
                                                    , onPause = event (Bringing (PausedBrought found.key Protocol.BroughtPaused))
                                                    , onResume = event (Bringing (PausedBrought found.key Protocol.BroughtWorking))
                                                    , onRemove = event (Bringing (RemovedBrought found.key))
                                                    }
                                                )
                                                found.host
                                        }
                                    )
                                    room.agents
                            )
                            (Maybe.andThen .room shown.thread)
                        )

                named =
                    List.map (.name >> String.toLower) here
            in
            Just
                { project =
                    Maybe.withDefault shown.project
                        (Maybe.andThen (\projects -> List.head (List.filterMap (\project -> if project.key == shown.project then Just project.name else Nothing) projects.listed)) model.projects)
                , here = here
                , callable =
                    List.filterMap
                        (\found ->
                            if List.member (String.toLower found.name) named then
                                Nothing

                            else
                                Just { face = markedOf found, name = found.name, runs = found.runs, onAdd = event (Called found.name) }
                        )
                        model.callable
                , bringing =
                    Maybe.map
                        (\offer -> { device = offer.device, offers = offer.offers, rules = offer.rules, terms = model.bringing.terms, runtime = model.bringing.runtime })
                        (Maybe.andThen
                            (\offer ->
                                if Just offer.conversation == shownConversation model then
                                    Just offer

                                else
                                    Nothing
                            )
                            model.bringing.offered
                        )
                , onBring = event << Bringing
                }

        _ ->
            Nothing


spoken : Caret -> String -> Model -> Model
spoken caret words model =
    let
        said =
            String.trim words

        gap edge =
            if String.isEmpty edge || String.isEmpty said || String.trim edge /= edge then
                ""

            else
                " "
    in
    wrote
        (caret.before
            ++ gap (String.right 1 caret.before)
            ++ said
            ++ (if List.member (String.left 1 caret.after) [ ".", ",", "!", "?", ";", ":" ] then
                    ""

                else
                    gap (String.left 1 caret.after)
               )
            ++ caret.after
        )
        model


missingWords : Protocol.DictationMissing -> String
missingWords missing =
    case missing of
        Protocol.MissingProgram ->
            "Dictation needs Parakeet (sherpa-onnx) or whisper.cpp on this machine, or a cloud recogniser in Model settings."

        Protocol.MissingModel ->
            "Dictation needs a Parakeet or whisper.cpp model on this machine, or a cloud recogniser in Model settings."


dictated : Ui.Chat.Dictated -> Model -> ( Model, Maybe Protocol.Command )
dictated heard model =
    let
        now dictation =
            ( { model | dictation = dictation }, Nothing )

        audio take step =
            Just (Protocol.DictationAudio { take = take, step = step })

        piece take chunk =
            if chunk.take == take then
                audio take (Protocol.TakeChunk { number = chunk.number, pcm = chunk.pcm })

            else
                Nothing

        stop =
            case model.dictation of
                Preparing _ _ ->
                    now Silent

                Hearing _ ->
                    now Silent

                Recording caret take ->
                    now (Maybe.withDefault Silent (Maybe.map (Transcribing caret) take))

                _ ->
                    ( model, Nothing )
    in
    case ( heard, model.dictation ) of
        ( Ui.Chat.DictationPressed Ui.Chat.BrowserDeaf _, _ ) ->
            now (Unable "Dictation needs a microphone this browser can use.")

        ( Ui.Chat.DictationPressed ear caret, Silent ) ->
            ( { model | dictation = Preparing caret ear }, Just (Protocol.DictationPrepare {}) )

        ( Ui.Chat.DictationPressed ear caret, Unable _ ) ->
            ( { model | dictation = Preparing caret ear }, Just (Protocol.DictationPrepare {}) )

        ( Ui.Chat.DictationPressed _ _, _ ) ->
            stop

        ( Ui.Chat.DictationStopped, _ ) ->
            stop

        ( Ui.Chat.DictationHeard words, Hearing caret ) ->
            ( spoken caret (words.final ++ " " ++ words.interim) model, Nothing )

        ( Ui.Chat.DictationStarted take, Recording caret Nothing ) ->
            ( { model | dictation = Recording caret (Just take) }, audio take Protocol.TakeStart )

        ( Ui.Chat.DictationChunk chunk, Recording _ (Just take) ) ->
            ( model, piece take chunk )

        ( Ui.Chat.DictationChunk chunk, Transcribing _ take ) ->
            ( model, piece take chunk )

        ( Ui.Chat.DictationFinished finished, Transcribing _ take ) ->
            ( model
            , audio finished.take
                (if finished.take == take then
                    Protocol.TakeFinish { chunks = finished.chunks }

                 else
                    Protocol.TakeCancel
                )
            )

        ( Ui.Chat.DictationFinished finished, _ ) ->
            ( model, audio finished.take Protocol.TakeCancel )

        ( Ui.Chat.DictationUnserved, Hearing caret ) ->
            ( { model | dictation = Preparing caret Ui.Chat.BrowserRecorder }, Just (Protocol.DictationPrepare {}) )

        ( Ui.Chat.DictationFaulted _, Silent ) ->
            ( model, Nothing )

        ( Ui.Chat.DictationFaulted report, _ ) ->
            now (Unable report)

        ( Ui.Chat.DictationEnded, Hearing _ ) ->
            now Silent

        ( Ui.Chat.DictationEnded, Recording _ _ ) ->
            now Silent

        ( Ui.Chat.DictationEnded, Transcribing _ _ ) ->
            now Silent

        _ ->
            ( model, Nothing )


offered : Protocol.DictationOffer -> Model -> Model
offered offer model =
    case model.dictation of
        Preparing caret ear ->
            { model
                | dictation =
                    case ( offer, ear ) of
                        ( Protocol.OfferCloud, _ ) ->
                            Recording caret Nothing

                        ( Protocol.OfferOnDevice, _ ) ->
                            Recording caret Nothing

                        ( Protocol.OfferNothing _, Ui.Chat.BrowserSpeech ) ->
                            Hearing caret

                        ( Protocol.OfferNothing { missing }, _ ) ->
                            Unable (missingWords missing)
            }

        _ ->
            model


transcribed : { take : String, text : String, stage : Protocol.DictationStage } -> Model -> Model
transcribed heard model =
    case ( heard.stage, model.dictation ) of
        ( Protocol.DictationPartial, Recording caret (Just take) ) ->
            if take == heard.take then
                spoken caret heard.text model

            else
                model

        ( Protocol.DictationPartial, Transcribing caret take ) ->
            if take == heard.take then
                spoken caret heard.text model

            else
                model

        ( Protocol.DictationWhole, Transcribing caret take ) ->
            if take == heard.take then
                spoken caret heard.text { model | dictation = Silent }

            else
                model

        _ ->
            model


unheard : String -> Model -> Model
unheard report model =
    case model.dictation of
        Silent ->
            model

        _ ->
            { model | dictation = Unable report }


attached : Protocol.ChatUpload -> Model -> Model
attached upload model =
    { model | attached = model.attached ++ [ upload ] }


unattached : Int -> Model -> Model
unattached index model =
    { model | attached = List.take index model.attached ++ List.drop (index + 1) model.attached }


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


changeShown : Event -> Model -> Model
changeShown event model =
    case event of
        ChangeOpened ->
            { model | menu = MenuShown, refusal = Nothing }

        _ ->
            { model | menu = MenuShut }


placing : Protocol.PlaceChange -> Model -> Maybe ( Model, Protocol.Command )
placing change model =
    Maybe.map (\chat -> ( { model | menu = MenuShut, refusal = Nothing }, Protocol.ChatPlace { session = chat.session, change = change } )) (selectedChat model)


placeRefused : String -> Model -> Model
placeRefused report model =
    { model | refusal = Just report, leaving = [] }


opened : SessionRef -> Model -> Model
opened session model =
    let
        this =
            Maybe.withDefault "" (Maybe.map .this model.projects)

        project =
            case model.pane of
                Showing shown ->
                    shown.project

                Fresh pending ->
                    Maybe.withDefault this (targetKey pending.target model)

                Unpicked ->
                    this

        showSent saying text =
            let
                seen =
                    wrote model.draft (picked { project = project, session = session } model)
            in
            case session of
                GoalSession _ ->
                    { seen | workspaceRequest = Just { session = session, text = text, from = 0 } }

                ThreadSession _ ->
                    { seen | pane = Showing { session = session, project = project, thread = Nothing, saying = saying, changes = Nothing, surface = Nothing }, workspaceRequest = Just { session = session, text = text, from = 0 } }
    in
    case model.pane of
        Fresh { saying } ->
            case saying of
                Sending message ->
                    showSent (Starting message) message.text

                _ ->
                    model

        Showing shown ->
            case shown.saying of
                Sending message ->
                    if shown.session == session then
                        { model | pane = Showing { shown | saying = Writing } }

                    else
                        showSent Writing message.text

                Starting message ->
                    if shown.session == session then
                        model

                    else
                        showSent Writing message.text

                _ ->
                    model

        Unpicked ->
            model


heardOnly : String -> Model -> Maybe Model
heardOnly line model =
    case model.pane of
        Showing shown ->
            Just { model | pane = Showing { shown | saying = Writing }, draft = "", attached = [], drafts = Dict.remove (chatKey shown) model.drafts, heard = Dict.insert (chatKey shown) line model.heard }

        _ ->
            Nothing


heardIn : Model -> Maybe String
heardIn model =
    case model.pane of
        Showing shown ->
            Dict.get (chatKey shown) model.heard

        _ ->
            Nothing


refused : Refusal -> Model -> Maybe Model
refused refusal model =
    let
        ofChat chat refusing =
            case refusal of
                Unopened unopened ->
                    if Maybe.withDefault unopened.key chat == unopened.key then
                        refusing

                    else
                        model

                _ ->
                    refusing
    in
    case model.pane of
        Fresh pending ->
            case pending.saying of
                Sending message ->
                    Just (ofChat (targetKey pending.target model) { model | pane = Fresh { pending | saying = Refused message refusal } })

                _ ->
                    Nothing

        Showing shown ->
            case shown.saying of
                Sending message ->
                    Just (ofChat (Just shown.project) { model | pane = Showing { shown | saying = Refused message refusal } })

                Starting message ->
                    Just (ofChat (Just shown.project) { model | pane = Showing { shown | saying = Refused message refusal } })

                _ ->
                    Nothing

        Unpicked ->
            Nothing


trustAsked : { runs : List String, folder : String } -> Model -> Maybe Model
trustAsked asked model =
    let
        asking saying =
            case saying of
                Sending message ->
                    Just (Refused message (Untrusted asked))

                Starting message ->
                    Just (Refused message (Untrusted asked))

                Refused message (Unconfigured SetupUntrusted) ->
                    Just (Refused message (Untrusted asked))

                Refused message (Untrusted _) ->
                    Just (Refused message (Untrusted asked))

                _ ->
                    Nothing
    in
    case model.pane of
        Fresh pending ->
            Maybe.map (\next -> { model | pane = Fresh { pending | saying = next } }) (asking pending.saying)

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
        Fresh pending ->
            case pending.saying of
                Refused message (Untrusted _) ->
                    restored message { model | pane = Fresh { pending | saying = Writing } }

                _ ->
                    model

        Showing shown ->
            case shown.saying of
                Refused message (Untrusted _) ->
                    restored message { model | pane = Showing { shown | saying = Writing } }

                _ ->
                    model

        Unpicked ->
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
        Fresh pending ->
            review pending.saying Nothing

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
                        List.drop request.from (Maybe.withDefault [] (Maybe.map .entries shown.thread))

                    asked =
                        List.filterMap
                            (\entry ->
                                case entry of
                                    ChatSaid said ->
                                        if said.text == request.text then
                                            Just said

                                        else
                                            Nothing

                                    _ ->
                                        Nothing
                            )
                            recent

                    direct =
                        List.head
                            (List.filterMap
                                (\entry ->
                                    case entry of
                                        ChatWorkspaces found ->
                                            found.direct

                                        _ ->
                                            Nothing
                                )
                                (List.reverse recent)
                            )
                in
                case ( asked, direct ) of
                    ( _ :: _, Just folder ) ->
                        ( { model | workspaceRequest = Nothing }, Just folder )

                    _ ->
                        ( model, Nothing )

        _ ->
            ( model, Nothing )


sayNow : String -> Model -> Maybe ( Model, Protocol.Command )
sayNow text model =
    case model.pane of
        Showing shown ->
            Just
                ( { model | pane = Showing { shown | saying = Sending { text = text, uploads = [] } } }
                , Protocol.ChatSay { text = text, session = Just shown.session, delivery = delivered Protocol.AfterTurn model.pane, attachments = Nothing, addressed = Nothing, groomWith = Nothing }
                )

        _ ->
            Nothing


doIt : String -> Model -> Maybe ( Model, Protocol.Command )
doIt text model =
    case model.pane of
        Showing shown ->
            case shown.session of
                ThreadSession thread ->
                    Just ( { model | pane = Showing { shown | saying = Sending { text = Maybe.withDefault "Do it" (Suggestion.asked text), uploads = [] } } }, Protocol.ChatStart { conversation = thread.conversation, text = text } )

                GoalSession _ ->
                    Nothing

        Unpicked ->
            Nothing

        Fresh _ ->
            Nothing


back : Model -> Model
back model =
    { model | pane = Unpicked, menu = MenuShut, removing = Nothing }


removalAsked : Maybe String -> Model -> Model
removalAsked asked model =
    { model | removing = asked }


removed : { chat | project : String, conversation : Protocol.ConversationId } -> Model -> ( Model, Protocol.Command )
removed { project, conversation } model =
    let
        gone =
            chatKey { project = project, session = ThreadSession { conversation = conversation } }

        command =
            Protocol.ConversationSet { conversation = conversation, setting = Protocol.SetDeleted }

        relisting =
            { model | removing = Nothing, leaving = gone :: model.leaving }
    in
    ( if shownKey model == Just gone then
        back relisting

      else
        relisting
    , case routeOf model project of
        InWindow ->
            command

        InProject relayed ->
            Protocol.ChatRelay { project = relayed, command = Protocol.encodeCommand command }
    )


stayed : Model -> Model
stayed model =
    { model | leaving = [] }


surfaceContext : Surface.Device -> Model -> { a | session : SessionRef, project : String, thread : Maybe ChatThread, changes : Maybe Protocol.ChatChanges } -> Surface.Context
surfaceContext device model shown =
    let
        location =
            Maybe.withDefault
                (Maybe.andThen .place (List.head (List.filter (\row -> row.session == shown.session) model.rows)))
                (Maybe.map .place shown.thread)

        branchOf checkout =
            case checkout.head of
                Protocol.HeadBranch branch ->
                    branch.name

                Protocol.HeadDetached detached ->
                    String.left 7 detached.commit

                Protocol.HeadUnversioned ->
                    "no branch"

        label found =
            case ( found.kind, found.checkout.kind ) of
                ( Protocol.GeneralProject, _ ) ->
                    { project = "General", branch = "no project", tone = "neutral" }

                ( _, Protocol.MainFolder ) ->
                    { project = found.name, branch = branchOf found.checkout, tone = Ui.Chat.tone { project = found.project, name = found.name, path = found.checkout.path, checkout = Ui.Chat.MainFolder Nothing } }

                ( _, Protocol.LinkedWorktree ) ->
                    { project = found.name
                    , branch = Maybe.withDefault found.checkout.path (List.head (List.reverse (List.filter (not << String.isEmpty) (String.split "/" found.checkout.path))))
                    , tone = Ui.Chat.tone { project = found.project, name = found.name, path = found.checkout.path, checkout = Ui.Chat.MainFolder Nothing }
                    }

        reach =
            case Maybe.map .kind location of
                Just Protocol.GeneralProject ->
                    Surface.Unserved "This chat is in General: it has no project files to list or search."

                _ ->
                    Surface.Served
    in
    { session = shown.session
    , changes = Maybe.withDefault [] (Maybe.map .files (Maybe.andThen .pull shown.changes)) ++ Maybe.withDefault [] (Maybe.map .files shown.changes)
    , pull = Maybe.andThen .pull shown.changes
    , delivery = delivered Protocol.AfterTurn model.pane
    , review = Maybe.withDefault Protocol.EditsFileByFile (Maybe.map .review shown.changes)
    , place = Maybe.withDefault { project = "General", branch = "no project", tone = "neutral" } (Maybe.map label location)
    , title = Maybe.withDefault "Chat" (Maybe.map .title shown.thread)
    , base = Maybe.withDefault "the checkout" (Maybe.map (\found -> branchOf found.checkout) location)
    , device = device
    , reach = reach
    }


surfaced : Surface.Device -> Surface.Opening -> Model -> Maybe ( Model, List Protocol.Command )
surfaced device opening model =
    case model.pane of
        Showing shown ->
            Maybe.map
                (\( surface, commands ) -> ( { model | pane = Showing { shown | surface = Just surface } }, List.map (routed model) commands ))
                (Surface.open opening (surfaceContext device model shown) shown.surface)

        _ ->
            Nothing


inSurface : Surface.Device -> Surface.Msg -> Model -> ( Model, List Protocol.Command )
inSurface device msg model =
    case model.pane of
        Showing shown ->
            Maybe.withDefault ( model, [] )
                (Maybe.map
                    (\surface ->
                        let
                            ( next, commands ) =
                                Surface.update msg (surfaceContext device model shown) surface
                        in
                        ( { model | pane = Showing { shown | surface = next } }, List.map (routed model) commands )
                    )
                    shown.surface
                )

        _ ->
            ( model, [] )


surfaceAnswered : String -> Result String Decode.Value -> Model -> Model
surfaceAnswered call result model =
    case model.pane of
        Showing shown ->
            { model | pane = Showing { shown | surface = Maybe.map (Surface.answered call result) shown.surface } }

        _ ->
            model


shut : Model -> Model
shut model =
    case model.pane of
        Showing shown ->
            { model | pane = Showing { shown | surface = Nothing } }

        _ ->
            model


reviewRefused : Model -> Model
reviewRefused model =
    case model.pane of
        Showing shown ->
            { model | pane = Showing { shown | surface = Maybe.map Surface.refused shown.surface } }

        _ ->
            model


surfaceFocus : Model -> Maybe String
surfaceFocus model =
    case model.pane of
        Showing shown ->
            Maybe.andThen Surface.focus shown.surface

        _ ->
            Nothing


surfaceWidth : Model -> Maybe Ui.Editor.Width
surfaceWidth model =
    case model.pane of
        Showing shown ->
            Maybe.map Surface.width shown.surface

        _ ->
            Nothing


place : Model -> Maybe Chat
place model =
    case model.pane of
        Showing shown ->
            Just { project = shown.project, session = shown.session }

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
        Fresh pending ->
            case pending.saying of
                Refused message (Unconfigured _) ->
                    restored message { model | pane = Fresh { pending | saying = Writing } }

                _ ->
                    model

        Showing shown ->
            case shown.saying of
                Refused message (Unconfigured _) ->
                    restored message { model | pane = Showing { shown | saying = Writing } }

                _ ->
                    model

        Unpicked ->
            model


told : Model -> Model
told model =
    case model.pane of
        Fresh pending ->
            case pending.saying of
                Sending _ ->
                    { model | pane = Fresh { pending | saying = Writing } }

                _ ->
                    model

        Showing shown ->
            case shown.saying of
                Sending _ ->
                    { model | pane = Showing { shown | saying = Writing } }

                _ ->
                    model

        Unpicked ->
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
        (\message -> Maybe.map (Tuple.mapFirst (\next -> wrote model.draft { next | attached = model.attached })) (say "" Protocol.AfterTurn Nothing { model | draft = message.text, attached = message.uploads }))
        (case model.pane of
            Fresh pending ->
                retry pending.saying

            Showing shown ->
                retry shown.saying

            Unpicked ->
                Nothing
        )


answered : String -> String -> Model -> Model
answered decision choice model =
    { model | answers = Answers.sent (numbered decision model) (Just choice) model.answers }


permitted : Protocol.DecisionId -> Model -> Model
permitted ask model =
    { model | answers = Answers.sent (numbered (Protocol.decisionIdToString ask) model) Nothing model.answers }


answerRefused : Protocol.Problem -> Model -> Model
answerRefused problem model =
    let
        without refusal =
            { model | answers = Answers.refused refusal model.answers }

        decided decision =
            without (Answers.One (numbered (Protocol.decisionIdToString decision) model))
    in
    case problem of
        Protocol.DecisionNotFound missing ->
            decided missing.decision

        Protocol.DecisionSettled settled ->
            decided settled.decision

        Protocol.NotPermitted _ ->
            without Answers.Whichever

        _ ->
            model


reconnected : Model -> Model
reconnected model =
    { model | answers = Answers.none }


markOf : (SessionRef -> Maybe Protocol.ConfiguredModel) -> ChatRow -> Ui.Chat.Mark
markOf chosen row =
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

            else if program == "claude" || String.startsWith "claude-" lowered || List.member lowered [ "sonnet", "opus", "haiku", "fable" ] then
                Ui.Chat.Brand { brand = "claude", model = model_ }

            else if String.startsWith "qwen" lowered then
                Ui.Chat.Brand { brand = "qwen", model = model_ }

            else
                Ui.Chat.Plain
    in
    case chosen row.session of
        Just (Protocol.CodexModel codex) ->
            Ui.Chat.Brand { brand = "openai", model = codex.model }

        Just (Protocol.ClaudeModel claude) ->
            Ui.Chat.Brand { brand = "claude", model = claude.model }

        Just (Protocol.AnthropicModel anthropic) ->
            Ui.Chat.Brand { brand = "claude", model = anthropic.model }

        Just (Protocol.BrandModel brand) ->
            named brand.model

        Just (Protocol.OpenaiModel openai) ->
            named openai.model

        Just (Protocol.CommandModel custom) ->
            named custom.command

        Just (Protocol.ReplayModel _) ->
            Ui.Chat.Plain

        Nothing ->
            Maybe.withDefault Ui.Chat.Plain (Maybe.map named row.lastModel)


browsed : Model -> Maybe { session : SessionRef, steps : List String, stop : Maybe Event }
browsed model =
    case model.pane of
        Showing shown ->
            Maybe.andThen
                (\thread ->
                    case
                        List.filterMap
                            (\entry ->
                                case entry of
                                    ChatActed { action } ->
                                        case action of
                                            Protocol.ActionBrowsed step ->
                                                Just step.step

                                            _ ->
                                                Nothing

                                    ChatAgentActed { action } ->
                                        case action of
                                            Protocol.ActionBrowsed step ->
                                                Just step.step

                                            _ ->
                                                Nothing

                                    _ ->
                                        Nothing
                            )
                            thread.entries
                    of
                        [] ->
                            Nothing

                        steps ->
                            Just
                                { session = shown.session
                                , steps = steps
                                , stop =
                                    case thread.state of
                                        ChatWorking current ->
                                            Maybe.withDefault (Maybe.map StopGoal current.goal) (Maybe.map (Just << StopQuestion) current.question)

                                        _ ->
                                            Nothing
                                }
                )
                shown.thread

        _ ->
            Nothing


agent : (SessionRef -> Maybe Protocol.ConfiguredModel) -> Model -> Maybe Ui.Os.Face
agent chosen model =
    case model.pane of
        Showing shown ->
            Maybe.map
                (\row ->
                    case markOf chosen row of
                        Ui.Chat.Brand { brand } ->
                            case brand of
                                "claude" ->
                                    Ui.Os.Marked { person = { name = "Claude", colour = Ui.Os.Cyan }, mark = "claude" }

                                "openai" ->
                                    Ui.Os.Marked { person = { name = "Codex", colour = Ui.Os.Gray }, mark = "openai" }

                                "qwen" ->
                                    Ui.Os.Marked { person = { name = "Qwen", colour = Ui.Os.Purple }, mark = "qwen" }

                                _ ->
                                    Ui.Os.Unmarked { name = "Agent", colour = Ui.Os.Gray }

                        Ui.Chat.Plain ->
                            Ui.Os.Unmarked { name = "Agent", colour = Ui.Os.Gray }
                )
                (List.head (List.filter (\row -> row.session == shown.session) model.rows))

        _ ->
            Nothing


type WidgetDrawing
    = LiveWidget
    | WorkingPreview


view :
    (Event -> msg)
    ->
        { chats : Model
        , seat : Seat
        , you : Ui.Os.Person
        , present : List Ui.Os.Present
        , share : Maybe msg
        , adder : Maybe (Ui.Os.Adder msg)
        , writer : Ui.Chat.Writer
        , home : List String
        , modelChip : Maybe SessionRef -> Html msg
        , modelPicker : Ui.ModelSettings.Thinking -> Html msg
        , chosen : SessionRef -> Maybe Protocol.ConfiguredModel
        , files : Protocol.DiffId -> List Protocol.Hunk
        , device : Surface.Device
        , inChats : { permissions : List { goal : Protocol.GoalId, card : Ui.Chat.Turn msg }, cards : List (Ui.Chat.Turn msg), openers : List { widget : String, title : String }, always : Maybe String, draw : WidgetDrawing -> String -> Maybe { title : String, body : Html msg }, pinned : { pin : Int, words : String, crop : Maybe String } -> Maybe (Html msg) }
        }
    -> List (Html msg)
view event drawn =
    let
        model =
            drawn.chats

        waiting =
            case ( drawn.seat, model.pane, model.rows ) of
                ( AtHome, _, _ ) ->
                    Nothing

                ( _, Showing _, _ ) ->
                    Nothing

                ( GuestOfProject line, _, [] ) ->
                    Just line

                ( GuestOfProject _, _, _ :: _ ) ->
                    Nothing

                ( GuestOfChat line, _, _ ) ->
                    Just line

        waitingOr instead shown =
            Maybe.withDefault shown (Maybe.map (\_ -> instead) waiting)

        starting msg =
            case drawn.seat of
                AtHome ->
                    Just msg

                GuestOfProject _ ->
                    Nothing

                GuestOfChat _ ->
                    Nothing

        whole msg =
            case drawn.seat of
                GuestOfChat _ ->
                    Nothing

                AtHome ->
                    Just msg

                GuestOfProject _ ->
                    Just msg

        showing =
            case model.pane of
                Showing shown ->
                    Just shown

                _ ->
                    Nothing

        surfaceNow =
            Maybe.map Surface.shown (Maybe.andThen .surface showing)

        roomShown =
            Maybe.andThen .room (Maybe.andThen .thread showing)

        groomNow =
            List.head
                (List.filterMap
                    (\found ->
                        case found of
                            ChatGroomed { groom } ->
                                Just groom.stage

                            _ ->
                                Nothing
                    )
                    (List.reverse (Maybe.withDefault [] (Maybe.map .entries (Maybe.andThen .thread showing))))
                )

        personOf steerer =
            if steerer.name == drawn.you.name then
                drawn.you

            else
                Maybe.withDefault { name = steerer.name, colour = Ui.Os.Gray }
                    (List.head (List.filter (\someone -> someone.name == steerer.name) (List.map .person drawn.present)))

        roomAgent key_ =
            Maybe.andThen (\room -> List.head (List.filter (\found -> found.key == key_) room.agents)) roomShown

        agentNamed key_ =
            Maybe.withDefault key_ (Maybe.map (\found -> found.name ++ " (" ++ found.owner.name ++ ")") (roomAgent key_))

        partyNamed party =
            case party of
                Protocol.PartyPerson { by } ->
                    if by.name == drawn.you.name then
                        "you"

                    else
                        by.name

                Protocol.PartyAgent found ->
                    Maybe.withDefault found.agent (Maybe.map .name (roomAgent found.agent))

        spokenBy key_ whom inner =
            Maybe.withDefault inner
                (Maybe.map (\found -> Ui.Chat.By { face = markedOf found, lane = Just (personOf found.owner), answering = Maybe.map partyNamed whom } inner) (roomAgent key_))

        planned =
            Maybe.withDefault []
                (Maybe.map
                    (\room ->
                        [ Ui.Chat.Plan
                            (List.map
                                (\task ->
                                    case task.claim of
                                        Protocol.ClaimHeld held ->
                                            { title = String.fromInt task.number ++ " · " ++ task.title
                                            , holder = Maybe.map (\found -> { name = agentNamed held.agent, colour = (Ui.Os.whose (markedOf found)).colour }) (roomAgent held.agent)
                                            , detail =
                                                (if List.any (\work -> work.agent == held.agent) room.working then
                                                    "working · "

                                                 else
                                                    ""
                                                )
                                                    ++ (if List.isEmpty held.holds then
                                                            ""

                                                        else
                                                            "holds " ++ String.join ", " held.holds ++ " · "
                                                       )
                                                    ++ "lease "
                                                    ++ String.fromInt held.lease
                                            , presses = [ { label = "Reassign", onPress = event (Roomed (GiveOpened { task = task.number, lease = Just held.lease })) } ]
                                            }

                                        Protocol.ClaimOpen ->
                                            { title = String.fromInt task.number ++ " · " ++ task.title
                                            , holder = Nothing
                                            , detail = "open"
                                            , presses = [ { label = "Assign…", onPress = event (Roomed (GiveOpened { task = task.number, lease = Nothing })) } ]
                                            }
                                )
                                room.plan
                            )
                        ]
                    )
                    roomShown
                )

        checkpointed point =
            let
                definedBy definitions =
                    String.join " and " (List.map (\definition -> definition.name ++ " (" ++ Maybe.withDefault definition.agent (Maybe.map .name (roomAgent definition.agent)) ++ ")") definitions)

                git =
                    if List.member (String.fromInt point.number) model.gits then
                        Ui.Chat.GitShown { lines = point.git, hide = event (Roomed (GitToggled (String.fromInt point.number))) }

                    else
                        Ui.Chat.GitHidden (event (Roomed (GitToggled (String.fromInt point.number))))

                files =
                    String.fromInt point.files
                        ++ (if point.files == 1 then
                                " file"

                            else
                                " files"
                           )
            in
            case point.outcome of
                Protocol.CheckpointMerged merged ->
                    { verb = "Checkpoint"
                    , target =
                        String.fromInt point.number
                            ++ (case merged.definitions of
                                    [] ->
                                        " · merged · " ++ files

                                    definitions ->
                                        " · merged by definition: " ++ definedBy definitions
                               )
                    , counts = Nothing
                    , by =
                        String.join " · "
                            (("turn " ++ String.fromInt point.turn)
                                :: List.map (\lane -> Maybe.withDefault lane (Maybe.map .name (roomAgent lane)) ++ "’s lane moved up") merged.rebased
                            )
                    , git = Just git
                    }

                Protocol.CheckpointConflicted conflicted ->
                    { verb = "Checkpoint"
                    , target = String.fromInt point.number ++ " · not merged: " ++ String.join ", " conflicted.files ++ " changed in both lanes"
                    , counts = Nothing
                    , by = "both lanes kept · turn " ++ String.fromInt point.turn
                    , git = Just git
                    }

                Protocol.CheckpointClaimed claimed ->
                    { verb = "Checkpoint"
                    , target = String.fromInt point.number ++ " · not merged: " ++ agentNamed claimed.by ++ " holds " ++ String.join ", " claimed.held
                    , counts = Nothing
                    , by = "lease " ++ String.fromInt claimed.lease ++ " · kept in its lane"
                    , git = Just git
                    }

        lookingAt view_ =
            if surfaceNow == Just view_ then
                Ui.Editor.Looked

            else
                Ui.Editor.Unlooked

        root =
            Maybe.map (\location -> location.checkout.path ++ "/") (Maybe.andThen .place (Maybe.andThen .thread showing))

        relative path =
            Maybe.withDefault path
                (Maybe.andThen
                    (\prefix ->
                        if String.startsWith prefix path then
                            Just (String.dropLeft (String.length prefix) path)

                        else
                            Nothing
                    )
                    root
                )

        shownChanges =
            Maybe.map .files (Maybe.andThen .changes showing)

        reviewing =
            Maybe.andThen .pull (Maybe.andThen .changes showing)

        summed files =
            List.foldl
                (\change total ->
                    let
                        one =
                            Unified.counts change.before change.after
                    in
                    { added = total.added + one.added, removed = total.removed + one.removed }
                )
                { added = 0, removed = 0 }
                files

        changedFiles counted =
            let
                sum =
                    summed counted

                files =
                    List.foldl
                        (\change found ->
                            if List.member change.file found then
                                found

                            else
                                change.file :: found
                        )
                        []
                        counted
            in
            if List.isEmpty files then
                []

            else
                [ Ui.Chat.Changed { files = List.length files, added = sum.added, removed = sum.removed, open = event (Surfaced Surface.ToChanges) } ]

        projects =
            Maybe.withDefault { listed = [], this = "", home = "" } model.projects

        tilde path =
            if not (String.isEmpty projects.home) && (path == projects.home || String.startsWith (projects.home ++ "/") path) then
                "~" ++ String.dropLeft (String.length projects.home) path

            else
                path

        lastPart path =
            Maybe.withDefault path (List.head (List.reverse (List.filter (not << String.isEmpty) (String.split "/" path))))

        branchOf head =
            case head of
                Protocol.HeadBranch branch ->
                    Just branch.name

                Protocol.HeadDetached detached ->
                    Just (String.left 7 detached.commit)

                Protocol.HeadUnversioned ->
                    Nothing

        workspaceOf project kind checkout =
            { project = project.key
            , name = project.name
            , path = tilde checkout.path
            , checkout =
                case ( kind, checkout.kind ) of
                    ( Protocol.GeneralProject, _ ) ->
                        Ui.Chat.Scratch

                    ( _, Protocol.MainFolder ) ->
                        Ui.Chat.MainFolder (branchOf checkout.head)

                    ( _, Protocol.LinkedWorktree ) ->
                        Ui.Chat.Worktree { name = lastPart checkout.path, branch = Maybe.withDefault "detached" (branchOf checkout.head) }
            }

        placeOf located =
            Maybe.withDefault Ui.Chat.Unfiled (Maybe.map (\found -> Ui.Chat.Placed (workspaceOf { key = found.project, name = found.name } found.kind found.checkout)) located)

        shownThread =
            case model.pane of
                Showing shown ->
                    shown.thread

                _ ->
                    Nothing

        shownProject =
            Maybe.andThen (\thread -> Maybe.andThen (\located -> List.head (List.filter (\project -> project.key == located.project) projects.listed)) thread.place) shownThread

        projectNamed folder =
            Maybe.withDefault (lastPart folder) (Maybe.map .name (List.head (List.filter (\project -> project.folder == folder) projects.listed)))

        thisName =
            Maybe.withDefault "this project" (Maybe.map .name (List.head (List.filter (\project -> project.key == projects.this) projects.listed)))

        permissions project goal =
            case routeOf model project of
                InWindow ->
                    List.filterMap (\request -> if Just request.goal == goal then Just request.card else Nothing) drawn.inChats.permissions

                InProject _ ->
                    []

        standing project state =
            case state of
                ChatNeedsYou _ ->
                    Ui.Chat.NeedsYou

                ChatNeedsRun _ ->
                    Ui.Chat.NeedsYou

                ChatNeedsCapability _ ->
                    Ui.Chat.NeedsYou

                ChatNeedsConsent _ ->
                    Ui.Chat.NeedsYou

                ChatWorking current ->
                    case permissions project current.goal of
                        [] ->
                            Ui.Chat.Working

                        _ ->
                            Ui.Chat.NeedsYou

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

                AskStopped { cause } ->
                    case cause of
                        Protocol.BudgetSpent ->
                            "it used its budget"

                        _ ->
                            "it was stopped"

                AskCrashed crashed ->
                    "it broke while it worked: " ++ crashed.reason

                AskNotStarted notStarted ->
                    notStarted.report

                AskNotOpened notOpened ->
                    Ui.Chat.unopened notOpened.project notOpened.cause

        kept attachments =
            List.map (\attachment -> { name = attachment.name, media = attachment.media, picture = Ui.Chat.Kept attachment.file, item = attachment.item }) (Maybe.withDefault [] attachments)

        drafted uploads =
            List.map (\upload -> { name = upload.name, media = upload.media, picture = Ui.Chat.Drafted upload.data, item = Nothing }) uploads

        acted action =
            case action of
                Protocol.ActionRead read ->
                    { kind = Steps.ReadFile
                    , target = read.path
                    , said = Nothing
                    , trouble = Ui.Chat.Fine
                    , result =
                        Maybe.withDefault ""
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
                    { kind = Steps.Searched
                    , target = "\"" ++ searched.pattern ++ "\""
                    , said = Nothing
                    , trouble = Ui.Chat.Fine
                    , result =
                        if searched.matches == 1 then
                            "1 match"

                        else
                            String.fromInt searched.matches ++ " matches"
                    , output = ""
                    }

                Protocol.ActionLooked search ->
                    { kind = Steps.Looked
                    , target =
                        (if List.isEmpty search.within then
                            "the projects TeaIDE knows"

                         else
                            String.join ", " (List.map tilde search.within)
                        )
                            ++ " for "
                            ++ search.name
                    , said = Nothing
                    , trouble = Ui.Chat.Fine
                    , result =
                        if List.isEmpty search.found then
                            "nothing"

                        else
                            "found " ++ String.join ", " (List.map tilde search.found)
                    , output = ""
                    }

                Protocol.ActionListed listing ->
                    { kind = Steps.Listed
                    , target = tilde listing.path
                    , said = Nothing
                    , trouble = Ui.Chat.Fine
                    , result =
                        if listing.folders == 1 then
                            "1 folder"

                        else
                            String.fromInt listing.folders ++ " folders"
                    , output = ""
                    }

                Protocol.ActionWebSearched searched ->
                    { kind = Steps.WebSearched
                    , target = "for \"" ++ searched.query ++ "\""
                    , said = Nothing
                    , trouble = Ui.Chat.Fine
                    , result =
                        if searched.results == 1 then
                            "1 result"

                        else
                            String.fromInt searched.results ++ " results"
                    , output = searched.output
                    }

                Protocol.ActionWebRead read ->
                    { kind = Steps.WebRead
                    , target = read.url
                    , said = Nothing
                    , trouble = Ui.Chat.Fine
                    , result =
                        if read.words == 1 then
                            "1 word"

                        else if read.words < 1000 then
                            String.fromInt read.words ++ " words"

                        else
                            String.fromInt (read.words // 1000) ++ "," ++ String.right 3 ("00" ++ String.fromInt (modBy 1000 read.words)) ++ " words"
                    , output = read.output
                    }

                Protocol.ActionBrowsed visit ->
                    { kind = Steps.Browsed
                    , target = visit.step
                    , said = Nothing
                    , trouble = Ui.Chat.Fine
                    , result =
                        let
                            page =
                                String.replace "https://" "" (String.replace "http://" "" visit.url)
                        in
                        if String.contains page visit.step then
                            ""

                        else
                            page
                    , output = visit.output
                    }

                Protocol.ActionCloned cloned ->
                    { kind = Steps.Cloned
                    , target = String.replace "https://" "" (String.replace "http://" "" cloned.url)
                    , said = Nothing
                    , trouble = Ui.Chat.Fine
                    , result = tilde cloned.folder
                    , output = ""
                    }

                Protocol.ActionWorktreeMade made ->
                    { kind = Steps.MadeWorktree
                    , target = made.branch
                    , said = Nothing
                    , trouble = Ui.Chat.Fine
                    , result = "from " ++ made.base
                    , output = ""
                    }

                Protocol.ActionModelSwitched switched ->
                    { kind = Steps.SwitchedModel, target = "to " ++ switched.model, said = Nothing, trouble = Ui.Chat.Fine, result = "", output = "" }

                Protocol.ActionCalled call ->
                    let
                        ( kind, trouble ) =
                            case call.outcome of
                                Protocol.CallAnswered ->
                                    ( Steps.Used, Ui.Chat.Fine )

                                Protocol.CallFailed ->
                                    ( Steps.ToolFailed, Ui.Chat.Went "failed" )
                    in
                    { kind = kind, target = call.call, said = Nothing, result = "", trouble = trouble, output = call.output }

                Protocol.ActionFailed failed ->
                    { kind = Steps.Failed
                    , target = "the program"
                    , said = Nothing
                    , result = ""
                    , trouble =
                        Ui.Chat.Went
                            (case failed.unwritten of
                                [] ->
                                    "stopped"

                                _ :: _ ->
                                    "stopped, its edits undone"
                            )
                    , output = Maybe.withDefault "" failed.output
                    }

                Protocol.ActionCallsSpent _ ->
                    { kind = Steps.Failed, target = "this turn's calls", said = Nothing, result = "spent", trouble = Ui.Chat.Fine, output = "" }

                Protocol.ActionKept keeping ->
                    { kind = Steps.Ran, target = keeping.command, said = Nothing, result = "already fails here, edits kept", trouble = Ui.Chat.Fine, output = keeping.first }

                Protocol.ActionOpened opening ->
                    { kind = Steps.Opened
                    , target = projectNamed opening.folder
                    , said = Nothing
                    , trouble = Ui.Chat.Fine
                    , result = tilde opening.folder
                    , output = ""
                    }

                Protocol.ActionChangesShown ->
                    { kind = Steps.Used, target = "the diff", said = Nothing, result = "shown", trouble = Ui.Chat.Fine, output = "" }

                Protocol.ActionPullOpened { pull } ->
                    { kind = Steps.Used, target = "pull request #" ++ String.fromInt pull.number, said = Nothing, result = "opened", trouble = Ui.Chat.Fine, output = "" }

                Protocol.ActionReviewSuggested ->
                    { kind = Steps.Used, target = "the review", said = Nothing, result = "suggested", trouble = Ui.Chat.Fine, output = "" }

                Protocol.ActionServed served ->
                    { kind = Steps.Ran
                    , target = served.command
                    , said = Nothing
                    , trouble = Ui.Chat.Fine
                    , result = Maybe.withDefault "running" served.url
                    , output = ""
                    }

                Protocol.ActionRan ran ->
                    let
                        ( result, trouble ) =
                            case ran.outcome of
                                Protocol.RanDone done ->
                                    ( if done.seconds < 1 then
                                        ""

                                      else
                                        Steps.lasted (toFloat (round done.seconds))
                                    , Ui.Chat.Fine
                                    )

                                Protocol.RanFailed failed ->
                                    ( "", Ui.Chat.Went ("failed, exit " ++ String.fromInt failed.code) )

                                Protocol.RanSkipped after ->
                                    ( Steps.lasted after.seconds, Ui.Chat.Cut "you skipped it" )
                    in
                    { kind = Steps.Ran, target = ran.command, said = ran.why, result = result, trouble = trouble, output = ran.output }

        actedLines action =
            let
                undone cause files =
                    case files of
                        [] ->
                            []

                        [ one ] ->
                            [ Ui.Chat.Filed { text = "No changes kept: " ++ cause ++ ", so its edits to " ++ one ++ " were undone.", keep = Nothing } ]

                        many ->
                            [ Ui.Chat.Filed { text = "No changes kept: " ++ cause ++ ", so its edits to " ++ String.fromInt (List.length many) ++ " files were undone.", keep = Nothing } ]
            in
            case action of
                Protocol.ActionCallsSpent spent ->
                    case undone "this turn used all its calls" spent.unwritten of
                        [] ->
                            [ Ui.Chat.Filed { text = "This turn used all its calls.", keep = Nothing } ]

                        said ->
                            said

                Protocol.ActionFailed failed ->
                    Ui.Chat.Acted (acted action) :: undone "the program failed" failed.unwritten

                Protocol.ActionKept keeping ->
                    [ Ui.Chat.Filed { text = keeping.command ++ " already fails on this machine without this edit: " ++ keeping.first ++ " The edit is kept.", keep = Nothing } ]

                Protocol.ActionChangesShown ->
                    case changedFiles (List.filter (\change -> change.standing /= Protocol.ChangeDiscarded) (Maybe.withDefault [] shownChanges)) of
                        [] ->
                            [ Ui.Chat.Filed { text = "Nothing is changed here.", keep = Nothing } ]

                        button ->
                            button

                Protocol.ActionPullOpened { pull } ->
                    let
                        read =
                            Maybe.andThen
                                (\review ->
                                    if review.pull.repository == pull.repository && review.pull.number == pull.number then
                                        Just review

                                    else
                                        Nothing
                                )
                                reviewing
                    in
                    [ Ui.Chat.Pull
                        { title = pull.title
                        , number = pull.number
                        , by = pull.author ++ " wants to merge " ++ pull.head ++ " into " ++ pull.base
                        , changed =
                            Maybe.map
                                (\review ->
                                    let
                                        sum =
                                            summed review.files
                                    in
                                    { files = List.length review.files + review.more, added = sum.added, removed = sum.removed }
                                )
                                read
                        , checks =
                            case pull.checks of
                                Protocol.ChecksNone ->
                                    Nothing

                                Protocol.ChecksPass ->
                                    Just "Checks pass"

                                Protocol.ChecksRunning ->
                                    Just "Checks are running"

                                Protocol.ChecksFail { count } ->
                                    Just
                                        (if count == 1 then
                                            "1 check fails"

                                         else
                                            String.fromInt count ++ " checks fail"
                                        )
                        }
                    ]

                Protocol.ActionReviewSuggested ->
                    []

                other ->
                    [ Ui.Chat.Acted (acted other) ]

        reviewRow =
            Maybe.withDefault []
                (Maybe.map
                    (\review ->
                        [ Ui.Chat.Reviewed
                            { said =
                                case ( review.standing, List.length (List.filter (\remark -> remark.standing == Protocol.RemarkUnsent) review.remarks) ) of
                                    ( Protocol.ReviewSent _, 0 ) ->
                                        "Review sent · " ++ Ui.Editor.comments (List.length review.remarks)

                                    ( _, unsent ) ->
                                        "Your review · " ++ Ui.Editor.comments unsent ++ ", not sent yet"
                            , open = event (Surfaced Surface.ToReview)
                            }
                        ]
                    )
                    reviewing
                )

        moved line =
            case ( line.by, line.kind ) of
                ( Protocol.MovedByPerson, Protocol.GeneralProject ) ->
                    [ Ui.Chat.Filed { text = "Kept in General.", keep = Nothing } ]

                ( Protocol.MovedByPerson, _ ) ->
                    [ Ui.Chat.Filed { text = "Moved to " ++ line.into ++ ".", keep = Nothing } ]

                ( Protocol.MovedByModel, Protocol.GeneralProject ) ->
                    [ Ui.Chat.Acted { kind = Steps.Moved, target = "to General", said = Nothing, result = "no project", trouble = Ui.Chat.Fine, output = "" } ]

                ( Protocol.MovedByModel, _ ) ->
                    [ Ui.Chat.Acted { kind = Steps.Moved, target = "to " ++ line.into, said = Nothing, result = "main folder", trouble = Ui.Chat.Fine, output = "" } ]

        homing tile =
            case drawn.seat of
                AtHome ->
                    Just
                        (if List.member tile drawn.home then
                            Ui.Chat.OnHome (event (Unpinned tile))

                         else
                            Ui.Chat.OffHome (event (Pinned tile))
                        )

                GuestOfProject _ ->
                    Nothing

                GuestOfChat _ ->
                    Nothing

        reading session =
            let
                tileOf name =
                    "tab:doc:widget:" ++ name

                served found =
                    case Maybe.map .kind (Maybe.andThen .place shownThread) of
                        Just Protocol.GeneralProject ->
                            Nothing

                        _ ->
                            Just found
            in
            { root = Maybe.map (\location -> location.checkout.path) (Maybe.andThen .place shownThread)
            , widget = \name -> Maybe.map (\found -> Ui.Chat.liveWidget { title = found.title, body = found.body, pin = homing (tileOf name) }) (drawn.inChats.draw LiveWidget name)
            , file = \place_ -> served (event (Surfaced (Surface.ToFile (Place.view place_))))
            , apply =
                \words ->
                    case session of
                        ThreadSession _ ->
                            Maybe.andThen served (starting (event (DidIt words)))

                        GoalSession _ ->
                            Nothing
            , say = \words -> Maybe.andThen served (starting (event (SaidNow words)))
            }

        unanswered_ lead fault =
            case fault of
                AskStopped { cause } ->
                    case cause of
                        Protocol.PersonStopped ->
                            Ui.Chat.Stopped

                        _ ->
                            Ui.Chat.Broke (lead ++ faultText fault)

                AskNotOpened notOpened ->
                    Ui.Chat.Failure { said = Ui.Chat.unopened notOpened.project notOpened.cause, report = notOpened.report }

                AskUnreachable unreachable ->
                    Maybe.withDefault (Ui.Chat.Broke (lead ++ faultText fault))
                        (Maybe.map
                            (\notice ->
                                Ui.Chat.Blocked
                                    { title = notice.title
                                    , body = notice.body
                                    , snippets = notice.said
                                    , way = Just { label = "Choose another model", onPress = event (ModelSwitch (Maybe.map .session pickedSession)) }
                                    }
                            )
                            (Agents.modelNotice unreachable.fault)
                        )

                other ->
                    Ui.Chat.Broke (lead ++ faultText other)

        entry session found =
            case found of
                ChatMovedLine line ->
                    moved line

                ChatSaid said ->
                    [ Maybe.withDefault (Ui.Chat.You { text = Maybe.withDefault said.text (Suggestion.asked said.text), attached = kept said.attachments, from = voice said.by })
                        (List.head
                            (List.filterMap
                                (\attachment ->
                                    if attachment.media == "application/vnd.teaide.pin+json" then
                                        String.toInt (String.dropRight 5 (String.dropLeft 4 attachment.name))
                                            |> Maybe.andThen (\pin -> drawn.inChats.pinned { pin = pin, words = said.text, crop = List.head (List.filterMap (\other -> if String.startsWith "image/" other.media then Just other.file else Nothing) (Maybe.withDefault [] said.attachments)) })
                                            |> Maybe.map (\card -> Ui.Chat.Pointed { from = voice said.by, card = card })

                                    else
                                        Nothing
                                )
                                (Maybe.withDefault [] said.attachments)
                            )
                        )
                    ]

                ChatAnswered answer ->
                    [ Ui.Chat.Replied { body = Markdown.view (reading session) answer.text, worked = answer.worked } ]

                ChatAsked question ->
                    [ Ui.Chat.Asked question ]

                ChatActivity activity ->
                    case session of
                        ThreadSession _ ->
                            []

                        _ ->
                            [ Ui.Chat.Activity activity.steps ]

                ChatPlan shownPlan ->
                    [ Ui.Chat.Answer
                        (Ui.Answer.plan
                            (List.map
                                (\step ->
                                    { title = Markdown.phrase (reading session) step.title
                                    , stage =
                                        case step.progress of
                                            Protocol.StepWaiting ->
                                                Ui.Answer.Waiting

                                            Protocol.StepRunning running ->
                                                Ui.Answer.Running running.since

                                            Protocol.StepFinished finished ->
                                                Ui.Answer.Finished finished.seconds
                                    }
                                )
                                shownPlan.steps
                            )
                        )
                    ]

                ChatActed done ->
                    case done.action of
                        Protocol.ActionRead read ->
                            [ Ui.Chat.Read
                                { path = relative read.path
                                , looking = lookingAt (Trail.FileAt { path = relative read.path, line = 1 })
                                , open = event (Surfaced (Surface.ToFile { path = relative read.path, line = 1 }))
                                }
                            ]

                        other ->
                            actedLines other

                ChatUnanswered unanswered ->
                    [ unanswered_ "Not answered: " unanswered.fault ]

                ChatHelped { helpers } ->
                    let
                        shown helper =
                            let
                                helperKey =
                                    Protocol.questionIdToString helper.helper

                                step action =
                                    let
                                        done =
                                            acted action
                                    in
                                    { kind = done.kind
                                    , said =
                                        Maybe.withDefault
                                            ((Steps.phrase done.kind).verb
                                                ++ " "
                                                ++ (case action of
                                                        Protocol.ActionRead read ->
                                                            relative read.path

                                                        _ ->
                                                            done.target
                                                   )
                                            )
                                            done.said
                                    , trouble =
                                        case done.trouble of
                                            Ui.Chat.Fine ->
                                                Nothing

                                            Ui.Chat.Went words ->
                                                Just words

                                            Ui.Chat.Cut words ->
                                                Just words
                                    , took = done.result
                                    }
                            in
                            { key = helperKey
                            , name = helper.name
                            , model = helper.model
                            , brand = helper.brand
                            , seconds =
                                Maybe.withDefault (toFloat (Waited.lasted { chat = Maybe.withDefault "" (Maybe.map .chat (working model)), since = helper.since } model.waited))
                                    (Maybe.map (\until -> toFloat (floor (until - helper.since))) helper.until)
                            , state =
                                case helper.standing of
                                    Protocol.HelperWorks { doing } ->
                                        if List.member (numbered helperKey model) model.helpers.stopping then
                                            Ui.Helpers.Stopping { doing = doing }

                                        else
                                            Ui.Helpers.Works { doing = doing, stop = event (StopHelper helper.helper) }

                                    Protocol.HelperAnswered { text } ->
                                        let
                                            lead =
                                                Maybe.withDefault "" (List.head (List.filter (not << String.isEmpty) (List.map String.trim (String.lines text))))
                                        in
                                        Ui.Helpers.Answered
                                            { lead = String.trim (String.filter (\letter -> letter /= '*' && letter /= '`' && letter /= '#') lead)
                                            , whole =
                                                if String.trim text == lead then
                                                    Nothing

                                                else
                                                    Just (Markdown.view (reading session) text)
                                            }

                                    Protocol.HelperFailed { fault } ->
                                        case fault of
                                            AskStopped { cause } ->
                                                case cause of
                                                    Protocol.PersonStopped ->
                                                        Ui.Helpers.Stopped

                                                    _ ->
                                                        Ui.Helpers.Broke ("Not finished: " ++ faultText fault)

                                            _ ->
                                                Ui.Helpers.Broke ("Not finished: " ++ faultText fault)
                            , did = List.map step helper.did
                            , fold =
                                if List.member (numbered helperKey model) model.helpers.open then
                                    Ui.Helpers.Open

                                else
                                    Ui.Helpers.Folded
                            , onFold = \fold -> event (HelperShown helper.helper fold)
                            }
                    in
                    case List.map shown helpers of
                        leading :: rest ->
                            [ Ui.Chat.Helped leading rest ]

                        [] ->
                            []

                ChatGroomed { groom } ->
                    let
                        pickedKey at =
                            ( Protocol.groomIdToString groom.groom, at )

                        reader =
                            reading session

                        cited place_ words =
                            Maybe.withDefault (Ui.Answer.inlineCode words)
                                (Maybe.andThen
                                    (\linked -> Maybe.map (\open -> Ui.Answer.fileLink { path = place_.path, line = Maybe.withDefault 1 place_.line, open = open } [ Html.text words ]) (reader.file linked))
                                    (Place.linked reader.root (place_.path ++ ":" ++ String.fromInt (Maybe.withDefault 1 place_.line)))
                                )
                    in
                    case groom.stage of
                        Protocol.GroomStopped ->
                            [ Ui.Chat.Stopped ]

                        Protocol.GroomDeclined ->
                            []

                        Protocol.GroomFailed { who, fault } ->
                            [ unanswered_
                                ((case who of
                                    Protocol.FirstSeat ->
                                        groom.first.name

                                    Protocol.SecondSeat ->
                                        groom.second.name
                                 )
                                    ++ " did not finish its part: "
                                )
                                fault
                            ]

                        _ ->
                            [ Ui.Chat.Answer
                                (Ui.Answer.page
                                    (Ui.Groom.view
                                        { phrase = Markdown.phrase reader
                                        , prose = Markdown.view reader
                                        , place = \place_ -> cited place_ (place_.path ++ Maybe.withDefault "" (Maybe.map (\line -> ":" ++ String.fromInt line) place_.line))
                                        , picked = \at -> Dict.get (pickedKey at) model.picks
                                        , onPick = \at option -> event (GroomPicked groom.groom at option)
                                        , onStep = \step -> event (GroomStepped groom step)
                                        }
                                        groom
                                    )
                                )
                            ]

                ChatFailedReply failed ->
                    [ Maybe.withDefault (Ui.Chat.Broke failed.reason) (Maybe.map (\report -> Ui.Chat.Failure { said = failed.reason, report = report }) failed.report) ]

                ChatPaused paused ->
                    [ Ui.Chat.Filed { text = "Paused: used its budget of " ++ Agents.grouped paused.budget ++ " tokens. Continue?", keep = Just { label = "Continue", onPress = event (ContinueGoal paused.goal paused.next) } } ]

                ChatWorkspaces workspaces ->
                    let
                        choice target =
                            { label = target.label, path = target.path, open = event (OpenWorkspace target.path) }
                    in
                    case ( workspaces.direct, workspaces.choices ) of
                        ( Just folder, _ ) ->
                            [ Ui.Chat.Acted { kind = Steps.Opened, target = projectNamed folder, said = Nothing, result = tilde folder, trouble = Ui.Chat.Fine, output = "" } ]

                        ( Nothing, leading :: rest ) ->
                            [ Ui.Chat.WorkspaceChoices { project = workspaces.project, first = choice leading, rest = List.map choice rest } ]

                        ( Nothing, [] ) ->
                            []

                ChatEdited edited ->
                    let
                        diff =
                            Protocol.diffIdToString edited.diff

                        touched path before after state verb =
                            let
                                counted =
                                    Unified.counts before after

                                builtIn =
                                    event (Surfaced (Surface.ToDiff { diff = diff, path = path }))

                                subject =
                                    Protocol.FileChangedSubject
                                        { checkout = Maybe.withDefault "" (Maybe.map (\location -> location.checkout.path) (Maybe.andThen .place (Maybe.andThen .thread showing)))
                                        , path = path
                                        , before = before
                                        , after = after
                                        , standing = state
                                        }

                                opener =
                                    Maybe.andThen (\widget -> List.head (List.filter (\candidate -> candidate.widget == widget) drawn.inChats.openers)) drawn.inChats.always
                            in
                            { verb = verb
                            , path = path
                            , added = counted.added
                            , removed = counted.removed
                            , looking = lookingAt (Trail.DiffOf { diff = diff, path = path })
                            , open = Maybe.withDefault builtIn (Maybe.map (\choice -> event (OpenedWith { widget = choice.widget, subject = subject })) opener)
                            , with =
                                case drawn.inChats.openers of
                                    [] ->
                                        Nothing

                                    openers ->
                                        Just
                                            { via = Maybe.map .title opener
                                            , openers =
                                                if model.openWith == Just path then
                                                    Ui.Chat.OpenersShown

                                                else
                                                    Ui.Chat.OpenersShut
                                            , toggle = event (OpenWith path)
                                            , choices =
                                                { title = "Editor", mark = "built in", note = "diff beside the chat", open = builtIn }
                                                    :: List.map (\widget -> { title = widget.title, mark = "yours", note = "claims file.changed", open = event (OpenedWith { widget = widget.widget, subject = subject }) }) openers
                                            , always =
                                                List.filterMap
                                                    (\widget ->
                                                        if Just widget.widget == Maybe.map .widget opener then
                                                            Nothing

                                                        else
                                                            Just { label = "Always open changed files with " ++ widget.title, set = event (AlwaysWith (Just widget.widget)) }
                                                    )
                                                    openers
                                                    ++ List.map (\_ -> { label = "Always open changed files with Editor", set = event (AlwaysWith Nothing) }) (List.filterMap identity [ opener ])
                                            }
                            }

                        files =
                            List.filter (\change -> change.diff == edited.diff) (Maybe.withDefault [] shownChanges)
                    in
                    [ Ui.Chat.Edited
                        (if List.isEmpty files then
                            List.map
                                (\hunk ->
                                    touched hunk.file
                                        hunk.before
                                        hunk.after
                                        Protocol.ChangeUndecided
                                        (if String.isEmpty hunk.before then
                                            "Created"

                                         else
                                            "Edited"
                                        )
                                )
                                (drawn.files edited.diff)

                         else
                            List.map
                                (\change ->
                                    touched change.file
                                        change.before
                                        change.after
                                        change.standing
                                        (case change.status of
                                            Protocol.ChangeAdded ->
                                                "Created"

                                            Protocol.ChangeModified ->
                                                "Edited"

                                            Protocol.ChangeDeleted ->
                                                "Deleted"
                                        )
                                )
                                files
                        )
                    ]

                ChatOffered offer ->
                    [ Ui.Chat.Offer { label = "Do it", onPress = event (DidIt offer.text) } ]

                ChatAgentSaid said ->
                    [ spokenBy said.agent said.answering (Ui.Chat.Answer (Markdown.view (reading session) said.text)) ]

                ChatAgentActed done ->
                    case done.action of
                        Protocol.ActionServed served ->
                            [ spokenBy done.agent
                                done.answering
                                (if List.member served.name model.stopped then
                                    Ui.Chat.Filed { text = served.command ++ " stopped.", keep = Nothing }

                                 else
                                    Ui.Chat.Filed
                                        { text = served.command ++ " keeps running in this lane" ++ Maybe.withDefault "" (Maybe.map (\url -> " at " ++ url) served.url) ++ "."
                                        , keep = Just { label = "Stop", onPress = event (Roomed (ServingStopped served.name)) }
                                        }
                                )
                            ]

                        other ->
                            List.map (spokenBy done.agent done.answering) (actedLines other)

                ChatAgentEdited edited ->
                    [ spokenBy edited.agent edited.answering (Ui.Chat.Line { verb = "Edited", target = edited.path, counts = Just { added = edited.added, removed = edited.removed }, by = "", git = Nothing }) ]

                ChatGave gave ->
                    [ Ui.Chat.By { face = Ui.Os.Lettered (personOf gave.by), lane = Nothing, answering = Nothing }
                        (Ui.Chat.Line
                            { verb = "Gave"
                            , target = "task " ++ String.fromInt gave.task ++ " to " ++ agentNamed gave.agent
                            , counts = Nothing
                            , by =
                                Maybe.withDefault ("lease " ++ String.fromInt gave.lease)
                                    (Maybe.map (\before -> "its claim moved, lease " ++ String.fromInt before ++ " → " ++ String.fromInt gave.lease) gave.before)
                            , git = Nothing
                            }
                        )
                    ]

                ChatPlanned ->
                    planned

                ChatCheckpoint point ->
                    [ spokenBy point.agent Nothing (Ui.Chat.Line (checkpointed point)) ]

                ChatMade made ->
                    [ let
                          name =
                              Protocol.widgetIdToString made.widget

                          tile =
                              "tab:doc:widget:" ++ name
                      in
                      Ui.Chat.Made
                          { widget = name
                          , name = Maybe.withDefault name made.title
                          , open = event (OpenedWidget tile)
                          , pin = homing tile
                          }
                    ]

                ChatWidgetRunning made ->
                    let
                        name =
                            Protocol.widgetIdToString made.widget

                        tile =
                            "tab:doc:widget:" ++ name
                    in
                    [ Ui.Chat.WidgetRunning
                        { widget = name
                        , title = made.title
                        , body = Maybe.map .body (drawn.inChats.draw LiveWidget name)
                        , undo = starting (event (UndidWidget made.question made.widget))
                        , pin = homing tile
                        }
                    ]

                ChatWidgetUndone undone ->
                    [ Ui.Chat.WidgetUndone undone.text ]

        consentCard =
            Maybe.map
                (\pending ->
                    Ui.Chat.Filed
                        { text = Maybe.withDefault "The agent needs your consent." pending.consent.said
                        , keep = Just { label = "Review", onPress = event (ReviewConsent pending.route pending.consent.consent) }
                        }
                )
                (chatConsent model)

        unlessSent ask card =
            case Answers.wait (numbered (Protocol.decisionIdToString ask) model) model.answers of
                Just _ ->
                    Ui.Chat.Doing (Ui.Running.waiting { step = "Sending your answer", seconds = Nothing }) []

                Nothing ->
                    card

        stood project state =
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
                            , command = asked.command
                            , choices = List.map (\option -> { label = option, onPress = event (Answered id option) }) asked.options
                            }
                        ]
                        (Maybe.map (\choice -> [ Ui.Chat.You { text = choice, attached = [], from = Ui.Chat.Yours drawn.you }, Ui.Chat.Doing (Ui.Running.waiting { step = "Sending your answer", seconds = Nothing }) [] ]) (Answers.chose (numbered id model) model.answers))

                ChatNeedsRun asked ->
                    [ unlessSent asked.ask
                        (Ui.Chat.Trust
                            { project = Maybe.withDefault thisName (Maybe.map .name shownProject)
                            , folder = tilde asked.folder
                            , runs = Ui.Chat.Commands asked.commands
                            , allow = event (RunAnswered asked.ask Protocol.RunAllowed)
                            , later = event (RunAnswered asked.ask Protocol.RunNotNow)
                            }
                        )
                    ]

                ChatNeedsCapability asked ->
                    [ unlessSent asked.ask
                        (Ui.Chat.Capability
                            { capability = asked.capability
                            , agent =
                                case asked.asker of
                                    Just named ->
                                        named
    
                                    Nothing ->
                                        Maybe.withDefault "The agent" (Maybe.map (\face -> (Ui.Os.whose face).name) (agent drawn.chosen model))
                            , why = asked.why
                            , command = asked.command
                            , place = Maybe.withDefault thisName (Maybe.map .name shownProject)
                            , answer = \reply -> event (CapabilityAnswered asked.ask reply)
                            }
                        )
                    ]

                ChatNeedsConsent _ ->
                    []

                ChatWorking doing ->
                    case ( consentCard, permissions project doing.goal ) of
                        ( Just _, _ ) ->
                            []

                        ( Nothing, [] ) ->
                            let
                                helping entry_ =
                                    case entry_ of
                                        ChatHelped { helpers } ->
                                            List.any (\helper -> helper.until == Nothing) helpers

                                        _ ->
                                            False

                                plainly =
                                    [ Ui.Chat.Doing
                                        (Ui.Running.waiting
                                            { step = Maybe.withDefault "Preparing the request" doing.step
                                            , seconds = Maybe.map (\step -> toFloat (Waited.seconds step model.waited)) (working model)
                                            }
                                        )
                                        []
                                    ]

                                extent item keys =
                                    if List.member item keys then
                                        Ui.Running.Whole

                                    else
                                        Ui.Running.Brief

                                live running command =
                                    let
                                        skip =
                                            event (SkippedCommand running.question command.key)
                                    in
                                    { said = Maybe.withDefault command.line command.why
                                    , seconds = Just command.seconds
                                    , state =
                                        case ( Dict.member command.key running.ending, command.pulse ) of
                                            ( _, Protocol.CommandOver ) ->
                                                Ui.Running.Ended

                                            ( True, _ ) ->
                                                Ui.Running.Ending

                                            ( False, Protocol.CommandWorking ) ->
                                                Ui.Running.Works { skip = skip }

                                            ( False, Protocol.CommandUnseen ) ->
                                                Ui.Running.Unseen

                                            ( False, Protocol.CommandIdle idle ) ->
                                                Ui.Running.DoesNothing { seconds = idle.seconds, skip = skip }
                                    , command = Maybe.map (\_ -> { line = command.line, extent = extent command.key running.lines, onExtent = \next -> event (CommandShown command.key next) }) command.why
                                    , output = Maybe.map (\text -> { text = text, extent = extent command.key running.outputs, onExtent = \next -> event (OutputShown command.key next) }) command.output
                                    }
                            in
                            case Maybe.map (\running -> ( running, Just running.question == doing.question, running.commands )) model.running of
                                Just ( running, True, leading :: rest ) ->
                                    [ Ui.Chat.Doing (live running leading) (List.map (live running) rest) ]

                                _ ->
                                    if List.any helping (Maybe.withDefault [] (Maybe.map .entries shownThread)) then
                                        []

                                    else
                                        plainly

                        ( Nothing, cards ) ->
                            cards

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
                    Ui.Chat.Doing (Ui.Running.waiting { step = "Sending", seconds = Nothing }) []

                Unconfigured HelpersNeedKey ->
                    Ui.Chat.Blocked
                        { title = "An API key is needed"
                        , body = Agents.modelFaultText Protocol.HelperOnPlan
                        , snippets = []
                        , way = Just { label = "Set up a model", onPress = event ModelNeeded }
                        }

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
                        { project = projectNamed asked.folder
                        , folder = tilde asked.folder
                        , runs = Ui.Chat.Programs asked.runs
                        , allow = event (Trusted asked.runs)
                        , later = event TrustLater
                        }

                Unopened unopened ->
                    Ui.Chat.Failure { said = Ui.Chat.unopened unopened.project unopened.cause, report = unopened.report }

                Said words ->
                    Ui.Chat.Blocked { title = "Not started", body = words, snippets = [], way = Nothing }

        sayingTurns progress saying =
            let
                bubble message =
                    Ui.Chat.You { text = message.text, attached = drafted message.uploads, from = Ui.Chat.Yours drawn.you }
            in
            case saying of
                Writing ->
                    progress

                Sending message ->
                    progress ++ [ bubble message, Ui.Chat.Doing (Ui.Running.waiting { step = "Sending", seconds = Nothing }) [] ]

                Starting message ->
                    bubble message
                        :: (case progress of
                                [] ->
                                    [ Ui.Chat.Doing (Ui.Running.waiting { step = "Waiting for the model", seconds = Nothing }) [] ]

                                _ ->
                                    progress
                           )

                Refused message refusal ->
                    progress ++ [ bubble message, blocked refusal ]

        mainOf project =
            Maybe.map (workspaceOf project project.kind)
                (List.head (List.filter (\checkout -> checkout.kind == Protocol.MainFolder) project.checkouts ++ project.checkouts))

        freshPlace target =
            let
                found wanted =
                    Maybe.withDefault Ui.Chat.Unfiled (Maybe.map Ui.Chat.Placed (Maybe.andThen mainOf (List.head (List.filter wanted projects.listed))))
            in
            case target of
                General ->
                    Ui.Chat.Unfiled

                Here ->
                    found (\project -> project.key == projects.this)

                Into folder ->
                    found (\project -> project.folder == folder)

        invitation =
            case model.arrival of
                OpenedWorkspace ->
                    Ui.Chat.Invitation
                        ("Opened "
                            ++ (case model.pane of
                                    Fresh { target } ->
                                        case target of
                                            Into folder ->
                                                projectNamed folder

                                            _ ->
                                                thisName

                                    _ ->
                                        thisName
                               )
                            ++ ". Ask a question about this workspace or start work here."
                        )

                NewConversation ->
                    Ui.Chat.Invitation "Ask a question, open a workspace, or tell an agent what to do."

        ( title, turns ) =
            case model.pane of
                Unpicked ->
                    ( "New chat", [ invitation ] )

                Fresh fresh ->
                    case fresh.saying of
                        Writing ->
                            ( "New chat", [ invitation ] )

                        saying ->
                            ( "New chat", sayingTurns [] saying )

                Showing shown ->
                    Maybe.withDefault
                        ( Maybe.withDefault "Chat" (Maybe.map .title (List.head (List.filter (\row -> row.session == shown.session) model.rows)))
                        , case shown.saying of
                            Writing ->
                                [ Ui.Chat.Doing (Ui.Running.waiting { step = "Opening the chat", seconds = Nothing }) [] ]

                            saying ->
                                sayingTurns [] saying
                        )
                        (Maybe.map
                            (\thread ->
                                let
                                    summary seen inTurn =
                                        if List.isEmpty inTurn then
                                            []

                                        else
                                            changedFiles (List.filter (\change -> List.member change.diff seen && change.standing /= Protocol.ChangeDiscarded) (Maybe.withDefault [] shownChanges))

                                    suggestedLast =
                                        List.foldl
                                            (\found suggested ->
                                                case found of
                                                    ChatSaid _ ->
                                                        []

                                                    ChatAnswered answer ->
                                                        suggested ++ Markdown.applicable (reading thread.session) answer.text

                                                    _ ->
                                                        suggested
                                            )
                                            []
                                            thread.entries

                                    suggests found =
                                        case found of
                                            ChatActed { action } ->
                                                action == Protocol.ActionReviewSuggested

                                            _ ->
                                                False

                                    reviewTurn =
                                        List.length
                                            (List.filter
                                                (\found ->
                                                    case found of
                                                        ChatSaid _ ->
                                                            True

                                                        _ ->
                                                            False
                                                )
                                                (Tuple.second
                                                    (List.foldr
                                                        (\found ( passed, before ) ->
                                                            if passed || suggests found then
                                                                ( True, found :: before )

                                                            else
                                                                ( False, before )
                                                        )
                                                        ( False, [] )
                                                        thread.entries
                                                    )
                                                )
                                            )

                                    reviewed turn =
                                        if turn == reviewTurn && List.any suggests thread.entries then
                                            reviewRow

                                        else
                                            []

                                    ( seenAll, lastTurn, ( shownTurns, built ) ) =
                                        List.foldl
                                            (\found ( seen, inTurn, ( turn, done ) ) ->
                                                case found of
                                                    ChatSaid _ ->
                                                        ( seen, [], ( turn + 1, List.reverse (entry thread.session found) ++ reviewed turn ++ summary seen inTurn ++ done ) )

                                                    ChatEdited edited ->
                                                        ( edited.diff :: seen, edited.diff :: inTurn, ( turn, List.reverse (entry thread.session found) ++ done ) )

                                                    _ ->
                                                        ( seen, inTurn, ( turn, List.reverse (entry thread.session found) ++ done ) )
                                            )
                                            ( [], [], ( 0, [] ) )
                                            (List.filter
                                                (\found ->
                                                    case ( found, shown.saying ) of
                                                        ( ChatOffered _, Writing ) ->
                                                            List.isEmpty suggestedLast

                                                        ( ChatOffered _, _ ) ->
                                                            False

                                                        _ ->
                                                            True
                                                )
                                                thread.entries
                                            )
                                in
                                ( thread.title
                                , List.reverse
                                    ((case thread.state of
                                        ChatWorking _ ->
                                            []

                                        _ ->
                                            reviewed shownTurns
                                     )
                                        ++ (case ( thread.state, List.filter (\change -> List.member change.diff lastTurn && change.standing == Protocol.ChangeUndecided) (Maybe.withDefault [] shownChanges) ) of
                                        ( ChatWorking _, [] ) ->
                                            []

                                        _ ->
                                            summary seenAll lastTurn
                                     )
                                        ++ built
                                    )
                                    ++ Maybe.withDefault []
                                        (Maybe.andThen
                                            (\preview ->
                                                Maybe.map
                                                    (\widget ->
                                                        [ Ui.Chat.WidgetPreview
                                                            { title = preview.title
                                                            , body = widget.body
                                                            , keep = event (KeptWidgetPreview preview.question preview.revision)
                                                            , revise = event RevisedWidgetPreview
                                                            }
                                                        ]
                                                    )
                                                    (drawn.inChats.draw WorkingPreview (Protocol.widgetIdToString preview.revision.widget))
                                            )
                                            thread.preview
                                        )
                                    ++ sayingTurns
                                        (Maybe.withDefault [] (Maybe.map List.singleton consentCard)
                                            ++ (case ( thread.state, thread.room ) of
                                                    ( ChatWorking _, Just room ) ->
                                                        List.map (\work -> Ui.Chat.Doing (Ui.Running.waiting { step = agentNamed work.agent ++ " · " ++ String.toLower (String.left 1 work.step) ++ String.dropLeft 1 work.step, seconds = Nothing }) []) room.working

                                                    _ ->
                                                        case groomNow of
                                                            Just (Protocol.GroomReading _) ->
                                                                []

                                                            Just (Protocol.GroomComparing _) ->
                                                                []

                                                            Just (Protocol.GroomWriting _) ->
                                                                []

                                                            _ ->
                                                                stood shown.project thread.state
                                               )
                                        )
                                        shown.saying
                                )
                            )
                            shown.thread
                        )

        currentWorkspace =
            case model.pane of
                Showing shown ->
                    Maybe.withDefault
                        (Maybe.withDefault Ui.Chat.Unfiled (Maybe.map (\row -> placeOf row.place) (List.head (List.filter (\row -> row.session == shown.session) model.rows))))
                        (Maybe.map (\thread -> placeOf thread.place) shown.thread)

                Fresh fresh ->
                    freshPlace fresh.target

                Unpicked ->
                    Ui.Chat.Unfiled

        navigation =
            case ( selectedChat model, model.workspaceStatus ) of
                ( Just chat, Just ( session, feedback ) ) ->
                    if chat.session == session then
                        case feedback of
                            OpeningWorkspace ->
                                [ Ui.Chat.Doing (Ui.Running.waiting { step = "Opening workspace", seconds = Nothing }) [] ]

                            WorkspaceProblem reason ->
                                [ Ui.Chat.Broke reason ]

                    else
                        []

                _ ->
                    []

        viewersOf chat =
            List.filterMap
                (\present ->
                    if present.item == Just chat then
                        Just present.person

                    else
                        Nothing
                )
                drawn.present

        typistsOf chat =
            List.filterMap
                (\present ->
                    if present.typing == Just chat then
                        Just present.person

                    else
                        Nothing
                )
                drawn.present

        voice by =
            case ( by, drawn.seat ) of
                ( Nothing, AtHome ) ->
                    Ui.Chat.Yours drawn.you

                ( Nothing, _ ) ->
                    Ui.Chat.Theirs
                        (Maybe.withDefault { name = "Owner", colour = Ui.Os.Purple }
                            (List.head (List.filterMap (\present -> if present.seat == Ui.Os.Owner then Just present.person else Nothing) drawn.present))
                        )

                ( Just steerer, _ ) ->
                    if steerer.name == drawn.you.name then
                        Ui.Chat.Yours drawn.you

                    else
                        Ui.Chat.Theirs
                            (Maybe.withDefault { name = steerer.name, colour = Ui.Os.Gray }
                                (List.head (List.filter (\someone -> someone.name == steerer.name) (List.map .person drawn.present)))
                            )

        roomSheets =
            let
                closed =
                    event (Roomed SheetClosed)

                chatTitle =
                    Maybe.withDefault "this chat" (Maybe.map .title (selectedChat model))

                effective found =
                    Maybe.withDefault found.roles (Maybe.map (\allowed -> List.filter (\role -> List.member role allowed) found.roles) found.allowed)

                roleWords role =
                    case role of
                        Protocol.RoomBuilder ->
                            ( "Builder", "Takes plan tasks and writes code." )

                        Protocol.RoomAnswerer ->
                            ( "Answerer", "Answers questions in the room and never edits. Questions asked without @ go to it." )

                        Protocol.RoomReviewer ->
                            ( "Reviewer", "Checks every checkpoint of another agent before it merges: a cross-check." )

                        Protocol.RoomTester ->
                            ( "Tester", "Runs the tests and writes new ones for others’ work." )

                enumerated words =
                    case List.reverse words of
                        [] ->
                            "no role"

                        [ one ] ->
                            one

                        last :: before ->
                            String.join ", " (List.reverse before) ++ " and " ++ last
            in
            case ( model.roomSheet, roomShown ) of
                ( Giving giving, Just room ) ->
                    let
                        task =
                            List.head (List.filter (\found -> found.number == giving.task) room.plan)

                        holder =
                            Maybe.andThen
                                (\found ->
                                    case found.claim of
                                        Protocol.ClaimHeld held ->
                                            Just held

                                        Protocol.ClaimOpen ->
                                            Nothing
                                )
                                task

                        builders =
                            List.filter (\found -> List.member Protocol.RoomBuilder (effective found)) room.agents

                        chosen =
                            Maybe.withDefault (Maybe.withDefault "" (Maybe.map .key (List.head (List.filter (\found -> Just found.key /= Maybe.map .agent holder) builders))))
                                giving.agent

                        pickedAgent =
                            roomAgent chosen

                        before =
                            List.filter (\found -> found.key /= chosen) builders

                        option found =
                            Ui.Os.Choosable { label = agentNamed found.key, onPick = event (Roomed (GivePicked found.key)) }

                        split =
                            List.foldl
                                (\found ( ahead, behind, seen ) ->
                                    if found.key == chosen then
                                        ( ahead, behind, True )

                                    else if seen then
                                        ( ahead, behind ++ [ option found ], seen )

                                    else
                                        ( ahead ++ [ option found ], behind, seen )
                                )
                                ( [], [], False )
                                builders

                        ( optionsBefore, optionsAfter, _ ) =
                            split
                    in
                    [ Ui.Os.widgetSheet
                        { heading =
                            "Give task "
                                ++ String.fromInt giving.task
                                ++ " to "
                                ++ Maybe.withDefault "an agent" (Maybe.map (\found -> found.owner.name ++ "’s " ++ found.name) pickedAgent)
                                ++ "?"
                        , close = closed
                        , body =
                            [ Ui.Os.lede ("Plan · " ++ chatTitle)
                            , Ui.Os.choice
                                { chooser = Ui.Os.Switcher
                                , label = Maybe.withDefault "" (Maybe.map (\found -> String.fromInt found.number ++ " · " ++ found.title) task)
                                , before = optionsBefore
                                , picked = { label = agentNamed chosen, onPick = event (Roomed (GivePicked chosen)) }
                                , after = optionsAfter
                                , helper =
                                    if List.length before > 0 then
                                        "Both agents work at once, each in its own lane."

                                    else
                                        "Only builders take plan tasks."
                                }
                            , Ui.Os.section "What goes with it"
                                [ Ui.Os.listing
                                    (Maybe.withDefault []
                                        (Maybe.map
                                            (\held ->
                                                [ Ui.Os.Lined
                                                    { leader = Ui.Os.Glyphed "branch"
                                                    , title =
                                                        "Its claim · "
                                                            ++ (if List.isEmpty held.holds then
                                                                    "nothing held yet"

                                                                else
                                                                    String.join ", " held.holds
                                                               )
                                                            ++ " · lease "
                                                            ++ String.fromInt held.lease
                                                            ++ " → "
                                                            ++ String.fromInt room.nextLease
                                                    , detail = agentNamed held.agent ++ " lets go of it; only " ++ Maybe.withDefault chosen (Maybe.map .name pickedAgent) ++ " changes it from now on."
                                                    , presses = []
                                                    }
                                                ]
                                            )
                                            holder
                                        )
                                        ++ Maybe.withDefault []
                                            (Maybe.map
                                                (\found ->
                                                    [ Ui.Os.Lined
                                                        { leader = Ui.Os.Glyphed "branch"
                                                        , title = found.name ++ "’s lane · " ++ found.lane
                                                        , detail = "With " ++ found.owner.name ++ "’s model, from head " ++ String.left 7 room.head ++ ". Its claim starts at lease " ++ String.fromInt room.nextLease ++ "."
                                                        , presses = []
                                                        }
                                                    ]
                                                )
                                                pickedAgent
                                            )
                                    )
                                ]
                            , Ui.Os.presses
                                [ { weight = Ui.Os.Plain, label = "Cancel", onPress = closed }
                                , { weight = Ui.Os.Lead
                                  , label =
                                        case holder of
                                            Just _ ->
                                                "Reassign"

                                            Nothing ->
                                                "Assign"
                                  , onPress = event (Roomed (Gave chosen))
                                  }
                                ]
                            ]
                        }
                    ]

                ( Carded agentKey, Just room ) ->
                    Maybe.withDefault []
                        (Maybe.map
                            (\found ->
                                let
                                    owns =
                                        found.owner.name == drawn.you.name

                                    ownsRoom =
                                        room.owner.name == drawn.you.name

                                    roles =
                                        [ Protocol.RoomBuilder, Protocol.RoomAnswerer, Protocol.RoomReviewer, Protocol.RoomTester ]

                                    narrowedHere =
                                        found.allowed == Just [ Protocol.RoomReviewer ]
                                in
                                [ Ui.Os.widgetSheet
                                    { heading = agentNamed found.key
                                    , close = closed
                                    , body =
                                        [ Ui.Os.lede (found.model ++ " · runs on " ++ found.owner.name ++ "’s computer · " ++ found.owner.name ++ "’s account pays · lane " ++ found.lane)
                                        , Ui.Os.section
                                            ("Roles · "
                                                ++ (if owns then
                                                        "you set them"

                                                    else
                                                        found.owner.name ++ " sets them"
                                                   )
                                            )
                                            (Ui.Os.listing
                                                (List.map
                                                    (\role ->
                                                        let
                                                            ( heading, detail ) =
                                                                roleWords role

                                                            has =
                                                                List.member role found.roles
                                                        in
                                                        Ui.Os.Lined
                                                            { leader =
                                                                Ui.Os.Glyphed
                                                                    (if has then
                                                                        "checkbox-checked"

                                                                     else
                                                                        "checkbox"
                                                                    )
                                                            , title = heading
                                                            , detail = detail
                                                            , presses =
                                                                if owns then
                                                                    [ { weight = Ui.Os.Light
                                                                      , label =
                                                                            if has then
                                                                                "Remove"

                                                                            else
                                                                                "Add"
                                                                      , onPress =
                                                                            event
                                                                                (Roomed
                                                                                    (RolesSet
                                                                                        { agent = found.key
                                                                                        , roles =
                                                                                            if has then
                                                                                                List.filter ((/=) role) found.roles

                                                                                            else
                                                                                                List.filter (\each -> each == role || List.member each found.roles) roles
                                                                                        }
                                                                                    )
                                                                                )
                                                                      }
                                                                    ]

                                                                else
                                                                    []
                                                            }
                                                    )
                                                    roles
                                                )
                                                :: (if owns then
                                                        []

                                                    else
                                                        [ Ui.Os.helper ("Only " ++ found.owner.name ++ " sets " ++ found.name ++ "’s roles: it runs on their account and their machine.") ]
                                                   )
                                            )
                                        , Ui.Os.section "In this room"
                                            ((if ownsRoom then
                                                [ Ui.Os.choice
                                                    { chooser = Ui.Os.Radios
                                                    , label = "What " ++ found.name ++ " may do here"
                                                    , before = []
                                                    , picked =
                                                        if narrowedHere then
                                                            { label = "Reviewer only", onPick = closed }

                                                        else
                                                            { label = "Every role " ++ (if owns then "you give" else found.owner.name ++ " gives") ++ " it", onPick = closed }
                                                    , after =
                                                        [ if narrowedHere then
                                                            Ui.Os.Choosable { label = "Every role " ++ (if owns then "you give" else found.owner.name ++ " gives") ++ " it", onPick = event (Roomed (Narrowed { agent = found.key, allowed = Nothing })) }

                                                          else
                                                            Ui.Os.Choosable { label = "Reviewer only", onPick = event (Roomed (Narrowed { agent = found.key, allowed = Just [ Protocol.RoomReviewer ] })) }
                                                        ]
                                                    , helper = "You own this room: you can narrow what " ++ (if owns then "you give" else found.owner.name ++ " gives") ++ " " ++ found.name ++ " here, never widen it."
                                                    }
                                                ]

                                              else
                                                [ Ui.Os.lede (room.owner.name ++ ", the room’s owner, can narrow these here, never widen them.") ]
                                             )
                                                ++ [ Ui.Os.helper ("In this room " ++ found.name ++ " is " ++ enumerated (List.map (Tuple.first << roleWords) (effective found)) ++ ".") ]
                                            )
                                        , Ui.Os.presses [ { weight = Ui.Os.Lead, label = "Done", onPress = closed } ]
                                        ]
                                    }
                                ]
                            )
                            (roomAgent agentKey)
                        )

                _ ->
                    []

        pickedSession =
            case model.pane of
                Showing shown ->
                    Just { project = shown.project, session = shown.session }

                _ ->
                    Nothing

        removalOf trash chat row =
            case ( drawn.seat, row.session ) of
                ( AtHome, ThreadSession { conversation } ) ->
                    let
                        hiding starter =
                            { label = "Hide " ++ row.title, question = "Hide “" ++ row.title ++ "”?", detail = starter ++ " started this chat. It leaves your list and stays in theirs.", verb = "Hide" }

                        deleting =
                            { label = "Delete " ++ row.title, question = "Delete “" ++ row.title ++ "”?", detail = "You can’t undo this. Files and widgets it made stay.", verb = "Delete" }

                        stopping =
                            { deleting | question = "Stop and delete “" ++ row.title ++ "”?", detail = "Its agent is still working. " ++ deleting.detail, verb = "Stop and delete" }

                        said =
                            case ( row.origin, row.state ) of
                                ( Just (Protocol.TheirChat theirs), _ ) ->
                                    hiding theirs.starter

                                ( Just Protocol.YourSharedChat, _ ) ->
                                    { deleting | question = "Delete “" ++ row.title ++ "” for everyone?", detail = "You shared this chat, so it also goes for the people you shared it with. " ++ deleting.detail }

                                ( _, ChatWorking _ ) ->
                                    stopping

                                ( _, ChatNeedsYou _ ) ->
                                    stopping

                                ( _, ChatNeedsRun _ ) ->
                                    stopping

                                ( _, ChatNeedsCapability _ ) ->
                                    stopping

                                ( _, ChatNeedsConsent _ ) ->
                                    stopping

                                _ ->
                                    deleting
                    in
                    Just
                        { label = said.label
                        , onAsk = event (RemovalAsked (chatKey chat))
                        , asked =
                            if model.removing == Just (chatKey chat) then
                                Just
                                    { question = said.question
                                    , detail = said.detail
                                    , verb = said.verb
                                    , onKeep = event (RemovalKept trash)
                                    , onGo = \next -> event (Removed { project = chat.project, conversation = conversation, focus = Maybe.withDefault Ui.Chat.newId (Maybe.map Ui.Chat.rowId next) })
                                    }

                            else
                                Nothing
                        }

                _ ->
                    Nothing

        rows =
            List.filter (\row -> not (List.member (chatKey (chatIn row)) model.leaving)) model.rows

        chatIn row =
            { project = Maybe.withDefault projects.this (Maybe.map .project row.place), session = row.session }

        folders =
            let
                general =
                    case drawn.seat of
                        AtHome ->
                            List.filter (\project -> project.kind == Protocol.GeneralProject) projects.listed

                        GuestOfProject _ ->
                            []

                        GuestOfChat _ ->
                            []

                here =
                    List.filter (\project -> project.key == projects.this && project.kind /= Protocol.GeneralProject) projects.listed

                others =
                    case drawn.seat of
                        AtHome ->
                            List.filter (\project -> project.key /= projects.this && project.kind /= Protocol.GeneralProject) projects.listed

                        GuestOfProject _ ->
                            []

                        GuestOfChat _ ->
                            []

                home row =
                    Maybe.withDefault projects.this (Maybe.map .project row.place)

                rowOf row =
                    let
                        chat =
                            chatIn row
                    in
                    { key = chatKey chat, title = row.title, standing = standing chat.project row.state, place = placeOf row.place, mark = markOf drawn.chosen row, viewers = viewersOf (chatKey chat), removal = removalOf (Ui.Chat.trashId (chatKey chat)) chat row, onPick = event (Picked chat) }
            in
            List.filterMap
                (\project ->
                    Maybe.map
                        (\workspace ->
                            { workspace = workspace
                            , rows = List.map rowOf (List.filter (\row -> home row == project.key) rows)
                            , onNew = starting (event (StartedIn project.folder))
                            }
                        )
                        (mainOf project)
                )
                (general ++ here ++ others)
    in
    [ Ui.Chat.view
        (case ( drawn.seat, model.pane, waiting ) of
            ( GuestOfChat _, _, _ ) ->
                Ui.Chat.ThreadShown Ui.Chat.PanelClosed

            ( _, Unpicked, Nothing ) ->
                Ui.Chat.ListShown

            _ ->
                Ui.Chat.ThreadShown model.panel
        )
        { list =
            Ui.Chat.list
                { picked = Maybe.map chatKey pickedSession
                , folders = folders
                , onNew = starting (event Started)
                , listing =
                    case ( model.pane, waiting ) of
                        ( Unpicked, Nothing ) ->
                            Ui.Chat.Directory

                        _ ->
                            Maybe.withDefault Ui.Chat.Directory (Maybe.map Ui.Chat.Sidebar (whole (event Back)))
                }
        , surface =
            case Maybe.andThen (\widget -> Maybe.map (\found -> ( widget, found.body )) (drawn.inChats.draw LiveWidget widget)) model.beside of
                Just ( widget, body ) ->
                    Just
                        (Ui.Chat.beside
                            { title = Maybe.withDefault widget (Maybe.map .title (List.head (List.filter (\found -> found.widget == widget) drawn.inChats.openers)))
                            , about = "got file.changed from \"" ++ Maybe.withDefault "this chat" (Maybe.map .title (selectedChat model)) ++ "\""
                            , body = body
                            , close = event BesideClosed
                            }
                        )

                Nothing ->
                    Maybe.andThen
                        (\shown ->
                            Maybe.map (\surface -> Html.map (\msg -> event (InSurface msg)) (Surface.view (surfaceContext drawn.device model shown) surface)) shown.surface
                        )
                        showing
        , thread =
            Ui.Chat.thread
                { key = Maybe.withDefault "" (Maybe.map chatKey showing)
                , title = waitingOr "Chats" title
                , viewing = Maybe.withDefault [] (Maybe.map (\shown -> viewersOf (chatKey shown)) showing)
                , typing = Maybe.withDefault [] (Maybe.map (\shown -> typistsOf (chatKey shown)) showing)
                , agents = Maybe.withDefault [] (Maybe.map List.singleton (agent drawn.chosen model))
                , room =
                    Maybe.map
                        (\room ->
                            { branch = room.branch
                            , working = List.length (List.foldl (\work found -> if List.member work.agent found then found else work.agent :: found) [] room.working)
                            , head = room.head
                            , behind = List.length room.behind
                            , lanes = List.map (\found -> { agent = markedOf found, lane = personOf found.owner, open = event (Roomed (CardOpened found.key)) }) room.agents
                            }
                        )
                        roomShown
                , share = drawn.share
                , adder = drawn.adder
                , onChanges = Maybe.map (\_ -> event (Surfaced Surface.ToChanges)) showing
                , onBack = whole (event Back)
                , onToggle = whole (event TogglePanel)
                , panel = model.panel
                , removal =
                    Maybe.andThen
                        (\shown ->
                            Maybe.andThen
                                (\row -> Maybe.map (\removal -> { removal = removal, next = Ui.Chat.order folders (chatKey shown) }) (removalOf Ui.Chat.headTrashId (chatIn row) row))
                                (List.head (List.filter (\row -> chatKey (chatIn row) == chatKey shown) rows))
                        )
                        showing
                , workspace = waitingOr Ui.Chat.Away currentWorkspace
                , turns = Maybe.withDefault (turns ++ Maybe.withDefault [] (Maybe.map (\line -> [ Ui.Chat.Filed { text = line, keep = Nothing } ]) (heardIn model)) ++ drawn.inChats.cards ++ navigation) (Maybe.map (\line -> [ Ui.Chat.Invitation line ]) waiting)
                , composer =
                    waitingOr (Html.text "") <|
                    Ui.Chat.composer
                        { draft = model.draft
                        , attached = drafted model.attached
                        , model = drawn.modelChip (Maybe.map .session pickedSession)
                        , picker =
                            drawn.modelPicker
                                (case ( Maybe.map .session pickedSession, roomShown ) of
                                    ( Just (GoalSession _), _ ) ->
                                        Ui.ModelSettings.Alone

                                    ( _, Just _ ) ->
                                        Ui.ModelSettings.Alone

                                    _ ->
                                        Ui.ModelSettings.InPairs
                                )
                        , hint =
                            case groomNow of
                                Just (Protocol.GroomAsking _) ->
                                    Just "Or answer in your own words…"

                                _ ->
                                    Nothing
                        , onInput = \text -> event (Wrote text)
                        , onSend = event (Sent Protocol.AfterTurn)
                        , onAttach = event << Attached
                        , onRemove = event << Unattached
                        , runs = currentWorkspace
                        , change = Nothing
                        , refusal = model.refusal
                        , writer = drawn.writer
                        , typing = Maybe.withDefault [] (Maybe.map (\shown -> typistsOf (chatKey shown)) showing)
                        , to =
                            Maybe.map
                                (\found ->
                                    let
                                        addressed recipient =
                                            event (Addressing (ToPicked recipient))

                                        row member =
                                            let
                                                ( whose, pays ) =
                                                    if member.owner.name == drawn.you.name then
                                                        ( "yours", "you pay" )

                                                    else
                                                        ( member.owner.name ++ "’s", member.owner.name ++ " pays" )
                                            in
                                            { leader = Ui.Chat.AgentLed (markedOf member)
                                            , name = member.name ++ " · " ++ whose
                                            , detail =
                                                Maybe.withDefault
                                                    ((if member.owner.name == drawn.you.name then
                                                        "your lane"

                                                      else
                                                        member.owner.name ++ "’s lane"
                                                     )
                                                        ++ " · "
                                                        ++ pays
                                                    )
                                                    (Maybe.map (\host -> "thinks on " ++ host.device ++ " · " ++ pays) member.host)
                                            , onPick = addressed (ToAgent member.key)
                                            }

                                        everyone =
                                            { leader = Ui.Chat.AllLed, name = "Everyone here", detail = "the agents share it by the plan", onPick = addressed ToEveryone }
                                    in
                                    { rows = ( row (Tuple.first found.agents), List.map row (Tuple.second found.agents) ++ [ everyone ] )
                                    , chosen =
                                        case found.chosen of
                                            ToAgent named ->
                                                Maybe.withDefault 0 (List.head (List.filterMap identity (List.indexedMap (\at here -> if here.key == named then Just at else Nothing) (Tuple.first found.agents :: Tuple.second found.agents))))

                                            ToEveryone ->
                                                List.length (Tuple.second found.agents) + 1
                                    , listed = model.toList
                                    , onPoint = event << Addressing << ToPointed
                                    , onStep = event << Addressing << ToStepped
                                    , onShut = event (Addressing ToShut)
                                    }
                                )
                                (addressees drawn.you.name model)
                        , calling =
                            Maybe.andThen
                                (\word ->
                                    let
                                        callee face name detail =
                                            { face = face, name = name, detail = detail, onPick = event (Wrote (word.stem ++ "@" ++ name ++ " ")) }

                                        found =
                                            Maybe.withDefault []
                                                (Maybe.map
                                                    (\people ->
                                                        List.map
                                                            (\here ->
                                                                callee here.face
                                                                    here.name
                                                                    (Maybe.withDefault "in this chat" (Maybe.map (\owner -> "in this chat · " ++ owner ++ "’s lane") here.lane))
                                                            )
                                                            people.here
                                                            ++ List.map (\callable -> callee callable.face callable.name "on this Mac · add it to the chat") people.callable
                                                    )
                                                    (roster event drawn.chosen model)
                                                )
                                                ++ List.filterMap
                                                    (\present ->
                                                        if present.person.name == drawn.you.name then
                                                            Nothing

                                                        else
                                                            Just (callee (Ui.Os.Lettered present.person) present.person.name "here now")
                                                    )
                                                    drawn.present
                                    in
                                    case List.filter (\each -> String.startsWith (String.toLower word.prefix) (String.toLower each.name)) found of
                                        leading :: rest ->
                                            Just
                                                { callees = ( leading, rest )
                                                , pointed =
                                                    case model.mention of
                                                        Offering at ->
                                                            at

                                                        ShutAfter _ ->
                                                            0
                                                , onStep = event << Addressing << MentionStepped
                                                , onShut = event MentionShut
                                                }

                                        [] ->
                                            Nothing
                                )
                                (Maybe.andThen
                                    (\word ->
                                        case model.mention of
                                            ShutAfter stem ->
                                                if stem == word.stem then
                                                    Nothing

                                                else
                                                    Just word

                                            Offering _ ->
                                                Just word
                                    )
                                    (Maybe.andThen (\_ -> atWord model.draft) showing)
                                )
                        , dictation =
                            { microphone =
                                case model.dictation of
                                    Silent ->
                                        Ui.Chat.MicrophoneOff

                                    Preparing _ _ ->
                                        Ui.Chat.MicrophoneStarting

                                    Hearing _ ->
                                        Ui.Chat.MicrophoneHearing

                                    Recording _ Nothing ->
                                        Ui.Chat.MicrophoneOpening

                                    Recording _ (Just _) ->
                                        Ui.Chat.MicrophoneRecording

                                    Transcribing _ _ ->
                                        Ui.Chat.MicrophoneWriting

                                    Unable reason ->
                                        Ui.Chat.MicrophoneUnable reason
                            , on = event << Dictated
                            }
                        , delivery =
                            case model.pane of
                                Showing shown ->
                                    Maybe.withDefault Ui.Chat.Ordinary
                                        (Maybe.map
                                            (\thread ->
                                                let
                                                    queued =
                                                        List.map
                                                            (\message ->
                                                                { text = message.text
                                                                , from = voice (Just message.by)
                                                                , raise = event (Requeued (Protocol.RaiseQueued { number = message.number }))
                                                                , send = event (Requeued (Protocol.SendQueued { number = Just message.number }))
                                                                , remove = event (Requeued (Protocol.RemoveQueued { number = message.number }))
                                                                }
                                                            )
                                                            (Maybe.withDefault [] thread.queued)
                                                in
                                                case thread.state of
                                                    ChatWorking current ->
                                                        Ui.Chat.DuringWork
                                                            { queued = queued
                                                            , stop =
                                                                case ( drawn.seat, current.question, current.goal ) of
                                                                    ( AtHome, Just question, _ ) ->
                                                                        Just (event (StopQuestion question))

                                                                    ( AtHome, Nothing, Just goal ) ->
                                                                        Just (event (StopGoal goal))

                                                                    _ ->
                                                                        Nothing
                                                            }

                                                    ChatNeedsConsent pending ->
                                                        Ui.Chat.DuringWork
                                                            { queued = queued
                                                            , stop =
                                                                case drawn.seat of
                                                                    AtHome ->
                                                                        Just (event (StopQuestion pending.question))

                                                                    _ ->
                                                                        Nothing
                                                            }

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
        ++ roomSheets
