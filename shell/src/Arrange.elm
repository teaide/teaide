module Arrange exposing (Arrangement, Change(..), Documents, Edits, Mark(..), Visibility(..), apply, attach, commit, empty, homed, kept, loaded, marked, named, picked)

{-| The person's arrangement of a workspace pack: what the shell keeps over the program's defaults, per named layout (each split's pane sizes, which panes show, which item each stack or rail shows, the files marked as viewed in each review, the widgets taken off a home screen and put on it) and across layouts (the open documents of this device). The core keeps it in its layout store by person, form of device and device (`core/layout/store.ml`); the shell applies a gesture's changes at once and commits them once per gesture.
-}

import Dict exposing (Dict)
import Json.Encode as Encode
import Mosaic
import Protocol exposing (Command(..), DeviceForm, LayoutChange(..), LayoutFold(..), TileSize(..), ViewedMark(..))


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
    , home : Maybe Edits
    }


{-| What the person changed on a home screen: the widgets they took off it, and the ones they put on it, in order.
-}
type alias Edits =
    { hidden : List String, added : List Mosaic.Tile }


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
    | Reset
    | Homed Edits


empty : Arrangement
empty =
    { sheets = Dict.empty, documents = Nothing }


apply : String -> Change -> Arrangement -> Arrangement
apply layout change arrangement =
    let
        blank =
            { sizes = Dict.empty, shown = Dict.empty, picks = Dict.empty, marks = Dict.empty, home = Nothing }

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

        Reset ->
            sheet (\found -> { blank | marks = found.marks })

        Arranged arranged ->
            { arrangement | documents = Just arranged }

        Homed edits ->
            sheet (\found -> { found | home = Just edits })


kept : String -> String -> Arrangement -> Encode.Value
kept layout split arrangement =
    Maybe.withDefault Encode.null
        (Maybe.map (\sizes -> Encode.object (List.map (\( pane, size ) -> ( pane, Encode.int size )) (Dict.toList sizes)))
            (Maybe.andThen (\found -> Dict.get split found.sizes) (Dict.get layout arrangement.sheets))
        )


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


homed : String -> Arrangement -> Maybe Edits
homed layout arrangement =
    Maybe.andThen .home (Dict.get layout arrangement.sheets)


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

                        Reset ->
                            LayoutReset

                        Homed edits ->
                            LayoutHome { hidden = edits.hidden, added = List.map (\tile -> { key = tile.key, size = tileSize tile.size }) edits.added }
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
                      , home = Maybe.map (\layout -> { hidden = layout.hidden, added = List.map (\tile -> { key = tile.key, size = mosaicSize tile.size }) layout.added }) sheet.home
                      }
                    )
                )
                arranged.sheets
            )
    , documents = Maybe.map (\documents -> { groups = documents.groups, focused = documents.focused }) arranged.documents
    }


tileSize : Mosaic.Size -> TileSize
tileSize size =
    case size of
        Mosaic.Small ->
            TileSmall

        Mosaic.Medium ->
            TileMedium

        Mosaic.Wide ->
            TileWide

        Mosaic.Large ->
            TileLarge


mosaicSize : TileSize -> Mosaic.Size
mosaicSize size =
    case size of
        TileSmall ->
            Mosaic.Small

        TileMedium ->
            Mosaic.Medium

        TileWide ->
            Mosaic.Wide

        TileLarge ->
            Mosaic.Large
