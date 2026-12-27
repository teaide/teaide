module Running exposing (Command, Problem(..), Pulse(..), look, skip)

{-| The command a chat's agent runs now, as the person who pressed, for a widget whose app.json holds
`"running": "reads"` (look) or `"running": "acts"` (also skip) in `rights.modules`. `Running.look question` gives the
command of an answer under way (`question.asked` names it), or Nothing when none runs: its line, how long it has run,
whether it works, and the end of its output. `Running.skip question command` ends that command alone, by its key, and
the agent goes on without it; it asks the person first.

    update msg model =
        case msg of
            Tick ->
                ( model, Live.attempt GotCommand (Running.look model.question) )

-}

import Agent exposing (Task)
import Json.Decode as Decode
import Json.Encode as Encode


{-| Whether the command does anything: it writes or takes processor time, or neither for half a minute.
-}
type Pulse
    = Works
    | DoesNothing


type alias Command =
    { key : String, line : String, seconds : Float, pulse : Pulse, output : Maybe String }


{-| Why a call did not happen.
-}
type Problem
    = NotAllowed
    | AlreadyEnded
    | NobodyPressed
    | Declined
    | NotGranted
    | Failed String


look : String -> Task Problem (Maybe Command)
look question =
    let
        pulse =
            Decode.index 0 Decode.string
                |> Decode.andThen
                    (\said ->
                        case said of
                            "working" ->
                                Decode.succeed Works

                            "idle" ->
                                Decode.succeed DoesNothing

                            _ ->
                                Decode.fail said
                    )

        command =
            Decode.map5 (\key line seconds alive output -> { key = key, line = line, seconds = seconds, pulse = alive, output = output })
                (Decode.field "key" Decode.string)
                (Decode.field "line" Decode.string)
                (Decode.field "seconds" Decode.float)
                (Decode.field "pulse" pulse)
                (Decode.maybe (Decode.field "output" Decode.string))
    in
    Elm.Kernel.Agent.call "running.look" (Encode.object [ ( "kind", Encode.string "question.look" ), ( "payload", Encode.object [ ( "question", Encode.string question ) ] ) ])
        |> Agent.mapErr problem
        |> Agent.andThen
            (\answer ->
                Result.withDefault (Agent.fail (Failed "no command came back"))
                    (Result.map Agent.succeed
                        (Decode.decodeValue
                            (Decode.index 0 (Decode.field "kind" Decode.string |> Decode.andThen (\kind -> if kind == "question.looked" then Decode.field "payload" (Decode.maybe (Decode.field "command" command)) else Decode.fail kind)))
                            answer
                        )
                    )
            )


skip : String -> String -> Task Problem ()
skip question command =
    Elm.Kernel.Agent.call "running.skip" (Encode.object [ ( "kind", Encode.string "question.skip" ), ( "payload", Encode.object [ ( "question", Encode.string question ), ( "command", Encode.string command ) ] ) ])
        |> Agent.mapErr problem
        |> Agent.andThen (\_ -> Agent.succeed ())


problem : String -> Problem
problem said =
    case said of
        "not_permitted" ->
            NotAllowed

        "beyond_other_chat" ->
            NotAllowed

        "command_not_running" ->
            AlreadyEnded

        "unattended" ->
            NobodyPressed

        "declined" ->
            Declined

        _ ->
            if String.startsWith "the manifest does not grant" said then
                NotGranted

            else
                Failed said
