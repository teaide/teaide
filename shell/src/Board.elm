module Board exposing
    ( Access
    , Owed
    , Agent
    , Board
    , Conflict
    , Consent
    , Appearing
    , InChats
    , Arranged(..)
    , Asking
    , Course(..)
    , Decision
    , Diff
    , Goal
    , Pending(..)
    , Phase(..)
    , Frame
    , Proposal
    , Pull
    , Ruled
    , Hosted
    , Painted
    , Lateness(..)
    , Recovery(..)
    , Standing(..)
    , Resolution(..)
    , Reviewing(..)
    , Reviewed
    , Shown(..)
    , Shot
    , Silence(..)
    , Wheel
    , agentsOf
    , apply
    , offerConsent
    , awaited
    , overdue
    , placed
    , callTitle
    , installTitle
    , installNotice
    , shellCommand
    , bindable
    , containedNotice
    , unshownText
    , titleOf
    , displayed
    , empty
    , pendingFor
    , queue
    , review
    , reviewing
    , widgets
    )

import Dict exposing (Dict)
import Json.Decode as Decode
import Protocol exposing (AccessId, AgentFault, AgentId, AgentWait, DesignFinding, DesignTarget, ShotId, shotIdToString, Asker(..), Author(..), Body(..), Capability, ConsentCall, ConsentId, ContextItem, DecisionId, DiffId, Event, GoalEnding, GoalId, Grant, Hunk, UnshownFile, CallReach, LayerChange, LayerScope, PersonId, ProposalId, PullEnding, PullRuling(..), PullSnapshot, ReviewItem(..), ReviewStanding(..), TeamRole, Verdict, RuleApplied, Side, StatusFact, Steering, StopCause, WidgetFailure, WidgetId, WidgetPart, WidgetShape(..), InterjectionSource(..), agentIdToString, commentIdToString, interjectionIdToString, consentIdToString, decisionIdToString, diffIdToString, goalIdToString, proposalIdToString, accessIdToString, pullIdToString, widgetIdToString)


callTitle : { a | integration : String, tool : String } -> String
callTitle call =
    if call.integration == "terminal" && List.member call.tool [ "run_command", "runCommand" ] then
        "Run a shell command?"

    else
        "Allow " ++ call.integration ++ "." ++ call.tool ++ "?"


installTitle : { a | title : String, step : Protocol.InstallStep } -> String
installTitle app =
    case app.step of
        Protocol.FreshInstall ->
            "Install " ++ app.title ++ "?"

        Protocol.GrownRights _ ->
            "Update " ++ app.title ++ "? It asks for more."


installNotice : { a | author : String, seal : Protocol.AppSeal, source : String, step : Protocol.InstallStep } -> ( String, String, String )
installNotice app =
    let
        granted =
            case app.step of
                Protocol.FreshInstall ->
                    "It runs with the rights below once installed."

                Protocol.GrownRights _ ->
                    "Only the rights below are new; the ones you allowed before stay."
    in
    case app.seal of
        Protocol.SealVerified _ ->
            ( "info", "Signed by " ++ app.author ++ ", verified.", "From the store " ++ app.source ++ ". " ++ granted )

        Protocol.SealUnknown sealed ->
            ( "warning", "Signed by " ++ app.author ++ ", a key you do not know.", "Key " ++ sealed.key ++ ". From the store " ++ app.source ++ ". " ++ granted )

        Protocol.SealNone ->
            ( "warning", "Not signed.", "Nothing says who made it. From " ++ app.source ++ ". " ++ granted )


shellCommand : { a | integration : String, arguments : Decode.Value } -> Maybe String
shellCommand call =
    if call.integration == "terminal" then
        Result.toMaybe (Decode.decodeValue (Decode.field "command" Decode.string) call.arguments)

    else
        Nothing


{-| The "Always" a consent card offers: for a shell command, its read-only programs in this project, or else that exact command (D112, amended 2026-12-14).
-}
bindable : { a | binds : Maybe Protocol.ShellGrant } -> Maybe String -> Maybe String
bindable consent scope =
    Maybe.map
        (\label ->
            case consent.binds of
                Just (Protocol.ShellPrograms shell) ->
                    "Always allow " ++ String.join ", " shell.programs

                Just (Protocol.ShellCommand _) ->
                    "Always allow this command"

                Nothing ->
                    label
        )
        scope


{-| What a consent card says of a widget's one-shot terminal command or a typed project command, which run in a sealed copy of the project (D111, D112).
-}
containedNotice : Protocol.Asker -> ConsentCall -> Maybe CallReach -> Maybe ( String, String, String )
containedNotice asker call reach =
    case ( asker, call ) of
        ( _, Protocol.CommandCall called ) ->
            Just
                (case called.reach of
                    Protocol.CallReads ->
                        ( "info", "It runs sealed and only reads.", "In a copy of the project with no network: whatever it writes stays in the copy. Nothing runs until you allow it." )

                    Protocol.CallChanges ->
                        ( "info", "It runs sealed; you review what it changes.", "In a copy of the project with no network: what it changes waits for your review as a diff. Nothing runs until you allow it." )
                )

        ( Protocol.ForWidget _, Protocol.IntegrationCall called ) ->
            if called.integration == "terminal" && List.member called.tool [ "run_command", "run_task", "pty_run" ] then
                Just
                    (case reach of
                        Just Protocol.CallReads ->
                            ( "info", "It runs sealed and only reads.", "In a copy of the project with no network: whatever it writes stays in the copy. Nothing runs until you allow it." )

                        _ ->
                            ( "info", "It runs sealed; you review what it changes.", "In a copy of the project with no network: what it changes waits for your review as a diff. Nothing runs until you allow it." )
                    )

            else
                Nothing

        _ ->
            Nothing


type Phase
    = Spawned
    | Working { step : Int, doing : String }
    | Finished String
    | Failed String
    | Faulted AgentFault
    | Stopped StopCause


{-| Whether a working agent is heard from, as the watchdog journaled it: heard, or not responding while it waited on something.
-}
type Silence
    = Heard
    | Unheard AgentWait


type alias Agent =
    { id : AgentId, goal : GoalId, parent : Maybe AgentId, title : String, role : Maybe Protocol.AgentRole, task : String, phase : Phase, tokens : Int, touched : List String, rules : List RuleApplied, steps : List String, silence : Silence }


{-| How far a goal got: only written down, run by agents on a branch with a token budget, or ended.
-}
type Course
    = Written
    | Launched { budget : Int, branch : String, model : String }
    | Ended { budget : Int, branch : String, model : String } GoalEnding


type alias Goal =
    { id : GoalId, text : String, agents : List AgentId, course : Course, merged : Int, context : List ContextItem, target : Maybe Protocol.GoalTarget, follows : List String, arranged : Arranged }


