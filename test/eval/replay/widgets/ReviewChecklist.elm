module ReviewChecklist exposing (main)

import Live
import Widget


type Msg
    = Toggled Int
    | Cleared


items : List String
items =
    [ "The change does what the goal asked, and nothing else"
    , "Tests cover the new behaviour"
    , "No secret or token in the diff"
    , "Errors answer with a status, never a crash"
    , "The commit message says why"
    ]


main : Live.Program (List Int) Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( [], Cmd.none )
        , update =
            \msg done ->
                case msg of
                    Toggled index ->
                        ( if List.member index done then List.filter (\known -> known /= index) done else index :: done, Cmd.none )

                    Cleared ->
                        ( [], Cmd.none )
        , view =
            \done ->
                Widget.panel "Review checklist"
                    [ Widget.progress "Checked" (List.length done) (List.length items)
                    , Widget.table [ "Check", "" ]
                        (List.indexedMap
                            (\index item ->
                                [ if List.member index done then Widget.muted item else Widget.text item
                                , Widget.button (if List.member index done then "Undo" else "Done") (Toggled index)
                                ]
                            )
                            items
                        )
                    , Widget.line [ Widget.button "Start over" Cleared ]
                    ]
        , subscriptions = \_ -> Sub.none
        }
