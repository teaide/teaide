module Home exposing (main)

import Live
import Widget


main : Live.Program () Never (Widget.Widget Never)
main =
    Live.program
        { init = ( (), Cmd.none )
        , update = \message _ -> never message
        , view = view
        , subscriptions = \_ -> Sub.none
        }


view : () -> Widget.Widget Never
view _ =
    let
        place name x y width height =
            { id = name, x = x, y = y, width = width, height = height, body = Widget.embed name }
    in
    Widget.screen "Главная"
        (Widget.canvas
            [ place "Explorer" 0 0 320 600
            , place "Editor" 360 0 760 600
            , place "Changes" 1160 0 560 600
            , place "Sprint" 0 640 560 420
            , place "Release" 600 640 520 420
            , place "Incident" 1160 640 560 420
            , place "Standup" 0 1100 560 380
            , place "Metrics" 600 1100 1120 380
            ]
            [ { from = "Explorer", to = "Editor", label = "открыть файл" }
            , { from = "Sprint", to = "Release", label = "готовые задачи" }
            , { from = "Incident", to = "Changes", label = "исправление" }
            , { from = "Changes", to = "Release", label = "в релиз" }
            , { from = "Standup", to = "Sprint", label = "план дня" }
            , { from = "Metrics", to = "Incident", label = "алерт" }
            ]
        )
