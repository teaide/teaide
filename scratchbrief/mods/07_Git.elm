module Git exposing (gitStatus, gitStatusFeed, gitLog, gitLogFeed, gitDiff, gitDiffFeed, gitBranches, gitBranchesFeed, gitDiffStaged, gitDiffStagedFeed, gitHunks, gitHunksFeed, gitChanges, gitChangesFeed, gitIncoming, gitIncomingFeed, gitPreview, gitPreviewFeed, gitStageHunk, gitUnstageHunk, gitDiscardHunk, gitLineChanges, gitLineChangesFeed, gitStage, gitUnstage, gitDiscard, gitCommit, gitCheckout, gitCreateBranch, gitBranchCreate, gitBranchDelete, gitBranchRename, gitMerge, gitRebase, gitConflicts, gitConflictsFeed, gitResolve, gitContinue, gitAbort, gitFetch, gitPull, gitPush, gitRemotes, gitRemotesFeed, gitCheckoutPullRequest, gitTags, gitTagsFeed, gitTagCreate, gitGraph, gitGraphFeed, gitHotspots, gitHotspotsFeed, gitChurn, gitChurnFeed, gitFileHistory, gitFileHistoryFeed, gitCompare, gitCompareFeed, gitStash, gitStashPop, gitBlame, gitBlameFeed, gitOwners, gitOwnersFeed, gitShow, gitShowFeed, GitStatus, GitStatusUpstream, GitStatusFile, gitStatusDecoder, encodeGitStatus, gitStatusLive, gitStatusOnce, GitLog, GitLogCommit, gitLogDecoder, encodeGitLog, gitLogLive, gitLogOnce, GitDiff, gitDiffDecoder, encodeGitDiff, gitDiffLive, gitDiffOnce, GitBranches, gitBranchesDecoder, encodeGitBranches, gitBranchesLive, gitBranchesOnce, GitDiffStaged, gitDiffStagedDecoder, encodeGitDiffStaged, gitDiffStagedLive, gitDiffStagedOnce, GitHunks, GitHunksHunk, GitHunksHunkLine, gitHunksDecoder, encodeGitHunks, gitHunksLive, gitHunksOnce, GitChanges, GitChangesFile, GitChangesFileStaged, GitChangesFileStagedHunk, GitChangesFileStagedHunkLine, GitChangesFileStagedTexts, GitChangesFileUnstaged, GitChangesFileUnstagedHunk, GitChangesFileUnstagedHunkLine, GitChangesFileUnstagedTexts, gitChangesDecoder, encodeGitChanges, gitChangesLive, gitChangesOnce)

{-| Git (Code): the integration's calls over MCP.
-}

import Agent exposing (Task)
import Feed exposing (Feed)
import Json.Decode as Decode
import Json.Encode as Encode
import Live


{-| The current branch, its upstream with commits ahead and behind, and the changed files of the working tree.

Only reads.
Arguments (Encode.object):
    none
Example answer (Decode.Value):
    {"branch":"main","head":"attached","upstream":null,"files":[{"path":"test/posts.sql","status":"modified","staged":"no"}]}
-}
gitStatus : Encode.Value -> Task String Decode.Value
gitStatus arguments =
    Elm.Kernel.Agent.call "git.git_status" arguments


{-| Live data of gitStatus: it arrives again whenever it changes.
-}
gitStatusFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitStatusFeed arguments toMsg =
    Live.listen ("mcp:git/git_status?" ++ Encode.encode 0 arguments) toMsg


{-| The latest commits of the current branch.

Only reads.
Arguments (Encode.object):
    limit : integer (optional) - How many commits, 20 by default
Example answer (Decode.Value):
    {"commits":[{"hash":"4d5a49d","author":"Tester","date":"3 days ago","subject":"Track the CLI stand-in, the dialects and the regression runner","refs":["HEAD","main"]},{"hash":"dbae874","author":"Tester","date":"3 days ago","subject":"Start","refs":[]}]}
-}
gitLog : Encode.Value -> Task String Decode.Value
gitLog arguments =
    Elm.Kernel.Agent.call "git.git_log" arguments


{-| Live data of gitLog: it arrives again whenever it changes.
-}
gitLogFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitLogFeed arguments toMsg =
    Live.listen ("mcp:git/git_log?" ++ Encode.encode 0 arguments) toMsg


