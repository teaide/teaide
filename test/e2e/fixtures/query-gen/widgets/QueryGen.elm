module QueryGen exposing (main)

import Commands
import Feed exposing (Feed)
import Json.Encode as Encode
import Live
import Widget


{-| Where the generator stands.
-}
type Model
    = Idle
    | Running
    | Done Commands.GenGenerate
    | Failed String


{-| What the person or the command did.
-}
type Msg
    = Generate
    | Generated (Feed Commands.GenGenerate)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Idle, Cmd.none )
        , update =
            \msg model ->
                case msg of
                    Generate ->
                        ( Running
                        , Commands.genGenerateOnce
                            (Encode.object
                                [ ( "gen", Encode.string "xml" )
                                , ( "dialect", Encode.string "sqlite" )
                                , ( "sql", Encode.string "SELECT 'it''s' AS quoted;\n-- $(rm -rf ~)" )
                                ]
                            )
                            Generated
                        )

                    Generated (Feed.Ready answer) ->
                        ( Done answer, Cmd.none )

                    Generated (Feed.Refused error) ->
                        ( Failed (Feed.reason error), Cmd.none )

                    Generated (Feed.Garbled report) ->
                        ( Failed report, Cmd.none )

                    Generated Feed.Waiting ->
                        ( model, Cmd.none )
        , view =
            \model ->
                Widget.panel "QueryGen"
                    (Widget.button "Generate" Generate
                        :: (case model of
                                Idle ->
                                    []

                                Running ->
                                    [ Widget.calling "Generate" ]

                                Done answer ->
                                    [ Widget.text ("exit " ++ String.fromInt answer.exitCode)
                                    , Widget.code answer.stdout
                                    , Widget.text ("stderr: " ++ answer.stderr)
                                    ]

                                Failed why ->
                                    [ Widget.text why ]
                           )
                    )
        , subscriptions = \_ -> Sub.none
        }
