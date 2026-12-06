module Ui.Chat exposing (Pane(..), Row, Turn(..), composer, list, thread, view)

{-| The Chats app's components (the mock-ups G and the phone): the list of chats with its rows, the thread column with its turns, and the composer. Styled by the OS layer's sheet, `home.css`.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Json.Decode
import Json.Encode
import Ui.Os


{-| Which pane a phone shows: the list, or the thread pushed in over it.
-}
type Pane
    = ListShown
    | ThreadShown


{-| A chat in the list: its key, its title, and how it stands in a tone and a word.
-}
type alias Row =
    { key : String, title : String, tone : Ui.Os.Tone, word : String }


{-| A turn in the thread: the person's words, a line of steps, an answer drawn by the caller, or the empty thread's invitation; the first three may name their turn.
-}
type Turn msg
    = You { turn : Maybe String, text : String }
    | Steps { turn : Maybe String, tone : Ui.Os.Tone, text : String }
    | Answer { turn : String, body : Html msg }
    | Invitation String


view : Pane -> { list : Html msg, thread : Html msg } -> Html msg
view pane drawn =
    Html.div
        [ class
            (case pane of
                ThreadShown ->
                    "ch ch-threaded"

                ListShown ->
                    "ch ch-listed"
            )
        ]
        [ drawn.list, drawn.thread ]


list : { picked : Maybe String, rows : List Row, onPick : String -> msg, onNew : msg } -> Html msg
list shown =
    Html.nav [ class "ch-list", attribute "aria-label" "Chats" ]
        (Html.h1 [ class "ch-large" ] [ Html.text "Chats" ]
            :: Html.button [ class "ch-row ch-new", attribute "type" "button", attribute "data-chat-new" "", Html.Events.onClick shown.onNew ] [ Html.text "+ New chat" ]
            :: List.map
                (\row ->
                    Html.button
                        [ class
                            (if Just row.key == shown.picked then
                                "ch-row ch-on"

                             else
                                "ch-row"
                            )
                        , attribute "type" "button"
                        , attribute "data-chat" row.key
                        , Html.Events.onClick (shown.onPick row.key)
                        ]
                        [ Html.span [ class "ch-row-title" ] [ Html.text row.title ], Html.span [ class "ch-row-word" ] [ Ui.Os.word row.tone row.word ] ]
                )
                shown.rows
        )


thread : { title : String, onBack : msg, turns : List (Turn msg), composer : Html msg } -> Html msg
thread shown =
    let
        named turn =
            Maybe.withDefault [] (Maybe.map (\key -> [ attribute "data-turn" key ]) turn)

        drawn turn =
            case turn of
                You you ->
                    Html.p (class "ch-you" :: named you.turn) [ Html.text you.text ]

                Steps steps ->
                    Html.p (class "ch-steps" :: named steps.turn) [ Ui.Os.word steps.tone steps.text ]

                Answer answer ->
                    Html.div [ class "ch-agent", attribute "data-turn" answer.turn ] [ answer.body ]

                Invitation text ->
                    Html.p [ class "ch-agent ch-empty" ] [ Html.text text ]
    in
    Html.main_ [ class "ch-main", attribute "aria-label" shown.title ]
        [ Html.div [ class "ch-head" ]
            [ Html.button [ class "ch-back", attribute "type" "button", Html.Events.onClick shown.onBack ] [ Html.text "‹ Chats" ]
            , Html.span [ class "ch-title" ] [ Html.text shown.title ]
            ]
        , Html.div [ class "ch-scroll" ] [ Html.div [ class "ch-thread" ] (List.map drawn shown.turns) ]
        , shown.composer
        ]


composer : { draft : String, onInput : String -> msg, onSend : msg } -> Html msg
composer field =
    Html.div [ class "ch-composer" ]
        (List.concatMap
            (\( key, words, form ) ->
                [ Html.label [ class ("hs-sr ch-" ++ form), attribute "for" key ] [ Html.text "Message" ]
                , Html.input
                    [ id key
                    , class ("ch-say ch-" ++ form)
                    , attribute "placeholder" words
                    , attribute "autocomplete" "off"
                    , property "value" (Json.Encode.string field.draft)
                    , Html.Events.on "input" (Json.Decode.map field.onInput (Json.Decode.at [ "target", "value" ] Json.Decode.string))
                    , Html.Events.on "keydown"
                        (Json.Decode.field "key" Json.Decode.string
                            |> Json.Decode.andThen
                                (\pressed ->
                                    if pressed == "Enter" then
                                        Json.Decode.succeed field.onSend

                                    else
                                        Json.Decode.fail pressed
                                )
                        )
                    ]
                    []
                ]
            )
            [ ( "ch-say", "Reply, or tell the agent what to do…", "wide" ), ( "ch-say-phone", "Reply…", "narrow" ) ]
        )
