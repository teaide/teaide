module Visits exposing (Visits, arrive, back, earlier, forward, later, none)

{-| Where an app has been, for its Back and Forward (the app bar's ‹ ›, ⌘[ and ⌘], a mouse's side buttons, the phone's back): the places before the one shown, newest first, the one shown, and the places Back stepped away from, nearest first. Arriving somewhere new forgets the way forward, as a browser does; at most 50 places are kept behind.
-}


{-| An app's way back and forward: nowhere yet, or the place shown with the places on either side of it.
-}
type Visits a
    = Unvisited
    | Visiting { earlier : List a, here : a, later : List a }


none : Visits a
none =
    Unvisited


arrive : (a -> place) -> { left : Maybe a, came : a } -> Visits a -> Visits a
arrive place moved visits =
    case visits of
        Unvisited ->
            Visiting { earlier = List.filter (\left -> place left /= place moved.came) (Maybe.withDefault [] (Maybe.map List.singleton moved.left)), here = moved.came, later = [] }

        Visiting at ->
            if place at.here == place moved.came then
                Visiting { at | here = moved.came }

            else
                Visiting { earlier = List.take 50 (Maybe.withDefault at.here moved.left :: at.earlier), here = moved.came, later = [] }


back : a -> Visits a -> Maybe ( a, Visits a )
back now visits =
    case visits of
        Visiting at ->
            Maybe.map (\previous -> ( previous, Visiting { earlier = List.drop 1 at.earlier, here = previous, later = now :: at.later } )) (List.head at.earlier)

        Unvisited ->
            Nothing


forward : a -> Visits a -> Maybe ( a, Visits a )
forward now visits =
    case visits of
        Visiting at ->
            Maybe.map (\next -> ( next, Visiting { earlier = now :: at.earlier, here = next, later = List.drop 1 at.later } )) (List.head at.later)

        Unvisited ->
            Nothing


earlier : Visits a -> Maybe a
earlier visits =
    case visits of
        Visiting at ->
            List.head at.earlier

        Unvisited ->
            Nothing


later : Visits a -> Maybe a
later visits =
    case visits of
        Visiting at ->
            List.head at.later

        Unvisited ->
            Nothing
