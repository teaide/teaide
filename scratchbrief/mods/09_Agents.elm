module Agents exposing (goals, goalsFeed, agents, agentsFeed, waiting, waitingFeed, timeline, timelineFeed, usage, usageFeed, wait, waitFeed, startGoal, ask, reply, threads, threadsFeed, thread, threadFeed, fork, rename, pin, unpin, archive, restore, share, unshare, delete, export, exportFeed, skills, skillsFeed, skill, skillFeed, skillFile, skillFileFeed, questions, questionsFeed, rules, rulesFeed, notifications, notificationsFeed, viewer, viewerFeed, notify, markRead, setMode, sessions, sessionsFeed, session, sessionFeed, send, handOff, rewind, set, undoSetting, undoArrangement, pinSession, unpinSession, stopGoal, continue, stopAgent, schedules, schedulesFeed, scheduleGoal, pauseSchedule, resumeSchedule, deleteSchedule, runSchedule)

{-| Agents (TeaIDE): the integration's calls over MCP.
-}

import Agent exposing (Task)
import Json.Decode as Decode
import Json.Encode as Encode
import Live


{-| Every goal: its text, agents, how many are done or failed, the tokens spent, its budget and whether it ended.

Only reads.
Arguments (Encode.object):
    none
-}
goals : Encode.Value -> Task String Decode.Value
goals arguments =
    Elm.Kernel.Agent.call "agents.goals" arguments


{-| Live data of goals: it arrives again whenever it changes.
-}
goalsFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
goalsFeed arguments toMsg =
    Live.listen ("mcp:agents/goals?" ++ Encode.encode 0 arguments) toMsg


{-| Every agent, or only those of one goal: its task, state, current step and tokens.

Only reads.
Arguments (Encode.object):
    goal : string (optional) - Only the agents of this goal.
-}
agents : Encode.Value -> Task String Decode.Value
agents arguments =
    Elm.Kernel.Agent.call "agents.agents" arguments


{-| Live data of agents: it arrives again whenever it changes.
-}
agentsFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
agentsFeed arguments toMsg =
    Live.listen ("mcp:agents/agents?" ++ Encode.encode 0 arguments) toMsg


{-| What waits for the person in the review queue: questions, diffs, consents and merge conflicts.

Only reads.
Arguments (Encode.object):
    none
-}
waiting : Encode.Value -> Task String Decode.Value
waiting arguments =
    Elm.Kernel.Agent.call "agents.waiting" arguments


{-| Live data of waiting: it arrives again whenever it changes.
-}
waitingFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
waitingFeed arguments toMsg =
    Live.listen ("mcp:agents/waiting?" ++ Encode.encode 0 arguments) toMsg


{-| The log of one agent or goal: steps, files touched, questions, diffs, consents, merges and how it ended.

Only reads.
Arguments (Encode.object):
    id : string - An agent id (a3) or a goal id (g1).
-}
timeline : Encode.Value -> Task String Decode.Value
timeline arguments =
    Elm.Kernel.Agent.call "agents.timeline" arguments


{-| Live data of timeline: it arrives again whenever it changes.
-}
timelineFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
timelineFeed arguments toMsg =
    Live.listen ("mcp:agents/timeline?" ++ Encode.encode 0 arguments) toMsg


{-| Tokens spent: in total and per goal, against each goal's budget, with the model that ran it.

Only reads.
Arguments (Encode.object):
    none
-}
usage : Encode.Value -> Task String Decode.Value
usage arguments =
    Elm.Kernel.Agent.call "agents.usage" arguments


{-| Live data of usage: it arrives again whenever it changes.
-}
usageFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
usageFeed arguments toMsg =
    Live.listen ("mcp:agents/usage?" ++ Encode.encode 0 arguments) toMsg


{-| Waits until a goal ends or something of it waits for the person, at most the given seconds.

Only reads.
Arguments (Encode.object):
    goal : string - A goal id, such as g12.
    seconds : integer (optional) - How long to wait, 1 to 600; 60 by default.
-}
wait : Encode.Value -> Task String Decode.Value
wait arguments =
    Elm.Kernel.Agent.call "agents.wait" arguments


{-| Live data of wait: it arrives again whenever it changes.
-}
waitFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
waitFeed arguments toMsg =
    Live.listen ("mcp:agents/wait?" ++ Encode.encode 0 arguments) toMsg


