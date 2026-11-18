module Feed exposing (Feed(..), decode, map, withDefault)

{-| What a widget has from one live source: still waiting, the data, or why there is none.

    Got value ->
        ( { model | issues = Feed.decode issues value }, Cmd.none )

and in `view`, `case model.issues of Feed.Waiting -> ... ; Feed.Ready list -> ... ; Feed.Refused error -> ... ; Feed.Garbled report -> ...`.
A source that failed in its integration arrives as `{"error": ...}` and becomes `Refused` with that error.

-}

import Json.Decode as Decode


type Feed a
    = Waiting
    | Ready a
      -- The integration's own error, as it sent it under "error".
    | Refused Decode.Value
      -- The decoder's report on data that did not fit.
    | Garbled String


decode : Decode.Decoder a -> Decode.Value -> Feed a
decode decoder value =
    case Decode.decodeValue (Decode.oneOf [ Decode.map Ready decoder, Decode.map Refused (Decode.field "error" Decode.value) ]) value of
        Ok feed ->
            feed

        Err error ->
            Garbled (Decode.errorToString error)


map : (a -> b) -> Feed a -> Feed b
map f feed =
    case feed of
        Waiting ->
            Waiting

        Ready a ->
            Ready (f a)

        Refused error ->
            Refused error

        Garbled report ->
            Garbled report


withDefault : a -> Feed a -> a
withDefault fallback feed =
    case feed of
        Ready a ->
            a

        Waiting ->
            fallback

        Refused _ ->
            fallback

        Garbled _ ->
            fallback
