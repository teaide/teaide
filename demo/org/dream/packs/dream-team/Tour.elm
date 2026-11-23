module Tour exposing (main)

{-| The codebase tour of the backend role: a step per part of Dream, each a note written for a newcomer and the widget that shows that part, opened beside it. Which step the person is on is their own choice (Action.Choose under "Tour/step"), so the journal keeps it, and picking the last step is what "toured the codebase" means on the Welcome screen.
-}

import Action exposing (Action(..), Ref(..))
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


{-| A stop of the tour: its key, its title, what to look at, and the action that shows it.
-}
type alias Stop =
    { key : String, title : String, note : List String, shows : Action Never }


stops : List Stop
stops =
    [ { key = "modules"
      , title = "One library, five parts"
      , note =
            [ "Dream is the library dream, built from src/: pure holds requests, responses and streams without any I/O; server holds the router and every middleware (sessions, CSRF, forms, logging); http adapts them to httpaf and h2; unix serves static files; sql keeps sessions in a database."
            , "Everything public is declared in src/dream.mli. Read a function there first, then follow it with go to definition."
            ]
      , shows = Open (Hosted "Modules")
      }
    , { key = "routes"
      , title = "Routes and handlers"
      , note =
            [ "A handler is a function from a request to a response promise; Dream.router turns a list of Dream.get, Dream.post and Dream.scope into one handler."
            , "example/3-router is the smallest router in the repository: it is where the team tries a route before it moves into dream-web. Path parameters such as :word are read with Dream.param, which raises when the route does not declare them."
            ]
      , shows = Open (Hosted "Routes")
      }
    , { key = "hotspots"
      , title = "Where the risk is"
      , note =
            [ "Hot spots are the files that change most and are biggest: src/server/router.ml and src/http/http.ml lead. A change there deserves an expect test, and the owners in People review it."
            ]
      , shows = Open (Hosted "Hotspots")
      }
    , { key = "usage"
      , title = "Types that travel"
      , note =
            [ "Dream.request and Dream.response pass through every middleware. Where it is used shows who builds and who reads each one, so a change to a field is seen whole before it is made."
            ]
      , shows = Open (Hosted "TypeUsage")
      }
    , { key = "owners"
      , title = "Who owns what"
      , note =
            [ "CODEOWNERS names who reviews each part, and the history names who knows it. People shows both: ask them, or ask the mentor, which answers from the team's threads and the code."
            ]
      , shows = Show "people"
      }
    ]


view : () -> Widget.Widget Never
view _ =
    let
        count =
            List.length stops

        keyAt index =
            Maybe.withDefault "done" (Maybe.map .key (List.head (List.drop index stops)))

        stop index each =
            ( each.key
            , Widget.column
                ([ Widget.label ("Step " ++ String.fromInt (index + 1) ++ " of " ++ String.fromInt count)
                 , Widget.heading each.title
                 ]
                    ++ List.map Widget.text each.note
                    ++ [ Widget.line
                            ([ Widget.act each.shows "Show it" ]
                                ++ (if index > 0 then
                                        [ Widget.act (Choose "Tour/step" (keyAt (index - 1))) "Back" ]

                                    else
                                        []
                                   )
                                ++ [ Widget.act
                                        (Steps
                                            (Choose "Tour/step" (keyAt (index + 1))
                                                :: Maybe.withDefault [] (Maybe.map (\following -> [ following.shows ]) (List.head (List.drop (index + 1) stops)))
                                            )
                                        )
                                        (if index + 1 == count then
                                            "Finish the tour"

                                         else
                                            "Next"
                                        )
                                   ]
                            )
                       ]
                )
            )

        finished =
            ( "done"
            , Widget.column
                [ Widget.label "Tour done"
                , Widget.heading "You have seen the codebase"
                , Widget.text "The Welcome screen ticks it off. Next: ask the mentor what you still wonder about, then pick a first task."
                , Widget.line [ Widget.act (Switch "Welcome") "Back to Welcome", Widget.act (Choose "Tour/step" "modules") "Start again" ]
                ]
            )
    in
    Widget.column
        [ Widget.paneBar [ Widget.iconButton Widget.LaunchIcon "Open the first stop" (Open (Hosted "Modules")) ]
        , Widget.choice "Tour/step" "modules" (List.indexedMap stop stops ++ [ finished ])
        ]
