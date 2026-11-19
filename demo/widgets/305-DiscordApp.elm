module DiscordApp exposing (main)

import Live
import Widget


main : Live.Program () () (Widget.Widget ())
main =
    Live.program
        { init = ( (), Cmd.none )
        , update = \_ model -> ( model, Cmd.none )
        , view =
            \_ ->
                Widget.screen "Discord"
                    (Widget.page
                        { title = "Discord"
                        , subtitle = "The community server: channels, messages and members"
                        , actions = []
                        , body = Widget.tabs [ ( "Channels", Widget.embed "DiscordChannels" ), ( "Members", Widget.embed "DiscordMembers" ) ]
                        }
                    )
        , subscriptions = \_ -> Sub.none
        }