{-| Starts a goal: a planner splits it into parts and an agent per part works in its own worktree.

Changes data: a person confirms the call.
Arguments (Encode.object):
    text : string - What the agents should do.
    context : array (optional) - What to point the agents at: items such as {kind: file, path}, {kind: lines, path, first, last}, {kind: selection, path, first, last, text}, {kind: symbol, name, path, line}, {kind: terminal, terminal}, {kind: output, terminal, text}, {kind: commit, hash}, {kind: diff, path}, {kind: problem, path, line, message}, {kind: url, url}, {kind: result, integration, tool, arguments} or {kind: goal, goal}.
-}
startGoal : Encode.Value -> Task String Decode.Value
startGoal arguments =
    Elm.Kernel.Agent.call "agents.start_goal" arguments


{-| Answers a question about the project from a read-only session, as the first turn of a new thread: it reads and searches, changes nothing and starts no goal.

Changes data: a person confirms the call.
Arguments (Encode.object):
    question : string - What to find out about the project.
    context : array (optional) - What to point the agents at: items such as {kind: file, path}, {kind: lines, path, first, last}, {kind: selection, path, first, last, text}, {kind: symbol, name, path, line}, {kind: terminal, terminal}, {kind: output, terminal, text}, {kind: commit, hash}, {kind: diff, path}, {kind: problem, path, line, message}, {kind: url, url}, {kind: result, integration, tool, arguments} or {kind: goal, goal}.
-}
ask : Encode.Value -> Task String Decode.Value
ask arguments =
    Elm.Kernel.Agent.call "agents.ask" arguments


{-| Follows up in a thread: the earlier turns, newest kept, go to a new read-only session that answers.

Changes data: a person confirms the call.
Arguments (Encode.object):
    thread : string - A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN.
    text : string - The follow-up.
    context : array (optional) - What to point the agents at: items such as {kind: file, path}, {kind: lines, path, first, last}, {kind: selection, path, first, last, text}, {kind: symbol, name, path, line}, {kind: terminal, terminal}, {kind: output, terminal, text}, {kind: commit, hash}, {kind: diff, path}, {kind: problem, path, line, message}, {kind: url, url}, {kind: result, integration, tool, arguments} or {kind: goal, goal}.
-}
reply : Encode.Value -> Task String Decode.Value
reply arguments =
    Elm.Kernel.Agent.call "agents.reply" arguments


{-| Ask threads, newest first: title, who started and wrote in each, the worktree and branch each started on and the agent worktrees linked to it, turns, whether pinned, archived or shared, and every worktree with threads.

Only reads.
Arguments (Encode.object):
    query : string (optional) - Words every listed thread contains.
    state : string (optional) - Which threads: current (the default, pinned first), pinned, archived, shared or all.
    limit : integer (optional) - At most this many; 50 by default.
    worktree : string (optional) - Only threads started in or linked to this worktree, relative to the main checkout: . or .teaide/worktrees/g3-a5.
    branch : string (optional) - Only threads started on or linked to this branch, such as main or teaide/g3-a5.
-}
threads : Encode.Value -> Task String Decode.Value
threads arguments =
    Elm.Kernel.Agent.call "agents.threads" arguments


{-| Live data of threads: it arrives again whenever it changes.
-}
threadsFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
threadsFeed arguments toMsg =
    Live.listen ("mcp:agents/threads?" ++ Encode.encode 0 arguments) toMsg


{-| One thread: every turn with its author, the answers with their sources, what is being answered now, and its settings; or the threads a commit names in its TeaIDE-Thread trailers.

Only reads.
Arguments (Encode.object):
    thread : string (optional) - A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN.
    commit : string (optional) - A commit whose TeaIDE-Thread trailers name threads.
-}
thread : Encode.Value -> Task String Decode.Value
thread arguments =
    Elm.Kernel.Agent.call "agents.thread" arguments


{-| Live data of thread: it arrives again whenever it changes.
-}
threadFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
threadFeed arguments toMsg =
    Live.listen ("mcp:agents/thread?" ++ Encode.encode 0 arguments) toMsg


{-| Starts a new thread from another at one of its turns: the turns up to it are copied, the original stays as it is.

Changes data: a person confirms the call.
Arguments (Encode.object):
    thread : string - A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN.
    turn : string - The turn to fork at, from thread.
-}
fork : Encode.Value -> Task String Decode.Value
fork arguments =
    Elm.Kernel.Agent.call "agents.fork" arguments


