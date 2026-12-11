module Ui.Chat exposing (Choice, Delivery(..), Pane(..), Panel(..), Pin(..), Row, Standing(..), Turn(..), Workspace, composer, list, thread, view)

{-| The Chats app's components (the mock-ups G and the phone): the list of chats with its rows, the thread column with its turns (the person's words, the steps, the answers, a decision card, a widget card, what stops a chat from starting), and the composer. Styled by the OS layer's sheet, `home.css`.
-}

import Char
import Html exposing (Html)
import Protocol
import Unified
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Json.Decode
import Json.Encode
import Ui.Os


{-| Which pane a phone shows: the list, or the thread pushed in over it.
-}
type Pane
    = ListShown
    | ThreadShown Panel


type Panel
    = PanelOpen
    | PanelClosed


type Delivery msg
    = Ordinary
    | WaitingQueue (List String)
    | DuringWork (List String) msg


{-| Chats show a status while work is active, waiting for the person, or failed.
-}
type Standing
    = NeedsYou
    | Working
    | Failed
    | Idle


{-| A chat in the list: its key, its title, how it stands, and what picking it does.
-}
type alias Workspace =
    { project : String, name : String, checkout : Maybe String }


type alias Row msg =
    { key : String, title : String, workspace : Maybe Workspace, standing : Standing, lastModel : Maybe String, onPick : msg }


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
    | Reading { step : String, stop : msg, stopLabel : String }
    | Stopped
    | Broke String
    | Answer (Html msg)
    | Decision { id : String, question : String, choices : List (Choice msg) }
    | WorkspaceChoices { project : String, choices : List { label : String, path : String, open : msg }, folder : String, onFolder : String -> msg, openFolder : msg }
    | Edited { files : List Protocol.Hunk, open : msg }
    | Made { widget : String, name : String, open : msg, pin : Pin msg }
    | Blocked { title : String, body : String, snippets : List String, way : Maybe (Choice msg) }
    | Invitation String
    | Offer (Choice msg)


view : Pane -> { list : Html msg, thread : Html msg } -> Html msg
view pane drawn =
    Html.div
        [ class
            (case pane of
                ThreadShown PanelOpen ->
                    "ch ch-threaded ch-with-panel"

                ThreadShown PanelClosed ->
                    "ch ch-threaded"

                ListShown ->
                    "ch ch-listed"
            )
        ]
        [ drawn.list, drawn.thread ]