{-| What a goal did to the person's arrangement of TeaIDE: nothing, a change that stands, or one taken back.
-}
type Arranged
    = Untouched
    | Standing
    | TakenBack


type Resolution
    = Open
    | Accepted
    | Returned String
    | Rejected
    | Answered String
    | Granted Grant
    | Resolved Side
    | Withdrawn
      -- An agent's diff already written into the chat's checkout; Changes rules its files.
    | Applied


type alias Consent =
    { id : ConsentId, asker : Asker, call : ConsentCall, steered : Maybe Steering, reach : Maybe CallReach, said : Maybe String, control : Maybe Decode.Value, binds : Maybe Protocol.ShellGrant, since : Float, resolution : Resolution }


type alias Conflict =
    { diff : DiffId, goal : GoalId, files : List String, author : Maybe AgentId, resolution : Resolution }


type alias Diff =
    { id : DiffId, author : Author, claim : String, hunks : List Hunk, unshown : List UnshownFile, resolution : Resolution }


type alias Decision =
    { id : DecisionId, agent : AgentId, question : String, options : List String, elsewhere : Maybe Protocol.Elsewhere, resolution : Resolution }


{-| A proposed layer of the workspace program: where it would be written, its source, what it changes on the desktop, the status bar before and after, and what it may now do.
-}
type alias Proposal =
    { id : ProposalId, scope : LayerScope, path : String, source : String, changes : List LayerChange, before : List StatusFact, after : List StatusFact, capabilities : List Capability, resolution : Resolution }


{-| A newcomer's request for access to a capability, filed to this person as one of its approvers.
-}
type alias Access =
    { id : AccessId, person : String, name : String, capability : String, reason : String, resolution : Resolution }


{-| What a brought agent asks its owner, open until she answers on her page or her terminal (board L).
-}
type alias Owed =
    { conversation : Protocol.ConversationId, agent : String, name : String, ask : Int, owner : Protocol.Steerer, about : Protocol.OwnerAbout }


{-| The person's ruling on one revision of a pull request, as GitHub took it.
-}
type alias Ruled =
    { revision : String, ruling : PullRuling, by : PersonId, name : String }


{-| A pull request in the review queue: its newest snapshot from GitHub, the rulings on it, and whether it was merged or closed.
-}
type alias Pull =
    { snapshot : PullSnapshot, rulings : List Ruled, ending : Maybe PullEnding, review : Maybe ReviewStanding, resolution : Resolution }


{-| What the shared queue holds about one item: each person's latest ruling, and its standing under the policy.
-}
type alias Reviewed =
    { rulings : List { by : String, name : String, role : TeamRole, verdict : Verdict }, standing : Maybe ReviewStanding }


type Pending
    = Question Decision
    | Review Diff
    | Permission Consent
    | Clash Conflict
    | Proposed Proposal
    | Requested Access
    | External Pull


{-| What became of a widget the last time it was built.
-}
type Shown
    = Building
    | Waiting String
    | Live
    | Broken WidgetFailure
    | Kept WidgetFailure


{-| Where a widget stands for this core's config folder, as the core's Widgets list says (D99): its own, its file
gone, made in another config folder, or taken out of this folder's list.
-}
type Standing
    = Here
    | FileGone { path : String, recovery : Recovery }
    | MadeElsewhere { path : String, recovery : Recovery }
    | Dropped


{-| Whether a widget's source can come back into this config folder.
-}
type Recovery
    = Recoverable
    | Unrecoverable


{-| Whether a widget that waits (for its program, or for its integration) has waited past the bound.
-}
type Lateness
    = OnTime
    | Overdue


{-| A widget as the log tells it, with the latest tree the display channel delivered and its version, the folders its app serves that
did not answer the last time they were asked, each with why, where it stands for this config folder, since
when it waits, the calls of its own that wait for the person's OK, and the integration of its call journaled since
its last drawing, with when.
-}
type alias Hosted =
    { id : WidgetId, title : String, source : String, shown : Shown, painted : Maybe Painted, shape : WidgetShape, parts : List WidgetPart, offline : List ( String, String ), standing : Standing, since : Float, late : Lateness, asking : List Asking, calling : Maybe { integration : String, since : Float } }


