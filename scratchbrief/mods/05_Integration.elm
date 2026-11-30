module Integration exposing (Use(..), set, connect, remember)

{-| The project's integrations: switching them between demo, live and off, signing in to them, and keeping their secrets in the Keychain.
-}

import Agent exposing (Task)


{-| Which server an integration runs: the demo double, the real one, or none.
-}
type Use
    = Demo
    | Live
    | Off


set : String -> Use -> Task String ()
set name use =
    Elm.Kernel.Agent.call "integration.set"
        { name = name
        , use =
            case use of
                Demo ->
                    "demo"

                Live ->
                    "live"

                Off ->
                    "off"
        }


connect : String -> Task String ()
connect name =
    Elm.Kernel.Agent.call "integration.connect" name


remember : String -> String -> Task String ()
remember variable value =
    Elm.Kernel.Agent.call "integration.secret" { name = variable, value = value }
