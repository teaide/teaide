module GitHubWorkspace exposing (main)

{-| All of GitHub for the project's repository: home, code, issues, pull requests, Actions, releases, discussions, the project board, notifications and search. The calls are the official GitHub MCP server's tools by name, so this runs on the demo server and on github.com alike.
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
        { start = GitHubKit.Home
        , scope = GitHubKit.Workspace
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

                        "actions_run_trigger" ->
                            Github.actionsRunTrigger

                        "dismiss_notification" ->
                            Github.dismissNotification

                        "mark_all_notifications_read" ->
                            Github.markAllNotificationsRead

                        "discussion_comment_write" ->
                            Github.discussionCommentWrite

                        "projects_write" ->
                            Github.projectsWrite

                        _ ->
                            \_ -> Agent.fail ("unknown_tool " ++ tool)
            , watch =
                \tool ->
                    case tool of
                        "get_me" ->
                            Github.getMeFeed

                        "search_repositories" ->
                            Github.searchRepositoriesFeed

                        "get_file_contents" ->
                            Github.getFileContentsFeed

                        "get_repository_tree" ->
                            Github.getRepositoryTreeFeed

                        "list_branches" ->
                            Github.listBranchesFeed

                        "list_tags" ->
                            Github.listTagsFeed

                        "list_commits" ->
                            Github.listCommitsFeed

                        "list_releases" ->
                            Github.listReleasesFeed

                        "list_issues" ->
                            Github.listIssuesFeed

                        "search_issues" ->
                            Github.searchIssuesFeed

                        "list_label" ->
                            Github.listLabelFeed

                        "list_repository_collaborators" ->
                            Github.listRepositoryCollaboratorsFeed

                        "issue_read" ->
                            Github.issueReadFeed

                        "list_pull_requests" ->
                            Github.listPullRequestsFeed

                        "search_pull_requests" ->
                            Github.searchPullRequestsFeed

                        "pull_request_read" ->
                            Github.pullRequestReadFeed

                        "actions_list" ->
                            Github.actionsListFeed

                        "actions_get" ->
                            Github.actionsGetFeed

                        "get_job_logs" ->
                            Github.getJobLogsFeed

                        "list_discussions" ->
                            Github.listDiscussionsFeed

                        "list_discussion_categories" ->
                            Github.listDiscussionCategoriesFeed

                        "get_discussion" ->
                            Github.getDiscussionFeed

                        "get_discussion_comments" ->
                            Github.getDiscussionCommentsFeed

                        "projects_list" ->
                            Github.projectsListFeed

                        "list_notifications" ->
                            Github.listNotificationsFeed

                        "search_code" ->
                            Github.searchCodeFeed

                        _ ->
                            \_ _ -> Sub.none
            , git =
                \tool ->
                    case tool of
                        "git_checkout_pull_request" ->
                            Git.gitCheckoutPullRequest

                        "git_tag_create" ->
                            Git.gitTagCreate

                        _ ->
                            \_ -> Agent.fail ("unknown_tool " ++ tool)
            , gitWatch =
                \tool ->
                    case tool of
                        "git_remotes" ->
                            Git.gitRemotesFeed

                        "git_status" ->
                            Git.gitStatusFeed

                        "git_blame" ->
                            Git.gitBlameFeed

                        _ ->
                            \_ _ -> Sub.none
            , open = Teaide.openFile
            }
        }
