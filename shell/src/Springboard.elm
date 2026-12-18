module Springboard exposing (Columns(..), Opening(..), Page, Placed, Screen(..), edited, page, paged, place, screens, shown, tiles, turned)

{-| The home screen's pages of widgets (`Desktop.Home`, docs/home.md §1): each page holds its widgets in order, each in the first place it fits on a grid four cells wide and three high, read row by row (small 1×1, medium 1×2, wide 2×1, large 2×2). A page is built only by `page`, which refuses more than its cells, and `paged`, which flows widgets onto as many full pages as they need, so an overfull page cannot exist. A page is drawn on four columns on a computer, three on a tablet held upright and two on a phone, keeping its order; a phone shows it on as many screens of two columns and three rows as it needs, so nothing goes past the dots. Page 1 of the strip is a page of its own or the first screen of widgets; the place the person turned to is kept as 0 for page 1 and n for the n-th screen, so it stays on the same screen when page 1 comes or goes. Pure Elm on lists only: the shell compiles it, and the core's property tests interpret the same module.
-}

import Mosaic


{-| How many columns a page is drawn on (two at least).
-}
type Columns
    = Columns Int


{-| A page of widgets, never more than its cells; built only by `page` and `paged`.
-}
type Page
    = Page (List Mosaic.Tile)


{-| How much of a page one screen shows: the whole page on a computer or a tablet, or two columns of three rows on a phone.
-}
type Screen
    = Whole
    | Pocketed


{-| What page 1 of the strip is: a page of its own before the screens of widgets, or the first screen of widgets itself.
-}
type Opening
    = OwnPage
    | FirstScreen


{-| A widget with its place on the drawn grid, in cells.
-}
type alias Placed =
    { key : String, size : Mosaic.Size, x : Int, y : Int, width : Int, height : Int }


packed : Int -> Int -> List Mosaic.Tile -> Maybe (List Placed)
packed across down widgets =
    let
        footprint size =
            case size of
                Mosaic.Small ->
                    ( 1, 1 )

                Mosaic.Medium ->
                    ( 1, 2 )

                Mosaic.Wide ->
                    ( 2, 1 )

                Mosaic.Large ->
                    ( 2, 2 )

        spots =
            List.concatMap (\y -> List.map (\x -> ( x, y )) (List.range 0 (across - 1))) (List.range 0 (down - 1))

        covered ( x, y ) ( wide, high ) =
            List.concatMap (\below -> List.map (\beside -> ( x + beside, y + below )) (List.range 0 (wide - 1))) (List.range 0 (high - 1))

        step tile laid =
            Maybe.andThen
                (\( taken, done ) ->
                    let
                        ( wide, high ) =
                            footprint tile.size
                    in
                    Maybe.map (\( x, y ) -> ( covered ( x, y ) ( wide, high ) ++ taken, done ++ [ { key = tile.key, size = tile.size, x = x, y = y, width = wide, height = high } ] ))
                        (List.head (List.filter (\spot -> List.all (\( cx, cy ) -> cx < across && cy < down && not (List.member ( cx, cy ) taken)) (covered spot ( wide, high ))) spots))
                )
                laid
    in
    Maybe.map Tuple.second (List.foldl step (Just ( [], [] )) widgets)


page : List Mosaic.Tile -> Maybe Page
page widgets =
    Maybe.map (\_ -> Page widgets) (packed 4 3 widgets)


paged : List Mosaic.Tile -> List Page
paged widgets =
    let
        step tile filled =
            case filled of
                current :: done ->
                    Maybe.withDefault ([ tile ] :: current :: done) (Maybe.map (\_ -> (current ++ [ tile ]) :: done) (page (current ++ [ tile ])))

                [] ->
                    [ [ tile ] ]
    in
    List.filterMap page (List.reverse (List.foldl step [] widgets))


screens : Screen -> Page -> List Page
screens screen (Page widgets) =
    case screen of
        Whole ->
            [ Page widgets ]

        Pocketed ->
            let
                step tile filled =
                    case filled of
                        current :: done ->
                            Maybe.withDefault ([ tile ] :: current :: done) (Maybe.map (\_ -> (current ++ [ tile ]) :: done) (packed 2 3 (current ++ [ tile ])))

                        [] ->
                            [ [ tile ] ]
            in
            List.map Page (List.reverse (List.foldl step [] widgets))


edited : { hidden : List String, added : List Mosaic.Tile } -> List Page -> List Page
edited edits declared =
    let
        kept =
            List.filter (not << List.isEmpty) (List.map (\(Page widgets) -> List.filter (\tile -> not (List.member tile.key edits.hidden)) widgets) declared)

        present =
            List.concatMap (List.map .key) kept

        added =
            List.filter (\tile -> not (List.member tile.key present)) edits.added
    in
    List.concatMap paged
        (case List.reverse kept of
            last :: before ->
                List.reverse before ++ [ last ++ added ]

            [] ->
                [ added ]
        )


tiles : Page -> List Mosaic.Tile
tiles (Page widgets) =
    widgets


place : Columns -> Page -> List Placed
place (Columns asked) (Page widgets) =
    Maybe.withDefault [] (packed (max 2 asked) (2 * List.length widgets) widgets)


turned : Opening -> Int -> Int
turned opening index =
    case opening of
        OwnPage ->
            max 0 index

        FirstScreen ->
            if index <= 0 then
                0

            else
                index + 1


shown : Opening -> Int -> Int -> Int
shown opening count kept =
    case opening of
        OwnPage ->
            clamp 0 count kept

        FirstScreen ->
            clamp 0 (max 0 (count - 1)) (kept - 1)
