module Review exposing (Answer(..), Author(..), Change(..), Chat(..), Line(..), Problem(..), Pull, Remark, Step, comment, edit, history, remove, send)

{-| A chat's review of a pull request, as the person who pressed, for a widget whose app.json holds
`"review": "reads"` (history) or `"review": "acts"` (also comment, edit, remove and send) in `rights.modules`.
`Review.history` gives each step so far: the pull request opened, a comment written or changed, one removed, what the
agent would answer, the review sent. `Review.comment` adds a comment on a line the pull request's diff shows,
`Review.edit` puts new words in place of one not sent yet, `Review.remove` takes it out, and `Review.send` sends the
answer, the words and every comment not sent yet to GitHub, in one review under the person's name; each asks first.

    update msg model =
        case msg of
            Send ->
                ( model, Live.attempt Tried (Review.send (Review.Thread "c1") Review.Approve "Good fix, thank you.") )

-}

import Agent exposing (Task)
import Feed
import Json.Decode as Decode
import Json.Encode as Encode
import Live


{-| A chat by its id: a goal's, or a thread's.
-}
type Chat
    = Goal String
    | Thread String


{-| A line of a file as it was before the pull request, or as the pull request leaves it.
-}
type Line
    = Before Int
    | After Int


type Author
    = Person
    | Model String


type Answer
    = OnlyComment
    | Approve
    | AskForChanges


type alias Remark =
    { id : String, by : Author, path : String, line : Line, text : String }


type alias Pull =
    { repository : String, number : Int, title : String, author : String, base : String, head : String, url : String }


{-| What a step did to the review.
-}
type Change
    = Opened Pull
    | Commented Remark
    | Removed String
    | Suggested Answer String
    | Sent Answer String


{-| One step: its place among all steps, the chat, and what it did.
-}
type alias Step =
    { at : Int, chat : Chat, change : Change }


{-| Why a call did not happen.
-}
type Problem
    = NoPullRequest
    | NothingToSend
    | AlreadySent
    | NotOnALineOfTheDiff
    | NotAllowed
    | NobodyPressed
    | Declined
    | NotGranted
    | Failed String


comment : Chat -> { path : String, line : Line } -> String -> Task Problem ()
comment chat place text =
    written chat [] place text


edit : Chat -> String -> { path : String, line : Line } -> String -> Task Problem ()
edit chat remark place text =
    written chat [ ( "remark", Encode.string remark ) ] place text


written : Chat -> List ( String, Encode.Value ) -> { path : String, line : Line } -> String -> Task Problem ()
written chat remark place text =
    let
        side name number =
            Encode.list identity [ Encode.string name, Encode.object [ ( "line", Encode.int number ) ] ]

        line =
            case place.line of
                Before number ->
                    side "old_line" number

                After number ->
                    side "new_line" number
    in
    done (Elm.Kernel.Agent.call "review.remark" (command "review.remark" chat (remark ++ [ ( "path", Encode.string place.path ), ( "line", line ), ( "text", Encode.string text ) ])))


remove : Chat -> String -> Task Problem ()
remove chat remark =
    done (Elm.Kernel.Agent.call "review.drop" (command "review.drop" chat [ ( "remark", Encode.string remark ) ]))


send : Chat -> Answer -> String -> Task Problem ()
send chat answer words =
    let
        said =
            case answer of
                OnlyComment ->
                    "review_comment"

                Approve ->
                    "review_approve"

                AskForChanges ->
                    "review_changes"
    in
    done (Elm.Kernel.Agent.call "review.send" (command "review.send" chat [ ( "answer", Encode.string said ), ( "words", Encode.string words ) ]))


