module GitHubApp exposing (main)

{-| GitHub: its pull requests first, then everything else of the repository, through GitHub's official MCP server.
-}

import Agent
import Git
import GitHubKit
import Github
import Live
import Widget


main : Live.Program GitHubKit.Model GitHubKit.Msg (Widget.Widget GitHubKit.Msg)
main =
    GitHubKit.program
        { start = GitHubKit.PullList
        , scope = GitHubKit.Alone "Pull requests"
        , calls =
            { github =
                \tool ->
                    case tool of
                        "add_issue_comment" ->
                            Github.addIssueComment

                        "issue_write" ->
                            Github.issueWrite

                        "pull_request_review_write" ->
                            Github.pullRequestReviewWrite

                        "add_comment_to_pending_review" ->
                            Github.addCommentToPendingReview

                        "add_reply_to_pull_request_comment" ->
                            Github.addReplyToPullRequestComment

                        "merge_pull_request" ->
                            Github.mergePullRequest

                        "create_pull_request" ->
                            Github.createPullRequest

                        "update_pull_request" ->
                            Github.updatePullRequest

                        _ ->
                            \_ -> Agent.fail ("unknown_tool " ++ tool)
            , watch =
                \tool ->
                    case tool of
                        "get_me" ->
                            Github.getMeFeed

                        "search_repositories" ->
                            Github.searchRepositoriesFeed

                        "list_branches" ->
                            Github.listBranchesFeed

                        "list_label" ->
                            Github.listLabelFeed

                        "list_repository_collaborators" ->
                            Github.listRepositoryCollaboratorsFeed

                        "list_pull_requests" ->
                            Github.listPullRequestsFeed

                        "search_pull_requests" ->
                            Github.searchPullRequestsFeed

                        "pull_request_read" ->
                            Github.pullRequestReadFeed

                        _ ->
                            \_ _ -> Sub.none
            , git =
                \tool ->
                    case tool of
                        "git_checkout_pull_request" ->
                            Git.gitCheckoutPullRequest

                        _ ->
                            \_ -> Agent.fail ("unknown_tool " ++ tool)
            , gitWatch =
                \tool ->
                    case tool of
                        "git_remotes" ->
                            Git.gitRemotesFeed

                        "git_status" ->
                            Git.gitStatusFeed

                        _ ->
                            \_ _ -> Sub.none
            , open = \_ -> Agent.fail "unknown_tool open"
            }
        }
