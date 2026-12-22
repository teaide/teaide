module Asked exposing (Asked(..), Wish(..), connecting, read)

{-| What the start field holds when no project is open, read once as it is typed, in English or Russian: a recent project by name after @, a folder path, a git URL, an SSH target, or the words left once verbs and fillers are dropped. Pure Elm on strings: the shell compiles it, and the core's property tests interpret the same module.
-}


type Asked
    = Mention String
    | FolderPath String
    | GitUrl String
    | SshTarget String
    | Words Wish String


{-| What the verbs around the words asked for, when they said it.
-}
type Wish
    = ToOpen
    | ToClone
    | ToConnect
    | Unsaid


read : String -> Asked
read text =
    let
        trimmed =
            String.trim text

        startsWithAny prefixes candidate =
            List.any (\prefix -> String.startsWith prefix candidate) prefixes

        schemes =
            [ "https://", "http://", "ssh://", "git://", "git@", "file://" ]

        pathStarts =
            [ "/", "~", "./", "../" ]

        lowered word =
            String.map
                (\char ->
                    let
                        code =
                            Char.toCode char
                    in
                    if code >= 0x0410 && code <= 0x042F then
                        Char.fromCode (code + 32)

                    else if code == 0x0401 then
                        Char.fromCode 0x0451

                    else
                        Char.toLower char
                )
                word

        unpunctuated word =
            if startsWithAny [ ",", ";", "!", "?", ")", "»", "\"", "'" ] (String.right 1 word) && String.length word > 1 then
                unpunctuated (String.dropRight 1 word)

            else if String.endsWith "." word && not (String.endsWith ".." word || String.endsWith "/." word) && String.length word > 1 then
                unpunctuated (String.dropRight 1 word)

            else
                word

        asUrl word =
            if startsWithAny schemes word && String.length word > 6 then
                Just (GitUrl word)

            else if startsWithAny [ "github.com/", "gitlab.com/", "bitbucket.org/", "codeberg.org/" ] (lowered word) && List.length (List.filter (\part -> not (String.isEmpty part)) (String.split "/" word)) >= 3 then
                Just (GitUrl ("https://" ++ word))

            else if String.endsWith ".git" word && String.length word > 4 then
                Just (GitUrl word)

            else
                Nothing

        asPath word =
            if startsWithAny pathStarts word then
                Just (FolderPath word)

            else
                Nothing

        asMention word =
            if String.startsWith "@" word && String.length word > 1 then
                Just (Mention (String.dropLeft 1 word))

            else
                Nothing

        asHost word =
            if String.contains "@" word && not (String.startsWith "@" word) && not (String.endsWith "@" word) then
                Just (SshTarget word)

            else
                Nothing

        firstOf readers candidates =
            List.head (List.filterMap (\candidate -> List.head (List.filterMap (\reader -> reader candidate) readers)) candidates)

        quoted =
            List.filterMap
                (\( at, part ) ->
                    if modBy 2 at == 1 then
                        Just (String.trim part)

                    else
                        Nothing
                )
                (List.indexedMap Tuple.pair (String.split "\"" (List.foldl (\mark sofar -> String.replace mark "\"" sofar) trimmed [ "'", "«", "»", "“", "”", "`" ])))

        tokens =
            List.map unpunctuated (List.map (\word -> String.dropLeft (if startsWithAny [ "(", "«", "\"", "'" ] word then 1 else 0) word) (String.words trimmed))

        verbs =
            [ ( ToClone, [ "склонир", "клонир", "скачай", "скачать" ], [ "clone", "cloning", "fetch", "download" ] )
            , ( ToConnect, [ "подключ", "подсоедин", "зайди", "зайти" ], [ "connect", "ssh", "login" ] )
            , ( ToOpen, [ "откр", "перейд", "покаж", "загруз", "запуст" ], [ "open", "opening", "show", "load", "launch", "start" ] )
            ]

        fillers =
            [ "the", "a", "an", "my", "this", "that", "to", "into", "in", "on", "from", "with", "please", "pls", "plz", "me", "can", "you", "could", "would", "let", "lets", "let's", "go", "i", "want", "need", "up", "project", "projects", "folder", "folders", "directory", "dir", "repo", "repository", "git", "host", "server", "machine", "and", "now", "проект", "проекта", "проекты", "папку", "папка", "папки", "каталог", "директорию", "репозиторий", "репозитория", "репо", "репу", "мой", "мою", "моя", "мне", "меня", "у", "этот", "эту", "это", "к", "ко", "в", "во", "на", "из", "с", "со", "по", "и", "а", "пожалуйста", "плиз", "пж", "давай", "хочу", "можешь", "можно", "надо", "нужно", "сервер", "серверу", "хост", "хосту", "машину", "машине", "гит" ]

        wishOf word =
            List.head
                (List.filterMap
                    (\( wish, stems, words ) ->
                        if startsWithAny stems word || List.member word words then
                            Just wish

                        else
                            Nothing
                    )
                    verbs
                )

        partial word =
            String.length word >= 3 && List.any (\known -> String.startsWith word known) (fillers ++ List.concatMap (\( _, stems, words ) -> stems ++ words) verbs)

        isLast at =
            at == List.length tokens - 1

        wanted =
            Maybe.withDefault Unsaid (List.head (List.filterMap (\word -> wishOf (lowered word)) tokens))

        named =
            List.filterMap
                (\( at, word ) ->
                    let
                        low =
                            lowered word
                    in
                    case ( wishOf low, List.member low fillers || (partial low && not (isLast at)) ) of
                        ( Just _, _ ) ->
                            Nothing

                        ( Nothing, True ) ->
                            Nothing

                        ( Nothing, False ) ->
                            Just word
                )
                (List.indexedMap Tuple.pair tokens)
    in
    if String.startsWith "@" trimmed then
        Mention (String.trim (String.dropLeft 1 trimmed))

    else if startsWithAny schemes trimmed || (String.endsWith ".git" trimmed && (startsWithAny pathStarts trimmed || not (String.contains " " trimmed))) then
        GitUrl trimmed

    else if startsWithAny pathStarts trimmed then
        FolderPath trimmed

    else if String.contains "@" trimmed && not (String.contains " " trimmed) then
        SshTarget trimmed

    else
        case firstOf [ asUrl, asPath ] quoted of
            Just found ->
                found

            Nothing ->
                Maybe.withDefault (Words wanted (String.join " " named)) (firstOf [ asUrl, asPath, asMention, asHost ] tokens)


{-| Whether what was typed asks to connect over SSH, and with what in the Host field: an address as typed, a host of
the person's own ssh config named after the verb, or nothing yet. Anything else is not for the SSH sheet.
-}
connecting : List String -> String -> Maybe String
connecting known text =
    case read text of
        SshTarget target ->
            Just target

        Words ToConnect "" ->
            Just ""

        Words ToConnect named ->
            if List.member named known then
                Just named

            else
                Nothing

        _ ->
            Nothing
