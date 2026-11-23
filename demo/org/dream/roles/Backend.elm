module Backend exposing (layer)

{-| The backend role of the Dream team: a newcomer's Welcome workspace over the organization's layer. Two layouts come first, so a new backend member starts in Welcome: the Welcome screen and the handbook in the editor area, the good first issues on the left, the agent pane (the mentor) and the people on the right; and Tour, the codebase tour on the left with each stop's widget beside it. The Welcome screen and the good first issues stay on the rail in every layout.
-}

import Action exposing (Action(..), Ref(..))
import Desktop exposing (Center(..), Grid(..), Mark(..), Shown(..), Shows(..), When(..))
import Layer
import Widget


layer : Layer.Layer msg
layer =
    Layer.make "Backend"
        (\_ desktop ->
            case List.head (List.filter (\layout -> layout.name == "Code") desktop.layouts) of
                Nothing ->
                    desktop

                Just code ->
                    let
                        views =
                            [ { id = "welcome", title = "Welcome", icon = Widget.LaunchIcon, mark = Unmarked, shows = Opens (Hosted "Welcome") }
                            , { id = "first-tasks", title = "First tasks", icon = Widget.CheckIcon, mark = Unmarked, shows = WidgetNamed "FirstTasks" }
                            , { id = "tour", title = "Tour", icon = Widget.ViewIcon, mark = Unmarked, shows = WidgetNamed "Tour" }
                            ]

                        documents =
                            List.filterMap
                                (\view ->
                                    case view.shows of
                                        Opens _ ->
                                            Just view.id

                                        _ ->
                                            Nothing
                                )
                                (desktop.views ++ views)

                        frame =
                            code.frame

                        rail =
                            "welcome" :: "first-tasks" :: frame.rail

                        sidebar shown =
                            { grid = Just (Stack [] shown (List.filter (\id -> id /= shown && not (List.member id documents)) (rail ++ frame.foot)))
                            , size = 320
                            , shown = Shown
                            }

                        right =
                            frame.right

                        bottom =
                            frame.bottom

                        welcome =
                            { name = "Welcome"
                            , frame =
                                { frame
                                    | rail = rail
                                    , left = sidebar "first-tasks"
                                    , right = { right | shown = Shown }
                                    , bottom = { bottom | shown = Hidden }
                                    , center = Documents [ Hosted "Handbook", Hosted "Welcome" ]
                                }
                            }

                        tour =
                            { name = "Tour"
                            , frame =
                                { frame
                                    | rail = rail
                                    , left = sidebar "tour"
                                    , right = { right | shown = Hidden }
                                    , bottom = { bottom | shown = Hidden }
                                    , center = Documents [ Hosted "Modules" ]
                                }
                            }

                        tabbed dock =
                            case dock.grid of
                                Just (Stack before shown after) ->
                                    { dock | grid = Just (Stack before shown (after ++ [ "first-tasks" ])) }

                                _ ->
                                    dock

                        railed layout =
                            let
                                inner =
                                    layout.frame
                            in
                            { layout | frame = { inner | rail = "welcome" :: inner.rail, right = tabbed inner.right } }
                    in
                    List.foldl Layer.addCommand
                        { desktop | views = desktop.views ++ views, layouts = welcome :: tour :: List.map railed desktop.layouts }
                        [ { id = "layout-welcome", title = "Switch to the Welcome layout", run = Switch "Welcome", when = Always }
                        , { id = "layout-tour", title = "Take the codebase tour", run = Switch "Tour", when = Always }
                        , { id = "show-first-tasks", title = "Show the good first issues", run = Show "first-tasks", when = Always }
                        , { id = "open-welcome", title = "Open the Welcome screen", run = Open (Hosted "Welcome"), when = Always }
                        ]
        )
