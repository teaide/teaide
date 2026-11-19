module PullRequestReview exposing (main)

{-| GitHub's pull requests on their own: the list with filters, then a pull request's conversation, commits, checks and files changed with review threads, the review, merge and local checkout.
-}

import Agent
import Git
import GitHubKit
import Github
import Live
import Teaide
import Widget


main : Live.Program GitHubKit.Model GitHubKit.Msg (Widget.Widget GitHubKit.Msg)
main =
    GitHubKit.program
        { start = GitHubKit.PullList
        , scope = GitHubKit.Alone "PR review"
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
            , open = Teaide.openFile
            }
        }