history : (List Step -> msg) -> Sub msg
history toMsg =
    let
        answer =
            Feed.constructor
                |> Decode.andThen
                    (\word ->
                        case word of
                            "review_comment" ->
                                Decode.succeed OnlyComment

                            "review_approve" ->
                                Decode.succeed Approve

                            "review_changes" ->
                                Decode.succeed AskForChanges

                            _ ->
                                Decode.fail ("not an answer: " ++ word)
                    )

        tagged choices =
            Decode.index 0 Decode.string
                |> Decode.andThen (\word -> Maybe.withDefault (Decode.fail word) (List.head (List.filterMap (\( name, decoder ) -> if name == word then Just (Decode.index 1 decoder) else Nothing) choices)))

        chat =
            tagged [ ( "goal", Decode.map Goal (Decode.field "goal" Decode.string) ), ( "thread", Decode.map Thread (Decode.field "conversation" Decode.string) ) ]

        remark =
            Decode.map5 Remark
                (Decode.field "remark" Decode.string)
                (Decode.field "by" (Decode.oneOf [ tagged [ ( "remark_by_model", Decode.map Model (Decode.field "name" Decode.string) ) ], Decode.succeed Person ]))
                (Decode.field "path" Decode.string)
                (Decode.field "line" (tagged [ ( "old_line", Decode.map Before (Decode.field "line" Decode.int) ), ( "new_line", Decode.map After (Decode.field "line" Decode.int) ) ]))
                (Decode.field "text" Decode.string)

        pull =
            Decode.map7 Pull
                (Decode.field "repository" Decode.string)
                (Decode.field "number" Decode.int)
                (Decode.field "title" Decode.string)
                (Decode.field "author" Decode.string)
                (Decode.field "base" Decode.string)
                (Decode.field "head" Decode.string)
                (Decode.field "url" Decode.string)

        steps change value =
            toMsg (Result.withDefault [] (Decode.decodeValue (Decode.list (Decode.map3 Step (Decode.field "seq" Decode.int) (Decode.at [ "payload", "session" ] chat) (Decode.field "payload" change))) value))
    in
    Sub.batch
        [ Live.listen "pull_review.opened" (steps (Decode.map Opened (Decode.field "pull" pull)))
        , Live.listen "pull_review.remarked" (steps (Decode.map Commented (Decode.field "remark" remark)))
        , Live.listen "pull_review.dropped" (steps (Decode.map Removed (Decode.field "remark" Decode.string)))
        , Live.listen "pull_review.worded" (steps (Decode.map2 Suggested (Decode.field "answer" answer) (Decode.field "words" Decode.string)))
        , Live.listen "pull_review.sent" (steps (Decode.map2 Sent (Decode.field "answer" answer) (Decode.field "url" Decode.string)))
        ]


command : String -> Chat -> List ( String, Encode.Value ) -> Encode.Value
command kind chat fields =
    let
        session =
            case chat of
                Goal goal ->
                    Encode.list identity [ Encode.string "goal", Encode.object [ ( "goal", Encode.string goal ) ] ]

                Thread conversation ->
                    Encode.list identity [ Encode.string "thread", Encode.object [ ( "conversation", Encode.string conversation ) ] ]
    in
    Encode.object [ ( "kind", Encode.string kind ), ( "payload", Encode.object (( "session", session ) :: fields) ) ]


done : Task String Decode.Value -> Task Problem ()
done call =
    let
        problem said =
            case said of
                "review_missing" ->
                    NoPullRequest

                "review_empty" ->
                    NothingToSend

                "remark_empty" ->
                    NothingToSend

                "remark_settled" ->
                    AlreadySent

                "remark_misplaced" ->
                    NotOnALineOfTheDiff

                "not_permitted" ->
                    NotAllowed

                "beyond_other_chat" ->
                    NotAllowed

                "unattended" ->
                    NobodyPressed

                "declined" ->
                    Declined

                _ ->
                    if String.startsWith "the manifest does not grant" said then
                        NotGranted

                    else
                        Failed said
    in
    call |> Agent.mapErr problem |> Agent.andThen (\_ -> Agent.succeed ())
