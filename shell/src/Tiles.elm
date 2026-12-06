module Tiles exposing (Edge(..), Event(..), Form(..), Kind(..), Leading(..), Mark(..), Opening(..), Session, Space, Tile, assigned, documentKey, effective, idle, kindOf, reference, view)

{-| The compositor's tiled centre (`Desktop.Tiles`, the tiled preset): the current workspace's tiles laid out by `Tiling` as nested `x-split`s whose panes are tiles, each a 24 px title bar over an empty slot its surface is positioned on (`x-slot`, docs/os.md §4.5), so retiling, moving or switching workspaces never recreates an editor or a terminal. Dragging a gap is the split's own sash (120 Hz, nothing to the core until one commit); dragging a title bar onto another tile swaps the two (its middle) or puts the tile beside it (its edges). In monocle, and on a phone, one tile shows at a time under a tab strip of the workspace's tiles. The person's tiling is kept in their arrangement (`Arrange.Tiled`); the compositor's session (the leader, the marked workspaces, where the next document opens) is not.
-}

import Arrange exposing (Arrangement)
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, property)
import Html.Events
import Html.Keyed
import Json.Decode as Decode
import Json.Encode as Encode
import Tiling exposing (Tiling)
import Widget


{-| A kind of document a workspace takes.
-}
type Kind
    = Files
    | Reviews
    | Screens
    | Places


{-| A workspace as the program declares it: its name, its layout, its tiles' keys in order, the documents among them (to open when the workspace first shows), and the kinds of document it takes.
-}
type alias Space =
    { name : String, layout : Tiling.Layout, tiles : List String, refs : List Widget.Ref, takes : List Kind }


{-| Whether a document tile has unsaved changes, is read only, or neither.
-}
type Mark
    = Clean
    | Dirty
    | ReadOnly


{-| What a tile's title bar says and holds: its title, its icon, a detail (a file's folder), its mark, and the actions its content lifts into the bar.
-}
type alias Tile msg =
    { title : String, icon : String, detail : String, mark : Mark, actions : List (Html msg) }


{-| Whether the leader was pressed and the next key is awaited.
-}
type Leading
    = Idle
    | Armed


