module GitLabApp exposing (main)

{-| GitLab: what the app brings and how to start; agents in any chat use its tools.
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
    Widget.panel "GitLab"
        [ Widget.markdown "Merge requests, issues, work items, pipelines and repository search on gitlab.com, as you. Built on the MCP server GitLab runs at gitlab.com."
        , Widget.markdown "Sign in once: open Integrations, find GitLab and press Connect. You sign in on gitlab.com as yourself; the tokens stay in this app's own folder on this machine. Your group's owner may have to allow MCP access first."
        , Widget.markdown "Then ask in any chat, for example: *why did the last pipeline on main fail?* Agents' changes through it still ask you."
        ]
