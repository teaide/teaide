module Chats exposing (Event(..), view)

{-| The Chats app (the mock-ups G and the phone): the Ask threads in a list on the left, each with its icon and word, and the thread picked in a column in the middle, the person's turns as bubbles, the answers as text, the steps as one line, and a composer at the bottom. On a phone the list and the thread are two screens, the thread pushed in from the right with a way back. Drawn from the threads the core lists (`Threads`) and the one it reads (`Conversation`).
-}

import Conversation exposing (Author(..), Body(..), Talk(..))
import Html exposing (Html)
import Markdown
import Protocol exposing (QuestionFault(..))
import Threads
import Ui.Chat
import Ui.Os


{-| What the person did in Chats: picked a thread, went back to the list, started a new chat, wrote in the composer, sent it.
-}
type Event
    = Picked String
    | Back
    | Started
    | Wrote String
    | Sent


view : (Event -> msg) -> { rows : List Threads.Row, talk : Maybe Talk, thread : Maybe Conversation.Thread, draft : String } -> List (Html msg)
view event drawn =
    let
        picked =
            case drawn.talk of
                Just (Talking talking) ->
                    Just talking.id

                _ ->
                    Nothing

        open =
            Maybe.andThen (\id -> Maybe.andThen (\thread -> if thread.id == id then Just thread else Nothing) drawn.thread) picked

        stateOf thread =
            case ( thread.pending, List.head (List.reverse thread.turns) ) of
                ( Just _, _ ) ->
                    ( Ui.Os.Busy, "◐ working" )

                ( Nothing, Just { body } ) ->
                    case body of
                        Unanswered _ ->
                            ( Ui.Os.Bad, "✕ not answered" )

                        Answered _ ->
                            ( Ui.Os.Good, "✓ answered" )

                        Said _ ->
                            ( Ui.Os.Busy, "◐ asked" )

                ( Nothing, Nothing ) ->
                    ( Ui.Os.Quiet, "○ empty" )

        row found =
            let
                ( tone, word ) =
                    Maybe.withDefault
                        ( Ui.Os.Quiet
                        , "○ "
                            ++ String.fromInt found.turns
                            ++ (if found.turns == 1 then
                                    " turn"

                                else
                                    " turns"
                               )
                        )
                        (Maybe.map stateOf (Maybe.andThen (\thread -> if thread.id == found.id then Just thread else Nothing) open))
            in
            { key = found.id, title = found.title, tone = tone, word = word }

        faultText fault =
            case fault of
                AskNeverCompiled _ ->
                    "its program never compiled"

                AskUnreachable _ ->
                    "the model could not be reached"

                AskExhausted ->
                    "it wrote too many programs without an answer"

                AskUnanswered ->
                    "the model gave no answer"

                AskHoleOpen hole ->
                    "it left a question open: " ++ hole.question

                AskStopped _ ->
                    "it was stopped"

                AskCrashed crashed ->
                    "it broke while it worked: " ++ crashed.reason

        turn found =
            case found.body of
                Said said ->
                    Ui.Chat.You { turn = Just found.id, text = said.text }
                        :: (if List.isEmpty said.steps then
                                []

                            else
                                [ Ui.Chat.Steps { turn = Nothing, tone = Ui.Os.Good, text = String.join " · " (List.map (\step -> "✓ " ++ step) said.steps) } ]
                           )

                Answered answered ->
                    [ Ui.Chat.Answer { turn = found.id, body = Markdown.view (\_ -> Nothing) answered.text } ]

                Unanswered fault ->
                    [ Ui.Chat.Steps { turn = Just found.id, tone = Ui.Os.Bad, text = "✕ Not answered: " ++ faultText fault } ]

        working text =
            Ui.Chat.Steps { turn = Nothing, tone = Ui.Os.Busy, text = "◐ " ++ text }

        turns =
            case ( drawn.talk, open ) of
                ( Just (Talking _), Just shown ) ->
                    List.concatMap turn shown.turns
                        ++ Maybe.withDefault [] (Maybe.map (\pending -> [ working (Maybe.withDefault "Reading the project" (List.head (List.reverse pending.steps))) ]) shown.pending)

                ( Just (Talking _), Nothing ) ->
                    [ working "Opening the thread" ]

                ( Just (Starting question), _ ) ->
                    [ Ui.Chat.You { turn = Nothing, text = question }, working "Starting a read-only session" ]

                ( Nothing, _ ) ->
                    [ Ui.Chat.Invitation "What should we look into? Ask about the project; the answer reads the code and changes nothing." ]
    in
    [ Ui.Chat.view
        (Maybe.withDefault Ui.Chat.ListShown (Maybe.map (\_ -> Ui.Chat.ThreadShown) drawn.talk))
        { list = Ui.Chat.list { picked = picked, rows = List.map row drawn.rows, onPick = \id -> event (Picked id), onNew = event Started }
        , thread =
            Ui.Chat.thread
                { title = Maybe.withDefault "New chat" (Maybe.map .title open)
                , onBack = event Back
                , turns = turns
                , composer = Ui.Chat.composer { draft = drawn.draft, onInput = \text -> event (Wrote text), onSend = event Sent }
                }
        }
    ]