{-| Gives a thread a title.

Changes data: a person confirms the call.
Arguments (Encode.object):
    thread : string - A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN.
    title : string - The new title.
-}
rename : Encode.Value -> Task String Decode.Value
rename arguments =
    Elm.Kernel.Agent.call "agents.rename" arguments


{-| Pins a thread to the top of the list on this checkout.

Changes data: a person confirms the call.
Arguments (Encode.object):
    thread : string - A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN.
-}
pin : Encode.Value -> Task String Decode.Value
pin arguments =
    Elm.Kernel.Agent.call "agents.pin" arguments


{-| Unpins a thread.

Changes data: a person confirms the call.
Arguments (Encode.object):
    thread : string - A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN.
-}
unpin : Encode.Value -> Task String Decode.Value
unpin arguments =
    Elm.Kernel.Agent.call "agents.unpin" arguments


{-| Archives a thread on this checkout: it leaves the current list and stays searchable.

Changes data: a person confirms the call.
Arguments (Encode.object):
    thread : string - A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN.
-}
archive : Encode.Value -> Task String Decode.Value
archive arguments =
    Elm.Kernel.Agent.call "agents.archive" arguments


{-| Brings an archived thread back to the current list.

Changes data: a person confirms the call.
Arguments (Encode.object):
    thread : string - A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN.
-}
restore : Encode.Value -> Task String Decode.Value
restore arguments =
    Elm.Kernel.Agent.call "agents.restore" arguments


{-| Shares a thread: it is written to .teaide/threads/ for git, with known secrets redacted; refused while anything token-shaped remains.

Changes data: a person confirms the call.
Arguments (Encode.object):
    thread : string - A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN.
-}
share : Encode.Value -> Task String Decode.Value
share arguments =
    Elm.Kernel.Agent.call "agents.share" arguments


{-| Makes a thread private again and removes its file from .teaide/threads/; copies others already pulled stay theirs.

Changes data: a person confirms the call.
Arguments (Encode.object):
    thread : string - A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN.
-}
unshare : Encode.Value -> Task String Decode.Value
unshare arguments =
    Elm.Kernel.Agent.call "agents.unshare" arguments


{-| Deletes a thread. The person who started it deletes it everywhere it is shared; anyone else only hides it on this checkout.

Changes data: a person confirms the call.
Arguments (Encode.object):
    thread : string - A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN.
-}
delete : Encode.Value -> Task String Decode.Value
delete arguments =
    Elm.Kernel.Agent.call "agents.delete" arguments


{-| A thread as a Markdown document.

Only reads.
Arguments (Encode.object):
    thread : string - A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN.
-}
export : Encode.Value -> Task String Decode.Value
export arguments =
    Elm.Kernel.Agent.call "agents.export" arguments


{-| Live data of export: it arrives again whenever it changes.
-}
exportFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
exportFeed arguments toMsg =
    Live.listen ("mcp:agents/export?" ++ Encode.encode 0 arguments) toMsg


{-| Every skill agents can read: its name, description, where it comes from and its files; the skills a later place hides; folders that are not skills and why.

Only reads.
Arguments (Encode.object):
    none
-}
skills : Encode.Value -> Task String Decode.Value
skills arguments =
    Elm.Kernel.Agent.call "agents.skills" arguments


{-| Live data of skills: it arrives again whenever it changes.
-}
skillsFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
skillsFeed arguments toMsg =
    Live.listen ("mcp:agents/skills?" ++ Encode.encode 0 arguments) toMsg


{-| One skill to read before the work it describes: its SKILL.md text and the files beside it, which skill_file reads.

Only reads.
Arguments (Encode.object):
    name : string - The skill's name, such as carbon-design.
-}
skill : Encode.Value -> Task String Decode.Value
skill arguments =
    Elm.Kernel.Agent.call "agents.skill" arguments


{-| Live data of skill: it arrives again whenever it changes.
-}
skillFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
skillFeed arguments toMsg =
    Live.listen ("mcp:agents/skill?" ++ Encode.encode 0 arguments) toMsg