{-| A file as in the last commit and as in the working tree.

Only reads.
Arguments (Encode.object):
    path : string - Path from the project root
-}
gitDiff : Encode.Value -> Task String Decode.Value
gitDiff arguments =
    Elm.Kernel.Agent.call "git.git_diff" arguments


{-| Live data of gitDiff: it arrives again whenever it changes.
-}
gitDiffFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitDiffFeed arguments toMsg =
    Live.listen ("mcp:git/git_diff?" ++ Encode.encode 0 arguments) toMsg


{-| The local branches, the current one, and the remote branches.

Only reads.
Arguments (Encode.object):
    none
Example answer (Decode.Value):
    {"current":"main","branches":["main"],"remotes":[]}
-}
gitBranches : Encode.Value -> Task String Decode.Value
gitBranches arguments =
    Elm.Kernel.Agent.call "git.git_branches" arguments


{-| Live data of gitBranches: it arrives again whenever it changes.
-}
gitBranchesFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitBranchesFeed arguments toMsg =
    Live.listen ("mcp:git/git_branches?" ++ Encode.encode 0 arguments) toMsg


{-| A file as in the last commit and as in the index (what the commit will hold).

Only reads.
Arguments (Encode.object):
    path : string - Path from the project root
-}
gitDiffStaged : Encode.Value -> Task String Decode.Value
gitDiffStaged arguments =
    Elm.Kernel.Agent.call "git.git_diff_staged" arguments


{-| Live data of gitDiffStaged: it arrives again whenever it changes.
-}
gitDiffStagedFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitDiffStagedFeed arguments toMsg =
    Live.listen ("mcp:git/git_diff_staged?" ++ Encode.encode 0 arguments) toMsg


{-| The hunks of a file's unstaged changes (index to working tree), or of its staged ones (last commit to index). Each line's kind is context, added or removed.

Only reads.
Arguments (Encode.object):
    path : string - Path from the project root
    staged : boolean (optional) - true for the staged changes; the unstaged ones by default
-}
gitHunks : Encode.Value -> Task String Decode.Value
gitHunks arguments =
    Elm.Kernel.Agent.call "git.git_hunks" arguments


{-| Live data of gitHunks: it arrives again whenever it changes.
-}
gitHunksFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitHunksFeed arguments toMsg =
    Live.listen ("mcp:git/git_hunks?" ++ Encode.encode 0 arguments) toMsg


{-| The working tree's changes file by file, each side apart: the staged one (last commit to index) and the unstaged one (index to working tree), with its hunks as git_hunks numbers them and the file's text on both ends of the side. Files past the limit come with their status only.

Only reads.
Arguments (Encode.object):
    limit : integer (optional) - How many files carry their hunks and texts, 40 by default
Example answer (Decode.Value):
    {"branch":"main","files":[{"path":"test/posts.sql","status":"modified","staged":null,"unstaged":{"hunks":[{"index":0,"header":"@@ -1,5 +1,5 @@","oldStart":1,"oldLines":5,"newStart":1,"newLines":5,"lines":[{"kind":"context","text":"-- @posts_of"},{"kind":"removed","text":"SELECT id, title FROM posts WHERE user_id = @user_id;"}]}],"texts":{"tag":"shown","before":"-- @posts_of\nSELECT id, title FROM posts WHERE user_id = @user_id;\n\n-- @count_po…","after":"-- @posts_of\nSELECT id, title FROM posts WHERE user_id = @user_id LIMIT @limit;\n…"}}}],"left_out":[]}
-}
gitChanges : Encode.Value -> Task String Decode.Value
gitChanges arguments =
    Elm.Kernel.Agent.call "git.git_changes" arguments


{-| Live data of gitChanges: it arrives again whenever it changes.
-}
gitChangesFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitChangesFeed arguments toMsg =
    Live.listen ("mcp:git/git_changes?" ++ Encode.encode 0 arguments) toMsg


{-| Local branches with commits the current branch lacks, only those named or under a prefix when asked: how many commits, the commit they forked from it at, and the files they change since then.

Only reads.
Arguments (Encode.object):
    prefix : string (optional) - Only branches whose name starts with it, such as teaide/
    branches : array (optional) - Only these branches, by name
Example answer (Decode.Value):
    {"branch":"main","incoming":[]}
-}
gitIncoming : Encode.Value -> Task String Decode.Value
gitIncoming arguments =
    Elm.Kernel.Agent.call "git.git_incoming" arguments


