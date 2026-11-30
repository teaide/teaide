module Node exposing (here, hereFeed, recent, recentFeed, folders, foldersFeed, clone, initRepository, suggestions, suggestionsFeed, hosts, hostsFeed, projects, projectsFeed, worktrees, worktreesFeed, thread, threadFeed, open, close, connect, disconnect)

{-| Projects and hosts (TeaIDE): the integration's calls over MCP.
-}

import Agent exposing (Task)
import Json.Decode as Decode
import Json.Encode as Encode
import Live


{-| Where this core runs: the launcher, with no project open, or a project with its id on this machine's daemon, its folder, whether a daemon runs it, what its checkout is on, the model its agents use, TeaIDE's version and the tools this machine lacks.

Only reads.
Arguments (Encode.object):
    none
-}
here : Encode.Value -> Task String Decode.Value
here arguments =
    Elm.Kernel.Agent.call "node.here" arguments


{-| Live data of here: it arrives again whenever it changes.
-}
hereFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
hereFeed arguments toMsg =
    Live.listen ("mcp:node/here?" ++ Encode.encode 0 arguments) toMsg


{-| The projects this machine's daemon knows, most recently worked on first: folder, branch, when TeaIDE last wrote its log, whether its core runs, its agents at work, what waits for the person, and the model it names.

Only reads.
Arguments (Encode.object):
    none
-}
recent : Encode.Value -> Task String Decode.Value
recent arguments =
    Elm.Kernel.Agent.call "node.recent" arguments


{-| Live data of recent: it arrives again whenever it changes.
-}
recentFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
recentFeed arguments toMsg =
    Live.listen ("mcp:node/recent?" ++ Encode.encode 0 arguments) toMsg


{-| The folders inside one, to open as a project: each one's name, path and whether it is a git repository or a TeaIDE project already.

Only reads.
Arguments (Encode.object):
    path : string (optional) - A folder; ~ is the home folder. The home folder when left out.
-}
folders : Encode.Value -> Task String Decode.Value
folders arguments =
    Elm.Kernel.Agent.call "node.folders" arguments


{-| Live data of folders: it arrives again whenever it changes.
-}
foldersFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
foldersFeed arguments toMsg =
    Live.listen ("mcp:node/folders?" ++ Encode.encode 0 arguments) toMsg


{-| Clones a git repository into a new folder with the person's own git and credentials (the folder's name with -2, -3… when it is taken), then opens it as a project.

Changes data: a person confirms the call.
Arguments (Encode.object):
    url : string - The repository: an https or ssh URL, or a local path.
    folder : string - The new folder; ~ is the home folder.
-}
clone : Encode.Value -> Task String Decode.Value
clone arguments =
    Elm.Kernel.Agent.call "node.clone" arguments


{-| Makes this project a git repository: git init, a .gitignore for dependencies, build output and secrets when the folder has none, TeaIDE's own state kept out of git, and a first commit of every file git does not ignore, so agents have a commit to branch from.

Changes data: a person confirms the call.
Arguments (Encode.object):
    none
-}
initRepository : Encode.Value -> Task String Decode.Value
initRepository arguments =
    Elm.Kernel.Agent.call "node.init_repository" arguments


{-| Goals this project's repository suggests, at most three: a failing test of the latest run, then marker comments (FIXME, TODO, HACK, XXX) in tracked files, each with where it was found.

Only reads.
Arguments (Encode.object):
    none
-}
suggestions : Encode.Value -> Task String Decode.Value
suggestions arguments =
    Elm.Kernel.Agent.call "node.suggestions" arguments


{-| Live data of suggestions: it arrives again whenever it changes.
-}
suggestionsFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
suggestionsFeed arguments toMsg =
    Live.listen ("mcp:node/suggestions?" ++ Encode.encode 0 arguments) toMsg