list : { picked : Maybe String, rows : List (Row msg), onNew : msg, onNewHere : msg, here : Maybe Workspace, panel : Pane, onBack : msg } -> Html msg
list shown =
    let
        groups =
            List.foldl
                (\row found ->
                    if List.member row.workspace found then
                        found
                    else
                        found ++ [ row.workspace ]
                )
                []
                shown.rows
                |> (\found ->
                        case shown.here of
                            Just _ ->
                                if List.member shown.here found then found else found ++ [ shown.here ]

                            Nothing ->
                                found
                   )

        chat row =

            let
                mark =
                    row.lastModel
                        |> Maybe.andThen
                            (\model ->
                                let
                                    names =
                                        String.toLower model

                                    program =
                                        names |> String.words |> List.head |> Maybe.withDefault "" |> String.split "/" |> List.reverse |> List.head |> Maybe.withDefault ""

                                    icon =
                                        if program == "codex" || String.startsWith "gpt-" names then
                                            Just "openai"

                                        else if program == "claude" || String.startsWith "claude-" names then
                                            Just "claude"

                                        else if String.startsWith "qwen" names then
                                            Just "qwen"

                                        else
                                            Nothing
                                in
                                Maybe.map
                                    (\brand ->
                                        Html.img
                                            [ attribute "src" ("/icons/models/" ++ brand ++ ".svg")
                                            , attribute "alt" model
                                            , attribute "width" "16"
                                            , attribute "height" "16"
                                            ]
                                            []
                                    )
                                    icon
                            )
                        |> Maybe.withDefault (Ui.Os.glyph "chat")

                status =
                    case row.standing of
                        NeedsYou ->
                            Just ( Ui.Os.Asking, "▲ needs you" )

                        Working ->
                            Just ( Ui.Os.Busy, "◐ working" )

                        Failed ->
                            Just ( Ui.Os.Bad, "✕ failed" )

                        Idle ->
                            Nothing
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
                , attribute "data-standing" (Maybe.withDefault "" (Maybe.map Tuple.second status))
                , Html.Events.onClick row.onPick
                ]
                (Html.span [ class "ch-row-title" ] [ mark, Html.span [] [ Html.text row.title ] ]
                    :: (case status of
                            Just ( tone, word ) ->
                                [ Html.span [ class "ch-row-word" ] [ Ui.Os.word tone word ] ]

                            Nothing ->
                                []
                       )
                )

        heading workspace =
            let
                mark tone icon =
                    Html.span [ class "ch-workspace-mark", attribute "data-workspace-tone" tone ] [ Ui.Os.glyph icon ]
            in
            Html.h2 [ class "ch-workspace" ]
                (case workspace of
                    Nothing ->
                        [ mark "neutral" "chat", Html.text "Without a workspace" ]

                    Just known ->
                        let
                            slot =
                                known.project
                                    |> String.dropLeft 1
                                    |> String.toInt
                                    |> Maybe.map (\number -> number - 1)
                                    |> Maybe.withDefault (String.foldl (\letter value -> 31 * value + Char.toCode letter) 0 known.name)

                            color =
                                case modBy 5 slot of
                                    0 -> "purple"
                                    1 -> "teal"
                                    2 -> "amber"
                                    3 -> "green"
                                    _ -> "magenta"
                        in
                        [ mark color "folder", Html.strong [] [ Html.text known.name ] ]
                            ++ Maybe.withDefault [] (Maybe.map (\checkout -> [ Html.text checkout ]) known.checkout)
                            ++ (if workspace == shown.here then
                                    [ Html.button
                                        [ attribute "type" "button"
                                        , attribute "data-chat-new-here" ""
                                        , attribute "aria-label" ("New chat in " ++ known.name ++ Maybe.withDefault "" (Maybe.map ((++) " · ") known.checkout))
                                        , Html.Events.onClick shown.onNewHere
                                        ]
                                        [ Html.text "+ New chat" ]
                                    ]

                                else
                                    []
                               )
                )
    in
    Html.nav [ class "ch-list", attribute "aria-label" "Chats" ]
        (Html.header [ class "ch-list-head" ]
            [ case shown.panel of
                ListShown ->
                    Html.h1 [ class "ch-large" ] [ Html.text "All chats" ]
                ThreadShown _ ->
                    Html.button [ class "ch-back", attribute "type" "button", Html.Events.onClick shown.onBack ] [ Ui.Os.glyph "chat", Html.text "All chats" ]
            , Html.button [ class "hs-secondary ch-new", attribute "type" "button", attribute "data-chat-new" "", Html.Events.onClick shown.onNew ] [ Html.text "+ New chat" ]
            ]
            :: List.map
                (\workspace ->
                    Html.section [] (heading workspace :: List.map chat (List.filter (\row -> row.workspace == workspace) shown.rows))
                )
                groups
        )


