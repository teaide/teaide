module Mosaic exposing (Flow(..), Group, Mosaic, Placed, Size(..), Spot(..), Tile, cells, groups, keys, make, move, pack, pin, pinTo, rename, resize, sizeOf, spot, ungroup, unpin)

{-| A start screen of live tiles (the live tiles preset, `Desktop.Start`): groups of tiles, each tile a key and a size, every key in one group once and no group empty, so a tile that is not pinned cannot be drawn and a pinned one cannot be drawn twice. The person's operations (pin, unpin, resize, move within or between groups or into a new group, rename, ungroup) keep that, and keep every other tile. A group is packed on a grid of square cells as wide as its flow says (six cells on a computer, four on a phone) and as long as its tiles need: each tile in order takes the first place it fits, in 2×2 blocks read row by row and, inside a block, cell by cell, so small tiles fill a medium's block before the next one opens; the same tiles and width give the same places. Pure Elm on lists only: the shell compiles it, and the core's property tests interpret the same module.
-}


{-| A tile's size in cells: small 1×1, medium 2×2, wide 4×2, large 4×4.
-}
type Size
    = Small
    | Medium
    | Wide
    | Large


{-| A pinned tile: what it shows (`view:<id>`, `tab:<document>`, `command:<id>`, `agent:<goal>`, `thread:<id>`, `integration:<name>`) and its size.
-}
type alias Tile =
    { key : String, size : Size }


{-| A group: its header and its tiles in the order they are packed.
-}
type alias Group =
    { name : String, tiles : List Tile }


{-| The start screen's groups, every key once and none empty; built only by `make` and the operations.
-}
type Mosaic
    = Mosaic (List Group)


{-| How wide a group's grid is, in cells (at least four, even).
-}
type Flow
    = Across Int


{-| A tile with its place on its group's grid, in cells.
-}
type alias Placed =
    { key : String, size : Size, x : Int, y : Int, width : Int, height : Int }


{-| Where a moved tile goes: into a group before the tile at an index (past the end is last), or into a new group made at an index among the groups.
-}
type Spot
    = Into Int Int
    | Apart Int


make : List Group -> Mosaic
make declared =
    Mosaic (normal declared)


normal : List Group -> List Group
normal declared =
    let
        step group ( seen, kept ) =
            let
                fresh =
                    List.foldl
                        (\tile found ->
                            if List.member tile.key seen || List.any (\other -> other.key == tile.key) found then
                                found

                            else
                                found ++ [ tile ]
                        )
                        []
                        group.tiles
            in
            ( seen ++ List.map .key fresh
            , if List.isEmpty fresh then
                kept

              else
                kept ++ [ { group | tiles = fresh } ]
            )
    in
    Tuple.second (List.foldl step ( [], [] ) declared)


groups : Mosaic -> List Group
groups (Mosaic found) =
    found


keys : Mosaic -> List String
keys (Mosaic found) =
    List.concatMap (\group -> List.map .key group.tiles) found


sizeOf : String -> Mosaic -> Maybe Size
sizeOf key (Mosaic found) =
    List.head (List.filterMap (\tile -> if tile.key == key then Just tile.size else Nothing) (List.concatMap .tiles found))


pin : String -> Size -> Mosaic -> Mosaic
pin key size ((Mosaic found) as mosaic) =
    pinTo (max 0 (List.length found - 1)) key size mosaic


pinTo : Int -> String -> Size -> Mosaic -> Mosaic
pinTo index key size ((Mosaic found) as mosaic) =
    if List.member key (keys mosaic) then
        mosaic

    else if max 0 index >= List.length found then
        Mosaic (normal (found ++ [ { name = "", tiles = [ { key = key, size = size } ] } ]))

    else
        Mosaic (normal (List.indexedMap (\at group -> if at == max 0 index then { group | tiles = group.tiles ++ [ { key = key, size = size } ] } else group) found))


unpin : String -> Mosaic -> Mosaic
unpin key (Mosaic found) =
    Mosaic (normal (List.map (\group -> { group | tiles = List.filter (\tile -> tile.key /= key) group.tiles }) found))


resize : String -> Size -> Mosaic -> Mosaic
resize key size (Mosaic found) =
    Mosaic (List.map (\group -> { group | tiles = List.map (\tile -> if tile.key == key then { tile | size = size } else tile) group.tiles }) found)


