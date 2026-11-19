module ActionsRuns exposing (main)

{-| GitHub Actions on their own: workflow runs with status, workflow and branch filters, a run's jobs and the log of each step, artifacts, re-run and cancel.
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
        { start = GitHubKit.RunList
        , scope = GitHubKit.Alone "Actions runs"
        , calls =
            { github =
                \tool ->
                    case tool of
                        "actions_run_trigger" ->
                            Github.actionsRunTrigger

                        _ ->
                            \_ -> Agent.fail ("unknown_tool " ++ tool)
            , watch =
                \tool ->
                    case tool of
                        "get_me" ->
                            Github.getMeFeed

                        "search_repositories" ->
                            Github.searchRepositoriesFeed

                        "actions_list" ->
                            Github.actionsListFeed

                        "actions_get" ->
                            Github.actionsGetFeed

                        "get_job_logs" ->
                            Github.getJobLogsFeed

                        _ ->
                            \_ _ -> Sub.none
            , git = \tool -> \_ -> Agent.fail ("unknown_tool " ++ tool)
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
