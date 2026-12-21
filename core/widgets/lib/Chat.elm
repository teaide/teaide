module Chat exposing (Activity, Appearance(..), Minutes(..), Phase(..), Subject(..), Turn, activeFor, appear, listen, opened, shown)

{-| The person's chats, for a widget they let in (board K, level 2). It needs a `chat` section in app.json and the
person's Allow on the app's consent card; nothing gets it by default.

    subscriptions _ =
        Chat.listen GotActivity

    view model =
        Chat.appear Chat.Inline (card model)

`Chat.listen` tells whether the person is in a chat now (`chat`, its key such as "goal:g1"), their whole minutes in
chats, and the newest turn of any chat as it started or finished; a turn's `words` come only with `"reads": "words"`.
`Chat.opened` gives what the person opened with this widget from a chat line (Open with ▾ on an Edited line, for
`"opens": [ { "subject": "file.changed" } ]`), or `Nothing` before they do.
`Chat.shown` gives the refs a chat's own turn opened on the person's screen (`teaide:file/…`, `teaide:diff/…`),
newest last.
`Chat.appear` is the root of the view: `Inline` draws the view as a card in the chat thread, `Banner` over the
composer, `Cover { seconds, skipped }` over the whole screen for at most the seconds app.json grants, always with a
Skip that sends `skipped`. The agents keep working underneath. A view without `Chat.appear` does not show in chats.

-}

import Feed
import Json.Decode as Decode
import Live
import Widget exposing (Widget)


{-| What a chat line is about: a file the chat changed (its checkout, path, text before and after, and whether it is
undecided, accepted or discarded), a file it read, a chat's changes, a link, a command it ran.
-}
type Subject
    = FileChanged { checkout : String, path : String, before : String, after : String, standing : String }
    | FileRead { checkout : String, path : String, line : Maybe Int }
    | Changes
    | Link { url : String }
    | CommandRan { command : String, outcome : String }


{-| Whether a turn started (the person's words went out) or finished (the reply came back).
-}
type Phase
    = Started
    | Finished


{-| The newest turn of any chat: numbered, its chat's key, and its words only with `"reads": "words"`.
-}
type alias Turn =
    { number : Int, chat : String, phase : Phase, words : Maybe String }


{-| The chat the person is in now (Nothing while they are elsewhere), their whole minutes in chats, and the newest turn.
-}
type alias Activity =
    { chat : Maybe String, minutes : Int, turn : Maybe Turn }


type Minutes
    = Minutes Int


{-| Where the view shows: a card in the thread, a banner over the composer, or the whole screen.
-}
type Appearance msg
    = Inline
    | Banner
    | Cover { seconds : Int, skipped : msg }


listen : (Activity -> msg) -> Sub msg
listen toMsg =
    let
        turn =
            Decode.map4 (\number chat phase words -> { number = number, chat = chat, phase = phase, words = words })
                (Decode.field "number" Decode.int)
                (Decode.field "chat" Decode.string)
                (Decode.field "phase" Decode.string
                    |> Decode.map
                        (\phase ->
                            if phase == "started" then
                                Started

                            else
                                Finished
                        )
                )
                (Decode.oneOf [ Decode.map Just (Decode.field "words" Decode.string), Decode.succeed Nothing ])

        activity =
            Decode.map3 (\chat minutes newest -> { chat = chat, minutes = minutes, turn = newest })
                (Decode.oneOf [ Decode.field "chat" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.field "minutes" Decode.int, Decode.succeed 0 ])
                (Decode.oneOf [ Decode.map Just (Decode.field "turn" turn), Decode.succeed Nothing ])
    in
    Live.listen "chat" (\value -> toMsg (Result.withDefault { chat = Nothing, minutes = 0, turn = Nothing } (Decode.decodeValue activity value)))


opened : (Maybe Subject -> msg) -> Sub msg
opened toMsg =
    let
        text name =
            Decode.index 1 (Decode.field name Decode.string)

        subject =
            Feed.constructor
                |> Decode.andThen
                    (\kind ->
                        case kind of
                            "file.changed" ->
                                Decode.map5 (\checkout path before after standing -> FileChanged { checkout = checkout, path = path, before = before, after = after, standing = standing })
                                    (text "checkout")
                                    (text "path")
                                    (text "before")
                                    (text "after")
                                    (Decode.index 1 (Decode.field "standing" Feed.constructor))

                            "file.read" ->
                                Decode.map3 (\checkout path line -> FileRead { checkout = checkout, path = path, line = line })
                                    (text "checkout")
                                    (text "path")
                                    (Decode.index 1 (Decode.field "line" (Decode.nullable Decode.int)))

                            "changes" ->
                                Decode.succeed Changes

                            "link" ->
                                Decode.map (\url -> Link { url = url }) (text "url")

                            "command.ran" ->
                                Decode.map2 (\command outcome -> CommandRan { command = command, outcome = outcome }) (text "command") (Decode.index 1 (Decode.field "outcome" Feed.constructor))

                            _ ->
                                Decode.fail ("not a subject: " ++ kind)
                    )
    in
    Live.listen "chat.opened" (\value -> toMsg (Result.toMaybe (Decode.decodeValue subject value)))


{-| How many whole periods of so many minutes the person has spent in chats: `Chat.activeFor (Chat.Minutes 20) TimeToRest`
gives 1 after 20 minutes, 2 after 40.
-}
activeFor : Minutes -> (Int -> msg) -> Sub msg
activeFor (Minutes every) toMsg =
    listen (\found -> toMsg (found.minutes // max 1 every))


appear : Appearance msg -> Widget msg -> Widget msg
appear appearance body =
    case appearance of
        Inline ->
            Widget.appearing "inline" body

        Banner ->
            Widget.appearing "banner" body

        Cover cover ->
            Widget.covering cover body


{-| The refs chats' own turns opened on the person's screen, newest last.
-}
shown : (List String -> msg) -> Sub msg
shown toMsg =
    let
        opening =
            Decode.index 0 Decode.string
                |> Decode.andThen
                    (\constructor ->
                        case constructor of
                            "open" ->
                                Decode.map Just (Decode.index 1 (Decode.field "ref" Decode.string))

                            _ ->
                                Decode.succeed Nothing
                    )

        refs =
            Decode.map (List.filterMap identity) (Decode.at [ "payload", "ops" ] (Decode.list opening))
    in
    Live.listen "question.arranged" (\value -> toMsg (Result.withDefault [] (Decode.decodeValue (Decode.map List.concat (Decode.list refs)) value)))
