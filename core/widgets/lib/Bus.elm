module Bus exposing
    ( Agent
    , Answer
    , Budget
    , Built(..)
    , Shape(..)
    , Decision
    , Goal
    , Hosted
    , Source
    , Staged
    , StagedFile
    , State(..)
    , Trail
    , Verdict(..)
    , Waiting(..)
    , agents
    , budget
    , decisions
    , goals
    , on
    , staged
    , trails
    , widgets
    )

{-| What a widget can read. Rows are denormalized: an agent already carries its goal and its state.
Subscribe with `Bus.on Bus.agents GotAgents`; the message comes again every time the source changes.
-}

import Json.Decode as Decode
import Live


type State
    = Running
    | Queued
    | Done
    | NeedsYou
    | Failed
    | Stopped


{-| An agent; `parent` is the agent that planned it, "" for a goal's planner.
-}
type alias Agent =
    { id : String, task : String, goal : String, parent : String, state : State, step : Int, doing : String, tokens : Int }


type Waiting
    = Question
    | Review
    | Consent
    | Conflict


{-| What waits for the person; a question carries its options.
-}
type alias Decision =
    { id : String, agent : String, title : String, waiting : Waiting, options : List String }


{-| A goal; `budget` and `branch` are known once agents run it, `ended` is "" while it runs.
-}
type alias Goal =
    { id : String, text : String, agents : Int, done : Int, failed : Int, tokens : Int, budget : Int, branch : String, ended : String }


{-| What one agent did: its steps in order, its summary when it finished, the rules it was given, the files it changed, and the person's answers to its questions.
-}
type alias Trail =
    { agent : String, steps : List String, summary : String, rules : List String, changed : List String, answers : List Answer }


type alias Answer =
    { question : String, choice : String }


{-| What became of a staged diff.
-}
type Verdict
    = Pending
    | Accepted
    | Returned String
    | Merged
    | Conflicted


{-| A diff an agent staged: its claim, its files with the lines added and removed, and what became of it.
-}
type alias Staged =
    { id : String, agent : String, claim : String, files : List StagedFile, verdict : Verdict }


type alias StagedFile =
    { path : String, added : Int, removed : Int }


{-| Whether a widget builds.
-}
type Built
    = Healthy
    | Building
    | Broken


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


on : Source a -> (a -> msg) -> Sub msg
on (Source name decoder empty) toMsg =
    Live.listen name (\value -> toMsg (Result.withDefault empty (Decode.decodeValue decoder value)))


agents : Source (List Agent)
agents =
    Source "agents"
        (Decode.list
            (Decode.map8 Agent
                (Decode.field "id" Decode.string)
                (Decode.field "task" Decode.string)
                (Decode.field "goal" Decode.string)
                (Decode.oneOf [ Decode.field "parent" Decode.string, Decode.succeed "" ])
                (Decode.field "state" state)
                (Decode.field "step" Decode.int)
                (Decode.field "doing" Decode.string)
                (Decode.field "tokens" Decode.int)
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
            (Decode.map8 (\id text count done failed tokens budget ( branch, ended ) -> { id = id, text = text, agents = count, done = done, failed = failed, tokens = tokens, budget = budget, branch = branch, ended = ended })
                (Decode.field "id" Decode.string)
                (Decode.field "text" Decode.string)
                (Decode.field "agents" Decode.int)
                (Decode.field "done" Decode.int)
                (Decode.field "failed" Decode.int)
                (Decode.field "tokens" Decode.int)
                (Decode.oneOf [ Decode.field "budget" Decode.int, Decode.succeed 0 ])
                (Decode.map2 Tuple.pair
                    (Decode.oneOf [ Decode.field "branch" Decode.string, Decode.succeed "" ])
                    (Decode.oneOf [ Decode.field "ended" Decode.string, Decode.succeed "" ])
                )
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
            (Decode.map6 Trail
                (Decode.field "agent" Decode.string)
                (Decode.field "steps" (Decode.list Decode.string))
                (Decode.field "summary" Decode.string)
                (Decode.field "rules" (Decode.list Decode.string))
                (Decode.field "changed" (Decode.list Decode.string))
                (Decode.field "answers" (Decode.list (Decode.map2 Answer (Decode.field "question" Decode.string) (Decode.field "choice" Decode.string))))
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
        (Decode.list
            (Decode.map3 Hosted
                (Decode.field "name" Decode.string)
                (Decode.map
                    (\tag ->
                        case tag of
                            "live" ->
                                Healthy

                            "failed" ->
                                Broken

                            _ ->
                                Building
                    )
                    (Decode.field "built" Decode.string)
                )
                (Decode.map (\root -> if root == "screen" then Screen else Card) (Decode.field "shape" Decode.string))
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

                    _ ->
                        Decode.fail tag
            )