{-| A file of a skill, by its path inside the skill's folder, such as reference/tokens.md. Text only; nothing outside the skill's folder.

Only reads.
Arguments (Encode.object):
    name : string - The skill's name.
    path : string - The file's path inside the skill, as skill lists it.
-}
skillFile : Encode.Value -> Task String Decode.Value
skillFile arguments =
    Elm.Kernel.Agent.call "agents.skill_file" arguments


{-| Live data of skillFile: it arrives again whenever it changes.
-}
skillFileFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
skillFileFeed arguments toMsg =
    Live.listen ("mcp:agents/skill_file?" ++ Encode.encode 0 arguments) toMsg


{-| Every question asked in Ask mode: its text, context, steps, and the answer with its sources or why it failed.

Only reads.
Arguments (Encode.object):
    none
-}
questions : Encode.Value -> Task String Decode.Value
questions arguments =
    Elm.Kernel.Agent.call "agents.questions" arguments


{-| Live data of questions: it arrives again whenever it changes.
-}
questionsFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
questionsFeed arguments toMsg =
    Live.listen ("mcp:agents/questions?" ++ Encode.encode 0 arguments) toMsg


{-| Which project rules apply, and why: to a path, to the agents of a goal, or every rule in the project.

Only reads.
Arguments (Encode.object):
    path : string (optional) - A file, such as app/api/posts/route.ts.
    goal : string (optional) - A goal id, such as g12.
-}
rules : Encode.Value -> Task String Decode.Value
rules arguments =
    Elm.Kernel.Agent.call "agents.rules" arguments


{-| Live data of rules: it arrives again whenever it changes.
-}
rulesFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
rulesFeed arguments toMsg =
    Live.listen ("mcp:agents/rules?" ++ Encode.encode 0 arguments) toMsg


{-| What the person heard about: questions, consents, diffs, conflicts, agents finishing or failing, goals ending, answers.

Only reads.
Arguments (Encode.object):
    viewer : string (optional) - The viewer's id, which the shell keeps per browser.
-}
notifications : Encode.Value -> Task String Decode.Value
notifications arguments =
    Elm.Kernel.Agent.call "agents.notifications" arguments


{-| Live data of notifications: it arrives again whenever it changes.
-}
notificationsFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
notificationsFeed arguments toMsg =
    Live.listen ("mcp:agents/notifications?" ++ Encode.encode 0 arguments) toMsg


{-| What one viewer chose: Ask or Goal in the command line, which notices reach them, and how far they read.

Only reads.
Arguments (Encode.object):
    viewer : string - The viewer's id, which the shell keeps per browser.
-}
viewer : Encode.Value -> Task String Decode.Value
viewer arguments =
    Elm.Kernel.Agent.call "agents.viewer" arguments


{-| Live data of viewer: it arrives again whenever it changes.
-}
viewerFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
viewerFeed arguments toMsg =
    Live.listen ("mcp:agents/viewer?" ++ Encode.encode 0 arguments) toMsg


{-| Turns one kind of notice on or off for a viewer.

Changes data: a person confirms the call.
Arguments (Encode.object):
    viewer : string - The viewer's id, which the shell keeps per browser.
    kind : string - The kind of notice.
    choice : string - on or off.
-}
notify : Encode.Value -> Task String Decode.Value
notify arguments =
    Elm.Kernel.Agent.call "agents.notify" arguments


{-| Marks the notices up to a sequence number as read for a viewer.

Changes data: a person confirms the call.
Arguments (Encode.object):
    viewer : string - The viewer's id, which the shell keeps per browser.
    seq : integer - The newest notice read.
-}
markRead : Encode.Value -> Task String Decode.Value
markRead arguments =
    Elm.Kernel.Agent.call "agents.mark_read" arguments


{-| Chooses whether a viewer's command line asks questions or starts goals.

Changes data: a person confirms the call.
Arguments (Encode.object):
    viewer : string - The viewer's id, which the shell keeps per browser.
    mode : string - goal or ask.
-}
setMode : Encode.Value -> Task String Decode.Value
setMode arguments =
    Elm.Kernel.Agent.call "agents.set_mode" arguments


{-| Every goal and Ask thread as a session to go on with, pinned first, then the newest: its title, kind, where it stands (running, needs-you, done, failed, stopped), its turns and whether it is pinned.

Only reads.
Arguments (Encode.object):
    query : string (optional) - Words every listed session's title contains.
-}
sessions : Encode.Value -> Task String Decode.Value
sessions arguments =
    Elm.Kernel.Agent.call "agents.sessions" arguments