{-| Live data of gitIncoming: it arrives again whenever it changes.
-}
gitIncomingFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitIncomingFeed arguments toMsg =
    Live.listen ("mcp:git/git_incoming?" ++ Encode.encode 0 arguments) toMsg


{-| What merging a branch into the current one brings: the commit they forked at, the files the branch changes since then, and each file as there and as on the branch.

Only reads.
Arguments (Encode.object):
    branch : string - The branch to bring in
-}
gitPreview : Encode.Value -> Task String Decode.Value
gitPreview arguments =
    Elm.Kernel.Agent.call "git.git_preview" arguments


{-| Live data of gitPreview: it arrives again whenever it changes.
-}
gitPreviewFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitPreviewFeed arguments toMsg =
    Live.listen ("mcp:git/git_preview?" ++ Encode.encode 0 arguments) toMsg


{-| Stage one hunk of a file's unstaged changes (git apply --cached).

Changes data: a person confirms the call.
Arguments (Encode.object):
    path : string - Path from the project root
    index : integer - The hunk's index in git_hunks, from 0
    header : string (optional) - The hunk's header as git_hunks gave it; refused as stale when it changed
-}
gitStageHunk : Encode.Value -> Task String Decode.Value
gitStageHunk arguments =
    Elm.Kernel.Agent.call "git.git_stage_hunk" arguments


{-| Take one hunk of a file's staged changes out of the index (git apply --cached --reverse).

Changes data: a person confirms the call.
Arguments (Encode.object):
    path : string - Path from the project root
    index : integer - The hunk's index in git_hunks, from 0
    header : string (optional) - The hunk's header as git_hunks gave it; refused as stale when it changed
-}
gitUnstageHunk : Encode.Value -> Task String Decode.Value
gitUnstageHunk arguments =
    Elm.Kernel.Agent.call "git.git_unstage_hunk" arguments


{-| Drop one hunk of a file's unstaged changes from the working tree; the file goes to the trash in .teaide/trash first.

Changes data: a person confirms the call.
Arguments (Encode.object):
    path : string - Path from the project root
    index : integer - The hunk's index in git_hunks, from 0
    header : string (optional) - The hunk's header as git_hunks gave it; refused as stale when it changed
-}
gitDiscardHunk : Encode.Value -> Task String Decode.Value
gitDiscardHunk arguments =
    Elm.Kernel.Agent.call "git.git_discard_hunk" arguments


{-| Gutter marks for an editor: the lines of a file added, modified or deleted against the index.

Only reads.
Arguments (Encode.object):
    path : string - Path from the project root
-}
gitLineChanges : Encode.Value -> Task String Decode.Value
gitLineChanges arguments =
    Elm.Kernel.Agent.call "git.git_line_changes" arguments


{-| Live data of gitLineChanges: it arrives again whenever it changes.
-}
gitLineChangesFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitLineChangesFeed arguments toMsg =
    Live.listen ("mcp:git/git_line_changes?" ++ Encode.encode 0 arguments) toMsg


{-| Add files to the index (git add).

Changes data: a person confirms the call.
Arguments (Encode.object):
    paths : string - Paths from the project root: a JSON array of strings or one path per line
-}
gitStage : Encode.Value -> Task String Decode.Value
gitStage arguments =
    Elm.Kernel.Agent.call "git.git_stage" arguments


{-| Take files out of the index without touching the working tree.

Changes data: a person confirms the call.
Arguments (Encode.object):
    paths : string - Paths from the project root: a JSON array of strings or one path per line
-}
gitUnstage : Encode.Value -> Task String Decode.Value
gitUnstage arguments =
    Elm.Kernel.Agent.call "git.git_unstage" arguments


{-| Drop the working tree's changes; the current files go to the trash in .teaide/trash first.

Changes data: a person confirms the call.
Arguments (Encode.object):
    paths : string - Paths from the project root: a JSON array of strings or one path per line
-}
gitDiscard : Encode.Value -> Task String Decode.Value
gitDiscard arguments =
    Elm.Kernel.Agent.call "git.git_discard" arguments


{-| Commit the index with a message; amend rewrites the last commit (an empty message keeps its message), signoff adds a Signed-off-by line.

Changes data: a person confirms the call.
Arguments (Encode.object):
    message : string - The commit message
    amend : boolean (optional) - true to rewrite the last commit instead of adding one
    signoff : boolean (optional) - true to add a Signed-off-by line
-}
gitCommit : Encode.Value -> Task String Decode.Value
gitCommit arguments =
    Elm.Kernel.Agent.call "git.git_commit" arguments


