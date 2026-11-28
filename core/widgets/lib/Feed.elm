module Feed exposing (Feed(..), decode, map, withDefault)

{-| What a widget has from one live source: still waiting, the data, or why there is none.

    Got value ->
        ( { model | issues = Feed.decode issues value }, Cmd.none )

and in `view`, `case model.issues of Feed.Waiting -> ... ; Feed.Ready list -> ... ; Feed.Refused error -> ... ; Feed.Garbled report -> ...`.
A source that failed in its integration arrives as `{"error": ...}` and becomes `Refused` with that error.

-}

import Json.Decode as Decode
import Json.Encode as Encode


type Feed a
    = Waiting
    | Ready a
      -- The integration's own error, as it sent it under "error".
    | Refused Decode.Value
      -- One line on data that did not fit: where, what was expected, and a short excerpt of what came.
    | Garbled String


decode : Decode.Decoder a -> Decode.Value -> Feed a
decode decoder value =
    case Decode.decodeValue (Decode.oneOf [ Decode.map Ready decoder, Decode.map Refused (Decode.field "error" Decode.value) ]) value of
        Ok feed ->
            feed

        Err error ->
            let
                walk path problem =
                    case problem of
                        Decode.Field name inner ->
                            walk (path ++ "." ++ name) inner

                        Decode.Index index inner ->
                            walk (path ++ "[" ++ String.fromInt index ++ "]") inner

                        Decode.OneOf (first :: _) ->
                            walk path first

                        Decode.OneOf [] ->
                            ( path, "no decoder fit", "" )

                        Decode.Failure message found ->
                            ( path, message, Encode.encode 0 found )

                ( at, expected, found ) =
                    walk "" error

                excerpt =
                    if String.length found > 80 then
                        String.left 77 found ++ "…"

                    else
                        found
            in
            Garbled
                ("The data did not fit at "
                    ++ (if String.isEmpty at then
                            "the top"

                        else
                            String.dropLeft 1 at
                       )
                    ++ ": "
                    ++ String.left 120 (Maybe.withDefault expected (List.head (String.lines expected)))
                    ++ (if String.isEmpty excerpt then
                            ""

                        else
                            "; it found " ++ excerpt
                       )
                )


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
