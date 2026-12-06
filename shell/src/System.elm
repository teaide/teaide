module System exposing (Front(..), Queue, front, items, keep, queue, waiting)

{-| The system layer's queue (docs/home.md §4): what waits on the person, oldest first, each once by its key, with what the person put aside left out. The banner and the pill show its front, one at a time, and count the rest.
-}


{-| What waits, oldest first, each key once; built only by `queue`.
-}
type Queue a
    = Queue (List a)


{-| The queue's front: nothing waits, or the oldest item and how many more wait behind it.
-}
type Front a
    = Calm
    | Showing a Int


queue : { key : a -> String, aside : List String } -> List a -> Queue a
queue by arrived =
    Queue
        (List.reverse
            (Tuple.first
                (List.foldl
                    (\item ( kept, seen ) ->
                        let
                            key =
                                by.key item
                        in
                        if List.member key seen || List.member key by.aside then
                            ( kept, seen )

                        else
                            ( item :: kept, key :: seen )
                    )
                    ( [], [] )
                    arrived
                )
            )
        )


front : Queue a -> Front a
front (Queue held) =
    case held of
        [] ->
            Calm

        oldest :: behind ->
            Showing oldest (List.length behind)


items : Queue a -> List a
items (Queue held) =
    held


waiting : Queue a -> Int
waiting (Queue held) =
    List.length held


keep : (a -> Maybe b) -> Queue a -> Queue b
keep pick (Queue held) =
    Queue (List.filterMap pick held)