{-| A widget's call that waits for the person's OK: its consent, what the card says, the path of the control whose
event made it (none when no input did), where the shell draws the callout, and when it was asked (the core's clock).
-}
type alias Asking =
    { consent : ConsentId, said : String, control : Maybe Decode.Value, since : Float }


{-| A surface's tree as the display channel delivered it, with the version the core drew it as.
-}
type alias Frame =
    { surface : WidgetId, version : Maybe Int, tree : Decode.Value }


{-| A widget's tree as the shell draws it, with the version the core drew it as, which its events name.
-}
type alias Painted =
    { version : Maybe Int, tree : Decode.Value }


{-| A screenshot an agent or the person took, at one viewport, with its critique once there is one.
-}
type alias Shot =
    { id : ShotId, agent : Maybe AgentId, target : DesignTarget, width : Int, height : Int, label : String, critique : Maybe { scale : String, findings : List DesignFinding } }


{-| A running goal's shared wheel as far as the shell draws its rulings: who holds it, the interjections waiting for them in order, and the comments that already became instructions.
-}
type alias Wheel =
    { holder : Maybe Protocol.Steerer, waiting : List String, instructed : List String }


type alias Board =
    { last : Int
    , goals : List Goal
    , agents : Dict String Agent
    , tokens : Int
    , diffs : Dict String Diff
    , decisions : Dict String Decision
    , consents : Dict String Consent
    , conflicts : Dict String Conflict
    , proposals : Dict String Proposal
    , accesses : Dict String Access
    , owed : Dict String Owed
    , pulls : Dict String Pull
    , reviews : Dict String Reviewed
    , order : List Pending
    , hosted : Dict String Hosted
    , hostedOrder : List WidgetId
    , packs : Dict String String
    , shots : List Shot
    , pins : List GoalId
    , wheels : Dict String Wheel
    , made : Dict String GoalId
    , appearing : Dict String Appearing
    , inChats : Dict String InChats
    , outOfBar : List String
    , openers : List ( Protocol.SubjectKind, WidgetId )
    }


{-| A widget showing in the person's chats: where, and since when.
-}
type alias Appearing =
    { widget : WidgetId, place : Protocol.ChatPlace, since : Float }


{-| An app the person let into their chats.
-}
type alias InChats =
    { app : String, widget : WidgetId, title : String, rights : List String, opens : List Protocol.SubjectKind }


empty : Board
empty =
    { last = 0, goals = [], agents = Dict.empty, tokens = 0, diffs = Dict.empty, decisions = Dict.empty, consents = Dict.empty, conflicts = Dict.empty, proposals = Dict.empty, pulls = Dict.empty, reviews = Dict.empty, accesses = Dict.empty, owed = Dict.empty, order = [], hosted = Dict.empty, hostedOrder = [], packs = Dict.empty, shots = [], pins = [], wheels = Dict.empty, made = Dict.empty, appearing = Dict.empty, inChats = Dict.empty, outOfBar = [], openers = [] }


{-| A file a diff carries without its bytes, said in words: what it is, its size and digest.
-}
unshownText : UnshownFile -> String
unshownText file =
    let
        side blob =
            case blob of
                Just found ->
                    String.fromInt found.bytes ++ " bytes, " ++ found.digest

                Nothing ->
                    "none"
    in
    (case file.reason of
        Protocol.UnshownBinary ->
            "Binary file, not shown"

        Protocol.UnshownTooLarge ->
            "Too large to show"
    )
        ++ ": before "
        ++ side file.before
        ++ "; after "
        ++ side file.after
        ++ "."


offerConsent : Float -> { a | consent : ConsentId, asker : Asker, call : ConsentCall, steered : Maybe Steering, reach : Maybe CallReach, said : Maybe String, control : Maybe Decode.Value, binds : Maybe Protocol.ShellGrant } -> Board -> Board
offerConsent ts asked board =
    let
        consent =
            { id = asked.consent, asker = asked.asker, call = asked.call, steered = asked.steered, reach = asked.reach, said = asked.said, control = asked.control, binds = asked.binds, since = ts, resolution = Open }
    in
    { board
        | consents = Dict.insert (consentIdToString asked.consent) consent board.consents
        , order =
            case asked.call of
                Protocol.MicrophoneCall _ ->
                    board.order

                _ ->
                    board.order ++ [ Permission consent ]
        , hosted =
            case ( asked.asker, asked.call ) of
                ( _, Protocol.MicrophoneCall _ ) ->
                    board.hosted

                ( ForWidget widget, _ ) ->
                    Dict.update (widgetIdToString widget) (Maybe.map (\hosted -> { hosted | asking = hosted.asking ++ [ askingOf consent ] })) board.hosted

                _ ->
                    board.hosted
    }


apply : Event -> Board -> Board
apply event board =
    if event.seq <= board.last then
        board

    else
        let
            touched =
                case event.body of
                    WidgetInstalled installed ->
                        Just installed.widget

                    WidgetLive live ->
                        Just live.widget

                    WidgetWaiting waiting ->
                        Just waiting.widget

                    WidgetFailed failed ->
                        Just failed.widget

                    WidgetKept kept ->
                        Just kept.widget

                    _ ->
                        Nothing

            settled =
                settle event.ts event.body { board | last = event.seq }
        in
        Maybe.withDefault settled
            (Maybe.map (\id -> { settled | hosted = Dict.update (widgetIdToString id) (Maybe.map (\hosted -> { hosted | since = event.ts, late = OnTime })) settled.hosted }) touched)


awaited : Board -> List Hosted
awaited board =
    List.filter
        (\hosted ->
            case ( hosted.late, hosted.shown, hosted.painted ) of
                ( Overdue, _, _ ) ->
                    False

                ( OnTime, Waiting _, _ ) ->
                    True

                ( OnTime, Building, Nothing ) ->
                    True

                ( OnTime, Live, Nothing ) ->
                    True

                ( OnTime, Kept _, Nothing ) ->
                    True

                _ ->
                    False
        )
        (Dict.values board.hosted)


overdue : { now : Float, opened : Float, bound : Float } -> Board -> Board
overdue clock board =
    List.foldl
        (\hosted known ->
            if clock.now - max hosted.since clock.opened > clock.bound then
                { known | hosted = Dict.insert (widgetIdToString hosted.id) { hosted | late = Overdue } known.hosted }

            else
                known
        )
        board
        (awaited board)


placed : Decode.Value -> Board -> Board
placed list board =
    let
        recovery =
            Decode.map
                (\tag ->
                    if tag == "recoverable" then
                        Recoverable

                    else
                        Unrecoverable
                )
                (Decode.oneOf [ Decode.field "recovery" Decode.string, Decode.succeed "" ])

        path =
            Decode.oneOf [ Decode.field "path" Decode.string, Decode.succeed "" ]

        standingDecoder =
            Decode.field "built" Decode.string
                |> Decode.andThen
                    (\built ->
                        case built of
                            "gone" ->
                                Decode.map2 (\at kept -> FileGone { path = at, recovery = kept }) path recovery

                            "elsewhere" ->
                                Decode.map2 (\at kept -> MadeElsewhere { path = at, recovery = kept }) path recovery

                            "dropped" ->
                                Decode.succeed Dropped

                            _ ->
                                Decode.succeed Here
                    )

        listed =
            Dict.fromList (Result.withDefault [] (Decode.decodeValue (Decode.list (Decode.map2 Tuple.pair (Decode.field "name" Decode.string) standingDecoder)) list))
    in
    { board | hosted = Dict.map (\key hosted -> { hosted | standing = Maybe.withDefault Here (Dict.get key listed) }) board.hosted }


settle : Float -> Body -> Board -> Board
settle ts body board =
    let
        wheel goal change =
            { board | wheels = Dict.insert (goalIdToString goal) (change (Maybe.withDefault { holder = Nothing, waiting = [], instructed = [] } (Dict.get (goalIdToString goal) board.wheels))) board.wheels }

        agent id change =
            { board | agents = Dict.update (agentIdToString id) (Maybe.map change) board.agents }

        goalOf id change =
            { board
                | goals =
                    List.map
                        (\g ->
                            if goalIdToString g.id == goalIdToString id then
                                change g

                            else
                                g
                        )
                        board.goals
            }

        mounted widget change =
            Maybe.withDefault board (Maybe.map (\id -> { board | hosted = Dict.update (widgetIdToString id) (Maybe.map (\hosted -> { hosted | offline = change hosted.offline })) board.hosted }) widget)

        resolveDiff id resolution =
            { board | diffs = Dict.update (diffIdToString id) (Maybe.map (\d -> { d | resolution = resolution })) board.diffs }
    in
    case body of
        GoalCreated goal ->
            { board | goals = board.goals ++ [ { id = goal.goal, text = goal.text, agents = [], course = Written, merged = 0, context = [], target = Nothing, follows = [], arranged = Untouched } ] }

        GoalRouted routed ->
            goalOf routed.goal (\g -> { g | target = Just routed.target })

        AgentActed _ ->
            board

        BrowserPinned _ ->
            board

        BrowserPinResolved _ ->
            board

        BrowserDriven _ ->
            board

        GoalContexted contexted ->
            goalOf contexted.goal (\g -> { g | context = contexted.items })

        AgentRuled ruled ->
            agent ruled.agent (\a -> { a | rules = ruled.rules })

        GoalLaunched launched ->
            goalOf launched.goal (\g -> { g | course = Launched { budget = launched.budget, branch = launched.branch, model = launched.model } })

        GoalEnded ended ->
            let
                closed =
                    goalOf ended.goal
                        (\g ->
                            { g
                                | course =
                                    case g.course of
                                        Launched launched ->
                                            Ended { budget = launched.budget, branch = launched.branch, model = launched.model } ended.ending

                                        _ ->
                                            Ended { budget = 0, branch = "", model = "" } ended.ending
                            }
                        )

                ours id =
                    Maybe.withDefault False (Maybe.map (\a -> goalIdToString a.goal == goalIdToString ended.goal) (Dict.get (agentIdToString id) closed.agents))

                withdrawn record =
                    case record.resolution of
                        Open ->
                            { record | resolution = Withdrawn }

                        _ ->
                            record

                asked asker record =
                    case asker of
                        ForAgent id ->
                            if ours id then
                                withdrawn record

                            else
                                record

                        ForWidget _ ->
                            record

                        ForReview _ ->
                            record

                        ForTeaide ->
                            record
            in
            { closed
                | decisions = Dict.map (\_ d -> asked (ForAgent d.agent) d) closed.decisions
                , consents = Dict.map (\_ c -> asked c.asker c) closed.consents
                , diffs =
                    Dict.map
                        (\_ d ->
                            case d.author of
                                ByAgent id ->
                                    asked (ForAgent id) d

                                ByPerson ->
                                    d

                                ByWidget id ->
                                    asked (ForWidget id) d

                                ByQuestion _ ->
                                    d
                        )
                        closed.diffs
                , conflicts =
                    Dict.map
                        (\_ c ->
                            if goalIdToString c.goal == goalIdToString ended.goal then
                                withdrawn c

                            else
                                c
                        )
                        closed.conflicts
            }

        GoalBudgetRaised raised ->
            goalOf raised.goal
                (\g ->
                    { g
                        | course =
                            case g.course of
                                Ended ended _ ->
                                    Launched { budget = raised.budget, branch = ended.branch, model = ended.model }

                                Launched launched ->
                                    Launched { launched | budget = raised.budget }

                                Written ->
                                    Written
                    }
                )

        AgentResumed resumed ->
            agent resumed.agent
                (\a ->
                    { a
                        | phase =
                            case List.reverse a.steps of
                                last :: _ ->
                                    Working { step = List.length a.steps, doing = last }

                                [] ->
                                    Spawned
                    }
                )

        DiffMerged merged ->
            goalOf merged.goal (\g -> { g | merged = g.merged + 1 })

        AgentTouched touched ->
            agent touched.agent
                (\a ->
                    { a
                        | touched =
                            List.foldl
                                (\path kept ->
                                    if List.member path kept then
                                        kept

                                    else
                                        kept ++ [ path ]
                                )
                                a.touched
                                (touched.read ++ touched.changed)
                    }
                )

        AgentStopped halted ->
            let
                stopped =
                    agent halted.agent (\a -> { a | phase = Stopped halted.cause })

                mine id =
                    agentIdToString id == agentIdToString halted.agent

                withdrawn resolution =
                    case resolution of
                        Open ->
                            Withdrawn

                        other ->
                            other

                byAuthor author record =
                    case author of
                        ByAgent id ->
                            if mine id then
                                { record | resolution = withdrawn record.resolution }

                            else
                                record

                        ByPerson ->
                            record

                        ByWidget _ ->
                            record

                        ByQuestion _ ->
                            record

                byAsker asker record =
                    case asker of
                        ForAgent id ->
                            if mine id then
                                { record | resolution = withdrawn record.resolution }

                            else
                                record

                        ForWidget _ ->
                            record

                        ForReview _ ->
                            record

                        ForTeaide ->
                            record
            in
            { stopped
                | decisions = Dict.map (\_ d -> byAsker (ForAgent d.agent) d) stopped.decisions
                , diffs = Dict.map (\_ d -> byAuthor d.author d) stopped.diffs
                , consents = Dict.map (\_ c -> byAsker c.asker c) stopped.consents
                , conflicts = Dict.map (\_ c -> Maybe.withDefault c (Maybe.map (\author -> byAsker (ForAgent author) c) c.author)) stopped.conflicts
            }

        AgentFaulted faulted ->
            agent faulted.agent (\a -> { a | phase = Faulted faulted.fault })

        ConsentAsked asked ->
            offerConsent ts asked board

        ConsentAnswered answered ->
            { board
                | consents = Dict.update (consentIdToString answered.consent) (Maybe.map (\c -> { c | resolution = Granted answered.grant })) board.consents
                , hosted =
                    case Maybe.map .asker (Dict.get (consentIdToString answered.consent) board.consents) of
                        Just (ForWidget widget) ->
                            Dict.update (widgetIdToString widget) (Maybe.map (\hosted -> { hosted | asking = List.filter (\waiting -> waiting.consent /= answered.consent) hosted.asking })) board.hosted

                        _ ->
                            board.hosted
            }

        MergeConflicted conflicted ->
            let
                conflict =
                    { diff = conflicted.diff
                    , goal = conflicted.goal
                    , files = conflicted.files
                    , author =
                        Maybe.andThen
                            (\d ->
                                case d.author of
                                    ByAgent author ->
                                        Just author

                                    ByPerson ->
                                        Nothing

                                    ByWidget _ ->
                                        Nothing

                                    ByQuestion _ ->
                                        Nothing
                            )
                            (Dict.get (diffIdToString conflicted.diff) board.diffs)
                    , resolution = Open
                    }
            in
            { board
                | conflicts = Dict.insert (diffIdToString conflicted.diff) conflict board.conflicts
                , order =
                    case Dict.get (diffIdToString conflicted.diff) board.conflicts of
                        Just _ ->
                            board.order

                        Nothing ->
                            board.order ++ [ Clash conflict ]
            }

        LayerProposed proposed ->
            let
                proposal =
                    { id = proposed.proposal, scope = proposed.scope, path = proposed.path, source = proposed.source, changes = proposed.changes, before = proposed.before, after = proposed.after, capabilities = proposed.capabilities, resolution = Open }
            in
            { board | proposals = Dict.insert (proposalIdToString proposed.proposal) proposal board.proposals, order = board.order ++ [ Proposed proposal ] }

        LayerAccepted accepted ->
            { board | proposals = Dict.update (proposalIdToString accepted.proposal) (Maybe.map (\p -> { p | resolution = Accepted })) board.proposals }

        LayerDeclined declined ->
            { board | proposals = Dict.update (proposalIdToString declined.proposal) (Maybe.map (\p -> { p | resolution = Withdrawn })) board.proposals }

        AccessAsked asked ->
            let
                access =
                    { id = asked.access, person = asked.person, name = asked.name, capability = asked.capability, reason = asked.reason, resolution = Open }
            in
            if Dict.member (accessIdToString asked.access) board.accesses then
                board

            else
                { board | accesses = Dict.insert (accessIdToString asked.access) access board.accesses, order = board.order ++ [ Requested access ] }

        AccessGranted granted ->
            { board | accesses = Dict.update (accessIdToString granted.access) (Maybe.map (\a -> { a | resolution = Accepted })) board.accesses }

        AccessDenied denied ->
            { board | accesses = Dict.update (accessIdToString denied.access) (Maybe.map (\a -> { a | resolution = Withdrawn })) board.accesses }

        AccessRequested _ ->
            board

        MemberJoined _ ->
            board

        WorkImported _ ->
            board

        PullLanded landed ->
            let
                key =
                    pullIdToString landed.snapshot.pull

                pull =
                    standing (Maybe.withDefault { snapshot = landed.snapshot, rulings = [], ending = Nothing, review = Nothing, resolution = Open } (Maybe.map (\known -> { known | snapshot = landed.snapshot }) (Dict.get key board.pulls)))
            in
            { board
                | pulls = Dict.insert key pull board.pulls
                , order =
                    if Dict.member key board.pulls then
                        board.order

                    else
                        board.order ++ [ External pull ]
            }

        PullRuled ruled ->
            { board | pulls = Dict.update (pullIdToString ruled.pull) (Maybe.map (\p -> standing { p | rulings = p.rulings ++ [ { revision = ruled.revision, ruling = ruled.ruling, by = ruled.by, name = ruled.name } ] })) board.pulls }

        PullEnded ended ->
            { board | pulls = Dict.update (pullIdToString ended.pull) (Maybe.map (\p -> standing { p | ending = Just ended.ending })) board.pulls }

        ReviewRuled ruled ->
            let
                entry =
                    { by = ruled.by, name = ruled.name, role = ruled.role, verdict = ruled.verdict }

                known =
                    Maybe.withDefault { rulings = [], standing = Nothing } (Dict.get (reviewKey ruled.item) board.reviews)
            in
            { board | reviews = Dict.insert (reviewKey ruled.item) { known | rulings = List.filter (\r -> r.by /= ruled.by) known.rulings ++ [ entry ] } board.reviews }

        ReviewStood stood ->
            let
                known =
                    Maybe.withDefault { rulings = [], standing = Nothing } (Dict.get (reviewKey stood.item) board.reviews)

                reviewed =
                    { board | reviews = Dict.insert (reviewKey stood.item) { known | standing = Just stood.standing } board.reviews }
            in
            case stood.item of
                ItemPull item ->
                    { reviewed
                        | pulls =
                            Dict.update (pullIdToString item.pull)
                                (Maybe.map
                                    (\p ->
                                        if p.snapshot.revision == item.revision then
                                            standing { p | review = Just stood.standing }

                                        else
                                            p
                                    )
                                )
                                reviewed.pulls
                    }

                _ ->
                    reviewed

        GoalAsked asked ->
            wheel asked.goal (\found -> { found | holder = Just { person = asked.by, name = asked.name } })

        WheelTaken taken ->
            wheel taken.goal (\found -> { found | holder = Just taken.by })

        WheelHanded handed ->
            wheel handed.goal (\found -> { found | holder = Just handed.holder })

        WheelInterjected said ->
            wheel said.goal
                (\found ->
                    { found
                        | waiting = found.waiting ++ [ interjectionIdToString said.interjection ]
                        , instructed =
                            case said.source of
                                FromComment from ->
                                    found.instructed ++ [ commentIdToString from.comment ]

                                Spoken ->
                                    found.instructed
                    }
                )

        WheelLetIn entered ->
            { board | wheels = Dict.map (\_ found -> { found | waiting = List.filter ((/=) (interjectionIdToString entered.interjection)) found.waiting }) board.wheels }

        WheelReached _ ->
            board

        ChatQueued _ ->
            board

        RoomOpened _ ->
            board

        RoomJoined _ ->
            board

        RoomRoles _ ->
            board

        RoomNarrowed _ ->
            board

        RoomAgentsSet _ ->
            board

        RoomAgentPaused _ ->
            board

        RoomOwnerAsked asked ->
            { board | owed = Dict.insert (Protocol.conversationIdToString asked.conversation ++ "/" ++ asked.agent ++ "/" ++ String.fromInt asked.ask) asked board.owed }

        RoomOwnerAnswered answered ->
            { board | owed = Dict.remove (Protocol.conversationIdToString answered.conversation ++ "/" ++ answered.agent ++ "/" ++ String.fromInt answered.ask) board.owed }

        RoomAgentLeft _ ->
            board

        RoomSpent _ ->
            board

        RoomTaskWritten _ ->
            board

        RoomTaskTitled _ ->
            board

        RoomClaimed _ ->
            board

        RoomSaid _ ->
            board

        RoomTurnBegan _ ->
            board

        RoomStepped _ ->
            board

        RoomActed _ ->
            board

        RoomEdited _ ->
            board

        RoomSpoke _ ->
            board

        RoomTurnEnded _ ->
            board

        RoomCaughtUp _ ->
            board

        RoomCheckpoint _ ->
            board

        ChatQueueStarted _ ->
            board

        ChatQueueFinished _ ->
            board

        ChatPlaced _ ->
            board

        ChatMoved _ ->
            board

        WorktreeRetired _ ->
            board

        RunAsked _ ->
            board

        RunAnswered _ ->
            board

        CapabilityAsked _ ->
            board

        CapabilityAnswered _ ->
            board

        WorkspaceSuggested _ ->
            board

        DesignShot shot ->
            { board | shots = board.shots ++ [ { id = shot.shot, agent = shot.agent, target = shot.target, width = shot.width, height = shot.height, label = shot.label, critique = Nothing } ] }

        DesignCritiqued critiqued ->
            { board
                | shots =
                    List.map
                        (\shot ->
                            if shotIdToString shot.id == shotIdToString critiqued.shot then
                                { shot | critique = Just { scale = critiqued.scale, findings = critiqued.findings } }

                            else
                                shot
                        )
                        board.shots
            }

        InviteIssued _ ->
            board

        GoalFollowed followed ->
            goalOf followed.goal (\g -> { g | follows = followed.text :: g.follows })

        GoalRewound rewound ->
            goalOf rewound.goal (\g -> { g | follows = List.drop 1 g.follows })

        SessionSet _ ->
            board

        SessionUndone _ ->
            board

        LogRepaired _ ->
            board

        LogSetAside _ ->
            board

        IntegrationCalled called ->
            case ( called.asker, called.call ) of
                ( ForWidget widget, Protocol.IntegrationCall call ) ->
                    { board | hosted = Dict.update (widgetIdToString widget) (Maybe.map (\hosted -> { hosted | calling = Just { integration = call.integration, since = ts } })) board.hosted }

                _ ->
                    board

        AgentRan _ ->
            board

        AgentNoted _ ->
            board

        SessionMarked marked ->
            case marked.session of
                Protocol.GoalSession pinned ->
                    { board
                        | pins =
                            case marked.pin of
                                Protocol.PinnedSession ->
                                    pinned.goal :: List.filter (\known -> known /= pinned.goal) board.pins

                                Protocol.UnpinnedSession ->
                                    List.filter (\known -> known /= pinned.goal) board.pins
                    }

                Protocol.ThreadSession _ ->
                    board

        WidgetMade widget ->
            { board | made = Dict.insert (widgetIdToString widget.widget) widget.goal board.made }

        WidgetDropped dropped ->
            case dropped.config of
                Nothing ->
                    { board
                        | hosted = Dict.remove (widgetIdToString dropped.widget) board.hosted
                        , hostedOrder = List.filter (\known -> known /= dropped.widget) board.hostedOrder
                    }

                Just _ ->
                    board

        GoalArranged arranged ->
            goalOf arranged.goal (\g -> { g | arranged = Standing })

        GoalUnarranged taken ->
            goalOf taken.goal (\g -> { g | arranged = TakenBack })

        QuestionArranged _ ->
            board

        AgentUnresponsive quiet ->
            agent quiet.agent (\a -> { a | silence = Unheard quiet.waiting })

        AgentResponding heard ->
            agent heard.agent (\a -> { a | silence = Heard })

        AgentRetried retried ->
            agent retried.agent (\a -> { a | silence = Heard })

        InviteRevoked _ ->
            board

        MemberSignedIn _ ->
            board

        MemberDeparted _ ->
            board

        GithubConnected _ ->
            board

        WorkspaceBuilt _ ->
            board

        WorkspaceFailed _ ->
            board

        WorkspaceFellBack _ ->
            board

        MergeResolved resolved ->
            { board | conflicts = Dict.update (diffIdToString resolved.diff) (Maybe.map (\c -> { c | resolution = Resolved resolved.side })) board.conflicts }

        AgentSpawned spawned ->
            let
                joined goal =
                    if goalIdToString goal.id == goalIdToString spawned.goal then
                        { goal | agents = goal.agents ++ [ spawned.agent ] }

                    else
                        goal
            in
            { board
                | goals = List.map joined board.goals
                , agents =
                    Dict.insert (agentIdToString spawned.agent)
                        { id = spawned.agent
                        , goal = spawned.goal
                        , parent = spawned.parent
                        , title = Maybe.withDefault (titleOf spawned.task) spawned.title
                        , role = spawned.role
                        , task = spawned.task
                        , phase = Spawned
                        , tokens = 0
                        , touched = []
                        , steps = []
                        , rules = []
                        , silence = Heard
                        }
                        board.agents
            }

        AgentStep step ->
            agent step.agent (\a -> { a | phase = Working { step = step.step, doing = step.description }, steps = a.steps ++ [ step.description ], silence = Heard })

        AgentFinished finished ->
            agent finished.agent (\a -> { a | phase = Finished finished.summary })

        AgentFailed failed ->
            agent failed.agent (\a -> { a | phase = Failed failed.reason })

        BudgetTick tick ->
            let
                cached =
                    Maybe.withDefault 0 tick.cachedTokens

                spent =
                    tick.inputTokens - cached + (cached + 9) // 10 + tick.outputTokens

                charged =
                    agent tick.agent (\a -> { a | tokens = a.tokens + spent, silence = Heard })
            in
            { charged | tokens = board.tokens + spent }

        AgentMessage _ ->
            board

        AgentThought _ ->
            board

        GoalMeasured _ ->
            board

        DiffStaged staged ->
            let
                diff =
                    { id = staged.diff, author = staged.author, claim = staged.claim, hunks = staged.hunks, unshown = Maybe.withDefault [] staged.unshown, resolution = Open }
            in
            { board | diffs = Dict.insert (diffIdToString staged.diff) diff board.diffs, order = board.order ++ [ Review diff ] }

        DiffAccepted accepted ->
            resolveDiff accepted.diff Accepted

        DiffReturned returned ->
            resolveDiff returned.diff (Returned returned.note)

        DiffRejected rejected ->
            resolveDiff rejected.diff Rejected

        DiffFileRuled _ ->
            board

        ChatEditsChosen _ ->
            board

        PullReviewOpened _ ->
            board

        PullReviewRemarked _ ->
            board

        PullReviewDropped _ ->
            board

        PullReviewWorded _ ->
            board

        PullReviewSent _ ->
            board

        DiffApplied applied ->
            resolveDiff applied.diff Applied

        DecisionAsked asked ->
            let
                decision =
                    { id = asked.decision, agent = asked.agent, question = asked.question, options = asked.options, elsewhere = asked.elsewhere, resolution = Open }
            in
            { board
                | decisions = Dict.insert (decisionIdToString asked.decision) decision board.decisions
                , order = board.order ++ [ Question decision ]
            }

        DecisionAnswered answered ->
            { board
                | decisions =
                    Dict.update (decisionIdToString answered.decision)
                        (Maybe.map (\d -> { d | resolution = Answered answered.choice }))
                        board.decisions
            }

        WidgetInstalled installed ->
            let
                key =
                    widgetIdToString installed.widget

                previous =
                    Maybe.withDefault (unknown board installed.widget) (Dict.get key board.hosted)
            in
            { board
                | hosted =
                    Dict.insert key
                        { previous
                            | title = installed.title
                            , source = installed.source
                            , shown =
                                case previous.shown of
                                    Live ->
                                        Live

                                    _ ->
                                        Building
                        }
                        board.hosted
                , hostedOrder =
                    if Dict.member key board.hosted then
                        board.hostedOrder

                    else
                        board.hostedOrder ++ [ installed.widget ]
            }

        WidgetFailed failed ->
            let
                key =
                    widgetIdToString failed.widget

                previous =
                    Maybe.withDefault (unknown board failed.widget) (Dict.get key board.hosted)
            in
            { board
                | hosted = Dict.insert key { previous | shown = Broken failed.failure } board.hosted
                , hostedOrder =
                    if Dict.member key board.hosted then
                        board.hostedOrder

                    else
                        board.hostedOrder ++ [ failed.widget ]
            }

        WidgetWaiting waiting ->
            let
                key =
                    widgetIdToString waiting.widget

                previous =
                    Maybe.withDefault (unknown board waiting.widget) (Dict.get key board.hosted)
            in
            { board
                | hosted = Dict.insert key { previous | shown = Waiting waiting.integration } board.hosted
                , hostedOrder =
                    if Dict.member key board.hosted then
                        board.hostedOrder

                    else
                        board.hostedOrder ++ [ waiting.widget ]
            }

        MountOnline online ->
            mounted online.widget (List.filter (\( mount, _ ) -> mount /= online.mount))

        MountOffline offline ->
            mounted offline.widget (\known -> List.filter (\( mount, _ ) -> mount /= offline.mount) known ++ [ ( offline.mount, offline.why ) ])

        MachineConnected _ ->
            board

        MachineDisconnected _ ->
            board

        AppInstalled _ ->
            board

        AppUpdated _ ->
            board

        AppRemoved _ ->
            board

        ChatAppeared appeared ->
            { board | appearing = Dict.insert (widgetIdToString appeared.widget) { widget = appeared.widget, place = appeared.place, since = ts } board.appearing }

        ChatVanished vanished ->
            { board | appearing = Dict.remove (widgetIdToString vanished.widget) board.appearing }

        ClipChanged _ ->
            board

        BarPlaced moved ->
            let
                others =
                    List.filter (\app -> app /= moved.app) board.outOfBar
            in
            { board
                | outOfBar =
                    case moved.standing of
                        Protocol.OutOfBar ->
                            moved.app :: others

                        Protocol.InBar ->
                            others
            }

        ChatAccessGranted granted ->
            { board | inChats = Dict.insert granted.app { app = granted.app, widget = granted.widget, title = granted.title, rights = granted.rights, opens = granted.opens } board.inChats }

        ChatAccessRemoved removed ->
            { board
                | inChats = Dict.remove removed.app board.inChats
                , appearing =
                    Maybe.withDefault board.appearing
                        (Maybe.map (\found -> Dict.remove (widgetIdToString found.widget) board.appearing) (Dict.get removed.app board.inChats))
            }

        ChatHanded _ ->
            board

        ChatOpenerSet set ->
            { board | openers = List.map (\widget -> ( set.subject, widget )) (Maybe.withDefault [] (Maybe.map List.singleton set.widget)) ++ List.filter (\( subject, _ ) -> subject /= set.subject) board.openers }

        WidgetAimed _ ->
            board

        WidgetKept kept ->
            let
                key =
                    widgetIdToString kept.widget
            in
            { board | hosted = Dict.update key (Maybe.map (\previous -> { previous | shown = Kept kept.failure })) board.hosted }

        WidgetLive live ->
            let
                key =
                    widgetIdToString live.widget

                previous =
                    Maybe.withDefault (unknown board live.widget) (Dict.get key board.hosted)
            in
            { board
                | hosted = Dict.insert key { previous | shown = Live, shape = live.shape, parts = live.parts } board.hosted
                , hostedOrder =
                    if Dict.member key board.hosted then
                        board.hostedOrder

                    else
                        board.hostedOrder ++ [ live.widget ]
            }

        PersonInvited _ ->
            board

        DevicePaired _ ->
            board

        DeviceAsked _ ->
            board

        DeviceDeclined _ ->
            board

        DeviceRevoked _ ->
            board

        PushSubscribed _ ->
            board

        PushUnsubscribed _ ->
            board

        CommentAdded _ ->
            board

        ThreadResolved _ ->
            board

        ScheduleCreated _ ->
            board

        SchedulePaused _ ->
            board

        ScheduleResumed _ ->
            board

        ScheduleDeleted _ ->
            board

        ScheduleFired _ ->
            board

        QuestionAsked _ ->
            board

        QuestionStep _ ->
            board

        QuestionTouched _ ->
            board

        QuestionActed _ ->
            board

        QuestionMessage _ ->
            board

        QuestionAnswered _ ->
            board

        QuestionFailed _ ->
            board

        ViewerSet _ ->
            board

        LayoutCommitted _ ->
            board

        ArrangementCommitted _ ->
            board

        PackInstalled installed ->
            { board | packs = Dict.insert (widgetIdToString installed.widget) installed.pack board.packs }

        _ ->
            board


unknown : Board -> WidgetId -> Hosted
unknown board id =
    { id = id
    , title = widgetIdToString id
    , source = ""
    , shown = Building
    , painted = Nothing
    , shape = CardShape
    , parts = []
    , offline = []
    , standing = Here
    , since = 0
    , late = OnTime
    , calling = Nothing
    , asking =
        List.filterMap
            (\consent ->
                case ( consent.call, consent.asker == ForWidget id && consent.resolution == Open ) of
                    ( Protocol.MicrophoneCall _, _ ) ->
                        Nothing

                    ( _, True ) ->
                        Just (askingOf consent)

                    ( _, False ) ->
                        Nothing
            )
            (Dict.values board.consents)
    }


askingOf : Consent -> Asking
askingOf consent =
    { consent = consent.id
    , said =
        Maybe.withDefault
            ((case consent.asker of
                ForWidget widget ->
                    "Widget " ++ widgetIdToString widget

                _ ->
                    "TeaIDE"
             )
                ++ (case consent.call of
                        Protocol.IntegrationCall call ->
                            " wants to call " ++ call.integration ++ "." ++ call.tool

                        Protocol.CommandCall call ->
                            " wants to run " ++ call.title

                        _ ->
                            " asks for your OK"
                   )
            )
            consent.said
    , control = consent.control
    , since = consent.since
    }


displayed : List Frame -> Board -> Board
displayed frames board =
    List.foldl
        (\frame known ->
            let
                key =
                    widgetIdToString frame.surface

                previous =
                    Maybe.withDefault (unknown known frame.surface) (Dict.get key known.hosted)
            in
            { known
                | hosted = Dict.insert key { previous | painted = Just { version = frame.version, tree = frame.tree }, calling = Nothing } known.hosted
                , hostedOrder =
                    if Dict.member key known.hosted then
                        known.hostedOrder

                    else
                        known.hostedOrder ++ [ frame.surface ]
            }
        )
        board
        frames


widgets : Board -> List Hosted
widgets board =
    List.filterMap
        (\id ->
            if Dict.member (widgetIdToString id) board.packs then
                Nothing

            else
                Maybe.andThen
                    (\hosted ->
                        case hosted.standing of
                            Dropped ->
                                Nothing

                            _ ->
                                Just hosted
                    )
                    (Dict.get (widgetIdToString id) board.hosted)
        )
        board.hostedOrder


agentsOf : Goal -> Board -> List Agent
agentsOf goal board =
    List.filterMap (\id -> Dict.get (agentIdToString id) board.agents) goal.agents


queue : Board -> List Pending
queue board =
    let
        fromGitHub pending =
            case pending of
                External _ ->
                    True

                _ ->
                    False

        waiting =
            List.filterMap
                (\pending ->
                    case pending of
                        Question decision ->
                            Dict.get (decisionIdToString decision.id) board.decisions
                                |> Maybe.andThen (\current -> openOnly current.resolution (Question current))

                        Review diff ->
                            Dict.get (diffIdToString diff.id) board.diffs
                                |> Maybe.andThen (\current -> openOnly current.resolution (Review current))

                        Permission consent ->
                            Dict.get (consentIdToString consent.id) board.consents
                                |> Maybe.andThen (\current -> openOnly current.resolution (Permission current))

                        Clash conflict ->
                            Dict.get (diffIdToString conflict.diff) board.conflicts
                                |> Maybe.andThen (\current -> openOnly current.resolution (Clash current))

                        Proposed proposal ->
                            Dict.get (proposalIdToString proposal.id) board.proposals
                                |> Maybe.andThen (\current -> openOnly current.resolution (Proposed current))

                        Requested access ->
                            Dict.get (accessIdToString access.id) board.accesses
                                |> Maybe.andThen (\current -> openOnly current.resolution (Requested current))

                        External pull ->
                            Dict.get (pullIdToString pull.snapshot.pull) board.pulls
                                |> Maybe.andThen (\current -> openOnly current.resolution (External current))
                )
                board.order
    in
    List.filter (not << fromGitHub) waiting ++ List.filter fromGitHub waiting


{-| What the Diff canvas lists under Waiting for your review, in the queue's order: an agent's change, a merge conflict that accepting one ran into, or a pull request from GitHub.
-}
type Reviewing
    = Change Diff
    | Clashed Conflict
    | Pulled Pull


reviewing : Board -> List Reviewing
reviewing board =
    List.filterMap
        (\pending ->
            case pending of
                Review diff ->
                    Just (Change diff)

                Clash conflict ->
                    Just (Clashed conflict)

                External pull ->
                    Just (Pulled pull)

                Question _ ->
                    Nothing

                Permission _ ->
                    Nothing

                Proposed _ ->
                    Nothing

                Requested _ ->
                    Nothing
        )
        (queue board)


standing : Pull -> Pull
standing pull =
    let
        verdicts =
            List.filterMap
                (\ruled ->
                    if ruled.revision /= pull.snapshot.revision then
                        Nothing

                    else
                        case ruled.ruling of
                            ApprovePull ->
                                Just Accepted

                            AskChanges asked ->
                                Just (Returned asked.note)

                            CommentPull _ ->
                                Nothing
                )
                pull.rulings
    in
    { pull
        | resolution =
            case ( pull.ending, pull.review, List.head (List.reverse verdicts) ) of
                ( Just _, _, _ ) ->
                    Withdrawn

                ( Nothing, Just (StandingWaiting _), _ ) ->
                    Open

                ( Nothing, Just (StandingApproved _), _ ) ->
                    Accepted

                ( Nothing, Just (StandingChanges _), Just verdict ) ->
                    verdict

                ( Nothing, Just (StandingChanges _), Nothing ) ->
                    Returned ""

                ( Nothing, Nothing, Just verdict ) ->
                    verdict

                ( Nothing, Nothing, Nothing ) ->
                    Open
    }


{-| The key of a ruled item: its kind and id, and a pull request's revision.
-}
reviewKey : ReviewItem -> String
reviewKey item =
    case item of
        ItemDiff it ->
            "diff:" ++ diffIdToString it.diff

        ItemLayer it ->
            "layer:" ++ proposalIdToString it.proposal

        ItemAccess it ->
            "access:" ++ accessIdToString it.access

        ItemPull it ->
            "pull:" ++ pullIdToString it.pull ++ "@" ++ it.revision


{-| What the shared queue holds about an item, when anyone ruled on it.
-}
review : Board -> ReviewItem -> Maybe Reviewed
review board item =
    Dict.get (reviewKey item) board.reviews


openOnly : Resolution -> Pending -> Maybe Pending
openOnly resolution pending =
    case resolution of
        Open ->
            Just pending

        _ ->
            Nothing


pendingFor : AgentId -> Board -> List Pending
pendingFor id board =
    List.filter
        (\pending ->
            case pending of
                Question decision ->
                    agentIdToString decision.agent == agentIdToString id

                Review diff ->
                    case diff.author of
                        ByAgent agent ->
                            agentIdToString agent == agentIdToString id

                        ByPerson ->
                            False

                        ByWidget _ ->
                            False

                        ByQuestion _ ->
                            False

                Permission consent ->
                    case consent.asker of
                        ForAgent agent ->
                            agentIdToString agent == agentIdToString id

                        ForWidget _ ->
                            False

                        ForReview _ ->
                            False

                        ForTeaide ->
                            False

                Clash conflict ->
                    Maybe.map agentIdToString conflict.author == Just (agentIdToString id)

                Proposed _ ->
                    False

                Requested _ ->
                    False

                External _ ->
                    False
        )
        (queue board)


{-| The short title of a task given only its brief (an agent spawned before tasks had titles): the label before its first colon when that is short, else its first clause cut on a word boundary.
-}
titleOf : String -> String
titleOf brief =
    let
        line =
            List.foldl
                (\prefix text ->
                    if String.startsWith prefix text then
                        String.trim (String.dropLeft (String.length prefix) text)

                    else
                        text
                )
                (Maybe.withDefault "" (List.head (List.filter (not << String.isEmpty) (List.map String.trim (String.lines brief)))))
                [ "- ", "* ", "### ", "## ", "# " ]

        ticks text =
            List.length (String.indexes "`" text)

        balanced text =
            if modBy 2 (ticks text) == 0 then
                text

            else
                String.trim (String.left (Maybe.withDefault (String.length text) (List.head (List.reverse (String.indexes "`" text)))) text)

        label =
            case String.indexes ":" line of
                at :: _ ->
                    let
                        before =
                            String.trim (String.left at line)
                    in
                    if not (String.isEmpty before) && String.length before <= 40 && List.length (String.words before) <= 6 && modBy 2 (ticks before) == 0 then
                        Just before

                    else
                        Nothing

                [] ->
                    Nothing

        clause =
            List.foldl
                (\separator text ->
                    case List.filter (\at -> at >= 2 && modBy 2 (ticks (String.left at text)) == 0) (String.indexes separator text) of
                        at :: _ ->
                            String.left at text

                        [] ->
                            text
                )
                line
                [ ". ", "; ", " — ", " – ", " (" ]

        fitted =
            if String.length clause <= 40 then
                clause

            else
                let
                    kept =
                        List.foldl
                            (\word ( words, size, open ) ->
                                if open && (List.isEmpty words || size + 1 + String.length word <= 40) then
                                    ( words ++ [ word ], size + 1 + String.length word, True )

                                else
                                    ( words, size, False )
                            )
                            ( [], -1, True )
                            (String.words clause)
                            |> (\( words, _, _ ) -> String.join " " words)

                    trimmed =
                        List.foldl
                            (\suffix text ->
                                if String.endsWith suffix text then
                                    String.dropRight (String.length suffix) text

                                else
                                    text
                            )
                            (balanced kept)
                            [ ",", ":", ";", "." ]
                in
                trimmed ++ "…"
    in
    Maybe.withDefault (balanced fitted) label
