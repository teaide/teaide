module Audio exposing (Clip, ClipId, Duration, Problem(..), Recorder(..), clips, clock, delete, duration, id, milliseconds, player, record, recorded, recorder, stop)

{-| Sound for a widget: record from the person's microphone, play a clip back, keep and delete the widget's own
recordings. Recording and playback always go through this module, never through Terminal or a command-line tool.

    subscriptions _ =
        Sub.batch [ Audio.recorder GotRecorder, Audio.clips GotClips ]

    update msg model =
        case msg of
            Record ->
                ( model, Live.attempt Asked Audio.record )

            Stop ->
                ( model, Live.attempt Stopped Audio.stop )

`Audio.record` puts the system's sheet in front of the person, naming this widget: they pick a microphone and press
Allow once, or Deny. Each recording asks again. While it records, the system shows Recording and Stop recording at
every width, and `Audio.recorder` tells each state: `Asking`, `Recording` with how long it has run, `Stopped` with the
saved clip, `Denied`, or `Unavailable` and why (no microphone, the browser refused). The clip is saved on this
computer, in the widget's own folder, and never sent anywhere. `Audio.clips` lists the widget's clips, the newest first;
`Audio.player clip` draws one with play and pause; `Audio.delete (Audio.id clip)` removes it. A clip, its id and its
duration come only from these feeds. It needs `"audio": "acts"` in app.json's rights.modules.

-}

import Agent exposing (Task)
import Feed
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Widget exposing (Widget)


{-| A clip's id, only ever read from `Audio.recorder` or `Audio.clips`.
-}
type ClipId
    = ClipId String


{-| How long a clip plays.
-}
type Duration
    = Duration Int


{-| A clip this widget recorded: read its parts with `id`, `duration` and `recorded`.
-}
type Clip
    = Clip { id : ClipId, duration : Duration, recorded : Int, address : String }


{-| Where the widget's recorder stands: its clips' `clip.changed` events and the person's answers, folded.
-}
type Recorder
    = Idle
    | Asking
    | Recording Duration
    | Stopped Clip
    | Denied
    | Unavailable String


{-| Why a call did not happen.
-}
type Problem
    = Busy
    | NobodyPressed
    | Declined
    | Missing
    | NotGranted
    | Failed String


recorder : (Recorder -> msg) -> Sub msg
recorder toMsg =
    let
        stated =
            Feed.constructor
                |> Decode.andThen
                    (\state ->
                        case state of
                            "idle" ->
                                Decode.succeed Idle

                            "asking" ->
                                Decode.succeed Asking

                            "recording" ->
                                Decode.map (Recording << Duration) (Decode.index 1 (Decode.field "milliseconds" Decode.int))

                            "stopped" ->
                                Decode.map Stopped (Decode.index 1 clipped)

                            "denied" ->
                                Decode.succeed Denied

                            "unavailable" ->
                                Decode.map Unavailable (Decode.index 1 (Decode.field "report" Decode.string))

                            _ ->
                                Decode.fail state
                    )
    in
    Live.listen "clip.changed" (\value -> toMsg (Result.withDefault (Unavailable "The recorder sent what this widget cannot read.") (Decode.decodeValue stated value)))


clips : (List Clip -> msg) -> Sub msg
clips toMsg =
    Live.listen "audio.clips" (\value -> toMsg (Result.withDefault [] (Decode.decodeValue (Decode.list clipped) value)))


record : Task Problem ()
record =
    Elm.Kernel.Agent.call "audio.record" (Encode.object [])
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


stop : Task Problem ()
stop =
    Elm.Kernel.Agent.call "audio.stop" (Encode.object [])
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


delete : ClipId -> Task Problem ()
delete (ClipId clip) =
    Elm.Kernel.Agent.call "audio.delete" (Encode.object [ ( "clip", Encode.string clip ) ])
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


player : Clip -> Widget msg
player (Clip clip) =
    Widget.sound { address = clip.address, label = "Recording, " ++ clock clip.duration }


id : Clip -> ClipId
id (Clip clip) =
    clip.id


duration : Clip -> Duration
duration (Clip clip) =
    clip.duration


{-| When the clip was saved, in milliseconds since the epoch.
-}
recorded : Clip -> Int
recorded (Clip clip) =
    clip.recorded


milliseconds : Duration -> Int
milliseconds (Duration count) =
    count


{-| A duration as a clock reads it: `0:07`, `12:40`.
-}
clock : Duration -> String
clock (Duration count) =
    let
        seconds =
            count // 1000
    in
    String.fromInt (seconds // 60) ++ ":" ++ String.padLeft 2 '0' (String.fromInt (modBy 60 seconds))


clipped : Decode.Decoder Clip
clipped =
    Decode.map4 (\clip count saved address -> Clip { id = ClipId clip, duration = Duration count, recorded = saved, address = address })
        (Decode.field "clip" Decode.string)
        (Decode.field "milliseconds" Decode.int)
        (Decode.field "recorded" Decode.int)
        (Decode.field "address" Decode.string)


problem : String -> Problem
problem said =
    case said of
        "busy" ->
            Busy

        "unattended" ->
            NobodyPressed

        "declined" ->
            Declined

        "missing" ->
            Missing

        _ ->
            if String.startsWith "the manifest does not grant" said then
                NotGranted

            else
                Failed said
