module Bars exposing (Place(..), place, placed)

{-| Which apps show in the app bar, as the person running the widget: `Bars.place "eye-break" Bars.OutOfBar` takes an
app out of the bar on every device and `Bars.InBar` puts it back. `Bars.placed` tells each such step. It needs
`"bars": "acts"` in app.json's rights.modules, and `"listen": "reads"` to listen.

-}

import Agent exposing (Task)
import Json.Decode as Decode
import Json.Encode as Encode
import Live


{-| Whether an app the person let in shows in the bar, or was taken out of it.
-}
type Place
    = InBar
    | OutOfBar


place : String -> Place -> Task String ()
place app standing =
    let
        tag =
            case standing of
                InBar ->
                    "in_bar"

                OutOfBar ->
                    "out_of_bar"
    in
    Elm.Kernel.Agent.call "bars.place"
        (Encode.object
            [ ( "kind", Encode.string "bar.place" )
            , ( "payload", Encode.object [ ( "app", Encode.string app ), ( "standing", Encode.object [ ( "tag", Encode.string tag ) ] ) ] )
            ]
        )
        |> Agent.map (\_ -> ())


placed : (List { app : String, place : Place } -> msg) -> Sub msg
placed toMsg =
    let
        standing =
            Decode.at [ "payload", "standing", "tag" ] Decode.string
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "in_bar" ->
                                Decode.succeed InBar

                            "out_of_bar" ->
                                Decode.succeed OutOfBar

                            _ ->
                                Decode.fail ("not a place: " ++ tag)
                    )

        step =
            Decode.map2 (\app found -> { app = app, place = found }) (Decode.at [ "payload", "app" ] Decode.string) standing
    in
    Live.listen "bar.placed" (\value -> toMsg (Result.withDefault [] (Decode.decodeValue (Decode.list step) value)))