move : String -> Spot -> Mosaic -> Mosaic
move key target ((Mosaic found) as mosaic) =
    case sizeOf key mosaic of
        Nothing ->
            mosaic

        Just size ->
            let
                moved =
                    { key = key, size = size }

                without =
                    List.map (\group -> { group | tiles = List.filter (\tile -> tile.key /= key) group.tiles }) found

                inserted at items =
                    List.take at items ++ moved :: List.drop at items
            in
            case target of
                Into index at ->
                    if index >= List.length without then
                        Mosaic (normal (without ++ [ { name = "", tiles = [ moved ] } ]))

                    else
                        Mosaic (normal (List.indexedMap (\each group -> if each == max 0 index then { group | tiles = inserted (max 0 at) group.tiles } else group) without))

                Apart index ->
                    Mosaic (normal (List.take (max 0 index) without ++ { name = "", tiles = [ moved ] } :: List.drop (max 0 index) without))


rename : Int -> String -> Mosaic -> Mosaic
rename index name (Mosaic found) =
    Mosaic (List.indexedMap (\at group -> if at == index then { group | name = String.trim name } else group) found)


ungroup : Int -> Mosaic -> Mosaic
ungroup index (Mosaic found) =
    case List.drop index found of
        removed :: _ ->
            let
                rest =
                    List.take index found ++ List.drop (index + 1) found

                joined at group =
                    if index == 0 && at == 0 then
                        { group | tiles = removed.tiles ++ group.tiles }

                    else if at == index - 1 then
                        { group | tiles = group.tiles ++ removed.tiles }

                    else
                        group
            in
            if List.isEmpty rest then
                Mosaic found

            else
                Mosaic (normal (List.indexedMap joined rest))

        [] ->
            Mosaic found


cells : Size -> ( Int, Int )
cells size =
    case size of
        Small ->
            ( 1, 1 )

        Medium ->
            ( 2, 2 )

        Wide ->
            ( 4, 2 )

        Large ->
            ( 4, 4 )


pack : Flow -> List Tile -> List Placed
pack (Across asked) tiles =
    let
        width =
            max 4 (2 * (asked // 2))

        blocks =
            width // 2

        bound =
            blocks * (List.foldl (\tile sum -> sum + Tuple.second (cells tile.size)) 0 tiles // 2 + 3)

        apart a b =
            a.x + a.width <= b.x || b.x + b.width <= a.x || a.y + a.height <= b.y || b.y + b.height <= a.y

        free placed candidate =
            candidate.x + candidate.width <= width && List.all (apart candidate) placed

        place placed tile n =
            let
                ( w, h ) =
                    cells tile.size

                block =
                    n // 4

                inner =
                    modBy 4 n

                candidate =
                    { key = tile.key
                    , size = tile.size
                    , x = 2 * modBy blocks block + modBy 2 inner
                    , y = 2 * (block // blocks) + inner // 2
                    , width = w
                    , height = h
                    }
            in
            if block > bound then
                { candidate | x = 0, y = 2 * (bound // blocks + 2) }

            else if (w > 1 && inner /= 0) || not (free placed candidate) then
                place placed tile (n + 1)

            else
                candidate
    in
    List.foldl (\tile placed -> placed ++ [ place placed tile 0 ]) [] tiles


spot : Flow -> String -> List Tile -> ( Int, Int ) -> Maybe Int
spot flow dragged tiles ( x, y ) =
    let
        placed =
            pack flow tiles

        order found =
            ( ( found.y // 2, found.x // 2 ), modBy 2 found.y * 2 + modBy 2 found.x )

        others =
            List.filter (\tile -> tile.key /= dragged) tiles

        indexIn items key =
            List.head (List.filterMap identity (List.indexedMap (\at tile -> if tile.key == key then Just at else Nothing) items))

        draggedAt =
            indexIn tiles dragged
    in
    case List.filter (\found -> x >= found.x && x < found.x + found.width && y >= found.y && y < found.y + found.height) placed of
        found :: _ ->
            if found.key == dragged then
                Nothing

            else
                Maybe.map
                    (\at ->
                        case ( draggedAt, indexIn tiles found.key ) of
                            ( Just from, Just over ) ->
                                if from < over then
                                    at + 1

                                else
                                    at

                            _ ->
                                at
                    )
                    (indexIn others found.key)

        [] ->
            Just
                (List.foldl
                    (\found at ->
                        if found.key /= dragged && order found < order { x = x, y = y } then
                            max at (Maybe.withDefault -1 (indexIn others found.key) + 1)

                        else
                            at
                    )
                    0
                    placed
                )