thread : { title : String, onBack : msg, onToggle : msg, panel : Panel, workspace : Maybe Workspace, turns : List (Turn msg), composer : Html msg } -> Html msg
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
                    Html.node "details" [ class "ch-steps ch-step-history", placed, attribute "data-steps" "done" ]
                        [ Html.node "summary" [] [ Html.text "Work activity" ]
                        , Html.ul [] (List.map (\step -> Html.li [] [ Html.text step ]) steps)
                        ]

                Doing step ->
                    Html.p [ class "ch-steps", placed, attribute "data-steps" "doing" ] [ Ui.Os.word Ui.Os.Busy ("◐ " ++ step) ]

                Reading reading ->
                    Html.div [ class "ch-steps ch-reading", placed, attribute "data-steps" "doing" ]
                        [ Ui.Os.word Ui.Os.Busy ("◐ " ++ reading.step)
                        , Html.button [ attribute "type" "button", class "hs-ghost ch-stop", attribute "aria-label" reading.stopLabel, Html.Events.onClick reading.stop ] [ Ui.Os.glyph "stop--filled", Html.text "Stop" ]
                        ]

                Stopped ->
                    Html.p [ class "ch-steps", placed ] [ Html.text "Stopped" ]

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

                WorkspaceChoices found ->
                    Html.section [ class "ch-queued ch-workspace-result", placed, attribute "aria-label" "Workspace choices" ]
                        (case found.choices of
                            [] ->
                                let
                                    folderId = "ch-folder-" ++ String.fromInt at
                                in
                                [ Html.strong [] [ Html.text "Workspace not found" ]
                                , Html.p [] [ Html.text ("TeaIDE couldn’t find a workspace for “" ++ found.project ++ "”. Enter its folder to open it.") ]
                                , Html.form [ Html.Events.onSubmit found.openFolder ]
                                    [ Html.label [ attribute "for" folderId ] [ Html.text "Project folder" ]
                                    , Html.input
                                        [ id folderId, attribute "placeholder" "/path/to/project"
                                        , property "value" (Json.Encode.string found.folder)
                                        , Html.Events.onInput found.onFolder
                                        ] []
                                    , Html.button [ class "hs-secondary", attribute "type" "submit", Html.Attributes.disabled (String.isEmpty (String.trim found.folder)) ] [ Html.text "Open folder" ]
                                    ]
                                ]

                            choices ->
                                [ Html.strong [] [ Html.text found.project ]
                                , Html.ol []
                                    (List.map
                                        (\choice -> Html.li []
                                            [ button "hs-ghost" { label = "Open " ++ choice.label, onPress = choice.open }
                                            , Html.code [] [ Html.text choice.path ]
                                            ]
                                        ) choices
                                    )
                                ]
                        )

                Edited edited ->
                    if List.isEmpty edited.files then
                        Html.text ""
                    else
                        Html.section [ class "ch-edits", placed ]
                            (List.map
                                (\hunk ->
                                    let
                                        counts = Unified.counts hunk.before hunk.after
                                        name = Maybe.withDefault hunk.file (List.head (List.reverse (String.split "/" hunk.file)))
                                    in
                                    Html.node "details" [ class "ch-edit", attribute "data-file" hunk.file ]
                                        [ Html.node "summary" []
                                            [ Ui.Os.glyph "code"
                                            , Html.span [] [ Html.text "Edited ", Html.code [] [ Html.text name ] ]
                                            , Html.span [ class "ch-edit-added" ] [ Html.text ("+" ++ String.fromInt counts.added) ]
                                            , Html.span [ class "ch-edit-removed" ] [ Html.text ("−" ++ String.fromInt counts.removed) ]
                                            ]
                                        , Html.node "x-diff" [ property "doc"
                                            (Json.Encode.object
                                                [ ( "path", Json.Encode.string hunk.file )
                                                , ( "language", Json.Encode.string "" )
                                                , ( "before", Json.Encode.string hunk.before )
                                                , ( "after", Json.Encode.string hunk.after )
                                                , ( "layout", Json.Encode.string "unified" )
                                                ]
                                            ) ] []
                                        , button "hs-ghost" { label = "Open full diff", onPress = edited.open }
                                        ]
                                )
                                edited.files
                            )

                Made made ->
                    Html.div [ class "ch-made", placed, attribute "data-made" made.widget ]
                        [ Html.span [ class "ch-made-face" ] [ Html.span [ class "ch-made-kind" ] [ Html.text "Widget" ], Html.span [ class "ch-made-name" ] [ Html.text made.name ] ]
                        , Html.span [ class "ch-made-text" ] [ Html.text (made.name ++ " is ready.") ]
                        , button "hs-ghost" { label = "Open", onPress = made.open }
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

                Offer offer ->
                    Html.div [ class "ch-decision-actions", placed, attribute "data-offer" "" ] [ button "hs-primary" offer ]
    in
    Html.main_ [ class "ch-main", attribute "aria-label" shown.title ]
        [ Html.div [ class "ch-head" ]
            [ Html.div []
                [ Html.button [ class "ch-back ch-thread-back", attribute "type" "button", Html.Events.onClick shown.onBack ] [ Ui.Os.glyph "arrow--left", Html.text "All chats" ] ]
            , Html.div [ class "ch-title" ]
                (Html.h1 [] [ Html.text shown.title ]
                    :: [ Html.span [ class "ch-workspace" ]
                            (case shown.workspace of
                                Just workspace -> [ Ui.Os.glyph "folder", Html.text (workspace.name ++ Maybe.withDefault "" (Maybe.map ((++) " · ") workspace.checkout)) ]
                                Nothing -> [ Ui.Os.glyph "chat", Html.text "Without a workspace" ]
                            )
                       ]
                )
            , Html.button [ class "ch-back ch-panel-toggle", attribute "type" "button", attribute "aria-expanded" (case shown.panel of
                    PanelOpen -> "true"
                    PanelClosed -> "false"), Html.Events.onClick shown.onToggle ]
                [ Ui.Os.glyph "open-panel--left"
                , Html.text (case shown.panel of
                    PanelOpen -> "Hide panel"
                    PanelClosed -> "Show panel")
                ]
            ]
        , Html.div [ class "ch-scroll" ] [ Html.div [ class "ch-thread" ] (List.indexedMap drawn shown.turns) ]
        , shown.composer
        ]


composer : { draft : String, model : Html msg, picker : Html msg, onInput : String -> msg, onSend : msg, delivery : Delivery msg } -> Html msg
composer field =
    let
        queued messages =
            if List.isEmpty messages then
                []
            else
                [ Html.section [ class "ch-queued", attribute "aria-label" "Message queue" ]
                    [ Html.strong [] [ Html.text ("Queued · " ++ String.fromInt (List.length messages)) ]
                    , Html.ol [] (List.map (\text -> Html.li [] [ Html.text text ]) messages)
                    ]
                ]

        messages =
            case field.delivery of
                Ordinary -> []
                WaitingQueue texts -> queued texts
                DuringWork texts _ -> queued texts

        immediate =
            case field.delivery of
                DuringWork texts send ->
                    [ Html.button [ class "hs-secondary", attribute "type" "button", Html.Attributes.disabled (List.isEmpty texts && String.isEmpty (String.trim field.draft)), Html.Events.onClick send ] [ Html.text "Send now" ] ]
                _ -> []

        enter =
            case field.delivery of
                DuringWork _ send ->
                    if String.isEmpty (String.trim field.draft) then send else field.onSend

                _ ->
                    field.onSend

        recorder =
            Html.node "x-chat-recorder" []
                [ Html.node "cds-button"
                    [ attribute "kind" "ghost", attribute "size" "sm", attribute "data-record" "" ]
                    [ Html.text "Record audio" ]
                , Html.node "dialog" [ attribute "aria-labelledby" "ch-recording-title" ]
                    [ Html.h2 [ id "ch-recording-title" ] [ Html.text "Allow Chats to use your microphone?" ]
                    , Html.p [] [ Html.text "Start one recording on this device. Stop to listen or download it." ]
                    , Html.label [ attribute "for" "ch-recording-input" ] [ Html.text "Microphone" ]
                    , Html.node "select" [ id "ch-recording-input" ] []
                    , Html.footer []
                        [ Html.button
                            [ attribute "type" "button", attribute "data-record-deny" "" ]
                            [ Html.text "Deny" ]
                        , Html.button
                            [ attribute "type" "button", attribute "data-record-allow" "" ]
                            [ Html.text "Allow once" ]
                        ]
                    ]
                , Html.p [ attribute "data-record-status" "", attribute "role" "status", attribute "hidden" "" ] []
                , Html.node "cds-button"
                    [ attribute "kind" "ghost", attribute "size" "sm", attribute "data-record-stop" "", attribute "hidden" "" ]
                    [ Html.text "Stop recording" ]
                , Html.node "audio" [ attribute "controls" "", attribute "hidden" "" ] []
                , Html.a [ attribute "data-record-download" "", attribute "hidden" "" ] [ Html.text "Download recording" ]
                ]
    in
    Html.div [ class "ch-composer" ]
        (messages ++ [ Html.div [ class "ch-send-row" ] (List.concatMap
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
                        (Json.Decode.map3 (\key composing repeating -> ( key, composing, repeating ))
                            (Json.Decode.field "key" Json.Decode.string)
                            (Json.Decode.oneOf [ Json.Decode.field "isComposing" Json.Decode.bool, Json.Decode.succeed False ])
                            (Json.Decode.oneOf [ Json.Decode.field "repeat" Json.Decode.bool, Json.Decode.succeed False ])
                            |> Json.Decode.andThen
                                (\pressed ->
                                    case pressed of
                                        ( "Enter", False, False ) ->
                                            Json.Decode.succeed enter

                                        _ ->
                                            Json.Decode.fail "Not a send key"
                                )
                        )
                    ]
                    []
                ]
            )
            (case field.delivery of
                DuringWork _ _ ->
                    [ ( "ch-say", "Tell the agent something. It hears you at its next step.", "wide" ), ( "ch-say-phone", "Tell the agent something…", "narrow" ) ]

                _ ->
                    [ ( "ch-say", "Reply, or tell the agent what to do…", "wide" ), ( "ch-say-phone", "Reply…", "narrow" ) ]
            ) ++ immediate)
            ] ++ (case field.delivery of
                DuringWork _ _ -> [ Html.small [ class "ch-shortcut" ] [ Html.text "Enter queues a message. Press Enter again or use Send now to send it." ] ]
                _ -> [])
            ++ [ Html.div [ class "ch-model" ] [ field.model, field.picker, recorder ] ]
        )
