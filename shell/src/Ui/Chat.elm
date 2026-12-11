module Ui.Chat exposing (Action, Attached, Checkout(..), Choice, Delivery(..), Mark(..), Pane(..), Panel(..), Picture(..), Pin(..), Row, Standing(..), Turn(..), Workspace, composer, list, thread, view)

{-| The Chats app's components (the mock-ups G, the phone and Chats across projects): the list of chats with its rows, the thread column read like a conversation (the person's words and pictures as a bubble, the agent's words as text, each action as one plain line that opens to its output or diff, one live line while it works, a decision card, a widget card, the trust asked in place, what stops a chat from starting), and the composer with Attach, the microphone, the model chip and Send. Styled by the OS layer's sheet, `home.css`.
-}

import Char
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Json.Decode
import Json.Encode
import Protocol
import Ui.Os
import Unified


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


{-| Where a chat runs in its project: the main folder on its branch, or a worktree.
-}
type Checkout
    = MainFolder (Maybe String)
    | Worktree { name : String, branch : String }


{-| A project a chat belongs to: its id, its name, its folder and the checkout the chat runs in.
-}
type alias Workspace =
    { project : String, name : String, path : String, checkout : Checkout }


{-| The mark of the model that answered a chat last, or the plain chat glyph when it is not known.
-}
type Mark
    = Brand { brand : String, model : String }
    | Plain


{-| A chat in the list: its key, its title, where it runs, how it stands, its model's mark, and what picking it does.
-}
type alias Row msg =
    { key : String, title : String, workspace : Maybe Workspace, standing : Standing, mark : Mark, onPick : msg }


{-| A button of a card: its words and what pressing it does.
-}
type alias Choice msg =
    { label : String, onPress : msg }


{-| Whether a widget is on the home screen, and what pressing its button does: pin it, or take it off.
-}
type Pin msg
    = OnHome msg
    | OffHome msg


{-| Where a picture's bytes are: a file the core keeps for the chat, or a draft's data in the page.
-}
type Picture
    = Kept String
    | Drafted String


{-| A file that goes with the person's words: its name, media type and bytes.
-}
type alias Attached =
    { name : String, media : String, picture : Picture }


{-| One action as a line: its verb, what it acted on, how it came out, and the output it opens to.
-}
type alias Action =
    { verb : String, target : String, result : String, output : String }


{-| A turn in the thread: the person's words and files, an action, the live line, a failure, an answer drawn by the caller, a decision the agent waits on, the trust asked before code runs, a widget made, what stops the chat from starting with the way out, or the empty thread's invitation.
-}
type Turn msg
    = You { text : String, attached : List Attached }
    | Acted Action
    | Doing String
    | Reading { step : String, stop : msg, stopLabel : String }
    | Stopped
    | Broke String
    | Answer (Html msg)
    | Decision { id : String, question : String, choices : List (Choice msg) }
    | WorkspaceChoices { project : String, choices : List { label : String, path : String, open : msg }, folder : String, onFolder : String -> msg, openFolder : msg }
    | Edited { files : List Protocol.Hunk, open : msg }
    | Made { widget : String, name : String, open : msg, pin : Pin msg }
    | Trust { project : String, folder : String, runs : List String, allow : msg, later : msg }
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


tone : Workspace -> String
tone workspace =
    let
        slot =
            workspace.project
                |> String.dropLeft 1
                |> String.toInt
                |> Maybe.map (\number -> number - 1)
                |> Maybe.withDefault (String.foldl (\letter value -> 31 * value + Char.toCode letter) 0 workspace.name)
    in
    case modBy 5 slot of
        0 ->
            "purple"

        1 ->
            "teal"

        2 ->
            "amber"

        3 ->
            "green"

        _ ->
            "magenta"