{-| Where the next document the person opens goes: into the focused editor tile (or the workspace's first one), or into a new tile.
-}
type Opening
    = Reusing
    | Spawning


{-| The compositor's own state of a tiled centre, never committed: the leader, the workspaces marked because something landed on them, where the next document opens.
-}
type alias Session =
    { leading : Leading, urgent : List Int, opening : Opening }


idle : Session
idle =
    { leading = Idle, urgent = [], opening = Reusing }


{-| Where a dragged tile was dropped on another: its middle (swap) or an edge (beside it).
-}
type Edge
    = Middle
    | Before
    | After


{-| What the person did in the tiled centre.
-}
type Event
    = Arranged Tiling.Op
    | Focused String
    | Dropped String String Edge
    | Sent String Int
    | Closed String
    | LeaderPressed
    | LeaderKey String (List String)
    | LeaderDone


{-| Whether tiles are laid out side by side, or shown one at a time (a phone, monocle).
-}
type Form
    = Wide
    | Narrow


effective : String -> List Space -> Arrangement -> (String -> Bool) -> Tiling
effective layout declared arrangement present =
    Tiling.present present
        (Maybe.withDefault (Tiling.start (List.map (\space -> { layout = space.layout, tiles = space.tiles }) declared))
            (Maybe.map Tiling.restored (Arrange.tiled layout arrangement))
        )


documentKey : Widget.Ref -> Maybe String
documentKey ref =
    Maybe.map (\key -> "tab:" ++ key)
        (case ref of
            Widget.FileRef path ->
                Just path

            Widget.LineRef path _ ->
                Just path

            Widget.ReviewRef diff ->
                Just ("doc:review:" ++ diff)

            Widget.HostedRef name ->
                Just ("doc:widget:" ++ name)

            Widget.BoardRef ->
                Just "doc:board"

            Widget.GalleryRef ->
                Just "doc:gallery"

            Widget.ProjectsRef ->
                Just "doc:projects"

            Widget.StoreRef ->
                Just "doc:store"

            Widget.NewestReviewRef ->
                Nothing

            Widget.ThreadRef _ ->
                Nothing
        )


reference : String -> Maybe Widget.Ref
reference key =
    if String.startsWith "tab:doc:review:" key then
        Just (Widget.ReviewRef (String.dropLeft 15 key))

    else if String.startsWith "tab:doc:widget:" key then
        Just (Widget.HostedRef (String.dropLeft 15 key))

    else
        case key of
            "tab:doc:board" ->
                Just Widget.BoardRef

            "tab:doc:gallery" ->
                Just Widget.GalleryRef

            "tab:doc:projects" ->
                Just Widget.ProjectsRef

            "tab:doc:store" ->
                Just Widget.StoreRef

            _ ->
                if String.startsWith "tab:" key && not (String.contains ":" (String.dropLeft 4 key)) then
                    Just (Widget.FileRef (String.dropLeft 4 key))

                else
                    Nothing


kindOf : String -> Maybe Kind
kindOf key =
    if String.startsWith "tab:doc:review:" key then
        Just Reviews

    else if String.startsWith "tab:doc:widget:" key then
        Just Screens

    else if String.startsWith "tab:doc:" key then
        Just Places

    else if String.startsWith "tab:" key then
        Just Files

    else
        Nothing


assigned : List Space -> String -> Maybe Int
assigned declared key =
    Maybe.andThen
        (\kind -> List.head (List.filterMap identity (List.indexedMap (\index space -> if List.member kind space.takes then Just (index + 1) else Nothing) declared)))
        (kindOf key)


view :
    { event : Event -> msg, resized : String -> List ( String, Int ) -> msg }
    -> { tiling : Tiling, tile : String -> Maybe (Tile msg), kept : String -> Encode.Value, form : Form, empty : Html msg, name : String }
    -> Html msg
view config drawn =
    let
        now =
            Tiling.current drawn.tiling

        laying =
            case ( drawn.form, now.layout ) of
                ( Narrow, _ ) ->
                    Narrow

                ( Wide, Tiling.Monocle _ _ ) ->
                    Narrow

                ( Wide, Tiling.Tiled _ _ ) ->
                    Wide

        sizes text =
            List.filterMap
                (\pair ->
                    case String.split "=" pair of
                        [ pane, size ] ->
                            Maybe.map (\pixels -> ( pane, pixels )) (String.toInt size)

                        _ ->
                            Nothing
                )
                (String.split "," text)

        bar key =
            let
                found =
                    drawn.tile key

                title =
                    Maybe.withDefault key (Maybe.map .title found)
            in
            Html.header
                [ class "wb-tile-bar"
                , attribute "draggable" "true"
                , attribute "data-tile-drag" key
                , Html.Events.onClick (config.event (Focused key))
                , Html.Events.on "dblclick" (Decode.succeed (config.event (Arranged Tiling.ToggleMonocle)))
                ]
                [ Widget.icon (Maybe.withDefault "document" (Maybe.map .icon found)) [ class "wb-tile-icon" ]
                , Html.span [ class "wb-tile-title cds--type-label-01" ] [ Html.text title ]
                , case Maybe.map .mark found of
                    Just Dirty ->
                        Widget.icon "circle--filled" [ class "wb-tile-dirty", attribute "aria-label" "Unsaved" ]

                    Just ReadOnly ->
                        Widget.icon "view" [ class "wb-tile-dirty", attribute "aria-label" "Read only" ]

                    _ ->
                        Html.text ""
                , Html.span [ class "wb-tile-detail cds--type-label-01" ] [ Html.text (Maybe.withDefault "" (Maybe.map .detail found)) ]
                , Html.div [ class "wb-tile-actions" ]
                    (Maybe.withDefault [] (Maybe.map .actions found)
                        ++ [ button "maximize" "Monocle: one tile at a time" (Arranged Tiling.ToggleMonocle)
                           , button "close" "Close the tile" (Closed key)
                           ]
                    )
                ]

        button glyph label event =
            Html.node "cds-icon-button"
                [ attribute "kind" "ghost", attribute "size" "xs", attribute "align" "bottom-right", class "wb-tile-button", attribute "data-tile-action" glyph, Html.Events.onClick (config.event event) ]
                [ Widget.icon glyph [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text label ] ]

        drops key =
            Html.div [ class "wb-tile-drops", attribute "aria-hidden" "true" ]
                (List.map (\edge -> Html.div [ class ("wb-tile-drop wb-tile-drop-" ++ edge), attribute "data-tile-drop" key, attribute "data-tile-edge" edge ] [])
                    [ "middle", "left", "right", "top", "bottom" ]
                )

        focusedClass key =
            if now.focused == Just key then
                "wb-tile wb-tile-focused"

            else
                "wb-tile"

        tile key =
            Html.section [ class (focusedClass key), attribute "data-tile" key ]
                [ bar key
                , Html.node "x-slot" [ attribute "surface" key, class "wb-slot" ] []
                , drops key
                , Html.div [ class "wb-tile-edge", attribute "aria-hidden" "true" ] []
                ]

        laid found =
            case found of
                Tiling.Leaf key ->
                    tile key

                Tiling.Split split ->
                    Html.Keyed.node "x-split"
                        [ class "wb-split wb-tile-split"
                        , property "layout"
                            (Encode.object
                                [ ( "key", Encode.string split.key )
                                , ( "axis"
                                  , Encode.string
                                        (case split.axis of
                                            Tiling.Across ->
                                                "across"

                                            Tiling.Down ->
                                                "down"
                                        )
                                  )
                                , ( "panes"
                                  , Encode.list
                                        (\( index, ( weight, _ ) ) ->
                                            Encode.object
                                                [ ( "key", Encode.string (String.fromInt index) )
                                                , ( "least", Encode.int 96 )
                                                , ( "most", Encode.null )
                                                , ( "share", Encode.int (max 1 weight) )
                                                , ( "fold", Encode.string "open" )
                                                ]
                                        )
                                        (List.indexedMap Tuple.pair split.parts)
                                  )
                                , ( "kept", drawn.kept split.key )
                                ]
                            )
                        , attribute "data-split" split.key
                        , Html.Events.on "split-resized"
                            (Decode.at [ "detail", "key" ] Decode.string
                                |> Decode.andThen
                                    (\key ->
                                        if key == split.key then
                                            Decode.map (\text -> config.resized split.key (sizes text)) (Decode.at [ "detail", "sizes" ] Decode.string)

                                        else
                                            Decode.fail "an inner split's"
                                    )
                            )
                        ]
                        (List.indexedMap
                            (\index ( _, part ) ->
                                ( String.fromInt index ++ ":" ++ partKey part
                                , Html.div [ class "wb-pane wb-tile-pane", attribute "slot" ("pane-" ++ String.fromInt index), attribute "data-pane" (String.fromInt index) ] [ laid part ]
                                )
                            )
                            split.parts
                        )

        partKey part =
            case part of
                Tiling.Leaf key ->
                    key

                Tiling.Split split ->
                    split.key

        switcher =
            Html.div [ class "wb-tile-switcher" ]
                [ Html.node "cds-tabs"
                    [ attribute "value" (Maybe.withDefault "" now.focused)
                    , class "wb-tabs"
                    , Html.Events.on "cds-tabs-selected" (Decode.map (\key -> config.event (Focused key)) (Decode.at [ "detail", "item", "value" ] Decode.string))
                    ]
                    (List.map
                        (\key ->
                            Html.node "cds-tab"
                                [ attribute "value" key, attribute "data-tile-tab" key ]
                                [ Html.text (Maybe.withDefault key (Maybe.map .title (drawn.tile key))) ]
                        )
                        now.tiles
                    )
                ]

        body =
            case laying of
                Narrow ->
                    Maybe.withDefault drawn.empty (Maybe.map (\key -> Html.div [ class "wb-tiles-monocle" ] [ switcher, tile key ]) now.focused)

                Wide ->
                    Maybe.withDefault drawn.empty (Maybe.map laid (Tiling.tree drawn.tiling))
    in
    Html.Keyed.node "div"
        [ class "wb-tiles"
        , attribute "data-space" (String.fromInt now.number)
        , attribute "data-tiling" (Tiling.named now.layout)
        , Html.Events.on "tile-drop"
            (Decode.map3
                (\dragged onto edge ->
                    config.event
                        (Dropped dragged
                            onto
                            (case edge of
                                "middle" ->
                                    Middle

                                "left" ->
                                    Before

                                "top" ->
                                    Before

                                _ ->
                                    After
                            )
                        )
                )
                (Decode.at [ "detail", "tile" ] Decode.string)
                (Decode.at [ "detail", "onto" ] Decode.string)
                (Decode.at [ "detail", "edge" ] Decode.string)
            )
        ]
        [ ( String.fromInt now.number ++ drawn.name ++ Maybe.withDefault "" (Maybe.map partKey (Tiling.tree drawn.tiling)), body ) ]