{-| Live data of sessions: it arrives again whenever it changes.
-}
sessionsFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
sessionsFeed arguments toMsg =
    Live.listen ("mcp:agents/sessions?" ++ Encode.encode 0 arguments) toMsg


{-| One goal's session: where it stands, its turns, the settings it runs with (model, budget, what runs without asking, where its work lands) and the change an undo takes back.

Only reads.
Arguments (Encode.object):
    goal : string - A goal id, such as g12.
-}
session : Encode.Value -> Task String Decode.Value
session arguments =
    Elm.Kernel.Agent.call "agents.session" arguments


{-| Live data of session: it arrives again whenever it changes.
-}
sessionFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
sessionFeed arguments toMsg =
    Live.listen ("mcp:agents/session?" ++ Encode.encode 0 arguments) toMsg


{-| Sends the person's words to a session: a follow-up to a goal (or, @title first, to one of its agents) that goes on with its target, place, branch and worktree after any ending; or a change of its settings in plain words, such as use a cheaper model, raise the budget to 2M, let it run tests without asking.

Changes data: a person confirms the call.
Arguments (Encode.object):
    goal : string (optional) - A goal id, such as g12.
    agent : string (optional) - An agent id, such as a3, to send it to that agent.
    text : string - The person's words.
    keep : string (optional) - here: follow up even when the words ask for another kind of work than the session's; left out, such words start nothing and answer elsewhere.
    context : array (optional) - What to point the agents at: items such as {kind: file, path}, {kind: lines, path, first, last}, {kind: selection, path, first, last, text}, {kind: symbol, name, path, line}, {kind: terminal, terminal}, {kind: output, terminal, text}, {kind: commit, hash}, {kind: diff, path}, {kind: problem, path, line, message}, {kind: url, url}, {kind: result, integration, tool, arguments} or {kind: goal, goal}.
-}
send : Encode.Value -> Task String Decode.Value
send arguments =
    Elm.Kernel.Agent.call "agents.send" arguments


{-| Hands an agent's work to a new agent of the same goal, with what the first one was given and did, and the model named if any.

Changes data: a person confirms the call.
Arguments (Encode.object):
    agent : string - The agent whose work goes on, such as a3.
    text : string (optional) - What the new agent should do next.
    model : string (optional) - The model the new agent runs on.
-}
handOff : Encode.Value -> Task String Decode.Value
handOff arguments =
    Elm.Kernel.Agent.call "agents.hand_off" arguments


{-| Takes back a session's latest follow-up once it ended: the changes it merged leave the goal's branch, a widget it changed goes back to how it was, and its conversation leaves the session.

Changes data: a person confirms the call.
Arguments (Encode.object):
    goal : string - A goal id, such as g12.
-}
rewind : Encode.Value -> Task String Decode.Value
rewind arguments =
    Elm.Kernel.Agent.call "agents.rewind" arguments


