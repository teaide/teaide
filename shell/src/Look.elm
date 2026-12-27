module Look exposing (Look(..), fromFlag, order)

import Json.Encode as Encode


{-| The theme this device shows: dark, light, or the one the device itself is set to.
-}
type Look
    = Dark
    | Light
    | Device


fromFlag : String -> Look
fromFlag word =
    case word of
        "light" ->
            Light

        "system" ->
            Device

        _ ->
            Dark


order : Look -> Encode.Value
order look =
    Encode.object
        [ ( "action", Encode.string "look" )
        , ( "look"
          , Encode.string
                (case look of
                    Dark ->
                        "dark"

                    Light ->
                        "light"

                    Device ->
                        "system"
                )
          )
        ]
