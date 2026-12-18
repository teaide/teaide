module GitHubApp exposing (main)

{-| GitHub: what the app brings and how to start; agents in any chat use its tools.
-}

import Live
import Widget exposing (Widget)


main : Live.Program () () (Widget ())
main =
    Live.program
        { init = ( (), Cmd.none )
        , update = \_ model -> ( model, Cmd.none )
        , view = \_ -> view
        , subscriptions = \_ -> Sub.none
        }


view : Widget ()
view =
    Widget.panel "GitHub"
        [ Widget.markdown "Issues, pull requests, reviews, Actions runs and code search in your repositories, as you. Built on GitHub's official MCP server, which GitHub runs at api.githubcopilot.com; you give it a personal access token of your own."
        , Widget.markdown "Give it a token once: create a fine-grained personal access token on github.com (Settings, Developer settings) with the repositories and permissions you want, then set GITHUB_PERSONAL_ACCESS_TOKEN in Integrations. It is kept in this app's own folder on this machine."
        , Widget.markdown "Then ask in any chat, for example: *what pull requests are waiting for my review?* Agents' changes through it still ask you."
        ]