{-| Changes one setting of a session, journaled and undoable: model ("" for the project's), budget, allow (the terminal commands that run without asking), tools (integration.tool or integration.* that run without asking), or place. Letting more run without asking waits for the person's yes.

Changes data: a person confirms the call.
Arguments (Encode.object):
    goal : string - A goal id, such as g12.
    model : string (optional) - A model's name, or "" for the project's own.
    budget : integer (optional) - The token budget of each turn.
    allow : array (optional) - Every terminal command, by prefix, that runs without asking.
    tools : array (optional) - Every integration tool, as integration.tool or integration.*, that runs without asking.
    place : string (optional) - Where a workspace goal's work lands.
-}
set : Encode.Value -> Task String Decode.Value
set arguments =
    Elm.Kernel.Agent.call "agents.set" arguments


{-| Takes back the newest change of a session's settings.

Changes data: a person confirms the call.
Arguments (Encode.object):
    goal : string - A goal id, such as g12.
-}
undoSetting : Encode.Value -> Task String Decode.Value
undoSetting arguments =
    Elm.Kernel.Agent.call "agents.undo_setting" arguments


{-| Takes back what a goal changed in the person's arrangement of TeaIDE: the docks, views and layouts go back to how they were.

Changes data: a person confirms the call.
Arguments (Encode.object):
    goal : string - A goal id, such as g12.
-}
undoArrangement : Encode.Value -> Task String Decode.Value
undoArrangement arguments =
    Elm.Kernel.Agent.call "agents.undo_arrangement" arguments


{-| Pins a session, a goal or an Ask thread, to the top of the sessions list.

Changes data: a person confirms the call.
Arguments (Encode.object):
    goal : string (optional) - A goal id, such as g12.
    thread : string (optional) - A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN.
-}
pinSession : Encode.Value -> Task String Decode.Value
pinSession arguments =
    Elm.Kernel.Agent.call "agents.pin_session" arguments


{-| Unpins a session.

Changes data: a person confirms the call.
Arguments (Encode.object):
    goal : string (optional) - A goal id, such as g12.
    thread : string (optional) - A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN.
-}
unpinSession : Encode.Value -> Task String Decode.Value
unpinSession arguments =
    Elm.Kernel.Agent.call "agents.unpin_session" arguments


{-| Stops a running goal and all of its agents.

Changes data: a person confirms the call.
Arguments (Encode.object):
    goal : string - A goal id, such as g12.
-}
stopGoal : Encode.Value -> Task String Decode.Value
stopGoal arguments =
    Elm.Kernel.Agent.call "agents.stop_goal" arguments


{-| Goes on with a goal its token budget stopped, under a larger budget for that goal alone: each agent the budget stopped resumes in its own worktree from its journal, and parts never begun start.

Changes data: a person confirms the call.
Arguments (Encode.object):
    goal : string - A goal id, such as g12.
    budget : integer - The goal's new token budget, above the tokens it spent.
-}
continue : Encode.Value -> Task String Decode.Value
continue arguments =
    Elm.Kernel.Agent.call "agents.continue" arguments


{-| Stops one running agent.

Changes data: a person confirms the call.
Arguments (Encode.object):
    agent : string - An agent id, such as a3.
-}
stopAgent : Encode.Value -> Task String Decode.Value
stopAgent arguments =
    Elm.Kernel.Agent.call "agents.stop_agent" arguments


{-| Every scheduled goal: its text, interval, runs so far, state, when it next starts and its last goal.

Only reads.
Arguments (Encode.object):
    none
-}
schedules : Encode.Value -> Task String Decode.Value
schedules arguments =
    Elm.Kernel.Agent.call "agents.schedules" arguments


{-| Live data of schedules: it arrives again whenever it changes.
-}
schedulesFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
schedulesFeed arguments toMsg =
    Live.listen ("mcp:agents/schedules?" ++ Encode.encode 0 arguments) toMsg


{-| Starts the same goal again every given number of minutes, a new goal each time, until it has run the given times.

Changes data: a person confirms the call.
Arguments (Encode.object):
    text : string - What the agents should do on each run.
    every_minutes : integer - Minutes between runs, at least 1.
    runs : integer (optional) - Stop after this many runs; forever when left out.
-}
scheduleGoal : Encode.Value -> Task String Decode.Value
scheduleGoal arguments =
    Elm.Kernel.Agent.call "agents.schedule_goal" arguments


{-| Pauses a schedule; it starts no goal until resumed.

Changes data: a person confirms the call.
Arguments (Encode.object):
    schedule : string - A schedule id, such as s40.
-}
pauseSchedule : Encode.Value -> Task String Decode.Value
pauseSchedule arguments =
    Elm.Kernel.Agent.call "agents.pause_schedule" arguments


{-| Resumes a paused schedule.

Changes data: a person confirms the call.
Arguments (Encode.object):
    schedule : string - A schedule id, such as s40.
-}
resumeSchedule : Encode.Value -> Task String Decode.Value
resumeSchedule arguments =
    Elm.Kernel.Agent.call "agents.resume_schedule" arguments


{-| Deletes a schedule; goals it started keep running.

Changes data: a person confirms the call.
Arguments (Encode.object):
    schedule : string - A schedule id, such as s40.
-}
deleteSchedule : Encode.Value -> Task String Decode.Value
deleteSchedule arguments =
    Elm.Kernel.Agent.call "agents.delete_schedule" arguments


{-| Starts a schedule's goal now, as one of its runs.

Changes data: a person confirms the call.
Arguments (Encode.object):
    schedule : string - A schedule id, such as s40.
-}
runSchedule : Encode.Value -> Task String Decode.Value
runSchedule arguments =
    Elm.Kernel.Agent.call "agents.run_schedule" arguments
