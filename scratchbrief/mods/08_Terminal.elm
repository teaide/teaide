module Terminal exposing (runCommand, listTasks, listTasksFeed, runTask, startProcess, listProcesses, listProcessesFeed, processLogs, processLogsFeed, stopProcess, restartProcess, ptyOpen, ptyList, ptyListFeed, ptyWrite, ptyScreen, ptyScreenFeed, ptyResize, ptyClose, ptyRun, ptyStream, ptyStreamFeed, RunCommand, RunCommandTimedOut, RunCommandTruncated, runCommandDecoder, encodeRunCommand, runCommandOnce, ListTasks, ListTasksTask, listTasksDecoder, encodeListTasks, listTasksLive, listTasksOnce, RunTask, RunTaskTimedOut, RunTaskTruncated, runTaskDecoder, encodeRunTask, runTaskOnce, ListProcesses, ListProcessesProcess, listProcessesDecoder, encodeListProcesses, listProcessesLive, listProcessesOnce, ProcessLogs, processLogsDecoder, encodeProcessLogs, processLogsLive, processLogsOnce)

{-| Terminal and tasks (Code): the integration's calls over MCP.
-}

import Agent exposing (Task)
import Feed exposing (Feed)
import Json.Decode as Decode
import Json.Encode as Encode
import Live


{-| Run a shell command (/bin/sh -c) in the project root.

Changes data: a person confirms the call.
Arguments (Encode.object):
    command : string - The command
    timeout : integer (optional) - How many seconds to wait, 60 by default
-}
runCommand : Encode.Value -> Task String Decode.Value
runCommand arguments =
    Elm.Kernel.Agent.call "terminal.run_command" arguments


{-| Project tasks: dune build/test, npm scripts from package.json, make targets from the Makefile.

Only reads.
Arguments (Encode.object):
    none
Example answer (Decode.Value):
    {"tasks":[{"name":"dune: build","command":"dune build","source":"dune-project"},{"name":"dune: test","command":"dune test","source":"dune-project"}]}
-}
listTasks : Encode.Value -> Task String Decode.Value
listTasks arguments =
    Elm.Kernel.Agent.call "terminal.list_tasks" arguments


{-| Live data of listTasks: it arrives again whenever it changes.
-}
listTasksFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
listTasksFeed arguments toMsg =
    Live.listen ("mcp:terminal/list_tasks?" ++ Encode.encode 0 arguments) toMsg


{-| Run a project task by its name from list_tasks.

Changes data: a person confirms the call.
Arguments (Encode.object):
    name : string - The task name, for example "dune: build"
    timeout : integer (optional) - How many seconds to wait, 60 by default
-}
runTask : Encode.Value -> Task String Decode.Value
runTask arguments =
    Elm.Kernel.Agent.call "terminal.run_task" arguments


{-| Start a long-running process (/bin/sh -c) on its own terminal in the project root, such as a dev server or a watcher. It runs until stopped and is killed when this server exits; its output is kept for process_logs, and its terminal session for the pty tools.

Changes data: a person confirms the call.
Arguments (Encode.object):
    name : string - The process name, for example "npm: dev"
    command : string - The command, for example "npm run dev"
    port : integer (optional) - The port it serves on: passed as PORT and used as its address until it prints one
-}
startProcess : Encode.Value -> Task String Decode.Value
startProcess arguments =
    Elm.Kernel.Agent.call "terminal.start_process" arguments


{-| Long-running processes: their state, pid, exit code, start time, port, the local URL they serve and their terminal session.

Only reads.
Arguments (Encode.object):
    none
Example answer (Decode.Value):
    {"processes":[]}
-}
listProcesses : Encode.Value -> Task String Decode.Value
listProcesses arguments =
    Elm.Kernel.Agent.call "terminal.list_processes" arguments


{-| Live data of listProcesses: it arrives again whenever it changes.
-}
listProcessesFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
listProcessesFeed arguments toMsg =
    Live.listen ("mcp:terminal/list_processes?" ++ Encode.encode 0 arguments) toMsg


{-| The last lines a process printed (terminal colours removed, up to 2000).

Only reads.
Arguments (Encode.object):
    name : string - The process name, for example "npm: dev"
    tail : integer (optional) - How many last lines, all by default
-}
processLogs : Encode.Value -> Task String Decode.Value
processLogs arguments =
    Elm.Kernel.Agent.call "terminal.process_logs" arguments


{-| Live data of processLogs: it arrives again whenever it changes.
-}
processLogsFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
processLogsFeed arguments toMsg =
    Live.listen ("mcp:terminal/process_logs?" ++ Encode.encode 0 arguments) toMsg