{-| This machine and every remote host it connects to over ssh, with each one's connection state.

Only reads.
Arguments (Encode.object):
    none
-}
hosts : Encode.Value -> Task String Decode.Value
hosts arguments =
    Elm.Kernel.Agent.call "node.hosts" arguments


{-| Live data of hosts: it arrives again whenever it changes.
-}
hostsFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
hostsFeed arguments toMsg =
    Live.listen ("mcp:node/hosts?" ++ Encode.encode 0 arguments) toMsg


{-| The projects open on a machine: folder, state and address.

Only reads.
Arguments (Encode.object):
    host : string (optional) - A connected host's id or name; this machine when left out.
-}
projects : Encode.Value -> Task String Decode.Value
projects arguments =
    Elm.Kernel.Agent.call "node.projects" arguments


{-| Live data of projects: it arrives again whenever it changes.
-}
projectsFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
projectsFeed arguments toMsg =
    Live.listen ("mcp:node/projects?" ++ Encode.encode 0 arguments) toMsg


{-| A project's worktrees: the main checkout and each goal's and agent's, with branch, changes, goal, agents and threads.

Only reads.
Arguments (Encode.object):
    project : string (optional) - A project id or folder; this project when left out.
    host : string (optional) - A connected host's id or name; this machine when left out.
-}
worktrees : Encode.Value -> Task String Decode.Value
worktrees arguments =
    Elm.Kernel.Agent.call "node.worktrees" arguments


{-| Live data of worktrees: it arrives again whenever it changes.
-}
worktreesFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
worktreesFeed arguments toMsg =
    Live.listen ("mcp:node/worktrees?" ++ Encode.encode 0 arguments) toMsg


{-| One Ask thread with every turn, from this project or, through the daemon, from another project or host.

Only reads.
Arguments (Encode.object):
    thread : string - The thread's id.
    project : string (optional) - A project id or folder; this project when left out.
    host : string (optional) - A connected host's id or name; this machine when left out.
-}
thread : Encode.Value -> Task String Decode.Value
thread arguments =
    Elm.Kernel.Agent.call "node.thread" arguments


{-| Live data of thread: it arrives again whenever it changes.
-}
threadFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
threadFeed arguments toMsg =
    Live.listen ("mcp:node/thread?" ++ Encode.encode 0 arguments) toMsg


{-| Opens a folder as a project on a machine and answers its address; on a remote host, through a local port that ssh carries.

Changes data: a person confirms the call.
Arguments (Encode.object):
    folder : string - The project's folder on that machine.
    host : string (optional) - A connected host's id or name; this machine when left out.
-}
open : Encode.Value -> Task String Decode.Value
open arguments =
    Elm.Kernel.Agent.call "node.open" arguments


{-| Closes a project: its core stops; its log, worktrees and files stay.

Changes data: a person confirms the call.
Arguments (Encode.object):
    project : string - A project id or folder.
    host : string (optional) - A connected host's id or name; this machine when left out.
-}
close : Encode.Value -> Task String Decode.Value
close arguments =
    Elm.Kernel.Agent.call "node.close" arguments


{-| Connects to a host over the person's own ssh, installs or updates TeaIDE there, and starts or reuses its daemon.

Changes data: a person confirms the call.
Arguments (Encode.object):
    target : string - user@host, user@host:port, or an alias from the ssh config.
    accept_new : string (optional) - yes to trust a host key never seen before (ssh's accept-new).
    remote_home : string (optional) - Where TeaIDE lives on the host, relative to its home folder; .teaide by default.
-}
connect : Encode.Value -> Task String Decode.Value
connect arguments =
    Elm.Kernel.Agent.call "node.connect" arguments


{-| Drops the ssh connection to a host; its daemon and agents keep running there.

Changes data: a person confirms the call.
Arguments (Encode.object):
    host : string - The host's id or name.
-}
disconnect : Encode.Value -> Task String Decode.Value
disconnect arguments =
    Elm.Kernel.Agent.call "node.disconnect" arguments
