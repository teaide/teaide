module Arrange exposing (Arrangement, Change(..), Documents, Mark(..), Visibility(..), apply, attach, commit, empty, kept, loaded, marked, maximized, named, picked, placed, placements, size, started, tiled, visibility)

{-| The person's arrangement of a workspace pack: what the shell keeps over the program's defaults, per named layout (each split's pane sizes, which docks and panes show, which item each stack or rail shows, the files marked as viewed in each review, where the person placed views, the maximized pane, a tiled centre's workspaces, a start screen's groups of tiles) and across layouts (the open documents of this device). The core keeps it in its layout store by person, form of device and device (`core/layout/store.ml`); the shell applies a gesture's changes at once and commits them once per gesture.
-}

import Dict exposing (Dict)
import Json.Encode as Encode
import Mosaic
import Placement
import Protocol exposing (Command(..), DeviceForm, FramePane, LayoutChange(..), LayoutFold(..), LayoutPlace(..), TileAxis(..), TileSize(..), TileZoom(..), Tiler(..), ViewedMark(..))
import Tiling


{-| Whether a dock or a pane shows.
-}
type Visibility
    = Shown
    | Hidden


{-| Whether a file of a review is marked as viewed.
-}
type Mark
    = Viewed
    | Unviewed


type alias Sheet =
    { sizes : Dict String (Dict String Int)
    , shown : Dict String Visibility
    , picks : Dict String String
    , marks : Dict String (List String)
    , placed : Dict String Placement.Place
    , maximized : Maybe FramePane
    , tiled : Maybe Tiling.Saved
    , start : Maybe Mosaic.Mosaic
    }


{-| The documents open in the centre: each group's tab keys and the shown one, and the focused group.
-}
type alias Documents =
    { groups : List { tabs : List String, active : String }, focused : Int }


type alias Arrangement =
    { sheets : Dict String Sheet, documents : Maybe Documents }


{-| One change of a finished gesture.
-}
type Change
    = Resized String (List ( String, Int ))
    | Toggled String Visibility
    | Picked String String
    | Arranged Documents
    | Marked String String Mark
    | Placed String Placement.Place
    | Unplaced String
    | Maximized FramePane
    | Restored
    | Reset
    | Tiled Tiling.Saved
    | Started Mosaic.Mosaic


empty : Arrangement
empty =
    { sheets = Dict.empty, documents = Nothing }


apply : String -> Change -> Arrangement -> Arrangement
apply layout change arrangement =
    let
        blank =
            { sizes = Dict.empty, shown = Dict.empty, picks = Dict.empty, marks = Dict.empty, placed = Dict.empty, maximized = Nothing, tiled = Nothing, start = Nothing }

        sheet edit =
            { arrangement | sheets = Dict.insert layout (edit (Maybe.withDefault blank (Dict.get layout arrangement.sheets))) arrangement.sheets }
    in
    case change of
        Resized split sizes ->
            sheet (\found -> { found | sizes = Dict.insert split (Dict.fromList sizes) found.sizes })

        Toggled pane shown ->
            sheet (\found -> { found | shown = Dict.insert pane shown found.shown })

        Picked host item ->
            sheet (\found -> { found | picks = Dict.insert host item found.picks })

        Marked review file mark ->
            sheet
                (\found ->
                    { found
                        | marks =
                            Dict.insert review
                                (case mark of
                                    Viewed ->
                                        file :: List.filter (\other -> other /= file) (Maybe.withDefault [] (Dict.get review found.marks))

                                    Unviewed ->
                                        List.filter (\other -> other /= file) (Maybe.withDefault [] (Dict.get review found.marks))
                                )
                                found.marks
                    }
                )

        Placed view place ->
            sheet (\found -> { found | placed = Dict.insert view place found.placed })

        Unplaced view ->
            sheet (\found -> { found | placed = Dict.remove view found.placed })

        Maximized pane ->
            sheet (\found -> { found | maximized = Just pane })

        Restored ->
            sheet (\found -> { found | maximized = Nothing })

        Reset ->
            sheet (\found -> { blank | marks = found.marks })

        Arranged arranged ->
            { arrangement | documents = Just arranged }

        Tiled saved ->
            sheet (\found -> { found | tiled = Just saved })

        Started mosaic ->
            sheet (\found -> { found | start = Just mosaic })


kept : String -> String -> Arrangement -> Encode.Value
kept layout split arrangement =
    Maybe.withDefault Encode.null
        (Maybe.map (\sizes -> Encode.object (List.map (\( pane, size ) -> ( pane, Encode.int size )) (Dict.toList sizes)))
            (Maybe.andThen (\found -> Dict.get split found.sizes) (Dict.get layout arrangement.sheets))
        )


visibility : String -> String -> Arrangement -> Maybe Visibility
visibility layout pane arrangement =
    Maybe.andThen (\found -> Dict.get pane found.shown) (Dict.get layout arrangement.sheets)


{-| The person's own layouts: each one's name and the layout it was made from (the picks `named:<name>` of the sheet "", "" once deleted).
-}
named : Arrangement -> List ( String, String )
named arrangement =
    List.filterMap
        (\( host, base ) ->
            if String.startsWith "named:" host && not (String.isEmpty base) then
                Just ( String.dropLeft 6 host, base )

            else
                Nothing
        )
        (Maybe.withDefault [] (Maybe.map (\sheet -> Dict.toList sheet.picks) (Dict.get "" arrangement.sheets)))


picked : String -> String -> Arrangement -> Maybe String
picked layout host arrangement =
    Maybe.andThen (\found -> Dict.get host found.picks) (Dict.get layout arrangement.sheets)


marked : String -> String -> Arrangement -> List String
marked layout review arrangement =
    Maybe.withDefault [] (Maybe.andThen (\found -> Dict.get review found.marks) (Dict.get layout arrangement.sheets))


placements : String -> Arrangement -> List ( String, Placement.Place )
placements layout arrangement =
    Maybe.withDefault [] (Maybe.map (\found -> Dict.toList found.placed) (Dict.get layout arrangement.sheets))


placed : String -> String -> Arrangement -> Maybe Placement.Place
placed layout view arrangement =
    Maybe.andThen (\found -> Dict.get view found.placed) (Dict.get layout arrangement.sheets)


started : String -> Arrangement -> Maybe Mosaic.Mosaic
started layout arrangement =
    Maybe.andThen .start (Dict.get layout arrangement.sheets)


tiled : String -> Arrangement -> Maybe Tiling.Saved
tiled layout arrangement =
    Maybe.andThen .tiled (Dict.get layout arrangement.sheets)


maximized : String -> Arrangement -> Maybe FramePane
maximized layout arrangement =
    Maybe.andThen .maximized (Dict.get layout arrangement.sheets)


attach : { device : String, form : DeviceForm } -> Command
attach at =
    LayoutAttach { device = at.device, form = at.form }


commit : { device : String, form : DeviceForm, layout : String } -> List Change -> Command
commit at changes =
    LayoutCommit
        { device = at.device
        , form = at.form
        , layout = at.layout
        , changes =
            List.map
                (\change ->
                    case change of
                        Resized split sizes ->
                            LayoutResized { split = split, sizes = List.map (\( pane, size ) -> { pane = pane, size = size }) sizes }

                        Toggled pane Shown ->
                            LayoutFolded { pane = pane, fold = PaneOpen }

                        Toggled pane Hidden ->
                            LayoutFolded { pane = pane, fold = PaneShut }

                        Picked host item ->
                            LayoutPicked { host = host, item = item }

                        Arranged arranged ->
                            LayoutArranged { groups = arranged.groups, focused = arranged.focused }

                        Marked review file Viewed ->
                            LayoutMarked { review = review, file = file, mark = FileViewed }

                        Marked review file Unviewed ->
                            LayoutMarked { review = review, file = file, mark = FileUnviewed }

                        Placed view (Placement.InStack stack index) ->
                            LayoutPlaced { view = view, place = PlacedInStack { stack = stack, index = index } }

                        Placed view (Placement.Floating rect) ->
                            LayoutPlaced { view = view, place = PlacedFloating rect }

                        Unplaced view ->
                            LayoutUnplaced { view = view }

                        Maximized pane ->
                            LayoutMaximized { pane = pane }

                        Restored ->
                            LayoutRestored

                        Reset ->
                            LayoutReset

                        Started mosaic ->
                            LayoutStart
                                { groups =
                                    List.map
                                        (\group ->
                                            { name = group.name
                                            , tiles =
                                                List.map
                                                    (\tile ->
                                                        { key = tile.key
                                                        , size =
                                                            case tile.size of
                                                                Mosaic.Small ->
                                                                    TileSmall

                                                                Mosaic.Medium ->
                                                                    TileMedium

                                                                Mosaic.Wide ->
                                                                    TileWide

                                                                Mosaic.Large ->
                                                                    TileLarge
                                                        }
                                                    )
                                                    group.tiles
                                            }
                                        )
                                        (Mosaic.groups mosaic)
                                }

                        Tiled saved ->
                            LayoutTiled
                                { spaces =
                                    List.map
                                        (\space ->
                                            let
                                                ( tiler, axis, zoom ) =
                                                    case space.layout of
                                                        Tiling.Tiled laid along ->
                                                            ( laid, along, TilesLaid )

                                                        Tiling.Monocle laid along ->
                                                            ( laid, along, TilesMonocle )
                                            in
                                            { space = space.space
                                            , tiler =
                                                case tiler of
                                                    Tiling.Dwindle ->
                                                        TiledDwindle

                                                    Tiling.Master ->
                                                        TiledMaster

                                                    Tiling.Even ->
                                                        TiledEven
                                            , axis =
                                                case axis of
                                                    Tiling.Across ->
                                                        TilesAcross

                                                    Tiling.Down ->
                                                        TilesDown
                                            , zoom = zoom
                                            , tiles = space.tiles
                                            , focus = space.focus
                                            }
                                        )
                                        saved.spaces
                                , current = saved.current
                                }
                )
                changes
        }


loaded : { sheets : List Protocol.LayoutSheet, documents : Maybe Protocol.TabDocuments } -> Arrangement
loaded arranged =
    { sheets =
        Dict.fromList
            (List.map
                (\sheet ->
                    ( sheet.name
                    , { sizes = Dict.fromList (List.map (\split -> ( split.split, Dict.fromList (List.map (\pane -> ( pane.pane, pane.size )) split.panes) )) sheet.sizes)
                      , shown =
                            Dict.fromList
                                (List.map
                                    (\pane ->
                                        ( pane.pane
                                        , case pane.fold of
                                            PaneOpen ->
                                                Shown

                                            PaneShut ->
                                                Hidden
                                        )
                                    )
                                    sheet.shown
                                )
                      , picks = Dict.fromList (List.map (\pick -> ( pick.host, pick.item )) sheet.picks)
                      , marks = Dict.fromList (List.map (\marks -> ( marks.review, marks.files )) sheet.marks)
                      , placed =
                            Dict.fromList
                                (List.map
                                    (\place ->
                                        ( place.view
                                        , case place.place of
                                            PlacedInStack stack ->
                                                Placement.InStack stack.stack stack.index

                                            PlacedFloating rect ->
                                                Placement.Floating rect
                                        )
                                    )
                                    sheet.placed
                                )
                      , maximized = sheet.maximized
                      , tiled =
                            Maybe.map
                                (\kept ->
                                    { spaces =
                                        List.map
                                            (\space ->
                                                let
                                                    tiler =
                                                        case space.tiler of
                                                            TiledDwindle ->
                                                                Tiling.Dwindle

                                                            TiledMaster ->
                                                                Tiling.Master

                                                            TiledEven ->
                                                                Tiling.Even

                                                    axis =
                                                        case space.axis of
                                                            TilesAcross ->
                                                                Tiling.Across

                                                            TilesDown ->
                                                                Tiling.Down
                                                in
                                                { space = space.space
                                                , layout =
                                                    case space.zoom of
                                                        TilesLaid ->
                                                            Tiling.Tiled tiler axis

                                                        TilesMonocle ->
                                                            Tiling.Monocle tiler axis
                                                , tiles = space.tiles
                                                , focus = space.focus
                                                }
                                            )
                                            kept.spaces
                                    , current = kept.current
                                    }
                                )
                                sheet.tiled
                      , start =
                            Maybe.map
                                (\kept ->
                                    Mosaic.make
                                        (List.map
                                            (\group ->
                                                { name = group.name
                                                , tiles =
                                                    List.map
                                                        (\tile ->
                                                            { key = tile.key
                                                            , size =
                                                                case tile.size of
                                                                    TileSmall ->
                                                                        Mosaic.Small

                                                                    TileMedium ->
                                                                        Mosaic.Medium

                                                                    TileWide ->
                                                                        Mosaic.Wide

                                                                    TileLarge ->
                                                                        Mosaic.Large
                                                            }
                                                        )
                                                        group.tiles
                                                }
                                            )
                                            kept.groups
                                        )
                                )
                                sheet.start
                      }
                    )
                )
                arranged.sheets
            )
    , documents = Maybe.map (\documents -> { groups = documents.groups, focused = documents.focused }) arranged.documents
    }


size : String -> String -> String -> Arrangement -> Maybe Int
size layout split pane arrangement =
    Maybe.andThen (\found -> Maybe.andThen (Dict.get pane) (Dict.get split found.sizes)) (Dict.get layout arrangement.sheets)
