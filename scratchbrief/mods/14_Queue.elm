module Queue exposing (pulls, pullsFeed, refresh, refreshFeed)

{-| Review queue (TeaIDE): the integration's calls over MCP.
-}

import Agent exposing (Task)
import Json.Decode as Decode
import Json.Encode as Encode
import Live


{-| The pull requests in the review queue, from any agent or person: {pulls: [{pull, repository, number, title, url, author, vendor, agent, signal, asked_by, task, task_link, revision, standing, ruled_by, checks: {passed, failed, pending}, files, additions, deletions, issues}]}. vendor is claude_code, codex, cursor, copilot, devin, other_bot or human; standing is waiting (the default), approved, changes_requested, merged, closed or all.

Only reads.
Arguments (Encode.object):
    vendor : string (optional) - Only this vendor's pull requests.
    standing : string (optional) - waiting, approved, changes_requested, merged, closed or all.
-}
pulls : Encode.Value -> Task String Decode.Value
pulls arguments =
    Elm.Kernel.Agent.call "queue.pulls" arguments


{-| Live data of pulls: it arrives again whenever it changes.
-}
pullsFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
pullsFeed arguments toMsg =
    Live.listen ("mcp:queue/pulls?" ++ Encode.encode 0 arguments) toMsg


{-| Reads the open pull requests of the project's GitHub repository now and lands new ones in the review queue: {repository, landed, ended}.

Only reads.
Arguments (Encode.object):
    none
-}
refresh : Encode.Value -> Task String Decode.Value
refresh arguments =
    Elm.Kernel.Agent.call "queue.refresh" arguments


{-| Live data of refresh: it arrives again whenever it changes.
-}
refreshFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
refreshFeed arguments toMsg =
    Live.listen ("mcp:queue/refresh?" ++ Encode.encode 0 arguments) toMsg
