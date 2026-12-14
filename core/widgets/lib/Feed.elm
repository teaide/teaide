module Feed exposing (Feed(..), answered, constructor, decode, map, reason, withDefault)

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
    | Refused Encode.Value
      -- One line on data that did not fit: where, what was expected, and a short excerpt of what came.
    | Garbled String


{-| Which case of a variant came: `"changes"`, or the first of `["link", {"url": "..."}]`, whose fields are at `Json.Decode.index 1`.
-}
constructor : Decode.Decoder String
constructor =
    Decode.oneOf [ Decode.string, Decode.index 0 Decode.string ]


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


{-| What a call answered, as a Feed: the call's error is Refused, an answer that does not fit is Garbled.
-}
answered : Decode.Decoder a -> Result String Decode.Value -> Feed a
answered decoder result =
    case result of
        Ok value ->
            decode decoder value

        Err reason ->
            Refused (Encode.string reason)


{-| An integration's error as one line for the person: its message, its code and what it concerns, or the error itself cut short.
-}
reason : Encode.Value -> String
reason error =
    let
        text key =
            Decode.decodeValue (Decode.field key Decode.string) error

        shown =
            case ( Decode.decodeValue Decode.string error, text "message", text "code" ) of
                ( Ok said, _, _ ) ->
                    said

                ( Err _, Ok message, _ ) ->
                    message

                ( Err _, Err _, Ok code ) ->
                    String.replace "_" " " code
                        ++ (case Decode.decodeValue (Decode.field "id" Decode.string) error of
                                Ok id ->
                                    ": " ++ id

                                Err _ ->
                                    ""
                           )

                ( Err _, Err _, Err _ ) ->
                    Encode.encode 0 error
    in
    if String.length shown > 200 then
        String.left 199 shown ++ "…"

    else
        shown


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