{-| Stop a running process and everything it started: SIGTERM to its process group, then SIGKILL after 3 seconds.

Changes data: a person confirms the call.
Arguments (Encode.object):
    name : string - The process name, for example "npm: dev"
-}
stopProcess : Encode.Value -> Task String Decode.Value
stopProcess arguments =
    Elm.Kernel.Agent.call "terminal.stop_process" arguments


{-| Stop a process if it runs, then start its command again under the same name, on a new terminal session.

Changes data: a person confirms the call.
Arguments (Encode.object):
    name : string - The process name, for example "npm: dev"
-}
restartProcess : Encode.Value -> Task String Decode.Value
restartProcess arguments =
    Elm.Kernel.Agent.call "terminal.restart_process" arguments


{-| Open a terminal session: the person's login shell (or a command through /bin/sh -c) on a pseudo-terminal, in the project root or cwd. It lives until pty_close or until this server exits; the IDE's terminals attach to it by id.

Changes data: a person confirms the call.
Arguments (Encode.object):
    cols : integer (optional) - Columns, 120 by default
    rows : integer (optional) - Rows, 30 by default
    cwd : string (optional) - The working directory, relative to the project root
    command : string (optional) - A command to run instead of the login shell
-}
ptyOpen : Encode.Value -> Task String Decode.Value
ptyOpen arguments =
    Elm.Kernel.Agent.call "terminal.pty_open" arguments


{-| Terminal sessions: id, title, command, pid, size, state, exit code and the process each belongs to.

Only reads.
Arguments (Encode.object):
    none
Example answer (Decode.Value):
    {"sessions":[]}
-}
ptyList : Encode.Value -> Task String Decode.Value
ptyList arguments =
    Elm.Kernel.Agent.call "terminal.pty_list" arguments


{-| Live data of ptyList: it arrives again whenever it changes.
-}
ptyListFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
ptyListFeed arguments toMsg =
    Live.listen ("mcp:terminal/pty_list?" ++ Encode.encode 0 arguments) toMsg


{-| Type into a session: the bytes as a person's keys would send them, so Enter is "\r" and Ctrl+C is "\u0003".

Changes data: a person confirms the call.
Arguments (Encode.object):
    id : string - The session id from pty_open or pty_list, such as "t1"
    data : string - What to type
-}
ptyWrite : Encode.Value -> Task String Decode.Value
ptyWrite arguments =
    Elm.Kernel.Agent.call "terminal.pty_write" arguments


{-| What a session's screen shows now: its rows as text, the cursor (1-based), which screen is drawn, and the last lines of history.

Only reads.
Arguments (Encode.object):
    id : string - The session id from pty_open or pty_list, such as "t1"
    scrollback : integer (optional) - How many lines of history above the screen, none by default
-}
ptyScreen : Encode.Value -> Task String Decode.Value
ptyScreen arguments =
    Elm.Kernel.Agent.call "terminal.pty_screen" arguments


{-| Live data of ptyScreen: it arrives again whenever it changes.
-}
ptyScreenFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
ptyScreenFeed arguments toMsg =
    Live.listen ("mcp:terminal/pty_screen?" ++ Encode.encode 0 arguments) toMsg


{-| Resize a session's terminal; its program gets SIGWINCH.

Changes data: a person confirms the call.
Arguments (Encode.object):
    id : string - The session id from pty_open or pty_list, such as "t1"
    cols : integer - Columns, 120 by default
    rows : integer - Rows, 30 by default
-}
ptyResize : Encode.Value -> Task String Decode.Value
ptyResize arguments =
    Elm.Kernel.Agent.call "terminal.pty_resize" arguments


{-| End a session and everything it started: SIGHUP to its shell, then SIGKILL after 2 seconds.

Changes data: a person confirms the call.
Arguments (Encode.object):
    id : string - The session id from pty_open or pty_list, such as "t1"
-}
ptyClose : Encode.Value -> Task String Decode.Value
ptyClose arguments =
    Elm.Kernel.Agent.call "terminal.pty_close" arguments


{-| Run a command (/bin/sh -c) on a fresh terminal in the project root, wait for it, and return what the terminal showed, as a person would read it.

Changes data: a person confirms the call.
Arguments (Encode.object):
    command : string - The command
    timeout : integer (optional) - How many seconds to wait, 60 by default
    cols : integer (optional) - Columns, 120 by default
    rows : integer (optional) - Rows, 30 by default
-}
ptyRun : Encode.Value -> Task String Decode.Value
ptyRun arguments =
    Elm.Kernel.Agent.call "terminal.pty_run" arguments


