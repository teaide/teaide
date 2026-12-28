module Object exposing (Audience(..), Object(..), Viewer(..), parse, reaching)

{-| A thing of TeaIDE by its ref URI (`teaide:<kind>/<percent-encoded id>`, docs/self.md): what the shell opens itself, or a kind only the core opens. A file's URI may end in `#L<line>`, the line it opens at.
-}


type Object
    = FileObject String
    | LineObject String Int
    | DiffObject String
    | ThreadObject String
    | PersonObject String
    | CommandObject String
    | ViewObject String
    | WidgetObject String
    | MachineObject String
    | TerminalObject String
    | StoreObject String
    | CoreObject String


{-| Whose shells open what words named: the speaker's only, everyone's because they said so, or, when no person spoke them, every shell but a guest's.
-}
type Audience
    = OnlyFor String
    | ForEveryone
    | Unsaid


{-| Whose shell this is: a guest's or a member's, by their person id.
-}
type Viewer
    = GuestOf String
    | MemberOf String


reaching : Viewer -> Audience -> List String -> List Object
reaching viewer audience refs =
    let
        reached =
            case ( audience, viewer ) of
                ( OnlyFor speaker, GuestOf person ) ->
                    speaker == person

                ( OnlyFor speaker, MemberOf person ) ->
                    speaker == person

                ( ForEveryone, _ ) ->
                    True

                ( Unsaid, GuestOf _ ) ->
                    False

                ( Unsaid, MemberOf _ ) ->
                    True
    in
    if reached then
        List.filterMap parse refs

    else
        []


parse : String -> Maybe Object
parse uri =
    if String.startsWith "teaide:" uri then
        case String.indexes "/" uri of
            slash :: _ ->
                let
                    rest =
                        String.dropLeft (slash + 1) uri

                    ( encoded, line ) =
                        case String.indexes "#L" rest of
                            at :: _ ->
                                ( String.left at rest, String.toInt (String.dropLeft (at + 2) rest) )

                            [] ->
                                ( rest, Nothing )
                in
                Maybe.andThen
                    (\id ->
                        if String.isEmpty id then
                            Nothing

                        else
                            Just
                                (case ( String.slice 7 slash uri, line ) of
                                    ( "file", Just at ) ->
                                        LineObject id at

                                    ( "file", Nothing ) ->
                                        FileObject id

                                    ( "diff", _ ) ->
                                        DiffObject id

                                    ( "thread", _ ) ->
                                        ThreadObject id

                                    ( "person", _ ) ->
                                        PersonObject id

                                    ( "command", _ ) ->
                                        CommandObject id

                                    ( "view", _ ) ->
                                        ViewObject id

                                    ( "widget", _ ) ->
                                        WidgetObject id

                                    ( "machine", _ ) ->
                                        MachineObject id

                                    ( "terminal", _ ) ->
                                        TerminalObject id

                                    ( "store", _ ) ->
                                        StoreObject id

                                    _ ->
                                        CoreObject uri
                                )
                    )
                    (decoded encoded)

            [] ->
                Nothing

    else
        Nothing


decoded : String -> Maybe String
decoded encoded =
    let
        hex c =
            let
                code =
                    Char.toCode c
            in
            if code >= 48 && code <= 57 then
                Just (code - 48)

            else if code >= 65 && code <= 70 then
                Just (code - 55)

            else if code >= 97 && code <= 102 then
                Just (code - 87)

            else
                Nothing

        utf8 code =
            if code < 128 then
                [ code ]

            else if code < 2048 then
                [ 192 + code // 64, 128 + modBy 64 code ]

            else if code < 65536 then
                [ 224 + code // 4096, 128 + modBy 64 (code // 64), 128 + modBy 64 code ]

            else
                [ 240 + code // 262144, 128 + modBy 64 (code // 4096), 128 + modBy 64 (code // 64), 128 + modBy 64 code ]

        bytes letters =
            case letters of
                [] ->
                    Just []

                '%' :: high :: low :: rest ->
                    Maybe.map3 (\h l more -> (h * 16 + l) :: more) (hex high) (hex low) (bytes rest)

                '%' :: _ ->
                    Nothing

                c :: rest ->
                    Maybe.map (\more -> utf8 (Char.toCode c) ++ more) (bytes rest)

        continued count code rest =
            case ( count, rest ) of
                ( 0, _ ) ->
                    Just ( code, rest )

                ( _, byte :: more ) ->
                    if byte >= 128 && byte < 192 then
                        continued (count - 1) (code * 64 + byte - 128) more

                    else
                        Nothing

                ( _, [] ) ->
                    Nothing

        chars list =
            case list of
                [] ->
                    Just []

                byte :: rest ->
                    Maybe.andThen
                        (\( code, more ) -> Maybe.map (\after -> Char.fromCode code :: after) (chars more))
                        (if byte < 128 then
                            Just ( byte, rest )

                         else if byte >= 194 && byte < 224 then
                            continued 1 (byte - 192) rest

                         else if byte >= 224 && byte < 240 then
                            continued 2 (byte - 224) rest

                         else if byte >= 240 && byte < 245 then
                            continued 3 (byte - 240) rest

                         else
                            Nothing
                        )
    in
    Maybe.map String.fromList (Maybe.andThen chars (bytes (String.toList encoded)))
