module Feed exposing (Feed(..), decode, map, withDefault)

{-| What a widget has from one live source: still waiting, the data, or why it could not be read.

    Got value ->
        ( { model | issues = Feed.decode issues value }, Cmd.none )

and in `view`, `case model.issues of Feed.Waiting -> ... ; Feed.Ready list -> ... ; Feed.Broken reason -> ...`.
A source that failed in its integration arrives as `{"error": "..."}` and becomes `Broken`.

-}

import Json.Decode as Decode


type Feed a
    = Waiting
    | Ready a
    | Broken String


decode : Decode.Decoder a -> Decode.Value -> Feed a
decode decoder value =
    case Decode.decodeValue (Decode.oneOf [ Decode.map Ready decoder, Decode.map Broken (Decode.field "error" Decode.string) ]) value of
        Ok feed ->
            feed

        Err error ->
            Broken (Decode.errorToString error)


map : (a -> b) -> Feed a -> Feed b
map f feed =
    case feed of
        Waiting ->
            Waiting

        Ready a ->
            Ready (f a)

        Broken reason ->
            Broken reason


withDefault : a -> Feed a -> a
withDefault fallback feed =
    case feed of
        Ready a ->
            a

        Waiting ->
            fallback

        Broken _ ->
            fallback
