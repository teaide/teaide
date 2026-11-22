module Placement exposing (Axis(..), Grid(..), Grids, Place(..), Placed, Rect, Tree(..), effective, frozen, holding, stackKeys)

{-| Where the person's placements put a pack's views (docs/os.md §3.2): the docks' grids as the program declared them, with each placed view taken out of its default stack and put where the person moved it (a stack, at an index) or floating over the workbench. Stacks and splits keep the key the program's structure gave them, so the person's picks and sizes still find them; a stack left empty disappears and a split left with one part becomes that part (a split the program nests in one of its axis stays as declared). A placement of a view the program no longer declares, or into a stack it no longer has, stays dormant and the view keeps its default place. `frozen` writes a dock as it stands back as a program declares one: each stack showing what the person picked (by the stack's key), each split weighted by the sizes the person left (by the split's key and the part's index); Save layout as code writes it, so the saved layout with no arrangement on top stands as the arrangement made it. Pure Elm on lists only: the shell compiles it, and the core's property tests interpret the same module.
-}


type Axis
    = Across
    | Down


{-| A dock's arrangement as the program declares it.
-}
type Grid
    = Split Axis (List ( Int, Grid ))
    | Stack (List String) String (List String)


{-| A dock's arrangement after the placements, each split and stack under its key.
-}
type Tree
    = Parted { key : String, axis : Axis, parts : List ( Int, Tree ) }
    | Stacked { key : String, before : List String, shown : String, after : List String }


type alias Rect =
    { x : Int, y : Int, width : Int, height : Int }


{-| Where the person put a view: into a stack (by its key, or a dock's name for the dock's first stack) before the view at an index, or floating.
-}
type Place
    = InStack String Int
    | Floating Rect


type alias Grids =
    { left : Maybe Grid, right : Maybe Grid, bottom : Maybe Grid }


type alias Placed =
    { left : Maybe Tree, right : Maybe Tree, bottom : Maybe Tree, floating : List ( String, Rect ) }


{-| Where a placement resolved to.
-}
type Target
    = IntoStack String Int
    | IntoDock String Int
    | Afloat Rect


stackKeys : Maybe Tree -> List String
stackKeys tree =
    case tree of
        Nothing ->
            []

        Just (Stacked stack) ->
            [ stack.key ]

        Just (Parted split) ->
            List.concatMap (\( _, part ) -> stackKeys (Just part)) split.parts


holding : List String -> Tree -> Maybe { key : String, before : List String, shown : String, after : List String }
holding views tree =
    case tree of
        Stacked stack ->
            if List.any (\view -> List.member view views) (stack.before ++ stack.shown :: stack.after) then
                Just stack

            else
                Nothing

        Parted split ->
            List.head (List.filterMap (\( _, part ) -> holding views part) split.parts)


frozen : (String -> Maybe String) -> (String -> Int -> Maybe Int) -> Tree -> Grid
frozen pick size tree =
    case tree of
        Stacked stack ->
            let
                views =
                    stack.before ++ stack.shown :: stack.after

                front =
                    Maybe.withDefault stack.shown
                        (Maybe.andThen
                            (\picked ->
                                if List.member picked views then
                                    Just picked

                                else
                                    Nothing
                            )
                            (pick stack.key)
                        )

                before =
                    List.foldr
                        (\view kept ->
                            if view == front then
                                []

                            else
                                view :: kept
                        )
                        []
                        views
            in
            Stack before front (List.drop (List.length before + 1) views)

        Parted split ->
            Split split.axis (List.indexedMap (\index ( weight, part ) -> ( max 1 (Maybe.withDefault weight (size split.key index)), frozen pick size part )) split.parts)


effective : List String -> List ( String, Place ) -> Grids -> Placed
effective declared placements grids =
    let
        labelled key grid =
            case grid of
                Stack before shown after ->
                    Stacked { key = key, before = before, shown = shown, after = after }

                Split axis parts ->
                    Parted { key = key, axis = axis, parts = List.indexedMap (\index ( weight, part ) -> ( max 1 weight, labelled (key ++ "/" ++ String.fromInt index) part )) parts }

        docks =
            [ ( "left", Maybe.map (labelled "left") grids.left ), ( "right", Maybe.map (labelled "right") grids.right ), ( "bottom", Maybe.map (labelled "bottom") grids.bottom ) ]

        known =
            List.concatMap (\( _, tree ) -> stackKeys tree) docks

        resolved =
            List.filterMap
                (\( view, place ) ->
                    if not (List.member view declared) then
                        Nothing

                    else
                        case place of
                            Floating rect ->
                                Just ( view, Afloat rect )

                            InStack key index ->
                                if List.member key known then
                                    Just ( view, IntoStack key index )

                                else
                                    case List.filter (\( name, _ ) -> name == key) docks of
                                        [ ( name, Nothing ) ] ->
                                            Just ( view, IntoDock name index )

                                        [ ( _, Just tree ) ] ->
                                            Maybe.map (\first -> ( view, IntoStack first index )) (List.head (stackKeys (Just tree)))

                                        _ ->
                                            Nothing
                )
                (List.foldr
                    (\( view, place ) kept ->
                        if List.any (\( other, _ ) -> other == view) kept then
                            kept

                        else
                            ( view, place ) :: kept
                    )
                    []
                    placements
                )

        moved =
            List.map Tuple.first resolved

        arriving key =
            List.sortBy Tuple.second
                (List.filterMap
                    (\( view, target ) ->
                        case target of
                            IntoStack wanted index ->
                                if wanted == key then
                                    Just ( view, index )

                                else
                                    Nothing

                            IntoDock wanted index ->
                                if wanted == key then
                                    Just ( view, index )

                                else
                                    Nothing

                            Afloat _ ->
                                Nothing
                    )
                    resolved
                )

        inserted views arrivals =
            List.foldl (\( view, index ) found -> List.take index found ++ view :: List.drop index found) views arrivals

        takeUntil wanted views =
            case views of
                [] ->
                    []

                view :: rest ->
                    if view == wanted then
                        []

                    else
                        view :: takeUntil wanted rest

        stacked key shown views =
            case views of
                [] ->
                    Nothing

                first :: _ ->
                    let
                        front =
                            if List.member shown views then
                                shown

                            else
                                first

                        before =
                            takeUntil front views
                    in
                    Just (Stacked { key = key, before = before, shown = front, after = List.drop (List.length before + 1) views })

        pruned tree =
            case tree of
                Stacked stack ->
                    stacked stack.key stack.shown (inserted (List.filter (\view -> not (List.member view moved)) (stack.before ++ stack.shown :: stack.after)) (arriving stack.key))

                Parted split ->
                    let
                        parts =
                            List.filterMap (\( weight, part ) -> Maybe.map (\kept -> ( weight, kept )) (pruned part)) split.parts
                    in
                    case parts of
                        [] ->
                            Nothing

                        [ ( _, only ) ] ->
                            Just only

                        _ ->
                            Just (Parted { split | parts = parts })

        dock name =
            case List.filter (\( found, _ ) -> found == name) docks of
                [ ( _, Just tree ) ] ->
                    pruned tree

                _ ->
                    Maybe.andThen (\( first, _ ) -> stacked name first (inserted [] (arriving name))) (List.head (arriving name))
    in
    { left = dock "left"
    , right = dock "right"
    , bottom = dock "bottom"
    , floating =
        List.filterMap
            (\( view, target ) ->
                case target of
                    Afloat rect ->
                        Just ( view, rect )

                    _ ->
                        Nothing
            )
            resolved
    }