picture : String -> Attached -> Html msg
picture kind attached =
    Html.node "x-chat-image"
        ([ class kind, attribute "alt" attached.name ]
            ++ (case attached.picture of
                    Kept file ->
                        [ attribute "file" file ]

                    Drafted data ->
                        [ attribute "src" data ]
               )
        )
        []


list : { picked : Maybe String, rows : List (Row msg), onNew : msg, onNewHere : msg, here : Maybe Workspace, panel : Pane, onBack : msg } -> Html msg
list shown =
    let
        named workspace =
            Maybe.map (\known -> ( known.project, known.name )) workspace

        checkoutWords checkout =
            case checkout of
                MainFolder (Just branch) ->
                    "Main folder · " ++ branch

                MainFolder Nothing ->
                    "Main folder"

                Worktree worktree ->
                    "worktree " ++ worktree.name

        groups =
            List.foldl
                (\workspace found ->
                    if List.member (named workspace) (List.map named found) then
                        found

                    else
                        found ++ [ workspace ]
                )
                []
                (List.map .workspace shown.rows ++ Maybe.withDefault [] (Maybe.map (\here -> [ Just here ]) shown.here))

        chat row =
            let
                mark =
                    case row.mark of
                        Brand brand ->
                            Html.img
                                [ attribute "src" ("/icons/models/" ++ brand.brand ++ ".svg")
                                , attribute "alt" brand.model
                                , attribute "width" "16"
                                , attribute "height" "16"
                                ]
                                []

                        Plain ->
                            Ui.Os.glyph "chat"

                status =
                    case row.standing of
                        NeedsYou ->
                            [ Html.text " · ", Ui.Os.word Ui.Os.Asking "needs you" ]

                        Working ->
                            [ Html.text " · ", Ui.Os.word Ui.Os.Busy "working" ]

                        Failed ->
                            [ Html.text " · ", Ui.Os.word Ui.Os.Bad "failed" ]

                        Idle ->
                            []

                standing =
                    case row.standing of
                        NeedsYou ->
                            "needs you"

                        Working ->
                            "working"

                        Failed ->
                            "failed"

                        Idle ->
                            ""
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
                , attribute "data-standing" standing
                , Html.Events.onClick row.onPick
                ]
                [ Html.span [ class "ch-row-title" ] [ mark, Html.span [] [ Html.text row.title ] ]
                , Html.span [ class "ch-row-word" ]
                    (Html.text (Maybe.withDefault "No project" (Maybe.map (.checkout >> checkoutWords) row.workspace)) :: status)
                ]

        heading workspace =
            Html.h2 [ class "ch-workspace" ]
                (case workspace of
                    Nothing ->
                        [ Html.span [ class "ch-workspace-mark", attribute "data-workspace-tone" "neutral" ] [], Html.text "Without a workspace" ]

                    Just known ->
                        [ Html.span [ class "ch-workspace-mark", attribute "data-workspace-tone" (tone known) ] []
                        , Html.strong [] [ Html.text known.name ]
                        , Html.code [] [ Html.text known.path ]
                        ]
                            ++ (if named workspace == named shown.here then
                                    [ Html.button
                                        [ attribute "type" "button"
                                        , attribute "data-chat-new-here" ""
                                        , attribute "aria-label" ("New chat in " ++ known.name)
                                        , Html.Events.onClick shown.onNewHere
                                        ]
                                        [ Ui.Os.glyph "add" ]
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
                    Html.section [] (heading workspace :: List.map chat (List.filter (\row -> named row.workspace == named workspace) shown.rows))
                )
                groups
        )


thread : { title : String, onBack : msg, onToggle : msg, panel : Panel, workspace : Maybe Workspace, turns : List (Turn msg), composer : Html msg } -> Html msg
thread shown =
    let
        button kind choice =
            Html.button [ class kind, attribute "type" "button", Html.Events.onClick choice.onPress ] [ Html.text choice.label ]

        line verb target result =
            [ Html.span [ class "ch-act-verb" ] [ Html.text verb ]
            , Html.text (" " ++ target)
            , Html.span [ class "ch-act-out" ] [ Html.text (" — " ++ result) ]
            ]

        live words stop =
            Html.p [ class "ch-live", attribute "data-steps" "doing", attribute "role" "status" ]
                (Html.span [ class "ch-spin", attribute "aria-hidden" "true" ] [] :: Html.text words :: stop)

        drawn at turn =
            let
                placed =
                    attribute "data-turn" (String.fromInt at)
            in
            case turn of
                You said ->
                    let
                        ( pictures, files ) =
                            List.partition (\attached -> String.startsWith "image/" attached.media) said.attached
                    in
                    Html.div [ class "ch-you-wrap", placed ]
                        ((if List.isEmpty pictures then
                            []

                          else
                            [ Html.div [ class "ch-pics" ] (List.map (picture "ch-pic") pictures) ]
                         )
                            ++ List.map (\file -> Html.span [ class "ch-file" ] [ Ui.Os.glyph "document", Html.text file.name ]) files
                            ++ (if String.isEmpty said.text then
                                    []

                                else
                                    [ Html.p [ class "ch-you" ] [ Html.text said.text ] ]
                               )
                        )

                Acted action ->
                    if String.isEmpty action.output then
                        Html.p [ class "ch-act", placed ] (line action.verb action.target action.result)

                    else
                        Html.node "details" [ class "ch-act", placed ]
                            [ Html.node "summary" [] (line action.verb action.target action.result)
                            , Html.pre [] [ Html.text action.output ]
                            ]

                Doing step ->
                    live step []

                Reading reading ->
                    live reading.step
                        [ Html.button [ attribute "type" "button", class "hs-secondary ch-stop", attribute "aria-label" reading.stopLabel, Html.Events.onClick reading.stop ] [ Html.text "Stop" ] ]

                Stopped ->
                    Html.p [ class "ch-act", placed ] [ Html.text "Stopped" ]

                Broke text ->
                    Html.p [ class "ch-broke", placed, attribute "data-steps" "broke" ] [ Ui.Os.word Ui.Os.Bad text ]

                Answer body ->
                    Html.div [ class "ch-agent", placed ] [ body ]

                Decision decision ->
                    Html.section [ class "ch-decision", placed, attribute "aria-label" "Decision", attribute "data-decision" decision.id ]
                        [ Html.p [ class "ch-decision-label" ] [ Html.text "Needs you" ]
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
                                    folderId =
                                        "ch-folder-" ++ String.fromInt at
                                in
                                [ Html.strong [] [ Html.text "Workspace not found" ]
                                , Html.p [] [ Html.text ("TeaIDE couldn’t find a workspace for “" ++ found.project ++ "”. Enter its folder to open it.") ]
                                , Html.form [ Html.Events.onSubmit found.openFolder ]
                                    [ Html.label [ attribute "for" folderId ] [ Html.text "Project folder" ]
                                    , Html.input
                                        [ id folderId
                                        , attribute "placeholder" "/path/to/project"
                                        , property "value" (Json.Encode.string found.folder)
                                        , Html.Events.onInput found.onFolder
                                        ]
                                        []
                                    , Html.button [ class "hs-secondary", attribute "type" "submit", Html.Attributes.disabled (String.isEmpty (String.trim found.folder)) ] [ Html.text "Open folder" ]
                                    ]
                                ]

                            choices ->
                                [ Html.strong [] [ Html.text found.project ]
                                , Html.ol []
                                    (List.map
                                        (\choice ->
                                            Html.li []
                                                [ button "hs-ghost" { label = "Open " ++ choice.label, onPress = choice.open }
                                                , Html.code [] [ Html.text choice.path ]
                                                ]
                                        )
                                        choices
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
                                        counts =
                                            Unified.counts hunk.before hunk.after
                                    in
                                    Html.node "details"
                                        [ class "ch-act ch-edit", attribute "data-file" hunk.file ]
                                        [ Html.node "summary" [] (line "Edited" hunk.file ("+" ++ String.fromInt counts.added ++ " −" ++ String.fromInt counts.removed))
                                        , Html.node "x-diff"
                                            [ property "doc"
                                                (Json.Encode.object
                                                    [ ( "path", Json.Encode.string hunk.file )
                                                    , ( "language", Json.Encode.string "" )
                                                    , ( "before", Json.Encode.string hunk.before )
                                                    , ( "after", Json.Encode.string hunk.after )
                                                    , ( "layout", Json.Encode.string "unified" )
                                                    ]
                                                )
                                            ]
                                            []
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
                                button "hs-secondary ch-pin" { label = "On home", onPress = unpin }

                            OffHome pin ->
                                button "hs-secondary ch-pin" { label = "Pin to home", onPress = pin }
                        ]

                Trust trust ->
                    let
                        commands =
                            case List.reverse trust.runs of
                                last :: (_ :: _ as earlier) ->
                                    String.join ", " (List.reverse earlier) ++ " and " ++ last

                                _ ->
                                    String.concat trust.runs
                    in
                    Html.section [ class "ch-trust", placed, attribute "aria-label" ("Run code from " ++ trust.project) ]
                        [ Html.h3 [] [ Html.text ("Let TeaIDE run code from " ++ trust.project ++ "?") ]
                        , Html.p []
                            [ Html.text ("To go on, the agent wants to run " ++ commands ++ " in ")
                            , Html.code [] [ Html.text trust.folder ]
                            , Html.text " on this computer. TeaIDE has not run anything from this project before."
                            ]
                        , Html.p [ class "ch-trust-small" ] [ Html.text "Reading and editing files does not need this. Without it the agent explains and edits, but runs nothing. Allowed projects are listed in Settings › Projects." ]
                        , Html.div [ class "ch-decision-actions" ]
                            [ Html.button [ class "hs-primary", attribute "type" "button", id "ch-trust-allow", Html.Events.onClick trust.allow ] [ Html.text ("Allow running code in " ++ trust.project) ]
                            , button "hs-secondary" { label = "Not now", onPress = trust.later }
                            ]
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
                [ Html.h1 [] [ Html.text shown.title ]
                , Html.span [ class "ch-workspace" ]
                    (case shown.workspace of
                        Just workspace ->
                            [ Html.span [ class "ch-workspace-mark", attribute "data-workspace-tone" (tone workspace) ] []
                            , Html.text
                                (workspace.name
                                    ++ " · "
                                    ++ (case workspace.checkout of
                                            MainFolder (Just branch) ->
                                                "Main folder · branch " ++ branch

                                            MainFolder Nothing ->
                                                "Main folder"

                                            Worktree worktree ->
                                                "Worktree " ++ worktree.name ++ " · branch " ++ worktree.branch
                                       )
                                )
                            ]

                        Nothing ->
                            [ Html.text "Without a workspace" ]
                    )
                ]
            , Html.button
                [ class "ch-back ch-panel-toggle"
                , attribute "type" "button"
                , attribute "aria-expanded"
                    (case shown.panel of
                        PanelOpen ->
                            "true"

                        PanelClosed ->
                            "false"
                    )
                , Html.Events.onClick shown.onToggle
                ]
                [ Ui.Os.glyph "open-panel--left"
                , Html.text
                    (case shown.panel of
                        PanelOpen ->
                            "Hide panel"

                        PanelClosed ->
                            "Show panel"
                    )
                ]
            ]
        , Html.div [ class "ch-scroll" ] [ Html.div [ class "ch-thread" ] (List.indexedMap drawn shown.turns) ]
        , shown.composer
        ]


composer :
    { draft : String
    , attached : List Attached
    , model : Html msg
    , picker : Html msg
    , onInput : String -> msg
    , onSend : msg
    , onAttach : { name : String, media : String, data : String } -> msg
    , onRemove : Int -> msg
    , delivery : Delivery msg
    , runs : Maybe Workspace
    }
    -> Html msg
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
                Ordinary ->
                    []

                WaitingQueue texts ->
                    queued texts

                DuringWork texts _ ->
                    queued texts

        immediate =
            case field.delivery of
                DuringWork texts send ->
                    [ Html.button [ class "hs-secondary ch-send-now", attribute "type" "button", Html.Attributes.disabled (List.isEmpty texts && String.isEmpty (String.trim field.draft)), Html.Events.onClick send ] [ Html.text "Send now" ] ]

                _ ->
                    []

        enter =
            case field.delivery of
                DuringWork _ send ->
                    if String.isEmpty (String.trim field.draft) && List.isEmpty field.attached then
                        send

                    else
                        field.onSend

                _ ->
                    field.onSend

        thumbs =
            if List.isEmpty field.attached then
                []

            else
                [ Html.div [ class "ch-thumbs" ]
                    (List.indexedMap
                        (\index attached ->
                            Html.span [ class "ch-thumb" ]
                                [ case ( String.split "/" attached.media, attached.picture ) of
                                    ( "image" :: _, _ ) ->
                                        picture "ch-thumb-picture" attached

                                    ( "audio" :: _, Drafted data ) ->
                                        Html.audio [ attribute "controls" "", attribute "src" data, attribute "aria-label" attached.name ] []

                                    _ ->
                                        Html.span [ class "ch-thumb-name" ] [ Html.text attached.name ]
                                , Html.button
                                    [ attribute "type" "button"
                                    , attribute "aria-label" ("Remove " ++ attached.name)
                                    , Html.Events.onClick (field.onRemove index)
                                    ]
                                    [ Ui.Os.glyph "close" ]
                                ]
                        )
                        field.attached
                    )
                ]

        recorder =
            Html.node "x-chat-recorder"
                []
                [ Html.button [ class "ch-tool", attribute "type" "button", attribute "data-record" "", attribute "aria-label" "Record a voice message" ] [ Ui.Os.glyph "microphone" ]
                , Html.node "dialog"
                    [ attribute "aria-labelledby" "ch-recording-title" ]
                    [ Html.h2 [ id "ch-recording-title" ] [ Html.text "Allow Chats to use your microphone?" ]
                    , Html.p [] [ Html.text "Start one recording on this device. Stop to attach it to your message." ]
                    , Html.label [ attribute "for" "ch-recording-input" ] [ Html.text "Microphone" ]
                    , Html.node "select" [ id "ch-recording-input" ] []
                    , Html.footer []
                        [ Html.button [ attribute "type" "button", attribute "data-record-deny" "" ] [ Html.text "Deny" ]
                        , Html.button [ attribute "type" "button", attribute "data-record-allow" "" ] [ Html.text "Allow once" ]
                        ]
                    ]
                , Html.p [ class "ch-recording", attribute "data-record-status" "", attribute "role" "status", attribute "hidden" "" ] []
                , Html.button [ class "hs-secondary ch-stop", attribute "type" "button", attribute "data-record-stop" "", attribute "hidden" "" ] [ Html.text "Stop recording" ]
                ]

        attaching =
            Json.Decode.at [ "detail" ]
                (Json.Decode.map3 (\name media data -> field.onAttach { name = name, media = media, data = data })
                    (Json.Decode.field "name" Json.Decode.string)
                    (Json.Decode.field "media" Json.Decode.string)
                    (Json.Decode.field "data" Json.Decode.string)
                )

        typed ( key, words, form ) =
            [ Html.label [ class ("hs-sr ch-" ++ form), attribute "for" key ] [ Html.text "Message" ]
            , Html.textarea
                [ id key
                , class ("ch-say ch-" ++ form)
                , attribute "placeholder" words
                , attribute "rows" "1"
                , attribute "autocomplete" "off"
                , property "value" (Json.Encode.string field.draft)
                , Html.Events.on "input" (Json.Decode.map field.onInput (Json.Decode.at [ "target", "value" ] Json.Decode.string))
                , Html.Events.preventDefaultOn "keydown"
                    (Json.Decode.map4
                        (\pressed shifted composing repeating ->
                            if shifted || composing || repeating then
                                ""

                            else
                                pressed
                        )
                        (Json.Decode.field "key" Json.Decode.string)
                        (Json.Decode.oneOf [ Json.Decode.field "shiftKey" Json.Decode.bool, Json.Decode.succeed False ])
                        (Json.Decode.oneOf [ Json.Decode.field "isComposing" Json.Decode.bool, Json.Decode.succeed False ])
                        (Json.Decode.oneOf [ Json.Decode.field "repeat" Json.Decode.bool, Json.Decode.succeed False ])
                        |> Json.Decode.andThen
                            (\pressed ->
                                case pressed of
                                    "Enter" ->
                                        Json.Decode.succeed ( enter, True )

                                    _ ->
                                        Json.Decode.fail "Not a send key"
                            )
                    )
                ]
                []
            ]

        ( wide, narrow ) =
            case field.delivery of
                DuringWork _ _ ->
                    ( "Tell the agent something. It hears you at its next step.", "Tell the agent something…" )

                _ ->
                    Maybe.withDefault ( "Ask anything…", "Ask anything…" ) (Maybe.map (\workspace -> ( "Message " ++ workspace.name ++ "…", "Message " ++ workspace.name ++ "…" )) field.runs)
    in
    Html.div [ class "ch-composer" ]
        (messages
            ++ [ Html.node "x-chat-attach"
                    [ class "ch-box", Html.Events.on "chat-attached" attaching ]
                    (thumbs
                        ++ List.concatMap typed [ ( "ch-say", wide, "wide" ), ( "ch-say-phone", narrow, "narrow" ) ]
                        ++ [ Html.div [ class "ch-tools" ]
                                ([ Html.button [ class "ch-tool", attribute "type" "button", attribute "data-attach" "", attribute "aria-label" "Attach files or images" ] [ Ui.Os.glyph "attachment" ]
                                 , Html.input [ attribute "type" "file", attribute "multiple" "", attribute "hidden" "", attribute "data-attach-files" "" ] []
                                 , recorder
                                 , Html.span [ class "ch-tools-gap" ] []
                                 , Html.div [ class "ch-model" ] [ field.model, field.picker ]
                                 ]
                                    ++ immediate
                                    ++ [ Html.button
                                            [ class "ch-send"
                                            , attribute "type" "button"
                                            , attribute "aria-label" "Send"
                                            , Html.Attributes.disabled (String.isEmpty (String.trim field.draft))
                                            , Html.Events.onClick field.onSend
                                            ]
                                            [ Ui.Os.glyph "send" ]
                                       ]
                                )
                           ]
                    )
               ]
            ++ (case field.delivery of
                    DuringWork _ _ ->
                        [ Html.small [ class "ch-shortcut" ] [ Html.text "Enter queues a message. Press Enter again or use Send now to send it." ] ]

                    _ ->
                        []
               )
            ++ Maybe.withDefault []
                (Maybe.map
                    (\workspace ->
                        [ Html.p [ class "ch-runs" ]
                            [ Html.text
                                ("Runs in "
                                    ++ workspace.name
                                    ++ " · "
                                    ++ (case workspace.checkout of
                                            MainFolder _ ->
                                                "Main folder"

                                            Worktree worktree ->
                                                "Worktree " ++ worktree.name
                                       )
                                    ++ " ("
                                    ++ workspace.path
                                    ++ ")"
                                )
                            ]
                        ]
                    )
                    field.runs
                )
        )
