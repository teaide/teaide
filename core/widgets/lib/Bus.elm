module Bus exposing
    ( Agent
    , Answer
    , Branch
    , Budget
    , Built(..)
    , Shape(..)
    , Decision
    , Fault
    , Next(..)
    , Goal
    , Measure
    , Hosted
    , Pull
    , Note
    , Session
    , Turn
    , Source
    , Staged
    , StagedFile
    , State(..)
    , Trail
    , Thought
    , Thinking
    , Counted(..)
    , Verdict(..)
    , Waiting(..)
    , Present
    , Member
    , Evidence
    , Person
    , Approval(..)
    , Standing(..)
    , Writer
    , Hunk
    , Comment
    , Wheel
    , Interjection
    , Entry(..)
    , wheel
    , agents
    , people
    , members
    , evidence
    , branches
    , budget
    , decisions
    , goals
    , on
    , pulls
    , sessions
    , staged
    , trails
    , thinking
    , widgets
    )

{-| What a widget can read. Rows are denormalized: an agent already carries its goal and its state.
Subscribe with `Bus.on Bus.agents GotAgents`; the message comes again every time the source changes.
-}

import Json.Decode as Decode
import Live


{-| Where an agent stands; `NotResponding` carries why the watchdog holds it to hang.
-}
type State
    = Running
    | Queued
    | Done
    | NeedsYou
    | Failed
    | Stopped
    | NotResponding String


{-| How an agent's tokens were counted: as the provider reported them, or some of them estimated from the length of the text (a provider that reports no usage).
-}
type Counted
    = Reported
    | Estimated


{-| An agent; `counted` says whether its `tokens` are reported or partly estimated; `title` is a few words for its row, `task` its whole brief in Markdown, `parent` the agent that planned it or that it goes on from ("" for a goal's planner or a goal's only agent), `since` when it last started something (seconds of the core's clock, for `Widget.since`), `turns` its model turns, `reading` the files it read last, `turn` the turn of its goal's session it works in (0 for the goal itself, then each follow-up).
-}
type alias Agent =
    { id : String, title : String, task : String, goal : String, parent : String, state : State, step : Int, doing : String, tokens : Int, counted : Counted, since : Float, turns : Int, reading : List String, turn : Int, fault : Maybe Fault }


{-| What failed an agent, in plain words, and the step that can mend it.
-}
type alias Fault =
    { said : String, next : Next }


{-| The step to take after a failure: run it again, set up a model, or read the log.
-}
type Next
    = Retry
    | SetUpModel
    | OpenLog


{-| One turn of a goal's session: 0 is the goal's own words, then each follow-up; `voice` is "person" for the person's words, "handoff" for a hand-off they asked for; `at` when (seconds of the core's clock).
-}
type alias Turn =
    { number : Int, text : String, voice : String, at : Float }


{-| A line of what a session did besides the person's words (a raised budget), after the turn numbered `after`.
-}
type alias Note =
    { after : Int, text : String, at : Float }


{-| A session to go on with, a goal or an Ask thread: `kind` is "goal" or "thread", `standing` running, needs-you, done, failed or stopped, `turns` a goal's turns.
-}
type alias Session =
    { kind : String, id : String, title : String, standing : String, turns : Int, pinned : Bool, since : Float }


type Waiting
    = Question
    | Review
    | Consent
    | Conflict


{-| What waits for the person; a question carries its options.
-}
type alias Decision =
    { id : String, agent : String, title : String, waiting : Waiting, options : List String }


{-| A goal; `budget` and `branch` are known once agents run it, `ended` is "" while it runs (else done, stopped, over-budget, no-work, no-toolchain or failed), `target` is "workspace" for the person's TeaIDE, "project" for its code, "" until known; `turns` its session's turns, oldest first; `made` the widget its maker made last, or ""; `why` in Markdown why it could not start and how to fix that, or ""; `over` the tokens its last turn went past the budget when that stopped it, else 0; `measured` what its runs took, once one ended.
-}
type alias Goal =
    { id : String, text : String, agents : Int, done : Int, failed : Int, tokens : Int, budget : Int, branch : String, ended : String, target : String, turns : List Turn, made : String, notes : List Note, why : String, over : Int, measured : Maybe Measure }


