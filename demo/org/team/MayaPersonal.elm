module Personal exposing (layer)

{-| Maya's own layer: it reaches only her desktop, never Ravi's or Sam's on the same core.
-}

import Desktop exposing (Side(..), StatusShows(..))
import Layer


layer : Layer.Layer msg
layer =
    Layer.make "maya"
        (\_ desktop ->
            Layer.addStatus { id = "maya-queue", side = Leading, rank = 9, shows = Fact { icon = Nothing, text = "Maya · approver", tip = "Maya Chen's own layer", run = Nothing } } desktop
        )
