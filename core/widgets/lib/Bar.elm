module Bar exposing (Countdown(..), Round, asks, countdown, waits)

{-| The app bar, for an app that waits there and asks for the person when it is time (board K, level 3). It needs a
`bar` section in app.json and the person's Allow on the app's consent card; nothing gets it by default.

    subscriptions model =
        Bar.countdown { number = model.round, seconds = 20 * 60 } GotCountdown

    view model =
        Bar.waits
            { glyph = "◉"
            , reading = Widget.Clocks model.clock
            , body = [ Widget.clock model.clock, Widget.muted "until your eyes rest" ]
            , links = [ { label = "Rest now", onPress = Start } ]
            }

`Bar.countdown` counts the person's time in TeaIDE, in any app, down from `seconds`; it needs
`"knows": [ "time.active" ]`. It stands still while they are away, and never says in which app they are. A new `number`
starts a new round. `Bar.waits` is the root of the view while the app waits: its glyph and reading in the bar, and what
opens from it. `Bar.asks` is the root when it is time: a card in the open chat and a banner over any other app with
`"shows": "above"`, or its place in the bar alone with `"shows": "bar"`.

-}

import Json.Decode as Decode
import Live
import Widget exposing (Widget)


{-| A round of a countdown: its number, and how many seconds of the person's time in TeaIDE it lasts.
-}
type alias Round =
    { number : Int, seconds : Int }


{-| How a round stands: so much left, or over.
-}
type Countdown
    = Left Widget.Clock
    | Over


countdown : Round -> (Countdown -> msg) -> Sub msg
countdown round toMsg =
    let
        standing =
            Decode.field "state" Decode.string
                |> Decode.andThen
                    (\state ->
                        case state of
                            "counting" ->
                                Decode.map (\until -> Left (Widget.CountsTo { until = until })) (Decode.field "until" Decode.int)

                            "paused" ->
                                Decode.map (\left -> Left (Widget.StandsAt { left = left })) (Decode.field "left" Decode.int)

                            "over" ->
                                Decode.succeed Over

                            _ ->
                                Decode.fail ("not a countdown: " ++ state)
                    )
    in
    Live.listen ("bar.countdown:" ++ String.fromInt round.number ++ ":" ++ String.fromInt round.seconds)
        (\value -> toMsg (Result.withDefault (Left (Widget.StandsAt { left = round.seconds })) (Decode.decodeValue standing value)))


waits : Widget.BarWaiting msg -> Widget msg
waits spec =
    Widget.waitsInBar spec


asks : Widget.BarAsking msg -> Widget msg
asks spec =
    Widget.asksFromBar spec