{-| Switch to a branch.

Changes data: a person confirms the call.
Arguments (Encode.object):
    branch : string - The branch name
-}
gitCheckout : Encode.Value -> Task String Decode.Value
gitCheckout arguments =
    Elm.Kernel.Agent.call "git.git_checkout" arguments


{-| Create a branch at the current commit and switch to it.

Changes data: a person confirms the call.
Arguments (Encode.object):
    name : string - The new branch name
-}
gitCreateBranch : Encode.Value -> Task String Decode.Value
gitCreateBranch arguments =
    Elm.Kernel.Agent.call "git.git_create_branch" arguments


{-| Create a branch without switching to it, at a commit or at the current one.

Changes data: a person confirms the call.
Arguments (Encode.object):
    name : string - The new branch name
    from : string (optional) - Where it starts: a commit, branch or tag; HEAD by default
-}
gitBranchCreate : Encode.Value -> Task String Decode.Value
gitBranchCreate arguments =
    Elm.Kernel.Agent.call "git.git_branch_create" arguments


{-| Delete a local branch; force deletes it even when its commits are merged nowhere.

Changes data: a person confirms the call.
Arguments (Encode.object):
    name : string - The branch name
    force : boolean (optional) - true to delete an unmerged branch
-}
gitBranchDelete : Encode.Value -> Task String Decode.Value
gitBranchDelete arguments =
    Elm.Kernel.Agent.call "git.git_branch_delete" arguments


{-| Rename a branch, the current one by default.

Changes data: a person confirms the call.
Arguments (Encode.object):
    name : string (optional) - The branch to rename; the current one by default
    to : string - The new name
-}
gitBranchRename : Encode.Value -> Task String Decode.Value
gitBranchRename arguments =
    Elm.Kernel.Agent.call "git.git_branch_rename" arguments


{-| Merge a branch into the current one; conflicts stop it with merge_conflict until they are resolved.

Changes data: a person confirms the call.
Arguments (Encode.object):
    branch : string - The branch or commit to merge
-}
gitMerge : Encode.Value -> Task String Decode.Value
gitMerge arguments =
    Elm.Kernel.Agent.call "git.git_merge" arguments


{-| Replay the current branch's commits onto another; conflicts stop it with merge_conflict until they are resolved.

Changes data: a person confirms the call.
Arguments (Encode.object):
    onto : string - The branch or commit to rebase onto
-}
gitRebase : Encode.Value -> Task String Decode.Value
gitRebase arguments =
    Elm.Kernel.Agent.call "git.git_rebase" arguments


{-| The merge or rebase in progress and its conflicted files, with how many conflict regions each holds.

Only reads.
Arguments (Encode.object):
    none
Example answer (Decode.Value):
    {"operation":"none","files":[]}
-}
gitConflicts : Encode.Value -> Task String Decode.Value
gitConflicts arguments =
    Elm.Kernel.Agent.call "git.git_conflicts" arguments


{-| Live data of gitConflicts: it arrives again whenever it changes.
-}
gitConflictsFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitConflictsFeed arguments toMsg =
    Live.listen ("mcp:git/git_conflicts?" ++ Encode.encode 0 arguments) toMsg


{-| Resolve a conflicted file: take ours, theirs, or both sides of every region, or mark it resolved after editing it by hand; then stage it.

Changes data: a person confirms the call.
Arguments (Encode.object):
    path : string - Path from the project root
    choice : string - ours, theirs, both or resolved
-}
gitResolve : Encode.Value -> Task String Decode.Value
gitResolve arguments =
    Elm.Kernel.Agent.call "git.git_resolve" arguments


{-| Go on with the merge or rebase in progress once its conflicts are resolved.

Changes data: a person confirms the call.
Arguments (Encode.object):
    none
-}
gitContinue : Encode.Value -> Task String Decode.Value
gitContinue arguments =
    Elm.Kernel.Agent.call "git.git_continue" arguments


{-| Give up the merge or rebase in progress and go back to where it started.

Changes data: a person confirms the call.
Arguments (Encode.object):
    none
-}
gitAbort : Encode.Value -> Task String Decode.Value
gitAbort arguments =
    Elm.Kernel.Agent.call "git.git_abort" arguments


