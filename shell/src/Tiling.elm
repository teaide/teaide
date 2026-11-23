module Tiling exposing (Axis(..), Layout(..), Op(..), Rect, Saved, Side(..), Tiler(..), Tiles(..), Tiling, Toward(..), Tree(..), close, contains, current, focus, focused, insert, lay, located, monocle, moveBeside, named, nextLayout, nudge, number, place, present, promote, rects, replace, restored, saved, send, show, spaces, start, step, swap, tilesOf, toward, tree, turn)

{-| A tiled centre (docs/os.md §3, the tiled preset): nine workspaces, each an ordered list of tiles with one focused, laid out by a tiling layout that turns the order into a tree of splits, the way xmonad and dwm do. Tiles are keys (`view:<id>` for a view, `tab:<key>` for a document), each on one workspace at most. A new tile goes before the focused one and takes the focus; a removed focused tile gives the focus to the next one, else the previous one (xmonad's stack). The tree's splits are keyed by workspace, layout and place, their panes by position, so the sizes the person drags stay with the place, not with the tile. `rects` cuts an area by the tree, with the person's sizes when a split has them; directional focus, swaps and keyboard resizes read it. Pure Elm on lists only: the shell compiles it, and the core's property tests interpret the same module.
-}


{-| How a layout turns the order into splits: halving what is left at each step (dwindle), one master and a stack of the rest, or equal parts.
-}
type Tiler
    = Dwindle
    | Master
    | Even


{-| The main axis of a layout: side by side, or one above the other.
-}
type Axis
    = Across
    | Down


{-| A workspace's layout: tiled, or one tile at a time (monocle) and the layout to come back to.
-}
type Layout
    = Tiled Tiler Axis
    | Monocle Tiler Axis


{-| What the person does to the tiles (a desktop's `Action.Arrangement`), which the compositor runs: some need the geometry (focus, swap, resize), some the documents (close, a new tile).
-}
type Op
    = FocusTile Toward
    | SwapTile Toward
    | ResizeTile Toward
    | ShowSpace Int
    | SendToSpace Int
    | PromoteTile
    | StepTile Int
    | LayTiles Tiler
    | NextLayout
    | ToggleMonocle
    | TurnTiles
    | CloseTile
    | Spawn String
    | NewTile String


type Toward
    = Leftward
    | Rightward
    | Upward
    | Downward


{-| A workspace's tiles: none, or the ones before the focused one, the focused one, and the ones after, in order.
-}
type Tiles
    = Bare
    | Tiles (List String) String (List String)


type alias Space =
    { layout : Layout, tiles : Tiles }


{-| The nine workspaces: the ones before the current one, the current one, the ones after.
-}
type Tiling
    = Spaces (List Space) Space (List Space)


type Tree
    = Leaf String
    | Split { key : String, axis : Axis, parts : List ( Int, Tree ) }


{-| Where a dropped tile lands beside another: before it in the order, or after it.
-}
type Side
    = Before
    | After


type alias Rect =
    { x : Int, y : Int, width : Int, height : Int }


{-| The tiling as the layout store keeps it: each workspace by its number with its layout, its tiles in order and the focused one's index, and the current workspace's number.
-}
type alias Saved =
    { spaces : List { space : Int, layout : Layout, tiles : List String, focus : Int }, current : Int }


blank : Space
blank =
    { layout = Tiled Dwindle Across, tiles = Bare }


tilesOf : Tiles -> List String
tilesOf tiles =
    case tiles of
        Bare ->
            []

        Tiles before now after ->
            before ++ now :: after


focusedOf : Tiles -> Maybe String
focusedOf tiles =
    case tiles of
        Bare ->
            Nothing

        Tiles _ now _ ->
            Just now


listed : Int -> List String -> Tiles
listed at keys =
    let
        index =
            max 0 (min (List.length keys - 1) at)
    in
    case List.drop index keys of
        now :: after ->
            Tiles (List.take index keys) now after

        [] ->
            Bare


indexOf : String -> List String -> Maybe Int
indexOf key keys =
    List.head (List.filterMap identity (List.indexedMap (\index found -> if found == key then Just index else Nothing) keys))


kept : (String -> Bool) -> Tiles -> Tiles
kept wanted tiles =
    case tiles of
        Bare ->
            Bare

        Tiles before now after ->
            let
                earlier =
                    List.filter wanted before

                later =
                    List.filter wanted after
            in
            if wanted now then
                Tiles earlier now later

            else
                case later of
                    next :: rest ->
                        Tiles earlier next rest

                    [] ->
                        case List.reverse earlier of
                            previous :: rest ->
                                Tiles (List.reverse rest) previous []

                            [] ->
                                Bare


all : Tiling -> List Space
all (Spaces before now after) =
    before ++ now :: after


rebuilt : Int -> List Space -> Tiling
rebuilt at found =
    let
        nine =
            List.take 9 (found ++ List.repeat 9 blank)

        index =
            max 0 (min 8 (at - 1))
    in
    case List.drop index nine of
        now :: after ->
            Spaces (List.take index nine) now after

        [] ->
            Spaces [] blank (List.repeat 8 blank)


number : Tiling -> Int
number (Spaces before _ _) =
    List.length before + 1


spaces : Tiling -> List { number : Int, layout : Layout, tiles : List String, focused : Maybe String }
spaces tiling =
    List.indexedMap (\index space -> { number = index + 1, layout = space.layout, tiles = tilesOf space.tiles, focused = focusedOf space.tiles }) (all tiling)


current : Tiling -> { number : Int, layout : Layout, tiles : List String, focused : Maybe String }
current ((Spaces _ now _) as tiling) =
    { number = number tiling, layout = now.layout, tiles = tilesOf now.tiles, focused = focusedOf now.tiles }


focused : Tiling -> Maybe String
focused (Spaces _ now _) =
    focusedOf now.tiles


contains : String -> Tiling -> Bool
contains key tiling =
    List.any (\space -> List.member key (tilesOf space.tiles)) (all tiling)


located : String -> Tiling -> Maybe Int
located key tiling =
    List.head (List.filterMap identity (List.indexedMap (\index space -> if List.member key (tilesOf space.tiles) then Just (index + 1) else Nothing) (all tiling)))


unique : List Space -> List Space
unique found =
    List.reverse
        (Tuple.second
            (List.foldl
                (\space ( seen, done ) ->
                    let
                        fresh =
                            kept (\key -> not (List.member key seen)) space.tiles

                        inner =
                            case fresh of
                                Bare ->
                                    Bare

                                Tiles before now after ->
                                    let
                                        once =
                                            List.foldl (\key ( had, keys ) -> if List.member key had then ( had, keys ) else ( key :: had, keys ++ [ key ] )) ( [], [] ) (before ++ now :: after)
                                                |> Tuple.second
                                    in
                                    listed (Maybe.withDefault 0 (indexOf now once)) once
                    in
                    ( seen ++ tilesOf inner, { space | tiles = inner } :: done )
                )
                ( [], [] )
                found
            )
        )


start : List { layout : Layout, tiles : List String } -> Tiling
start declared =
    rebuilt 1 (unique (List.map (\space -> { layout = space.layout, tiles = listed 0 space.tiles }) declared))


saved : Tiling -> Saved
saved tiling =
    { spaces =
        List.indexedMap
            (\index space ->
                { space = index + 1
                , layout = space.layout
                , tiles = tilesOf space.tiles
                , focus =
                    case space.tiles of
                        Bare ->
                            0

                        Tiles before _ _ ->
                            List.length before
                }
            )
            (all tiling)
    , current = number tiling
    }


restored : Saved -> Tiling
restored kept_ =
    rebuilt kept_.current
        (unique
            (List.map
                (\at ->
                    Maybe.withDefault blank
                        (Maybe.map (\space -> { layout = space.layout, tiles = listed space.focus space.tiles })
                            (List.head (List.filter (\space -> space.space == at) kept_.spaces))
                        )
                )
                (List.range 1 9)
            )
        )


onSpaces : (Space -> Space) -> Tiling -> Tiling
onSpaces change (Spaces before now after) =
    Spaces (List.map change before) (change now) (List.map change after)


onCurrent : (Space -> Space) -> Tiling -> Tiling
onCurrent change (Spaces before now after) =
    Spaces before (change now) after


onSpace : Int -> (Space -> Space) -> Tiling -> Tiling
onSpace at change tiling =
    rebuilt (number tiling) (List.indexedMap (\index space -> if index + 1 == at then change space else space) (all tiling))


present : (String -> Bool) -> Tiling -> Tiling
present wanted tiling =
    onSpaces (\space -> { space | tiles = kept wanted space.tiles }) tiling


show : Int -> Tiling -> Tiling
show at tiling =
    if at < 1 || at > 9 then
        tiling

    else
        rebuilt at (all tiling)


focus : String -> Tiling -> Tiling
focus key tiling =
    let
        refocused tiles =
            let
                keys =
                    tilesOf tiles
            in
            Maybe.withDefault tiles (Maybe.map (\index -> listed index keys) (indexOf key keys))
    in
    Maybe.withDefault tiling (Maybe.map (\at -> onCurrent (\space -> { space | tiles = refocused space.tiles }) (show at tiling)) (located key tiling))


entered : String -> Space -> Space
entered key space =
    { space
        | tiles =
            case space.tiles of
                Bare ->
                    Tiles [] key []

                Tiles before now after ->
                    Tiles before key (now :: after)
    }


insert : String -> Tiling -> Tiling
insert key tiling =
    if contains key tiling then
        focus key tiling

    else
        onCurrent (entered key) tiling


place : Int -> String -> Tiling -> Tiling
place at key tiling =
    if contains key tiling || at < 1 || at > 9 then
        tiling

    else
        onSpace at (entered key) tiling


replace : String -> String -> Tiling -> Tiling
replace old new tiling =
    if contains new tiling then
        focus new tiling

    else if contains old tiling then
        onSpaces
            (\space ->
                { space
                    | tiles =
                        case space.tiles of
                            Bare ->
                                Bare

                            Tiles before now after ->
                                let
                                    swapped key =
                                        if key == old then
                                            new

                                        else
                                            key
                                in
                                Tiles (List.map swapped before) (swapped now) (List.map swapped after)
                }
            )
            tiling

    else
        insert new tiling


close : String -> Tiling -> Tiling
close key tiling =
    present (\found -> found /= key) tiling


send : Int -> Tiling -> Tiling
send at tiling =
    case focused tiling of
        Just key ->
            if at == number tiling || at < 1 || at > 9 then
                tiling

            else
                onSpace at (entered key) (close key tiling)

        Nothing ->
            tiling


promote : Tiling -> Tiling
promote tiling =
    onCurrent
        (\space ->
            case space.tiles of
                Tiles [] now (next :: rest) ->
                    { space | tiles = Tiles [] next (now :: rest) }

                Tiles before now after ->
                    { space | tiles = Tiles [] now (before ++ after) }

                Bare ->
                    space
        )
        tiling


step : Int -> Tiling -> Tiling
step by tiling =
    onCurrent
        (\space ->
            let
                keys =
                    tilesOf space.tiles

                count =
                    List.length keys
            in
            case space.tiles of
                Tiles before _ _ ->
                    { space | tiles = listed (modBy count (List.length before + by)) keys }

                Bare ->
                    space
        )
        tiling


lay : Tiler -> Tiling -> Tiling
lay tiler tiling =
    onCurrent
        (\space ->
            { space
                | layout =
                    case space.layout of
                        Tiled _ axis ->
                            Tiled tiler axis

                        Monocle _ axis ->
                            Tiled tiler axis
            }
        )
        tiling


nextLayout : Tiling -> Tiling
nextLayout tiling =
    onCurrent
        (\space ->
            { space
                | layout =
                    case space.layout of
                        Tiled Dwindle axis ->
                            Tiled Master axis

                        Tiled Master _ ->
                            Tiled Even Across

                        Tiled Even Across ->
                            Tiled Even Down

                        Tiled Even Down ->
                            Monocle Even Down

                        Monocle _ _ ->
                            Tiled Dwindle Across
            }
        )
        tiling


monocle : Tiling -> Tiling
monocle tiling =
    onCurrent
        (\space ->
            { space
                | layout =
                    case space.layout of
                        Tiled tiler axis ->
                            Monocle tiler axis

                        Monocle tiler axis ->
                            Tiled tiler axis
            }
        )
        tiling


turn : Tiling -> Tiling
turn tiling =
    let
        flipped axis =
            case axis of
                Across ->
                    Down

                Down ->
                    Across
    in
    onCurrent
        (\space ->
            { space
                | layout =
                    case space.layout of
                        Tiled tiler axis ->
                            Tiled tiler (flipped axis)

                        Monocle tiler axis ->
                            Monocle tiler (flipped axis)
            }
        )
        tiling


named : Layout -> String
named layout =
    case layout of
        Tiled Dwindle _ ->
            "Dwindle"

        Tiled Master Across ->
            "Master"

        Tiled Master Down ->
            "Master, stack below"

        Tiled Even Across ->
            "Columns"

        Tiled Even Down ->
            "Rows"

        Monocle _ _ ->
            "Monocle"


tree : Tiling -> Maybe Tree
tree ((Spaces _ now _) as tiling) =
    let
        base name =
            "tiles/" ++ String.fromInt (number tiling) ++ "/" ++ name

        evenly key axis keys =
            Split { key = key, axis = axis, parts = List.map (\found -> ( 1, Leaf found )) keys }

        across axis =
            case axis of
                Across ->
                    Down

                Down ->
                    Across

        dwindle axis depth head rest =
            case rest of
                [] ->
                    Leaf head

                next :: more ->
                    Split
                        { key = base ("dwindle/" ++ String.fromInt depth)
                        , axis =
                            if modBy 2 depth == 0 then
                                axis

                            else
                                across axis
                        , parts = [ ( 1, Leaf head ), ( 1, dwindle axis (depth + 1) next more ) ]
                        }
    in
    case now.layout of
        Monocle _ _ ->
            Maybe.map Leaf (focusedOf now.tiles)

        Tiled tiler axis ->
            case tilesOf now.tiles of
                [] ->
                    Nothing

                [ only ] ->
                    Just (Leaf only)

                first :: second :: rest ->
                    Just
                        (case tiler of
                            Even ->
                                evenly
                                    (base
                                        (case axis of
                                            Across ->
                                                "columns"

                                            Down ->
                                                "rows"
                                        )
                                    )
                                    axis
                                    (first :: second :: rest)

                            Master ->
                                Split
                                    { key =
                                        base
                                            (case axis of
                                                Across ->
                                                    "master"

                                                Down ->
                                                    "master-below"
                                            )
                                    , axis = axis
                                    , parts =
                                        [ ( 62, Leaf first )
                                        , ( 38
                                          , case rest of
                                                [] ->
                                                    Leaf second

                                                _ ->
                                                    evenly
                                                        (base
                                                            (case axis of
                                                                Across ->
                                                                    "stack"

                                                                Down ->
                                                                    "stack-below"
                                                            )
                                                        )
                                                        (across axis)
                                                        (second :: rest)
                                          )
                                        ]
                                    }

                            Dwindle ->
                                dwindle axis 0 first (second :: rest)
                        )


rects : Rect -> (String -> Int -> Maybe Int) -> Tree -> List ( String, Rect )
rects area size laid =
    case laid of
        Leaf key ->
            [ ( key, area ) ]

        Split split ->
            let
                declared =
                    List.map (\( weight, _ ) -> max 1 weight) split.parts

                sized =
                    List.indexedMap (\index _ -> Maybe.andThen (\pixels -> if pixels > 0 then Just pixels else Nothing) (size split.key index)) split.parts

                weights =
                    if List.all (\found -> found /= Nothing) sized then
                        List.map (Maybe.withDefault 1) sized

                    else
                        declared

                total =
                    List.sum weights

                length =
                    case split.axis of
                        Across ->
                            area.width

                        Down ->
                            area.height

                cut upTo =
                    length * upTo // total

                bounds =
                    List.reverse
                        (Tuple.second
                            (List.foldl (\weight ( sum, done ) -> ( sum + weight, ( cut sum, cut (sum + weight) ) :: done )) ( 0, [] ) weights)
                        )
            in
            List.concat
                (List.map2
                    (\( from, to ) ( _, part ) ->
                        rects
                            (case split.axis of
                                Across ->
                                    { area | x = area.x + from, width = to - from }

                                Down ->
                                    { area | y = area.y + from, height = to - from }
                            )
                            size
                            part
                    )
                    bounds
                    split.parts
                )


toward : Toward -> List ( String, Rect ) -> String -> Maybe String
toward direction placed from =
    let
        overlap low high otherLow otherHigh =
            min high otherHigh - max low otherLow

        measured =
            List.head (List.filter (\( key, _ ) -> key == from) placed)

        score origin ( key, rect ) =
            let
                ( gap, shared, offset ) =
                    case direction of
                        Rightward ->
                            ( rect.x - (origin.x + origin.width), overlap origin.y (origin.y + origin.height) rect.y (rect.y + rect.height), abs ((2 * rect.y + rect.height) - (2 * origin.y + origin.height)) )

                        Leftward ->
                            ( origin.x - (rect.x + rect.width), overlap origin.y (origin.y + origin.height) rect.y (rect.y + rect.height), abs ((2 * rect.y + rect.height) - (2 * origin.y + origin.height)) )

                        Downward ->
                            ( rect.y - (origin.y + origin.height), overlap origin.x (origin.x + origin.width) rect.x (rect.x + rect.width), abs ((2 * rect.x + rect.width) - (2 * origin.x + origin.width)) )

                        Upward ->
                            ( origin.y - (rect.y + rect.height), overlap origin.x (origin.x + origin.width) rect.x (rect.x + rect.width), abs ((2 * rect.x + rect.width) - (2 * origin.x + origin.width)) )
            in
            if key /= from && gap >= 0 && shared > 0 then
                Just { key = key, gap = gap, shared = shared, offset = offset }

            else
                Nothing

        better a b =
            if a.gap /= b.gap then
                a.gap < b.gap

            else if a.shared /= b.shared then
                a.shared > b.shared

            else
                a.offset < b.offset
    in
    Maybe.andThen
        (\( _, origin ) ->
            Maybe.map .key
                (List.foldl
                    (\candidate best ->
                        case best of
                            Nothing ->
                                Just candidate

                            Just found ->
                                if better candidate found then
                                    Just candidate

                                else
                                    best
                    )
                    Nothing
                    (List.filterMap (score origin) placed)
                )
        )
        measured


swap : String -> Tiling -> Tiling
swap other tiling =
    case focused tiling of
        Just key ->
            if key == other then
                tiling

            else
                onCurrent
                    (\space ->
                        let
                            swapped found =
                                if found == key then
                                    other

                                else if found == other then
                                    key

                                else
                                    found

                            keys =
                                List.map swapped (tilesOf space.tiles)
                        in
                        if List.member other (tilesOf space.tiles) then
                            { space | tiles = listed (Maybe.withDefault 0 (indexOf key keys)) keys }

                        else
                            space
                    )
                    tiling

        Nothing ->
            tiling


nudge : Toward -> Int -> Tree -> String -> Maybe { split : String, handle : Int, by : Int }
nudge direction by laid key =
    let
        path found =
            case found of
                Leaf leaf ->
                    if leaf == key then
                        Just []

                    else
                        Nothing

                Split split ->
                    List.head
                        (List.filterMap identity
                            (List.indexedMap (\index ( _, part ) -> Maybe.map (\below -> ( split.key, split.axis, ( index, List.length split.parts ) ) :: below) (path part)) split.parts)
                        )

        ( wanted, forward ) =
            case direction of
                Rightward ->
                    ( Across, True )

                Leftward ->
                    ( Across, False )

                Downward ->
                    ( Down, True )

                Upward ->
                    ( Down, False )

        along =
            List.reverse (List.filter (\( _, axis, _ ) -> axis == wanted) (Maybe.withDefault [] (path laid)))

        signed =
            if forward then
                by

            else
                negate by

        edge ( split, _, ( index, count ) ) =
            if forward && index < count - 1 then
                Just { split = split, handle = index, by = signed }

            else if not forward && index > 0 then
                Just { split = split, handle = index - 1, by = signed }

            else
                Nothing

        other ( split, _, ( index, count ) ) =
            if forward && index > 0 then
                Just { split = split, handle = index - 1, by = signed }

            else if not forward && index < count - 1 then
                Just { split = split, handle = index, by = signed }

            else
                Nothing
    in
    case List.filterMap edge along of
        found :: _ ->
            Just found

        [] ->
            List.head (List.filterMap other along)


moveBeside : String -> String -> Side -> Tiling -> Tiling
moveBeside key target side tiling =
    let
        keys =
            (current tiling).tiles
    in
    if key == target || not (List.member key keys) || not (List.member target keys) then
        tiling

    else
        let
            rest =
                List.filter (\found -> found /= key) keys

            at =
                Maybe.withDefault 0 (indexOf target rest)
                    + (case side of
                        Before ->
                            0

                        After ->
                            1
                      )

            moved =
                List.take at rest ++ key :: List.drop at rest
        in
        onCurrent (\space -> { space | tiles = listed at moved }) tiling
