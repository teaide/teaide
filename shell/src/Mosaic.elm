module Mosaic exposing (Size(..), Tile)

{-| A widget on a home screen: what it shows and its size in cells. Pure Elm: the shell compiles it, and the core's property tests interpret the same module.
-}


{-| A tile's size in cells: small 1×1, medium 2×2, wide 4×2, large 4×4.
-}
type Size
    = Small
    | Medium
    | Wide
    | Large


{-| A widget on a home screen: what it shows (`view:<id>`, `tab:<document>`, `command:<id>`, `agent:<goal>`, `thread:<id>`, `integration:<name>`) and its size.
-}
type alias Tile =
    { key : String, size : Size }