{-| Download the remotes' new commits and branches (git fetch --all --prune).

Changes data: a person confirms the call.
Arguments (Encode.object):
    none
-}
gitFetch : Encode.Value -> Task String Decode.Value
gitFetch arguments =
    Elm.Kernel.Agent.call "git.git_fetch" arguments


{-| Fetch the upstream and merge it into the current branch; conflicts stop it with merge_conflict.

Changes data: a person confirms the call.
Arguments (Encode.object):
    none
-}
gitPull : Encode.Value -> Task String Decode.Value
gitPull arguments =
    Elm.Kernel.Agent.call "git.git_pull" arguments


{-| Push the current branch to its upstream; a branch without one is published to origin (or the only remote) and tracks it.

Changes data: a person confirms the call.
Arguments (Encode.object):
    none
-}
gitPush : Encode.Value -> Task String Decode.Value
gitPush arguments =
    Elm.Kernel.Agent.call "git.git_push" arguments


{-| The remotes with the URL each fetches from.

Only reads.
Arguments (Encode.object):
    none
Example answer (Decode.Value):
    {"remotes":[]}
-}
gitRemotes : Encode.Value -> Task String Decode.Value
gitRemotes arguments =
    Elm.Kernel.Agent.call "git.git_remotes" arguments


{-| Live data of gitRemotes: it arrives again whenever it changes.
-}
gitRemotesFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitRemotesFeed arguments toMsg =
    Live.listen ("mcp:git/git_remotes?" ++ Encode.encode 0 arguments) toMsg


{-| Fetch a pull request's head (refs/pull/N/head) from a remote into a local branch and switch to it, as gh pr checkout does.

Changes data: a person confirms the call.
Arguments (Encode.object):
    number : integer - The pull request number
    branch : string - The pull request's head branch; the local branch is pr/<number>/<branch>, so it never resets one of yours
    remote : string (optional) - The remote to fetch from; origin, else the only remote
-}
gitCheckoutPullRequest : Encode.Value -> Task String Decode.Value
gitCheckoutPullRequest arguments =
    Elm.Kernel.Agent.call "git.git_checkout_pull_request" arguments


{-| The tags, newest first, with the commit each points at.

Only reads.
Arguments (Encode.object):
    none
Example answer (Decode.Value):
    {"tags":[]}
-}
gitTags : Encode.Value -> Task String Decode.Value
gitTags arguments =
    Elm.Kernel.Agent.call "git.git_tags" arguments


{-| Live data of gitTags: it arrives again whenever it changes.
-}
gitTagsFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitTagsFeed arguments toMsg =
    Live.listen ("mcp:git/git_tags?" ++ Encode.encode 0 arguments) toMsg


{-| Tag a commit, the current one by default; a message makes an annotated tag.

Changes data: a person confirms the call.
Arguments (Encode.object):
    name : string - The tag name
    hash : string (optional) - The commit to tag; HEAD by default
    message : string (optional) - A message, for an annotated tag
-}
gitTagCreate : Encode.Value -> Task String Decode.Value
gitTagCreate arguments =
    Elm.Kernel.Agent.call "git.git_tag_create" arguments


{-| The commit graph of every branch and tag, newest first, each commit with its parents and the lane it is drawn in.

Only reads.
Arguments (Encode.object):
    limit : integer (optional) - How many commits, 100 by default
Example answer (Decode.Value):
    {"commits":[{"hash":"4d5a49d","parents":["dbae874"],"refs":["HEAD","main"],"author":"Tester","date":"3 days ago","subject":"Track the CLI stand-in, the dialects and the regression runner","lane":0},{"hash":"dbae874","parents":[],"refs":[],"author":"Tester","date":"3 days ago","subject":"Start","lane":0}]}
-}
gitGraph : Encode.Value -> Task String Decode.Value
gitGraph arguments =
    Elm.Kernel.Agent.call "git.git_graph" arguments


{-| Live data of gitGraph: it arrives again whenever it changes.
-}
gitGraphFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitGraphFeed arguments toMsg =
    Live.listen ("mcp:git/git_graph?" ++ Encode.encode 0 arguments) toMsg


{-| Files that change often and are large, where bugs and conflicts gather: the commits that touched each file (churn), its lines now, and score = commits × lines, highest first.

Only reads.
Arguments (Encode.object):
    since : string (optional) - How far back, as git understands it (e.g. 1.year, 6.months); all history by default
    limit : integer (optional) - How many files, 25 by default
Example answer (Decode.Value):
    {"files":[{"path":"bin/sqlgg","commits":1,"lines":99,"score":99},{"path":"test/out/users.xml","commits":1,"lines":27,"score":27}]}
-}
gitHotspots : Encode.Value -> Task String Decode.Value
gitHotspots arguments =
    Elm.Kernel.Agent.call "git.git_hotspots" arguments


