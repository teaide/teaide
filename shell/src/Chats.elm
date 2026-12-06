module Chats exposing (Event(..), view)

{-| The Chats app (the mock-ups G and the phone): the Ask threads in a list on the left, each with its icon and word, and the thread picked in a column in the middle, the person's turns as bubbles, the answers as text, the steps as one line, and a composer at the bottom. On a phone the list and the thread are two screens, the thread pushed in from the right with a way back. Drawn from the threads the core lists (`Threads`) and the one it reads (`Conversation`).
-}

import Conversation exposing (Author(..), Body(..), Talk(..))
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import Markdown
import Protocol exposing (QuestionFault(..))
import Threads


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
            Maybe.andThen
                (\id ->
                    Maybe.andThen
                        (\thread ->
                            if thread.id == id then
                                Just thread

                            else
                                Nothing
                        )
                        drawn.thread
                )
                picked

        stateOf thread =
            case ( thread.pending, List.head (List.reverse thread.turns) ) of
                ( Just _, _ ) ->
                    ( "hs-working", "◐ working" )

                ( Nothing, Just { body } ) ->
                    case body of
                        Unanswered _ ->
                            ( "hs-failed", "✕ not answered" )

                        Answered _ ->
                            ( "hs-done", "✓ answered" )

                        Said _ ->
                            ( "hs-working", "◐ asked" )

                ( Nothing, Nothing ) ->
                    ( "hs-quiet", "○ empty" )

        row found =
            let
                ( tone, word ) =
                    Maybe.withDefault
                        ( "hs-quiet"
                        , "○ "
                            ++ String.fromInt found.turns
                            ++ (if found.turns == 1 then
                                    " turn"

                                else
                                    " turns"
                               )
                        ) (Maybe.map stateOf (Maybe.andThen (\thread -> if thread.id == found.id then Just thread else Nothing) open))
            in
            Html.button
                [ class
                    (if Just found.id == picked then
                        "ch-row ch-on"

                     else
                        "ch-row"
                    )
                , attribute "type" "button"
                , attribute "data-chat" found.id
                , Html.Events.onClick (event (Picked found.id))
                ]
                [ Html.span [ class "ch-row-title" ] [ Html.text found.title ], Html.span [ class ("ch-row-word " ++ tone) ] [ Html.text word ] ]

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
                    Html.p [ class "ch-you", attribute "data-turn" found.id ] [ Html.text said.text ]
                        :: (if List.isEmpty said.steps then
                                []

                            else
                                [ Html.p [ class "ch-steps hs-done" ] [ Html.text (String.join " · " (List.map (\step -> "✓ " ++ step) said.steps)) ] ]
                           )

                Answered answered ->
                    [ Html.div [ class "ch-agent", attribute "data-turn" found.id ] [ Markdown.view (\_ -> Nothing) answered.text ] ]

                Unanswered fault ->
                    [ Html.p [ class "ch-steps hs-failed", attribute "data-turn" found.id ] [ Html.text ("✕ Not answered: " ++ faultText fault) ] ]

        thread =
            case ( drawn.talk, open ) of
                ( Just (Talking _), Just shown ) ->
                    List.concatMap turn shown.turns
                        ++ Maybe.withDefault [] (Maybe.map (\pending -> [ Html.p [ class "ch-steps hs-working" ] [ Html.text ("◐ " ++ Maybe.withDefault "Reading the project" (List.head (List.reverse pending.steps))) ] ]) shown.pending)

                ( Just (Talking _), Nothing ) ->
                    [ Html.p [ class "ch-steps hs-working" ] [ Html.text "◐ Opening the thread" ] ]

                ( Just (Starting question), _ ) ->
                    [ Html.p [ class "ch-you" ] [ Html.text question ], Html.p [ class "ch-steps hs-working" ] [ Html.text "◐ Starting a read-only session" ] ]

                ( Nothing, _ ) ->
                    [ Html.p [ class "ch-agent ch-empty" ] [ Html.text "What should we look into? Ask about the project; the answer reads the code and changes nothing." ] ]

        title =
            Maybe.withDefault "New chat" (Maybe.map .title open)

        composer =
            Html.div [ class "ch-composer" ]
                (List.concatMap
                    (\( field, words, form ) ->
                        [ Html.label [ class ("hs-sr ch-" ++ form), attribute "for" field ] [ Html.text "Message" ]
                        , Html.input
                            [ id field
                            , class ("ch-say ch-" ++ form)
                            , attribute "placeholder" words
                            , attribute "autocomplete" "off"
                            , property "value" (Encode.string drawn.draft)
                            , Html.Events.on "input" (Decode.map (\text -> event (Wrote text)) (Decode.at [ "target", "value" ] Decode.string))
                            , Html.Events.on "keydown"
                                (Decode.field "key" Decode.string
                                    |> Decode.andThen
                                        (\key ->
                                            if key == "Enter" then
                                                Decode.succeed (event Sent)

                                            else
                                                Decode.fail key
                                        )
                                )
                            ]
                            []
                        ]
                    )
                    [ ( "ch-say", "Reply, or tell the agent what to do…", "wide" ), ( "ch-say-phone", "Reply…", "narrow" ) ]
                )
    in
    [ Html.div
        [ class
            (case drawn.talk of
                Just _ ->
                    "ch ch-threaded"

                Nothing ->
                    "ch ch-listed"
            )
        ]
        [ Html.nav [ class "ch-list", attribute "aria-label" "Chats" ]
            (Html.h1 [ class "ch-large" ] [ Html.text "Chats" ]
                :: Html.button [ class "ch-row ch-new", attribute "type" "button", attribute "data-chat-new" "", Html.Events.onClick (event Started) ] [ Html.text "+ New chat" ]
                :: List.map row drawn.rows
            )
        , Html.main_ [ class "ch-main", attribute "aria-label" title ]
            [ Html.div [ class "ch-head" ]
                [ Html.button [ class "ch-back", attribute "type" "button", Html.Events.onClick (event Back) ] [ Html.text "‹ Chats" ]
                , Html.span [ class "ch-title" ] [ Html.text title ]
                ]
            , Html.div [ class "ch-scroll" ] [ Html.div [ class "ch-thread" ] thread ]
            , composer
            ]
        ]
    ]
