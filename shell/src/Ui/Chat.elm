module Ui.Chat exposing (Choice, Pane(..), Pin(..), Row, Standing(..), Turn(..), composer, list, thread, view)

{-| The Chats app's components (the mock-ups G and the phone): the list of chats with its rows, the thread column with its turns (the person's words, the steps, the answers, a decision card, a widget card, what stops a chat from starting), and the composer. Styled by the OS layer's sheet, `home.css`.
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


{-| How a chat stands, said with an icon and a word: G's four, and failed.
-}
type Standing
    = NeedsYou
    | Working
    | Done
    | Failed
    | Idle


{-| A chat in the list: its key, its title, how it stands, and what picking it does.
-}
type alias Row msg =
    { key : String, title : String, standing : Standing, onPick : msg }


{-| A button of a card: its words and what pressing it does.
-}
type alias Choice msg =
    { label : String, onPress : msg }


{-| Whether a widget is on the home screen, and what pressing its button does: pin it, or take it off.
-}
type Pin msg
    = OnHome msg
    | OffHome msg


{-| A turn in the thread: the person's words, the steps done, the step being taken, a failure, an answer drawn by the caller, a decision the agent waits on, a widget made, what stops the chat from starting with the way out, or the empty thread's invitation.
-}
type Turn msg
    = You String
    | Finished (List String)
    | Doing String
    | Broke String
    | Answer (Html msg)
    | Decision { id : String, question : String, choices : List (Choice msg) }
    | Made { name : String, pin : Pin msg }
    | Blocked { title : String, body : String, snippets : List String, way : Maybe (Choice msg) }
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


list : { picked : Maybe String, rows : List (Row msg), onNew : msg } -> Html msg
list shown =
    Html.nav [ class "ch-list", attribute "aria-label" "Chats" ]
        (Html.h1 [ class "ch-large" ] [ Html.text "Chats" ]
            :: Html.button [ class "ch-row ch-new", attribute "type" "button", attribute "data-chat-new" "", Html.Events.onClick shown.onNew ] [ Html.text "+ New chat" ]
            :: List.map
                (\row ->
                    let
                        ( tone, word ) =
                            case row.standing of
                                NeedsYou ->
                                    ( Ui.Os.Asking, "▲ needs you" )

                                Working ->
                                    ( Ui.Os.Busy, "◐ working" )

                                Done ->
                                    ( Ui.Os.Good, "✓ done" )

                                Failed ->
                                    ( Ui.Os.Bad, "✕ failed" )

                                Idle ->
                                    ( Ui.Os.Quiet, "○ idle" )
                    in
                    Html.button
                        [ class
                            (if Just row.key == shown.picked then
                                "ch-row ch-on"

                             else
                                "ch-row"
                            )
                        , attribute "type" "button"
                        , attribute "data-chat" row.key
                        , attribute "data-standing" word
                        , Html.Events.onClick row.onPick
                        ]
                        [ Html.span [ class "ch-row-title" ] [ Html.text row.title ], Html.span [ class "ch-row-word" ] [ Ui.Os.word tone word ] ]
                )
                shown.rows
        )


thread : { title : String, onBack : msg, turns : List (Turn msg), composer : Html msg } -> Html msg
thread shown =
    let
        button kind choice =
            Html.button [ class kind, attribute "type" "button", Html.Events.onClick choice.onPress ] [ Html.text choice.label ]

        drawn at turn =
            let
                placed =
                    attribute "data-turn" (String.fromInt at)
            in
            case turn of
                You text ->
                    Html.p [ class "ch-you", placed ] [ Html.text text ]

                Finished steps ->
                    Html.p [ class "ch-steps", placed, attribute "data-steps" "done" ] [ Ui.Os.word Ui.Os.Good (String.join " · " (List.map (\step -> "✓ " ++ step) steps)) ]

                Doing step ->
                    Html.p [ class "ch-steps", placed, attribute "data-steps" "doing" ] [ Ui.Os.word Ui.Os.Busy ("◐ " ++ step) ]

                Broke text ->
                    Html.p [ class "ch-steps", placed, attribute "data-steps" "broke" ] [ Ui.Os.word Ui.Os.Bad ("✕ " ++ text) ]

                Answer body ->
                    Html.div [ class "ch-agent", placed ] [ body ]

                Decision decision ->
                    Html.section [ class "ch-decision", placed, attribute "aria-label" "Decision", attribute "data-decision" decision.id ]
                        [ Html.p [ class "ch-decision-label" ] [ Html.text "▲ Needs you" ]
                        , Html.p [ class "ch-decision-question" ] [ Html.text decision.question ]
                        , Html.div [ class "ch-decision-actions" ]
                            (List.indexedMap
                                (\index choice ->
                                    button
                                        (if index == 0 then
                                            "hs-primary"

                                         else
                                            "hs-secondary"
                                        )
                                        choice
                                )
                                decision.choices
                            )
                        ]

                Made made ->
                    Html.div [ class "ch-made", placed, attribute "data-made" made.name ]
                        [ Html.span [ class "ch-made-face" ] [ Html.span [ class "ch-made-kind" ] [ Html.text "Widget" ], Html.span [ class "ch-made-name" ] [ Html.text made.name ] ]
                        , Html.span [ class "ch-made-text" ] [ Html.text (made.name ++ " is ready.") ]
                        , case made.pin of
                            OnHome unpin ->
                                button "hs-secondary ch-pin" { label = "On home ✓", onPress = unpin }

                            OffHome pin ->
                                button "hs-secondary ch-pin" { label = "Pin to home", onPress = pin }
                        ]

                Blocked blocked ->
                    Html.section [ class "ch-blocked", placed, attribute "role" "alert", attribute "aria-label" blocked.title ]
                        (Html.p [ class "ch-blocked-title" ] [ Html.text blocked.title ]
                            :: Html.p [ class "ch-blocked-body" ] [ Html.text blocked.body ]
                            :: List.map (\snippet -> Html.code [ class "ch-blocked-code" ] [ Html.text snippet ]) blocked.snippets
                            ++ Maybe.withDefault [] (Maybe.map (\way -> [ Html.div [ class "ch-decision-actions" ] [ button "hs-primary" way ] ]) blocked.way)
                        )

                Invitation text ->
                    Html.p [ class "ch-agent ch-empty" ] [ Html.text text ]
    in
    Html.main_ [ class "ch-main", attribute "aria-label" shown.title ]
        [ Html.div [ class "ch-head" ]
            [ Html.button [ class "ch-back", attribute "type" "button", Html.Events.onClick shown.onBack ] [ Html.text "‹ Chats" ]
            , Html.span [ class "ch-title" ] [ Html.text shown.title ]
            ]
        , Html.div [ class "ch-scroll" ] [ Html.div [ class "ch-thread" ] (List.indexedMap drawn shown.turns) ]
        , shown.composer
        ]


composer : { draft : String, model : Html msg, picker : Html msg, onInput : String -> msg, onSend : msg } -> Html msg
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
            ++ [ Html.div [ class "ch-model" ] [ field.model, field.picker ] ]
        )