{-| Live data of gitHotspots: it arrives again whenever it changes.
-}
gitHotspotsFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitHotspotsFeed arguments toMsg =
    Live.listen ("mcp:git/git_hotspots?" ++ Encode.encode 0 arguments) toMsg


{-| Where work happens, month by month: the files changed in the most commits over the period, each with its commits per month (counts line up with months, oldest first, every month of the period included) and its total.

Only reads.
Arguments (Encode.object):
    since : string (optional) - How far back, as git understands it (e.g. 6.months, 2.years); 1.year by default
    limit : integer (optional) - How many files, 12 by default
Example answer (Decode.Value):
    {"months":["2026-11"],"files":[{"path":".gitignore","total":1,"counts":[1]},{"path":"README.md","total":1,"counts":[1]}]}
-}
gitChurn : Encode.Value -> Task String Decode.Value
gitChurn arguments =
    Elm.Kernel.Agent.call "git.git_churn" arguments


{-| Live data of gitChurn: it arrives again whenever it changes.
-}
gitChurnFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitChurnFeed arguments toMsg =
    Live.listen ("mcp:git/git_churn?" ++ Encode.encode 0 arguments) toMsg


{-| The commits that changed a file, newest first, following renames.

Only reads.
Arguments (Encode.object):
    path : string - Path from the project root
    limit : integer (optional) - How many commits, 50 by default
-}
gitFileHistory : Encode.Value -> Task String Decode.Value
gitFileHistory arguments =
    Elm.Kernel.Agent.call "git.git_file_history" arguments


{-| Live data of gitFileHistory: it arrives again whenever it changes.
-}
gitFileHistoryFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitFileHistoryFeed arguments toMsg =
    Live.listen ("mcp:git/git_file_history?" ++ Encode.encode 0 arguments) toMsg


{-| Two commits compared: the files that differ, or with a path that file as in each.

Only reads.
Arguments (Encode.object):
    from : string - The older commit, branch or tag
    to : string - The newer commit, branch or tag
    path : string (optional) - One file to compare
-}
gitCompare : Encode.Value -> Task String Decode.Value
gitCompare arguments =
    Elm.Kernel.Agent.call "git.git_compare" arguments


{-| Live data of gitCompare: it arrives again whenever it changes.
-}
gitCompareFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitCompareFeed arguments toMsg =
    Live.listen ("mcp:git/git_compare?" ++ Encode.encode 0 arguments) toMsg


{-| Put uncommitted changes aside (git stash).

Changes data: a person confirms the call.
Arguments (Encode.object):
    none
-}
gitStash : Encode.Value -> Task String Decode.Value
gitStash arguments =
    Elm.Kernel.Agent.call "git.git_stash" arguments


{-| Bring back the latest changes put aside (git stash pop).

Changes data: a person confirms the call.
Arguments (Encode.object):
    none
-}
gitStashPop : Encode.Value -> Task String Decode.Value
gitStashPop arguments =
    Elm.Kernel.Agent.call "git.git_stash_pop" arguments


{-| Who last changed each line of a file, and in which commit.

Only reads.
Arguments (Encode.object):
    path : string - Path from the project root
-}
gitBlame : Encode.Value -> Task String Decode.Value
gitBlame arguments =
    Elm.Kernel.Agent.call "git.git_blame" arguments


{-| Live data of gitBlame: it arrives again whenever it changes.
-}
gitBlameFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitBlameFeed arguments toMsg =
    Live.listen ("mcp:git/git_blame?" ++ Encode.encode 0 arguments) toMsg


{-| Who owns a path: the CODEOWNERS file GitHub reads (.github/, the root, then docs/), its rules in file order and the lines GitHub skips, the owners of the path by the last matching rule, and the ten most active authors under the path by lines added and removed (all history, no merges).

Only reads.
Arguments (Encode.object):
    path : string (optional) - A file or directory from the project root; the whole repository by default
Example answer (Decode.Value):
    {"file":null,"rules":[],"problems":[],"path":"","owners":[],"rule":null,"authors":[{"name":"Tester","email":"tester@example.com","commits":2,"added":212,"removed":0}]}
-}
gitOwners : Encode.Value -> Task String Decode.Value
gitOwners arguments =
    Elm.Kernel.Agent.call "git.git_owners" arguments