{-| Where to stream sessions live: a local port and its key (see the IDE's /pty endpoint, which relays browsers to it).

Only reads.
Arguments (Encode.object):
    none
Example answer (Decode.Value):
    {"port":51338,"key":"01908175fce85685fcde0a6a22da39b0e8b4c80df3b2df118b2f25d298a2a15d"}
-}
ptyStream : Encode.Value -> Task String Decode.Value
ptyStream arguments =
    Elm.Kernel.Agent.call "terminal.pty_stream" arguments


{-| Live data of ptyStream: it arrives again whenever it changes.
-}
ptyStreamFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
ptyStreamFeed arguments toMsg =
    Live.listen ("mcp:terminal/pty_stream?" ++ Encode.encode 0 arguments) toMsg


-- Typed answers


{-| What runCommand answers.
-}
type alias RunCommand =
    { exitCode : Int
    , output : String
    , durationMs : Int
    , timedOut : Maybe RunCommandTimedOut
    , truncated : Maybe RunCommandTruncated
    }


{-| A part of what runCommand answers.
-}
type alias RunCommandTimedOut =
    { seconds : Int
    }


{-| A part of what runCommand answers.
-}
type alias RunCommandTruncated =
    { shownBytes : Int
    , totalBytes : Int
    }


{-| Calls runCommand once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
runCommandOnce : Encode.Value -> (Feed RunCommand -> msg) -> Cmd msg
runCommandOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered runCommandDecoder typedAnswer)) (runCommand typedArguments)


{-| What listTasks answers.
-}
type alias ListTasks =
    { tasks : List ListTasksTask
    }


{-| A part of what listTasks answers.
-}
type alias ListTasksTask =
    { name : String
    , command : String
    , source : String
    }


{-| What listTasks answers, as a Feed that arrives again whenever it changes.
-}
listTasksLive : Encode.Value -> (Feed ListTasks -> msg) -> Sub msg
listTasksLive typedArguments typedToMsg =
    listTasksFeed typedArguments (\typedValue -> typedToMsg (Feed.decode listTasksDecoder typedValue))


{-| Calls listTasks once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
listTasksOnce : Encode.Value -> (Feed ListTasks -> msg) -> Cmd msg
listTasksOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered listTasksDecoder typedAnswer)) (listTasks typedArguments)


{-| What runTask answers.
-}
type alias RunTask =
    { exitCode : Int
    , output : String
    , durationMs : Int
    , timedOut : Maybe RunTaskTimedOut
    , truncated : Maybe RunTaskTruncated
    }


{-| A part of what runTask answers.
-}
type alias RunTaskTimedOut =
    { seconds : Int
    }


{-| A part of what runTask answers.
-}
type alias RunTaskTruncated =
    { shownBytes : Int
    , totalBytes : Int
    }


{-| Calls runTask once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
runTaskOnce : Encode.Value -> (Feed RunTask -> msg) -> Cmd msg
runTaskOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered runTaskDecoder typedAnswer)) (runTask typedArguments)


{-| What listProcesses answers.
-}
type alias ListProcesses =
    { processes : List ListProcessesProcess
    }


{-| A part of what listProcesses answers.
-}
type alias ListProcessesProcess =
    { name : String
    , command : String
    , state : String
    , pid : Int
    , exitCode : Maybe Int
    , startedAt : String
    , session : String
    , port_ : Maybe Int
    , url : Maybe String
    }


{-| What listProcesses answers, as a Feed that arrives again whenever it changes.
-}
listProcessesLive : Encode.Value -> (Feed ListProcesses -> msg) -> Sub msg
listProcessesLive typedArguments typedToMsg =
    listProcessesFeed typedArguments (\typedValue -> typedToMsg (Feed.decode listProcessesDecoder typedValue))


{-| Calls listProcesses once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
listProcessesOnce : Encode.Value -> (Feed ListProcesses -> msg) -> Cmd msg
listProcessesOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered listProcessesDecoder typedAnswer)) (listProcesses typedArguments)


{-| What processLogs answers.
-}
type alias ProcessLogs =
    { lines : List String
    }


{-| What processLogs answers, as a Feed that arrives again whenever it changes.
-}
processLogsLive : Encode.Value -> (Feed ProcessLogs -> msg) -> Sub msg
processLogsLive typedArguments typedToMsg =
    processLogsFeed typedArguments (\typedValue -> typedToMsg (Feed.decode processLogsDecoder typedValue))


{-| Calls processLogs once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
processLogsOnce : Encode.Value -> (Feed ProcessLogs -> msg) -> Cmd msg
processLogsOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered processLogsDecoder typedAnswer)) (processLogs typedArguments)
