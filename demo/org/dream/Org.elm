module Org exposing (layer)

{-| The Dream team's organization layer: what every member gets over the starter, whatever their role. The handbook, the people and the team's board as documents on the rail, a header menu for the team, and palette commands for each.
-}

import Action exposing (Action(..), Ref(..))
import Desktop exposing (Grid(..), HeaderItem(..), Mark(..), Shows(..), When(..))
import Layer
import Widget


layer : Layer.Layer msg
layer =
    Layer.make "Dream team"
        (\_ desktop ->
            let
                views =
                    [ { id = "handbook", title = "Handbook", icon = Widget.DocumentIcon, mark = Unmarked, shows = Opens (Hosted "Handbook") }
                    , { id = "people", title = "People", icon = Widget.UserIcon, mark = Unmarked, shows = WidgetNamed "People" }
                    , { id = "team-board", title = "Team board", icon = Widget.TableIcon, mark = Unmarked, shows = Opens (Hosted "TeamBoard") }
                    ]

                menu =
                    Menu
                        { id = "team"
                        , icon = Widget.UserIcon
                        , text = "Dream team"
                        , items = [ ( "Handbook", Open (Hosted "Handbook") ), ( "People", Show "people" ), ( "Team board", Open (Hosted "TeamBoard") ) ]
                        }

                header =
                    List.concatMap
                        (\item ->
                            case item of
                                CommandCentre ->
                                    [ menu, item ]

                                _ ->
                                    [ item ]
                        )
                        desktop.header

                tabbed dock =
                    case dock.grid of
                        Just (Stack before shown after) ->
                            { dock | grid = Just (Stack before shown (after ++ [ "people" ])) }

                        _ ->
                            dock

                railed layout =
                    let
                        frame =
                            layout.frame
                    in
                    { layout | frame = { frame | foot = "handbook" :: "team-board" :: frame.foot, right = tabbed frame.right } }
            in
            List.foldl Layer.addCommand
                { desktop | views = desktop.views ++ views, header = header, layouts = List.map railed desktop.layouts }
                [ { id = "team-handbook", title = "Open the team's handbook", run = Open (Hosted "Handbook"), when = Always }
                , { id = "team-people", title = "Show who owns what", run = Show "people", when = Always }
                , { id = "team-board", title = "Open the team's board", run = Open (Hosted "TeamBoard"), when = Always }
                ]
        )
