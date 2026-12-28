port module Main exposing (main)

import Agents
import Aim
import Arrange
import Ask
import Browsing
import Board exposing (Board, Diff, Hosted, Pending(..), Shown(..))
import Changes
import Chats
import Browser
import Browser.Dom
import Browser.Events
import Chrome
import Cloud
import FirstRun
import Folder
import FolderFacts
import Home
import Rules
import Code
import Composer
import Conversation
import Debugging
import Desk
import Devices
import Dict exposing (Dict)
import External
import Faces
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Hosts
import Store
import Html.Lazy
import Html.Split
import Json.Decode as Decode
import Json.Encode as Encode
import Microphone
import Modal
import Look
import Mosaic
import Notices
import Outage
import Object exposing (Object(..))
import CommandKeys
import Palette
import Phone
import Pin
import Prompt
import Portal exposing (Edits(..), File(..), Portal)
import Protocol exposing (Command(..), CommandMode(..), ConsentId, ConversationId(..), ConversationSetting(..), DecisionId, DiffId, Grant(..), Inbound(..), NoticeKind, Notify(..), ProposalId, PullId, Reply(..), Side(..), WidgetId, conversationIdToString, widgetIdToString)
import Queue
import Visits exposing (Visits)
import Review
import Springboard
import System
import Start
import Surface
import Task
import Time
import Trust
import Typing
import Threads
import Ui
import Ui.Browser
import Ui.Callout
import Ui.Chat
import Ui.Content
import Ui.Editor
import Ui.Find
import Ui.Notification
import Ui.ModelSettings
import Ui.Os
import Asked
import Ssh
import Ui.Products
import Ui.Tag
import Ui.Text
import Widget exposing (Access(..), Direction(..), Tone(..), Widget(..))


port inbound : (Decode.Value -> msg) -> Sub msg


port outbound : Encode.Value -> Cmd msg


port browser : Encode.Value -> Cmd msg


type Connection
    = Connecting
    | Live
    | Lost


{-| How this page came in: as one of the computer's own people, by an invite link (its invitation, the name and role it brings, and where at its door), or by a link that has ended (and who made it, when the page heard).
-}
type Admission
    = Seated
    | Invited { invitation : Protocol.Invitation, name : String, role : Protocol.TeamRole } Door
    | Lapsed (Maybe String)


{-| Where a guest who came by a link stands: at its Join card, just joined on the way to the owner's chat, or inside.
-}
type Door
    = AtTheDoor
    | Landing
    | Inside


{-| How far the person's arrangement of a pack came back: not yet, read but its documents not opened (the pack had not drawn), or done.
-}
type Restoring
    = Awaiting
    | Read
    | Restored


{-| Whether a pack draws the workspace program's whole stack, or its starter alone in this window (safe mode, `?safe=1`).
-}
type Safety
    = Layered
    | StarterOnly


{-| The rules of the desktop as the compositor last fired them: what it saw, and the layout the person had picked then (nothing before the first desktop).
-}
type alias Fired =
    { seen : Rules.Seen, at : Maybe String }


{-| The compositor a pack's own programs are drawn with, kept with what it was made from while those stay the same, so the programs' lazy nodes skip a view (wrapped once here: a `Just` made in the view is a new value every time).
-}
type alias Composing =
    { reads : Composition, compositor : Maybe (Widget.Compositor Msg) }


{-| What the compositor reads: the person's arrangement, what waits for a ruling, the agent pane's composer, and what the start surface shows: the prompt, the projects, the setup.
-}
type alias Composition =
    { arranged : Arrange.Arrangement
    , rulings : Rulings
    , diagnoses : List Composer.Diagnosis
    , composer : Composer.Composer
    , draft : String
    , firstRun : FirstRun.Facts
    , started : FirstRun.Started
    , room : Room
    , home : Home.Model
    , homeTurn : Int
    , offer : Maybe { goal : String, text : String }
    , panels : List String
    }


{-| Where this window is: no project open (the start surface opens one), or a project.
-}
type Room
    = InProject
    | InLauncher


{-| The one call a surface draws as its primary button (C-BUTTON-1); every other call that would be primary is secondary.
-}
type Lead
    = QuestionLeads String
    | DiffLeads String
    | ConsentLeads String
    | ConflictLeads String
    | PullLeads String
    | GoalLeads


{-| What a ruling's buttons read from the board: whether the diff, decision, consent, conflict or pull still waits, and which call leads.
-}
type alias Rulings =
    { lead : Lead
    , diffs : Dict String Board.Diff
    , decisions : Dict String Board.Decision
    , consents : Dict String Board.Consent
    , conflicts : Dict String Board.Conflict
    , pulls : Dict String Board.Pull
    , goals : List Board.Goal
    , agents : Dict String Board.Agent
    , next : Aim.Next
    , tuning : Tuning
    , pins : List Protocol.GoalId
    , wheels : Dict String Board.Wheel
    , me : Maybe { person : String, role : Protocol.TeamRole }
    }


{-| What the person is about to stop, waiting for their yes: a running goal with its words, its agents still at work and what becomes of its branch, or one agent with its title.
-}
{-| What stopping a goal leaves of its branch, and the files of the diffs it drops.
-}
type Leftover
    = NoBranch
    | KeptBranch String
    | DroppedBranch { branch : String, staged : List String }


type Halt
    = HaltGoal { goal : Protocol.GoalId, text : String, working : Int, branch : Leftover }
    | HaltAgent { agent : Protocol.AgentId, title : String }


{-| Where words go that ask for another kind of work than the chat they were sent in: the person chooses a new chat, or keeps them there.
-}
type Offer
    = StartNew
    | KeepHere


{-| A session's settings as the core reads them: its model ("" for the project's own), the budget of each turn, the commands and tools that run without asking, where a workspace goal's work lands, the models the person named, and the change an undo takes back.
-}
type alias Knobs =
    { model : String, budget : Int, allow : List String, tools : List String, place : String, models : List String, undo : Maybe String }


{-| The settings popover of a session: shut, or open on one goal, with its settings once the core read them and the budget being typed.
-}
type Tuning
    = Untuned
    | Tuning { goal : String, knobs : Maybe Knobs, budget : String }


{-| A change the person makes in a session's settings popover.
-}
type Tune
    = UseModel String
    | TypeBudget String
    | KeepBudget
    | RunFreely (List String) (List String)
    | AskFirst (List String) (List String)
    | LandIn String
    | UndoSetting
    | CloseTuning


{-| How much a goal its budget stopped goes on with: half again, twice its budget, or a number the person types.
-}
type Raise
    = HalfAgain
    | Twice
    | Typed String


type Overlay
    = Bare
    | Reviewing Int
    | ReviewingChat String ConsentId
    | Searching Palette.Model
    | Viewing Portal
    | Conversing Conversation.Talk
    | Prompting { items : List Composer.Item, text : String }
    | Renaming { id : String, title : String }
    | Deleting Threads.Row
    | Raising { goal : Protocol.GoalId, spent : Int, budget : Int, raise : Raise }
    | Halting Halt
    | Rewinding { goal : String, text : String }
    | Phones Devices.Offer
    | Mapping String
    | Describing { ref : String, lines : List ( String, String ) }


{-| What the page shows: the whole shell, or one widget with no shell around it, as a self-review shot sees it.
-}
type Showing
    = WholeShell
    | WidgetAlone WidgetId


{-| Whether the header's notification panel is open, and how far the viewer had read when it opened.
-}
type Panel
    = PanelShut
    | PanelOpen Int
    | ThreadsShown
    | NoticesTuning


{-| Whether a widget card came near the viewport and draws its widget.
-}
type Sight
    = Unseen
    | Seen


{-| Who wrote a widget: an agent, for a goal (it carries the AI label), or the person.
-}
type Maker
    = ByAgent Protocol.GoalId
    | ByPerson


type Socket
    = ReadyToConnect
    | Opened
    | Dropped
    | Received Inbound
    | Displayed (List Board.Frame)
    | Garbled


type Hotkey
    = Next
    | Previous
    | AcceptCurrent
    | ReturnCurrent
    | RejectCurrent
    | Leave
    | Summon String
    | OpenCurrentFile
    | StartEditing
    | Invoke Action
    | Bound Msg
    | ShowKeys


{-| Whether a key came with Shift held.
-}
type Shift
    = Shifted
    | Unshifted


{-| What a command of the palette does.
-}
type Action
    = Order Code.Order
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
    | ShowThreads
    | ResetLayout
    | SaveLayoutCode
    | PairPhones
    | Exporting Protocol.EvidenceScope
    | Running Msg
    | Saying String
    | Safely Safety


{-| Which field of the find-in-files screen a command focuses.
-}
type Field
    = FindField
    | ReplaceField


type Focus
    = InField
    | Elsewhere


{-| Whether a field the key came from (a code editor's own keymap) already acted on it.
-}
type Handling
    = Unhandled
    | HandledInField


{-| What had the keyboard when a key came: a text field, a code editor (CodeMirror's content), or nothing that types.
-}
type Target
    = TextField
    | CodeField
    | NotTyping


{-| What a code span in an agent's words points at: a place in a file (its line when it names one), a name to look up among the symbols, or neither.
-}
type Spanned
    = SpanPlace String (Maybe Int)
    | SpanName String
    | SpanProse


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


{-| A log line the core could not read and kept aside: its seq, why, and the file that holds it.
-}
type alias Aside =
    { seq : Int, why : String, file : String }


{-| A toast notification, numbered so a closed one is dropped by its number.
-}
type alias Toast =
    { number : Int, severity : Severity, text : String }


{-| Whether a paired phone was asked on Home to turn notifications on: not yet, or it answered.
-}
type PushAsked
    = PushUnasked
    | PushPutOff


type alias Model =
    { board : Board
    , draft : String
    , tuning : Tuning
    , following : Maybe String
    , offer : Maybe { goal : String, text : String }
    , note : String
    , queueFilter : External.Filter
    , microphone : Microphone.Microphone
    , trust : Trust.Trust
    , me : Maybe { person : String, name : String, role : Protocol.TeamRole, github : Maybe String }
    , githubToken : String
    , ruledPull : Maybe PullId
    , overlay : Overlay
    , connection : Connection
    , toasts : List Toast
    , told : Int
    , hushed : List String
    , pushAsked : PushAsked
    , asides : List Aside
    , revealed : List WidgetId
    , pins : Pin.Pins
    , code : Code.Model
    , local : Widget.Local
    , typing : Typing.Typing
    , catalog : Decode.Value
    , tools : List Palette.Tool
    , recent : List String
    , arguments : Dict String Decode.Value
    , closed : List String
    , focusing : Maybe { id : String, frames : Int }
    , viewer : String
    , keyboard : CommandKeys.Keyboard
    , look : Look.Look
    , composer : Composer.Composer
    , questions : Dict String Ask.Question
    , thread : Maybe Conversation.Thread
    , threads : Threads.Panel
    , chats : Chats.Model
    , desk : Desk.Model
    , shareArrival : Maybe String
    , shareOpening : Maybe { call : String, chat : String, project : String }
    , chatOpening : Maybe { call : String, session : Protocol.SessionRef }
    , models : Ui.ModelSettings.Model
    , modelLink : Maybe { app : String, chat : Ui.ModelSettings.LinkedChat }
    , changes : Changes.Changes
    , notices : Notices.Notices
    , settings : Notices.Settings
    , permission : Notices.Permission
    , attention : Notices.Attention
    , panel : Panel
    , calls : Int
    , arranged : Arrange.Arrangement
    , restoring : Restoring
    , form : Protocol.DeviceForm
    , screen : Springboard.Screen
    , host : Maybe String
    , showing : Showing
    , session : Phone.Session
    , cloud : Cloud.Cloud
    , devices : List Devices.Device
    , asks : List Devices.Ask
    , hosts : Hosts.Model
    , store : Store.Model
    , safety : Safety
    , ruled : Fired
    , start : Start.Session
    , composing : Composing
    , room : Room
    , home : Home.Model
    , homeTurn : Int
    , folder : Maybe Folder.Model
    , ssh : Ssh.Model
    , servers : Ssh.Roster
    , firstRun : FirstRun.Facts
    , askedLayout : String
    , fileVisits : Visits { path : String, line : Int }
    , chatVisits : Visits (Maybe Chats.Chat)
    , clock : Clock
    , homeWait : HomeWait
    , admission : Admission
    , offset : Int
    , browsing : Browsing.Model
    }


{-| When this page opened and the time now, in seconds: the browser's clock, never behind the events.
-}
type alias Clock =
    { opened : Float, now : Float, reading : Reading }


{-| Whether the time is to be read on the next frame: Dartea's `Time.every` does not tell it.
-}
type Reading
    = ClockKnown
    | ClockDue


seconds : Time.Posix -> Float
seconds time =
    toFloat (Time.posixToMillis time) / 1000


ticked : Time.Posix -> Clock -> Clock
ticked time clock =
    { opened = clock.opened, now = max clock.now (seconds time), reading = ClockKnown }


{-| How long this page has waited for the core to send Home, in seconds counted by a two-second tick.
-}
type HomeWait
    = HomeShown
    | HomeAwaited Int


type Msg
    = FromSocket Socket
    | FromMicrophone Microphone.Msg
    | FromTrust Trust.Msg
    | GuestJoined
    | GuestLeft
    | Drafted String
    | Submitted
    | OpenQueue Int
    | CloseQueue
    | Browse Int
    | Accept DiffId
    | Return DiffId
    | Reject DiffId
    | Answer DecisionId String
    | Consent ConsentId Grant
    | Resolve DiffId Side
    | AcceptLayer ProposalId
    | DeclineLayer ProposalId
    | AnswerAccess Protocol.AccessId Protocol.AccessAnswer
    | AnswerOwed Board.Owed Protocol.OwnerAnswer
    | AcceptPull PullId
    | GithubTyped String
    | ConnectGithub
    | AskPull PullId
    | ReviewPull String
    | FilterQueue External.Filter
    | Noted String
    | Pressing Hotkey
    | Focused
    | Paletted Palette.Msg
    | Peek String
    | Saved String
    | Changed
    | External
    | Interacted WidgetId (List Encode.Value) (Maybe String)
    | PointedAt WidgetId (List Encode.Value) Protocol.Pointer
    | Revealed WidgetId
    | ShowStaged
    | FromBoard Agents.Event
    | Dismissed Int
    | Hushed String
    | AsideSeen Int
    | AsideOpened Aside
    | Pinned Pin.Msg
    | FromCode Code.Msg
    | FromStart Start.Event
    | FromChats Chats.Event
    | FromDesk Desk.Msg
    | ClosedFile String
    | FromBrowser Browsing.Msg
    | FromModels Ui.ModelSettings.Event
    | QuickModel
    | NewChat
    | FolderSought
    | ChatFound Chats.Chat
    | ProjectFound String
    | WordsAsked String
    | RunProviderAction Protocol.ProviderAction
    | OpenFile String (Maybe Int) (Maybe Int)
    | Folded String Widget.Fold
    | Started String Ui.Content.Start
    | TypedInto String (List Encode.Value) String
    | FormSent (List String) Msg
    | TypingTicked
    | Refocus
    | Composed Composer.Msg
    | Toggled
    | NoticesRead
    | NoticesHushed Notify
    | NoticesClosed
    | NoticesKept
    | NoticesTuned
    | NoticeOpened Notices.Notice
    | Allowing
    | Preferred NoticeKind Notify
    | Attended Notices.Attention
    | Permitted Notices.Permission
    | Clicked Notices.Target
    | ProjectShareUnavailable
    | Stepped Way
    | ChatOpened String
    | Completed String
    | SpanPicked String
    | Selected Composer.Item
    | Prompted String
    | PromptDropped Int
    | PromptedAsk
    | PromptedGoal
    | Cited Protocol.Citation
    | Rearranged String (List Arrange.Change)
    | SaveLayout
    | Resplit String String (Maybe Msg)
    | Acted Widget.Act
    | Ruled Widget.Ruling
    | Pursued Conversation.Thread
    | FollowUpDrafted String
    | FollowedUp
    | ForkedAt String
    | FromThreads Threads.Event
    | KeysSought String
    | RenameDrafted String
    | Renamed
    | DeleteConfirmed Threads.Row
    | Raised Raise
    | RaiseConfirmed
    | Halted Halt
    | Rewound String
    | Offered Offer
    | Tuned Tune
    | Heard Phone.Heard
    | FromPhone Phone.Msg
    | Clouded Cloud.Heard
    | FromCloud Cloud.Msg
    | Aged
    | ClockRead Time.Posix
    | OpenPhones
    | Pair (Maybe String)
    | Revoke Protocol.DeviceId
    | TestPush Protocol.DeviceId
    | PushOn
    | PushLater
    | Sent
    | FromHosts Hosts.Msg
    | FromSsh Ssh.Msg
    | SshAsked String
    | SshPolled
    | ShowMachine Hosts.Showing
    | FromStore Store.Msg
    | ShowStore Store.Showing
    | FromHome Home.Msg
    | FromFolder Folder.Msg
    | FromFirstRun FirstRun.Msg
    | PointSuggestion Int
    | Unpointed
    | SetUpTheModel
    | HomeTick
    | FirstRunTick
    | FocusComposer
    | KeepSecret { integration : String, variable : String } String
    | Commanded Protocol.Command
    | HomeAged


main : Program Decode.Value Model Msg
main =
    let
        recomposed model =
            let
                reads =
                    { arranged = model.arranged
                    , rulings = rulings model.board (nextOf model) model.tuning model.me
                    , offer = model.offer
                    , panels =
                        case String.words (String.toLower model.draft) of
                            verb :: _ ->
                                if List.member verb summoning then
                                    Maybe.withDefault []
                                        (Maybe.map
                                            (\desktop ->
                                                List.filterMap
                                                    (\each ->
                                                        if List.member each.id [ "explorer", "search", "scm", "outline", "debug", "tests", "widgets", "integrations", "settings", "problems", "terminal", "output", "timeline", "threads" ] || String.startsWith "widget:" each.id then
                                                            Just each.title

                                                        else
                                                            Nothing
                                                    )
                                                    desktop.views
                                            )
                                            (desktopOf model)
                                        )

                                else
                                    []

                            [] ->
                                []
                    , diagnoses = Code.diagnoses model.code
                    , composer = model.composer
                    , draft = model.draft
                    , firstRun = model.firstRun
                    , started =
                        case model.board.goals of
                            [] ->
                                FirstRun.NoGoalYet

                            _ ->
                                FirstRun.GoalsGiven
                    , room = model.room
                    , home = model.home
                    , homeTurn = model.homeTurn
                    }
                kept =
                    model.composing.reads
            in
            if
                (reads.arranged == kept.arranged)
                    && (reads.rulings == kept.rulings)
                    && (reads.diagnoses == kept.diagnoses)
                    && (reads.composer.mode == kept.composer.mode)
                    && (reads.composer.items == kept.composer.items)
                    && (Composer.mentioning reads.composer == Composer.mentioning kept.composer)
                    && (reads.draft == kept.draft)
                    && (reads.offer == kept.offer)
                    && (reads.firstRun.turn == kept.firstRun.turn)
                    && (reads.started == kept.started)
                    && (reads.room == kept.room)
                    && (reads.homeTurn == kept.homeTurn)
            then
                model

            else
                { model | composing = composing reads }

        landing ( moved, issued ) =
            case moved.admission of
                Invited invited Landing ->
                    let
                        inside =
                            { moved | admission = Invited invited Inside }

                        land found =
                            case found of
                                Chats.Listed chat ->
                                    Tuple.mapSecond (\loading -> Cmd.batch [ issued, loading ]) (update (FromChats (Chats.Picked chat)) inside)

                                Chats.Unread ->
                                    ( moved, issued )

                                Chats.NotListed ->
                                    ( moved, issued )
                    in
                    case ( Chats.shownKey moved.chats, invited.invitation.scope ) of
                        ( Just _, _ ) ->
                            ( inside, issued )

                        ( Nothing, Protocol.ScopeChat _ ) ->
                            land (Chats.first moved.chats)

                        ( Nothing, Protocol.ScopeProject ) ->
                            Maybe.withDefault ( moved, issued )
                                (Maybe.map (\item -> land (Chats.lookup item moved.chats))
                                    (Maybe.andThen .item (List.head (List.filter (\present -> present.seat == Ui.Os.Owner) moved.start.here.others)))
                                )

                Seated ->
                    case ( moved.shareArrival, moved.chats.projects ) of
                        ( Just key, Just projects ) ->
                            case Chats.lookup key moved.chats of
                                Chats.Listed chat ->
                                    let
                                        start = moved.start
                                        next = { moved | shareArrival = Nothing }
                                    in
                                    if chat.project == projects.this then
                                        let
                                            ( selected, loading ) = update (FromChats (Chats.Picked chat)) next
                                        in
                                        ( { selected | start = { start | share = Start.Sharing Start.PeopleTab } }, Cmd.batch [ issued, loading ] )

                                    else
                                        ( notice Caution "The chat moved. Open it in its project to share it." next, issued )

                                Chats.Unread ->
                                    ( moved, issued )

                                Chats.NotListed ->
                                    ( notice Caution "The chat is no longer available in this project." { moved | shareArrival = Nothing }, issued )

                        _ ->
                            ( moved, issued )

                _ ->
                    ( moved, issued )

        observed before ( moved, issued ) =
            let
                watched =
                    { moved
                        | fileVisits =
                            Maybe.withDefault moved.fileVisits
                                (Maybe.map
                                    (\came ->
                                        Visits.arrive .path
                                            { left = Maybe.map (\path -> { path = path, line = Maybe.withDefault 1 (Code.cursorLine before.code) }) (Code.activePath before.code)
                                            , came = { path = came, line = Maybe.withDefault 1 (Code.cursorLine moved.code) }
                                            }
                                            moved.fileVisits
                                    )
                                    (Code.activePath moved.code)
                                )
                        , chatVisits = Visits.arrive identity { left = Just (Chats.place before.chats), came = Chats.place moved.chats } moved.chatVisits
                    }

                changed =
                    case ( watched.revealed, List.member "gallery" (Code.documentKeys watched.code) ) of
                        ( [], _ ) ->
                            watched

                        ( _, True ) ->
                            watched

                        ( _, False ) ->
                            { watched | revealed = [] }

                ( after, command ) =
                    let
                        present seen =
                            if seen.start.showing == Start.Showing "view:threads" then
                                Maybe.map .session (Chats.place seen.chats)

                            else
                                Nothing

                        told =
                            if present before == present changed then
                                issued

                            else
                                Cmd.batch [ issued, send (Protocol.ChatPresent { session = present changed }) ]
                    in
                    if sources before == sources changed then
                        ( changed, told )

                    else
                        ( changed, Cmd.batch [ told, send (SourceWatch { sources = sources changed }) ] )

                open =
                    Code.openPaths after.code

                closed =
                    List.filter (\path -> not (List.member path open)) (Code.openPaths before.code)

                active =
                    Code.activePath after.code

                ( restored, restoring ) =
                    case after.restoring of
                        Read ->
                            Maybe.withDefault ( after, Cmd.none ) (Maybe.map (\_ -> reopened after) (desktopOf after))

                        _ ->
                            ( after, Cmd.none )

                arranged =
                    case ( before.restoring, restored.restoring ) of
                        ( Restored, Restored ) ->
                            if Code.tabGroups before.code /= Code.tabGroups restored.code then
                                Just (Arrange.Arranged (Code.tabGroups restored.code))

                            else
                                Nothing

                        _ ->
                            Nothing

                ( arrangedNow, commits ) =
                    Maybe.withDefault ( restored, Cmd.none ) (Maybe.map (\change -> rearranged "" [ change ] restored) arranged)

                fresh =
                    if Dict.size before.board.diffs == Dict.size arrangedNow.board.diffs then
                        []

                    else
                        List.filter (\diff -> not (List.member diff (pendingDiffs before))) (pendingDiffs arrangedNow)

                ( stagedNow, staging ) =
                    case ( before.restoring, fresh ) of
                        ( Restored, _ :: _ ) ->
                            Maybe.withDefault ( arrangedNow, Cmd.none )
                                (Maybe.map
                                    (\desktop ->
                                        List.foldl
                                            (\( trigger, run ) ( done, issued ) ->
                                                case trigger of
                                                    Rules.ChangeStaged ->
                                                        let
                                                            ( next, more ) =
                                                                update run done
                                                        in
                                                        ( next, Cmd.batch [ issued, more ] )

                                                    _ ->
                                                        ( done, issued )
                                            )
                                            ( arrangedNow, Cmd.none )
                                            desktop.rules
                                    )
                                    (desktopOf arrangedNow)
                                )

                        _ ->
                            ( arrangedNow, Cmd.none )

                ( committed, firings ) =
                            case ( Maybe.map .tree (Maybe.andThen .painted (Dict.get (deskId stagedNow) stagedNow.board.hosted)), stagedNow.ruled.at == Just (layoutName stagedNow) ) of
                                ( Just _, False ) ->
                                    Maybe.withDefault ( stagedNow, Cmd.none )
                                        (Maybe.map
                                            (\desktop ->
                                                let
                                                    ( seen, runs ) =
                                                        Rules.fired (Maybe.withDefault "" (Maybe.map .name (Chrome.scene (layoutName stagedNow) desktop))) desktop.rules stagedNow.ruled.seen
                                                in
                                                List.foldl
                                                    (\run ( model, issued ) ->
                                                        let
                                                            ( next, more ) =
                                                                update run model
                                                        in
                                                        ( next, Cmd.batch [ issued, more ] )
                                                    )
                                                    ( { stagedNow | ruled = { seen = seen, at = Just (layoutName stagedNow) } }, Cmd.none )
                                                    runs
                                            )
                                            (desktopOf stagedNow)
                                        )

                                _ ->
                                    ( stagedNow, Cmd.none )
            in
            if active == Code.activePath before.code && List.isEmpty closed then
                ( committed, Cmd.batch [ command, restoring, commits, staging, firings ] )

            else
                ( { committed
                    | closed = List.take 20 (closed ++ List.filter (\path -> not (List.member path open || List.member path closed)) after.closed)
                    , recent =
                        Maybe.withDefault after.recent
                            (Maybe.map (\path -> List.take 30 (("file:" ++ path) :: List.filter (\known -> known /= "file:" ++ path) after.recent)) active)
                  }
                , Cmd.batch [ command, restoring, commits, staging, firings, send (EditorFocused { path = active }) ]
                )

        turned ( after, issued ) =
            let
                shown =
                    case Chats.route after.chats of
                        Chats.InProject project ->
                            Just project

                        Chats.InWindow ->
                            Nothing

                ( browsing, commands ) =
                    Browsing.entered shown after.browsing

                next =
                    { after | browsing = browsing }
            in
            if after.connection /= Live || shown == after.browsing.project then
                ( after, issued )

            else
                ( next, Cmd.batch (issued :: List.map (send << toBrowser next) commands) )

        followed before ( after, issued ) =
            let
                known =
                    let
                        session =
                            after.start

                        fresh =
                            List.filterMap (\row -> if List.any (\( id, _ ) -> id == row.id) session.seen then Nothing else Just ( row.id, row.turns )) after.threads.rows
                    in
                    if List.isEmpty fresh then
                        after

                    else
                        { after | start = { session | seen = session.seen ++ fresh } }
            in
            case ( Code.revealed before.code == Code.revealed after.code, Code.revealed after.code, startNow known ) of
                ( False, Just ( _, key ), Just _ ) ->
                    let
                        session =
                            known.start
                    in
                    ( { known | desk = Desk.landed (deviceOf known) known.desk, start = { session | showing = Start.Showing ("tab:" ++ key), recent = ("tab:" ++ key) :: List.filter (\other -> other /= "tab:" ++ key) session.recent } }, issued )

                _ ->
                    ( known, issued )

        startListed model =
            if model.home.listing == Home.RecentsOnFocus then
                model

            else
                { model | home = Home.listed Home.RecentsOnFocus model.home, homeTurn = model.homeTurn + 1 }
    in
    Browser.element
        { init =
            \flags ->
                let
                    flag key fallback =
                        Result.withDefault fallback (Decode.decodeValue (Decode.field key Decode.string) flags)

                    initialStart = Start.idle

                    openedApp =
                        case flag "homeApp" "" of
                            "Chats" -> Just "view:threads"
                            "Editor" -> Just "view:explorer"
                            "Review" -> Just "view:agents"
                            "Terminal" -> Just "view:terminal"
                            "Store" -> Just "tab:doc:store"
                            _ -> Nothing
                in
                ( { board = Board.empty
                  , draft = ""
                  , tuning = Untuned
                  , offer = Nothing
                  , following = Nothing
                  , note = ""
                  , queueFilter = External.Everything
                  , microphone = Microphone.empty
                  , trust = Trust.empty
                  , me = Nothing
                  , githubToken = ""
                  , ruledPull = Nothing
                  , overlay = Bare
                  , connection = Connecting
                  , toasts = []
                  , told = 0
                  , revealed = []
                  , hushed = []
                  , pushAsked = PushUnasked
                  , asides = []
                  , pins = Pin.empty
                  , code = Code.empty
                  , local = Widget.untouched
                  , typing = Typing.empty
                  , catalog = Encode.list identity []
                  , tools = []
                  , recent = []
                  , arguments = Dict.empty
                  , closed = []
                  , focusing = Nothing
                  , viewer = flag "viewer" "viewer"
                  , keyboard = CommandKeys.fromFlag (flag "keyboard" "control")
                  , look = Look.fromFlag (flag "look" "dark")
                  , composer = Composer.empty
                  , questions = Ask.empty
                  , thread = Nothing
                  , threads = Threads.empty
                  , chats = Chats.empty
                  , desk = Desk.empty
                  , browsing = Browsing.empty
                  , shareArrival = if String.isEmpty (flag "shareChat" "") then Nothing else Just (flag "shareChat" "")
                  , shareOpening = Nothing
                  , chatOpening = Nothing
                  , models = Ui.ModelSettings.empty
                  , modelLink = Nothing
                  , changes = Changes.empty
                  , notices = Notices.empty
                  , settings = { mode = GoalMode, muted = [], seen = 0 }
                  , permission = Notices.permission (flag "permission" "unsupported")
                  , attention = Notices.attention (flag "attention" "here")
                  , panel = PanelShut
                  , calls = 0
                  , arranged = Arrange.empty
                  , restoring = Awaiting
                  , form =
                        case flag "form" "desktop" of
                            "phone" ->
                                Protocol.PhoneForm

                            "tablet" ->
                                Protocol.TabletForm

                            _ ->
                                Protocol.DesktopForm
                  , screen =
                        if flag "pages" "whole" == "pocketed" then
                            Springboard.Pocketed

                        else
                            Springboard.Whole
                  , host =
                        case flag "host" "" of
                            "" ->
                                Nothing

                            host ->
                                Just host
                  , showing =
                        case flag "alone" "" of
                            "" ->
                                WholeShell

                            widget ->
                                WidgetAlone (Protocol.WidgetId widget)
                  , session =
                        if flag "session" "linked" == "device" then
                            Phone.Checking

                        else
                            Phone.Linked
                  , cloud = Cloud.direct
                  , devices = Devices.empty
                  , asks = []
                  , hosts = Hosts.empty
                  , store = Store.empty
                  , safety =
                        if flag "safe" "" == "1" then
                            StarterOnly

                        else
                            Layered
                  , ruled = { seen = Rules.unseen, at = Nothing }
                  , start =
                        { initialStart | showing = Maybe.withDefault Start.Home (Maybe.map Start.Showing openedApp) }
                  , composing =
                        composing
                            { arranged = Arrange.empty
                            , rulings = rulings Board.empty Aim.FreshGoal Untuned Nothing
                            , offer = Nothing
                            , panels = []
                            , diagnoses = Code.diagnoses Code.empty
                            , composer = Composer.empty
                            , draft = ""
                            , firstRun = FirstRun.unread
                            , started = FirstRun.NoGoalYet
                            , room = InProject
                            , home = Home.empty
                            , homeTurn = 0
                            }
                  , room =
                        if flag "launcher" "" == "1" then
                            InLauncher

                        else
                            InProject
                  , home = Home.empty
                  , homeTurn = 0
                  , folder = Nothing
                  , ssh = Ssh.closed
                  , servers = Ssh.nowhere
                  , firstRun = FirstRun.unread
                  , askedLayout = flag "layout" ""
                  , fileVisits = Visits.none
                  , chatVisits = Visits.none
                  , clock =
                        let
                            loaded =
                                Maybe.withDefault 0 (String.toFloat (flag "now" "0")) / 1000
                        in
                        { opened = loaded, now = loaded, reading = ClockKnown }
                  , homeWait = HomeShown
                  , admission = Seated
                  , offset = Maybe.withDefault 0 (String.toInt (flag "offset" "0"))
                  }
                , Cmd.none
                )
        , update = \msg model -> Tuple.mapFirst (recomposed << startListed) (observed model (followed model (turned (landing (update msg model)))))
        , view = view
        , subscriptions = subscriptions
        }


permitting : Protocol.DecisionId -> Protocol.Command -> Model -> ( Model, Cmd Msg )
permitting ask answer model =
    case model.connection of
        Live ->
            ( { model | chats = Chats.permitted ask model.chats }, send (Chats.routed model.chats answer) )

        Connecting ->
            ( notice Fault "Not sent yet: the core is still connecting. Press again once it is back." model, Cmd.none )

        Lost ->
            ( notice Fault "Not sent: the core is not connected. Press again once it is back." model, Cmd.none )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        FromSocket ReadyToConnect ->
            ( model, browser (Phone.connect (Phone.Launch model.session)) )

        FromSocket Opened ->
            ( { model | connection = Live, chats = Chats.reconnected model.chats, browsing = Tuple.first (Browsing.resumed model.browsing) }
            , Cmd.batch
                ((case model.room of
                    InLauncher ->
                        homeOrders Home.opened

                    InProject ->
                        browser (Encode.object [ ( "action", Encode.string "field" ), ( "id", Encode.string "start-prompt" ), ( "wait", Encode.bool True ) ])
                 )
                    :: [ send (LogSince { seq = model.board.last })
                , send (SourceWatch { sources = sources model })
                , send (EditorFocused { path = Code.activePath model.code })
                , case model.start.showing of
                    Start.Showing "tab:doc:store" ->
                        Cmd.batch (List.map send (Tuple.second (Store.opened Store.Browse model.store)))

                    _ ->
                        Cmd.none
                , send (Arrange.attach { device = model.viewer, form = model.form })
                , case model.admission of
                    Seated ->
                        send (DeviceAsks {})

                    _ ->
                        Cmd.none
                , Cmd.batch (List.map (send << toBrowser model) (Tuple.second (Browsing.resumed model.browsing)))
                   ]
                )
            )

        FromStart event ->
            startEvent event model

        RunProviderAction action ->
            let
                ( next, openChats ) =
                    startEvent (Start.Opened "view:threads") { model | overlay = Bare }

                title =
                    case action of
                        Protocol.ReviewWorkingTree ->
                            "Review uncommitted changes"
            in
            ( { next | chats = Chats.actionStarted title next.chats }
            , Cmd.batch [ openChats, send (Protocol.ChatAction { action = action }) ]
            )

        NewChat ->
            chatsShown (FromChats Chats.Started) model

        ChatFound chat ->
            chatsShown (FromChats (Chats.Picked chat)) model

        WordsAsked words ->
            storeAnswered ( model.store, [], Just (Store.AskAgent words) ) model

        ProjectFound folder ->
            ( model, send (Protocol.ToolCall { call = "find:open:" ++ folder, integration = "node", tool = "open", arguments = Encode.object [ ( "folder", Encode.string folder ) ] }) )

        FolderSought ->
            let
                ( home, went ) =
                    startEvent Start.WentHome { model | overlay = Bare }

                ( sheet, orders ) =
                    Folder.opened (Home.known home.home) "~/"
            in
            ( { home | folder = Just sheet }, Cmd.batch [ went, folderOrders orders ] )

        QuickModel ->
            case model.room of
                InLauncher ->
                    ( model, Cmd.none )

                InProject ->
                    let
                        linked =
                            case model.start.showing of
                                Start.Showing "view:threads" ->
                                    Chats.selectedChat model.chats

                                Start.Showing app ->
                                    Maybe.andThen (\link -> if link.app == app then Just link.chat else Nothing) model.modelLink

                                Start.Home ->
                                    Nothing

                        project =
                            Maybe.withDefault "Project" (Maybe.map .name model.hosts.here)
                    in
                    update (FromModels (Ui.ModelSettings.OpenQuick project linked)) { model | overlay = Bare }

        FromModels event ->
            let
                ( models, command ) =
                    Ui.ModelSettings.update event model.models

                restore origin =
                    case origin of
                        Ui.ModelSettings.FromHome ->
                            focus "ms-home-top"

                        Ui.ModelSettings.FromChats ->
                            focus "ms-chat"

                        Ui.ModelSettings.FromCommands ->
                            browser (Encode.object [ ( "action", Encode.string "return-to-command-origin" ) ])

                next =
                    { model | models = models }

                routeModel =
                    case Ui.ModelSettings.closed models of
                        Just Ui.ModelSettings.FromChats ->
                            Chats.routedModel model.chats

                        _ ->
                            Chats.routed model.chats
            in
            case ( event, Ui.ModelSettings.closed models ) of
                ( Ui.ModelSettings.QuickBack, Nothing ) ->
                    summoned ">" next

                _ ->
                    ( next
                    , Cmd.batch
                        [ Maybe.withDefault Cmd.none (Maybe.map (send << routeModel) command)
                        , case event of
                            Ui.ModelSettings.Open _ ->
                                focus "ms-title"

                            Ui.ModelSettings.PickIn _ ->
                                Cmd.batch [ focus "ms-title", focus "ms-picker-title" ]

                            Ui.ModelSettings.ThinkWith _ _ ->
                                focus "ms-chat"

                            Ui.ModelSettings.Close ->
                                Maybe.withDefault Cmd.none (Maybe.map restore (Ui.ModelSettings.closed model.models))

                            Ui.ModelSettings.OpenQuick _ _ ->
                                focus "ms-quick-title"

                            Ui.ModelSettings.QuickScope _ ->
                                focus "ms-quick-title"

                            Ui.ModelSettings.QuickBack ->
                                focus "ms-quick-title"

                            _ ->
                                Cmd.none
                        ]
                    )

        FromBrowser inner ->
            let
                ( browsing, commands, after ) =
                    Browsing.update (browserRoom model) inner model.browsing

                sent =
                    { model | browsing = browsing }

                issued =
                    List.map (send << toBrowser model) commands
            in
            case after of
                Browsing.Stay ->
                    ( sent, Cmd.batch issued )

                Browsing.ToApp ->
                    Tuple.mapSecond (\opening -> Cmd.batch (opening :: issued)) (startEvent (Start.Opened "view:browser") sent)

                Browsing.ToChat session ->
                    let
                        ( picked, picking ) =
                            update (FromChats (Chats.Picked (Chats.chatOf session sent.chats))) sent

                        ( shown, showing ) =
                            startEvent (Start.Opened "view:threads") picked
                    in
                    ( shown, Cmd.batch (picking :: showing :: issued) )

        FromSocket (Received (Replied ((Protocol.BrowserFrame _) as reply))) ->
            browserReplied reply model

        FromSocket (Received (Replied ((Protocol.BrowserHit _) as reply))) ->
            browserReplied reply model

        FromSocket (Received (Replied ((Protocol.BrowserPicked _) as reply))) ->
            browserReplied reply model

        FromSocket (Received (Replied ((Protocol.BrowserPinnedAll _) as reply))) ->
            browserReplied reply model

        FromSocket (Received (Replied ((Protocol.BrowserLogged _) as reply))) ->
            browserReplied reply model

        FromSocket (Received (Replied (Protocol.BrowserCopied copied))) ->
            ( model, browser (Encode.object [ ( "action", Encode.string "page-text" ), ( "text", Encode.string copied.text ) ]) )

        FromDesk event ->
            ( { model | desk = Desk.update event model.desk }, Cmd.none )

        ClosedFile path ->
            let
                code =
                    Code.closed path model.code

                session =
                    model.start

                key =
                    Maybe.withDefault "view:explorer" (Maybe.map (\next -> "tab:" ++ next) (Code.activePath code))
            in
            ( { model
                | code = code
                , desk = Desk.closed path model.desk
                , start =
                    { session
                        | showing =
                            if session.showing == Start.Showing ("tab:" ++ path) then
                                Start.Showing key

                            else
                                session.showing
                        , recent = List.filter (\other -> other /= "tab:" ++ path) session.recent
                    }
              }
            , Cmd.none
            )

        FromChats event ->
            case event of
                Chats.Picked chat ->
                    let
                        chats =
                            Chats.picked chat model.chats
                    in
                    ( { model | chats = chats }, ownersOnly model (send (Chats.routed chats (Protocol.ModelSettings { session = Just chat.session }))) )


                Chats.TogglePanel ->
                    ( { model | chats = Chats.togglePanel model.chats }, Cmd.none )

                Chats.OpenWith path ->
                    ( { model | chats = Chats.openWithToggled path model.chats }, Cmd.none )

                Chats.OpenedWith opened ->
                    ( { model | chats = Chats.besideShown (Just opened.widget) model.chats }, send (Protocol.ChatOpen { widget = Protocol.WidgetId opened.widget, subject = opened.subject }) )

                Chats.AlwaysWith widget ->
                    ( { model | chats = Chats.besideShown model.chats.beside model.chats }, send (Protocol.ChatOpener { subject = Protocol.SubjectFileChanged, widget = Maybe.map Protocol.WidgetId widget }) )

                Chats.BesideClosed ->
                    ( { model | chats = Chats.besideShown Nothing model.chats }, Cmd.none )

                Chats.Surfaced opening ->
                    Maybe.withDefault ( model, Cmd.none )
                        (Maybe.map
                            (\( chats, commands ) -> ( { model | chats = chats }, Cmd.batch (focus "ed" :: List.map send commands) ))
                            (Chats.surfaced (deviceOf model) opening model.chats)
                        )

                Chats.InSurface msg ->
                    let
                        ( chats, commands ) =
                            Chats.inSurface (deviceOf model) msg model.chats
                    in
                    ( { model | chats = chats }
                    , Cmd.batch
                        (Maybe.withDefault (focus "ch-say")
                            (Maybe.map
                                (\_ ->
                                    if Chats.surfaceFocus chats == Chats.surfaceFocus model.chats then
                                        Cmd.none

                                    else
                                        focus (Maybe.withDefault "ed" (Chats.surfaceFocus chats))
                                )
                                (Chats.surfaceWidth chats)
                            )
                            :: List.map send commands
                        )
                    )

                Chats.OpenWorkspace folder ->
                    let
                        path = String.trim folder
                    in
                    Maybe.withDefault ( model, Cmd.none )
                        (if String.isEmpty path then
                            Nothing
                         else
                            Maybe.map (\chat ->
                                let
                                    call = "chats:workspace:" ++ Encode.encode 0 (Encode.list Encode.string [ Chats.key chat.session, path ])
                                in
                                ( { model | chatOpening = Just { call = call, session = chat.session }, chats = Chats.workspaceFeedback chat.session Chats.OpeningWorkspace model.chats }
                                , send (Protocol.ToolCall
                                    { call = call, integration = "node", tool = "open"
                                    , arguments = Encode.object [ ( "folder", Encode.string path ) ]
                                    })
                                )
                            ) (Chats.selectedChat model.chats)
                        )

                Chats.ModelNeeded ->
                    update (FromModels (Ui.ModelSettings.Open Ui.ModelSettings.FromChats)) model

                Chats.ModelSwitch session ->
                    update (FromModels (Ui.ModelSettings.PickIn session)) model

                Chats.Back ->
                    ( { model | chats = Chats.back model.chats }, Cmd.none )

                Chats.RemovalAsked key ->
                    ( { model | chats = Chats.removalAsked (Just key) model.chats }, focus Ui.Chat.keepId )

                Chats.RemovalKept trash ->
                    ( { model | chats = Chats.removalAsked Nothing model.chats }, focus trash )

                Chats.Removed gone ->
                    Tuple.mapBoth (\chats -> { model | chats = chats }) (\command -> Cmd.batch [ send command, focus gone.focus ]) (Chats.removed gone model.chats)

                Chats.Started ->
                    let
                        chats =
                            Chats.started model.chats
                    in
                    ( { model | chats = chats }, Cmd.batch [ focus "ch-say", ownersOnly model (send (Chats.routedModel chats (Protocol.ModelSettings { session = Nothing }))) ] )

                Chats.StartedIn folder ->
                    let
                        chats =
                            Chats.startedIn folder model.chats
                    in
                    ( { model | chats = chats }, Cmd.batch [ focus "ch-say", ownersOnly model (send (Chats.routedModel chats (Protocol.ModelSettings { session = Nothing }))) ] )

                Chats.RunAnswered ask answer ->
                    permitting ask (Protocol.RunAnswer { ask = ask, answer = answer }) model

                Chats.CapabilityAnswered ask answer ->
                    permitting ask (Protocol.CapabilityAnswer { ask = ask, answer = answer }) model

                Chats.ReviewConsent route consent ->
                    case route of
                        Chats.InWindow ->
                            reached (Notices.OnConsent (Protocol.consentIdToString consent)) { model | queueFilter = External.Everything }

                        Chats.InProject project ->
                            Maybe.withDefault ( model, Cmd.none )
                                (Maybe.map
                                    (\_ ->
                                        ( { model | overlay = ReviewingChat project consent, note = "", queueFilter = External.Everything, focusing = Just { id = "hs-sheet", frames = 6 } }
                                        , Cmd.none
                                        )
                                    )
                                    (Chats.consentFor project consent model.chats)
                                )

                Chats.ChangeOpened ->
                    ( { model | chats = Chats.changeShown event model.chats }, Cmd.none )

                Chats.ChangeClosed ->
                    ( { model | chats = Chats.changeShown event model.chats }, focus "ch-say" )

                Chats.Roomed act ->
                    Tuple.mapBoth (\chats -> { model | chats = chats }) (Maybe.withDefault Cmd.none << Maybe.map send) (Chats.roomed act model.chats)

                Chats.Requeued delivery ->
                    ( model, Maybe.withDefault Cmd.none (Maybe.map (send << Chats.routed model.chats) (Chats.requeue delivery model.chats)) )

                Chats.Placed change ->
                    Maybe.withDefault ( model, Cmd.none ) (Maybe.map (\( chats, command ) -> ( { model | chats = chats }, send (Chats.routed model.chats command) )) (Chats.placing change model.chats))

                Chats.Wrote text ->
                    let
                        chats =
                            Chats.typed text model.chats
                    in
                    ( { model | chats = chats }
                    , if chats.draft == text then
                        Cmd.none

                      else
                        browser (Encode.object [ ( "action", Encode.string "chat-composer-words" ), ( "draft", Encode.string chats.draft ) ])
                    )

                Chats.MentionShut ->
                    ( { model | chats = Chats.mentionShut model.chats }, Cmd.none )

                Chats.Addressing act ->
                    ( { model | chats = Chats.addressing act model.chats }
                    , case act of
                        Chats.ToPicked _ ->
                            focus "ch-say"

                        _ ->
                            Cmd.none
                    )

                Chats.Bringing act ->
                    Tuple.mapBoth (\chats -> { model | chats = chats }) (Maybe.withDefault Cmd.none << Maybe.map (send << Chats.routed model.chats)) (Chats.bring act model.chats)

                Chats.Called name ->
                    Maybe.withDefault ( model, Cmd.none )
                        (Maybe.map
                            (\command ->
                                Tuple.mapSecond (\shut -> Cmd.batch [ send (Chats.routed model.chats command), shut ]) (startEvent (Start.Shared Start.Unshared) model)
                            )
                            (Chats.called name model.chats)
                        )

                Chats.Dictated told ->
                    Tuple.mapBoth (\chats -> { model | chats = chats }) (Maybe.withDefault Cmd.none << Maybe.map send) (Chats.dictated told model.chats)

                Chats.Attached upload ->
                    ( { model | chats = Chats.attached upload model.chats }, Cmd.none )

                Chats.Unattached index ->
                    ( { model | chats = Chats.unattached index model.chats }, Cmd.none )

                Chats.TrustLater ->
                    ( { model | chats = Chats.trustLater model.chats }, Cmd.none )

                Chats.Sent delivery ->
                    case ( Chats.say (Maybe.withDefault (Maybe.withDefault "" (Maybe.map .name model.me)) (Maybe.map .name model.start.here.you)) delivery (Ui.ModelSettings.partner (Maybe.map .session (Chats.selectedChat model.chats)) model.models) model.chats, model.connection ) of
                        ( Nothing, _ ) ->
                            ( model, Cmd.none )

                        ( Just _, Lost ) ->
                            ( notice Fault "Not sent: the core is not connected. Your words stay in the field; send them again once it is back." model, Cmd.none )

                        ( Just _, Connecting ) ->
                            ( notice Fault "Not sent yet: the core is still connecting. Your words stay in the field." model, Cmd.none )

                        ( Just ( chats, command ), _ ) ->
                            ( { model | chats = chats, models = Ui.ModelSettings.unpaired model.models }
                            , Cmd.batch
                                [ send (Chats.routed model.chats command)
                                , browser
                                    (Encode.object
                                        [ ( "action", Encode.string "clear-chat-composer" )
                                        , ( "draft", Encode.string model.chats.draft )
                                        ]
                                    )
                                ]
                            )

                Chats.Answered decision choice ->
                    case Chats.route model.chats of
                        Chats.InProject _ ->
                            ( { model | chats = Chats.answered decision choice model.chats }
                            , send (Chats.routed model.chats (DecisionAnswer { decision = Protocol.DecisionId decision, choice = choice }))
                            )

                        Chats.InWindow ->
                            update (Answer (Protocol.DecisionId decision) choice) { model | chats = Chats.answered decision choice model.chats }

                Chats.Pinned tile ->
                    startEvent (Start.PinnedKey tile) model

                Chats.OpenedWidget tile ->
                    startEvent (Start.Opened tile) model

                Chats.UndidWidget question widget ->
                    ( model, send (Chats.routed model.chats (WidgetUndo { question = question, widget = widget })) )

                Chats.KeptWidgetPreview question revision ->
                    ( model, send (Chats.routed model.chats (Protocol.QuestionStop { question = question, keep = Just revision })) )

                Chats.RevisedWidgetPreview ->
                    ( model, focus (if model.form == Protocol.PhoneForm then "ch-say-phone" else "ch-say") )

                Chats.Unpinned tile ->
                    startEvent (Start.UnpinnedKey tile) model

                Chats.GroomPicked groom question option ->
                    ( { model | chats = Chats.groomPicked groom question option model.chats }, Cmd.none )

                Chats.GroomStepped groom step ->
                    ( model, send (Chats.routed model.chats (Protocol.GroomStep { conversation = groom.conversation, groom = groom.groom, step = step })) )

                Chats.StopQuestion question ->
                    ( model, send (Chats.routed model.chats (Protocol.QuestionStop { question = question, keep = Nothing })) )

                Chats.SkippedCommand question command ->
                    ( { model | chats = Chats.skipping command model.chats }, send (Chats.routed model.chats (Protocol.QuestionSkip { question = question, command = command })) )

                Chats.OutputShown key extent ->
                    ( { model | chats = Chats.outputShown key extent model.chats }, Cmd.none )

                Chats.CommandShown key extent ->
                    ( { model | chats = Chats.commandShown key extent model.chats }, Cmd.none )

                Chats.StopGoal goal ->
                    ( model, send (Chats.routed model.chats (Protocol.GoalStop { goal = goal })) )

                Chats.ContinueGoal goal budget ->
                    ( model, send (Chats.routed model.chats (Protocol.GoalContinue { goal = goal, budget = budget })) )

                Chats.Trusted runs ->
                    ( model, send (Chats.routed model.chats (TrustGrant { runs = runs })) )

                Chats.SaidNow text ->
                    Maybe.withDefault ( model, Cmd.none ) (Maybe.map (\( chats, command ) -> ( { model | chats = chats }, send (Chats.routed model.chats command) )) (Chats.sayNow text model.chats))

                Chats.DidIt text ->
                    Maybe.withDefault ( model, Cmd.none ) (Maybe.map (\( chats, command ) -> ( { model | chats = chats }, send (Chats.routed model.chats command) )) (Chats.doIt text model.chats))

        FromSocket (Received (Replied (ArrangementLoaded arrangement))) ->
            let
                loaded =
                    { model
                        | arranged = Arrange.loaded arrangement
                        , restoring =
                            case model.restoring of
                                Awaiting ->
                                    Read

                                other ->
                                    other
                    }
            in
            ( loaded, Cmd.none )

        Completed text ->
            Tuple.mapSecond
                (\drafting -> Cmd.batch [ drafting, focus "pack-composer", browser (Encode.object [ ( "action", Encode.string "caret-end" ), ( "id", Encode.string "pack-composer" ), ( "value", Encode.string text ) ]) ])
                (update (Drafted text) model)

        ChatOpened goal ->
            let
                ( chosen, choosing ) =
                    rearranged "" [ Arrange.Picked "IdeAgents/goal" goal ] { model | overlay = Bare }

                ( picked, picking ) =
                    update (FromChats (Chats.Picked (Chats.chatOf (Protocol.GoalSession { goal = Protocol.GoalId goal }) chosen.chats))) chosen

                ( shown, showing ) =
                    startEvent (Start.Opened "view:threads") picked
            in
            ( shown, Cmd.batch [ choosing, picking, showing ] )

        SpanPicked text ->
            let
                word =
                    String.trim text

                file path =
                    if String.contains "/" path || List.any (\suffix -> String.endsWith suffix path) [ ".ts", ".tsx", ".js", ".ml", ".mli", ".elm", ".json", ".md", ".py", ".css", ".prisma", ".sql" ] then
                        Just path

                    else
                        Nothing

                spanned =
                    case String.split ":" word of
                        [ path, line ] ->
                            Maybe.withDefault SpanProse (Maybe.map (\found -> SpanPlace found (String.toInt line)) (file path))

                        [ path ] ->
                            case file path of
                                Just found ->
                                    SpanPlace found Nothing

                                Nothing ->
                                    if String.all (\c -> Char.isAlphaNum c || List.member c [ '_', '.', '\'' ]) word && String.any Char.isAlpha word then
                                        SpanName word

                                    else
                                        SpanProse

                        _ ->
                            SpanProse
            in
            case spanned of
                SpanPlace path (Just line) ->
                    acted (Widget.OpenRef (Widget.LineRef path line)) model

                SpanPlace path Nothing ->
                    Maybe.withDefault (acted (Widget.OpenRef (Widget.FileRef path)) model)
                        (Maybe.map
                            (\file ->
                                let
                                    ( code, commands ) =
                                        Code.openChanges file Code.Head model.code
                                in
                                ( { model | code = code }, Cmd.batch (List.map send commands) )
                            )
                            (Changes.changed
                                (if String.startsWith "./" path then
                                    String.dropLeft 2 path

                                 else
                                    path
                                )
                                model.changes
                            )
                        )

                SpanName name ->
                    summoned ("@" ++ name) model

                SpanProse ->
                    ( model, Cmd.none )

        FromSocket (Received (Replied (LayoutSaved layout))) ->
            ( notice News ("Saved the layout " ++ layout.name ++ " as code in " ++ layout.path ++ ". Edit it like any Elm; it replaces the pack's " ++ layout.name ++ " for you.") model, Cmd.none )

        FromSocket (Received (Replied (SourceChanged changed))) ->
            if List.member changed.source (Chats.listed ++ Chats.sources model.chats) then
                let
                    ( chats, workspace ) =
                        Chats.takeWorkspace (Maybe.withDefault model.chats (Chats.changed changed model.chats))
                    start = model.start
                    moved =
                        start.showing == Start.Showing "view:threads"
                            && Chats.shownKey model.chats /= Nothing
                            && Chats.route chats /= Chats.route model.chats

                    overlay =
                        case model.overlay of
                            ReviewingChat project id ->
                                Maybe.withDefault Bare (Maybe.map (\_ -> model.overlay) (Chats.consentFor project id chats))

                            other ->
                                other

                    next =
                        if moved then
                            { model | chats = chats, overlay = overlay, start = { start | share = Start.Unshared } }

                        else
                            { model | chats = chats, overlay = overlay }

                    ( opened, opening ) =
                        Maybe.withDefault ( next, Cmd.none ) (Maybe.map (\folder -> update (FromChats (Chats.OpenWorkspace folder)) next) workspace)

                    modelRead =
                        if Chats.switches chats == Chats.switches model.chats then
                            Cmd.none

                        else
                            ownersOnly model (send (Chats.routed chats (Protocol.ModelSettings { session = Maybe.map .session (Chats.selectedChat chats) })))
                in
                ( opened, Cmd.batch [ modelRead, if moved then Cmd.batch [ opening, browser (Encode.object [ ( "action", Encode.string "close-project-share" ) ]) ] else opening ] )

            else if changed.source == Changes.source then
                ( { model | changes = Changes.received changed.value }, Cmd.none )

            else if changed.source == "widgets" then
                ( { model | board = Board.placed changed.value model.board }, Cmd.none )

            else if changed.source == "integrations" then
                let
                    ( store, commands ) =
                        Store.linked changed.value model.store
                in
                ( { model
                    | catalog = changed.value
                    , store = store
                    , tools =
                        case model.overlay of
                            Searching _ ->
                                Palette.catalog changed.value

                            _ ->
                                model.tools
                  }
                , Cmd.batch (List.map send commands)
                )

            else if changed.source == Debugging.stateSource then
                let
                    ( code, commands ) =
                        Code.paused (Debugging.state changed.value) model.code
                in
                ( { model | code = code }, Cmd.batch (List.map send commands) )

            else if changed.source == Debugging.breakpointsSource then
                ( { model | code = Code.placed (Debugging.breakpoints changed.value) model.code }, Cmd.none )

            else if changed.source == noticesSource model.viewer then
                case Decode.decodeValue Notices.decodeFeed changed.value of
                    Ok feed ->
                        let
                            ( notices, fresh ) =
                                Notices.arrived feed model.notices

                            announced =
                                case ( model.permission, model.attention ) of
                                    ( Notices.Granted, Notices.Away ) ->
                                        List.take 3 (List.filter (\notice -> not (List.member notice.kind model.settings.muted)) fresh)

                                    _ ->
                                        []
                        in
                        ( { model | notices = notices }
                        , Cmd.batch
                            (List.map
                                (\notice ->
                                    browser
                                        (Encode.object
                                            [ ( "action", Encode.string "notify" )
                                            , ( "title", Encode.string (Notices.title notice) )
                                            , ( "body", Encode.string (Notices.body notice) )
                                            , ( "tag", Encode.string ("teaide-" ++ String.fromInt notice.seq) )
                                            , ( "target", Notices.encodeTarget notice.target )
                                            ]
                                        )
                                )
                                announced
                            )
                        )

                    Err _ ->
                        ( model, Cmd.none )

            else if Just changed.source == Maybe.map Conversation.source (talking model) then
                ( { model | thread = Result.toMaybe (Decode.decodeValue Conversation.decode changed.value) }, Cmd.none )

            else if changed.source == Threads.source model.threads then
                case Decode.decodeValue Threads.decode changed.value of
                    Ok listed ->
                        let
                            panel =
                                model.threads
                        in
                        ( { model | threads = { panel | rows = listed.rows, total = listed.total, places = listed.places } }, Cmd.none )

                    Err _ ->
                        ( model, Cmd.none )

            else if changed.source == viewerSource model.viewer then
                case Decode.decodeValue Notices.decodeSettings changed.value of
                    Ok settings ->
                        ( { model | settings = settings, composer = Composer.setMode settings.mode model.composer }, Cmd.none )

                    Err _ ->
                        ( model, Cmd.none )

            else
                ( model, Cmd.none )

        FromSocket (Received (Replied (AutoViewed viewed))) ->
            if String.startsWith "consent:" viewed.call then
                ( { model | arguments = Dict.insert viewed.call viewed.tree model.arguments }, Cmd.none )

            else
                ( { model | pins = Pin.drawn viewed.call viewed.tree model.pins }, Cmd.none )

        FromSocket Dropped ->
            case model.admission of
                Lapsed _ ->
                    ( { model | connection = Lost }, Cmd.none )

                _ ->
                    ( { model | connection = Lost }, browser (Phone.connect (Phone.Retry model.session)) )

        GuestJoined ->
            case model.admission of
                Invited invited AtTheDoor ->
                    let
                        start =
                            model.start
                    in
                    startEvent (Start.Opened "view:threads") { model | admission = Invited invited Landing, start = { start | showing = Start.Showing "view:threads", switching = Start.Resting } }

                _ ->
                    ( model, Cmd.none )

        FromTrust heard ->
            Tuple.mapBoth (\trust -> { model | trust = trust }) (Maybe.withDefault (focus "hs-sheet") << Maybe.map send) (Trust.update heard model.trust)

        FromMicrophone heard ->
            Tuple.mapBoth (\microphone -> { model | microphone = microphone }) (\commands -> Cmd.batch (List.map send commands)) (Microphone.update heard model.microphone)

        GuestLeft ->
            case model.admission of
                Invited invited _ ->
                    ( { model | admission = Invited invited AtTheDoor }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        FromSocket (Received (Logged event)) ->
            let
                board =
                    Board.apply event model.board

                caught =
                    { opened = model.clock.opened, now = max model.clock.now event.ts, reading = model.clock.reading }

                consentFor =
                    case ( event.body, model.ruledPull ) of
                        ( Protocol.ConsentAsked asked, Just mine ) ->
                            if asked.asker == Protocol.ForReview mine then
                                List.head
                                    (List.filterMap
                                        (\( index, pending ) ->
                                            if pendingKey pending == "consent:" ++ Protocol.consentIdToString asked.consent then
                                                Just index

                                            else
                                                Nothing
                                        )
                                        (List.indexedMap Tuple.pair (Board.queue board))
                                    )

                            else
                                Nothing

                        _ ->
                            Nothing

                opened ( next, commands ) =
                    List.foldl (\object ( done, more ) -> Tuple.mapSecond (\each -> Cmd.batch [ more, each ]) (objectOpened object done))
                        ( next, commands )
                        (case ( event.body, event.seq > model.board.last ) of
                            ( Protocol.GoalArranged arranged, True ) ->
                                reached arranged

                            ( Protocol.QuestionArranged arranged, True ) ->
                                reached arranged

                            _ ->
                                []
                        )

                reached arranged =
                    Object.reaching
                        (case model.me of
                            Just { person, role } ->
                                case role of
                                    Protocol.RoleGuest ->
                                        Object.GuestOf person

                                    _ ->
                                        Object.MemberOf person

                            Nothing ->
                                Object.MemberOf ""
                        )
                        (case arranged.audience of
                            Just (Protocol.ToSpeaker speaker) ->
                                Object.OnlyFor speaker.by.person

                            Just (Protocol.ToEveryone _) ->
                                Object.ForEveryone

                            Nothing ->
                                Object.Unsaid
                        )
                        (List.filterMap
                            (\op ->
                                case op of
                                    Protocol.OpenObject open ->
                                        Just open.ref

                                    _ ->
                                        Nothing
                            )
                            arranged.ops
                        )

                setAside next =
                    case event.body of
                        Protocol.LogSetAside aside ->
                            { next
                                | asides =
                                    { seq = event.seq
                                    , why =
                                        case aside.reason of
                                            Protocol.SetAsideTooLarge ->
                                                String.fromInt aside.bytes ++ " bytes, over the log's limit"

                                            Protocol.SetAsideNotUtf8 ->
                                                "not UTF-8"

                                            Protocol.SetAsideNotJson _ ->
                                                "not JSON"

                                            Protocol.SetAsideNotEvent _ ->
                                                "not an event"
                                    , file = aside.file
                                    }
                                        :: List.filter (\kept -> kept.seq /= event.seq) next.asides
                            }

                        _ ->
                            next
            in
            opened <|
            Tuple.mapFirst setAside <|
            ( { model
                | board = board
                , devices =
                    if event.seq > model.board.last then
                        Devices.apply event model.devices

                    else
                        model.devices
                , microphone =
                    case event.body of
                        Protocol.ClipChanged changed ->
                            case changed.change of
                                Protocol.ClipStopping ->
                                    Microphone.stopping changed.clip model.microphone

                                _ ->
                                    model.microphone

                        _ ->
                            model.microphone
                , ruledPull =
                    case consentFor of
                        Just _ ->
                            Nothing

                        Nothing ->
                            model.ruledPull
                , queueFilter =
                    Maybe.withDefault model.queueFilter (Maybe.map (\_ -> External.Everything) consentFor)
                , overlay =
                    case ( consentFor, model.overlay ) of
                        ( Just position, _ ) ->
                            Reviewing position

                        ( Nothing, Phones offer ) ->
                            Phones (Devices.offered event offer)

                        ( Nothing, Reviewing _ ) ->
                            case ( homeShown model, visibleQueue { model | board = board } ) of
                                ( Just _, [] ) ->
                                    Bare

                                _ ->
                                    model.overlay

                        ( Nothing, _ ) ->
                            model.overlay
                , questions =
                    if event.seq > model.board.last then
                        Ask.apply event model.questions

                    else
                        model.questions
                , store = Store.journaled event.body model.store
                , clock = caught
              }
            , case event.body of
                Protocol.ConsentAsked asked ->
                    case asked.call of
                        Protocol.IntegrationCall call ->
                            send (AutoView { call = "consent:" ++ Protocol.consentIdToString asked.consent, value = call.arguments })

                        Protocol.CommandCall _ ->
                            Cmd.none

                        Protocol.TeagentQuestion _ ->
                            Cmd.none

                        Protocol.AppRights _ ->
                            Cmd.none

                        Protocol.AppInstall _ ->
                            Cmd.none

                        Protocol.ToolchainSwitch _ ->
                            Cmd.none

                        Protocol.MicrophoneCall _ ->
                            Cmd.none

                        Protocol.CommandProposal _ ->
                            Cmd.none

                Protocol.DeviceAsked _ ->
                    send (DeviceAsks {})

                Protocol.DeviceDeclined _ ->
                    send (DeviceAsks {})

                Protocol.DevicePaired _ ->
                    send (DeviceAsks {})

                Protocol.MountOnline _ ->
                    Cmd.batch (List.map send Hosts.refreshed)

                Protocol.MountOffline _ ->
                    Cmd.batch (List.map send Hosts.refreshed)

                Protocol.MachineConnected _ ->
                    Cmd.batch (List.map send Hosts.refreshed)

                Protocol.MachineDisconnected _ ->
                    Cmd.batch (List.map send Hosts.refreshed)

                Protocol.AppInstalled _ ->
                    Cmd.batch (List.map send (Store.refreshed model.store))

                Protocol.AppUpdated _ ->
                    Cmd.batch (List.map send (Store.refreshed model.store))

                Protocol.AppRemoved _ ->
                    Cmd.batch (List.map send (Store.refreshed model.store))

                _ ->
                    Cmd.none
            )

        FromSocket (Received (Replied (Problem reply))) ->
            case reply.problem of
                Protocol.AdmissionEnded ->
                    ( { model
                        | admission =
                            Lapsed
                                (case model.admission of
                                    Invited invited _ ->
                                        Just invited.invitation.host

                                    Lapsed host ->
                                        host

                                    Seated ->
                                        Nothing
                                )
                      }
                    , Cmd.none
                    )

                Protocol.HeardUnanswered heard ->
                    case ( model.admission, Chats.heardOnly heard.report model.chats ) of
                        ( Invited _ _, Just chats ) ->
                            ( { model | chats = chats }, browser (Encode.object [ ( "action", Encode.string "clear-chat-composer" ), ( "draft", Encode.string model.chats.draft ) ]) )

                        _ ->
                            ( { model | chats = Maybe.withDefault model.chats (Chats.refused (Chats.Said (problemText (ownerName model) reply.problem)) model.chats) }, Cmd.none )

                Protocol.ChatPlaceRefused placeRefused ->
                    ( { model | chats = Chats.placeRefused placeRefused.report model.chats }, Cmd.none )

                Protocol.FolderUntrusted _ ->
                    update (FromTrust Trust.Wanted) model

                Protocol.DictationUnavailable _ ->
                    ( { model | chats = Chats.unheard (problemText (ownerName model) reply.problem) model.chats }, Cmd.none )

                Protocol.DictationFailed _ ->
                    ( { model | chats = Chats.unheard (problemText (ownerName model) reply.problem) model.chats }, Cmd.none )

                _ ->
                    case
                        Chats.refused
                            (case reply.problem of
                                Protocol.ModelNotConfigured unconfigured ->
                                    Chats.Unconfigured unconfigured.setup

                                Protocol.ProjectUnopened unopened ->
                                    Chats.Unopened unopened

                                other ->
                                    Chats.Said (problemText (ownerName model) other)
                            )
                            model.chats
                    of
                        Just chats ->
                            ( { model | chats = chats }, ownersOnly model (Maybe.withDefault Cmd.none (Maybe.map (send << Chats.routed chats) (Chats.trustReview chats))) )

                        Nothing ->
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
                                    Maybe.withDefault model.code (Maybe.map (\path -> Code.unopenable path (problemText (ownerName model) reply.problem) model.code) unopened)

                                pins =
                                    case reply.problem of
                                        Protocol.ViewFailed failed ->
                                            Pin.undrawn failed.call model.pins

                                        _ ->
                                            model.pins
                            in
                            Tuple.mapFirst (\next -> { next | code = code, pins = pins, chats = Chats.stayed next.chats }) <|
                            case model.overlay of
                                Viewing portal ->
                                    case portal.file of
                                        Loading ->
                                            ( problemNotice reply.problem
                                                { model
                                                    | overlay =
                                                        Viewing
                                                            { portal
                                                                | file =
                                                                    Missing
                                                                        { reason = problemText (ownerName model) reply.problem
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
                                            ( problemNotice reply.problem model, Cmd.none )

                                _ ->
                                    ( problemNotice reply.problem model, Cmd.none )

        FromSocket (Received (Replied (ConversationStarted started))) ->
            case model.overlay of
                Conversing _ ->
                    ( { model | overlay = Conversing (Conversation.Talking { id = conversationIdToString started.conversation, draft = "" }), thread = Nothing }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        FromSocket (Received (Replied (ConversationRecorded _))) ->
            ( model, Cmd.none )

        FromSocket (Received (Replied (Info reply))) ->
            case reply.info of
                Protocol.FolderTrusted ->
                    let
                        ( trust, answered ) =
                            Trust.settled model.trust

                        ( ( chats, continuing ), told ) =
                            Maybe.withDefault
                                ( ( model.chats, Cmd.none )
                                , case answered of
                                    Trust.OnTheSheet ->
                                        identity

                                    Trust.Elsewhere ->
                                        notice News (infoText reply.info)
                                )
                                (Maybe.map (\resumed -> ( Tuple.mapSecond (send << Chats.routed model.chats) resumed, identity )) (Chats.trusted model.chats))
                    in
                    ( told
                        { model
                            | chats = chats
                            , trust = trust
                        }
                    , Cmd.batch [ continuing, send (Chats.routedModel chats (Protocol.ModelSettings { session = Maybe.map .session (Chats.selectedChat chats) })) ]
                    )

                Protocol.GithubSaved saved ->
                    ( notice News (infoText reply.info) { model | me = Maybe.map (\me -> { me | github = Just saved.login }) model.me }, Cmd.none )

                Protocol.StoreOpened opened ->
                    storeShown (Store.said opened.view opened.said model.store) model

                Protocol.MediaLoaded loaded ->
                    let
                        local =
                            model.local

                        turn =
                            1
                                + List.foldl
                                    (\start most ->
                                        case start of
                                            Ui.Content.Starting given ->
                                                max given most

                                            Ui.Content.Held given ->
                                                max given most

                                            Ui.Content.Unplayable given ->
                                                max given most
                                    )
                                    0
                                    (Dict.values local.played)
                    in
                    ( { model | local = { local | played = Dict.insert loaded.address (Ui.Content.Starting turn) local.played } }, Cmd.none )

                _ ->
                    ( notice News (infoText reply.info) { model | chats = Chats.told model.chats }, Cmd.none )

        FromSocket (Received (Replied (ToolAnswered answered))) ->
            if String.startsWith "surface:" answered.call then
                ( { model | chats = Chats.surfaceAnswered answered.call (Ok answered.result) model.chats }, Cmd.none )

            else if String.startsWith "described:" answered.call then
                let
                    texts key =
                        Decode.map (String.join ", ") (Decode.oneOf [ Decode.at key (Decode.list Decode.string), Decode.succeed [] ])

                    line label decoder =
                        Decode.map (\said -> ( label, said )) decoder

                    lines =
                        Decode.decodeValue
                            (Decode.map (List.filter (\( _, said ) -> not (String.isEmpty said)))
                                (Decode.map8 (\a b c d e f g h -> [ a, b, c, d, e, f, g, h ])
                                    (line "Kind" (Decode.field "kind" Decode.string))
                                    (line "Shows" (Decode.field "about" Decode.string))
                                    (line "Can" (texts [ "can", "acts" ]))
                                    (line "Accepts" (texts [ "can", "messages" ]))
                                    (line "Commands" (texts [ "can", "commands" ]))
                                    (line "Where" (Decode.at [ "where", "place" ] Decode.string))
                                    (line "Now" (Decode.at [ "where", "state" ] Decode.string))
                                    (line "Seen by" (texts [ "where", "seen_by" ]))
                                )
                            )
                            answered.result
                in
                case model.overlay of
                    Describing describing ->
                        ( { model
                            | overlay =
                                Describing
                                    { describing
                                        | lines =
                                            case lines of
                                                Ok read ->
                                                    read

                                                Err problem ->
                                                    [ ( "Not read", Decode.errorToString problem ) ]
                                    }
                          }
                        , Cmd.none
                        )

                    _ ->
                        ( model, Cmd.none )

            else if String.startsWith "chats:share:" answered.call then
                case model.shareOpening of
                    Just pending ->
                        let
                            next = { model | shareOpening = Nothing }
                        in
                        if answered.call /= pending.call then
                            ( model, Cmd.none )

                        else if
                            model.start.showing /= Start.Showing "view:threads"
                                || Chats.shownKey model.chats /= Just pending.chat
                                || Chats.route model.chats /= Chats.InProject pending.project
                        then
                            ( next, Cmd.none )

                        else
                            case Decode.decodeValue (Decode.at [ "project", "url" ] Decode.string) answered.result of
                                Ok url ->
                                    ( next, browser (Encode.object [ ( "action", Encode.string "share-project" ), ( "url", Encode.string url ), ( "chat", Encode.string pending.chat ) ]) )

                                Err _ ->
                                    ( notice Caution "TeaIDE could not open the chat’s project for sharing." next, Cmd.none )

                    Nothing ->
                        ( model, Cmd.none )

            else if String.startsWith "chats:workspace:" answered.call then
                case model.chatOpening of
                    Just pending ->
                        if pending.call /= answered.call then
                            ( model, Cmd.none )

                        else
                            let
                                next = { model | chatOpening = Nothing }
                            in
                            if model.start.showing /= Start.Showing "view:threads" || Just pending.session /= Maybe.map .session (Chats.selectedChat model.chats) then
                                ( next, Cmd.none )

                            else
                                case Decode.decodeValue (Decode.oneOf [ Decode.at [ "project", "path" ] Decode.string, Decode.field "path" Decode.string ]) answered.result of
                                    Ok folder ->
                                        ( { next | chats = Chats.landed folder next.chats }, focus "ch-say" )

                                    Err _ ->
                                        ( { next | chats = Chats.workspaceFeedback pending.session (Chats.WorkspaceProblem "TeaIDE could not open this workspace.") next.chats }, Cmd.none )

                    Nothing ->
                        ( model, Cmd.none )

            else if String.startsWith "home:" answered.call then
                homeDid (\home -> Home.answered answered.call (Ok answered.result) home) model

            else if String.startsWith "folder:" answered.call then
                folderAnswered answered.call (Ok answered.result) model

            else if String.startsWith "firstrun:" answered.call then
                case ( answered.call, Decode.decodeValue (Decode.field "kind" Decode.string) answered.result, model.room ) of
                    ( "firstrun:here", Ok "launcher", InProject ) ->
                        ( { model | room = InLauncher }, homeOrders Home.opened )

                    _ ->
                        firstRunDid (FirstRun.answered answered.call (Ok answered.result) model.firstRun) model

            else if String.startsWith "hosts:" answered.call then
                hostsDid (Hosts.answered answered.call (Ok answered.result) model.hosts) model

            else if String.startsWith "find:open:" answered.call then
                ( model
                , Maybe.withDefault Cmd.none
                    (Maybe.map (\url -> browser (Encode.object [ ( "action", Encode.string "go" ), ( "url", Encode.string url ) ]))
                        (Result.toMaybe (Decode.decodeValue (Decode.oneOf [ Decode.field "url" Decode.string, Decode.at [ "project", "url" ] Decode.string ]) answered.result))
                    )
                )

            else if String.startsWith "find:" answered.call then
                ( { model | servers = Ssh.heard answered.call answered.result model.servers }, Cmd.none )

            else if String.startsWith "ssh:" answered.call then
                sshDid (Ssh.answered answered.call (Ok answered.result) model.ssh) model

            else if String.startsWith "store:" answered.call then
                storeAnswered (Store.answered answered.call (Ok answered.result) model.store) model

            else if String.startsWith "mention:" answered.call then
                ( { model | composer = Maybe.withDefault model.composer (Composer.answered answered.call answered.result model.composer) }, Cmd.none )

            else if String.startsWith "session:session:" answered.call then
                let
                    knobsOf =
                        let
                            texts key =
                                Decode.oneOf [ Decode.field key (Decode.list Decode.string), Decode.succeed [] ]
                        in
                        Decode.map2 (\settings undo -> settings undo)
                            (Decode.field "settings"
                                (Decode.map6 Knobs
                                    (Decode.oneOf [ Decode.field "model" Decode.string, Decode.succeed "" ])
                                    (Decode.field "budget" Decode.int)
                                    (texts "allow")
                                    (texts "tools")
                                    (Decode.oneOf [ Decode.field "place" Decode.string, Decode.succeed "personal" ])
                                    (texts "models")
                                )
                            )
                            (Decode.oneOf
                                [ Decode.field "undo"
                                    (Protocol.constructorDecoder
                                        |> Decode.andThen
                                            (\constructor ->
                                                case constructor of
                                                    "model" ->
                                                        Decode.succeed (Just "the model")

                                                    "budget" ->
                                                        Decode.succeed (Just "the budget")

                                                    "autonomy" ->
                                                        Decode.succeed (Just "what runs without asking")

                                                    "place" ->
                                                        Decode.succeed (Just "where its work lands")

                                                    _ ->
                                                        Decode.succeed Nothing
                                            )
                                    )
                                , Decode.succeed Nothing
                                ]
                            )
                in
                case ( model.tuning, Decode.decodeValue knobsOf answered.result ) of
                    ( Tuning tuning, Ok knobs ) ->
                        ( { model | tuning = Tuning { tuning | knobs = Just knobs, budget = tokensShort knobs.budget } }, Cmd.none )

                    _ ->
                        ( model, Cmd.none )

            else if String.startsWith "session:" answered.call then
                let
                    rereading =
                        case model.tuning of
                            Tuning tuning ->
                                send (sessionCall "session" model.calls [ ( "goal", Encode.string tuning.goal ) ])

                            Untuned ->
                                Cmd.none

                    elsewhere =
                        Result.toMaybe (Decode.decodeValue (Decode.at [ "elsewhere", "goal" ] Decode.string) answered.result)

                    said =
                        Decode.decodeValue
                            (Decode.oneOf
                                [ Decode.at [ "changed", "goal" ] Decode.string |> Decode.map (\goal -> goal ++ " runs with the new setting from its next turn.")
                                , Decode.at [ "asked", "goal" ] Decode.string |> Decode.map (\goal -> goal ++ " waits for your yes in its conversation.")
                                , Decode.field "undone" (Decode.succeed "The newest change of the settings is taken back.")
                                , Decode.at [ "interjected", "queued" ] Decode.int |> Decode.map (\place -> "Your words are number " ++ String.fromInt place ++ " in the wheel's queue: the person at the wheel lets them in.")
                                , Decode.field "interjected" (Decode.succeed "Your words go to the agent while it works.")
                                ]
                            )
                            answered.result
                in
                case ( elsewhere, model.following ) of
                    ( Just goal, Just text ) ->
                        ( { model | offer = Just { goal = goal, text = text }, following = Nothing }, Cmd.none )

                    _ ->
                        ( Result.withDefault identity (Result.map (notice News) said) { model | following = Nothing, calls = model.calls + 1 }, rereading )

            else if String.startsWith "held:" answered.call then
                rearranged "" [ Arrange.Picked "IdeAgents/goal" "" ] { model | draft = "", composer = Composer.setMode model.composer.mode Composer.empty, firstRun = FirstRun.sent model.firstRun }

            else if String.startsWith "compose:" answered.call then
                ( notice News
                    (Result.withDefault "A goal was created."
                        (Decode.decodeValue (Decode.map (\goal -> "Goal " ++ goal ++ " started with its context.") (Decode.field "goal" Decode.string)) answered.result)
                    )
                    model
                , Cmd.none
                )

            else if String.startsWith "assist:" answered.call then
                ( model, Cmd.none )

            else if String.startsWith "threads:export:" answered.call then
                ( model
                , Result.withDefault Cmd.none
                    (Decode.decodeValue
                        (Decode.map2
                            (\title markdown ->
                                browser (Encode.object [ ( "action", Encode.string "download" ), ( "name", Encode.string (title ++ ".md") ), ( "text", Encode.string markdown ) ])
                            )
                            (Decode.field "title" Decode.string)
                            (Decode.field "markdown" Decode.string)
                        )
                        answered.result
                    )
                )

            else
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
                    ( { model | code = code }, Cmd.batch (List.map send commands) )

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
            ( { model | code = code }, Cmd.batch (List.map send commands) )

        FromSocket (Received (Replied (PersonAdmitted _))) ->
            ( model, Cmd.none )

        FromSocket (Received (Replied (InviteMinted _))) ->
            ( model, Cmd.none )

        FromSocket (Received (Replied (QuestionLooked seen))) ->
            ( { model | chats = Chats.looked seen model.chats }, Cmd.none )

        FromSocket (Received (Replied (PresenceListed _))) ->
            ( model, Cmd.none )

        FromSocket (Received (Replied (QueueListed _))) ->
            ( model, Cmd.none )

        FromSocket (Received (Replied (SpendListed _))) ->
            ( model, Cmd.none )

        FromSocket (Received (Replied (PlanListed _))) ->
            ( model, Cmd.none )

        FromSocket (Received (Replied (PlanChanged _))) ->
            ( model, Cmd.none )

        FromSocket (Received (Replied (CloudSignedIn _))) ->
            ( model, Cmd.none )

        FromSocket (Received (Replied (CloudSigningIn _))) ->
            ( model, Cmd.none )

        FromSocket (Received (Replied (TrustAsked asked))) ->
            let
                held =
                    { runs = asked.runs, folder = Maybe.withDefault "" asked.folder }
            in
            Maybe.withDefault ( { model | trust = Trust.asked held model.trust }, Cmd.none )
                (Maybe.map (\chats -> ( { model | chats = chats }, Cmd.none )) (Chats.trustAsked held model.chats))

        FromSocket (Received (Replied (Protocol.DictationOffered dictation))) ->
            ( { model | chats = Chats.offered dictation.offer model.chats }, Cmd.none )

        FromSocket (Received (Replied (Protocol.DictationHeard heard))) ->
            ( { model | chats = Chats.transcribed heard model.chats }, Cmd.none )

        FromSocket (Received (Replied (Protocol.RoomOffered offered))) ->
            ( { model | chats = Chats.roomOffered offered model.chats }, Cmd.none )

        FromSocket (Received (Replied (Protocol.ModelSettingsRead read))) ->
            ( { model | models = Ui.ModelSettings.changed read model.models, chats = Chats.readAgents read.agents model.chats }, Cmd.none )

        FromSocket (Received (Replied (Protocol.ModelConfigured configured))) ->
            ( { model | models = Ui.ModelSettings.saved configured model.models, chats = Chats.modelReady model.chats }
            , Cmd.batch
                [ case Ui.ModelSettings.closed model.models of
                    Just Ui.ModelSettings.FromHome ->
                        focus "ms-home-top"

                    Just Ui.ModelSettings.FromCommands ->
                        browser (Encode.object [ ( "action", Encode.string "return-to-command-origin" ) ])

                    _ ->
                        focus "ms-chat"
                , Maybe.withDefault Cmd.none
                    (Maybe.map
                        (\chat -> send (Chats.routed model.chats (Protocol.ModelSettings { session = Just chat.session })))
                        (Chats.selectedChat model.chats)
                    )
                ]
            )

        FromSocket (Received (Replied (Protocol.ModelSettingsRefused refused))) ->
            ( { model | models = Ui.ModelSettings.refused refused.reason model.models }, Cmd.none )

        FromSocket (Received (Replied (Protocol.ChatModelChanged chosen))) ->
            ( { model | models = Ui.ModelSettings.chosen chosen model.models }
            , case Ui.ModelSettings.closed model.models of
                Just Ui.ModelSettings.FromCommands ->
                    browser (Encode.object [ ( "action", Encode.string "return-to-command-origin" ) ])

                _ ->
                    focus "ms-chat"
            )

        FromSocket (Received (Replied (Protocol.ChatOpened chat))) ->
            ( { model | chats = Chats.opened chat.session model.chats }, Cmd.none )

        FromSocket (Received (Replied (MemberAdmitted admitted))) ->
            let
                admission =
                    case ( model.admission, admitted.invitation ) of
                        ( Lapsed host, _ ) ->
                            Lapsed host

                        ( Invited _ door, Just invitation ) ->
                            Invited { invitation = invitation, name = admitted.name, role = admitted.role } door

                        ( Seated, Just invitation ) ->
                            Invited { invitation = invitation, name = admitted.name, role = admitted.role } AtTheDoor

                        ( _, Nothing ) ->
                            Seated
            in
            ( { model
                | me = Just { person = admitted.person, name = admitted.name, role = admitted.role, github = admitted.github }
                , admission = admission
              }
            , case ( admission, model.room ) of
                ( Seated, InProject ) ->
                    Cmd.batch (homeOrders Home.refresh :: send (Protocol.ModelSettings { session = Nothing }) :: List.map send (Hosts.located ++ FirstRun.opened))

                _ ->
                    Cmd.none
            )

        FromSocket (Received (Replied (PairingAsks found))) ->
            ( { model | asks = found.asks }, Cmd.none )

        FromSocket (Received (Replied (PairingMinted minted))) ->
            case model.overlay of
                Phones _ ->
                    ( { model | overlay = Phones (Devices.Showing minted) }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        FromSocket (Received (Replied (ToolRefused refused))) ->
            if String.startsWith "surface:" refused.call then
                ( { model | chats = Chats.surfaceAnswered refused.call (Err (toolText (ownerName model) refused.problem)) model.chats }, Cmd.none )

            else if String.startsWith "chats:share:" refused.call then
                case model.shareOpening of
                    Just pending ->
                        if pending.call == refused.call then
                            ( notice Caution (toolText (ownerName model) refused.problem) { model | shareOpening = Nothing }, Cmd.none )

                        else
                            ( model, Cmd.none )

                    Nothing ->
                        ( model, Cmd.none )

            else if String.startsWith "chats:workspace:" refused.call then
                case model.chatOpening of
                    Just pending ->
                        if pending.call == refused.call then
                            ( { model | chatOpening = Nothing, chats = Chats.workspaceFeedback pending.session (Chats.WorkspaceProblem (problemText (ownerName model) refused.problem)) model.chats }, Cmd.none )
                        else
                            ( model, Cmd.none )
                    Nothing ->
                        ( model, Cmd.none )

            else if String.startsWith "folder:" refused.call then
                folderAnswered refused.call (Err (problemText (ownerName model) refused.problem)) model

            else if String.startsWith "home:" refused.call then
                homeDid
                    (Home.answered refused.call
                        (Err
                            { code =
                                case refused.problem of
                                    Protocol.ToolFailed failed ->
                                        Result.withDefault "" (Decode.decodeString (Decode.oneOf [ Decode.field "code" Decode.string, Decode.field "error" Decode.string ]) failed.report)

                                    _ ->
                                        ""
                            , text = problemText (ownerName model) refused.problem
                            }
                        )
                    )
                    model

            else if String.startsWith "firstrun:" refused.call then
                firstRunDid
                    (FirstRun.answered refused.call
                        (Err
                            (case refused.problem of
                                Protocol.ToolFailed failed ->
                                    failed.report

                                other ->
                                    problemText (ownerName model) other
                            )
                        )
                        model.firstRun
                    )
                    model

            else if String.startsWith "hosts:" refused.call then
                hostsDid (Hosts.answered refused.call (Err (problemText (ownerName model) refused.problem)) model.hosts) model

            else if String.startsWith "find:open:" refused.call then
                ( notice Fault (problemText (ownerName model) refused.problem) model, Cmd.none )

            else if String.startsWith "find:" refused.call then
                ( model, Cmd.none )

            else if String.startsWith "ssh:" refused.call then
                sshDid (Ssh.answered refused.call (Err (problemText (ownerName model) refused.problem)) model.ssh) model

            else if String.startsWith "described:" refused.call then
                case model.overlay of
                    Describing describing ->
                        ( { model | overlay = Describing { describing | lines = [ ( "Not in the map", problemText (ownerName model) refused.problem ) ] } }, Cmd.none )

                    _ ->
                        ( model, Cmd.none )

            else if String.startsWith "store:" refused.call then
                storeAnswered (Store.answered refused.call (Err (problemText (ownerName model) refused.problem)) model.store) model

            else if String.startsWith "mention:" refused.call then
                ( { model | composer = Maybe.withDefault model.composer (Composer.answered refused.call (Encode.object []) model.composer) }, Cmd.none )

            else if String.startsWith "session:" refused.call then
                let
                    why =
                        case refused.problem of
                            Protocol.ToolFailed failed ->
                                Result.withDefault failed.report
                                    (Decode.decodeString
                                        (Decode.field "code" Decode.string
                                            |> Decode.andThen
                                                (\code ->
                                                    case code of
                                                        "goal_still_running" ->
                                                            Decode.succeed "The goal is still running: its follow-up waits until it ends. Stop it, or press New goal (⌘N) to start another."

                                                        "nothing_to_rewind" ->
                                                            Decode.succeed "There is no follow-up to rewind: the goal's own turn stays."

                                                        "nothing_to_undo" ->
                                                            Decode.succeed "There is no change of this session's settings to undo."

                                                        "setting_refused" ->
                                                            Decode.map (\report -> "The setting did not change: " ++ report ++ ".") (Decode.field "report" Decode.string)

                                                        "agent_not_found" ->
                                                            Decode.map (\agent -> "No agent of this goal is called " ++ agent ++ ".") (Decode.field "agent" Decode.string)

                                                        "not_at_wheel" ->
                                                            Decode.map (\holder -> holder ++ " has the wheel: only they hand it over or let words in.")
                                                                (Decode.oneOf [ Decode.at [ "holder", "name" ] Decode.string, Decode.succeed "Someone else" ])

                                                        "interjection_settled" ->
                                                            Decode.succeed "Those words already went in."

                                                        "interjection_not_found" ->
                                                            Decode.succeed "Those words are not in this goal's queue."

                                                        "comment_not_found" ->
                                                            Decode.succeed "That comment is not on a change an agent wrote."

                                                        "model_not_configured" ->
                                                            Decode.succeed "No model is set up yet: Set up a model, then send it again."

                                                        _ ->
                                                            Decode.fail code
                                                )
                                        )
                                        failed.report
                                    )

                            other ->
                                problemText (ownerName model) other

                    restored =
                        if String.startsWith "session:send:" refused.call && String.isEmpty model.draft then
                            { model | draft = Maybe.withDefault "" model.following, following = Nothing }

                        else
                            model
                in
                ( notice Fault why restored, Cmd.none )

            else if String.startsWith "held:" refused.call then
                ( model, Cmd.none )

            else if String.startsWith "compose:" refused.call || String.startsWith "assist:" refused.call then
                let
                    refusalText : Protocol.Problem -> String
                    refusalText problem =
                        let
                            coded =
                                Decode.field "code" Decode.string
                                    |> Decode.andThen
                                        (\code ->
                                            case code of
                                                "context_unresolved" ->
                                                    Decode.map3
                                                        (\index cause path ->
                                                            "Context item "
                                                                ++ String.fromInt (index + 1)
                                                                ++ " could not be read ("
                                                                ++ String.replace "_" " " cause
                                                                ++ ")"
                                                                ++ Maybe.withDefault "" (Maybe.map (\known -> ": " ++ known) path)
                                                                ++ "."
                                                        )
                                                        (Decode.field "index" Decode.int)
                                                        (Decode.field "cause" Decode.string)
                                                        (Decode.maybe (Decode.oneOf [ Decode.field "path" Decode.string, Decode.field "url" Decode.string, Decode.field "tool" Decode.string ]))

                                                "question_failed" ->
                                                    Decode.succeed "The question was not answered; the Ask panel says why."

                                                "model_not_configured" ->
                                                    Decode.succeed "No model is configured: add .teaide/model.json to the project."

                                                other ->
                                                    Decode.fail other
                                        )
                        in
                        case problem of
                            Protocol.ToolFailed failed ->
                                Result.withDefault (problemText (ownerName model) problem) (Decode.decodeString coded failed.report)

                            _ ->
                                problemText (ownerName model) problem
                in
                ( notice Fault (refusalText refused.problem) model, Cmd.none )

            else
            case ( Code.refused refused.call refused.problem model.code, refused.problem ) of
                ( Just code, Protocol.VersionConflict _ ) ->
                    ( { model | code = code }, Cmd.none )

                ( Just code, _ ) ->
                    ( problemNotice refused.problem { model | code = code }, Cmd.none )

                ( Nothing, _ ) ->
                    ( problemNotice refused.problem
                        { model
                            | overlay = Maybe.withDefault model.overlay (Maybe.map Searching (Maybe.andThen (Palette.refused refused.call) (searching model)))
                            , pins = Maybe.withDefault model.pins (Pin.refused refused.call model.pins)
                        }
                    , Cmd.none
                    )

        FromSocket (Received (Replied (FileListed listed))) ->
            Maybe.withDefault ( { model | composer = Maybe.withDefault model.composer (Composer.listed listed.query listed.paths model.composer) }, Cmd.none )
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

        FromSocket (Displayed frames) ->
            ( { model | board = Board.displayed frames model.board }, Cmd.none )

        FromSocket (Received (Replied (DisplayFrame _))) ->
            ( model, Cmd.none )

        FromSocket Garbled ->
            ( notice Fault "TeaIDE could not read an update from the local server. Reload the page to reconnect." model, Cmd.none )

        KeepSecret asked value ->
            ( model, send (IntegrationSecret { integration = asked.integration, variable = asked.variable, value = value }) )

        Commanded command ->
            ( model, send command )

        Aged ->
            ( { model | clock = { opened = model.clock.opened, now = model.clock.now, reading = ClockDue } }, Cmd.none )

        ClockRead time ->
            let
                clock =
                    ticked time model.clock
            in
            ( { model | clock = clock, chats = Chats.aged (seconds time) model.chats, asks = Devices.live clock.now model.asks, board = Board.overdue { now = clock.now, opened = clock.opened, bound = 20 } model.board }
            , Maybe.withDefault Cmd.none (Maybe.map (\question -> send (Chats.routed model.chats (Protocol.QuestionLook { question = question }))) (Chats.answering model.chats))
            )

        Drafted text ->
            let
                ( composer, commands ) =
                    Composer.drafted text model.composer
            in
            ( { model | draft = text, composer = composer }, Cmd.batch (List.map send commands) )

        Submitted ->
            let
                text =
                    String.trim model.draft

                cleared =
                    { model | draft = "", composer = Composer.setMode model.composer.mode Composer.empty, calls = model.calls + 1, firstRun = FirstRun.sent model.firstRun }

                held reason next =
                    case model.form of
                        Protocol.PhoneForm ->
                            next

                        _ ->
                            notice News ("Not sent yet: your words stay in the field until " ++ reason ++ "; then send them.") next
            in
            case ( String.isEmpty (String.trim model.draft), model.connection ) of
                ( False, Lost ) ->
                    ( notice Fault "Not sent: the core is not connected. Your words stay in the field; send them again once it is back." model, Cmd.none )

                ( False, Connecting ) ->
                    ( notice Fault "Not sent yet: the core is still connecting. Your words stay in the field." model, Cmd.none )

                _ ->
                    case ( String.isEmpty text, Pin.asked text model.pins, ( FirstRun.waiting model.firstRun, model.composer.mode, model.composer.items ) ) of
                        ( True, _, _ ) ->
                            ( model, Cmd.none )

                        ( False, Just ( pins, command ), _ ) ->
                            ( { model | draft = "", pins = pins }, send command )

                        ( False, Nothing, ( Just (FirstRun.ForModel reason), GoalMode, items ) ) ->
                            ( held reason { model | firstRun = FirstRun.held reason model.firstRun, calls = model.calls + 1 }
                            , send
                                (ToolCall
                                    { call = "held:" ++ String.fromInt model.calls
                                    , integration = "agents"
                                    , tool = "start_goal"
                                    , arguments = Encode.object [ ( "text", Encode.string text ), ( "context", Encode.list Composer.encode items ) ]
                                    }
                                )
                            )

                        ( False, Nothing, ( Just (FirstRun.ForModel reason), AskMode, _ ) ) ->
                            ( held reason { model | firstRun = FirstRun.held reason model.firstRun }, Cmd.none )

                        ( False, Nothing, ( Just (FirstRun.ForRepository reason), _, _ ) ) ->
                            ( held reason { model | firstRun = FirstRun.held reason model.firstRun }, Cmd.none )

                        ( False, Nothing, ( Nothing, AskMode, items ) ) ->
                            ( { cleared | overlay = Conversing (Conversation.Starting text), thread = Nothing }
                            , feed (ConversationAsk { question = text, context = Encode.list Composer.encode items })
                            )

                        ( False, Nothing, ( Nothing, GoalMode, items ) ) ->
                            let
                                fresh =
                                    rearranged "" [ Arrange.Picked "IdeAgents/goal" "" ] cleared

                                started ( next, picking ) =
                                    ( next
                                    , Cmd.batch
                                        [ picking
                                        , case items of
                                            [] ->
                                                send (InputSubmit { text = text })

                                            _ ->
                                                send
                                                    (ToolCall
                                                        { call = "compose:" ++ String.fromInt cleared.calls
                                                        , integration = "agents"
                                                        , tool = "start_goal"
                                                        , arguments = Encode.object [ ( "text", Encode.string text ), ( "context", Encode.list Composer.encode items ) ]
                                                        }
                                                    )
                                        ]
                                    )
                            in
                            case ( stopWord text, runningGoal model.board "", ( items, nextOf model ) ) of
                                ( Just _, Just halt, ( [], _ ) ) ->
                                    ( { model | overlay = Halting halt }, Cmd.none )

                                ( Just _, Nothing, ( [], _ ) ) ->
                                    ( notice News "No goal is running, so there is nothing to stop." cleared, Cmd.none )

                                ( _, _, ( _, Aim.FollowUp follow ) ) ->
                                    ( { cleared | following = Just text, offer = Nothing }
                                    , send
                                        (sessionCall "send"
                                            cleared.calls
                                            [ ( "goal", Encode.string (Protocol.goalIdToString follow.goal) ), ( "text", Encode.string text ), ( "context", Encode.list Composer.encode items ) ]
                                        )
                                    )

                                ( _, _, ( _, Aim.FreshGoal ) ) ->
                                    started fresh

        Composed message ->
            let
                ( composer, draft ) =
                    Composer.update (Code.diagnoses model.code) message model.draft model.composer

                settings =
                    model.settings
            in
            ( { model | composer = composer, draft = draft, settings = { settings | mode = composer.mode }, calls = model.calls + 1 }
            , case message of
                Composer.Switched mode ->
                    send
                        (assisting "set_mode"
                            model.calls
                            [ ( "viewer", Encode.string model.viewer )
                            , ( "mode"
                              , Encode.string
                                    (case mode of
                                        AskMode ->
                                            "ask"

                                        GoalMode ->
                                            "goal"
                                    )
                              )
                            ]
                        )

                _ ->
                    Cmd.none
            )

        Toggled ->
            let
                newest =
                    List.foldl (\known top -> max top known.seq) 0 (Notices.settled model.notices)

                settings =
                    model.settings

                opened =
                    ( { model | panel = PanelOpen settings.seen, settings = { settings | seen = max settings.seen newest }, calls = model.calls + 1 }
                    , if newest > settings.seen then
                        send (assisting "mark_read" model.calls [ ( "viewer", Encode.string model.viewer ), ( "seq", Encode.int newest ) ])

                      else
                        Cmd.none
                    )
            in
            case model.panel of
                PanelOpen _ ->
                    ( { model | panel = PanelShut }, Cmd.none )

                PanelShut ->
                    opened

                ThreadsShown ->
                    opened

                NoticesTuning ->
                    opened

        NoticesRead ->
            ( { model | panel = PanelOpen model.settings.seen }, Cmd.none )

        NoticesClosed ->
            ( { model | panel = PanelShut }, Cmd.none )

        NoticesKept ->
            ( model, Cmd.none )

        NoticesTuned ->
            ( { model | panel = NoticesTuning }, Cmd.none )

        NoticesHushed choice ->
            List.foldl
                (\kind ( before, commands ) ->
                    Tuple.mapSecond (\command -> Cmd.batch [ commands, command ]) (update (Preferred kind choice) before)
                )
                ( model, Cmd.none )
                [ Protocol.AboutQuestion, Protocol.AboutConsent, Protocol.AboutDiff, Protocol.AboutConflict, Protocol.AboutFinish, Protocol.AboutFailure, Protocol.AboutGoalEnd, Protocol.AboutAnswer ]

        NoticeOpened opened ->
            reached opened.target model

        Clicked target ->
            reached target model

        ProjectShareUnavailable ->
            ( notice Caution "TeaIDE could not open Share for the chat’s project." model, Cmd.none )

        Heard Phone.Offline ->
            ( model, browser (Phone.connect Phone.CheckAgain) )

        Clouded told ->
            ( { model | cloud = Cloud.hear told model.cloud }, Cmd.none )

        FromCloud message ->
            let
                ( next, order ) =
                    Cloud.update message model.cloud
            in
            ( { model | cloud = next }, Maybe.withDefault Cmd.none (Maybe.map browser order) )

        Heard (Phone.PairLink code) ->
            case model.session of
                Phone.Unpaired _ ->
                    ( model, browser (Encode.object [ ( "action", Encode.string "offer-pair" ), ( "code", Encode.string code ) ]) )

                _ ->
                    ( model, Cmd.none )

        Heard (Phone.Standing session) ->
            let
                viewer =
                    Phone.viewer session model.viewer
            in
            ( { model | session = session, viewer = viewer }
            , case session of
                Phone.Paired _ ->
                    browser (Phone.connect Phone.CredentialAccepted)

                _ ->
                    Cmd.none
            )

        Heard (Phone.PairRefused problem) ->
            case model.session of
                Phone.Unpaired form ->
                    ( { model | session = Phone.Unpaired (Phone.refused problem form) }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        Heard (Phone.Pushed pushing subscription) ->
            case model.session of
                Phone.Paired paired ->
                    ( { model | session = Phone.Paired { paired | pushing = pushing } }
                    , Maybe.withDefault Cmd.none (Maybe.map (\value -> send (PushSubscribe { subscription = value })) subscription)
                    )

                _ ->
                    ( model, Cmd.none )

        Heard (Phone.Screened screen) ->
            ( { model | screen = screen }, Cmd.none )

        FromPhone message ->
            case model.session of
                Phone.Unpaired form ->
                    let
                        ( next, order ) =
                            Phone.update message form
                    in
                    ( { model | session = Phone.Unpaired next }, Maybe.withDefault Cmd.none (Maybe.map browser order) )

                _ ->
                    ( model, Cmd.none )

        OpenPhones ->
            ( { model | overlay = Phones Devices.Listing }, Cmd.none )

        Pair replaces ->
            ( { model | overlay = Phones Devices.Asking }, send (DevicePair { replaces = replaces }) )

        Revoke device ->
            ( model, send (DeviceRevoke { device = device }) )

        TestPush device ->
            ( model, send (PushTest { device = device }) )

        PushLater ->
            ( { model | pushAsked = PushPutOff }, Cmd.none )

        PushOn ->
            ( { model | pushAsked = PushPutOff }, browser (Encode.object [ ( "action", Encode.string "push-on" ) ]) )

        Sent ->
            ( model, browser (Encode.object [ ( "action", Encode.string "command" ), ( "selector", Encode.string "#portal x-editor" ), ( "name", Encode.string "save" ) ]) )

        Allowing ->
            ( model, browser (Encode.object [ ( "action", Encode.string "permission" ) ]) )

        Permitted permission ->
            ( { model | permission = permission }, Cmd.none )

        Attended attention ->
            ( { model | attention = attention }, Cmd.none )

        Preferred kind choice ->
            let
                settings =
                    model.settings
            in
            ( { model
                | settings =
                    { settings
                        | muted =
                            case choice of
                                NotifyOff ->
                                    kind :: List.filter (\muted -> muted /= kind) settings.muted

                                NotifyOn ->
                                    List.filter (\muted -> muted /= kind) settings.muted
                    }
                , calls = model.calls + 1
              }
            , send
                (assisting "notify"
                    model.calls
                    [ ( "viewer", Encode.string model.viewer )
                    , ( "kind", Encode.string (Notices.kindWord kind) )
                    , ( "choice"
                      , Encode.string
                            (case choice of
                                NotifyOn ->
                                    "on"

                                NotifyOff ->
                                    "off"
                            )
                      )
                    ]
                )
            )

        Selected item ->
            ( { model | overlay = Prompting { items = [ item ], text = "" }, focusing = Just { id = "selection-prompt", frames = 6 } }, Cmd.none )

        Prompted text ->
            case model.overlay of
                Prompting prompting ->
                    ( { model | overlay = Prompting { prompting | text = text } }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        PromptDropped index ->
            case model.overlay of
                Prompting prompting ->
                    ( { model | overlay = Prompting { prompting | items = List.take index prompting.items ++ List.drop (index + 1) prompting.items } }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        PromptedAsk ->
            case model.overlay of
                Prompting prompting ->
                    if String.isEmpty (String.trim prompting.text) then
                        ( notice Caution "Write what to ask about the selection first." model, Cmd.none )

                    else
                        ( { model | overlay = Conversing (Conversation.Starting (String.trim prompting.text)), thread = Nothing }
                        , feed (ConversationAsk { question = String.trim prompting.text, context = Encode.list Composer.encode prompting.items })
                        )

                _ ->
                    ( model, Cmd.none )

        PromptedGoal ->
            case model.overlay of
                Prompting prompting ->
                    if String.isEmpty (String.trim prompting.text) then
                        ( notice Caution "Write what the agents should do with the selection first." model, Cmd.none )

                    else
                        ( { model | overlay = Bare, calls = model.calls + 1 }
                        , send
                            (ToolCall
                                { call = "compose:" ++ String.fromInt model.calls
                                , integration = "agents"
                                , tool = "start_goal"
                                , arguments = Encode.object [ ( "text", Encode.string (String.trim prompting.text) ), ( "context", Encode.list Composer.encode prompting.items ) ]
                                }
                            )
                        )

                _ ->
                    ( model, Cmd.none )

        Cited citation ->
            Maybe.withDefault (update (OpenFile citation.path citation.line Nothing) { model | overlay = Bare })
                (Maybe.map (\thread -> update (FromThreads (Threads.Opened thread)) model) (Conversation.sharedThread citation))

        Pursued thread ->
            let
                asked =
                    List.head
                        (List.filterMap
                            (\turn ->
                                case turn.body of
                                    Conversation.Said said ->
                                        Just said.text

                                    _ ->
                                        Nothing
                            )
                            thread.turns
                        )
            in
            ( { model
                | overlay = Bare
                , draft = Maybe.withDefault thread.title asked
                , composer = Composer.withItem (Composer.Thread { id = thread.id, title = thread.title }) (Composer.setMode GoalMode model.composer)
              }
            , Cmd.none
            )

        FollowUpDrafted text ->
            case model.overlay of
                Conversing (Conversation.Talking talking) ->
                    ( { model | overlay = Conversing (Conversation.Talking { talking | draft = text }) }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        FollowedUp ->
            case model.overlay of
                Conversing (Conversation.Talking talking) ->
                    if String.isEmpty (String.trim talking.draft) then
                        ( notice Caution "Write the follow-up first." model, Cmd.none )

                    else
                        ( { model | overlay = Conversing (Conversation.Talking { talking | draft = "" }) }
                        , feed (ConversationReply { conversation = ConversationId talking.id, text = String.trim talking.draft, context = Encode.list identity [] })
                        )

                _ ->
                    ( model, Cmd.none )

        ForkedAt turn ->
            case model.overlay of
                Conversing (Conversation.Talking talking) ->
                    ( { model | overlay = Conversing (Conversation.Starting "Forking the thread"), thread = Nothing }
                    , feed (ConversationFork { conversation = ConversationId talking.id, turn = turn })
                    )

                _ ->
                    ( model, Cmd.none )

        FromThreads (Threads.Opened id) ->
            ( { model | panel = PanelShut, overlay = Conversing (Conversation.Talking { id = id, draft = "" }), thread = Nothing }, Cmd.none )

        FromThreads (Threads.Searched query) ->
            let
                panel =
                    model.threads
            in
            ( { model | threads = { panel | query = query } }, Cmd.none )

        FromThreads (Threads.Located worktree) ->
            let
                panel =
                    model.threads
            in
            ( { model | threads = { panel | worktree = worktree } }, Cmd.none )

        FromThreads (Threads.Listed listing) ->
            let
                panel =
                    model.threads
            in
            ( { model | threads = { panel | listing = listing } }, Cmd.none )

        FromThreads (Threads.Acted row action) ->
            let
                set setting =
                    ( model, feed (ConversationSet { conversation = ConversationId row.id, setting = setting }) )
            in
            case action of
                Threads.Rename ->
                    ( { model | overlay = Renaming { id = row.id, title = row.title }, focusing = Just { id = "thread-title", frames = 6 } }, Cmd.none )

                Threads.Delete ->
                    ( { model | overlay = Deleting row }, Cmd.none )

                Threads.Export ->
                    ( { model | calls = model.calls + 1 }
                    , send (ToolCall { call = "threads:export:" ++ String.fromInt model.calls, integration = "agents", tool = "export", arguments = Encode.object [ ( "thread", Encode.string row.id ) ] })
                    )

                Threads.Pin ->
                    set SetPinned

                Threads.Unpin ->
                    set SetUnpinned

                Threads.Archive ->
                    set SetArchived

                Threads.Restore ->
                    set SetRestored

                Threads.Share ->
                    set SetShared

                Threads.Unshare ->
                    set SetPrivate

        RenameDrafted text ->
            case model.overlay of
                Renaming renaming ->
                    ( { model | overlay = Renaming { renaming | title = text } }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        Renamed ->
            case model.overlay of
                Renaming renaming ->
                    ( { model | overlay = Bare }, feed (ConversationSet { conversation = ConversationId renaming.id, setting = SetTitle { title = renaming.title } }) )

                _ ->
                    ( model, Cmd.none )

        DeleteConfirmed row ->
            ( { model | overlay = Bare }, feed (ConversationSet { conversation = ConversationId row.id, setting = SetDeleted }) )

        Raised raise ->
            case model.overlay of
                Raising raising ->
                    ( { model | overlay = Raising { raising | raise = raise } }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        Halted (HaltGoal halt) ->
            ( { model | overlay = Bare, draft = Maybe.withDefault model.draft (Maybe.map (\_ -> "") (stopWord model.draft)) }, send (GoalStop { goal = halt.goal }) )

        Halted (HaltAgent halt) ->
            ( { model | overlay = Bare }, send (AgentStop { agent = halt.agent }) )

        Offered StartNew ->
            case model.offer of
                Just offer ->
                    Tuple.mapSecond (\picking -> Cmd.batch [ picking, send (InputSubmit { text = offer.text }) ]) (rearranged "" [ Arrange.Picked "IdeAgents/goal" "" ] { model | offer = Nothing })

                Nothing ->
                    ( model, Cmd.none )

        Offered KeepHere ->
            case model.offer of
                Just offer ->
                    ( { model | offer = Nothing, following = Just offer.text, calls = model.calls + 1 }
                    , send (sessionCall "send" model.calls [ ( "goal", Encode.string offer.goal ), ( "text", Encode.string offer.text ), ( "keep", Encode.string "here" ) ])
                    )

                Nothing ->
                    ( model, Cmd.none )

        Rewound goal ->
            ( { model | overlay = Bare, calls = model.calls + 1 }, send (sessionCall "rewind" model.calls [ ( "goal", Encode.string goal ) ]) )

        Tuned tune ->
            case model.tuning of
                Untuned ->
                    ( model, Cmd.none )

                Tuning tuning ->
                    let
                        setting fields =
                            ( { model | calls = model.calls + 1 }, send (sessionCall "set" model.calls (( "goal", Encode.string tuning.goal ) :: fields)) )

                        strings items =
                            Encode.list Encode.string items

                        knobs =
                            Maybe.withDefault { model = "", budget = 0, allow = [], tools = [], place = "personal", models = [], undo = Nothing } tuning.knobs
                    in
                    case tune of
                        UseModel name ->
                            setting [ ( "model", Encode.string name ) ]

                        TypeBudget text ->
                            ( { model | tuning = Tuning { tuning | budget = text } }, Cmd.none )

                        KeepBudget ->
                            Maybe.withDefault ( model, Cmd.none )
                                (Maybe.map (\budget -> setting [ ( "budget", Encode.int budget ) ])
                                    (Maybe.andThen
                                        (\budget ->
                                            if budget == knobs.budget then
                                                Nothing

                                            else
                                                Just budget
                                        )
                                        (raisedTo { spent = 0, budget = 0 } (Typed tuning.budget))
                                    )
                                )

                        RunFreely commands tools ->
                            setting
                                [ ( "allow", strings (knobs.allow ++ List.filter (\command -> not (List.member command knobs.allow)) commands) )
                                , ( "tools", strings (knobs.tools ++ List.filter (\tool -> not (List.member tool knobs.tools)) tools) )
                                ]

                        AskFirst commands tools ->
                            setting
                                [ ( "allow", strings (List.filter (\command -> not (List.member command commands)) knobs.allow) )
                                , ( "tools", strings (List.filter (\tool -> not (List.member tool tools)) knobs.tools) )
                                ]

                        LandIn place ->
                            setting [ ( "place", Encode.string place ) ]

                        UndoSetting ->
                            ( { model | calls = model.calls + 1 }, send (sessionCall "undo_setting" model.calls [ ( "goal", Encode.string tuning.goal ) ]) )

                        CloseTuning ->
                            ( { model | tuning = Untuned }, Cmd.none )

        RaiseConfirmed ->
            case model.overlay of
                Raising raising ->
                    Maybe.withDefault ( model, Cmd.none )
                        (Maybe.map (\budget -> ( { model | overlay = Bare }, send (GoalContinue { goal = raising.goal, budget = budget }) )) (raisedTo raising raising.raise))

                _ ->
                    ( model, Cmd.none )

        Pinned pinning ->
            let
                ( pins, command ) =
                    Pin.update pinning model.pins
            in
            ( { model | pins = pins }, Maybe.withDefault Cmd.none (Maybe.map send command) )

        OpenQueue position ->
            ( { model | overlay = Reviewing position, note = "", queueFilter = External.Everything, focusing = Maybe.withDefault model.focusing (Maybe.map (\_ -> Just { id = "hs-sheet", frames = 6 }) (homeShown model)) }, Cmd.none )

        FilterQueue filter ->
            ( { model | overlay = Reviewing 0, note = "", queueFilter = filter }, Cmd.none )

        AcceptPull pull ->
            ( { model | ruledPull = Just pull }, send (PullRule { pull = pull, ruling = Protocol.ApprovePull }) )

        GithubTyped token ->
            ( { model | githubToken = token }, Cmd.none )

        ConnectGithub ->
            ( { model | githubToken = "" }, send (GithubConnect { token = model.githubToken }) )

        ReviewPull key ->
            update (Acted (Widget.OpenRef (Widget.ReviewRef key))) { model | overlay = Bare }

        AskPull pull ->
            if String.isEmpty (String.trim model.note) then
                ( notice Caution "To ask for changes, write the author a note first: it goes to GitHub as the review." model, focusNote )

            else
                ( { model | note = "", ruledPull = Just pull }, send (PullRule { pull = pull, ruling = Protocol.AskChanges { note = String.trim model.note } }) )

        CloseQueue ->
            ( { model | overlay = Bare }, Cmd.none )

        Browse delta ->
            ( browse delta model, Cmd.none )

        Accept diff ->
            ( model, send (DiffAccept { diff = diff }) )

        Reject diff ->
            ( model, send (DiffReject { diff = diff }) )

        Rearranged layout changes ->
            rearranged layout changes model

        SaveLayout ->
                    ( model
                    , Maybe.withDefault Cmd.none
                        (Maybe.map
                            (\current ->
                                send
                                    (LayoutSave
                                        { pack = "home"
                                        , name = current.name
                                        , frame = Chrome.saved current model.arranged
                                        }
                                    )
                            )
                            (sceneOf model)
                        )
                    )

        Resplit key text told ->
            let
                sizes =
                    List.filterMap
                        (\pair ->
                            case String.split "=" pair of
                                [ pane, size ] ->
                                    Maybe.map (\pixels -> ( pane, pixels )) (String.toInt size)

                                _ ->
                                    Nothing
                        )
                        (String.split "," text)

                ( kept, commands ) =
                    rearranged "" [ Arrange.Resized key sizes ] model
            in
            Maybe.withDefault ( kept, commands )
                (Maybe.map (\message -> Tuple.mapSecond (\more -> Cmd.batch [ commands, more ]) (update message kept)) told)

        Acted act ->
            acted act model

        Ruled decision ->
            case decision of
                Widget.Accept diff ->
                    update (Accept (Protocol.DiffId diff)) model

                Widget.Sign diff ->
                    update (Accept (Protocol.DiffId diff)) model

                Widget.Reject diff ->
                    update (Reject (Protocol.DiffId diff)) model

                Widget.Return diff ->
                    update
                        (OpenQueue
                            (Maybe.withDefault 0
                                (List.head
                                    (List.filterMap
                                        (\( index, pending ) ->
                                            case pending of
                                                Board.Review found ->
                                                    if Protocol.diffIdToString found.id == diff then
                                                        Just index

                                                    else
                                                        Nothing

                                                _ ->
                                                    Nothing
                                        )
                                        (List.indexedMap Tuple.pair (Board.queue model.board))
                                    )
                                )
                            )
                        )
                        model

                Widget.Answer decision choice ->
                    update (Answer (Protocol.DecisionId decision) choice) model

                Widget.Allow consent ->
                    update (Consent (Protocol.ConsentId consent) Once) model

                Widget.Deny consent ->
                    update (Consent (Protocol.ConsentId consent) Deny) model

                Widget.KeepBranch diff ->
                    update (Resolve (Protocol.DiffId diff) Protocol.Ours) model

                Widget.TakeChange diff ->
                    update (Resolve (Protocol.DiffId diff) Protocol.Theirs) model

                Widget.AcceptPull pull ->
                    update (AcceptPull (Protocol.PullId pull)) model

                Widget.StopGoal goal ->
                    ( Maybe.withDefault model (Maybe.map (\halt -> { model | overlay = Halting halt }) (runningGoal model.board goal)), Cmd.none )

                Widget.StopAgent agent ->
                    ( Maybe.withDefault model (Maybe.map (\halt -> { model | overlay = Halting halt }) (runningAgent model.board agent)), Cmd.none )

                Widget.Retry agent ->
                    ( notice News "The agent tries its turn again: what it did is replayed, and the call it waited on is made anew." model
                    , send (AgentRetry { agent = Protocol.AgentId agent })
                    )

                Widget.Rewind goal ->
                    ( Maybe.withDefault model
                        (Maybe.map (\found -> { model | overlay = Rewinding { goal = goal, text = Maybe.withDefault found.text (List.head found.follows) } })
                            (List.head (List.filter (\found -> Protocol.goalIdToString found.id == goal) model.board.goals))
                        )
                    , Cmd.none
                    )

                Widget.HandOff agent ->
                    ( notice News "A new agent takes this work over, with what the first one was given and did." { model | calls = model.calls + 1 }
                    , send (sessionCall "hand_off" model.calls [ ( "agent", Encode.string agent ) ])
                    )

                Widget.TakeWheel goal ->
                    ( { model | calls = model.calls + 1 }, send (sessionCall "take_wheel" model.calls [ ( "goal", Encode.string goal ) ]) )

                Widget.HandWheel goal person name ->
                    ( { model | calls = model.calls + 1 }, send (sessionCall "hand_wheel" model.calls [ ( "goal", Encode.string goal ), ( "person", Encode.string person ), ( "name", Encode.string name ) ]) )

                Widget.LetIn interjection ->
                    ( { model | calls = model.calls + 1 }, send (sessionCall "let_in" model.calls [ ( "interjection", Encode.string interjection ) ]) )

                Widget.Instruct comment ->
                    ( { model | calls = model.calls + 1 }, send (sessionCall "instruct" model.calls [ ( "comment", Encode.string comment ) ]) )

                Widget.Tune goal ->
                    case model.tuning of
                        Tuning open ->
                            if open.goal == goal then
                                ( { model | tuning = Untuned }, Cmd.none )

                            else
                                ( { model | tuning = Tuning { goal = goal, knobs = Nothing, budget = "" }, calls = model.calls + 1 }, send (sessionCall "session" model.calls [ ( "goal", Encode.string goal ) ]) )

                        Untuned ->
                            ( { model | tuning = Tuning { goal = goal, knobs = Nothing, budget = "" }, calls = model.calls + 1 }, send (sessionCall "session" model.calls [ ( "goal", Encode.string goal ) ]) )

                Widget.Unarrange goal ->
                    ( { model | calls = model.calls + 1 }, send (sessionCall "undo_arrangement" model.calls [ ( "goal", Encode.string goal ) ]) )

                Widget.PlaceWidget name ->
                    acted (Widget.OpenRef (Widget.HostedRef name)) model

                Widget.ExportEvidence change ->
                    ( model, send (EvidenceExport { scope = Protocol.EvidenceChange { diff = Protocol.DiffId change } }) )

                Widget.RemoveWidget name ->
                    ( model, send (WidgetDrop { widget = Protocol.WidgetId name }) )

                Widget.PinWidget name ->
                    startEvent (Start.PinnedKey ("tab:doc:widget:" ++ name)) model

                Widget.Pin goal ->
                    ( { model | calls = model.calls + 1 }
                    , send
                        (sessionCall
                            (if List.member (Protocol.GoalId goal) model.board.pins then
                                "unpin_session"

                             else
                                "pin_session"
                            )
                            model.calls
                            [ ( "goal", Encode.string goal ) ]
                        )
                    )

                Widget.NewGoal ->
                    let
                        ( fresh, picking ) =
                            rearranged "" [ Arrange.Picked "IdeAgents/goal" "new" ] { model | offer = Nothing }
                    in
                    Tuple.mapSecond (\focusing -> Cmd.batch [ picking, focusing ]) (update FocusComposer fresh)

                Widget.Continue goal ->
                    ( Maybe.withDefault model
                        (Maybe.map (\spent -> { model | overlay = Raising { goal = spent.goal, spent = spent.spent, budget = spent.budget, raise = HalfAgain } })
                            (spentGoal (rulings model.board (nextOf model) model.tuning model.me) goal)
                        )
                    , Cmd.none
                    )

                Widget.ReturnPull pull ->
                    update
                        (OpenQueue
                            (Maybe.withDefault 0
                                (List.head
                                    (List.filterMap
                                        (\( index, pending ) ->
                                            if pendingKey pending == "pull:" ++ pull then
                                                Just index

                                            else
                                                Nothing
                                        )
                                        (List.indexedMap Tuple.pair (Board.queue model.board))
                                    )
                                )
                            )
                        )
                        model

        Return diff ->
            if String.isEmpty (String.trim model.note) then
                ( notice Caution "To return a diff, write the agent a note first." model, focusNote )

            else
                ( { model | note = "" }, send (DiffReturn { diff = diff, note = String.trim model.note }) )

        Answer decision choice ->
            let
                answered =
                    send (DecisionAnswer { decision = decision, choice = choice })
            in
            case leadsElsewhere model.board decision choice of
                Just (Protocol.MachineForm _) ->
                    Tuple.mapBoth (\shown -> { shown | focusing = Just { id = "hosts-target", frames = 30 } }) (\showing -> Cmd.batch [ answered, showing ])
                        (update (ShowMachine Hosts.ConnectForm) model)

                Nothing ->
                    ( model, answered )

        Consent consent grant ->
            let
                command =
                    ConsentAnswer
                        { consent = consent
                        , grant =
                            case grant of
                                Once ->
                                    "once"

                                Always ->
                                    "always"

                                Deny ->
                                    "deny"

                                GrantRevoked ->
                                    "revoked"
                        }
            in
            case model.overlay of
                ReviewingChat project known ->
                    ( { model | overlay = Bare }
                    , if consent == known then
                        ownersOnly model (send (Protocol.ChatRelay { project = project, command = Protocol.encodeCommand command }))

                      else
                        Cmd.none
                    )

                _ ->
                    ( model, send command )

        AcceptLayer proposal ->
            ( model, send (LayerAccept { proposal = proposal }) )

        DeclineLayer proposal ->
            ( model, send (LayerDecline { proposal = proposal }) )

        AnswerAccess access answer ->
            ( model, send (AccessAnswer { access = access, answer = answer, note = "" }) )

        AnswerOwed owed answer ->
            ( model, send (RoomOwnerAnswer { conversation = owed.conversation, agent = owed.agent, ask = owed.ask, answer = answer }) )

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
            case currentPull model of
                Just pull ->
                    update (AcceptPull pull) model

                Nothing ->
                    ( model
                    , Maybe.withDefault
                        (Maybe.withDefault (Maybe.withDefault Cmd.none (Maybe.map (\diff -> send (DiffAccept { diff = diff })) (currentDiff model)))
                            (Maybe.map (\proposal -> send (LayerAccept { proposal = proposal })) (currentProposal model))
                        )
                        (Maybe.map (\access -> send (AccessAnswer { access = access, answer = Protocol.AllowAccess, note = "" })) (currentAccess model))
                    )

        Pressing RejectCurrent ->
            ( model, Maybe.withDefault Cmd.none (Maybe.map (\diff -> send (DiffReject { diff = diff })) (currentDiff model)) )

        Pressing ReturnCurrent ->
            case currentPull model of
                Just _ ->
                    ( model, focusNote )

                Nothing ->
                    ( model
                    , Maybe.withDefault
                        (Maybe.withDefault (Maybe.withDefault Cmd.none (Maybe.map (\_ -> focusNote) (currentDiff model)))
                            (Maybe.map (\proposal -> send (LayerDecline { proposal = proposal })) (currentProposal model))
                        )
                        (Maybe.map (\access -> send (AccessAnswer { access = access, answer = Protocol.DenyAccess, note = "" })) (currentAccess model))
                    )

        Pressing Leave ->
            case model.overlay of
                Searching _ ->
                    ( { model | overlay = Bare }, browser (Encode.object [ ( "action", Encode.string "return-to-command-origin" ) ]) )

                Viewing portal ->
                    case ( portal.access, portal.edits ) of
                        ( Writable, Dirty ) ->
                            ( { model | overlay = Viewing { portal | edits = Warned } }, Cmd.none )

                        _ ->
                            ( { model | overlay = Bare }, Cmd.none )

                Bare ->
                    ( { model | panel = PanelShut }, Cmd.none )

                _ ->
                    ( { model | overlay = Bare }, Cmd.none )

        Pressing (Summon prefix) ->
            summoned prefix model

        Stepped way ->
            let
                step now visits =
                    case way of
                        Earlier ->
                            Visits.back now visits

                        Later ->
                            Visits.forward now visits
            in
            Maybe.withDefault ( model, Cmd.none )
                (Maybe.andThen
                    (\walk ->
                        case walk of
                            ThroughFiles ->
                                Maybe.andThen
                                    (\path ->
                                        Maybe.map
                                            (\( target, visits ) -> update (OpenFile target.path (Just target.line) Nothing) { model | fileVisits = visits })
                                            (step { path = path, line = Maybe.withDefault 1 (Code.cursorLine model.code) } model.fileVisits)
                                    )
                                    (Code.activePath model.code)

                            ThroughChats ->
                                Maybe.map
                                    (\( target, visits ) -> update (FromChats (Maybe.withDefault Chats.Back (Maybe.map Chats.Picked target))) { model | chatVisits = visits })
                                    (step (Chats.place model.chats) model.chatVisits)
                    )
                    (walkOf model)
                )

        Pressing ShowKeys ->
            case model.overlay of
                Mapping _ ->
                    ( { model | overlay = Bare }, Cmd.none )

                _ ->
                    ( { model | overlay = Mapping "", focusing = Just { id = "keymap-search", frames = 6 } }, Cmd.none )

        KeysSought query ->
            case model.overlay of
                Mapping _ ->
                    ( { model | overlay = Mapping query }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        Pressing (Bound bound) ->
            update bound model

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

        FromHome message ->
            homeDid (Home.update message) model

        FromFolder message ->
            Maybe.withDefault ( model, Cmd.none )
                (Maybe.map
                    (\sheet ->
                        case Folder.update message sheet of
                            ( Folder.Stays next, orders ) ->
                                ( { model | folder = Just next }, folderOrders orders )

                            ( Folder.Leaves, _ ) ->
                                ( { model | folder = Nothing }, focus "hs-ask-top" )

                            ( Folder.Hands, _ ) ->
                                update Submitted { model | folder = Nothing, composer = Composer.setMode GoalMode model.composer }
                    )
                    model.folder
                )

        HomeAged ->
            case ( deskTree model, model.homeWait ) of
                ( Just _, _ ) ->
                    ( { model | homeWait = HomeShown }, Cmd.none )

                ( Nothing, HomeShown ) ->
                    ( { model | homeWait = HomeAwaited 0 }, Cmd.none )

                ( Nothing, HomeAwaited seconds ) ->
                    ( { model | homeWait = HomeAwaited (seconds + 2) }, Cmd.none )

        HomeTick ->
            ( model, homeOrders Home.refresh )

        FirstRunTick ->
            ( model, Cmd.batch (List.map send FirstRun.refresh) )

        FromFirstRun message ->
            case message of
                FirstRun.UseSuggestion suggestion ->
                    ( { model
                        | draft = FirstRun.draftOf suggestion
                        , composer =
                            case suggestion.source of
                                FirstRun.Marker marker ->
                                    Composer.withItem (Composer.Lines { path = marker.path, first = marker.line, last = marker.line }) model.composer

                                FirstRun.Failing failing ->
                                    Maybe.withDefault model.composer (Maybe.map (\path -> Composer.withItem (Composer.File path) model.composer) failing.path)

                                FirstRun.Issue _ ->
                                    model.composer
                      }
                    , Cmd.none
                    )
                        |> Tuple.first
                        |> update FocusComposer

                FirstRun.SetUpModel from ->
                    setUpModel from model

                FirstRun.FoldExplanation ->
                    ( { model | firstRun = FirstRun.fold model.firstRun, focusing = Maybe.map (\from -> { id = from, frames = 6 }) (FirstRun.opener model.firstRun) }, Cmd.none )

                FirstRun.InitRepository ->
                    ( { model | firstRun = FirstRun.initializing model.firstRun }, send (ToolCall { call = "firstrun:init", integration = "node", tool = "init_repository", arguments = Encode.object [] }) )

                FirstRun.WriteGoal ->
                    update FocusComposer model

        PointSuggestion by ->
            ( { model | firstRun = FirstRun.point by model.firstRun }, Cmd.none )

        Unpointed ->
            ( { model | firstRun = FirstRun.unpoint model.firstRun }, Cmd.none )

        SetUpTheModel ->
                    Tuple.mapFirst (\next -> { next | focusing = Just { id = "fr-explain", frames = 30 } }) (acted (Widget.ShowView "agent") (Tuple.first (setUpModel "fr-set-up" model)))

        FocusComposer ->
                    acted (Widget.ShowView "agent") { model | focusing = Just { id = "pack-composer", frames = 30 } }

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
            let
                local =
                    model.local
            in
            ( { model | local = { local | folds = Dict.insert key fold local.folds } }, Cmd.none )

        Started address start ->
            let
                local =
                    model.local
            in
            ( { model | local = { local | played = Dict.insert address start local.played } }, Cmd.none )

        TypedInto widget path text ->
            let
                ( typing, sent ) =
                    Typing.typed widget path text model.typing

                local =
                    model.local
            in
            ( { model | typing = typing, local = { local | typed = Typing.texts typing } }, Cmd.batch (List.map (typedOut model) sent) )

        FormSent keys inner ->
            let
                ( typing, sent ) =
                    Typing.cleared keys model.typing

                local =
                    model.local

                ( done, command ) =
                    update inner { model | typing = typing, local = { local | typed = Typing.texts typing } }
            in
            ( done, Cmd.batch (List.map (typedOut model) sent ++ [ command ]) )

        TypingTicked ->
            let
                ( typing, sent ) =
                    Typing.ticked model.typing
            in
            ( { model | typing = typing }, Cmd.batch (List.map (typedOut model) sent) )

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
            let
                ( typing, sent ) =
                    Typing.pressed (Protocol.widgetIdToString widget) model.typing
            in
            ( { model | typing = typing }, Cmd.batch (List.map (typedOut model) sent ++ [ send (Protocol.WidgetEvent { widget = widget, version = paintedVersion model widget, path = Encode.list identity path, text = text }) ]) )

        PointedAt widget path pointer ->
            ( model, send (Protocol.WidgetPointer { widget = widget, version = paintedVersion model widget, path = Encode.list identity path, pointer = pointer }) )

        FromHosts sub ->
            hostsDid (Hosts.update sub model.hosts) model

        FromSsh sub ->
            sshDid (Ssh.update sub model.ssh) model

        SshAsked target ->
            let
                ( home, went ) =
                    startEvent Start.WentHome model

                ( next, asked ) =
                    sshDid (Ssh.opened target home.ssh) { home | focusing = Just { id = "ssh-host", frames = 10 } }
            in
            ( next, Cmd.batch [ went, asked ] )

        SshPolled ->
            ( model, Maybe.withDefault Cmd.none (Maybe.map (\order -> Tuple.second (sshDid ( model.ssh, [ order ] ) model)) (Ssh.polling model.ssh)) )

        ShowMachine showing ->
            let
                ( hosts, commands ) =
                    Hosts.shown showing model.hosts

                sent =
                    Cmd.batch (List.map send commands)
            in
            ( { model | code = Code.openDocument "projects" model.code, hosts = hosts }, sent )

        ShowStore showing ->
            storeShown (Store.opened showing model.store) model

        FromStore sub ->
            storeAnswered (Store.update sub model.store) model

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

        FromBoard (Agents.Opened opened) ->
            update
                (OpenQueue
                    (Maybe.withDefault 0
                        (List.head
                            (List.filterMap
                                (\( index, pending ) ->
                                    if pendingKey pending == pendingKey opened then
                                        Just index

                                    else
                                        Nothing
                                )
                                (List.indexedMap Tuple.pair (Board.queue model.board))
                            )
                        )
                    )
                )
                model

        FromBoard (Agents.Accepted diff) ->
            update (Accept diff) model

        FromBoard (Agents.Consented consent grant) ->
            update (Consent consent grant) model

        FromBoard (Agents.StoppedGoal goal) ->
            update (Ruled (Widget.StopGoal (Protocol.goalIdToString goal))) model

        FromBoard (Agents.RaisedGoal goal) ->
            update (Ruled (Widget.Continue (Protocol.goalIdToString goal))) model

        FromBoard (Agents.StoppedAgent agent) ->
            update (Ruled (Widget.StopAgent (Protocol.agentIdToString agent))) model

        FromBoard (Agents.RetriedAgent agent) ->
            update (Ruled (Widget.Retry (Protocol.agentIdToString agent))) model

        Dismissed number ->
            ( { model | toasts = List.filter (\toast -> toast.number /= number) model.toasts }, Cmd.none )

        Hushed key ->
            ( { model | hushed = key :: model.hushed }, Cmd.none )

        AsideSeen seq ->
            rearranged "" [ Arrange.Picked "set-aside" (String.fromInt seq) ] model

        AsideOpened aside ->
            let
                ( seen, saying ) =
                    update (AsideSeen aside.seq) model

                ( shown, opening ) =
                    acted
                        (Widget.OpenRef
                            (Widget.FileRef
                                (Maybe.withDefault aside.file
                                    (Maybe.map (\inside -> ".teaide/" ++ String.join "/.teaide/" inside)
                                        (List.tail (String.split "/.teaide/" aside.file))
                                    )
                                )
                            )
                        )
                        seen
            in
            ( shown, Cmd.batch [ saying, opening ] )

composerKeys : List Composer.Diagnosis -> Composer.Composer -> Decode.Decoder ( Msg, Bool )
composerKeys diagnoses composer =
    Decode.map2 Tuple.pair (Decode.field "key" Decode.string) (Decode.oneOf [ Decode.field "shiftKey" Decode.bool, Decode.succeed False ])
        |> Decode.andThen
            (\( key, shift ) ->
                case ( ( key, shift ), Composer.chosen diagnoses composer, Composer.mentioning composer ) of
                    ( ( "Enter", _ ), Just item, _ ) ->
                        Decode.succeed ( Composed (Composer.Picked item), True )

                    ( ( "Tab", _ ), Just item, _ ) ->
                        Decode.succeed ( Composed (Composer.Picked item), True )

                    ( ( "ArrowDown", _ ), _, Just _ ) ->
                        Decode.succeed ( Composed (Composer.Moved 1), True )

                    ( ( "ArrowUp", _ ), _, Just _ ) ->
                        Decode.succeed ( Composed (Composer.Moved -1), True )

                    ( ( "Escape", _ ), _, Just _ ) ->
                        Decode.succeed ( Composed Composer.Dismissed, True )

                    ( ( "Enter", False ), Nothing, _ ) ->
                        Decode.succeed ( Submitted, True )

                    _ ->
                        Decode.fail key
            )


pendingDiffs : Model -> List String
pendingDiffs model =
    List.filterMap
        (\pending ->
            case pending of
                Review diff ->
                    Just (Protocol.diffIdToString diff.id)

                _ ->
                    Nothing
        )
        (Board.queue model.board)


startNow : Model -> Maybe { layout : Chrome.Layout, desktop : Chrome.Desktop Msg }
startNow model =
    Maybe.andThen
        (\desktop -> Maybe.map (\layout -> { layout = layout, desktop = desktop }) (Chrome.scene (layoutName model) desktop))
        (desktopOf model)


ownersOnly : Model -> Cmd Msg -> Cmd Msg
ownersOnly model asked =
    case model.admission of
        Invited _ _ ->
            Cmd.none

        _ ->
            asked


startEvent : Start.Event -> Model -> ( Model, Cmd Msg )
startEvent event model =
    (\( moved, commands ) ->
        case ( model.admission, moved.start.showing ) of
            ( Invited _ AtTheDoor, _ ) ->
                ( moved, commands )

            ( Invited _ _, Start.Showing "view:threads" ) ->
                ( moved, commands )

            ( Invited _ _, Start.Showing "view:browser" ) ->
                ( moved, commands )

            ( Invited _ _, _ ) ->
                ( model, Cmd.none )

            ( Seated, _ ) ->
                ( moved, commands )

            ( Lapsed _, _ ) ->
                ( moved, commands )
    )
    <|
    Maybe.withDefault ( model, Cmd.none )
        (Maybe.map
            (\now ->
                let
                    session =
                        model.start

                    with changed =
                        { model
                            | start = changed
                            , modelLink =
                                case changed.showing of
                                    Start.Home ->
                                        Nothing

                                    Start.Showing _ ->
                                        model.modelLink
                        }

                    calm =
                        { session | switching = Start.Resting, extra = Nothing }

                    declared =
                        List.concatMap (Springboard.tiles >> List.map .key) now.layout.pages

                    edits =
                        Maybe.withDefault { hidden = [], added = [] } (Arrange.homed now.layout.name model.arranged)

                    homed changes changed =
                        rearranged now.layout.name [ Arrange.Homed changes ] (with changed)

                    focusing surface =
                        browser (Encode.object [ ( "action", Encode.string "focus-surface" ), ( "surface", Encode.string surface ) ])

                    shownAs key surface =
                        let
                            next =
                                with { calm | showing = Start.Showing key, recent = key :: List.filter (\other -> other /= key) session.recent }

                            linked =
                                case session.showing of
                                    Start.Showing "view:threads" ->
                                        Maybe.map (\chat -> { app = key, chat = chat }) (Chats.selectedChat model.chats)

                                    Start.Showing previous ->
                                        if previous == key then model.modelLink else Nothing

                                    Start.Home ->
                                        Nothing
                        in
                        ( { next | modelLink = linked }, focusing surface )

                    opened key =
                        if String.startsWith "command:" key then
                            Maybe.withDefault ( with calm, Cmd.none )
                                (Maybe.map (\command -> update command.run (with calm)) (List.head (List.filter (\command -> "command:" ++ command.id == key) now.desktop.commands)))

                        else if String.startsWith "thread:" key then
                            let
                                id =
                                    String.dropLeft 7 key

                                seen =
                                    { calm | seen = List.map (\( known, turns ) -> if known == id then ( known, Maybe.withDefault turns (Maybe.map .turns (List.head (List.filter (\row -> row.id == id) model.threads.rows))) ) else ( known, turns )) session.seen }
                            in
                            update (FromThreads (Threads.Opened id))
                                (with { seen | showing = Start.Showing "view:threads", recent = "view:threads" :: List.filter (\other -> other /= "view:threads") session.recent })

                        else if String.startsWith "agent:" key then
                            update (ChatOpened (String.dropLeft 6 key)) (with calm)

                        else if String.startsWith "integration:" key then
                            let
                                ( shown, focus ) =
                                    shownAs key "view:integrations"

                                ( chosen, choosing ) =
                                    rearranged "" [ Arrange.Picked "IdeIntegrations/integration" (String.dropLeft 12 key) ] shown
                            in
                            ( chosen, Cmd.batch [ focus, choosing ] )

                        else if String.startsWith "view:" key then
                            case Chrome.opening (String.dropLeft 5 key) now.desktop of
                                Just ref ->
                                    Maybe.withDefault ( with calm, Cmd.none ) (Maybe.map opened (Start.documentKey ref))

                                Nothing ->
                                    shownAs key key

                        else
                            case Start.reference key of
                                Just ref ->
                                    let
                                        ( shown, focus ) =
                                            shownAs key key

                                        ( done, doing ) =
                                            acted (Widget.OpenRef ref) shown
                                    in
                                    ( { done | start = shown.start }, Cmd.batch [ focus, doing ] )

                                Nothing ->
                                    ( with calm, Cmd.none )

                    recentAt at =
                        if at == 0 then
                            Nothing

                        else
                            List.head (List.drop (at - 1) session.recent)

                    pinned key =
                        homed
                            { hidden = List.filter (\other -> other /= key) edits.hidden
                            , added =
                                if List.member key declared || List.any (\tile -> tile.key == key) edits.added then
                                    edits.added

                                else
                                    edits.added
                                        ++ [ { key = key
                                             , size =
                                                if String.startsWith "agent:" key then
                                                    Mosaic.Wide

                                                else
                                                    Mosaic.Small
                                             }
                                           ]
                            }

                    unpinned key =
                        homed { hidden = key :: List.filter (\other -> other /= key) edits.hidden, added = List.filter (\tile -> tile.key /= key) edits.added }
                in
                case event of
                    Start.Opened key ->
                        opened key

                    Start.WentBackWorkspace ->
                        ( { model | chats = Chats.returned model.chats }, focus "ch-say" )

                    Start.WentBackFromEditor ->
                        ( { model | chats = Chats.shut model.chats }, focus "ch-say" )

                    Start.WentBackToChat ->
                        case ( session.showing, model.modelLink ) of
                            ( Start.Showing key, Just link ) ->
                                if link.app == key then
                                    let
                                        ( next, showing ) =
                                            opened "view:threads"

                                        ( selected, loading ) =
                                            update (FromChats (Chats.Picked (Chats.chatOf link.chat.session next.chats))) next
                                    in
                                    ( selected, Cmd.batch [ showing, loading ] )

                                else
                                    ( model, Cmd.none )

                            _ ->
                                ( model, Cmd.none )

                    Start.Search ->
                        summoned "" (with calm)

                    Start.WentHome ->
                        let
                            home =
                                with { calm | showing = Start.Home }
                        in
                        ( { home | chats = Chats.shut home.chats }, ownersOnly model (send (Protocol.ModelSettings { session = Nothing })) )

                    Start.Switched by ->
                        let
                            count =
                                List.length session.recent + 1
                        in
                        case session.switching of
                            Start.Resting ->
                                ( with { session | switching = Start.Switching (modBy count (if by > 0 then 1 else count - 1)) }, Cmd.none )

                            Start.Switching at ->
                                ( with { session | switching = Start.Switching (modBy count (at + by)) }, Cmd.none )

                    Start.SwitchedTo key ->
                        if key == "start" then
                            ( with { calm | showing = Start.Home }, Cmd.none )

                        else
                            opened key

                    Start.IndicatorTapped ->
                        startEvent
                            (case session.switching of
                                Start.Switching _ ->
                                    Start.SwitchEnded

                                Start.Resting ->
                                    Start.WentHome
                            )
                            model

                    Start.SwitchEnded ->
                        case session.switching of
                            Start.Switching at ->
                                Maybe.withDefault ( with { calm | showing = Start.Home }, Cmd.none ) (Maybe.map opened (recentAt (modBy (List.length session.recent + 1) at)))

                            Start.Resting ->
                                ( model, Cmd.none )

                    Start.UnpinnedKey key ->
                        unpinned key session

                    Start.PinnedKey key ->
                        pinned key session

                    Start.Paged index ->
                        ( with { session | page = max 0 index, tray = Start.Folded }, Cmd.none )

                    Start.Prompted text ->
                        update (Drafted text) model

                    Start.Prompting ->
                        case ( FolderFacts.asked model.draft, Asked.connecting (Ssh.known model.ssh ++ List.map .called model.hosts.known) model.draft ) of
                            ( Just path, _ ) ->
                                let
                                    ( sheet, orders ) =
                                        Folder.opened (Home.known model.home) path
                                in
                                ( { model | folder = Just sheet }, folderOrders orders )

                            ( Nothing, Just target ) ->
                                sshDid (Ssh.opened target model.ssh) { model | focusing = Just { id = "ssh-host", frames = 10 } }

                            ( Nothing, Nothing ) ->
                                update Submitted { model | composer = Composer.setMode GoalMode model.composer }

                    Start.Answered decision option ->
                        update (Answer (Protocol.DecisionId decision) option) model

                    Start.Edited editing ->
                        ( with { calm | editing = editing }, Cmd.none )

                    Start.Looked look ->
                        ( { model | look = look }, browser (Look.order look) )

                    Start.Islanded fold ->
                        ( with { session | island = fold }, Cmd.none )

                    Start.Trayed fold ->
                        ( with { session | tray = fold }, Cmd.none )

                    Start.Barred opened ->
                        ( with { session | extra = opened }, Cmd.none )

                    Start.Accounted fold ->
                        ( with { session | account = fold }, Cmd.none )

                    Start.Shared (Start.Sharing Start.PeopleTab) ->
                        case ( session.showing, model.admission, Chats.route model.chats ) of
                            ( Start.Showing "view:threads", Seated, Chats.InProject project ) ->
                                case ( model.session, Chats.shownKey model.chats, Chats.remoteFolder model.chats project ) of
                                    ( Phone.Linked, Just chat, Just folder ) ->
                                        let
                                            call = "chats:share:" ++ Encode.encode 0 (Encode.list Encode.string [ project, chat ])
                                        in
                                        ( { model | shareOpening = Just { call = call, chat = chat, project = project } }
                                        , send (Protocol.ToolCall { call = call, integration = "node", tool = "open", arguments = Encode.object [ ( "folder", Encode.string folder ) ] })
                                        )

                                    ( Phone.Linked, _, _ ) ->
                                        ( notice Caution "TeaIDE could not find the chat’s project for sharing." model, Cmd.none )

                                    _ ->
                                        ( notice Caution "Open this chat on the host computer to share it." model, Cmd.none )

                            _ ->
                                ( with { session | share = Start.Sharing Start.PeopleTab }
                                , case model.admission of
                                    Invited _ _ ->
                                        Maybe.withDefault Cmd.none (Maybe.map (send << Chats.routed model.chats) (Chats.offersAsked model.chats))

                                    _ ->
                                        Cmd.none
                                )

                    Start.Shared Start.Unshared ->
                        ( with { session | share = Start.Unshared }, browser (Encode.object [ ( "action", Encode.string "close-project-share" ) ]) )

                    Start.Shared sharing ->
                        ( with { session | share = sharing }
                        , case ( sharing, model.admission ) of
                            ( Start.Sharing (Start.AgentsTab _), _ ) ->
                                Maybe.withDefault Cmd.none (Maybe.map (send << Chats.routed model.chats) (Chats.offersAsked model.chats))

                            _ ->
                                Cmd.none
                        )

                    Start.Gathered gathering ->
                        ( with { session | here = gathering }, Cmd.none )
            )
            (startNow model)
        )


homeShown : Model -> Maybe Start.Showing
homeShown model =
    Maybe.map (\_ -> model.start.showing) (sceneOf model)


layoutName : Model -> String
layoutName model =
    Maybe.withDefault model.askedLayout (Arrange.picked "" "layout" model.arranged)


rearranged : String -> List Arrange.Change -> Model -> ( Model, Cmd Msg )
rearranged layout changes model =
    let
        ( shared, own ) =
            List.partition
                (\change ->
                    case change of
                        Arrange.Toggled "code" _ ->
                            True

                        _ ->
                            False
                )
                changes

        applied sheet each ( done, commands ) =
            if List.isEmpty each then
                ( done, commands )

            else
                ( { done | arranged = List.foldl (Arrange.apply sheet) done.arranged each }
                , send (Arrange.commit { device = model.viewer, form = model.form, layout = sheet } each) :: commands
                )
    in
    Tuple.mapSecond Cmd.batch (applied layout own (applied "" shared ( model, [] )))


rulings : Board -> Aim.Next -> Tuning -> Maybe { a | person : String, role : Protocol.TeamRole } -> Rulings
rulings board next tuning me =
    let
        firstOpen found =
            List.head (Dict.keys (Dict.filter (\_ each -> each.resolution == Board.Open) found))
    in
    { lead =
        List.foldr (\( leads, key ) fallback -> Maybe.withDefault fallback (Maybe.map leads key))
            GoalLeads
            [ ( QuestionLeads, firstOpen board.decisions ), ( DiffLeads, firstOpen board.diffs ), ( ConsentLeads, firstOpen board.consents ), ( ConflictLeads, firstOpen board.conflicts ), ( PullLeads, firstOpen board.pulls ) ]
    , diffs = board.diffs, decisions = board.decisions, consents = board.consents, conflicts = board.conflicts, pulls = board.pulls, goals = board.goals, agents = board.agents, next = next, tuning = tuning, pins = board.pins, wheels = board.wheels, me = Maybe.map (\found -> { person = found.person, role = found.role }) me }


leadingOn : String -> Rulings -> Rulings
leadingOn key found =
    { found
        | lead =
            if Dict.member key found.pulls then
                PullLeads key

            else
                DiffLeads key
    }


runningGoal : Board -> String -> Maybe Halt
runningGoal board goal =
    List.head
        (List.filterMap
            (\found ->
                case ( goal == "" || Protocol.goalIdToString found.id == goal, found.course ) of
                    ( True, Board.Launched launched ) ->
                        Just
                            (HaltGoal
                                { goal = found.id
                                , text = found.text
                                , branch =
                                    if String.isEmpty launched.branch then
                                        NoBranch

                                    else if found.merged > 0 then
                                        KeptBranch launched.branch

                                    else
                                        DroppedBranch
                                            { branch = launched.branch
                                            , staged =
                                                List.foldl
                                                    (\file kept ->
                                                        if List.member file kept then
                                                            kept

                                                        else
                                                            kept ++ [ file ]
                                                    )
                                                    []
                                                    (List.concatMap
                                                        (\diff ->
                                                            case ( diff.resolution, diff.author ) of
                                                                ( Board.Open, Protocol.ByAgent author ) ->
                                                                    if List.member author found.agents then
                                                                        List.map .file diff.hunks

                                                                    else
                                                                        []

                                                                _ ->
                                                                    []
                                                        )
                                                        (Dict.values board.diffs)
                                                    )
                                            }
                                , working =
                                    List.length
                                        (List.filter
                                            (\agent ->
                                                case Maybe.map .phase (Dict.get (Protocol.agentIdToString agent) board.agents) of
                                                    Just Board.Spawned ->
                                                        True

                                                    Just (Board.Working _) ->
                                                        True

                                                    _ ->
                                                        False
                                            )
                                            found.agents
                                        )
                                }
                            )

                    _ ->
                        Nothing
            )
            (List.reverse board.goals)
        )


runningAgent : Board -> String -> Maybe Halt
runningAgent board agent =
    Maybe.andThen
        (\found ->
            case found.phase of
                Board.Spawned ->
                    Just (HaltAgent { agent = found.id, title = found.title })

                Board.Working _ ->
                    Just (HaltAgent { agent = found.id, title = found.title })

                _ ->
                    Nothing
        )
        (Dict.get agent board.agents)


stopWord : String -> Maybe String
stopWord text =
    let
        bare =
            String.toLower (String.trim (String.filter (\c -> not (List.member c [ '.', '!', '?', ',' ])) text))
    in
    if List.member bare [ "стоп", "stop", "cancel", "отмена", "отмени", "остановись", "хватит", "halt" ] then
        Just bare

    else
        Nothing


spentGoal : Rulings -> String -> Maybe { goal : Protocol.GoalId, spent : Int, budget : Int }
spentGoal pending goal =
    List.head
        (List.filterMap
            (\found ->
                case ( Protocol.goalIdToString found.id == goal, found.course ) of
                    ( True, Board.Ended _ (Protocol.OverBudget over) ) ->
                        Just { goal = found.id, spent = over.spent, budget = over.budget }

                    _ ->
                        Nothing
            )
            pending.goals
        )


raisedTo : { a | spent : Int, budget : Int } -> Raise -> Maybe Int
raisedTo goal raise =
    let
        above tokens =
            if tokens > goal.spent then
                Just tokens

            else
                Nothing
    in
    case raise of
        HalfAgain ->
            above (goal.budget + goal.budget // 2)

        Twice ->
            above (goal.budget * 2)

        Typed text ->
            let
                cleaned =
                    String.toLower (String.filter (\c -> c /= ' ' && c /= ',' && c /= '_') text)

                scaled suffix factor =
                    if String.endsWith suffix cleaned then
                        Maybe.map (\number -> round (number * factor)) (String.toFloat (String.dropRight 1 cleaned))

                    else
                        Nothing
            in
            Maybe.andThen above
                (List.head
                    (List.filterMap identity
                        [ scaled "k" 1000, scaled "m" 1000000, String.toInt cleaned ]
                    )
                )


tokensShort : Int -> String
tokensShort count =
    if count >= 1000000 then
        String.fromInt (count // 1000000)
            ++ (if modBy 1000000 count >= 100000 then
                    "." ++ String.fromInt (modBy 10 (count // 100000))

                else
                    ""
               )
            ++ "M"

    else if count >= 1000 then
        String.fromInt (count // 1000) ++ "k"

    else
        String.fromInt count


composing : Composition -> Composing
composing reads =
    let
        composer placeholder =
            Html.div [ class "wb-composer" ]
                (FirstRun.repositoryBlock FromFirstRun reads.firstRun
                    ++ [ Html.div [ class "wb-composer-offer", attribute "role" "status" ]
                            (case reads.offer of
                                Just _ ->
                                    [ Html.p [ class "cds--type-body-compact-01" ] [ Html.text "This asks for something new. Start a new chat for it?" ]
                                    , Html.node "cds-button" [ attribute "kind" "ghost", attribute "size" "sm", id "offer-keep", Html.Events.onClick (Offered KeepHere) ] [ Html.text "Keep it here" ]
                                    , Html.node "cds-button" [ attribute "kind" "primary", attribute "size" "sm", id "offer-new", Html.Events.onClick (Offered StartNew) ] [ Html.text "Start a new chat" ]
                                    ]

                                Nothing ->
                                    []
                            )
                       ]
                    ++ (let
                            completions =
                                case String.split " " (String.toLower (String.trimLeft reads.draft)) of
                                    verb :: ((_ :: _) as rest) ->
                                        let
                                            partial =
                                                String.join " " rest
                                        in
                                        List.take 5
                                            (List.filter
                                                (\title ->
                                                    String.toLower title /= partial && (String.startsWith partial (String.toLower title) || List.any (String.startsWith partial) (String.words (String.toLower title)))
                                                )
                                                reads.panels
                                            )
                                            |> List.map (\title -> ( String.toUpper (String.left 1 verb) ++ String.dropLeft 1 verb ++ " " ++ title, verb ++ " " ++ String.toLower title ))

                                    _ ->
                                        []
                        in
                        case completions of
                            [] ->
                                [ Html.div [ class "wb-composer-examples", attribute "role" "group", attribute "aria-label" "What TeaIDE can do to itself" ]
                                    (if String.isEmpty reads.draft && reads.composer.mode == GoalMode && reads.rulings.next == Aim.FreshGoal && not (List.isEmpty reads.rulings.goals) then
                                        List.map
                                            (\example -> Html.button [ class "wb-composer-example cds--type-label-01", attribute "type" "button", Html.Events.onClick (Drafted example) ] [ Html.text example ])
                                            [ "Show the terminal", "Make a layout for review" ]

                                     else
                                        []
                                    )
                                ]

                            _ :: _ ->
                                [ Html.div [ class "wb-composer-examples", attribute "role" "group", attribute "aria-label" "Panels" ]
                                    (List.map
                                        (\( label, text ) -> Html.button [ class "wb-composer-example wb-composer-completion cds--type-label-01", attribute "type" "button", Html.Events.onClick (Completed text) ] [ Html.text label ])
                                        completions
                                    )
                                ]
                       )
                    ++ [ Html.Keyed.node "div"
                            [ class "wb-composer-box", id "command-panel" ]
                            (List.indexedMap (\at item -> ( "context-" ++ String.fromInt at, item )) (Composer.context reads.diagnoses Composed reads.composer)
                                ++ [ ( "field"
                                     , Html.textarea
                                        [ id "pack-composer"
                                        , class "wb-composer-field"
                                        , attribute "placeholder"
                                            (case ( reads.composer.mode, reads.rulings.next ) of
                                                ( GoalMode, Aim.FollowUp follow ) ->
                                                    "Reply in “"
                                                        ++ (if String.length follow.text > 48 then
                                                                String.trimRight (String.left 47 follow.text) ++ "…"

                                                            else
                                                                follow.text
                                                           )
                                                        ++ "”…"

                                                ( GoalMode, Aim.FreshGoal ) ->
                                                    "A new chat: one change, in a sentence…"

                                                ( AskMode, _ ) ->
                                                    "Ask about the code; nothing changes…"
                                            )
                                        , attribute "rows" "2"
                                        , attribute "aria-label" "Goal or question for the agents"
                                        , property "value" (Encode.string reads.draft)
                                        , Html.Events.on "input" (Decode.map Drafted (Decode.at [ "target", "value" ] Decode.string))
                                        , Html.Events.preventDefaultOn "keydown" (composerKeys reads.diagnoses reads.composer)
                                        ]
                                        []
                                     )
                                   , ( "bar"
                                     , Html.div [ class "wb-composer-bar" ]
                                        ([ Composer.switcher Composed reads.composer
                                         , Html.node "cds-icon-button"
                                            [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "top-left", class "wb-composer-at", Html.Events.onClick (Drafted (reads.draft ++ "@")) ]
                                            [ Widget.icon "at" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text "Mention a file, symbol, terminal, commit or problem" ] ]
                                         , case ( reads.rulings.goals, reads.rulings.next ) of
                                            ( _ :: _, Aim.FollowUp _ ) ->
                                                Html.button [ class "wb-composer-new cds--type-label-01", attribute "type" "button", attribute "aria-keyshortcuts" "Meta+N", Html.Events.onClick (Ruled Widget.NewGoal) ] [ Html.text "New chat" ]

                                            _ ->
                                                Html.text ""
                                         , Html.span [ class "wb-spacer" ] []
                                         ]
                                            ++ FirstRun.readyBar FromFirstRun reads.firstRun
                                            ++ [ sendButton "pack-send" "top-right" ]
                                        )
                                     )
                                   ]
                            )
                       ]
                    ++ FirstRun.suggestionsBlock FromFirstRun reads.started reads.draft reads.firstRun
                )

        sendButton identity align =
            Html.node "cds-icon-button"
                ([ attribute "kind" "primary", attribute "size" "sm", attribute "align" align, attribute "id" identity, Html.Events.onClick Submitted ]
                    ++ (if String.isEmpty (String.trim reads.draft) then
                            [ attribute "disabled" "" ]

                        else
                            []
                       )
                )
                [ Widget.icon "send" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text "Send (Enter)" ] ]

        prompt placeholder =
            case reads.room of
                InLauncher ->
                    Html.map FromHome (Home.prompt reads.home)

                InProject ->
                    let
                        facts =
                            reads.firstRun

                        suggestions =
                            case ( reads.started, String.isEmpty (String.trim reads.draft) ) of
                                ( FirstRun.NoGoalYet, True ) ->
                                    facts.suggestions

                                _ ->
                                    []

                        keys =
                            Decode.map2 Tuple.pair (Decode.field "key" Decode.string) (Decode.oneOf [ Decode.field "shiftKey" Decode.bool, Decode.succeed False ])
                                |> Decode.andThen
                                    (\( key, shifted ) ->
                                        case ( key, suggestions, FirstRun.pointed facts ) of
                                            ( "ArrowDown", _ :: _, _ ) ->
                                                Decode.succeed ( PointSuggestion 1, True )

                                            ( "ArrowUp", _ :: _, _ ) ->
                                                Decode.succeed ( PointSuggestion -1, True )

                                            ( "Escape", _ :: _, Just _ ) ->
                                                Decode.succeed ( Unpointed, True )

                                            ( "Enter", _ :: _, Just chosen ) ->
                                                if shifted then
                                                    Decode.fail key

                                                else
                                                    Decode.succeed ( FromFirstRun (FirstRun.UseSuggestion chosen), True )

                                            _ ->
                                                Decode.fail key
                                    )
                    in
                    Prompt.view
                        { heading =
                            if String.isEmpty facts.name then
                                "What should change?"

                            else
                                "What should change in " ++ facts.name ++ "?"
                        , label = "A goal for the agents"
                        , placeholder = placeholder
                        , field =
                            [ property "value" (Encode.string reads.draft)
                            , Html.Events.on "input" (Decode.map Drafted (Decode.at [ "target", "value" ] Decode.string))
                            , Html.Events.preventDefaultOn "keydown" (Decode.oneOf [ keys, composerKeys reads.diagnoses reads.composer ])
                            ]
                        , context = Composer.context reads.diagnoses Composed reads.composer
                        , tools =
                            [ Html.node "cds-icon-button"
                                [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom-left", Html.Events.onClick (Drafted (reads.draft ++ "@")) ]
                                [ Widget.icon "at" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text "Mention a file, symbol, terminal, commit or problem (@)" ] ]
                            ]
                        , send = [ sendButton "start-send" "bottom-right" ]
                        , completions =
                            { groups =
                                case suggestions of
                                    [] ->
                                        []

                                    _ ->
                                        [ { label = "From this repository"
                                          , rows =
                                                List.indexedMap
                                                    (\index suggestion ->
                                                        { index = index
                                                        , key = FirstRun.whereFrom suggestion.source
                                                        , icon =
                                                            case suggestion.source of
                                                                FirstRun.Marker _ ->
                                                                    "code"

                                                                FirstRun.Failing _ ->
                                                                    "error--outline"

                                                                FirstRun.Issue _ ->
                                                                    "chat"
                                                        , title = FirstRun.draftOf suggestion
                                                        , detail = Just (Prompt.Place (FirstRun.whereFrom suggestion.source))
                                                        , chord = []
                                                        , chosen = FromFirstRun (FirstRun.UseSuggestion suggestion)
                                                        }
                                                    )
                                                    suggestions
                                          }
                                        ]
                            , active = facts.pointed
                            , showing = Prompt.OnFocus
                            }
                        , after = FirstRun.notice reads.draft facts ++ FirstRun.explanation FromFirstRun "sp-set-up" facts ++ FirstRun.refusal facts
                        , state = FirstRun.standing FromFirstRun facts
                        , keys = [ ( [ "⌘", "P" ], "Files" ), ( [ "⇧", "⌘", "P" ], "Commands" ) ]
                        }
    in
    { reads = reads
    , compositor =
        Just
            { kept = \key -> Arrange.kept "" key reads.arranged
            , chosen = \host -> Arrange.picked "" host reads.arranged
            , resized = \key told text -> Resplit key text (Maybe.map (\program -> program text) told)
            , act = Acted
            , ruled = ruling reads.rulings
            , composer = composer
            , prompt = prompt
            , projects = Html.map FromHome (Home.projects reads.home)
            , setup =
                case reads.room of
                    InLauncher ->
                        Html.map FromHome (Home.setup reads.home)

                    InProject ->
                        FirstRun.checklist FromFirstRun reads.firstRun
            }
    }


desktopOf : Model -> Maybe (Chrome.Desktop Msg)
desktopOf model =
    let
        decoded hosted =
            Maybe.andThen
                (\tree ->
                    Result.toMaybe
                        (Decode.decodeValue
                            (Chrome.decoder (wiring { local = model.local, all = model.board.hosted, compositor = model.composing.compositor, hooks = denseHooks, catalog = model.catalog, asks = BesideTheControl } ("w-" ++ widgetIdToString hosted.id) hosted))
                            tree
                        )
                )
                (Maybe.map .tree hosted.painted)
    in
    Maybe.map (withOwn model.arranged)
        (Maybe.andThen decoded (Dict.get (deskId model) model.board.hosted))


withOwn : Arrange.Arrangement -> Chrome.Desktop Msg -> Chrome.Desktop Msg
withOwn arranged desktop =
    let
        own =
            List.filterMap
                (\( layout, base ) ->
                    case ( List.filter (\each -> each.name == layout) desktop.layouts, List.filter (\each -> each.name == base) desktop.layouts ) of
                        ( [], found :: _ ) ->
                            Just { found | name = layout }

                        _ ->
                            Nothing
                )
                (Arrange.named arranged)

        widened when =
            case when of
                Chrome.InLayout name ->
                    Chrome.AnyOf (Chrome.InLayout name :: List.filterMap (\( layout, base ) -> if base == name then Just (Chrome.InLayout layout) else Nothing) (Arrange.named arranged))

                Chrome.Unless inner ->
                    Chrome.Unless (widened inner)

                Chrome.AllOf inner ->
                    Chrome.AllOf (List.map widened inner)

                Chrome.AnyOf inner ->
                    Chrome.AnyOf (List.map widened inner)

                Chrome.Always ->
                    Chrome.Always
    in
    { desktop
        | layouts = desktop.layouts ++ own
        , keys = List.map (\binding -> { binding | when = widened binding.when }) desktop.keys
        , commands =
            List.map (\command -> { command | when = widened command.when }) desktop.commands
                ++ List.map (\layout -> { id = "layout-own-" ++ layout.name, title = "Switch to your layout " ++ layout.name, run = Acted (Widget.SwitchLayout layout.name), keys = "", when = Chrome.Always }) own
    }


deskTree : Model -> Maybe Decode.Value
deskTree model =
    Maybe.map .tree (Maybe.andThen .painted (Dict.get (deskId model) model.board.hosted))


deskId : Model -> String
deskId model =
    case ( model.safety, Maybe.map .tree (Maybe.andThen .painted (Dict.get "HomeWorkspace" model.board.hosted)) ) of
        ( Layered, Just _ ) ->
            "HomeWorkspace"

        _ ->
            "Home"


sceneOf : Model -> Maybe Chrome.Layout
sceneOf model =
    Maybe.andThen (Chrome.scene (layoutName model)) (desktopOf model)


reopened : Model -> ( Model, Cmd Msg )
reopened model =
    case model.arranged.documents of
        Just documents ->
            let
                ( code, commands ) =
                    Code.restore documents model.code
            in
            ( { model | code = code, restoring = Restored }, Cmd.batch (List.map send commands) )

        Nothing ->
            ( { model | restoring = Restored }, Cmd.none )


acted : Widget.Act -> Model -> ( Model, Cmd Msg )
acted act model =
    case act of
        Widget.Launching launch ->
            case launch of
                Widget.ToStart ->
                    startEvent Start.WentHome model

                Widget.SwitchApps by ->
                    let
                        ( switched, switching ) =
                            startEvent (Start.Switched by) model

                        ( ended, ending ) =
                            startEvent Start.SwitchEnded switched
                    in
                    ( ended, Cmd.batch [ switching, ending ] )

                Widget.PinShown ->
                    case model.start.showing of
                        Start.Showing key ->
                            startEvent (Start.PinnedKey key) model

                        Start.Home ->
                            ( model, Cmd.none )

                Widget.ListApps ->
                    startEvent (Start.Edited Start.Editing) model

        Widget.ShowView viewId ->
            startEvent (Start.Opened ("view:" ++ viewId)) model

        Widget.HideView viewId ->
            if model.start.showing == Start.Showing ("view:" ++ viewId) then
                startEvent Start.WentHome model

            else
                ( model, Cmd.none )

        Widget.ToggleView viewId ->
            if model.start.showing == Start.Showing ("view:" ++ viewId) then
                startEvent Start.WentHome model

            else
                startEvent (Start.Opened ("view:" ++ viewId)) model

        Widget.OpenRef ref ->
            case ref of
                Widget.FileRef path ->
                    update (OpenFile path Nothing Nothing) model

                Widget.LineRef path line ->
                    update (OpenFile path (Just line) Nothing) model

                Widget.ReviewRef diff ->
                    ( { model | code = Code.openDocument ("review:" ++ diff) model.code }, Cmd.none )

                Widget.HostedRef name ->
                    ( { model | code = Code.openDocument ("widget:" ++ name) model.code }, Cmd.none )

                Widget.BoardRef ->
                    ( { model | code = Code.openDocument "board" model.code }, Cmd.none )

                Widget.GalleryRef ->
                    ( { model | code = Code.openDocument "gallery" model.code }, Cmd.none )

                Widget.NewestReviewRef ->
                    Maybe.withDefault ( model, Cmd.none ) (Maybe.map (\diff -> acted (Widget.OpenRef (Widget.ReviewRef diff)) model) (List.head (List.reverse (pendingDiffs model))))

                Widget.ProjectsRef ->
                    let
                        ( hosts, commands ) =
                            Hosts.opened model.hosts
                    in
                    ( { model | code = Code.openDocument "projects" model.code, hosts = hosts }, Cmd.batch (List.map send commands) )

                Widget.StoreRef ->
                    storeShown (Store.opened Store.Browse model.store) model

                Widget.StoreIntegrationsRef ->
                    storeShown (Store.opened Store.Browse (Store.integrations model.store)) model

                Widget.AccountRef ->
                    List.foldl
                        (\event ( before, commands ) -> Tuple.mapSecond (\command -> Cmd.batch [ commands, command ]) (startEvent event before))
                        ( model, Cmd.none )
                        [ Start.Shared Start.Unshared, Start.WentHome, Start.Accounted Start.Unfolded ]

                Widget.ThreadRef thread ->
                    update (FromThreads (Threads.Opened thread)) model

        Widget.OpenPalette prefix ->
            summoned prefix model

        Widget.AskAgent waiting ->
            let
                ( next, openChats ) =
                    startEvent (Start.Opened "view:threads") { model | overlay = Bare }

                ( chats, command ) =
                    Chats.waitingAsked waiting next.chats
            in
            ( { next | chats = chats }, Cmd.batch [ openChats, send command ] )

        Widget.InOrder acts ->
            List.foldl
                (\each ( done, commands ) ->
                    let
                        ( next, more ) =
                            acted each done
                    in
                    ( next, Cmd.batch [ commands, more ] )
                )
                ( model, Cmd.none )
                acts

        Widget.Lead ->
            ( model, Cmd.none )

        Widget.Pointed uri ->
            ( model, send (RefFocused { ref = Just uri }) )

        Widget.Offered Widget.OpenIt uri ->
            case Object.parse uri of
                Just (CoreObject _) ->
                    ( { model | calls = model.calls + 1 }
                    , send (ToolCall { call = "summon:" ++ String.fromInt model.calls, integration = "agents", tool = "summon", arguments = Encode.object [ ( "text", Encode.string ("open " ++ uri) ) ] })
                    )

                Just object ->
                    objectOpened object model

                Nothing ->
                    ( model, Cmd.none )

        Widget.Offered Widget.Describe uri ->
            ( { model | calls = model.calls + 1, overlay = Describing { ref = uri, lines = [] } }
            , send (ToolCall { call = "described:" ++ String.fromInt model.calls, integration = "ui", tool = "entry", arguments = Encode.object [ ( "ref", Encode.string uri ) ] })
            )

        Widget.Offered _ uri ->
            ( { model
                | overlay =
                    case Object.parse uri of
                        Just (FileObject path) ->
                            Prompting { items = [ Composer.File path ], text = "" }

                        Just (ThreadObject thread) ->
                            Prompting { items = [ Composer.Thread { id = thread, title = thread } ], text = "" }

                        _ ->
                            Prompting { items = [], text = uri ++ " " }
                , focusing = Just { id = "selection-prompt", frames = 6 }
              }
            , Cmd.none
            )

        Widget.Choose host item ->
            rearranged "" [ Arrange.Picked host item ] model

        Widget.SwitchLayout name ->
            rearranged "" [ Arrange.Picked "layout" name ] model


objectOpened : Object -> Model -> ( Model, Cmd Msg )
objectOpened object model =
    case object of
        FileObject path ->
            acted (Widget.OpenRef (Widget.FileRef path)) model

        LineObject path line ->
            acted (Widget.OpenRef (Widget.LineRef path line)) model

        DiffObject diff ->
            acted (Widget.OpenRef (Widget.ReviewRef diff)) model

        ThreadObject thread ->
            acted (Widget.OpenRef (Widget.ThreadRef thread)) model

        ViewObject view ->
            acted (Widget.ShowView view) model

        WidgetObject name ->
            acted (Widget.ShowView ("widget:" ++ name)) model

        PersonObject person ->
            ( model, browser (Encode.object [ ( "action", Encode.string "follow" ), ( "person", Encode.string person ) ]) )

        CommandObject command ->
            Maybe.withDefault ( model, Cmd.none )
                (Maybe.andThen
                    (\desktop -> Maybe.map (\found -> update found.run model) (List.head (List.filter (\each -> each.id == command) desktop.commands)))
                    (desktopOf model)
                )

        MachineObject called ->
            update (ShowMachine (Hosts.MachineCard called)) model

        TerminalObject session ->
            Tuple.mapSecond (\shown -> Cmd.batch [ shown, browser (Encode.object [ ( "action", Encode.string "terminal" ), ( "session", Encode.string session ) ]) ]) (acted (Widget.ShowView "terminal") model)

        StoreObject name ->
            update (ShowStore (Store.Page name)) model

        CoreObject _ ->
            ( model, Cmd.none )


summoning : List String
summoning =
    [ "show", "open", "activate", "hide", "close", "покажи", "открой", "включи", "спрячь", "скрой", "убери", "закрой" ]


ruling : Rulings -> Widget.Ruling -> Html Msg
ruling pending decision =
    let
        steering =
            Maybe.andThen
                (\me ->
                    case me.role of
                        Protocol.RoleBuilder ->
                            Just me.person

                        Protocol.RoleApprover ->
                            Just me.person

                        Protocol.RoleMember ->
                            Nothing

                        Protocol.RoleGuest ->
                            Nothing
                )
                pending.me

        pressed kind label =
            Html.node "cds-button" [ attribute "kind" kind, attribute "size" "sm", class "wb-ruling", attribute "data-ruling" label, Html.Events.onClick (Ruled decision) ] [ Html.text label ]

        leading lead =
            if lead == pending.lead then
                "primary"

            else
                "secondary"

        quiet glyph label =
            Html.node "cds-icon-button"
                [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom-right", class "wb-ruling", attribute "data-ruling" label, attribute "aria-label" label, Html.Events.onClick (Ruled decision) ]
                [ Widget.icon glyph [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text (label ++ "…") ] ]

        stopping label =
            Html.node "cds-icon-button"
                [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom-right", class "wb-ruling wb-ruling-stop", attribute "data-ruling" label, attribute "aria-label" label, Html.Events.onClick (Ruled decision) ]
                [ Widget.icon "stop--outline" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text (label ++ "…") ] ]

        waitingDiff diff kind label =
            case Maybe.map .resolution (Dict.get diff pending.diffs) of
                Just Board.Open ->
                    pressed kind label

                _ ->
                    Html.text ""

        waitingConsent consent kind label =
            case Maybe.map .resolution (Dict.get consent pending.consents) of
                Just Board.Open ->
                    pressed kind label

                _ ->
                    Html.text ""

        waitingConflict diff kind label =
            case Maybe.map .resolution (Dict.get diff pending.conflicts) of
                Just Board.Open ->
                    pressed kind label

                _ ->
                    Html.text ""
    in
    case decision of
        Widget.Accept diff ->
            let
                files =
                    List.length (List.foldl (\hunk found -> if List.member hunk.file found then found else hunk.file :: found) [] (Maybe.withDefault [] (Maybe.map .hunks (Dict.get diff pending.diffs))))
            in
            waitingDiff diff
                (leading (DiffLeads diff))
                ("Accept "
                    ++ String.fromInt files
                    ++ (if files == 1 then
                            " file"

                        else
                            " files"
                       )
                )

        Widget.Return diff ->
            waitingDiff diff "secondary" "Ask for changes"

        Widget.Reject diff ->
            waitingDiff diff "danger-tertiary" "Reject"

        Widget.Sign diff ->
            waitingDiff diff (leading (DiffLeads diff)) "Approve and sign"

        Widget.Answer decisionId choice ->
            case Dict.get decisionId pending.decisions of
                Just found ->
                    if found.resolution == Board.Open && List.member choice found.options then
                        pressed
                            (if List.head found.options == Just choice then
                                leading (QuestionLeads decisionId)

                             else
                                "tertiary"
                            )
                            choice

                    else
                        Html.text ""

                Nothing ->
                    Html.text ""

        Widget.Allow consent ->
            waitingConsent consent (leading (ConsentLeads consent)) "Allow once"

        Widget.Deny consent ->
            waitingConsent consent "danger-tertiary" "Deny"

        Widget.KeepBranch diff ->
            waitingConflict diff "secondary" "Keep the goal branch"

        Widget.TakeChange diff ->
            waitingConflict diff (leading (ConflictLeads diff)) "Take the agent's change"

        Widget.AcceptPull pull ->
            case Maybe.map .resolution (Dict.get pull pending.pulls) of
                Just Board.Open ->
                    pressed (leading (PullLeads pull)) "Approve on GitHub"

                _ ->
                    Html.text ""

        Widget.ReturnPull pull ->
            case Maybe.map .resolution (Dict.get pull pending.pulls) of
                Just Board.Open ->
                    pressed "secondary" "Ask for changes"

                _ ->
                    Html.text ""

        Widget.Continue goal ->
            Maybe.withDefault (Html.text "") (Maybe.map (\_ -> pressed (leading GoalLeads) "Raise budget and continue") (spentGoal pending goal))

        Widget.StopGoal goal ->
            case List.filter (\found -> Protocol.goalIdToString found.id == goal) pending.goals of
                found :: _ ->
                    case found.course of
                        Board.Launched _ ->
                            stopping "Stop goal"

                        _ ->
                            Html.text ""

                [] ->
                    Html.text ""

        Widget.Retry agent ->
            case Maybe.map (\found -> ( found.phase, found.silence )) (Dict.get agent pending.agents) of
                Just ( Board.Spawned, Board.Unheard _ ) ->
                    pressed (leading GoalLeads) "Retry the turn"

                Just ( Board.Working _, Board.Unheard _ ) ->
                    pressed (leading GoalLeads) "Retry the turn"

                _ ->
                    Html.text ""

        Widget.StopAgent agent ->
            case Maybe.map .phase (Dict.get agent pending.agents) of
                Just Board.Spawned ->
                    stopping "Stop agent"

                Just (Board.Working _) ->
                    stopping "Stop agent"

                _ ->
                    Html.text ""

        Widget.Rewind goal ->
            case List.filter (\found -> Protocol.goalIdToString found.id == goal) pending.goals of
                found :: _ ->
                    case ( found.course, found.follows ) of
                        ( Board.Ended _ _, _ :: _ ) ->
                            quiet "undo" "Rewind the latest follow-up"

                        _ ->
                            Html.text ""

                [] ->
                    Html.text ""

        Widget.TakeWheel goal ->
            case ( steering, Maybe.andThen .holder (Dict.get goal pending.wheels) ) of
                ( Just me, Just holder ) ->
                    if holder.person == me then
                        Html.text ""

                    else
                        pressed "tertiary" "Take the wheel"

                ( Just _, Nothing ) ->
                    pressed "tertiary" "Take the wheel"

                ( Nothing, _ ) ->
                    Html.text ""

        Widget.HandWheel goal person name ->
            case ( steering, Maybe.andThen .holder (Dict.get goal pending.wheels) ) of
                ( Just me, Just holder ) ->
                    if holder.person == me && person /= me then
                        pressed "ghost" ("Hand over to " ++ name)

                    else
                        Html.text ""

                _ ->
                    Html.text ""

        Widget.LetIn interjection ->
            case ( steering, List.filter (\found -> List.member interjection found.waiting) (Dict.values pending.wheels) ) of
                ( Just me, [ { holder } ] ) ->
                    if Maybe.map .person holder == Just me then
                        pressed "ghost" "Let it in"

                    else
                        Html.text ""

                _ ->
                    Html.text ""

        Widget.Instruct comment ->
            case ( steering, List.filter (\found -> List.member comment found.instructed) (Dict.values pending.wheels) ) of
                ( Just _, [] ) ->
                    pressed "ghost" "Make it an instruction"

                _ ->
                    Html.text ""

        Widget.HandOff agent ->
            case Maybe.map (\found -> ( found.phase, List.filter (\goal -> goal.id == found.goal) pending.goals )) (Dict.get agent pending.agents) of
                Just ( Board.Spawned, _ ) ->
                    Html.text ""

                Just ( Board.Working _, _ ) ->
                    Html.text ""

                Just ( _, [ { course } ] ) ->
                    case course of
                        Board.Ended _ _ ->
                            Html.node "cds-button" [ attribute "kind" "ghost", attribute "size" "sm", class "wb-ruling", attribute "data-ruling" "Hand off", Html.Events.onClick (Ruled decision) ] [ Html.text "Hand off to a new agent" ]

                        _ ->
                            Html.text ""

                _ ->
                    Html.text ""

        Widget.Tune goal ->
            let
                open =
                    case pending.tuning of
                        Tuning tuning ->
                            if tuning.goal == goal then
                                Just tuning

                            else
                                Nothing

                        Untuned ->
                            Nothing

                target =
                    Maybe.andThen .target (List.head (List.filter (\found -> Protocol.goalIdToString found.id == goal) pending.goals))

                tests =
                    ( [ "dune test", "npm test", "npx vitest", "pytest", "cargo test", "go test" ], [ "tests.*" ] )

                builds =
                    ( [ "dune build", "npm run build", "npx tsc", "cargo build", "go build" ], [] )

                checked knobs ( commands, tools ) =
                    List.any (\command -> List.member command knobs.allow) commands || List.any (\tool -> List.member tool knobs.tools) tools

                freely knobs label ( commands, tools ) =
                    Html.node "cds-checkbox"
                        ([ attribute "label-text" label
                         , attribute "data-tune" label
                         , Html.Events.on "cds-checkbox-changed"
                            (Decode.map
                                (\now ->
                                    if now then
                                        Tuned (RunFreely commands tools)

                                    else
                                        Tuned (AskFirst commands tools)
                                )
                                (Decode.at [ "detail", "checked" ] Decode.bool)
                            )
                         ]
                            ++ (if checked knobs ( commands, tools ) then
                                    [ attribute "checked" "" ]

                                else
                                    []
                               )
                        )
                        []

                panel tuning =
                    Html.div [ class "wb-tune-panel", attribute "role" "dialog", attribute "aria-label" "Session settings", id "session-settings" ]
                        (case tuning.knobs of
                            Nothing ->
                                [ Html.p [ class "cds--type-label-01 wb-tune-hint" ] [ Html.text "Reading the session's settings…" ] ]

                            Just knobs ->
                                [ Html.div [ class "wb-tune-head" ]
                                    [ Html.p [ class "cds--type-heading-compact-01" ] [ Html.text "Session settings" ]
                                    , Html.node "cds-icon-button" [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom-right", Html.Events.onClick (Tuned CloseTuning) ] [ Widget.icon "close" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text "Close" ] ]
                                    ]
                                , Html.node "cds-select"
                                    [ attribute "label-text" "Model"
                                    , attribute "size" "sm"
                                    , attribute "value" knobs.model
                                    , attribute "data-tune" "model"
                                    , Html.Events.on "cds-select-selected" (Decode.map (\value -> Tuned (UseModel value)) (Decode.at [ "detail", "value" ] Decode.string))
                                    ]
                                    (Html.node "cds-select-item" [ attribute "value" "", attribute "label" "The project's model" ] []
                                        :: List.map (\name -> Html.node "cds-select-item" [ attribute "value" name, attribute "label" name ] []) (knobs.models ++ List.filter (\name -> name /= "" && not (List.member name knobs.models)) [ knobs.model ])
                                    )
                                , Html.node "cds-text-input"
                                    [ attribute "label" "Budget of each turn"
                                    , attribute "helper-text" "Tokens, such as 800k or 2M"
                                    , attribute "size" "sm"
                                    , attribute "value" tuning.budget
                                    , attribute "data-tune" "budget"
                                    , Html.Events.on "input" (Decode.map (\value -> Tuned (TypeBudget value)) (Decode.at [ "target", "value" ] Decode.string))
                                    , Html.Events.on "change" (Decode.succeed (Tuned KeepBudget))
                                    , Html.Events.on "keydown" (Decode.field "key" Decode.string |> Decode.andThen (\key -> if key == "Enter" then Decode.succeed (Tuned KeepBudget) else Decode.fail key))
                                    ]
                                    []
                                , Html.node "cds-checkbox-group"
                                    [ attribute "legend-text" "Runs without asking" ]
                                    [ freely knobs "Tests" tests, freely knobs "Builds" builds ]
                                , Html.p [ class "cds--type-label-01 wb-tune-hint" ]
                                    [ Html.text
                                        (case knobs.allow ++ knobs.tools of
                                            [] ->
                                                "Every command asks first."

                                            freed ->
                                                String.join ", " freed
                                        )
                                    ]
                                , case target of
                                    Just (Protocol.Workspace _) ->
                                        Html.node "cds-radio-button-group"
                                            [ attribute "legend-text" "Its work lands"
                                            , attribute "name" ("session-place-" ++ goal)
                                            , attribute "value" knobs.place
                                            , Html.Events.on "cds-radio-button-group-changed" (Decode.map (\value -> Tuned (LandIn value)) (Decode.at [ "detail", "value" ] Decode.string))
                                            ]
                                            [ Html.node "cds-radio-button" [ attribute "value" "personal", attribute "label-text" "In your own TeaIDE" ] []
                                            , Html.node "cds-radio-button" [ attribute "value" "shared", attribute "label-text" "In this project, for the team" ] []
                                            ]

                                    _ ->
                                        Html.text ""
                                , case knobs.undo of
                                    Just what ->
                                        Html.node "cds-button" [ attribute "kind" "ghost", attribute "size" "sm", class "wb-tune-undo", Html.Events.onClick (Tuned UndoSetting) ] [ Html.text ("Undo the change to " ++ what) ]

                                    Nothing ->
                                        Html.text ""
                                ]
                        )
            in
            Html.div [ class "wb-tune" ]
                (Html.node "cds-icon-button"
                    [ attribute "kind" "ghost"
                    , attribute "size" "sm"
                    , attribute "align" "bottom-right"
                    , class "wb-ruling"
                    , attribute "data-ruling" "Session settings"
                    , attribute "aria-label" "Session settings"
                    , attribute "data-aria-expanded"
                        (case open of
                            Just _ ->
                                "true"

                            Nothing ->
                                "false"
                        )
                    , Html.Events.onClick (Ruled decision)
                    ]
                    [ Widget.icon "settings" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text "Session settings: model, budget, what runs without asking" ] ]
                    :: Maybe.withDefault [] (Maybe.map (\tuning -> [ panel tuning ]) open)
                )

        Widget.Unarrange goal ->
            case List.map .arranged (List.filter (\found -> Protocol.goalIdToString found.id == goal) pending.goals) of
                Board.Standing :: _ ->
                    Html.node "cds-button" [ attribute "kind" "ghost", attribute "size" "sm", class "wb-ruling", attribute "data-ruling" "Undo", Html.Events.onClick (Ruled decision) ] [ Html.text "Undo" ]

                _ ->
                    Html.text ""

        Widget.PlaceWidget _ ->
            Html.node "cds-button" [ attribute "kind" "ghost", attribute "size" "sm", class "wb-ruling", attribute "data-ruling" "Open", Html.Events.onClick (Ruled decision) ] [ Html.text "Open" ]

        Widget.ExportEvidence _ ->
            Html.node "cds-button" [ attribute "kind" "ghost", attribute "size" "sm", class "wb-ruling", attribute "data-ruling" "Export evidence", Html.Events.onClick (Ruled decision) ] [ Html.text "Export evidence" ]

        Widget.PinWidget _ ->
            Html.node "cds-button" [ attribute "kind" "ghost", attribute "size" "sm", class "wb-ruling", attribute "data-ruling" "Pin to home", Html.Events.onClick (Ruled decision) ] [ Html.text "Pin to home" ]

        Widget.RemoveWidget _ ->
            pressed "ghost" "Remove"

        Widget.Pin goal ->
            if List.member (Protocol.GoalId goal) pending.pins then
                quiet "pin--filled" "Unpin this session"

            else
                quiet "pin" "Pin this session to the top"

        Widget.NewGoal ->
            Html.node "cds-button"
                [ attribute "kind" "primary"
                , attribute "size" "sm"
                , class "wb-ruling wb-new-chat"
                , attribute "data-ruling" "New chat"
                , attribute "aria-keyshortcuts" "Meta+N"
                , attribute "data-aria-pressed"
                    (case pending.next of
                        Aim.FreshGoal ->
                            "true"

                        Aim.FollowUp _ ->
                            "false"
                    )
                , Html.Events.onClick (Ruled decision)
                ]
                [ Html.text "New chat", Widget.icon "add" [ attribute "slot" "icon" ] ]


packView : Model -> Html Msg -> List (Html Msg)
packView model toasting =
    let
        id_ =
            deskId model

        boardCanvas =
            Html.map FromBoard (Html.Lazy.lazy7 Agents.canvas model.board.goals model.board.agents model.board.diffs model.board.decisions model.board.consents model.board.conflicts model.board.order)

        waiting title text =
            told title text (Skeleton 3)

        told title text body =
            [ Html.div [ class "wb-waiting" ]
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                    [ Html.h1 [ class "cds--type-heading-03" ] [ Html.text title ]
                    , Html.p [ class "cds--type-body-01 tone-muted" ] [ Html.text text ]
                    , Widget.view body
                    ]
                ]
            , toasting
            ]

        details body =
            Accordion { panels = [ { label = "Details", aside = [], body = body } ], onSelect = Nothing }

        starting text =
            case model.homeWait of
                HomeAwaited seconds ->
                    if seconds >= 10 then
                        let
                            why =
                                case Maybe.map .shown (Dict.get "Home" model.board.hosted) of
                                    Just (Board.Waiting integration) ->
                                        "It is waiting for " ++ integration ++ " to start."

                                    Just Board.Building ->
                                        "The compiler is still building Home."

                                    Just (Board.Broken failure) ->
                                        "Home did not build: " ++ failureText failure

                                    Just (Board.Kept failure) ->
                                        "Home did not build: " ++ failureText failure

                                    Just Board.Live ->
                                        "Home runs, and the core has not drawn it yet."

                                    Nothing ->
                                        "The core has not reported Home at all yet."
                        in
                        told "Home is taking longer than it should"
                            ("The core has not sent Home in " ++ String.fromInt seconds ++ " s. " ++ why)
                            (Stack Column [ Skeleton 3, details (Code (text ++ "\n" ++ why)) ])

                    else
                        waiting "Starting home" text

                HomeShown ->
                    waiting "Starting home" text
    in
    (case model.safety of
        Layered ->
            [ Widget.surface "HomeWorkspace" ]

        StarterOnly ->
            []
    )
        ++ [ if id_ == "Home" then
                Widget.surface id_

             else
                Html.text ""
           ]
        ++ (case Maybe.map (\hosted -> ( hosted.shown, Maybe.map .tree hosted.painted )) (Dict.get id_ model.board.hosted) of
        Just ( Broken failure, _ ) ->
            [ Html.div [ class "wb-waiting" ]
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                    [ Widget.view
                        (Stack Column
                            [ Notification { kind = Widget.Warning, title = "Home could not start", subtitle = "TeaIDE tries again whenever " ++ id_ ++ ".elm or an integration changes; the report is under Details." }
                            , details (Code (failureText failure))
                            ]
                        )
                    ]
                ]
            , toasting
            ]

        Just ( _, Just tree ) ->
            let
                drawing =
                    { local = model.local
                    , all = model.board.hosted
                    , compositor = model.composing.compositor
                    , hooks = denseHooks
                    , catalog = model.catalog
                    , asks = Maybe.withDefault BesideTheControl (Maybe.map (\_ -> InTheSystemLayer) (homeShown model))
                    }

                drawingFor hosted =
                    if Dict.member (widgetIdToString hosted.id) model.board.packs then
                        drawing

                    else
                        { drawing | compositor = Nothing }
            in
            case Maybe.map (\hosted -> Result.map (withOwn model.arranged) (Decode.decodeValue (Chrome.decoder (wiring drawing ("w-" ++ id_) hosted)) tree)) (Dict.get id_ model.board.hosted) of
                Just (Ok desktop) ->
                    case Chrome.scene (layoutName model) desktop of
                        Just layout ->
                            let
                                documents =
                                    Dict.fromList
                                        (List.filterMap
                                            (\key ->
                                                if String.startsWith "review:" key then
                                                    Just
                                                        ( key
                                                        , { title = Review.title model.board (String.dropLeft 7 key)
                                                          , icon = "compare"
                                                          , body = Review.document { arrange = \change -> Rearranged layout.name [ change ], act = Acted, ruled = ruling (leadingOn (String.dropLeft 7 key) (rulings model.board (nextOf model) model.tuning model.me)) } layout.name model.arranged model.board (String.dropLeft 7 key)
                                                          }
                                                        )

                                                else if String.startsWith "widget:" key then
                                                    Maybe.map
                                                        (\hosted ->
                                                            ( key
                                                            , { title =
                                                                    case hosted.shape of
                                                                        Protocol.ScreenShape screen ->
                                                                            screen.title

                                                                        _ ->
                                                                            hosted.title
                                                              , icon = "dashboard"
                                                              , body =
                                                                    Html.div
                                                                        (class "wb-document-page" :: front key)
                                                                        ((case drawing.asks of
                                                                            InTheSystemLayer ->
                                                                                []

                                                                            BesideTheControl ->
                                                                                waitingForYou model hosted.id
                                                                         )
                                                                            ++ [ Widget.surface (widgetIdToString hosted.id), Widget.page Widget.Dense hosted.title (drawn (drawingFor hosted) ("w-" ++ widgetIdToString hosted.id) hosted) ])
                                                              }
                                                            )
                                                        )
                                                        (Dict.get (String.dropLeft 7 key) model.board.hosted)

                                                else
                                                    List.head (List.filter (\( place, _ ) -> place == key) places)
                                            )
                                            (Code.documentKeys model.code)
                                        )

                                front key =
                                    if Code.activeDocument model.code == Just key then
                                        [ id "screen" ]

                                    else
                                        []

                                places =
                                    [ ( "board", { title = "Agents board", icon = "bot", body = Html.div [ class "wb-board" ] [ boardCanvas ] } )
                                    , ( "gallery", { title = "Widgets", icon = "dashboard", body = Html.div (class "wb-gallery" :: front "gallery") [ gallery model (cardsOf model) ] } )
                                    , ( "projects", { title = "Projects", icon = "folder", body = Html.div (class "wb-projects" :: front "projects") [ Html.map FromHosts (Html.Split.view Hosts.skeleton Hosts.view model.hosts) ] } )
                                    , ( "store", { title = "Store", icon = "shopping--bag", body = Html.div (class "wb-store" :: front "store") [ Html.map FromStore (Html.Split.view Store.skeleton Store.view model.store) ] } )
                                    ]

                                active =
                                    Maybe.andThen
                                        (\key ->
                                            if String.startsWith "review:" key then
                                                Just (String.dropLeft 7 key)

                                            else
                                                Nothing
                                        )
                                        (Code.activeDocument model.code)

                                counts =
                                    Code.tally model.code

                                tiledCode =
                                    Code.tiled FromCode documents model.code

                                faced =
                                    { board = model.board
                                    , desktop = desktop
                                    , desk = Maybe.map .tree (Maybe.andThen .painted (Dict.get id_ model.board.hosted))
                                    , hooks = denseHooks
                                    , compositor = model.composing.compositor
                                    , documents = \key -> Maybe.map (\tab -> { title = tab.title, icon = tab.icon, detail = tab.detail }) (tiledCode.tiles key)
                                    , threads = model.threads.rows
                                    , seen = model.start.seen
                                    , integrations =
                                        Result.withDefault []
                                            (Decode.decodeValue
                                                (Decode.list
                                                    (Decode.map3 (\name title tools -> { name = name, title = title, tools = List.length tools })
                                                        (Decode.field "name" Decode.string)
                                                        (Decode.field "title" Decode.string)
                                                        (Decode.oneOf [ Decode.field "tools" (Decode.list Decode.value), Decode.succeed [] ])
                                                    )
                                                )
                                                model.catalog
                                            )
                                    , problems = counts
                                    }

                                desked =
                                    case model.start.showing of
                                        Start.Showing "view:explorer" ->
                                            Just (Code.activePath model.code)

                                        Start.Showing key ->
                                            if String.startsWith "tab:" key && List.member (String.dropLeft 4 key) (Code.openPaths model.code) then
                                                Just (Just (String.dropLeft 4 key))

                                            else
                                                Nothing

                                        Start.Home ->
                                            Nothing

                                deskContext shown =
                                    { place =
                                        Maybe.andThen
                                            (\here ->
                                                if String.isEmpty here.name then
                                                    Nothing

                                                else
                                                    Just
                                                        { project = here.name
                                                        , branch = Maybe.withDefault "" (List.head (List.filterMap (\fact -> if fact.id == "branch" then Just fact.text else Nothing) desktop.status))
                                                        , tone = Ui.Chat.tone { project = Maybe.withDefault here.project (Maybe.map .this model.chats.projects), name = here.name, path = here.path, checkout = Ui.Chat.MainFolder Nothing }
                                                        }
                                            )
                                            model.hosts.here
                                    , open = Code.openPaths model.code
                                    , shown = shown
                                    , recent =
                                        List.filterMap
                                            (\key ->
                                                if String.startsWith "tab:" key && not (List.any (\kind -> String.startsWith kind key) [ "tab:doc:", "tab:head:", "tab:index:", "tab:commit:" ]) then
                                                    Just (String.dropLeft 4 key)

                                                else
                                                    Nothing
                                            )
                                            model.start.recent
                                    , device = deviceOf model
                                    , problems = docked.problems
                                    , wrap = FromDesk
                                    , onOpen = \path -> OpenFile path Nothing Nothing
                                    , onClose = ClosedFile
                                    , onSay = \said -> Pressing (Summon said)
                                    , onPlace = Pressing (Summon "")
                                    }

                                storeWindow key =
                                    if String.startsWith "tab:doc:widget:" key then
                                        Store.window (String.dropLeft 15 key) model.store

                                    else
                                        Nothing

                                shownWindow =
                                    case model.start.showing of
                                        Start.Showing key ->
                                            storeWindow key

                                        Start.Home ->
                                            Nothing

                                surfaceOf key =
                                    Maybe.withDefault (surfaceElse key) (Maybe.map (\_ -> Nothing) (storeWindow key))

                                surfaceElse key =
                                    if String.startsWith "agent:" key then
                                        Just "view:agent"

                                    else if String.startsWith "integration:" key then
                                        Just "view:integrations"

                                    else if key == "view:threads" || key == "view:browser" || key == "tab:doc:store" then
                                        Nothing


                                    else if String.startsWith "view:" key || String.startsWith "tab:" key then
                                        Just key

                                    else
                                        Nothing

                                homed =
                                            let
                                                showing =
                                                    model.start.showing

                                                goalOf id =
                                                    List.head (List.filter (\goal -> Protocol.goalIdToString goal.id == id) model.board.goals)

                                                decisions =
                                                    List.filterMap
                                                        (\pending ->
                                                            case pending of
                                                                Question decision ->
                                                                    let
                                                                        asker =
                                                                            Dict.get (Protocol.agentIdToString decision.agent) model.board.agents

                                                                        goal =
                                                                            Maybe.andThen (\agent -> goalOf (Protocol.goalIdToString agent.goal)) asker
                                                                    in
                                                                    Just
                                                                        { id = Protocol.decisionIdToString decision.id
                                                                        , about = Maybe.withDefault "An agent" (Maybe.map .title asker)
                                                                        , question = decision.question
                                                                        , options = decision.options
                                                                        , key = Maybe.withDefault "view:agents" (Maybe.map (\found -> "agent:" ++ Protocol.goalIdToString found.id) goal)
                                                                        }

                                                                _ ->
                                                                    Nothing
                                                        )
                                                        (Board.queue model.board)

                                                activity key =
                                                    if String.startsWith "agent:" key then
                                                        Maybe.map
                                                            (\goal ->
                                                                let
                                                                    agents =
                                                                        List.filterMap (\id -> Dict.get (Protocol.agentIdToString id) model.board.agents) goal.agents

                                                                    tokens =
                                                                        List.sum (List.map .tokens agents)

                                                                    asking =
                                                                        List.head (List.filter (\decision -> decision.key == key) decisions)

                                                                    doing =
                                                                        List.head
                                                                            (List.filterMap
                                                                                (\agent ->
                                                                                    case agent.phase of
                                                                                        Board.Working working ->
                                                                                            Just working.doing

                                                                                        _ ->
                                                                                            Nothing
                                                                                )
                                                                                agents
                                                                            )

                                                                    budget =
                                                                        case goal.course of
                                                                            Board.Written ->
                                                                                0

                                                                            Board.Launched launched ->
                                                                                launched.budget

                                                                            Board.Ended ended _ ->
                                                                                ended.budget

                                                                    ( state, step ) =
                                                                        case ( goal.course, asking ) of
                                                                            ( Board.Ended _ (Protocol.Completed _), _ ) ->
                                                                                ( Ui.Os.Done, "Finished" )

                                                                            ( Board.Ended _ _, _ ) ->
                                                                                ( Ui.Os.Failed, "Ended without a change" )

                                                                            ( _, Just decision ) ->
                                                                                ( Ui.Os.NeedsYou, decision.question )

                                                                            ( _, Nothing ) ->
                                                                                ( Ui.Os.Working, Maybe.withDefault "Starting" doing )
                                                                in
                                                                { name = goal.text
                                                                , step = step
                                                                , state = state
                                                                , spent =
                                                                    if budget > 0 then
                                                                        min 100 (tokens * 100 // budget)

                                                                    else
                                                                        0
                                                                , tokens =
                                                                    if tokens >= 1000 then
                                                                        String.fromFloat (toFloat (tokens // 100) / 10) ++ "k tok"

                                                                    else
                                                                        String.fromInt tokens ++ " tok"
                                                                , asking = asking
                                                                }
                                                            )
                                                            (goalOf (String.dropLeft 6 key))

                                                    else
                                                        Nothing
                                            in
                                            { session = model.start
                                            , face = Faces.face faced
                                            , activity = activity
                                            , decisions = decisions
                                            , project = Maybe.andThen (\here -> if String.isEmpty here.name then Nothing else Just here.name) model.hosts.here
                                            , draft = model.draft
                                            , below = Maybe.withDefault [] (Maybe.map (\sheet -> List.map (Html.map FromFolder) (Folder.view sheet)) model.folder) ++ Ssh.view FromSsh model.ssh
                                            , modelChip = Ui.ModelSettings.chip FromModels Ui.ModelSettings.FromHome model.host Nothing model.models
                                            , host = model.host
                                            , searchKey = CommandKeys.keys model.keyboard "⌘K"
                                            , look = model.look
                                            , device = model.form
                                            , app =
                                                case showing of
                                                    Start.Home ->
                                                        Nothing

                                                    Start.Showing key ->
                                                        Just
                                                            { key = key
                                                            , surface =
                                                                Maybe.withDefault (surfaceOf key) (Maybe.map (\_ -> Nothing) desked)
                                                            , hosted =
                                                                Maybe.withDefault [] (Maybe.map (\shown -> Desk.hosted (deskContext shown) model.desk) desked)
                                                            , title =
                                                                Maybe.withDefault
                                                                    (case ( key, Chats.surfaceWidth model.chats, deviceOf model ) of
                                                                        ( "view:threads", Just Ui.Editor.Beside, Surface.Desk ) ->
                                                                            "Chats"

                                                                        ( "view:threads", Just _, _ ) ->
                                                                            "Editor"

                                                                        ( "tab:doc:store", _, _ ) ->
                                                                            "Store"

                                                                        ( "view:browser", _, _ ) ->
                                                                            "Browser" ++ Maybe.withDefault "" (Maybe.map (\frame -> " · " ++ frame) (Browsing.address model.browsing))

                                                                        _ ->
                                                                            Maybe.withDefault (Maybe.withDefault (Faces.face faced key Mosaic.Medium).title (Maybe.map .title (tiledCode.tiles key))) (Maybe.map .title (storeWindow key)))
                                                                    (Maybe.map (\_ -> "Editor") desked)
                                                            , back =
                                                                case ( key, Chats.surfaceWidth model.chats ) of
                                                                    ( "view:threads", Just _ ) ->
                                                                        Just Start.WentBackFromEditor

                                                                    _ ->
                                                                        Maybe.withDefault
                                                                            (Maybe.andThen (\_ -> if key == "view:threads" then Just Start.WentBackWorkspace else Nothing) (Chats.returning model.chats))
                                                                            (Maybe.map Just (Maybe.andThen (\link -> if link.app == key then Just Start.WentBackToChat else Nothing) model.modelLink))
                                                            }
                                            , screen = model.screen
                                            , extras = barredIn model ++ Microphone.barred FromMicrophone model.microphone
                                            , chat = Chats.shownKey model.chats
                                            , chatDraft = model.chats.draft
                                            , agents = Maybe.withDefault [] (Maybe.map List.singleton (Chats.agent (\session -> Maybe.andThen identity (Maybe.map Tuple.second (List.head (List.filter (\( known, _ ) -> known == session) model.models.choices)))) model.chats))
                                            , roster = Chats.roster FromChats (\session -> Maybe.andThen identity (Maybe.map Tuple.second (List.head (List.filter (\( known, _ ) -> known == session) model.models.choices)))) model.chats
                                            , guest =
                                                case model.admission of
                                                    Invited invited _ ->
                                                        Just
                                                            { host = invited.invitation.host
                                                            , project = invited.invitation.project
                                                            , whose =
                                                                invited.invitation.host
                                                                    ++ "’s TeaIDE · "
                                                                    ++ (case invited.invitation.scope of
                                                                            Protocol.ScopeChat _ ->
                                                                                "one chat"

                                                                            Protocol.ScopeProject ->
                                                                                invited.invitation.project
                                                                       )
                                                            , onLeave = GuestLeft
                                                            }

                                                    _ ->
                                                        Nothing
                                            , chats =
                                                Maybe.withDefault
                                                    (if showing == Start.Showing "tab:doc:store" then
                                                    [ Html.map FromStore (Html.Split.view Store.skeleton Store.appView model.store) ]

                                                else if showing == Start.Showing "view:threads" then
                                                    Chats.view FromChats
                                                        { chats = model.chats
                                                        , you = Maybe.withDefault { name = Maybe.withDefault "" (Maybe.map .name model.me), colour = Ui.Os.Gray } model.start.here.you
                                                        , seat =
                                                            case model.admission of
                                                                Invited invited _ ->
                                                                    case invited.invitation.scope of
                                                                        Protocol.ScopeChat _ ->
                                                                            Chats.GuestOfChat "Opening the chat…"

                                                                        Protocol.ScopeProject ->
                                                                            Chats.GuestOfProject (invited.invitation.host ++ " hasn’t opened a chat yet. You’ll land in it when they do.")

                                                                Seated ->
                                                                    Chats.AtHome

                                                                Lapsed _ ->
                                                                    Chats.AtHome
                                                        , present = model.start.here.others
                                                        , writer =
                                                            case model.admission of
                                                                Invited invited _ ->
                                                                    let
                                                                        host =
                                                                            invited.invitation.host

                                                                        leaves =
                                                                            host ++ " answers anything that runs code or leaves " ++ host ++ "’s computer."
                                                                    in
                                                                    case ( Chats.heardIn model.chats, invited.role ) of
                                                                        ( Just _, Protocol.RoleBuilder ) ->
                                                                            Ui.Chat.Visiting (host ++ " sees what you write here.")

                                                                        ( Just _, Protocol.RoleApprover ) ->
                                                                            Ui.Chat.Visiting (host ++ " sees what you write here.")

                                                                        ( _, Protocol.RoleGuest ) ->
                                                                            Ui.Chat.Reading ("You can watch. Writing here needs " ++ host ++ " to give you more.")

                                                                        ( _, Protocol.RoleMember ) ->
                                                                            Ui.Chat.Reading ("You can read along and comment on lines. Writing here needs " ++ host ++ " to let you drive the agents.")

                                                                        ( Nothing, Protocol.RoleBuilder ) ->
                                                                            Ui.Chat.Visiting ("You can drive the agents. " ++ leaves)

                                                                        ( Nothing, Protocol.RoleApprover ) ->
                                                                            Ui.Chat.Visiting ("You can drive the agents and allow what runs code or leaves " ++ host ++ "’s computer.")

                                                                _ ->
                                                                    Ui.Chat.Owning
                                                        , adder =
                                                            case model.admission of
                                                                Invited _ _ ->
                                                                    Just (Ui.Os.BringsAgent (FromStart (Start.Shared (Start.Sharing (Start.AgentsTab Start.Adding)))))

                                                                _ ->
                                                                    Maybe.map (\_ -> Ui.Os.AddsAgent (FromStart (Start.Shared (Start.Sharing (Start.AgentsTab Start.Adding))))) (Dict.get "Share" model.board.hosted)
                                                        , share =
                                                            Maybe.andThen
                                                                (\hosted ->
                                                                    Maybe.andThen
                                                                        (\sheet ->
                                                                            case sheet.opener of
                                                                                Widget.OpenedByShare ->
                                                                                    Just (FromStart (Start.Shared (Start.Sharing Start.PeopleTab)))

                                                                                _ ->
                                                                                    Nothing
                                                                        )
                                                                        (Widget.sheetOf (drawn (drawingFor hosted) ("w-" ++ widgetIdToString hosted.id) hosted))
                                                                )
                                                                (Dict.get "Share" model.board.hosted)
                                                        , chosen = \session -> Maybe.andThen identity (Maybe.map Tuple.second (List.head (List.filter (\( known, _ ) -> known == session) model.models.choices)))
                                                        , files = \diff -> Maybe.withDefault [] (Maybe.map .hunks (Dict.get (Protocol.diffIdToString diff) model.board.diffs))
                                                        , device = deviceOf model
                                                        , modelChip = \session -> Ui.ModelSettings.chip FromModels Ui.ModelSettings.FromChats model.host session model.models "ms-chat"
                                                        , modelPicker = \thinking -> Ui.ModelSettings.picker FromModels thinking model.models
                                                        , home = List.concatMap (Springboard.tiles >> List.map .key) (Chrome.home layout model.arranged).pages
                                                        , inChats =
                                                            { permissions =
                                                            List.filterMap
                                                                (\pending ->
                                                                    case pending of
                                                                        Board.Permission consent ->
                                                                            case consent.asker of
                                                                                Protocol.ForAgent asker ->
                                                                                    let
                                                                                        key =
                                                                                            Protocol.consentIdToString consent.id
                                                                                    in
                                                                                    Maybe.map
                                                                                        (\agent ->
                                                                                            { goal = agent.goal
                                                                                            , card =
                                                                                                Ui.Chat.Filed
                                                                                                    { text = Maybe.withDefault (agent.title ++ " needs permission.") consent.said
                                                                                                    , keep = Just { label = "Review", onPress = Clicked (Notices.OnConsent key) }
                                                                                                    }
                                                                                            }
                                                                                        )
                                                                                        (Dict.get (Protocol.agentIdToString asker) model.board.agents)

                                                                                _ ->
                                                                                    Nothing

                                                                        _ ->
                                                                            Nothing
                                                                )
                                                                (Board.queue model.board)
                                                        , cards =
                                                                List.filterMap
                                                                    (\appearing ->
                                                                        case appearing.place of
                                                                            Protocol.AppearsCover _ ->
                                                                                Nothing

                                                                            Protocol.AppearsInBar ->
                                                                                Nothing

                                                                            Protocol.AppearsAbove ->
                                                                                Maybe.andThen
                                                                                    (\item ->
                                                                                        case item.turn of
                                                                                            Ui.Os.Asks asks ->
                                                                                                Just (Ui.Chat.Appeared { widget = item.key, title = item.title, body = Ui.Chat.reminder asks })

                                                                                            Ui.Os.Waits _ ->
                                                                                                Nothing
                                                                                    )
                                                                                    (List.head (List.filter (\item -> item.key == widgetIdToString appearing.widget) (barredIn model)))

                                                                            _ ->
                                                                                Maybe.map
                                                                                    (\hosted ->
                                                                                        Ui.Chat.Appeared
                                                                                            { widget = widgetIdToString hosted.id
                                                                                            , title = Maybe.withDefault hosted.title (List.head (List.filterMap (\app -> if app.widget == hosted.id then Just app.title else Nothing) (Dict.values model.board.inChats)))
                                                                                            , body = Html.node "x-surface" [ attribute "surface" (widgetIdToString hosted.id) ] [ Widget.view (drawn { local = model.local, all = model.board.hosted, compositor = Nothing, hooks = roomyHooks, catalog = model.catalog, asks = BesideTheControl } ("w-" ++ widgetIdToString hosted.id) hosted) ]
                                                                                            }
                                                                                    )
                                                                                    (Dict.get (widgetIdToString appearing.widget) model.board.hosted)
                                                                    )
                                                                    (Dict.values model.board.appearing)
                                                                    ++ List.filterMap
                                                                        (\consent ->
                                                                            case ( consent.call, consent.resolution ) of
                                                                                ( Protocol.AppRights app, Board.Open ) ->
                                                                                    Just
                                                                                        (Ui.Chat.Asks
                                                                                            { title =
                                                                                                case app.reach of
                                                                                                    Just Protocol.AboveApps ->
                                                                                                        "Allow " ++ app.title ++ " to remind you?"

                                                                                                    Just Protocol.InBarOnly ->
                                                                                                        "Allow " ++ app.title ++ " in the app bar?"

                                                                                                    Nothing ->
                                                                                                        "Allow " ++ app.title ++ " in Chats?"
                                                                                            , rights = app.rights
                                                                                            , access = app.access
                                                                                            , allow = Consent consent.id Protocol.Always
                                                                                            , later = Consent consent.id Protocol.Deny
                                                                                            }
                                                                                        )

                                                                                _ ->
                                                                                    Nothing
                                                                        )
                                                                        (Dict.values model.board.consents)
                                                                    ++ Maybe.withDefault []
                                                                        (Maybe.map
                                                                            (\browsed ->
                                                                                Maybe.withDefault [] (Maybe.map (\panel -> [ Ui.Chat.Answer panel ]) (Browsing.live FromBrowser (Maybe.map FromChats browsed.stop) (browserRoom model) model.browsing))
                                                                            )
                                                                            (Chats.browsed model.chats)
                                                                        )
                                                                    ++ Maybe.withDefault [] (Maybe.map (\chat -> Browsing.pinLines FromBrowser (browserRoom model) model.browsing chat.session) (Chats.selectedChat model.chats))
                                                            , openers =
                                                                List.filterMap
                                                                    (\app ->
                                                                        if List.member Protocol.SubjectFileChanged app.opens then
                                                                            Just { widget = widgetIdToString app.widget, title = app.title }

                                                                        else
                                                                            Nothing
                                                                    )
                                                                    (Dict.values model.board.inChats)
                                                            , always = List.head (List.filterMap (\( subject, widget ) -> if subject == Protocol.SubjectFileChanged then Just (widgetIdToString widget) else Nothing) model.board.openers)
                                                            , draw =
                                                                \mode widget ->
                                                                    let
                                                                        asks =
                                                                            case mode of
                                                                                Chats.LiveWidget ->
                                                                                    BesideTheControl

                                                                                Chats.WorkingPreview ->
                                                                                    InTheSystemLayer
                                                                    in
                                                                    Maybe.map
                                                                        (\hosted ->
                                                                            { title = Maybe.withDefault hosted.title (List.head (List.filterMap (\app -> if app.widget == hosted.id then Just app.title else Nothing) (Dict.values model.board.inChats)))
                                                                            , body = Html.node "x-surface" [ attribute "surface" widget ] [ Widget.view (drawn { local = model.local, all = model.board.hosted, compositor = Nothing, hooks = roomyHooks, catalog = model.catalog, asks = asks } ("w-" ++ widget) hosted) ]
                                                                            }
                                                                        )
                                                                        (Dict.get widget model.board.hosted)
                                                            , pinned = Browsing.pinned FromBrowser (browserRoom model) model.browsing
                                                            }
                                                        }

                                                else if showing == Start.Showing "view:browser" then
                                                    [ Browsing.view FromBrowser
                                                        { title = "Browser"
                                                        , toChat = Maybe.map (\chat -> FromBrowser (Browsing.Chatted chat.session)) (Chats.selectedChat model.chats)
                                                        }
                                                        (browserRoom model)
                                                        model.browsing
                                                    ]

                                                else
                                                    [])
                                                    (Maybe.withDefault (Maybe.map (\shown -> [ Html.map FromStore shown.body ]) shownWindow) (Maybe.map (\shown -> Just [ Desk.view (deskContext shown) model.desk ]) desked))
                                            , working =
                                                List.length
                                                    (List.filter
                                                        (\agent ->
                                                            case agent.phase of
                                                                Board.Working _ ->
                                                                    True

                                                                _ ->
                                                                    False
                                                        )
                                                        (Dict.values model.board.agents)
                                                    )
                                            , offered = Faces.offered faced
                                            , held =
                                                let
                                                    review position =
                                                        { label = "Review", onPress = OpenQueue position }

                                                    asked position pending =
                                                        case pending of
                                                            Board.Question decision ->
                                                                let
                                                                    asker =
                                                                        Dict.get (Protocol.agentIdToString decision.agent) model.board.agents

                                                                    inItsChat =
                                                                        showing == Start.Showing "view:threads" && Maybe.map (\agent -> Protocol.GoalSession { goal = agent.goal }) asker == Maybe.map .session (Chats.selectedChat model.chats) && asker /= Nothing
                                                                in
                                                                if inItsChat then
                                                                    Nothing

                                                                else
                                                                Ui.Os.notice
                                                                    { key = pendingKey pending
                                                                    , held = Ui.Os.Question
                                                                    , about = Maybe.withDefault "An agent" (Maybe.map .title asker)
                                                                    , text = decision.question
                                                                    , answers =
                                                                        List.map (\option -> { label = option, onPress = Answer decision.id option }) (List.take 2 decision.options)
                                                                            ++ [ Maybe.withDefault (review position) (Maybe.map (\agent -> { label = "Open chat", onPress = ChatOpened (Protocol.goalIdToString agent.goal) }) asker) ]
                                                                    , aside = { label = "Not now", onPress = Hushed (pendingKey pending) }
                                                                    }

                                                            Board.Permission consent ->
                                                                let
                                                                    granting =
                                                                        Queue.grants consent

                                                                    about =
                                                                        case consent.asker of
                                                                            Protocol.ForAgent agent ->
                                                                                Maybe.withDefault "An agent" (Maybe.map .title (Dict.get (Protocol.agentIdToString agent) model.board.agents))

                                                                            Protocol.ForWidget widget ->
                                                                                Maybe.withDefault (widgetIdToString widget) (Maybe.map .title (Dict.get (widgetIdToString widget) model.board.hosted))

                                                                            Protocol.ForReview _ ->
                                                                                "A review"

                                                                            Protocol.ForTeaide ->
                                                                                "TeaIDE"

                                                                    firstLine text =
                                                                        let
                                                                            lines =
                                                                                String.lines (String.trim text)

                                                                            lead =
                                                                                String.trim (Maybe.withDefault "" (List.head lines))

                                                                            bare =
                                                                                if String.endsWith "\\" lead then
                                                                                    String.trim (String.dropRight 1 lead)

                                                                                else
                                                                                    lead
                                                                        in
                                                                        if String.length bare > 64 then
                                                                            String.left 64 bare ++ " …"

                                                                        else
                                                                            case lines of
                                                                                _ :: _ :: _ ->
                                                                                    bare ++ " …"

                                                                                _ ->
                                                                                    bare

                                                                    wants =
                                                                        about
                                                                            ++ " wants to "
                                                                            ++ (case consent.call of
                                                                                    Protocol.IntegrationCall call ->
                                                                                        Maybe.withDefault ("call " ++ call.integration ++ "." ++ call.tool) (Maybe.map (\command -> "run a shell command: " ++ firstLine command) (Board.shellCommand call))

                                                                                    Protocol.CommandCall call ->
                                                                                        "run " ++ call.title

                                                                                    Protocol.TeagentQuestion _ ->
                                                                                        "go on with its next call"

                                                                                    Protocol.AppRights app ->
                                                                                        "give " ++ app.title ++ " its rights"

                                                                                    Protocol.AppInstall app ->
                                                                                        "install " ++ app.title

                                                                                    Protocol.ToolchainSwitch toolchain ->
                                                                                        "use opam switch " ++ toolchain.switch

                                                                                    Protocol.MicrophoneCall _ ->
                                                                                        "use your microphone"

                                                                                    Protocol.CommandProposal proposal ->
                                                                                        "add the command " ++ proposal.title ++ " to this project"
                                                                               )

                                                                    said =
                                                                        Maybe.andThen
                                                                            (\words ->
                                                                                case String.trim (Maybe.withDefault "" (List.head (String.lines (String.trim words)))) of
                                                                                    "" ->
                                                                                        Nothing

                                                                                    line ->
                                                                                        Just line
                                                                            )
                                                                            consent.said

                                                                    details =
                                                                        case consent.call of
                                                                            Protocol.AppRights app ->
                                                                                app.rights

                                                                            _ ->
                                                                                List.drop 1 (String.lines (Maybe.withDefault "" consent.said))
                                                                in
                                                                Maybe.map (Ui.Os.detailed details)
                                                                    (Ui.Os.notice
                                                                    { key = pendingKey pending
                                                                    , held = Ui.Os.Consent
                                                                    , about = about
                                                                    , text =
                                                                        case ( consent.call, said ) of
                                                                            ( Protocol.AppRights app, _ ) ->
                                                                                "Allow " ++ app.title ++ " to use these permissions?"

                                                                            ( Protocol.IntegrationCall call, Just line ) ->
                                                                                case ( Board.shellCommand call, List.drop 1 (String.lines (String.trim (Maybe.withDefault "" consent.said))) ) of
                                                                                    ( Just _, [] ) ->
                                                                                        wants

                                                                                    ( Just command, _ ) ->
                                                                                        line ++ ": " ++ firstLine command

                                                                                    _ ->
                                                                                        line

                                                                            ( _, Just line ) ->
                                                                                line

                                                                            ( _, Nothing ) ->
                                                                                wants
                                                                    , answers =
                                                                        { label = granting.allow, onPress = Consent consent.id Once }
                                                                            :: List.map (\label -> { label = label, onPress = Consent consent.id Always }) (Maybe.withDefault [] (Maybe.map List.singleton granting.always))
                                                                            ++ [ { label = "Deny", onPress = Consent consent.id Deny }, review position ]
                                                                    , aside = { label = "Not now", onPress = Hushed (pendingKey pending) }
                                                                    }
                                                                    )

                                                            Board.Requested access ->
                                                                Ui.Os.notice
                                                                    { key = pendingKey pending
                                                                    , held = Ui.Os.Consent
                                                                    , about = access.name
                                                                    , text = access.name ++ " asks for access: allow " ++ access.capability ++ "?"
                                                                    , answers = [ { label = "Allow", onPress = AnswerAccess access.id Protocol.AllowAccess }, { label = "Deny", onPress = AnswerAccess access.id Protocol.DenyAccess }, review position ]
                                                                    , aside = { label = "Not now", onPress = Hushed (pendingKey pending) }
                                                                    }

                                                            _ ->
                                                                Nothing

                                                    owed =
                                                        List.filterMap
                                                            (\asked ->
                                                                let
                                                                    owedKey =
                                                                        "owed:" ++ Protocol.conversationIdToString asked.conversation ++ "/" ++ asked.agent ++ "/" ++ String.fromInt asked.ask
                                                                in
                                                                if asked.owner.name == Maybe.withDefault (Maybe.withDefault "" (Maybe.map .name model.me)) (Maybe.map .name model.start.here.you) then
                                                                    Ui.Os.notice
                                                                        (case asked.about of
                                                                            Protocol.AboutRunning running ->
                                                                                { key = owedKey
                                                                                , held = Ui.Os.Consent
                                                                                , about = "Your " ++ asked.name
                                                                                , text = "Your " ++ asked.name ++ " wants to run " ++ running.command ++ " in its lane"
                                                                                , answers =
                                                                                    [ { label = "Allow once", onPress = AnswerOwed asked Protocol.OwnerYes }
                                                                                    , { label = "Always in its lane", onPress = AnswerOwed asked Protocol.OwnerAlways }
                                                                                    , { label = "Deny", onPress = AnswerOwed asked Protocol.OwnerNo }
                                                                                    ]
                                                                                , aside = { label = "Not now", onPress = Hushed owedKey }
                                                                                }

                                                                            Protocol.AboutRequest request ->
                                                                                { key = owedKey
                                                                                , held = Ui.Os.Consent
                                                                                , about = request.from ++ " asks your " ++ asked.name
                                                                                , text = request.from ++ " asks your " ++ asked.name ++ ": " ++ request.text
                                                                                , answers =
                                                                                    [ { label = "Accept", onPress = AnswerOwed asked Protocol.OwnerYes }
                                                                                    , { label = "Decline", onPress = AnswerOwed asked Protocol.OwnerNo }
                                                                                    , { label = "Accept and always from " ++ request.from ++ " in this room", onPress = AnswerOwed asked Protocol.OwnerAlways }
                                                                                    ]
                                                                                , aside = { label = "Not now", onPress = Hushed owedKey }
                                                                                }
                                                                        )

                                                                else
                                                                    Nothing
                                                            )
                                                            (Dict.values model.board.owed)

                                                    told =
                                                        List.filterMap
                                                            (\toast ->
                                                                case toast.severity of
                                                                    Fault ->
                                                                        Ui.Os.notice { key = "notice:" ++ String.fromInt toast.number, held = Ui.Os.Fault, about = "TeaIDE", text = toast.text, answers = [], aside = { label = "Dismiss", onPress = Dismissed toast.number } }

                                                                    _ ->
                                                                        Nothing
                                                            )
                                                            model.toasts

                                                    setAside =
                                                        case List.filter (\aside -> aside.seq > Maybe.withDefault 0 (Maybe.andThen String.toInt (Arrange.picked "" "set-aside" model.arranged))) model.asides of
                                                            [] ->
                                                                []

                                                            newest :: older ->
                                                                List.filterMap Ui.Os.notice
                                                                [ { key = "aside:" ++ String.fromInt newest.seq
                                                                  , held = Ui.Os.News
                                                                  , about =
                                                                        case older of
                                                                            [] ->
                                                                                "A log line was set aside"

                                                                            _ :: _ ->
                                                                                String.fromInt (List.length older + 1) ++ " log lines were set aside"
                                                                  , text = "Seq " ++ String.fromInt newest.seq ++ ", " ++ newest.why ++ ". The rest of the log goes on."
                                                                  , answers = [ { label = "Open", onPress = AsideOpened newest } ]
                                                                  , aside = { label = "Dismiss", onPress = AsideSeen newest.seq }
                                                                  }
                                                                ]
                                                in
                                                System.queue { key = \shown -> (Ui.Os.noticed shown).key, aside = model.hushed }
                                                    ((case model.admission of
                                                        Invited _ _ ->
                                                            []

                                                        Seated ->
                                                            List.filterMap identity (List.indexedMap asked (Board.queue model.board))

                                                        Lapsed _ ->
                                                            []
                                                     )
                                                        ++ owed
                                                        ++ told
                                                        ++ setAside
                                                    )
                                            , stop = \key -> Ruled (Widget.StopGoal (String.dropLeft 6 key))
                                            , more = OpenQueue 0
                                            , history =
                                                let
                                                    stepTo way =
                                                        Maybe.andThen
                                                            (\walk ->
                                                                case walk of
                                                                    ThroughFiles ->
                                                                        Maybe.map (\target -> { label = Maybe.withDefault target.path (List.head (List.reverse (String.split "/" target.path))), onPress = Stepped way })
                                                                            (case way of
                                                                                Earlier ->
                                                                                    Visits.earlier model.fileVisits

                                                                                Later ->
                                                                                    Visits.later model.fileVisits
                                                                            )

                                                                    ThroughChats ->
                                                                        Maybe.map
                                                                            (\target ->
                                                                                { label = Maybe.withDefault "Chats" (Maybe.andThen (\chat -> Maybe.map .title (List.head (List.filter (\row -> row.session == chat.session) model.chats.rows))) target)
                                                                                , onPress = Stepped way
                                                                                }
                                                                            )
                                                                            (case way of
                                                                                Earlier ->
                                                                                    Visits.earlier model.chatVisits

                                                                                Later ->
                                                                                    Visits.later model.chatVisits
                                                                            )
                                                            )
                                                            (walkOf model)
                                                in
                                                { back = stepTo Earlier, forward = stepTo Later }
                                            , pairing =
                                                Maybe.map
                                                    (\ask ->
                                                        { key = ask.pairing
                                                        , about = "▲ Waiting for you"
                                                        , from = " · Your devices"
                                                        , question = "“" ++ ask.name ++ "” asks to reach this Mac"
                                                        , said = "It is signed in as you and came through TeaIDE’s cloud. If it’s your phone, type this code on it:"
                                                        , code = ask.code
                                                        , lasting = { before = "Works once, for ", clock = Ui.Os.Running (round (ask.expires * 1000)), after = ". The cloud can’t let a phone in without it." }
                                                        , presses =
                                                            [ { weight = Ui.Os.Plain, label = "Not mine", onPress = Commanded (DeviceDecline { pairing = ask.pairing }) }
                                                            , { weight = Ui.Os.Light, label = "Make a new code", onPress = Commanded (DevicePair { replaces = Just ask.pairing }) }
                                                            ]
                                                        }
                                                    )
                                                    (case model.session of
                                                        Phone.Linked ->
                                                            List.head model.asks

                                                        _ ->
                                                            Nothing
                                                    )
                                            , nudge =
                                                let
                                                    asked said =
                                                        Just
                                                            { about = "Notifications"
                                                            , glyph = "notification"
                                                            , question = "Tell you when an agent needs you?"
                                                            , said = said
                                                            , primary = { label = "Turn on", onPress = PushOn }
                                                            , secondary = { label = "Not now", onPress = PushLater }
                                                            }
                                                in
                                                case ( model.pushAsked, model.session ) of
                                                    ( PushUnasked, Phone.Paired { pushing } ) ->
                                                        case pushing of
                                                            Phone.Off ->
                                                                asked "TeaIDE tells this phone when an agent asks, wants consent or finishes, even when it is closed."

                                                            Phone.Unsupported reason ->
                                                                asked reason

                                                            _ ->
                                                                Nothing

                                                    _ ->
                                                        Nothing
                                            }

                                docked =
                                    Code.docked FromCode model.code
                            in
                            [ Chrome.view
                                { act = Acted
                                , arrange = Rearranged layout.name
                                , start = FromStart
                                }
                                { surfaces = tiledCode.surfaces
                                , home = homed
                                , evidence = Review.evidence model.board active
                                , board = boardCanvas
                                , threads = Html.Split.view (Threads.skeleton Threads.Pane) (Threads.view Threads.Pane FromThreads) model.threads
                                , outline = docked.outline
                                , diagnostics = docked.problems
                                , widget = \widget -> Maybe.map (\hosted -> drawn (drawingFor hosted) ("w-" ++ widgetIdToString hosted.id) hosted) (Dict.get widget model.board.hosted)
                                , waiting = List.length (Board.queue model.board)
                                }
                                model.arranged
                                layout
                                desktop
                            ]

                        Nothing ->
                            waiting "The workspace pack has no layout" ("Add a layout to " ++ id_ ++ ".elm: the desktop's layouts list is empty.")

                Just (Err error) ->
                    [ Html.div [ class "wb-waiting" ]
                        [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                            [ Widget.view (Notification { kind = Widget.Error, title = "The workspace pack drew something that is not a desktop", subtitle = id_ ++ "'s view must return a Desktop." })
                            , Widget.view (Code (Decode.errorToString error))
                            ]
                        ]
                    , toasting
                    ]

                Nothing ->
                    starting "The core is building the workspace pack."

        _ ->
            starting ("The core is building the workspace pack " ++ id_ ++ " from packs/home.")
           )


searching : Model -> Maybe Palette.Model
searching model =
    case model.overlay of
        Searching palette ->
            Just palette

        _ ->
            Nothing


sources : Model -> List String
sources model =
    [ "integrations", "widgets", Debugging.stateSource, Debugging.breakpointsSource, noticesSource model.viewer, viewerSource model.viewer ]
        ++ [ Changes.source ]
        ++ List.map Conversation.source (Maybe.withDefault [] (Maybe.map List.singleton (talking model)))
        ++ [ Threads.source model.threads ]
        ++ (if homeShown model == Just (Start.Showing "view:threads") then
                Chats.sources model.chats

            else if searching model /= Nothing then
                Chats.listed

            else
                []
           )


talking : Model -> Maybe String
talking model =
    case model.overlay of
        Conversing (Conversation.Talking talked) ->
            Just talked.id

        _ ->
            Nothing


feed : Command -> Cmd Msg
feed command =
    browser (Encode.object [ ( "action", Encode.string "feed" ), ( "command", Protocol.encodeCommand command ) ])


noticesSource : String -> String
noticesSource viewer =
    "mcp:agents/notifications?" ++ Encode.encode 0 (Encode.object [ ( "viewer", Encode.string viewer ) ])


viewerSource : String -> String
viewerSource viewer =
    "mcp:agents/viewer?" ++ Encode.encode 0 (Encode.object [ ( "viewer", Encode.string viewer ) ])


assisting : String -> Int -> List ( String, Encode.Value ) -> Command
assisting tool number fields =
    ToolCall { call = "assist:" ++ tool ++ ":" ++ String.fromInt number, integration = "agents", tool = tool, arguments = Encode.object fields }


nextOf : Model -> Aim.Next
nextOf model =
    Aim.next
        (case Arrange.picked "" "IdeAgents/goal" model.arranged of
            Just "new" ->
                Aim.Fresh

            picked ->
                Maybe.withDefault Aim.Fresh
                    (Maybe.map (\goal -> Aim.Following goal.id)
                        (List.head
                            (List.filterMap identity
                                [ Maybe.andThen (\goal -> List.head (List.filter (\found -> Protocol.goalIdToString found.id == goal) model.board.goals)) picked
                                , Maybe.andThen
                                    (\goal ->
                                        case goal.course of
                                            Board.Ended _ _ ->
                                                Nothing

                                            _ ->
                                                Just goal
                                    )
                                    (List.head (List.reverse model.board.goals))
                                ]
                            )
                        )
                    )
        )
        model.board.goals


sessionCall : String -> Int -> List ( String, Encode.Value ) -> Command
sessionCall tool number fields =
    ToolCall { call = "session:" ++ tool ++ ":" ++ String.fromInt number, integration = "agents", tool = tool, arguments = Encode.object fields }


reached : Notices.Target -> Model -> ( Model, Cmd Msg )
reached target model =
    let
        closed =
            { model | panel = PanelShut }

        queued matches =
            Maybe.withDefault ( { closed | overlay = Bare }, Cmd.none )
                (Maybe.map (\position -> ( { closed | overlay = Reviewing position, note = "" }, Cmd.none ))
                    (List.head
                        (List.filterMap
                            (\( position, pending ) ->
                                if matches pending then
                                    Just position

                                else
                                    Nothing
                            )
                            (List.indexedMap Tuple.pair (Board.queue model.board))
                        )
                    )
                )
    in
    case target of
        Notices.OnDecision key ->
            queued (\pending -> pendingKey pending == "decision:" ++ key)

        Notices.OnConsent key ->
            queued (\pending -> pendingKey pending == "consent:" ++ key)

        Notices.OnDiff key ->
            queued (\pending -> pendingKey pending == "diff:" ++ key)

        Notices.OnConflict key ->
            queued (\pending -> pendingKey pending == "conflict:" ++ key)

        Notices.OnAgent _ ->
            ( { closed | overlay = Bare }, Cmd.none )

        Notices.OnGoal _ ->
            ( { closed | overlay = Bare }, Cmd.none )

        Notices.OnQuestion key ->
            ( Maybe.withDefault closed (Maybe.map (\id -> { closed | overlay = Conversing (Conversation.Talking { id = id, draft = "" }), thread = Nothing }) (Ask.thread key model.questions)), Cmd.none )


{-| Which way a step through an app's history goes: back to where it was, or forward again.
-}
type Way
    = Earlier
    | Later


{-| Which history the app shown walks: the files the editor showed, or the chats.
-}
type Walk
    = ThroughFiles
    | ThroughChats


walkOf : Model -> Maybe Walk
walkOf model =
    Maybe.andThen
        (\showing ->
            case showing of
                Start.Showing "view:threads" ->
                    Just ThroughChats

                Start.Showing key ->
                    if key == "view:explorer" || String.startsWith "tab:" key then
                        Just ThroughFiles

                    else
                        Nothing

                Start.Home ->
                    Nothing
        )
        (homeShown model)


{-| A widget's calls that wait for the person's yes, said on the widget itself, each with the way to its card.
-}
waitingForYou : Model -> WidgetId -> List (Html Msg)
waitingForYou model widget =
    List.filterMap
        (\consent ->
            case ( consent.asker, consent.resolution, consent.call ) of
                ( _, _, Protocol.MicrophoneCall _ ) ->
                    Nothing

                ( Protocol.ForWidget asker, Board.Open, _ ) ->
                    if asker == widget then
                        Just
                            (Html.div [ class "wb-waiting-for-you cds--stack-horizontal cds--stack-scale-3", attribute "data-consent" (Protocol.consentIdToString consent.id) ]
                                [ Html.node "cds-inline-notification"
                                    [ attribute "kind" "info"
                                    , attribute "low-contrast" ""
                                    , attribute "hide-close-button" ""
                                    , attribute "subtitle"
                                        (case consent.call of
                                            Protocol.IntegrationCall call ->
                                                call.integration ++ "." ++ call.tool ++ " runs once you allow it."

                                            Protocol.CommandCall call ->
                                                call.title ++ " runs once you allow it."

                                            Protocol.TeagentQuestion _ ->
                                                "Its next call runs once you allow it."

                                            Protocol.AppRights app ->
                                                app.title ++ " runs with its rights once you allow them."

                                            Protocol.AppInstall app ->
                                                app.title ++ " is installed once you allow it."

                                            Protocol.ToolchainSwitch toolchain ->
                                                "TeaIDE uses opam switch " ++ toolchain.switch ++ " once you allow it."

                                            Protocol.MicrophoneCall _ ->
                                                "It records one clip once you allow it."

                                            Protocol.CommandProposal proposal ->
                                                "TeaIDE adds " ++ proposal.title ++ " to .teaide/commands.json once you allow it."
                                        )
                                    ]
                                    [ Ui.Notification.title "Waiting for your yes" ]
                                , Html.node "cds-button" [ attribute "kind" "primary", attribute "size" "sm", class "wb-waiting-open", Html.Events.onClick (Clicked (Notices.OnConsent (Protocol.consentIdToString consent.id))) ] [ Html.text "Review the call" ]
                                ]
                            )

                    else
                        Nothing

                _ ->
                    Nothing
        )
        (Dict.values model.board.consents)


leadsElsewhere : Board.Board -> Protocol.DecisionId -> String -> Maybe Protocol.Elsewhere
leadsElsewhere board decision choice =
    Maybe.andThen
        (\elsewhere ->
            case elsewhere of
                Protocol.MachineForm form ->
                    if form.choice == choice then
                        Just elsewhere

                    else
                        Nothing
        )
        (Maybe.andThen .elsewhere (Dict.get (Protocol.decisionIdToString decision) board.decisions))


pendingKey : Pending -> String
pendingKey pending =
    case pending of
        Board.Question decision ->
            "decision:" ++ Protocol.decisionIdToString decision.id

        Board.Review diff ->
            "diff:" ++ Protocol.diffIdToString diff.id

        Board.Permission consent ->
            "consent:" ++ Protocol.consentIdToString consent.id

        Board.Clash conflict ->
            "conflict:" ++ Protocol.diffIdToString conflict.diff

        Board.Proposed proposal ->
            "proposal:" ++ Protocol.proposalIdToString proposal.id

        Board.Requested access ->
            "access:" ++ Protocol.accessIdToString access.id

        Board.External pull ->
            "pull:" ++ Protocol.pullIdToString pull.snapshot.pull


summoned : String -> Model -> ( Model, Cmd Msg )
summoned prefix model =
    let
        ( palette, commands ) =
            Palette.start prefix
    in
    ( { model | overlay = Searching palette, tools = Palette.catalog model.catalog, focusing = Just { id = "file-search", frames = 6 } }
    , Cmd.batch (ownersOnly model (Cmd.batch (List.map send Ssh.sought)) :: browser (Encode.object [ ( "action", Encode.string "remember-command-origin" ) ]) :: focus "file-search" :: browser (Encode.object [ ( "action", Encode.string "caret-end" ), ( "id", Encode.string "file-search" ), ( "value", Encode.string prefix ) ]) :: List.map send commands)
    )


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
        Order order ->
            ( { model | code = Code.ordered order model.code }, Cmd.none )

        Arranged grouping ->
            ( { model | code = Code.grouped grouping model.code }, Cmd.none )

        Changes against ->
            case Code.activePath model.code of
                Just path ->
                    let
                        ( code, commands ) =
                            Code.openChanges path against model.code
                    in
                    ( { model | code = code }, Cmd.batch (List.map send commands) )

                Nothing ->
                    ( notice Caution "Open a file first: its changes open beside it." model, Cmd.none )

        DiffLayout ->
            ( { model | code = Code.toggleLayout model.code }, Cmd.none )

        Blame ->
            ( { model | code = Code.toggleBlame model.code }, Cmd.none )

        Problems ->
            acted (Widget.ShowView "problems") model

        Terminal ->
            acted (Widget.ToggleView "terminal") model

        Debug move ->
            let
                ( code, commands ) =
                    Code.step move model.code
            in
            ( { model | code = code }, Cmd.batch (List.map send commands) )

        Prefix prefix ->
            summoned prefix model

        InFiles field ->
            acted (Widget.ShowView "search") { model | overlay = Bare, focusing = Just { id = fieldId field, frames = 60 } }

        Reopen ->
            case model.closed of
                path :: rest ->
                    update (OpenFile path Nothing Nothing) { model | closed = rest }

                [] ->
                    ( notice Caution "No closed editor to reopen." model, Cmd.none )

        ShowThreads ->
            acted (Widget.ShowView "threads") model

        ResetLayout ->
            Maybe.withDefault ( model, Cmd.none ) (Maybe.map (\current -> rearranged current.name [ Arrange.Reset ] model) (sceneOf model))

        SaveLayoutCode ->
            update SaveLayout model

        PairPhones ->
            update OpenPhones model

        Exporting scope ->
            ( model, send (EvidenceExport { scope = scope }) )

        Running msg ->
            update msg model

        Saying words ->
            ( { model | overlay = Bare }, send (InputSubmit { text = words }) )

        Safely safety ->
            ( { model | safety = safety }
            , browser
                (Encode.object
                    [ ( "action", Encode.string "safe" )
                    , ( "mode"
                      , Encode.string
                            (case safety of
                                StarterOnly ->
                                    "safe"

                                Layered ->
                                    "layered"
                            )
                      )
                    ]
                )
            )


{-| The widgets whose root is a screen, with their titles and trees.
-}
screens : Board -> List { id : WidgetId, title : String, parts : List Protocol.WidgetPart }
screens board =
    List.filterMap
        (\hosted ->
            case ( hosted.shown, hosted.shape ) of
                ( Board.Live, Protocol.ScreenShape screen ) ->
                    Just { id = hosted.id, title = screen.title, parts = hosted.parts }

                _ ->
                    Nothing
        )
        (Board.widgets board)


paletteContext : Model -> Palette.Context Action
paletteContext model =
    let
        command id name keys action =
            iconed "keyboard" id name keys action

        iconed icon id name keys action =
            { id = id, name = name, keys = CommandKeys.keys model.keyboard keys, icon = icon, action = action }

        owned found =
            case model.admission of
                Invited _ _ ->
                    []

                _ ->
                    found

        layoutCommands current =
            [ command "layout-reset" ("Reset the layout " ++ current.name) "" ResetLayout
            , command "layout-save" ("Save the layout " ++ current.name ++ " as code") "" SaveLayoutCode
            ]

        stepping =
            [ command "debug-continue" "Debug: Continue" "F5" (Debug Debugging.Continue)
            , command "debug-step-over" "Debug: Step over" "F10" (Debug Debugging.StepOver)
            , command "debug-step-in" "Debug: Step into" "F11" (Debug Debugging.StepIn)
            , command "debug-step-out" "Debug: Step out" "⇧F11" (Debug Debugging.StepOut)
            , command "debug-pause" "Debug: Pause" "F6" (Debug Debugging.Pause)
            , command "debug-stop" "Debug: Stop" "⇧F5" (Debug Debugging.Stop)
            ]
    in
    { starters =
        owned
            [ iconed "edit" "new-chat" "New chat" "⌘N" (Running NewChat)
            , iconed "folder" "open-folder" "Open a folder" "⌘O" (Running FolderSought)
            , iconed "virtual-machine" "machine-connect" "Connect to a server over SSH" "⇧⌘S" (Running (SshAsked ""))
            , iconed "settings" "model-settings" "Model settings" "⌘," (Running (FromModels (Ui.ModelSettings.Open Ui.ModelSettings.FromCommands)))
            ]
    , chats =
        List.map
            (\one -> { key = "chat:" ++ Chats.chatKey one.chat, icon = "chat", title = one.title, detail = one.project, aside = one.aside, action = Running (ChatFound one.chat) })
            (Chats.findable model.chats)
    , servers =
        owned
            (List.map
                (\one ->
                    { key = "server:" ++ one.called
                    , icon = "virtual-machine"
                    , title = one.called
                    , detail = one.at
                    , aside =
                        case one.link of
                            Ssh.Connected ->
                                Ui.Find.Good "Connected"

                            Ssh.Apart ->
                                Ui.Find.Quiet
                    , action = Running (SshAsked one.called)
                    }
                )
                (Ssh.servers model.servers)
            )
    , projects =
        case model.session of
            Phone.Paired _ ->
                []

            _ ->
                owned (List.map (\one -> { key = "project:" ++ one.folder, icon = "branch", title = one.name, detail = one.at, aside = Ui.Find.Said "Project", action = Running (ProjectFound one.folder) }) (Chats.elsewhere model.chats))
    , ask = Running << WordsAsked
    , hint =
        case deviceOf model of
            Surface.Phone ->
                "Search everything"

            Surface.Desk ->
                "Search chats, files, servers and actions"
    , commands =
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
        , command "ask-selection" "Ask agents about the selection" "⌘K" (Order Code.AskSelection)
        , command "threads" "Show the Ask threads" "" ShowThreads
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
        , command "agents" "Show Agents" "" (Running (Acted (Widget.OpenRef Widget.BoardRef)))
        , command "widgets" "Show Widgets" "" (Running (Acted (Widget.OpenRef Widget.GalleryRef)))
        , command "projects" "Show Projects" "" (Running (Acted (Widget.OpenRef Widget.ProjectsRef)))
        , command "store" "Open the Store" "" (Running (ShowStore Store.Browse))
        , command "store-installed" "Store: installed apps and updates" "" (Running (ShowStore Store.Owned))
        , command "toolchain" "Which toolchain does this project use?" "" (Saying "which toolchain")
        , command "phones" "Pair a phone or a tablet" "" PairPhones
        , command "evidence-this-month" "Export evidence for this month" "" (Exporting Protocol.EvidenceThisMonth)
        , command "evidence-last-month" "Export evidence for last month" "" (Exporting Protocol.EvidenceLastMonth)
        , command "goal" "Give the agents a goal" "⌘I" (Running FocusComposer)
        ]
            ++ (case model.room of
                    InProject ->
                        [ command "change-model" "Change model" "" (Running QuickModel) ]
                            ++ List.map
                                (\action ->
                                    case action of
                                        Protocol.ReviewWorkingTree ->
                                            command "review-working-tree" "Review uncommitted changes" "" (Running (RunProviderAction action))
                                )
                                (Ui.ModelSettings.actions model.models)

                    InLauncher ->
                        []
               )
            ++ List.map (\screen -> command ("screen:" ++ widgetIdToString screen.id) ("Show " ++ screen.title) "" (Running (Acted (Widget.OpenRef (Widget.HostedRef (widgetIdToString screen.id)))))) (screens model.board)
            ++ Maybe.withDefault [] (Maybe.map (\current -> layoutCommands current) (sceneOf model))
            ++ Maybe.withDefault []
                (Maybe.map
                    (\desktop ->
                        List.map (\offer -> command ("desktop:" ++ offer.id) offer.title offer.keys (Running offer.run))
                            (Chrome.offered (Maybe.withDefault "" (Maybe.map .name (sceneOf model))) desktop).commands
                    )
                    (desktopOf model)
                )
            ++ [ case model.safety of
                    Layered ->
                        command "workspace-safe" "Reload in safe mode: the starter alone, no layers" "" (Safely StarterOnly)

                    StarterOnly ->
                        command "workspace-layers" "Leave safe mode: every layer of the workspace" "" (Safely Layered)
               ]
            ++ stepping
    , tools = model.tools
    , outline = Code.outline model.code
    , active = Code.activePath model.code
    , recent = model.recent
    }


chatsShown : Msg -> Model -> ( Model, Cmd Msg )
chatsShown next model =
    let
        ( opened, opening ) =
            startEvent (Start.Opened "view:threads") { model | overlay = Bare }
    in
    Tuple.mapSecond (\asked -> Cmd.batch [ opening, asked ]) (update next opened)


storeShown : ( Store.Model, List Protocol.Command ) -> Model -> ( Model, Cmd Msg )
storeShown ( store, commands ) model =
    let
        start =
            model.start

        key =
            "tab:doc:store"
    in
    ( { model | store = store, start = { start | showing = Start.Showing key, recent = key :: List.filter ((/=) key) start.recent }, modelLink = Nothing }
    , Cmd.batch (List.map send commands)
    )


storeAnswered : ( Store.Model, List Protocol.Command, Maybe Store.Order ) -> Model -> ( Model, Cmd Msg )
storeAnswered ( store, commands, order ) model =
    let
        sent =
            Cmd.batch (List.map send commands)
    in
    case order of
        Just (Store.OpenApp opens) ->
            Tuple.mapSecond (\opening -> Cmd.batch [ sent, opening ]) (startEvent (Start.Opened ("tab:doc:widget:" ++ opens)) { model | store = store })

        Just (Store.Arrived { opens, landing }) ->
            let
                key =
                    "tab:doc:widget:" ++ opens

                ( placed, placing ) =
                    startEvent (Start.PinnedKey key) { model | store = store }

                ( shown, showing ) =
                    case landing of
                        Store.OnItsScreen ->
                            startEvent (Start.Opened key) placed

                        Store.InTheStore ->
                            ( placed, Cmd.none )
            in
            ( shown, Cmd.batch [ sent, placing, showing ] )

        Just (Store.Left opens) ->
            Tuple.mapSecond (\leaving -> Cmd.batch [ sent, leaving ]) (startEvent (Start.UnpinnedKey ("tab:doc:widget:" ++ opens)) { model | store = store })

        Just (Store.AskAgent words) ->
            let
                ( next, openChats ) =
                    startEvent (Start.Opened "view:threads") { model | store = store, overlay = Bare }

                ( chats, command ) =
                    Chats.worded words next.chats
            in
            ( { next | chats = chats }, Cmd.batch [ sent, openChats, send command ] )

        Nothing ->
            ( { model | store = store }, sent )


hostsDid : ( Hosts.Model, List Protocol.Command, Maybe Hosts.Order ) -> Model -> ( Model, Cmd Msg )
hostsDid ( hosts, commands, order ) model =
    let
        sent =
            List.map send commands
    in
    case order of
        Just (Hosts.Navigate url) ->
            ( { model | hosts = hosts }, Cmd.batch (browser (Encode.object [ ( "action", Encode.string "go" ), ( "url", Encode.string url ) ]) :: sent) )

        Just (Hosts.OpenInCode path) ->
            Tuple.mapSecond (\command -> Cmd.batch (command :: sent)) (update (OpenFile path Nothing Nothing) { model | hosts = hosts })

        Just (Hosts.OpenThread thread) ->
            Tuple.mapSecond (\command -> Cmd.batch (command :: sent)) (update (FromThreads (Threads.Opened thread)) { model | hosts = hosts })

        Nothing ->
            ( { model | hosts = hosts }, Cmd.batch sent )


notice : Severity -> String -> Model -> Model
notice severity text model =
    { model | toasts = List.take 3 ({ number = model.told, severity = severity, text = text } :: model.toasts), told = model.told + 1 }


problemNotice : Protocol.Problem -> Model -> Model
problemNotice problem model =
    let
        shown : Maybe Severity
        shown =
            case problem of
                Protocol.DiffSettled _ ->
                    Just Caution

                Protocol.DecisionSettled _ ->
                    Just Caution

                Protocol.NoChanges _ ->
                    Just Caution

                Protocol.FileChanged _ ->
                    Just Caution

                Protocol.VersionConflict _ ->
                    Just Caution

                Protocol.DiffOutdated _ ->
                    Just Caution

                Protocol.RouterNotConnected ->
                    Nothing

                Protocol.FrameUnsendable _ ->
                    Nothing

                Protocol.CommandNotJson _ ->
                    Nothing

                Protocol.CommandUnreadable _ ->
                    Nothing

                Protocol.ModelNotConfigured _ ->
                    Just Caution

                Protocol.WidgetExists _ ->
                    Just Caution

                Protocol.PathOutside _ ->
                    Just Caution

                Protocol.FileMissing _ ->
                    Just Caution

                Protocol.FileBinary _ ->
                    Just Caution

                Protocol.FileTooLarge _ ->
                    Just Caution

                _ ->
                    Just Fault
    in
    Maybe.withDefault model (Maybe.map (\kind -> notice kind (problemText (ownerName model) problem) { model | chats = Chats.reviewRefused model.chats }) shown)


ownerName : Model -> String
ownerName model =
    case model.admission of
        Invited invited _ ->
            invited.invitation.host

        Seated ->
            "the owner of this TeaIDE"

        Lapsed _ ->
            "the owner of this TeaIDE"


toolText : String -> Protocol.Problem -> String
toolText owner problem =
    case problem of
        Protocol.ToolFailed failed ->
            Result.withDefault failed.report (Decode.decodeString (Decode.field "text" Decode.string) failed.report)

        other ->
            problemText owner other


problemText : String -> Protocol.Problem -> String
problemText owner problem =
    let
        widget id =
            "The widget " ++ widgetIdToString id
    in
    case problem of
        Protocol.AttachmentRefused p ->
            "TeaIDE could not keep " ++ p.name ++ ": " ++ p.report

        Protocol.CommandNotJson p ->
            "The core could not read the command as JSON: " ++ p.report

        Protocol.CommandUnreadable _ ->
            "The core did not understand the command."

        Protocol.FrameUnsendable p ->
            case p.seq of
                Just seq ->
                    "One event could not be read, seq " ++ String.fromInt seq ++ " (" ++ p.kind ++ ", " ++ String.fromInt p.bytes ++ " bytes). The rest of the log goes on."

                Nothing ->
                    "One answer from the core could not be sent (" ++ p.kind ++ ", " ++ String.fromInt p.bytes ++ " bytes)."

        Protocol.RouterNotConnected ->
            "The router is not connected yet."

        Protocol.DiffNotFound _ ->
            "There is no such diff in the log."

        Protocol.DiffSettled _ ->
            "This diff is already settled."

        Protocol.DiffOutdated p ->
            "The file changed after the edit, the diff was not applied: " ++ p.path

        Protocol.DiffFileUnknown p ->
            "The change has no file " ++ p.file ++ "."

        Protocol.DiffFileDecided p ->
            p.file ++ " is already accepted or discarded."

        Protocol.DiffOnDisk _ ->
            "This change is already in your files: discard its files in Changes."

        Protocol.DiscardOutdated p ->
            p.path ++ " changed after the agent's edit, so it was not put back."

        Protocol.DecisionNotFound _ ->
            "There is no such question in the log."

        Protocol.DecisionSettled _ ->
            "This question is closed: it was answered, or its agent stopped."

        Protocol.PathOutside p ->
            "Not opened: " ++ Maybe.withDefault p.path (List.head (List.reverse (String.split "/" p.path))) ++ " is outside the project"

        Protocol.FileMissing p ->
            "No such file: " ++ p.path

        Protocol.FileBinary p ->
            "A binary file, not opened: " ++ p.path

        Protocol.FileTooLarge p ->
            "The file is over 2 MB (" ++ String.fromInt p.size ++ " bytes), open it outside."

        Protocol.FileChanged _ ->
            "The file changed while you were editing it. Open it again."

        Protocol.CheckoutGone p ->
            "The chat's checkout is not there any more: " ++ p.path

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

        Protocol.FolderUntrusted _ ->
            "TeaIDE may not run code from this project yet."

        Protocol.IntegrationNeedsLogin p ->
            p.integration ++ " needs you to sign in: open Integrations and press Connect."

        Protocol.IntegrationNeedsSecrets p ->
            p.integration ++ " needs " ++ String.join ", " p.variables ++ ": set them in Integrations."

        Protocol.SecretRefused p ->
            p.variable ++ " was not kept for " ++ p.integration ++ ": " ++ p.report

        Protocol.IntegrationUnchanged p ->
            p.integration ++ " was not switched: " ++ p.report

        Protocol.WidgetUnrestorable p ->
            Protocol.widgetIdToString p.widget ++ " was not put back: " ++ p.report

        Protocol.ToolFailed p ->
            p.integration ++ "." ++ p.tool ++ ": " ++ p.report

        Protocol.ModelNotConfigured unconfigured ->
            case unconfigured.setup of
                Protocol.HelpersNeedKey ->
                    Agents.modelFaultText Protocol.HelperOnPlan

                _ ->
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

        Protocol.ReviewMissing ->
            "This chat has no pull request open."

        Protocol.ReviewEmpty ->
            "There is nothing to send yet: add a comment or a few words, or approve."

        Protocol.ReviewUnsent p ->
            "The review was not sent: " ++ p.report

        Protocol.RemarkEmpty ->
            "The comment is empty."

        Protocol.RemarkSettled ->
            "This comment is on GitHub already. Change it there."

        Protocol.RemarkMisplaced p ->
            "GitHub takes comments only on lines its diff shows, and " ++ p.path ++ ":" ++ String.fromInt p.line ++ " is not one now."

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
            "Only " ++ owner ++ " can do that."

        Protocol.TrustUnsaved p ->
            "The folder's trust could not be saved to " ++ p.path ++ ": " ++ p.report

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

        Protocol.GoalNotFound _ ->
            "There is no such goal in the log."

        Protocol.GoalStillRunning _ ->
            "This goal is still running; its budget can be raised once it stops."

        Protocol.GoalNotSpent _ ->
            "Only a goal its token budget stopped can go on with a larger one."

        Protocol.BudgetBelowSpent p ->
            "The new budget must be above the " ++ String.fromInt p.spent ++ " tokens the goal spent."

        Protocol.AgentNotRunning _ ->
            "This agent is not running."

        Protocol.AgentNotRetryable _ ->
            "This agent cannot retry its turn; stop it and ask again."

        Protocol.NothingToRewind _ ->
            "There is no follow-up to rewind: the goal's own turn stays."

        Protocol.NothingToUndo _ ->
            "There is no change of this session's settings to undo."

        Protocol.SettingRefused p ->
            "The setting did not change: " ++ p.report ++ "."

        Protocol.AgentNotFound p ->
            "There is no agent " ++ Protocol.agentIdToString p.agent ++ " in this goal."

        Protocol.NotAtWheel p ->
            Maybe.withDefault "Nobody has the wheel of this goal: take it first." (Maybe.map (\holder -> holder.name ++ " has the wheel: only they hand it over or let words in.") p.holder)

        Protocol.InterjectionNotFound _ ->
            "That interjection is not in this goal's queue."

        Protocol.InterjectionSettled _ ->
            "Those words already went in."

        Protocol.CommentNotFound _ ->
            "That comment is not on a change an agent wrote."

        Protocol.CommentInstructed _ ->
            "That comment is already an instruction."

        Protocol.NotASteerer p ->
            "The wheel goes only to a member with the steer right, and " ++ p.person ++ " has none."

        Protocol.PairingCodeUnknown ->
            Phone.problemText problem

        Protocol.PairingCodeUsed ->
            Phone.problemText problem

        Protocol.PairingCodeExpired ->
            Phone.problemText problem

        Protocol.PairingLocked ->
            Phone.problemText problem

        Protocol.PairingUnsaved _ ->
            Phone.problemText problem

        Protocol.DeviceUnpaired ->
            Phone.problemText problem

        Protocol.CredentialRevoked _ ->
            Phone.problemText problem

        Protocol.DeviceUnknown p ->
            "There is no paired device " ++ Protocol.deviceIdToString p.device ++ "."

        Protocol.DeviceOnly ->
            "Only a paired phone or tablet can do this."

        Protocol.CloudUnconfigured ->
            "No TeaIDE cloud is set for this computer. Start TeaIDE with TEAIDE_CLOUD set to its address."

        Protocol.CloudLocalOff ->
            "This TeaIDE cloud takes no sign-in by name. Sign in with a provider."

        Protocol.CloudProviderOff p ->
            "This TeaIDE cloud has no sign-in with " ++ p.provider ++ " set up."

        Protocol.CloudNoSso p ->
            "No company sign-in is set up for " ++ p.domain ++ "."

        Protocol.CloudEmailInvalid p ->
            p.email ++ " is not an email address."

        Protocol.CloudNotSigningIn ->
            "No sign-in waits for the browser."

        Protocol.CloudSignedOut ->
            "This computer is not signed in to TeaIDE."

        Protocol.CloudUnreachable p ->
            "The TeaIDE cloud did not answer: " ++ p.report

        Protocol.CloudRefused p ->
            "The TeaIDE cloud refused it: " ++ p.code

        Protocol.CompanyDomainTaken ->
            "Another company in the TeaIDE cloud already proved this domain."

        Protocol.CompanyNotAtWork ->
            "That address is not at the company’s domain."

        Protocol.CompanySignInAgain ->
            "Sign in with your work account again, then try once more."

        Protocol.CloudDeviceUnknown _ ->
            "Your account has no such device."

        Protocol.PushSubscriptionRefused p ->
            "The core refused this push subscription: "
                ++ (case p.refusal of
                        Protocol.NotJson ->
                            "it is not a subscription."

                        Protocol.NotHttps refused ->
                            refused.endpoint ++ " is not HTTPS."

                        Protocol.UnknownService refused ->
                            refused.host ++ " is not a known push service."

                        Protocol.BadKey ->
                            "its key is not a P-256 key."

                        Protocol.BadSecret ->
                            "its secret is not 16 bytes."
                   )

        Protocol.PushUnavailable p ->
            "Push notifications are off in the core: " ++ p.report

        Protocol.PushFailed p ->
            "The notification did not reach the device: " ++ p.report

        Protocol.ConversationNotFound _ ->
            "There is no such Ask thread."

        Protocol.ConversationGone _ ->
            "This thread was deleted or hidden."

        Protocol.TurnNotFound _ ->
            "That turn is not in the thread."

        Protocol.TurnEmpty ->
            "Write something first."

        Protocol.ChatPlaceRefused p ->
            p.report

        Protocol.DictationUnavailable p ->
            Chats.missingWords p.missing

        Protocol.DictationFailed p ->
            "Dictation failed: " ++ p.report

        Protocol.ClipRefused p ->
            p.report

        Protocol.RelayRefused p ->
            p.report

        Protocol.ProjectUnopened p ->
            Ui.Chat.unopened p.project p.cause

        Protocol.WifiUnavailable p ->
            "Phones can’t reach this computer over Wi-Fi: " ++ p.report

        Protocol.WifiUnsaved p ->
            "The Wi-Fi switch was not saved to " ++ p.path ++ ": " ++ p.report

        Protocol.TurnTooLong p ->
            "That is too long for one turn (" ++ String.fromInt p.length ++ " bytes)."

        Protocol.CorrectionRefused p ->
            "The correction was not confirmed: " ++ p.report

        Protocol.CommandNotRunning _ ->
            "That command has already ended."

        Protocol.QuestionNotRunning _ ->
            "That answer has already ended."

        Protocol.ProviderActionUnavailable _ ->
            "The project model does not offer this action."

        Protocol.TitleEmpty ->
            "A thread needs a title."

        Protocol.TitleTooLong p ->
            "The title is too long (" ++ String.fromInt p.length ++ " bytes)."

        Protocol.ContextRefused _ ->
            "The context could not be read."

        Protocol.SecretLeft p ->
            "The thread was not shared: it still holds something shaped like a secret (" ++ String.replace "_" " " p.shape ++ "). Remove it, or keep the thread private."

        Protocol.ThreadsUnwritable p ->
            "Threads could not be written to " ++ p.path ++ ": " ++ p.report

        Protocol.SettingsUnwritable p ->
            "Trust all chats was not kept: " ++ p.path ++ " could not be written (" ++ p.report ++ ")."

        Protocol.LayoutUnreadable p ->
            "The layout was not saved: the frame did not read (" ++ p.report ++ ")."

        Protocol.LayoutUnsaved p ->
            "The layout was not saved to " ++ p.path ++ ": " ++ p.report

        Protocol.ProposalNotFound _ ->
            "There is no such workspace change in the log."

        Protocol.ProposalSettled _ ->
            "This workspace change is already settled."

        Protocol.LayerUnwritten p ->
            "The layer was not written to " ++ p.path ++ ": " ++ p.report

        Protocol.AccessNotFound _ ->
            "There is no such access request in the organization's workspace."

        Protocol.AccessSettled _ ->
            "This access request is already answered."

        Protocol.NotAnApprover p ->
            "You do not approve access to " ++ p.capability ++ " in this organization."

        Protocol.AccessUnwritten p ->
            "The answer was not written to " ++ p.path ++ ": " ++ p.report

        Protocol.PullNotFound p ->
            "The pull request " ++ Protocol.pullIdToString p.pull ++ " is not in the review queue."

        Protocol.PullSettled p ->
            "The pull request " ++ Protocol.pullIdToString p.pull ++ " is already ruled on this revision, merged or closed."

        Protocol.PullDeclined p ->
            "Nothing was written to GitHub: you denied the review on " ++ Protocol.pullIdToString p.pull ++ "."

        Protocol.PullNoteEmpty p ->
            "Write a note first: it goes to GitHub as the review on " ++ Protocol.pullIdToString p.pull ++ "."

        Protocol.PullUnwritten p ->
            "GitHub did not take the review on " ++ Protocol.pullIdToString p.pull ++ ": " ++ p.report

        Protocol.NotPermitted p ->
            "Your role (" ++ Queue.roleName p.role ++ ") does not allow this: it needs the right to " ++ String.replace "_" " " p.right ++ "."

        Protocol.AlreadyRuled _ ->
            "You already gave this ruling on this item."

        Protocol.GithubNotConnected _ ->
            "Connect your own GitHub first (the palette: Connect my GitHub). A ruling goes to GitHub under your identity, never someone else's."

        Protocol.GithubTokenEmpty ->
            "Paste a GitHub token to connect your GitHub."

        Protocol.SecretUnsaved p ->
            "The token was not saved: " ++ p.report

        Protocol.InviteUnknown p ->
            "There is no such invite: " ++ p.invite

        Protocol.InviteRoleUnknown p ->
            "There is no role named " ++ p.role ++ "."

        Protocol.InviteRoleAbove _ ->
            "An invite never brings someone in with a role above yours."

        Protocol.InviteChatUnknown _ ->
            "That chat is gone. Open a chat and press Share again."

        Protocol.InviteUnreachable ->
            "No other computer reaches this one yet, so no link was made."

        Protocol.InviteCompanyOnly ->
            "Your company keeps what its people share inside, so no link for anyone was made."

        Protocol.InviteNoCompany ->
            "You are in no company here, so no link for one was made."

        Protocol.OutsideChat p ->
            case p.beyond of
                Protocol.BeyondOtherChat ->
                    "You were invited to one chat. Other chats stay with " ++ owner ++ "."

                Protocol.BeyondFile file ->
                    file.path ++ " is outside this chat. You can open the files it touches."

                Protocol.BeyondTerminal ->
                    "The terminal stays with " ++ owner ++ ". You were invited to one chat."

                Protocol.BeyondKind _ ->
                    "That is outside this chat. You were invited to one chat."

        Protocol.HiddenFromGuests p ->
            p.path ++ " holds secrets, so it stays with " ++ owner ++ "."

        Protocol.AdmissionEnded ->
            "This invite has ended."

        Protocol.RosterUnwritten p ->
            "The organization's roster was not written to " ++ p.path ++ ": " ++ p.report

        Protocol.EvidenceUnexported p ->
            "The evidence was not exported: " ++ p.report

        Protocol.StoreFailed p ->
            p.report

        Protocol.StaleLease p ->
            "Task " ++ String.fromInt p.task ++ " moved on from lease " ++ String.fromInt p.seen ++ " to lease " ++ String.fromInt p.current ++ ". Look at the plan again."

        Protocol.RoomNotFound _ ->
            "This chat is not a room."

        Protocol.RoomTaskNotFound p ->
            "The plan has no task " ++ String.fromInt p.task ++ "."

        Protocol.RoomTaskHeld p ->
            p.agent ++ " holds task " ++ String.fromInt p.task ++ "."

        Protocol.RoomTaskUntitled ->
            "A task needs a title."

        Protocol.RoomAgentUnknown p ->
            "No agent called " ++ p.agent ++ " works in this room."

        Protocol.RoomNotABuilder p ->
            p.agent ++ " does not take plan tasks here: it is not a Builder."

        Protocol.RoomRolesNotYours p ->
            "Only " ++ p.owner ++ " sets " ++ p.agent ++ "’s roles."

        Protocol.RoomOwnerOnly ->
            "Only the room’s owner can do that."

        Protocol.RoomBringRefused p ->
            p.report

        Protocol.PlanOwnerOnly p ->
            p.report

        Protocol.HeardUnanswered p ->
            p.report

        Protocol.RoomHopsSpent p ->
            "This message passed " ++ String.fromInt p.hops ++ " agents already."


infoText : Protocol.Info -> String
infoText info =
    case info of
        Protocol.EditStaged _ ->
            "The edit went to the decision queue as a diff."

        Protocol.OpenedExternally p ->
            "Opened in the external editor: " ++ p.path

        Protocol.GoalStarted _ ->
            "A goal was created."

        Protocol.WidgetCreated p ->
            "The widget " ++ widgetIdToString p.widget ++ " was created."

        Protocol.PushSent _ ->
            "The test notification is on its way."

        Protocol.RulingWritten p ->
            "Done: your review of " ++ Protocol.pullIdToString p.pull ++ " is on GitHub."

        Protocol.RulingRecorded p ->
            Queue.standingText p.standing

        Protocol.GithubSaved p ->
            "Your GitHub is connected as " ++ p.login ++ "."

        Protocol.SecretKept p ->
            p.variable ++ " is kept in the Keychain; " ++ p.integration ++ " starts again with it."

        Protocol.IntegrationUsed p ->
            case p.use of
                Protocol.OffSide ->
                    p.integration ++ " is off."

                _ ->
                    p.integration ++ " is on; widgets that wait for it build once it connects."

        Protocol.WidgetRestored p ->
            Protocol.widgetIdToString p.widget ++ " is back in your own widgets: " ++ p.path

        Protocol.FolderTrusted ->
            "This folder is trusted: its integrations, toolchain and model start now."

        Protocol.StoreOpened p ->
            p.said

        Protocol.MediaLoaded _ ->
            "It is ready to play."

        Protocol.EvidenceExported p ->
            "Evidence for "
                ++ String.fromInt p.changes
                ++ (if p.changes == 1 then " change" else " changes")
                ++ ", "
                ++ String.fromInt p.independent
                ++ " independently approved, "
                ++ String.fromInt p.exceptions
                ++ (if p.exceptions == 1 then " exception" else " exceptions")
                ++ ": "
                ++ p.html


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

        Protocol.TooLarge p ->
            "The widget grew past the memory it is given and was stopped: " ++ p.report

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

        Protocol.AppUnreadable p ->
            p.report

        Protocol.RightMissing p ->
            "It imports " ++ p.moduleName ++ ", which app.json does not grant: add " ++ p.right ++ "."

        Protocol.IntegrationOff p ->
            "It needs " ++ p.integration ++ ", which is off. Turn it on in Integrations."

        Protocol.IntegrationFailed p ->
            "It needs " ++ p.integration ++ ", which did not connect: " ++ p.report

        Protocol.IntegrationHeld p ->
            "It needs " ++ p.integration ++ ", which waits until TeaIDE may run code from this project."


deviceOf : Model -> Surface.Device
deviceOf model =
    case model.form of
        Protocol.PhoneForm ->
            Surface.Phone

        _ ->
            Surface.Desk


browserReplied : Reply -> Model -> ( Model, Cmd Msg )
browserReplied reply model =
    Maybe.withDefault ( model, Cmd.none )
        (Maybe.map
            (\( browsing, commands ) ->
                ( { model | browsing = browsing }
                , Cmd.batch
                    ((case ( reply, deviceOf model, Maybe.map .role model.me ) of
                        ( _, _, Just Protocol.RoleGuest ) ->
                            Cmd.none

                        ( Protocol.BrowserFrame _, Surface.Desk, _ ) ->
                            Task.attempt (\measured -> FromBrowser (Browsing.Measured (Maybe.map (\found -> Ui.Browser.room found.element) (Result.toMaybe measured)))) (Browser.Dom.getElement Ui.Browser.stage)

                        _ ->
                            Cmd.none
                     )
                        :: List.map (send << toBrowser model) commands
                    )
                )
            )
            (Browsing.replied reply model.browsing)
        )


{-| A browser command for the project of the chat on screen: its own core runs that project's browser.
-}
toBrowser : Model -> Protocol.Command -> Protocol.Command
toBrowser model command =
    Maybe.withDefault command (Maybe.map (\project -> Protocol.ChatRelay { project = project, command = Protocol.encodeCommand command }) model.browsing.project)


browserRoom : Model -> Browsing.Room
browserRoom model =
    let
        you =
            Maybe.withDefault { name = Maybe.withDefault "" (Maybe.map .name model.me), colour = Ui.Os.Purple } model.start.here.you

        people =
            you :: List.map .person model.start.here.others

        browsed =
            Chats.browsed model.chats
    in
    { me = you.name
    , ink = \name -> Maybe.withDefault Ui.Os.Gray (Maybe.map .colour (List.head (List.filter (\someone -> someone.name == name) people)))
    , people = people
    , session = Maybe.map .session (Chats.selectedChat model.chats)
    , addressed = Nothing
    , agent = Maybe.withDefault "The agent" (Maybe.map (\face -> (Ui.Os.whose face).name) (Chats.agent (\session -> Maybe.andThen identity (Maybe.map Tuple.second (List.head (List.filter (\( known, _ ) -> known == session) model.models.choices)))) model.chats))
    , steps = Maybe.withDefault [] (Maybe.map .steps browsed)
    , pace = Maybe.withDefault Browsing.AtRest (Maybe.map (\_ -> Browsing.AtWork) (Maybe.andThen .stop browsed))
    , form =
        case deviceOf model of
            Surface.Phone ->
                Ui.Browser.Narrow

            Surface.Desk ->
                Ui.Browser.Wide
    }


send : Command -> Cmd Msg
send command =
    outbound (Protocol.encodeCommand command)


focusNote : Cmd Msg
focusNote =
    focus "return-note"


fieldId : Field -> String
fieldId field =
    case field of
        FindField ->
            "find-in-files"

        ReplaceField ->
            "replace-in-files"


focus : String -> Cmd Msg
focus name =
    Task.attempt (\_ -> Focused) (Browser.Dom.focus name)


homeOrders : List Home.Order -> Cmd Msg
homeOrders orders =
    Cmd.batch
        (List.map
            (\order ->
                case order of
                    Home.Call command ->
                        send command

                    Home.Go url ->
                        browser (Encode.object [ ( "action", Encode.string "go" ), ( "url", Encode.string url ) ])

                    Home.GoNewTab url ->
                        browser (Encode.object [ ( "action", Encode.string "open" ), ( "url", Encode.string url ) ])

                    Home.FocusField ->
                        browser (Encode.object [ ( "action", Encode.string "field" ), ( "id", Encode.string "start-prompt" ), ( "wait", Encode.bool True ) ])

                    Home.SetField text ->
                        browser (Encode.object [ ( "action", Encode.string "field" ), ( "id", Encode.string "start-prompt" ), ( "value", Encode.string text ) ])
            )
            orders
        )


folderOrders : List Folder.Order -> Cmd Msg
folderOrders orders =
    Cmd.batch
        (List.map
            (\order ->
                case order of
                    Folder.Call command ->
                        send command

                    Folder.Go url ->
                        browser (Encode.object [ ( "action", Encode.string "go" ), ( "url", Encode.string url ) ])

                    Folder.Focus name ->
                        focus name
            )
            orders
        )


folderAnswered : String -> Result String Decode.Value -> Model -> ( Model, Cmd Msg )
folderAnswered key outcome model =
    Maybe.withDefault ( model, Cmd.none )
        (Maybe.map
            (\sheet ->
                let
                    ( next, orders ) =
                        Folder.answered key outcome sheet
                in
                ( { model | folder = Just next }, folderOrders orders )
            )
            model.folder
        )


sshDid : ( Ssh.Model, List Ssh.Order ) -> Model -> ( Model, Cmd Msg )
sshDid ( ssh, orders ) model =
    List.foldl
        (\order ( sofar, commands ) ->
            case order of
                Ssh.Call command ->
                    ( sofar, Cmd.batch [ commands, send command ] )

                Ssh.AskAgent ->
                    Tuple.mapSecond (\asked -> Cmd.batch [ commands, asked ]) (update Submitted { sofar | composer = Composer.setMode GoalMode sofar.composer })

                Ssh.Visit url ->
                    ( sofar, Cmd.batch [ commands, browser (Encode.object [ ( "action", Encode.string "open" ), ( "url", Encode.string url ) ]) ] )

                Ssh.Joined ->
                    ( { sofar | draft = "" }, Cmd.batch [ commands, Cmd.batch (List.map send Hosts.refreshed) ] )
        )
        ( { model | ssh = ssh }, Cmd.none )
        orders


homeDid : (Home.Model -> ( Home.Model, List Home.Order )) -> Model -> ( Model, Cmd Msg )
homeDid step model =
    Tuple.mapBoth (\next -> { model | home = next, homeTurn = model.homeTurn + 1 }) homeOrders (step model.home)


firstRunDid : ( FirstRun.Facts, List Command ) -> Model -> ( Model, Cmd Msg )
firstRunDid ( facts, commands ) model =
    ( { model | firstRun = facts }, Cmd.batch (List.map send commands) )


setUpModel : String -> Model -> ( Model, Cmd Msg )
setUpModel from model =
    ( { model | firstRun = FirstRun.explain from model.firstRun, focusing = Just { id = "fr-explain", frames = 10 } }, Cmd.none )


browse : Int -> Model -> Model
browse delta model =
    case model.overlay of
        Reviewing position ->
            { model | overlay = Reviewing (clamp 0 (max 0 (List.length (visibleQueue model) - 1)) (position + delta)), note = "" }

        _ ->
            model


currentDiff : Model -> Maybe DiffId
currentDiff model =
    Maybe.map .id (currentReview model)


visibleQueue : Model -> List Pending
visibleQueue model =
    List.filter (External.keep model.queueFilter) (Board.queue model.board)


currentPull : Model -> Maybe PullId
currentPull model =
    case model.overlay of
        Reviewing position ->
            case List.head (List.drop position (visibleQueue model)) of
                Just (Board.External pull) ->
                    Just pull.snapshot.pull

                _ ->
                    Nothing

        _ ->
            Nothing


currentProposal : Model -> Maybe ProposalId
currentProposal model =
    case model.overlay of
        Reviewing position ->
            case List.head (List.drop position (visibleQueue model)) of
                Just (Board.Proposed proposal) ->
                    Just proposal.id

                _ ->
                    Nothing

        _ ->
            Nothing


currentAccess : Model -> Maybe Protocol.AccessId
currentAccess model =
    case model.overlay of
        Reviewing position ->
            case List.head (List.drop position (Board.queue model.board)) of
                Just (Board.Requested access) ->
                    Just access.id

                _ ->
                    Nothing

        _ ->
            Nothing


currentReview : Model -> Maybe Diff
currentReview model =
    case model.overlay of
        Reviewing position ->
            case List.head (List.drop position (visibleQueue model)) of
                Just (Review diff) ->
                    Just diff

                _ ->
                    Nothing

        _ ->
            Nothing


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        heard =
            Protocol.constructorDecoder
                |> Decode.andThen
                    (\constructor ->
                        case constructor of
                            "attention" ->
                                Decode.index 1 (Decode.map (\state -> Attended (Notices.attention state)) Decode.string)

                            "permission" ->
                                Decode.index 1 (Decode.map (\state -> Permitted (Notices.permission state)) Decode.string)

                            "notified" ->
                                Decode.index 1 (Decode.map Clicked Notices.decodeTarget)

                            "project-share-unavailable" ->
                                Decode.succeed ProjectShareUnavailable

                            "code-span" ->
                                Decode.index 1 (Decode.map SpanPicked Decode.string)

                            other ->
                                Decode.fail other
                    )

        socket value =
            case Decode.decodeValue (Decode.oneOf [ heard, Decode.map Heard Phone.heard, Decode.map Clouded Cloud.heard ]) value of
                Ok msg ->
                    msg

                Err _ ->
                    FromSocket
                        (case Decode.decodeValue frame value of
                            Ok decoded ->
                                decoded

                            Err _ ->
                                Garbled
                        )

        launcherKeys =
            Decode.map2 Tuple.pair (Decode.field "key" Decode.string) (CommandKeys.primary model.keyboard)
                |> Decode.andThen
                    (\( key, held ) ->
                        case ( model.overlay, String.toLower key, held ) of
                            ( Bare, "k", CommandKeys.Held ) ->
                                Decode.succeed (Pressing (Summon ">"))

                            ( Bare, _, _ ) ->
                                Decode.map FromHome Home.keys

                            _ ->
                                Decode.fail key
                    )
    in
    Sub.batch
        (inbound socket
            :: Typing.ticking (\_ -> TypingTicked) model.typing
            :: (case ( Board.awaited model.board, model.asks ) of
                    ( [], [] ) ->
                        Sub.none

                    _ ->
                        Time.every 1000 (\_ -> Aged)
               )
            :: (case model.clock.reading of
                    ClockDue ->
                        Browser.Events.onAnimationFrame ClockRead

                    ClockKnown ->
                        Sub.none
               )
            :: (case ( Board.awaited model.board, model.asks, Chats.working model.chats ) of
                    ( [], [], Just _ ) ->
                        Time.every 1000 (\_ -> Aged)

                    _ ->
                        Sub.none
               )
            :: (case ( deskTree model, model.homeWait ) of
                    ( Just _, HomeShown ) ->
                        Sub.none

                    _ ->
                        Time.every 2000 (\_ -> HomeAged)
               )
            :: Maybe.withDefault Sub.none (Maybe.map (\_ -> Time.every 1000 (\_ -> SshPolled)) (Ssh.polling model.ssh))
            :: (case model.room of
                    InLauncher ->
                        Time.every 15000 (\_ -> HomeTick)

                    InProject ->
                        case FirstRun.blocked model.firstRun of
                            Just _ ->
                                Time.every 8000 (\_ -> FirstRunTick)

                            Nothing ->
                                Sub.none
               )
            :: Browser.Events.onKeyDown
                (Decode.oneOf
                    [ case model.start.extra of
                        Just _ ->
                            Decode.field "key" Decode.string
                                |> Decode.andThen
                                    (\key ->
                                        case key of
                                            "Escape" ->
                                                Decode.succeed (FromStart (Start.Barred Nothing))

                                            _ ->
                                                Decode.fail key
                                    )

                        Nothing ->
                            Decode.fail "no bar widget open"
                    , case ( model.room, model.start.showing ) of
                        ( InLauncher, Start.Home ) ->
                            launcherKeys

                        _ ->
                            Decode.fail "outside launcher home"
                    , Decode.map Pressing
                        (hotkey model.keyboard model.overlay
                            (\chord ->
                                Maybe.andThen
                                    (\desktop -> Chrome.pressed chord (Maybe.withDefault "" (Maybe.map .name (sceneOf model))) desktop)
                                    (desktopOf model)
                            )
                        )
                    ]
                )
            :: (if model.start.showing == Start.Showing "view:browser" then
                    Browser.Events.onKeyDown (Decode.map FromBrowser Browsing.keys)

                else
                    Sub.none
               )
            :: Maybe.withDefault [] (Maybe.map (\_ -> [ Browser.Events.onAnimationFrame (\_ -> Refocus) ]) model.focusing)
        )


hotkey : CommandKeys.Keyboard -> Overlay -> (Chrome.Chord -> Maybe Msg) -> Decode.Decoder Hotkey
hotkey keyboard overlay bound =
    Decode.map7
        (\key tag editable held shifted alted handling ->
            { key = key
            , handling = handling
            , target =
                if List.member tag [ "INPUT", "TEXTAREA", "CDS-TEXT-INPUT", "CDS-SEARCH", "CDS-TEXTAREA", "CDS-NUMBER-INPUT", "CDS-COMBO-BOX", "CDS-MULTI-SELECT", "CDS-DATE-PICKER", "CDS-DATE-PICKER-INPUT" ] then
                    TextField

                else if tag == "X-EDITOR" || tag == "X-DIFF" || editable then
                    CodeField

                else
                    NotTyping
            , alt =
                if alted then
                    [ Chrome.Alt ]

                else
                    []
            , chord =
                case held of
                    CommandKeys.Held ->
                        Command

                    CommandKeys.Released ->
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
        (CommandKeys.primary keyboard)
        (Decode.oneOf [ Decode.field "shiftKey" Decode.bool, Decode.succeed False ])
        (Decode.oneOf [ Decode.field "altKey" Decode.bool, Decode.succeed False ])
        (Decode.map
            (\prevented ->
                if prevented then
                    HandledInField

                else
                    Unhandled
            )
            (Decode.oneOf [ Decode.field "defaultPrevented" Decode.bool, Decode.succeed False ])
        )
        |> Decode.andThen
            (\press ->
                let
                    plain chosen =
                        case press.focus of
                            InField ->
                                Decode.fail "typing"

                            Elsewhere ->
                                Decode.succeed chosen

                    unhandled chosen =
                        case press.handling of
                            HandledInField ->
                                Decode.fail "the field took it"

                            Unhandled ->
                                Decode.succeed chosen

                    boundOr fallback =
                        Maybe.withDefault (Decode.succeed fallback) (Maybe.map (\run -> Decode.succeed (Bound run)) (bound { key = String.toLower press.key, modifiers = [ Chrome.Mod ] }))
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

                    ( Searching _, "escape", ( Plain, _ ) ) ->
                        plain Leave

                    ( Bare, "t", ( Command, Shifted ) ) ->
                        Decode.succeed (Invoke Reopen)

                    ( Bare, "i", ( Command, Unshifted ) ) ->
                        Decode.succeed (Bound FocusComposer)

                    ( Bare, "n", ( Command, Unshifted ) ) ->
                        Decode.succeed (Bound NewChat)

                    ( Bare, "l", ( Command, Shifted ) ) ->
                        case press.target of
                            CodeField ->
                                Decode.fail "the editor selects every occurrence"

                            TextField ->
                                unhandled (Summon ">Switch to your layout ")

                            NotTyping ->
                                unhandled (Summon ">Switch to your layout ")

                    ( Bare, "t", ( Command, Unshifted ) ) ->
                        plain (Summon "#")

                    ( Bare, "f", ( Command, Shifted ) ) ->
                        Decode.succeed (Invoke (InFiles FindField))

                    ( Bare, "\\", ( Command, Unshifted ) ) ->
                        Decode.succeed (Invoke (Arranged Code.SplitRight))

                    ( Bare, "1", ( Command, Unshifted ) ) ->
                        boundOr (Invoke (Arranged (Code.FocusGroup 1)))

                    ( Bare, "2", ( Command, Unshifted ) ) ->
                        boundOr (Invoke (Arranged (Code.FocusGroup 2)))

                    ( Bare, "3", ( Command, Unshifted ) ) ->
                        boundOr (Invoke (Arranged (Code.FocusGroup 3)))

                    ( Bare, "k", ( Command, Unshifted ) ) ->
                        Decode.succeed (Summon "")

                    ( Bare, "o", ( Command, Unshifted ) ) ->
                        Decode.succeed (Bound FolderSought)

                    ( Bare, "s", ( Command, Shifted ) ) ->
                        Decode.succeed (Bound (SshAsked ""))

                    ( Bare, ",", ( Command, Unshifted ) ) ->
                        Decode.succeed (Bound (FromModels (Ui.ModelSettings.Open Ui.ModelSettings.FromCommands)))

                    ( Searching _, "k", ( Command, Unshifted ) ) ->
                        Decode.succeed Leave

                    ( Bare, "/", ( Command, _ ) ) ->
                        unhandled ShowKeys

                    ( Mapping _, "/", ( Command, _ ) ) ->
                        Decode.succeed ShowKeys

                    ( Mapping _, "escape", ( Plain, _ ) ) ->
                        Decode.succeed Leave

                    ( Bare, "[", ( Command, Unshifted ) ) ->
                        unhandled (Bound (Stepped Earlier))

                    ( Bare, "]", ( Command, Unshifted ) ) ->
                        unhandled (Bound (Stepped Later))

                    ( Bare, " ", ( Plain, _ ) ) ->
                        plain (Summon "")

                    ( ReviewingChat _ _, "escape", ( Plain, _ ) ) ->
                        unhandled (Bound CloseQueue)

                    ( Reviewing _, "escape", ( Plain, _ ) ) ->
                        unhandled (Bound CloseQueue)

                    ( Reviewing _, "j", ( Plain, _ ) ) ->
                        plain Next

                    ( Reviewing _, "k", ( Plain, _ ) ) ->
                        plain Previous

                    ( Reviewing _, "a", ( Plain, _ ) ) ->
                        plain AcceptCurrent

                    ( Reviewing _, "r", ( Plain, _ ) ) ->
                        plain ReturnCurrent

                    ( Reviewing _, "x", ( Plain, _ ) ) ->
                        plain RejectCurrent

                    ( Reviewing _, " ", ( Plain, _ ) ) ->
                        plain OpenCurrentFile

                    ( Viewing _, "e", ( Plain, _ ) ) ->
                        plain StartEditing

                    ( Bare, key, ( held, shifted ) ) ->
                        let
                            modifiers =
                                List.concat
                                    [ if held == Command then
                                        [ Chrome.Mod ]

                                      else
                                        []
                                    , if shifted == Shifted then
                                        [ Chrome.Shift ]

                                      else
                                        []
                                    , press.alt
                                    ]
                        in
                        case ( held, press.focus ) of
                            ( Plain, InField ) ->
                                Decode.fail "typing"

                            _ ->
                                Maybe.withDefault (Decode.fail press.key) (Maybe.map (\run -> Decode.succeed (Bound run)) (bound { key = key, modifiers = modifiers }))

                    _ ->
                        Decode.fail press.key
            )


frame : Decode.Decoder Socket
frame =
    Protocol.constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "ready" ->
                        Decode.succeed ReadyToConnect

                    "open" ->
                        Decode.succeed Opened

                    "closed" ->
                        Decode.succeed Dropped

                    "frame" ->
                        Decode.index 1 (Decode.map Received Protocol.inboundDecoder)

                    "frames" ->
                        Decode.map Displayed
                            (Decode.index 1
                                (Decode.list (Decode.map3 Board.Frame (Decode.field "surface" (Decode.map Protocol.WidgetId Decode.string)) (Decode.maybe (Decode.field "version" Decode.int)) (Decode.field "tree" Decode.value)))
                            )

                    _ ->
                        Decode.fail ("unknown message " ++ constructor)
            )


view : Model -> Html Msg
view model =
    case ( Cloud.view FromCloud model.cloud, model.admission ) of
        ( Just page, _ ) ->
            page

        ( Nothing, Invited invited AtTheDoor ) ->
            let
                host =
                    invited.invitation.host

                computer =
                    host ++ "’s computer"

                minutes =
                    invited.invitation.expires // 60 + model.offset

                days =
                    minutes // 1440

                era =
                    (days + 719468) // 146097

                dayOfEra =
                    days + 719468 - era * 146097

                yearOfEra =
                    (dayOfEra - dayOfEra // 1460 + dayOfEra // 36524 - dayOfEra // 146096) // 365

                dayOfYear =
                    dayOfEra - (365 * yearOfEra + yearOfEra // 4 - yearOfEra // 100)

                monthIndex =
                    (5 * dayOfYear + 2) // 153

                pad number =
                    String.padLeft 2 '0' (String.fromInt number)

                until =
                    Maybe.withDefault "" (List.head (List.drop (modBy 7 (days + 4)) [ "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" ]))
                        ++ " "
                        ++ String.fromInt (dayOfYear - (153 * monthIndex + 2) // 5 + 1)
                        ++ " "
                        ++ Maybe.withDefault "" (List.head (List.drop monthIndex [ "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec", "Jan", "Feb" ]))
                        ++ ", "
                        ++ pad (modBy 1440 minutes // 60)
                        ++ ":"
                        ++ pad (modBy 60 minutes)
            in
            Ui.Os.guestPage
                (Ui.Os.Invitation
                    { label =
                        case invited.invitation.scope of
                            Protocol.ScopeProject ->
                                host ++ " invited you to a project"

                            Protocol.ScopeChat _ ->
                                host ++ " invited you to a chat"
                    , heading =
                        case ( invited.invitation.scope, invited.invitation.chat ) of
                            ( Protocol.ScopeChat _, Just chat ) ->
                                chat.title

                            _ ->
                                invited.invitation.project
                    , context =
                        case ( invited.invitation.scope, invited.invitation.chat ) of
                            ( Protocol.ScopeChat _, Just chat ) ->
                                invited.invitation.project ++ Maybe.withDefault "" (Maybe.map (\branch -> " · " ++ branch) chat.branch)

                            ( Protocol.ScopeChat _, Nothing ) ->
                                invited.invitation.project ++ " · one chat"

                            ( Protocol.ScopeProject, _ ) ->
                                invited.invitation.folder ++ " · its chats and files"
                    , said =
                        case invited.role of
                            Protocol.RoleGuest ->
                                "You can watch the chats and see what the agents change. " ++ computer ++ " runs it all; you write nothing here."

                            Protocol.RoleMember ->
                                "You can write in the chats, and your words wait for the agent they are for. " ++ computer ++ " runs it all, and " ++ host ++ " answers anything that runs code or leaves it."

                            Protocol.RoleBuilder ->
                                "You can drive the agents and see what they change. " ++ computer ++ " runs it all, and " ++ host ++ " answers anything that runs code or leaves it."

                            Protocol.RoleApprover ->
                                "You can drive the agents and allow what runs code or leaves " ++ computer ++ ". " ++ computer ++ " runs it all."
                    , name = invited.name
                    , nameHelper =
                        case invited.invitation.scope of
                            Protocol.ScopeChat _ ->
                                "Everyone in the chat sees this name."

                            Protocol.ScopeProject ->
                                "Everyone in the room sees this name."
                    , join = { slot = "guest-join", label = "Join", weight = Ui.Os.Lead, readiness = Ui.Os.Ready, onPress = GuestJoined }
                    , until = "This link works until " ++ until ++ ". " ++ host ++ " can end it sooner."
                    }
                )

        ( Nothing, Lapsed host ) ->
            Ui.Os.guestPage
                (Ui.Os.Told
                    { heading = "This invite has ended"
                    , said =
                        Maybe.withDefault "The person who invited you ended it, or it ran out. Ask them for a new link."
                            (Maybe.map (\named -> named ++ " ended it, or it ran out. Ask " ++ named ++ " for a new link.") host)
                    }
                )

        ( Nothing, _ ) ->
            workbench model


workbench : Model -> Html Msg
workbench model =
    let
        waiting =
            List.length (Board.queue model.board)

        toasting =
            Ui.Notification.toasts
                (List.map
                    (\toast ->
                        Ui.Notification.toast
                            { key = "notice:" ++ String.fromInt toast.number
                            , kind =
                                case toast.severity of
                                    News ->
                                        Ui.Notification.Info

                                    Caution ->
                                        Ui.Notification.Warning

                                    Fault ->
                                        Ui.Notification.Error
                            , subtitle = toast.text
                            , lasting =
                                case toast.severity of
                                    Fault ->
                                        Ui.Notification.UntilClosed

                                    _ ->
                                        Ui.Notification.For 8000
                            , closeLabel = "Close"
                            , onClose = Dismissed toast.number
                            }
                    )
                    (List.filter (\toast -> toast.severity == Fault) model.toasts)
                    ++ (case List.filter (\aside -> aside.seq > Maybe.withDefault 0 (Maybe.andThen String.toInt (Arrange.picked "" "set-aside" model.arranged))) model.asides of
                            [] ->
                                []

                            newest :: older ->
                                [ Ui.Notification.actionableToast
                                    { key = "aside:" ++ String.fromInt newest.seq
                                    , kind = Ui.Notification.Info
                                    , maker = Ui.Content.Made
                                    , title =
                                        case older of
                                            [] ->
                                                "A log line was set aside"

                                            _ :: _ ->
                                                String.fromInt (List.length older + 1) ++ " log lines were set aside"
                                    , subtitle = "Seq " ++ String.fromInt newest.seq ++ ", " ++ newest.why ++ ". The rest of the log goes on."
                                    , closeLabel = "Dismiss"
                                    , action = "Open"
                                    , onAction = AsideOpened newest
                                    , onClose = AsideSeen newest.seq
                                    }
                                ]
                       )
                    ++ List.map
                        (\( key, ( label, opening ), ( maker, title, words ) ) ->
                            Ui.Notification.actionableToast
                                { key = key
                                , kind = Ui.Notification.Info
                                , maker = maker
                                , title = title
                                , subtitle = words
                                , closeLabel = "Not now"
                                , action = label
                                , onAction = opening
                                , onClose = Hushed key
                                }
                        )
                        (List.take 2
                                    (List.reverse
                                        (List.filterMap
                                            (\( position, pending ) ->
                                                Maybe.map
                                                    (\said ->
                                                        ( pendingKey pending
                                                        , case pending of
                                                            Board.Question decision ->
                                                                Maybe.withDefault ( "Review", OpenQueue position )
                                                                    (Maybe.map (\agent -> ( "Open chat", ChatOpened (Protocol.goalIdToString agent.goal) )) (Dict.get (Protocol.agentIdToString decision.agent) model.board.agents))

                                                            _ ->
                                                                ( "Review", OpenQueue position )
                                                        , said
                                                        )
                                                    )
                                                    (case ( pending, homeShown model ) of
                                                        ( Board.Question _, Just Start.Home ) ->
                                                            Nothing

                                                        ( Board.Question decision, _ ) ->
                                                            Just
                                                                ( Ui.Content.AgentMade "Asked by an agent"
                                                                , Maybe.withDefault "An agent asks you" (Maybe.map (\agent -> agent.title ++ " asks you") (Dict.get (Protocol.agentIdToString decision.agent) model.board.agents))
                                                                , decision.question
                                                                )

                                                        ( Board.Permission consent, _ ) ->
                                                            Just
                                                                ( case consent.asker of
                                                                    Protocol.ForAgent _ ->
                                                                        Ui.Content.AgentMade "Asked by an agent"

                                                                    Protocol.ForWidget _ ->
                                                                        Ui.Content.Made

                                                                    Protocol.ForReview _ ->
                                                                        Ui.Content.Made

                                                                    Protocol.ForTeaide ->
                                                                        Ui.Content.Made
                                                                , Maybe.withDefault
                                                                    (case consent.asker of
                                                                        Protocol.ForAgent _ ->
                                                                            "An agent asks for your consent"

                                                                        Protocol.ForWidget widget ->
                                                                            "Widget " ++ widgetIdToString widget ++ " asks for your consent"

                                                                        Protocol.ForReview _ ->
                                                                            "A review asks for your consent"

                                                                        Protocol.ForTeaide ->
                                                                            "TeaIDE asks for your consent"
                                                                    )
                                                                    consent.said
                                                                , case consent.call of
                                                                    Protocol.IntegrationCall call ->
                                                                        "Allow " ++ call.integration ++ "." ++ call.tool ++ "?"

                                                                    Protocol.CommandCall call ->
                                                                        "Run " ++ call.title ++ "?"

                                                                    Protocol.TeagentQuestion asked ->
                                                                        asked.question

                                                                    Protocol.AppRights app ->
                                                                        "Allow " ++ app.title ++ " its rights?"

                                                                    Protocol.AppInstall app ->
                                                                        Board.installTitle app

                                                                    Protocol.ToolchainSwitch toolchain ->
                                                                        "Use opam switch " ++ toolchain.switch ++ " for this project?"

                                                                    Protocol.MicrophoneCall _ ->
                                                                        "Use your microphone?"

                                                                    Protocol.CommandProposal proposal ->
                                                                        "Add " ++ proposal.title ++ " to this project's commands?"
                                                                )

                                                        ( Board.Review _, _ ) ->
                                                            Nothing

                                                        ( Board.Clash _, _ ) ->
                                                            Nothing

                                                        ( Board.Proposed _, _ ) ->
                                                            Nothing

                                                        ( Board.Requested access, _ ) ->
                                                            Just ( Ui.Content.Made, access.name ++ " asks for access", "Allow " ++ access.capability ++ "?" )

                                                        ( Board.External _, _ ) ->
                                                            Nothing
                                                    )
                                            )
                                            (List.filter (\( _, pending ) -> not (List.member (pendingKey pending) model.hushed)) (List.indexedMap Tuple.pair (Board.queue model.board)))
                                        )
                                    )
                        )
                )

        queueSheet position board =
            Html.Split.view (Queue.skeleton CloseQueue)
            (\( openReview, ( at, drawn ), board ) ->
                Queue.view
                    { close = CloseQueue
                    , browse = Browse
                    , accept = Accept
                    , return = Return
                    , reject = Reject
                    , answer = Answer
                    , consent = Consent
                    , resolve = Resolve
                    , acceptLayer = AcceptLayer
                    , declineLayer = DeclineLayer
                    , answerAccess = AnswerAccess
                    , acceptPull = AcceptPull
                    , tokened = GithubTyped
                    , connect = ConnectGithub
                    , askPull = AskPull
                    , filtered = FilterQueue
                    , openReview = openReview
                    , ignored = Focused
                    , noted = Noted
                    }
                    at
                    drawn
                    board
            )
            ( Just ReviewPull
            , ( { frame = Maybe.withDefault Queue.InModal (Maybe.map (\_ -> Queue.InSheet) (homeShown model)), position = position, note = model.note, filter = model.queueFilter, me = model.me, token = model.githubToken }, model.arguments )
            , board
            )

        overlays =
            (case model.overlay of
                    Reviewing position ->
                        [ queueSheet position model.board ]

                    ReviewingChat project id ->
                        Maybe.withDefault []
                            (Maybe.map (\consent -> [ queueSheet 0 (Board.offerConsent consent.since consent Board.empty) ])
                                (Chats.consentFor project id model.chats)
                            )

                    Searching palette ->
                        [ Html.Split.view (Palette.skeleton (Pressing Leave))
                            (\( context, shown ) -> Palette.view context { close = Pressing Leave, wrap = Paletted } shown)
                            ( paletteContext model, palette )
                        ]

                    Viewing portal ->
                        [ Html.Split.view (Portal.skeleton (Pressing Leave) portal.path)
                            (Portal.view
                                { close = Pressing Leave
                                , edit = Pressing StartEditing
                                , save = Saved
                                , send = Sent
                                , changed = Changed
                                , external = External
                                , staged = ShowStaged
                                }
                            )
                            portal
                        ]

                    Conversing talk ->
                        if homeShown model == Just (Start.Showing "view:threads") then
                            []

                        else
                            [ Html.Split.view (Conversation.skeleton (Pressing Leave))
                                (\( talking, shown ) -> Conversation.view { close = Pressing Leave, open = Cited, goal = Pursued, draft = FollowUpDrafted, send = FollowedUp, fork = ForkedAt } talking shown)
                                ( talk, model.thread )
                            ]

                    Renaming renaming ->
                        [ Html.node "cds-modal"
                            [ id "thread-rename", class "modal", attribute "open" "", attribute "size" "sm", Html.Events.preventDefaultOn "cds-modal-beingclosed" (Decode.succeed ( Pressing Leave, True )) ]
                            [ Html.node "cds-modal-header"
                                []
                                [ Html.node "cds-modal-close-button" [] []
                                , Html.node "cds-modal-label" [] [ Html.text "Thread" ]
                                , Html.node "cds-modal-heading" [] [ Html.text "Rename the thread" ]
                                ]
                            , Html.node "cds-modal-body"
                                []
                                [ Html.node "cds-text-input"
                                    [ id "thread-title"
                                    , attribute "label" "Title"
                                    , attribute "size" "md"
                                    , property "value" (Encode.string renaming.title)
                                    , Html.Events.on "input" (Decode.map RenameDrafted (Decode.at [ "target", "value" ] Decode.string))
                                    , Html.Events.on "keydown"
                                        (Decode.field "key" Decode.string
                                            |> Decode.andThen
                                                (\key ->
                                                    if key == "Enter" then
                                                        Decode.succeed Renamed

                                                    else
                                                        Decode.fail key
                                                )
                                        )
                                    ]
                                    []
                                ]
                            , Html.node "cds-modal-footer"
                                []
                                [ Html.node "cds-modal-footer-button" [ attribute "kind" "secondary", Html.Events.onClick (Pressing Leave) ] [ Html.text "Cancel" ]
                                , Html.node "cds-modal-footer-button" [ attribute "kind" "primary", id "thread-rename-save", Html.Events.onClick Renamed ] [ Html.text "Rename" ]
                                ]
                            ]
                        ]

                    Raising raising ->
                        raiseModal raising

                    Rewinding rewinding ->
                        [ Html.node "cds-modal"
                            [ id "rewind", class "modal", attribute "open" "", attribute "size" "sm", attribute "danger" "", Html.Events.preventDefaultOn "cds-modal-beingclosed" (Decode.succeed ( Pressing Leave, True )) ]
                            [ Html.node "cds-modal-header"
                                []
                                [ Html.node "cds-modal-close-button" [] []
                                , Html.node "cds-modal-label" [] [ Html.text ("Goal " ++ rewinding.goal) ]
                                , Html.node "cds-modal-heading" [] [ Html.text "Rewind the latest follow-up?" ]
                                ]
                            , Html.node "cds-modal-body"
                                []
                                [ Html.p [ class "cds--type-body-01" ]
                                    [ Html.text ("“" ++ rewinding.text ++ "” is taken back: the changes it merged leave the goal's branch, a widget it changed goes back to how it was, and its conversation leaves the session. The turns before it stay.") ]
                                ]
                            , Html.node "cds-modal-footer"
                                []
                                [ Html.node "cds-modal-footer-button" [ attribute "kind" "secondary", Html.Events.onClick (Pressing Leave) ] [ Html.text "Keep it" ]
                                , Html.node "cds-modal-footer-button" [ attribute "kind" "danger", id "rewind-confirm", Html.Events.onClick (Rewound rewinding.goal) ] [ Html.text "Rewind" ]
                                ]
                            ]
                        ]

                    Halting halt ->
                        [ Html.node "cds-modal"
                            [ id "halt", class "modal", attribute "open" "", attribute "size" "sm", attribute "danger" "", Html.Events.preventDefaultOn "cds-modal-beingclosed" (Decode.succeed ( Pressing Leave, True )) ]
                            [ Html.node "cds-modal-header"
                                []
                                [ Html.node "cds-modal-close-button" [] []
                                , Html.node "cds-modal-label" []
                                    [ Html.text
                                        (case halt of
                                            HaltGoal stopping ->
                                                "Goal " ++ Protocol.goalIdToString stopping.goal

                                            HaltAgent stopping ->
                                                "Agent " ++ Protocol.agentIdToString stopping.agent
                                        )
                                    ]
                                , Html.node "cds-modal-heading"
                                    []
                                    [ Html.text
                                        (case halt of
                                            HaltGoal _ ->
                                                "Stop the running goal?"

                                            HaltAgent stopping ->
                                                "Stop " ++ stopping.title ++ "?"
                                        )
                                    ]
                                ]
                            , Html.node "cds-modal-body"
                                []
                                [ Html.p [ class "cds--type-body-01" ]
                                    [ Html.text
                                        (case halt of
                                            HaltGoal stopping ->
                                                "“"
                                                    ++ stopping.text
                                                    ++ "” stops now"
                                                    ++ (if stopping.working == 0 then
                                                            "."

                                                        else
                                                            ", and its "
                                                                ++ String.fromInt stopping.working
                                                                ++ (if stopping.working == 1 then
                                                                        " working agent stops where it is."

                                                                    else
                                                                        " working agents stop where they are."
                                                                   )
                                                       )
                                                    ++ (case stopping.branch of
                                                            NoBranch ->
                                                                ""

                                                            KeptBranch branch ->
                                                                " What you accepted stays on the goal's branch, " ++ branch ++ "."

                                                            DroppedBranch dropped ->
                                                                " You accepted nothing from it, so its branch, "
                                                                    ++ dropped.branch
                                                                    ++ ", is removed"
                                                                    ++ (case dropped.staged of
                                                                            [] ->
                                                                                "."

                                                                            files ->
                                                                                ", and the staged diff to " ++ String.join ", " files ++ " is dropped."
                                                                       )
                                                       )

                                            HaltAgent _ ->
                                                "The agent stops where it is; the rest of its goal goes on. What it committed stays on its branch."
                                        )
                                    ]
                                ]
                            , Html.node "cds-modal-footer"
                                []
                                [ Html.node "cds-modal-footer-button" [ attribute "kind" "secondary", Html.Events.onClick (Pressing Leave) ] [ Html.text "Keep going" ]
                                , Html.node "cds-modal-footer-button"
                                    [ attribute "kind" "danger", id "halt-confirm", Html.Events.onClick (Halted halt) ]
                                    [ Html.text
                                        (case halt of
                                            HaltGoal _ ->
                                                "Stop goal"

                                            HaltAgent _ ->
                                                "Stop agent"
                                        )
                                    ]
                                ]
                            ]
                        ]

                    Deleting row ->
                        [ Html.node "cds-modal"
                            [ id "thread-delete", class "modal", attribute "open" "", attribute "size" "sm", attribute "danger" "", Html.Events.preventDefaultOn "cds-modal-beingclosed" (Decode.succeed ( Pressing Leave, True )) ]
                            [ Html.node "cds-modal-header"
                                []
                                [ Html.node "cds-modal-close-button" [] []
                                , Html.node "cds-modal-label" [] [ Html.text "Thread" ]
                                , Html.node "cds-modal-heading" [] [ Html.text ("Delete “" ++ row.title ++ "”?") ]
                                ]
                            , Html.node "cds-modal-body"
                                []
                                [ Html.p [ class "cds--type-body-01" ]
                                    [ Html.text
                                        (case row.visibility of
                                            Conversation.Shared ->
                                                "The thread is shared. If you started it, it is deleted everywhere it is shared once the change is pushed; otherwise it is only hidden on this checkout."

                                            Conversation.Private ->
                                                "The thread is private: it disappears from this checkout. It cannot be undone here."
                                        )
                                    ]
                                ]
                            , Html.node "cds-modal-footer"
                                []
                                [ Html.node "cds-modal-footer-button" [ attribute "kind" "secondary", Html.Events.onClick (Pressing Leave) ] [ Html.text "Cancel" ]
                                , Html.node "cds-modal-footer-button" [ attribute "kind" "danger", id "thread-delete-confirm", Html.Events.onClick (DeleteConfirmed row) ] [ Html.text "Delete" ]
                                ]
                            ]
                        ]

                    Prompting prompting ->
                        [ Html.node "cds-modal"
                            [ id "selection-ask"
                            , class "modal"
                            , attribute "open" ""
                            , attribute "size" "sm"
                            , Html.Events.preventDefaultOn "cds-modal-beingclosed" (Decode.succeed ( Pressing Leave, True ))
                            ]
                            [ Html.node "cds-modal-header"
                                []
                                [ Html.node "cds-modal-close-button" [] []
                                , Html.node "cds-modal-label" [] [ Html.text "Selection" ]
                                , Html.node "cds-modal-heading" [] [ Html.text "Ask agents about the selection" ]
                                ]
                            , Html.node "cds-modal-body"
                                []
                                [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                                    [ Html.Keyed.node "div"
                                        [ class "cds--stack-horizontal cds--stack-scale-3", attribute "aria-label" "Context" ]
                                        (List.indexedMap
                                            (\index item ->
                                                ( Composer.label item
                                                , Html.node "cds-dismissible-tag"
                                                    [ attribute "size" "sm"
                                                    , attribute "type" "gray"
                                                    , attribute "text" (Composer.label item)
                                                    , attribute "dismiss-tooltip-label" "Remove from the context"
                                                    , Html.Events.on "cds-dismissible-tag-closed" (Decode.succeed (PromptDropped index))
                                                    ]
                                                    []
                                                )
                                            )
                                            prompting.items
                                        )
                                    , Html.node "cds-text-input"
                                        [ id "selection-prompt", attribute "size" "md"
                                        , attribute "label" "What should the agents do or answer?"
                                        , attribute "placeholder" "Why does this fail? / Make this return 503"
                                        , property "value" (Encode.string prompting.text)
                                        , Html.Events.on "input" (Decode.map Prompted (Decode.at [ "target", "value" ] Decode.string))
                                        , Html.Events.on "keydown"
                                            (Decode.field "key" Decode.string
                                                |> Decode.andThen
                                                    (\key ->
                                                        if key == "Enter" then
                                                            Decode.succeed PromptedAsk

                                                        else
                                                            Decode.fail key
                                                    )
                                            )
                                        ]
                                        []
                                    , Html.p [ class "cds--type-helper-text-01 tone-muted" ] [ Html.text "Enter asks (read-only, nothing changes). Esc closes." ]
                                    ]
                                ]
                            , Html.node "cds-modal-footer"
                                []
                                [ Html.node "cds-modal-footer-button" [ attribute "kind" "secondary", Html.Events.onClick PromptedGoal ] [ Html.text "Start a goal with the selection" ]
                                , Html.node "cds-modal-footer-button" [ attribute "kind" "primary", Html.Events.onClick PromptedAsk ] [ Html.text "Ask agents about the selection" ]
                                ]
                            ]
                        ]

                    Describing describing ->
                        [ Modal.view { name = "describe-object", label = describing.ref, heading = "Where it is and what it can do", size = Modal.Medium, close = Pressing Leave }
                            [ case describing.lines of
                                [] ->
                                    Html.p [ class "cds--type-body-01 tone-muted" ] [ Html.text "Reading the self map…" ]

                                lines ->
                                    Html.dl [ class "describe-lines" ]
                                        (List.concatMap
                                            (\( label, said ) ->
                                                [ Html.dt [ class "cds--type-label-01 tone-muted" ] [ Html.text label ]
                                                , Html.dd [ class "cds--type-body-compact-01", attribute "data-line" label ] [ Html.text said ]
                                                ]
                                            )
                                            lines
                                        )
                            ]
                            []
                        ]

                    Phones offer ->
                        [ Html.Split.view (Devices.skeleton (Pressing Leave))
                            (\( offered, devices ) -> Devices.view { close = Pressing Leave, pair = Pair, revoke = Revoke, test = TestPush, back = OpenPhones } offered devices)
                            ( offer, model.devices )
                        ]

                    Mapping query ->
                        [ let
                            keyMap =
                                let
                                    commands =
                                        Maybe.withDefault [] (Maybe.map (\desktop -> List.filter (\command -> not (String.isEmpty command.keys)) (Chrome.offered (layoutName model) desktop).commands) (desktopOf model))

                                    chip keys =
                                        Html.span [ class "wb-keys" ] (List.map (\key -> Html.kbd [ class "wb-key cds--type-label-01" ] [ Html.text key ]) (String.words keys))

                                    row ( title, keys ) =
                                        Html.div [ class "wb-keymap-row" ] [ Html.span [ class "cds--type-body-compact-01 wb-keymap-title" ] [ Html.text title ], chip keys ]

                                    sought =
                                        String.words (String.toLower query)

                                    matching name ( title, keys ) =
                                        List.all (\word -> String.contains word (String.toLower (name ++ " " ++ title ++ " " ++ keys))) sought

                                    group name all =
                                        case List.filter (matching name) all of
                                            [] ->
                                                Html.text ""

                                            rows ->
                                                Html.section [ class "wb-keymap-group", attribute "data-keymap-group" name ]
                                                    (Html.h3 [ class "cds--type-label-01 wb-keymap-label" ] [ Html.text name ] :: List.map row rows)
                                in
                                Html.div [ class "wb-keymap-scrim", Html.Events.onClick (Pressing Leave) ]
                                    [ Html.div
                                        [ class "wb-keymap"
                                        , id "keymap"
                                        , attribute "role" "dialog"
                                        , attribute "aria-label" "Keyboard map"
                                        , Html.Events.stopPropagationOn "click" (Decode.succeed ( Focused, True ))
                                        ]
                                        [ Html.div [ class "wb-keymap-head" ]
                                            [ Html.h2 [ class "cds--type-heading-compact-01" ] [ Html.text "Keyboard" ]
                                            , Html.node "cds-text-input"
                                                [ id "keymap-search"
                                                , class "wb-keymap-search"
                                                , attribute "size" "sm"
                                                , attribute "label" "Find a key"
                                                , attribute "hide-label" ""
                                                , attribute "placeholder" "Find a key or what it does"
                                                , property "value" (Encode.string query)
                                                , Html.Events.on "input" (Decode.map KeysSought (Decode.at [ "target", "value" ] Decode.string))
                                                ]
                                                []
                                            , Html.node "cds-icon-button" [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom-right", class "wb-keymap-close", Html.Events.onClick (Pressing Leave) ]
                                                [ Widget.icon "close" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text "Close (Esc)" ] ]
                                            ]
                                        , Html.div [ class "wb-keymap-groups" ]
                                            [ group "This layout" (List.map (\command -> ( command.title, command.keys )) commands)
                                            , group "Everywhere"
                                                [ ( "Search files, symbols and commands", "⌘K" )
                                                , ( "Find a file", "⌘P" )
                                                , ( "Run a command", "⇧⌘P" )
                                                , ( "Give the agents a goal", "⌘I" )
                                                , ( "Back to where you were", "Esc" )
                                                , ( "Back, outside the editor", "⌘[" )
                                                , ( "Forward in a Home app, outside the editor", "⌘]" )
                                                , ( "This map", "⌘/" )
                                                ]
                                            , group "In a diff"
                                                [ ( "The type and its documentation", "Hover" )
                                                , ( "Go to the definition", "⌘ Click" )
                                                , ( "Peek the definition in place", "⌥ Click" )
                                                , ( "Next and previous change", "F7 ⇧F7" )
                                                ]
                                            ]
                                        ]
                                    ]
                          in
                          keyMap
                        ]

                    Bare ->
                        []
               )
                ++ List.filterMap
                    (\appearing ->
                        case appearing.place of
                            Protocol.AppearsCover _ ->
                                Maybe.map
                                    (\hosted ->
                                        Ui.Chat.cover
                                            { widget = widgetIdToString hosted.id
                                            , title = Maybe.withDefault hosted.title (List.head (List.filterMap (\app -> if app.widget == hosted.id then Just app.title else Nothing) (Dict.values model.board.inChats)))
                                            , body = Html.node "x-surface" [ attribute "surface" (widgetIdToString hosted.id) ] [ Widget.view (drawn { local = model.local, all = model.board.hosted, compositor = Nothing, hooks = roomyHooks, catalog = model.catalog, asks = BesideTheControl } ("w-" ++ widgetIdToString hosted.id) hosted) ]
                                            , skip = Interacted hosted.id [ Encode.int 1, Encode.string "skipped" ] Nothing
                                            }
                                    )
                                    (Dict.get (widgetIdToString appearing.widget) model.board.hosted)

                            Protocol.AppearsInBar ->
                                Just (Html.node "x-surface" [ attribute "surface" (widgetIdToString appearing.widget) ] [])

                            Protocol.AppearsAbove ->
                                Just (Html.node "x-surface" [ attribute "surface" (widgetIdToString appearing.widget) ] [])

                            _ ->
                                Nothing
                    )
                    (Dict.values model.board.appearing)

    in
    case ( model.showing, model.session, model.room ) of
        ( WidgetAlone widget, _, _ ) ->
            Html.div [ class "app widget-alone" ] [ Html.node "x-surface" [ attribute "surface" (widgetIdToString widget) ] [ Html.Lazy.lazy4 screenBody model.catalog model.local model.board.hosted widget ] ]

        ( WholeShell, Phone.Unpaired form, _ ) ->
            Phone.view FromPhone form

        ( WholeShell, Phone.Checking, _ ) ->
            Ui.Os.connecting "Connecting to TeaIDE…"

        ( WholeShell, _, _ ) ->
            Html.div
                [ class "app"
                , Html.Events.on "teaide-ask"
                    (Decode.at [ "detail", "kind" ] Decode.string
                        |> Decode.andThen
                            (\kind ->
                                case kind of
                                    "selection" ->
                                        Decode.map4 (\path first last text -> Selected (Composer.Selection { path = path, first = first, last = last, text = text }))
                                            (Decode.at [ "detail", "path" ] Decode.string)
                                            (Decode.at [ "detail", "first" ] Decode.int)
                                            (Decode.at [ "detail", "last" ] Decode.int)
                                            (Decode.at [ "detail", "text" ] Decode.string)

                                    "output" ->
                                        Decode.map2 (\terminal text -> Selected (Composer.Output { terminal = terminal, text = text }))
                                            (Decode.at [ "detail", "terminal" ] Decode.string)
                                            (Decode.at [ "detail", "text" ] Decode.string)

                                    other ->
                                        Decode.fail other
                            )
                    )
                , Html.Events.on "teaide-trust" (Decode.succeed (FromTrust Trust.Wanted))
                , Html.Events.on "teaide-open-file"
                    (Decode.map3 OpenFile
                        (Decode.at [ "detail", "path" ] Decode.string)
                        (Decode.oneOf [ Decode.at [ "detail", "line" ] (Decode.nullable Decode.int), Decode.succeed Nothing ])
                        (Decode.oneOf [ Decode.at [ "detail", "column" ] (Decode.nullable Decode.int), Decode.succeed Nothing ])
                    )
                ]
                (packView model toasting
                    ++ (case model.panel of
                                    PanelOpen seen ->
                                        [ Html.Split.view Notices.skeleton (\( settings, read, known ) -> Notices.view { open = NoticeOpened, readAll = NoticesRead, hush = NoticesHushed, close = NoticesClosed, keep = NoticesKept, tune = NoticesTuned, queue = OpenQueue 0 } settings read known) ( model.settings, seen, model.notices ) ]

                                    ThreadsShown ->
                                        [ Html.Split.view (Threads.skeleton Threads.HeaderPanel) (Threads.view Threads.HeaderPanel FromThreads) model.threads ]

                                    NoticesTuning ->
                                        [ Notices.tuning { allow = Allowing, prefer = Preferred, close = NoticesClosed } model.permission model.settings ]

                                    PanelShut ->
                                        []
                               )
                    ++ overlays
                    ++ Microphone.view FromMicrophone (Microphone.asked model.board) model.microphone
                    ++ Trust.view FromTrust model.trust
                    ++ [ Ui.ModelSettings.form FromModels
                                (List.map
                                    (\app ->
                                        { title = app.title
                                        , rights = app.rights
                                        , back =
                                            if List.member app.app model.board.outOfBar then
                                                Just { label = "Put back in the bar", onPress = Commanded (Protocol.BarPlace { app = app.app, standing = Protocol.InBar }) }

                                            else
                                                Nothing
                                        , remove = { label = "Remove access", onPress = Commanded (Protocol.ChatAccessRemove { app = app.app }) }
                                        }
                                    )
                                    (Dict.values model.board.inChats)
                                )
                                model.models, Ui.ModelSettings.quick FromModels model.models ]
                    ++ List.map (Html.map Pinned) (Pin.view Pin.WidgetsView model.pins)
                )


barredIn : Model -> List (Ui.Os.Barred Msg)
barredIn model =
    let
        barred appearing =
            case appearing.place of
                Protocol.AppearsInBar ->
                    item appearing.widget

                Protocol.AppearsAbove ->
                    item appearing.widget

                _ ->
                    Nothing

        item widget =
            Maybe.andThen
                (\app ->
                    if List.member app.app model.board.outOfBar then
                        Nothing

                    else
                        Maybe.map (leaving app.app)
                            (Maybe.andThen
                                (\hosted ->
                                    Widget.barredOf { key = widgetIdToString widget, title = app.title }
                                        (drawn { local = model.local, all = model.board.hosted, compositor = Nothing, hooks = roomyHooks, catalog = model.catalog, asks = BesideTheControl } ("w-" ++ widgetIdToString widget) hosted)
                                )
                                (Dict.get (widgetIdToString widget) model.board.hosted)
                            )
                )
                (List.head (List.filter (\app -> app.widget == widget) (Dict.values model.board.inChats)))

        leaving app found =
            case found.turn of
                Ui.Os.Waits shown ->
                    { found | turn = Ui.Os.Waits { shown | links = shown.links ++ [ { label = "Remove from the bar", onPress = Commanded (Protocol.BarPlace { app = app, standing = Protocol.OutOfBar }) } ] } }

                Ui.Os.Asks _ ->
                    found

        ( asking, waiting ) =
            List.partition
                (\found ->
                    case found.turn of
                        Ui.Os.Asks _ ->
                            True

                        Ui.Os.Waits _ ->
                            False
                )
                (List.filterMap barred (Dict.values model.board.appearing))
    in
    asking ++ waiting


cardsOf : Model -> List Hosted
cardsOf model =
    let
        screened =
            screens model.board
    in
    List.filter (\hosted -> not (List.any (\screen -> screen.id == hosted.id) screened)) (Board.widgets model.board)


gallery : Model -> List Hosted -> Html Msg
gallery model cards =
    if List.isEmpty cards then
        Html.div [ class "board-empty" ]
            [ Ui.blockHtml
                (Ui.Products.emptyState Ui.Products.NoData
                    Ui.Products.LargeEmpty
                    Ui.Products.Illustrated
                    { title = "No widgets yet"
                    , subtitle =
                        "Put an .elm file into widgets/, or ask for one in the composer (“widget: …” or “make a … widget”) and the model writes it into your own TeaIDE. Screens are listed in the Widgets view, and the palette's Show commands open them."
                    , actions = []
                    , links = []
                    }
                )
            ]

    else
        Ui.gridHtml
            (Ui.grid Ui.Narrow
                Ui.FullWidth
                [ Ui.column (Ui.Spans Ui.Sm4 Ui.Md8 Ui.Lg16)
                    [ Ui.nestedGrid Ui.Narrow
                        (List.map
                            (\hosted ->
                                Ui.column (Ui.Spans Ui.Sm4 Ui.Md8 Ui.Lg8)
                                    [ Ui.embed
                                        (Html.Lazy.lazy6 card
                                            model.catalog
                                            model.local
                                            (if readsHosted hosted then
                                                model.board.hosted

                                             else
                                                Dict.empty
                                            )
                                            (if List.member hosted.id model.revealed then
                                                Seen

                                             else
                                                Unseen
                                            )
                                            (Maybe.withDefault ByPerson (Maybe.map ByAgent (Dict.get (Protocol.widgetIdToString hosted.id) model.board.made)))
                                            hosted
                                        )
                                    ]
                            )
                            cards
                        )
                    ]
                ]
            )


card : Decode.Value -> Widget.Local -> Dict String Hosted -> Sight -> Maker -> Hosted -> Html Msg
card catalog local all sight maker hosted =
    let
        key =
            property "key" (Encode.string (Protocol.widgetIdToString hosted.id))

        waiting =
            ( hosted.title
            , Html.node "x-lazy"
                [ key, property "sight" (Encode.string "seen") ]
                [ Widget.surface (Protocol.widgetIdToString hosted.id)
                , Maybe.withDefault (Html.div [ class "cds--skeleton__placeholder w-unseen" ] []) (Maybe.map Widget.view (Outage.shown catalog hosted.source KeepSecret))
                ]
            , []
            )

        ( title, content, comments ) =
            case ( sight, Maybe.map .tree hosted.painted, hosted.shown ) of
                ( Seen, Nothing, Building ) ->
                    waiting

                ( Seen, Nothing, Board.Live ) ->
                    waiting

                ( Seen, _, _ ) ->
                    let
                        ( named, widget ) =
                            case Widget.peek (drawn { local = local, all = all, compositor = Nothing, hooks = roomyHooks, catalog = catalog, asks = BesideTheControl } ("w-" ++ Protocol.widgetIdToString hosted.id) hosted) of
                                Stack Column ((Label label) :: rest) ->
                                    ( label, Stack Column rest )

                                whole ->
                                    ( hosted.title, whole )
                    in
                    ( named
                    , Html.node "x-lazy" [ key, property "sight" (Encode.string "seen") ] [ Widget.surface (Protocol.widgetIdToString hosted.id), Widget.view widget ]
                    , [ Html.node "x-comments" [ property "target" (Encode.string ("widget:" ++ Protocol.widgetIdToString hosted.id)) ] [] ]
                    )

                ( Unseen, _, _ ) ->
                    ( hosted.title
                    , Html.node "x-lazy"
                        [ key, property "sight" (Encode.string "unseen"), Html.Events.on "lazy-visible" (Decode.succeed (Revealed hosted.id)) ]
                        [ Html.div [ class "cds--skeleton__placeholder w-unseen" ] [] ]
                    , []
                    )
    in
    Html.div
        [ class
            (case sight of
                Seen ->
                    "cds--tile hosted"

                Unseen ->
                    "cds--tile hosted w-card-unseen"
            )
        , id ("w-" ++ Protocol.widgetIdToString hosted.id)
        ]
        [ Ui.blockHtml
            (Ui.layer Ui.Two
                Ui.Transparent
                [ Ui.stack Ui.Vertical
                    Ui.Spacing05
                    [ Ui.stack Ui.Horizontal
                        Ui.Spacing03
                        (Ui.Text.heading Ui.Text.H3 Ui.Text.HeadingCompact02 title
                            :: (case maker of
                                    ByAgent goal ->
                                        [ Ui.Content.aiLabel Ui.Content.Below
                                            { label = "AI"
                                            , title = "Made by an agent"
                                            , body = "An agent wrote this widget for the goal " ++ Protocol.goalIdToString goal ++ "; its file is yours to read and change."
                                            }
                                        ]

                                    ByPerson ->
                                        []
                               )
                            ++ List.map (Ui.Tag.view Ui.Tag.Small Ui.Tag.Outline)
                                (List.filter (\source -> not (String.isEmpty source)) (List.map String.trim (String.split "," hosted.source)))
                            ++ List.map Ui.embed comments
                        )
                    , Ui.embed (Html.div [ class "w-card-scroll" ] [ content ])
                    ]
                ]
            )
        ]


wired : Drawing -> String -> Hosted -> Decode.Value -> Widget Msg
wired drawing scope hosted tree =
    Wired (wiring drawing scope hosted) [] tree


screenBody : Decode.Value -> Widget.Local -> Dict String Hosted -> WidgetId -> Html Msg
screenBody catalog local all widget =
    Maybe.withDefault (Html.text "")
        (Maybe.map (\hosted -> Widget.page Widget.Roomy hosted.title (drawn { local = local, all = all, compositor = Nothing, hooks = roomyHooks, catalog = catalog, asks = BesideTheControl } ("w-" ++ Protocol.widgetIdToString hosted.id) hosted))
            (Dict.get (Protocol.widgetIdToString widget) all)
        )


typedOut : Model -> Typing.Sent -> Cmd Msg
typedOut model sent =
    send (Protocol.WidgetEvent { widget = Protocol.WidgetId sent.widget, version = paintedVersion model (Protocol.WidgetId sent.widget), path = Encode.list identity sent.path, text = Just sent.text })


paintedVersion : Model -> WidgetId -> Maybe Int
paintedVersion model widget =
    Dict.get (widgetIdToString widget) model.board.hosted
        |> Maybe.andThen .painted
        |> Maybe.andThen .version


{-| What every widget tree is drawn with: the person's folds and typed texts, every hosted widget (for embeds), the compositor when the tree is drawn where the person arranges it, the hooks of its density, and the integrations (a widget whose integration gives it nothing says so above its drawing).
-}
type alias Drawing =
    { local : Widget.Local, all : Dict String Hosted, compositor : Maybe (Widget.Compositor Msg), hooks : Widget.Hooks Msg, catalog : Decode.Value, asks : Asks }


{-| Where a widget's consents ask: beside the control that asked (D103), or only in the system layer over the home screen.
-}
type Asks
    = BesideTheControl
    | InTheSystemLayer


readsHosted : Hosted -> Bool
readsHosted hosted =
    List.member Protocol.Embeds hosted.parts || not (List.isEmpty hosted.asking) || hosted.calling /= Nothing


wiring : Drawing -> String -> Hosted -> Widget.Wiring Msg
wiring drawing scope hosted =
    { hooks = drawing.hooks
    , widget = widgetIdToString hosted.id
    , scope = scope
    , local = drawing.local
    , embeds =
        if readsHosted hosted then
            drawing.all

        else
            Dict.empty
    , compositor = drawing.compositor
    }


roomyHooks : Widget.Hooks Msg
roomyHooks =
    hooks Widget.Roomy


denseHooks : Widget.Hooks Msg
denseHooks =
    hooks Widget.Dense


hooks : Widget.Density -> Widget.Hooks Msg
hooks density =
    Widget.Hooks
        { press = \widget path -> Interacted (Protocol.WidgetId widget) path Nothing
        , submit = \widget path text -> Interacted (Protocol.WidgetId widget) path (Just text)
        , secret = \asked value -> KeepSecret asked value
        , typed = TypedInto
        , cleared = FormSent
        , fold = Folded
        , presented = \offer uri -> Acted (Widget.Offered offer uri)
        , pointed = \uri -> Acted (Widget.Pointed uri)
        , pointer = \widget path pointer -> PointedAt (Protocol.WidgetId widget) path pointer
        , started = Started
        , embedded =
            \via site name ->
                let
                    chain =
                        List.indexedMap
                            (\at segment ->
                                Maybe.withDefault ""
                                    (List.head
                                        (String.split "-"
                                            (if at == 0 then
                                                String.dropLeft 2 segment

                                             else
                                                segment
                                            )
                                        )
                                    )
                            )
                            (String.split "~" site)
                in
                Maybe.withDefault (Status Widget.Failed ("No widget named " ++ name))
                    (Maybe.map
                        (\embedded ->
                            if List.member name chain then
                                Status Widget.Failed ("Widget " ++ name ++ " embeds itself")

                            else
                                Widget.compact (drawn { local = via.local, all = via.embeds, compositor = via.compositor, hooks = via.hooks, catalog = Encode.null, asks = BesideTheControl } (site ++ "~" ++ name) embedded)
                        )
                        (Dict.get name via.embeds)
                    )
        , density = density
        }


drawn : Drawing -> String -> Hosted -> Widget Msg
drawn drawing scope hosted =
    let
        live tree =
            case drawing.asks of
                InTheSystemLayer ->
                    wired drawing scope hosted tree

                BesideTheControl ->
                    beside tree

        beside tree =
            List.foldl
                (\waiting shown ->
                    Widget.beside waiting.control
                        (Native
                            (Ui.blockHtml
                                (Ui.Callout.asking
                                    { key = Protocol.consentIdToString waiting.consent
                                    , label = "Waiting for your OK"
                                    , words = Maybe.withDefault waiting.said (List.head (String.lines waiting.said))
                                    , details = List.drop 1 (String.lines waiting.said)
                                    , allow = Consent waiting.consent Once
                                    , deny = Consent waiting.consent Deny
                                    }
                                )
                            )
                        )
                        shown
                )
                (wired drawing scope hosted tree)
                hosted.asking

        drop label =
            Link { label = label, onPress = Commanded (WidgetDrop { widget = hosted.id }) }

        restore label recovery =
            case recovery of
                Board.Recoverable ->
                    [ Button { label = label, tone = Accent, onPress = Commanded (WidgetRestore { widget = hosted.id }) } ]

                Board.Unrecoverable ->
                    []

        building =
            case hosted.late of
                Board.OnTime ->
                    Stack Column [ InlineLoading { state = Widget.Active, label = "Building " ++ hosted.title }, Skeleton 4 ]

                Board.Overdue ->
                    EmptyState
                        { kind = Widget.Unexpected
                        , title = hosted.title ++ " did not arrive"
                        , text = "The core sent no program for it in 20 seconds: it may not build, or the core does not host it now. Reload the page to ask again."
                        , actions = [ drop "Remove" ]
                        , density = Widget.Dense
                        }

        waited integration failure =
            let
                found =
                    List.head
                        (List.filter (\entry -> entry.title == integration)
                            (Result.withDefault []
                                (Decode.decodeValue
                                    (Decode.list
                                        (Decode.map4 (\name title link modes -> { name = name, title = title, link = link, modes = modes })
                                            (Decode.oneOf [ Decode.field "name" Decode.string, Decode.succeed "" ])
                                            (Decode.oneOf [ Decode.field "title" Decode.string, Decode.succeed "" ])
                                            (Decode.oneOf [ Decode.field "link" Protocol.constructorDecoder, Decode.succeed "" ])
                                            (Decode.oneOf [ Decode.field "modes" (Decode.list Decode.string), Decode.succeed [] ])
                                        )
                                    )
                                    drawing.catalog
                                )
                            )
                        )

                turnOn =
                    case found of
                        Just entry ->
                            if entry.link == "off" then
                                Commanded
                                    (IntegrationUse
                                        { integration = entry.name
                                        , use =
                                            if List.member "demo" entry.modes then
                                                Protocol.DemoSide

                                            else
                                                Protocol.LiveSide
                                        }
                                    )

                            else
                                Acted (Widget.InOrder [ Widget.ShowView "integrations", Widget.Choose "IdeIntegrations/integration" integration ])

                        Nothing ->
                            Acted (Widget.InOrder [ Widget.ShowView "integrations", Widget.Choose "IdeIntegrations/integration" integration ])

                why =
                    case ( hosted.late, Maybe.map .link found ) of
                        ( _, Just "off" ) ->
                            integration ++ " is off in this project, so " ++ hosted.title ++ " cannot draw. Turn it on and it draws once " ++ integration ++ " connects."

                        ( Board.OnTime, _ ) ->
                            hosted.title ++ " reads " ++ integration ++ ", which is not connected yet. It draws as soon as " ++ integration ++ " connects."

                        ( Board.Overdue, Just "needs_secrets" ) ->
                            integration ++ " needs a secret to connect in this project. Set it in Integrations and " ++ hosted.title ++ " draws."

                        ( Board.Overdue, Just "needs_auth" ) ->
                            integration ++ " needs you to sign in before it connects."

                        ( Board.Overdue, Just "authorizing" ) ->
                            integration ++ " waits for the sign-in you opened."

                        ( Board.Overdue, Just "failed" ) ->
                            integration ++ " did not connect in this project. Its card in Integrations says why."

                        ( Board.Overdue, Just "restarting" ) ->
                            integration ++ "'s server keeps ending; TeaIDE starts it again with a growing pause. Its card in Integrations says why."

                        ( Board.Overdue, _ ) ->
                            integration ++ " has not connected in 20 seconds, so " ++ hosted.title ++ " has not drawn yet. Its card in Integrations says what it waits for."

                said =
                    Maybe.withDefault { kind = Widget.NoNotifications, title = "Waiting for " ++ integration, text = why }
                        (Maybe.map (\report -> { kind = Widget.Unexpected, title = integration ++ " did not connect", text = hosted.title ++ " needs " ++ integration ++ ", which did not connect: " ++ report }) failure)
            in
            EmptyState
                { kind = said.kind
                , title = said.title
                , text = said.text
                , actions = [ Button { label = "Turn on", tone = Normal, onPress = turnOn }, drop "Hide" ]
                , density = Widget.Dense
                }

        own =
            case ( hosted.standing, hosted.shown, Maybe.map .tree hosted.painted ) of
                ( Board.FileGone gone, _, _ ) ->
                    EmptyState
                        { kind = Widget.NotFound
                        , title = "File is gone: " ++ gone.path
                        , text = "The journal remembers " ++ hosted.title ++ ", but its file is no longer there, so it cannot run."
                        , actions = restore "Restore" gone.recovery ++ [ drop "Remove" ]
                        , density = Widget.Dense
                        }

                ( Board.MadeElsewhere elsewhere, _, _ ) ->
                    EmptyState
                        { kind = Widget.NotFound
                        , title = "Made in another TeaIDE setup"
                        , text = hosted.title ++ " was made in another TeaIDE setup, at " ++ elsewhere.path ++ ", so it does not run in yours. Removing it takes it off your list; its file stays where it is."
                        , actions = restore "Copy here" elsewhere.recovery ++ [ drop "Remove" ]
                        , density = Widget.Dense
                        }

                ( Board.Dropped, _, _ ) ->
                    EmptyState { kind = Widget.NoData, title = hosted.title ++ " is not in your widgets", text = "It was taken out of this config's list.", actions = [], density = Widget.Dense }

                ( Board.Here, Building, Nothing ) ->
                    building

                ( Board.Here, Board.Live, Nothing ) ->
                    building

                ( Board.Here, Building, Just tree ) ->
                    live tree

                ( Board.Here, Board.Live, Just tree ) ->
                    live tree

                ( Board.Here, Kept _, Nothing ) ->
                    building

                ( Board.Here, Board.Waiting integration, _ ) ->
                    waited integration Nothing

                ( Board.Here, Broken (Protocol.IntegrationOff off), _ ) ->
                    waited off.integration Nothing

                ( Board.Here, Broken (Protocol.IntegrationHeld _), _ ) ->
                    Stack Column
                        [ Native
                            (Html.node "x-lazy"
                                [ property "key" (Encode.string ("held:" ++ Protocol.widgetIdToString hosted.id))
                                , property "sight" (Encode.string "unseen")
                                , Html.Events.on "lazy-visible" (Decode.succeed (FromTrust Trust.Wanted))
                                ]
                                []
                            )
                        , EmptyState
                            { kind = Widget.NoNotifications
                            , title = "Waiting for your OK"
                            , text = "It needs to run code from this project, and TeaIDE has not run anything from it before."
                            , actions = [ Button { label = "Review", tone = Accent, onPress = FromTrust Trust.Wanted }, drop "Hide" ]
                            , density = Widget.Dense
                            }
                        ]

                ( Board.Here, Broken (Protocol.IntegrationFailed unlinked), _ ) ->
                    waited unlinked.integration (Just unlinked.report)

                ( Board.Here, Kept failure, Just tree ) ->
                    Stack Column
                        [ Notification { kind = Widget.Warning, title = "The last good version runs", subtitle = "The new source did not load: " ++ failureText failure }
                        , live tree
                        ]

                ( Board.Here, Broken failure, _ ) ->
                    let
                        file =
                            "widgets/" ++ Protocol.widgetIdToString hosted.id ++ ".elm"

                        failed title subtitle =
                            Native
                                (Ui.blockHtml
                                    (Ui.Notification.actionableBlock Ui.Notification.Error
                                        Ui.Notification.LowContrast
                                        Ui.Notification.Persistent
                                        { title = title, subtitle = subtitle, action = "Open " ++ file, onAction = Acted (Widget.OpenRef (Widget.FileRef file)) }
                                    )
                                )
                    in
                    case failure of
                        Protocol.CompileFailed compiled ->
                            Stack Column
                                [ failed "The widget did not build" "Fix the file and save it; the compiler report is below."
                                , Code compiled.report
                                ]

                        _ ->
                            failed "The widget stopped" (failureText failure)

        mounts =
            case hosted.offline of
                [] ->
                    own

                offline ->
                    Stack Column
                        (List.map (\( mount, why ) -> Notification { kind = Widget.Warning, title = "offline: " ++ why, subtitle = "/" ++ mount ++ " does not answer; agents that read it are told to try again later." }) offline
                            ++ [ own ]
                        )
    in
    Maybe.withDefault mounts
        (Maybe.map
            (\notice ->
                case mounts of
                    Skeleton _ ->
                        notice

                    _ ->
                        Stack Column [ notice, mounts ]
            )
            (Outage.shown drawing.catalog hosted.source KeepSecret)
        )


raiseModal : { goal : Protocol.GoalId, spent : Int, budget : Int, raise : Raise } -> List (Html Msg)
raiseModal raising =
    let
        choice raise =
            case raise of
                HalfAgain ->
                    "half"

                Twice ->
                    "twice"

                Typed _ ->
                    "typed"

        option raise label =
            Html.node "cds-radio-button"
                [ attribute "value" (choice raise)
                , attribute "label-text" label
                , property "checked" (Encode.bool (choice raise == choice raising.raise))
                ]
                []

        offered raise label =
            Maybe.map (\tokens -> option raise (label ++ " · " ++ tokensShort tokens ++ " tokens")) (raisedTo raising raise)

        typed =
            case raising.raise of
                Typed text ->
                    text

                _ ->
                    ""

        target =
            raisedTo raising raising.raise
    in
    [ Html.node "cds-modal"
        [ id "goal-raise", class "modal", attribute "open" "", attribute "size" "sm", Html.Events.preventDefaultOn "cds-modal-beingclosed" (Decode.succeed ( Pressing Leave, True )) ]
        [ Html.node "cds-modal-header"
            []
            [ Html.node "cds-modal-close-button" [] []
            , Html.node "cds-modal-label" [] [ Html.text ("Goal " ++ Protocol.goalIdToString raising.goal) ]
            , Html.node "cds-modal-heading" [] [ Html.text "Raise the budget and continue" ]
            ]
        , Html.node "cds-modal-body"
            []
            [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                [ Html.p [ class "cds--type-body-01" ]
                    [ Html.text
                        ("It spent "
                            ++ tokensShort raising.spent
                            ++ " of its "
                            ++ tokensShort raising.budget
                            ++ " tokens. The agents the budget stopped go on where they stopped, with their work and their conversation. The new budget is for this goal only; .teaide/agents.json stays as it is."
                        )
                    ]
                , Html.node "cds-radio-button-group"
                    [ attribute "legend-text" "New budget"
                    , attribute "name" "goal-raise"
                    , attribute "orientation" "vertical"
                    , attribute "value" (choice raising.raise)
                    , Html.Events.on "cds-radio-button-group-changed"
                        (Decode.at [ "detail", "value" ] Decode.string
                            |> Decode.map
                                (\value ->
                                    Raised
                                        (case value of
                                            "half" ->
                                                HalfAgain

                                            "twice" ->
                                                Twice

                                            _ ->
                                                Typed typed
                                        )
                                )
                        )
                    ]
                    (List.filterMap identity
                        [ offered HalfAgain "+50%"
                        , offered Twice "×2"
                        , Just (option (Typed typed) "Another amount")
                        ]
                    )
                , case raising.raise of
                    Typed text ->
                        Html.node "cds-text-input"
                            ([ id "goal-raise-tokens"
                             , attribute "label" "Tokens"
                             , attribute "placeholder" ("More than " ++ tokensShort raising.spent ++ ", such as " ++ tokensShort (raising.budget * 3) ++ " or 1.5M")
                             , attribute "size" "md"
                             , property "value" (Encode.string text)
                             , Html.Events.on "input" (Decode.map (Raised << Typed) (Decode.at [ "target", "value" ] Decode.string))
                             ]
                                ++ (case ( String.isEmpty (String.trim text), target ) of
                                        ( False, Nothing ) ->
                                            [ attribute "invalid" "", attribute "invalid-text" ("Give more than the " ++ tokensShort raising.spent ++ " tokens it spent, such as " ++ tokensShort (raising.budget * 2) ++ ".") ]

                                        _ ->
                                            []
                                   )
                            )
                            []

                    _ ->
                        Html.text ""
                ]
            ]
        , Html.node "cds-modal-footer"
            []
            [ Html.node "cds-modal-footer-button" [ attribute "kind" "secondary", Html.Events.onClick (Pressing Leave) ] [ Html.text "Cancel" ]
            , Html.node "cds-modal-footer-button"
                ([ attribute "kind" "primary", id "goal-raise-confirm", Html.Events.onClick RaiseConfirmed ]
                    ++ (case target of
                            Just _ ->
                                []

                            Nothing ->
                                [ attribute "disabled" "" ]
                       )
                )
                [ Html.text (Maybe.withDefault "Continue" (Maybe.map (\tokens -> "Continue with " ++ tokensShort tokens) target)) ]
            ]
        ]
    ]
