module Web exposing (Address, address, href)

{-| An address on the web an agent's words link to: `http` or `https` only, with a host and no sign-in part.
-}


type Address
    = Address String


address : String -> Maybe Address
address written =
    let
        lowered =
            String.toLower written

        scheme =
            List.head (List.filter (\each -> String.startsWith each lowered) [ "https://", "http://" ])

        printed c =
            Char.toCode c > 32 && Char.toCode c /= 127 && not (String.contains (String.fromChar c) "\\\"<>`")

        host each =
            String.toList (String.dropLeft (String.length each) written)
                |> List.foldl
                    (\c ( taken, going ) ->
                        if going && not (List.member c [ '/', '?', '#' ]) then
                            ( c :: taken, True )

                        else
                            ( taken, False )
                    )
                    ( [], True )
                |> Tuple.first
    in
    Maybe.andThen
        (\each ->
            if String.all printed written && not (List.isEmpty (host each)) && not (List.member '@' (host each)) then
                Just (Address written)

            else
                Nothing
        )
        scheme


href : Address -> String
href (Address written) =
    written