{-| Live data of gitOwners: it arrives again whenever it changes.
-}
gitOwnersFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitOwnersFeed arguments toMsg =
    Live.listen ("mcp:git/git_owners?" ++ Encode.encode 0 arguments) toMsg


{-| A commit: author, date, subject, parents and the files it changed.

Only reads.
Arguments (Encode.object):
    hash : string - A commit hash or reference
-}
gitShow : Encode.Value -> Task String Decode.Value
gitShow arguments =
    Elm.Kernel.Agent.call "git.git_show" arguments


{-| Live data of gitShow: it arrives again whenever it changes.
-}
gitShowFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitShowFeed arguments toMsg =
    Live.listen ("mcp:git/git_show?" ++ Encode.encode 0 arguments) toMsg


-- Typed answers


{-| What gitStatus answers.
-}
type alias GitStatus =
    { branch : String
    , head : String
    , upstream : Maybe GitStatusUpstream
    , files : List GitStatusFile
    }


{-| A part of what gitStatus answers.
-}
type alias GitStatusUpstream =
    { name : String
    , state : String
    , ahead : Int
    , behind : Int
    }


{-| A part of what gitStatus answers.
-}
type alias GitStatusFile =
    { path : String
    , status : String
    , staged : String
    }


{-| What gitStatus answers, as a Feed that arrives again whenever it changes.
-}
gitStatusLive : Encode.Value -> (Feed GitStatus -> msg) -> Sub msg
gitStatusLive typedArguments typedToMsg =
    gitStatusFeed typedArguments (\typedValue -> typedToMsg (Feed.decode gitStatusDecoder typedValue))


{-| Calls gitStatus once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
gitStatusOnce : Encode.Value -> (Feed GitStatus -> msg) -> Cmd msg
gitStatusOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered gitStatusDecoder typedAnswer)) (gitStatus typedArguments)


{-| What gitLog answers.
-}
type alias GitLog =
    { commits : List GitLogCommit
    }


{-| A part of what gitLog answers.
-}
type alias GitLogCommit =
    { hash : String
    , author : String
    , date : String
    , subject : String
    , refs : List String
    }


{-| What gitLog answers, as a Feed that arrives again whenever it changes.
-}
gitLogLive : Encode.Value -> (Feed GitLog -> msg) -> Sub msg
gitLogLive typedArguments typedToMsg =
    gitLogFeed typedArguments (\typedValue -> typedToMsg (Feed.decode gitLogDecoder typedValue))


{-| Calls gitLog once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
gitLogOnce : Encode.Value -> (Feed GitLog -> msg) -> Cmd msg
gitLogOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered gitLogDecoder typedAnswer)) (gitLog typedArguments)


{-| What gitDiff answers.
-}
type alias GitDiff =
    { path : String
    , language : String
    , before : String
    , after : String
    }


{-| What gitDiff answers, as a Feed that arrives again whenever it changes.
-}
gitDiffLive : Encode.Value -> (Feed GitDiff -> msg) -> Sub msg
gitDiffLive typedArguments typedToMsg =
    gitDiffFeed typedArguments (\typedValue -> typedToMsg (Feed.decode gitDiffDecoder typedValue))


{-| Calls gitDiff once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
gitDiffOnce : Encode.Value -> (Feed GitDiff -> msg) -> Cmd msg
gitDiffOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered gitDiffDecoder typedAnswer)) (gitDiff typedArguments)


{-| What gitBranches answers.
-}
type alias GitBranches =
    { current : String
    , branches : List String
    , remotes : List String
    }


{-| What gitBranches answers, as a Feed that arrives again whenever it changes.
-}
gitBranchesLive : Encode.Value -> (Feed GitBranches -> msg) -> Sub msg
gitBranchesLive typedArguments typedToMsg =
    gitBranchesFeed typedArguments (\typedValue -> typedToMsg (Feed.decode gitBranchesDecoder typedValue))


{-| Calls gitBranches once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
gitBranchesOnce : Encode.Value -> (Feed GitBranches -> msg) -> Cmd msg
gitBranchesOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered gitBranchesDecoder typedAnswer)) (gitBranches typedArguments)


{-| What gitDiffStaged answers.
-}
type alias GitDiffStaged =
    { path : String
    , language : String
    , before : String
    , after : String
    }


