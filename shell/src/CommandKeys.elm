module CommandKeys exposing (Keyboard, Primary(..), fromFlag, keys, primary)

import Json.Decode as Decode


type Keyboard
    = Apple
    | Control


type Primary
    = Held
    | Released


fromFlag : String -> Keyboard
fromFlag name =
    case name of
        "apple" ->
            Apple

        _ ->
            Control


primary : Keyboard -> Decode.Decoder Primary
primary keyboard =
    Decode.oneOf
        [ Decode.map
            (\held ->
                if held then
                    Held

                else
                    Released
            )
            (Decode.field
                (case keyboard of
                    Apple ->
                        "metaKey"

                    Control ->
                        "ctrlKey"
                )
                Decode.bool
            )
        , Decode.succeed Released
        ]


keys : Keyboard -> String -> String
keys keyboard text =
    case keyboard of
        Apple ->
            text

        Control ->
            if String.contains "⌃⌘" text then
                ""

            else
                text
                    |> String.replace "⌘" "Ctrl+"
                    |> String.replace "⌃" "Ctrl+"
                    |> String.replace "⌥" "Alt+"
                    |> String.replace "⇧" "Shift+"