{-| What a goal's runs took together: model turns, fresh input tokens, cached input tokens, output tokens, and seconds.
-}
type alias Measure =
    { turns : Int, input : Int, cached : Int, output : Int, seconds : Float }


{-| What one agent did: its steps in order, its summary when it finished, the rules it was given, the files it changed, the person's answers to its questions, and the thinking of each of its model turns, oldest first.
-}
type alias Trail =
    { agent : String, steps : List String, summary : String, rules : List String, changed : List String, answers : List Answer, thoughts : List Thought }


{-| One finished model turn: the thinking the model showed ("" when it showed none) and how long the turn took, in seconds.
-}
type alias Thought =
    { thinking : String, seconds : Float }


{-| A model turn an agent is in the middle of, as it streams: the thinking and the text so far (the newest end of long text), and when it began (seconds of the core's clock).
-}
type alias Thinking =
    { agent : String, thinking : String, said : String, since : Float }


type alias Answer =
    { question : String, choice : String }


{-| What became of a staged diff.
-}
type Verdict
    = Pending
    | Accepted
    | Returned String
    | Rejected
    | Merged
    | Conflicted


{-| A diff an agent staged: its claim, its files with the lines added and removed, and what became of it.
-}
type alias Staged =
    { id : String, agent : String, claim : String, files : List StagedFile, verdict : Verdict }


type alias StagedFile =
    { path : String, added : Int, removed : Int }


{-| A pull request from GitHub in the review queue: who wrote it (`vendor` is claude_code, codex, cursor, copilot, devin, other_bot or human; `agent` its name), the signal that told, who asked and the task when it says, where it stands (waiting, approved, changes_requested, merged or closed), its lines and failed checks.
-}
type alias Pull =
    { pull : String
    , number : Int
    , title : String
    , vendor : String
    , agent : String
    , signal : String
    , askedBy : String
    , task : String
    , standing : String
    , additions : Int
    , deletions : Int
    , failed : Int
    }


{-| Whether a widget builds: it runs, it is building, it waits for the integration with this title to connect, it did not build, its file is no longer at this path, or another config folder made it at this path.
-}
type Built
    = Healthy
    | Building
    | Waiting String
    | Broken
    | Gone String
    | Elsewhere String


{-| Whether a widget's root is a whole screen or a card.
-}
type Shape
    = Screen
    | Card


{-| A widget of the project: its name, whether it builds, and whether its root is a screen.
-}
type alias Hosted =
    { name : String, built : Built, shape : Shape }


type alias Budget =
    { tokens : Int, running : Int, waiting : Int }


type Source a
    = Source String (Decode.Decoder a) a


{-| Someone in the session now, as their own client says: their id, name, colour (a Carbon tag colour's name), their role as the roster has it ("guest", "member", "builder" or "approver"; "guest" when the roster does not list them) and their handle there ("" when it does not), and where they are (`screen`, `file`, the review `item` they look at, and `doing`: "looking" or "answering"; each "" when unsaid).
-}
type alias Present =
    { person : String, name : String, colour : String, role : String, handle : String, screen : String, file : String, item : String, doing : String }


{-| A person of the roster, the owner first, here or not: their handle, name, role ("guest", "member", "builder" or "approver") and what the role lets them do ("view", "comment", "ask", "start_goal", "steer", "rule", "answer_consent", "invite").
-}
type alias Member =
    { handle : String, name : String, role : String, rights : List String }


{-| What the journal proves about a change an agent staged: who asked for it and when (`asked`, seconds of the core's clock), which agent wrote it with which model, who approved it, where it stands, its hunks, and what people said on its files. A row the journal cannot prove is absent.
-}
type alias Evidence =
    { change : String, goal : String, claim : String, asker : Maybe Person, asked : Float, writer : Writer, approvals : List Approval, standing : Standing, hunks : List Hunk, comments : List Comment }


type alias Person =
    { handle : String, name : String }


{-| An approval, marked not the author only when the journal proves the approver is not the one who asked.
-}
type Approval
    = NotTheAuthor Person
    | ApprovedBy Person


{-| Where a change stands; `Landed` carries the commit that took it in, which a revert takes back.
-}
type Standing
    = Draft
    | Signed
    | SentBack
    | Landed String


type alias Writer =
    { agent : String, title : String, model : Maybe String }


type alias Hunk =
    { file : String, before : String, after : String }


{-| A comment on a file of the change: its id, where, its author's id and name, what they said and when, and the follow-up of the change's goal it became once made an instruction after the goal ended.
-}
type alias Comment =
    { id : String, path : String, quote : String, person : String, author : String, text : String, at : Float, followed : Maybe Int }


{-| A running goal's shared wheel: who holds it (the asker until someone takes it), and the words people said to its agents while they work, in the order said.
-}
type alias Wheel =
    { goal : String, holder : Maybe Person, interjections : List Interjection }


{-| Words someone said to a running goal: who said them, when, the comment they came from if one did, the agent they were meant for, and how far they got.
-}
type alias Interjection =
    { id : String, by : Person, text : String, at : Float, comment : Maybe String, agent : Maybe String, entry : Entry }


{-| How far an interjection got: waiting in the queue for the person at the wheel, let in, or written to this agent's channel.
-}
type Entry
    = Held
    | Entered
    | Reached String


on : Source a -> (a -> msg) -> Sub msg
on (Source name decoder empty) toMsg =
    Live.listen name (\value -> toMsg (Result.withDefault empty (Decode.decodeValue decoder value)))


agents : Source (List Agent)
agents =
    Source "agents"
        (Decode.list
            (Decode.map8 (\id ( title, task ) goal parent state step doing ( ( tokens, counted ), since, ( turns, reading, ( turn, fault ) ) ) -> { id = id, title = title, task = task, goal = goal, parent = parent, state = state, step = step, doing = doing, tokens = tokens, counted = counted, since = since, turns = turns, reading = reading, turn = turn, fault = fault })
                (Decode.field "id" Decode.string)
                (Decode.field "task" Decode.string
                    |> Decode.andThen (\task -> Decode.map (\title -> ( title, task )) (Decode.oneOf [ Decode.field "title" Decode.string, Decode.succeed task ]))
                )
                (Decode.field "goal" Decode.string)
                (Decode.oneOf [ Decode.field "parent" Decode.string, Decode.succeed "" ])
                (Decode.map2
                    (\found quiet ->
                        case found of
                            NotResponding _ ->
                                NotResponding quiet

                            _ ->
                                found
                    )
                    (Decode.field "state" state)
                    (Decode.oneOf [ Decode.field "quiet" Decode.string, Decode.succeed "" ])
                )
                (Decode.field "step" Decode.int)
                (Decode.field "doing" Decode.string)
                (Decode.map3 (\tokens since turned -> ( tokens, since, turned ))
                    (Decode.map2 Tuple.pair
                        (Decode.field "tokens" Decode.int)
                        (Decode.oneOf
                            [ Decode.field "counted" Decode.string
                                |> Decode.map
                                    (\counted ->
                                        if counted == "estimated" then
                                            Estimated

                                        else
                                            Reported
                                    )
                            , Decode.succeed Reported
                            ]
                        )
                    )
                    (Decode.oneOf [ Decode.field "since" Decode.float, Decode.succeed 0 ])
                    (Decode.map3 (\turns reading turn -> ( turns, reading, turn ))
                        (Decode.oneOf [ Decode.field "turns" Decode.int, Decode.succeed 0 ])
                        (Decode.oneOf [ Decode.field "reading" (Decode.list Decode.string), Decode.succeed [] ])
                        (Decode.map2 Tuple.pair
                            (Decode.oneOf [ Decode.field "turn" Decode.int, Decode.succeed 0 ])
                            (Decode.oneOf
                                [ Decode.field "fault"
                                    (Decode.map2 (\said next -> Just { said = said, next = next })
                                        (Decode.field "said" Decode.string)
                                        (Decode.field "next" Decode.string
                                            |> Decode.andThen
                                                (\next ->
                                                    case next of
                                                        "retry" ->
                                                            Decode.succeed Retry

                                                        "set-up-model" ->
                                                            Decode.succeed SetUpModel

                                                        "open-log" ->
                                                            Decode.succeed OpenLog

                                                        _ ->
                                                            Decode.fail next
                                                )
                                        )
                                    )
                                , Decode.succeed Nothing
                                ]
                            )
                        )
                    )
                )
            )
        )
        []


decisions : Source (List Decision)
decisions =
    Source "decisions"
        (Decode.list
            (Decode.map5 Decision
                (Decode.field "id" Decode.string)
                (Decode.field "agent" Decode.string)
                (Decode.field "title" Decode.string)
                (Decode.field "waiting"
                    (Decode.string
                        |> Decode.andThen
                            (\tag ->
                                case tag of
                                    "question" ->
                                        Decode.succeed Question

                                    "review" ->
                                        Decode.succeed Review

                                    "consent" ->
                                        Decode.succeed Consent

                                    "conflict" ->
                                        Decode.succeed Conflict

                                    _ ->
                                        Decode.fail tag
                            )
                    )
                )
                (Decode.oneOf [ Decode.field "options" (Decode.list Decode.string), Decode.succeed [] ])
            )
        )
        []


goals : Source (List Goal)
goals =
    Source "goals"
        (Decode.list
            (Decode.map8 (\id text count done failed tokens budget ( ( branch, ended, target ), ( turns, made, ( notes, ( why, over ), measured ) ) ) -> { id = id, text = text, agents = count, done = done, failed = failed, tokens = tokens, budget = budget, branch = branch, ended = ended, target = target, turns = turns, made = made, notes = notes, why = why, over = over, measured = measured })
                (Decode.field "id" Decode.string)
                (Decode.field "text" Decode.string)
                (Decode.field "agents" Decode.int)
                (Decode.field "done" Decode.int)
                (Decode.field "failed" Decode.int)
                (Decode.field "tokens" Decode.int)
                (Decode.oneOf [ Decode.field "budget" Decode.int, Decode.succeed 0 ])
                (Decode.map2 Tuple.pair
                    (Decode.map3 (\branch ended target -> ( branch, ended, target ))
                        (Decode.oneOf [ Decode.field "branch" Decode.string, Decode.succeed "" ])
                        (Decode.oneOf [ Decode.field "ended" Decode.string, Decode.succeed "" ])
                        (Decode.oneOf [ Decode.field "target" Decode.string, Decode.succeed "" ])
                    )
                    (Decode.map3 (\turns made notes -> ( turns, made, notes ))
                        (Decode.oneOf
                            [ Decode.field "turns"
                                (Decode.list
                                    (Decode.map4 Turn
                                        (Decode.field "number" Decode.int)
                                        (Decode.field "text" Decode.string)
                                        (Decode.oneOf [ Decode.field "voice" Decode.string, Decode.succeed "person" ])
                                        (Decode.oneOf [ Decode.field "at" Decode.float, Decode.succeed 0 ])
                                    )
                                )
                            , Decode.succeed []
                            ]
                        )
                        (Decode.oneOf [ Decode.field "made" Decode.string, Decode.succeed "" ])
                        (Decode.map3 (\notes why measured -> ( notes, why, measured ))
                            (Decode.oneOf [ Decode.field "notes" (Decode.list (Decode.map3 Note (Decode.field "after" Decode.int) (Decode.field "text" Decode.string) (Decode.field "at" Decode.float))), Decode.succeed [] ])
                            (Decode.map2 Tuple.pair
                                (Decode.oneOf [ Decode.field "why" Decode.string, Decode.succeed "" ])
                                (Decode.oneOf [ Decode.field "over" Decode.int, Decode.succeed 0 ])
                            )
                            (Decode.oneOf
                                [ Decode.field "measured"
                                    (Decode.nullable
                                        (Decode.map5 Measure
                                            (Decode.field "turns" Decode.int)
                                            (Decode.field "input" Decode.int)
                                            (Decode.field "cached" Decode.int)
                                            (Decode.field "output" Decode.int)
                                            (Decode.field "seconds" Decode.float)
                                        )
                                    )
                                , Decode.succeed Nothing
                                ]
                            )
                        )
                    )
                )
            )
        )
        []


sessions : Source (List Session)
sessions =
    Source "sessions"
        (Decode.list
            (Decode.map7 Session
                (Decode.field "kind" Decode.string)
                (Decode.field "id" Decode.string)
                (Decode.field "title" Decode.string)
                (Decode.field "standing" Decode.string)
                (Decode.oneOf [ Decode.field "turns" Decode.int, Decode.succeed 0 ])
                (Decode.oneOf [ Decode.field "pinned" Decode.bool, Decode.succeed False ])
                (Decode.oneOf [ Decode.field "since" Decode.float, Decode.succeed 0 ])
            )
        )
        []


budget : Source Budget
budget =
    Source "budget"
        (Decode.map3 Budget
            (Decode.field "tokens" Decode.int)
            (Decode.field "running" Decode.int)
            (Decode.field "waiting" Decode.int)
        )
        { tokens = 0, running = 0, waiting = 0 }


trails : Source (List Trail)
trails =
    Source "trails"
        (Decode.list
            (Decode.map7 Trail
                (Decode.field "agent" Decode.string)
                (Decode.field "steps" (Decode.list Decode.string))
                (Decode.field "summary" Decode.string)
                (Decode.field "rules" (Decode.list Decode.string))
                (Decode.field "changed" (Decode.list Decode.string))
                (Decode.field "answers" (Decode.list (Decode.map2 Answer (Decode.field "question" Decode.string) (Decode.field "choice" Decode.string))))
                (Decode.oneOf [ Decode.field "thoughts" (Decode.list (Decode.map2 Thought (Decode.field "thinking" Decode.string) (Decode.field "seconds" Decode.float))), Decode.succeed [] ])
            )
        )
        []


{-| The model turns agents are in the middle of, streaming; a turn leaves it when it is over and its thinking moves to the agent's trail.
-}
thinking : Source (List Thinking)
thinking =
    Source "thinking"
        (Decode.list
            (Decode.map4 Thinking
                (Decode.field "agent" Decode.string)
                (Decode.field "thinking" Decode.string)
                (Decode.field "said" Decode.string)
                (Decode.field "since" Decode.float)
            )
        )
        []


pulls : Source (List Pull)
pulls =
    let
        text key =
            Decode.map (Maybe.withDefault "") (Decode.field key (Decode.nullable Decode.string))
    in
    Source "pulls"
        (Decode.list
            (Decode.map2 (\head tail -> head tail)
                (Decode.map8
                    (\pull number title vendor agent signal askedBy task ( standing, additions, deletions ) failed ->
                        { pull = pull, number = number, title = title, vendor = vendor, agent = agent, signal = signal, askedBy = askedBy, task = task, standing = standing, additions = additions, deletions = deletions, failed = failed }
                    )
                    (Decode.field "pull" Decode.string)
                    (Decode.field "number" Decode.int)
                    (Decode.field "title" Decode.string)
                    (Decode.field "vendor" Decode.string)
                    (Decode.field "agent" Decode.string)
                    (Decode.field "signal" Decode.string)
                    (text "asked_by")
                    (text "task")
                    |> Decode.andThen
                        (\partial ->
                            Decode.map3 (\standing additions deletions -> partial ( standing, additions, deletions ))
                                (Decode.field "standing" Decode.string)
                                (Decode.field "additions" Decode.int)
                                (Decode.field "deletions" Decode.int)
                        )
                )
                (Decode.at [ "checks", "failed" ] Decode.int)
            )
        )
        []


staged : Source (List Staged)
staged =
    Source "staged"
        (Decode.list
            (Decode.map5 Staged
                (Decode.field "id" Decode.string)
                (Decode.field "agent" Decode.string)
                (Decode.field "claim" Decode.string)
                (Decode.field "files" (Decode.list (Decode.map3 StagedFile (Decode.field "path" Decode.string) (Decode.field "added" Decode.int) (Decode.field "removed" Decode.int))))
                (Decode.map2
                    (\tag note ->
                        case tag of
                            "accepted" ->
                                Accepted

                            "returned" ->
                                Returned note

                            "rejected" ->
                                Rejected

                            "merged" ->
                                Merged

                            "conflicted" ->
                                Conflicted

                            _ ->
                                Pending
                    )
                    (Decode.field "verdict" Decode.string)
                    (Decode.field "note" Decode.string)
                )
            )
        )
        []


widgets : Source (List Hosted)
widgets =
    Source "widgets"
        (Decode.map (List.filterMap identity)
            (Decode.list
                (Decode.field "built" Decode.string
                    |> Decode.andThen
                        (\tag ->
                            let
                                text key =
                                    Decode.oneOf [ Decode.field key Decode.string, Decode.succeed "" ]

                                hosted built =
                                    Decode.map Just
                                        (Decode.map3 Hosted
                                            (Decode.field "name" Decode.string)
                                            built
                                            (Decode.map (\root -> if root == "screen" then Screen else Card) (Decode.field "shape" Decode.string))
                                        )
                            in
                            case tag of
                                "dropped" ->
                                    Decode.succeed Nothing

                                "live" ->
                                    hosted (Decode.succeed Healthy)

                                "failed" ->
                                    hosted (Decode.succeed Broken)

                                "waiting" ->
                                    hosted (Decode.map Waiting (text "integration"))

                                "gone" ->
                                    hosted (Decode.map Gone (text "path"))

                                "elsewhere" ->
                                    hosted (Decode.map Elsewhere (text "path"))

                                _ ->
                                    hosted (Decode.succeed Building)
                        )
                )
            )
        )
        []


{-| What one of the agents' branches is: the goal it belongs to and the goal's words, and for an agent's own branch the agent, its title and its worktree (the goal's branch has "" for the agent).
-}
type alias Branch =
    { branch : String, goal : String, title : String, agent : String, agentTitle : String, worktree : String }


branches : Source (List Branch)
branches =
    Source "branches"
        (Decode.list
            (Decode.map6 Branch
                (Decode.field "branch" Decode.string)
                (Decode.field "goal" Decode.string)
                (Decode.field "title" Decode.string)
                (Decode.field "agent" Decode.string)
                (Decode.field "agentTitle" Decode.string)
                (Decode.field "worktree" Decode.string)
            )
        )
        []


state : Decode.Decoder State
state =
    Decode.string
        |> Decode.andThen
            (\tag ->
                case tag of
                    "running" ->
                        Decode.succeed Running

                    "queued" ->
                        Decode.succeed Queued

                    "done" ->
                        Decode.succeed Done

                    "needs-you" ->
                        Decode.succeed NeedsYou

                    "failed" ->
                        Decode.succeed Failed

                    "stopped" ->
                        Decode.succeed Stopped

                    "unresponsive" ->
                        Decode.succeed (NotResponding "")

                    _ ->
                        Decode.fail tag
            )


people : Source (List Present)
people =
    let
        said key =
            Decode.oneOf [ Decode.at [ "here", key ] Decode.string, Decode.succeed "" ]
    in
    Source "people"
        (Decode.list
            (Decode.map8 (\person name colour role handle screen file ( item, doing ) -> { person = person, name = name, colour = colour, role = role, handle = handle, screen = screen, file = file, item = item, doing = doing })
                (Decode.field "person" Decode.string)
                (Decode.field "name" Decode.string)
                (Decode.field "colour" Decode.string)
                (Decode.field "role" Decode.string)
                (Decode.oneOf [ Decode.field "handle" Decode.string, Decode.succeed "" ])
                (said "screen")
                (said "file")
                (Decode.map2 Tuple.pair (said "item") (said "doing"))
            )
        )
        []


members : Source (List Member)
members =
    Source "members"
        (Decode.list
            (Decode.map4 Member
                (Decode.field "handle" Decode.string)
                (Decode.field "name" Decode.string)
                (Decode.field "role" Decode.string)
                (Decode.field "rights" (Decode.list Decode.string))
            )
        )
        []


evidence : Source (List Evidence)
evidence =
    let
        person =
            Decode.map2 Person (Decode.field "handle" Decode.string) (Decode.field "name" Decode.string)
    in
    Source "evidence"
        (Decode.list
            (Decode.map8 (\change goal claim asker asked writer approvals ( standing, hunks, comments ) -> { change = change, goal = goal, claim = claim, asker = asker, asked = asked, writer = writer, approvals = approvals, standing = standing, hunks = hunks, comments = comments })
                (Decode.field "change" Decode.string)
                (Decode.field "goal" Decode.string)
                (Decode.field "claim" Decode.string)
                (Decode.field "asker" (Decode.nullable person))
                (Decode.field "asked" Decode.float)
                (Decode.field "writer" (Decode.map3 Writer (Decode.field "agent" Decode.string) (Decode.field "title" Decode.string) (Decode.field "model" (Decode.nullable Decode.string))))
                (Decode.field "approvals"
                    (Decode.list
                        (Decode.map2 (\someone independence -> independence someone)
                            (Decode.field "person" person)
                            (Decode.field "independence"
                                (Decode.string
                                    |> Decode.andThen
                                        (\tag ->
                                            case tag of
                                                "not-the-author" ->
                                                    Decode.succeed NotTheAuthor

                                                _ ->
                                                    Decode.succeed ApprovedBy
                                        )
                                )
                            )
                        )
                    )
                )
                (Decode.map3 (\standing hunks comments -> ( standing, hunks, comments ))
                    (Decode.map2
                        (\tag commit ->
                            case ( tag, commit ) of
                                ( "landed", Just hash ) ->
                                    Landed hash

                                ( "signed", _ ) ->
                                    Signed

                                ( "returned", _ ) ->
                                    SentBack

                                ( "rejected", _ ) ->
                                    SentBack

                                _ ->
                                    Draft
                        )
                        (Decode.field "standing" Decode.string)
                        (Decode.field "commit" (Decode.nullable Decode.string))
                    )
                    (Decode.field "hunks" (Decode.list (Decode.map3 Hunk (Decode.field "file" Decode.string) (Decode.field "before" Decode.string) (Decode.field "after" Decode.string))))
                    (Decode.field "comments"
                        (Decode.list
                            (Decode.map8 Comment
                                (Decode.field "comment" Decode.string)
                                (Decode.field "path" Decode.string)
                                (Decode.field "quote" Decode.string)
                                (Decode.field "person" Decode.string)
                                (Decode.field "author" Decode.string)
                                (Decode.field "text" Decode.string)
                                (Decode.field "at" Decode.float)
                                (Decode.oneOf [ Decode.field "followed" (Decode.nullable Decode.int), Decode.succeed Nothing ])
                            )
                        )
                    )
                )
            )
        )
        []


wheel : Source (List Wheel)
wheel =
    let
        person =
            Decode.map2 Person (Decode.field "person" Decode.string) (Decode.field "name" Decode.string)
    in
    Source "wheel"
        (Decode.list
            (Decode.map3 Wheel
                (Decode.field "goal" Decode.string)
                (Decode.field "holder" (Decode.nullable person))
                (Decode.field "interjections"
                    (Decode.list
                        (Decode.map7 Interjection
                            (Decode.field "interjection" Decode.string)
                            (Decode.field "by" person)
                            (Decode.field "text" Decode.string)
                            (Decode.field "at" Decode.float)
                            (Decode.field "comment" (Decode.nullable Decode.string))
                            (Decode.field "agent" (Decode.nullable Decode.string))
                            (Decode.map2
                                (\standing reached ->
                                    case ( standing, reached ) of
                                        ( "reached", Just agent ) ->
                                            Reached agent

                                        ( "waiting", _ ) ->
                                            Held

                                        _ ->
                                            Entered
                                )
                                (Decode.field "standing" Decode.string)
                                (Decode.field "reached" (Decode.nullable Decode.string))
                            )
                        )
                    )
                )
            )
        )
        []