{-| What gitDiffStaged answers, as a Feed that arrives again whenever it changes.
-}
gitDiffStagedLive : Encode.Value -> (Feed GitDiffStaged -> msg) -> Sub msg
gitDiffStagedLive typedArguments typedToMsg =
    gitDiffStagedFeed typedArguments (\typedValue -> typedToMsg (Feed.decode gitDiffStagedDecoder typedValue))


{-| Calls gitDiffStaged once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
gitDiffStagedOnce : Encode.Value -> (Feed GitDiffStaged -> msg) -> Cmd msg
gitDiffStagedOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered gitDiffStagedDecoder typedAnswer)) (gitDiffStaged typedArguments)


{-| What gitHunks answers.
-}
type alias GitHunks =
    { path : String
    , staged : Bool
    , hunks : List GitHunksHunk
    }


{-| A part of what gitHunks answers.
-}
type alias GitHunksHunk =
    { index : Int
    , header : String
    , oldStart : Int
    , oldLines : Int
    , newStart : Int
    , newLines : Int
    , lines : List GitHunksHunkLine
    }


{-| A part of what gitHunks answers.
-}
type alias GitHunksHunkLine =
    { kind : String
    , text : String
    }


{-| What gitHunks answers, as a Feed that arrives again whenever it changes.
-}
gitHunksLive : Encode.Value -> (Feed GitHunks -> msg) -> Sub msg
gitHunksLive typedArguments typedToMsg =
    gitHunksFeed typedArguments (\typedValue -> typedToMsg (Feed.decode gitHunksDecoder typedValue))


{-| Calls gitHunks once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
gitHunksOnce : Encode.Value -> (Feed GitHunks -> msg) -> Cmd msg
gitHunksOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered gitHunksDecoder typedAnswer)) (gitHunks typedArguments)


{-| What gitChanges answers.
-}
type alias GitChanges =
    { branch : String
    , files : List GitChangesFile
    }


{-| A part of what gitChanges answers.
-}
type alias GitChangesFile =
    { path : String
    , status : String
    , staged : Maybe GitChangesFileStaged
    , unstaged : Maybe GitChangesFileUnstaged
    }


{-| A part of what gitChanges answers.
-}
type alias GitChangesFileStaged =
    { hunks : List GitChangesFileStagedHunk
    , texts : GitChangesFileStagedTexts
    }


{-| A part of what gitChanges answers.
-}
type alias GitChangesFileStagedHunk =
    { index : Int
    , header : String
    , oldStart : Int
    , oldLines : Int
    , newStart : Int
    , newLines : Int
    , lines : List GitChangesFileStagedHunkLine
    }


{-| A part of what gitChanges answers.
-}
type alias GitChangesFileStagedHunkLine =
    { kind : String
    , text : String
    }


{-| A part of what gitChanges answers.
-}
type alias GitChangesFileStagedTexts =
    { tag : String
    , before : Maybe String
    , after : Maybe String
    }


{-| A part of what gitChanges answers.
-}
type alias GitChangesFileUnstaged =
    { hunks : List GitChangesFileUnstagedHunk
    , texts : GitChangesFileUnstagedTexts
    }


{-| A part of what gitChanges answers.
-}
type alias GitChangesFileUnstagedHunk =
    { index : Int
    , header : String
    , oldStart : Int
    , oldLines : Int
    , newStart : Int
    , newLines : Int
    , lines : List GitChangesFileUnstagedHunkLine
    }


{-| A part of what gitChanges answers.
-}
type alias GitChangesFileUnstagedHunkLine =
    { kind : String
    , text : String
    }


{-| A part of what gitChanges answers.
-}
type alias GitChangesFileUnstagedTexts =
    { tag : String
    , before : Maybe String
    , after : Maybe String
    }


{-| What gitChanges answers, as a Feed that arrives again whenever it changes.
-}
gitChangesLive : Encode.Value -> (Feed GitChanges -> msg) -> Sub msg
gitChangesLive typedArguments typedToMsg =
    gitChangesFeed typedArguments (\typedValue -> typedToMsg (Feed.decode gitChangesDecoder typedValue))


{-| Calls gitChanges once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
gitChangesOnce : Encode.Value -> (Feed GitChanges -> msg) -> Cmd msg
gitChangesOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered gitChangesDecoder typedAnswer)) (gitChanges typedArguments)
