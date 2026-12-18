module AtlassianApp exposing (main)

{-| Jira and Confluence: jira issues and Confluence pages, searchable and writable from any chat. Its page, connecting and first screen are the Store's; agents in any chat use its tools.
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
    Widget.panel "Jira and Confluence"
        [ Widget.markdown "Jira issues and Confluence pages, searchable and writable from any chat."
        , Widget.markdown "Ask about it in any chat. Agents' changes through it still ask you."
        ]
