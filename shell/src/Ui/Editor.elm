module Ui.Editor exposing (Acts(..), Bar(..), Cell, PullBar(..), Sending(..), Standing(..), Kind(..), Looking(..), Option, Place, Rail, Recent, Tab, Width(..), bottom, change, commentBox, comments, diff, diffLine, empty, fileBar, fileView, group, head, hints, hit, hitFile, hosted, hunkHead, note, opener, panel, pullReview, rail, remark, review, sendReview, search, seg, splitRow, sub, surface, tabs, treeFile, treeFolder, trust)

{-| The editor surface's components (board H4, `Editor.dc.html`): the surface beside a chat, full width or opened from the dock, with its header (the place switcher, Full width, close), the rail (Files, Search, Changes, Problems, Terminal), the open files' tabs, the dock's start with Open a file and the recent files, a view hosted in a slot, the bottom panel, the side panel with the tree, the search and the changed files with Accept and Discard, the question whether to review a chat's edits or trust them, the review bar, the file bar with File | Diff, the unified or split diff with its hunks, the file at a line, and the key hints. Styled by the OS layer's sheet, `home.css`.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Json.Decode
import Json.Encode
import Ui.Os


{-| Whether a row, a rail item or a toggle is the one shown now.
-}
type Looking
    = Looked
    | Unlooked


{-| Whether the surface shares the screen with the chat or takes all of it.
-}
type Width
    = Beside
    | Full


{-| Where the surface's files are: the project, the branch or worktree, and the project's tone.
-}
type alias Place =
    { project : String, branch : String, tone : String }


{-| A rail item: its words, its keys, its glyph, whether its panel shows, the count on it with what it counts, and what pressing it does.
-}
type alias Rail msg =
    { label : String, keys : String, glyph : String, looking : Looking, badge : Maybe { count : Int, said : String }, onPress : msg }


{-| One choice of a segmented toggle.
-}
type alias Option msg =
    { label : String, looking : Looking, onPress : msg }


{-| What a file offers here: Accept and Discard while undecided, Discard alone while the chat's edits are trusted, nothing while undecided with its buttons in the file bar (a phone), nothing once decided, or nothing for a file no chat changed.
-}
type Acts msg
    = Deciding { accept : msg, discard : msg }
    | Discarding msg
    | Elsewhere
    | Decided
    | Unchanged


{-| An open file's tab: its name, what it shows besides the file (Diff), whether it is the one shown, and what picking and closing it do.
-}
type alias Tab msg =
    { name : String, kind : Maybe String, looking : Looking, onPick : msg, onClose : msg }


{-| A recently opened file on the dock's start: its path, its place, and what opening it does.
-}
type alias Recent msg =
    { name : String, dir : String, place : Place, onOpen : msg }


{-| What the review bar offers: Discard all and Accept all while files wait, nothing once every file is decided, or Review each while the chat's edits are trusted.
-}
type Bar msg
    = Ruling { accept : msg, discard : msg }
    | Ruled
    | Trusting msg


{-| Where the chat's review of a pull request is: a draft to send, or sent, with what it said and where to read it.
-}
type PullBar msg
    = Draft { unsent : Int, onSend : msg }
    | Delivered { sent : Int, said : String, link : String }


{-| A comment not sent yet, that can be edited or removed, or one GitHub has.
-}
type Standing msg
    = Unsent { edit : msg, remove : msg }
    | Sent


{-| Whether what was written waits for the person, or was handed on and waits for an answer.
-}
type Sending
    = Writing
    | Handed


{-| What a line of a diff is.
-}
type Kind
    = Kept
    | Added
    | Removed


{-| One side of a split diff's row: its line number, what it is, its text, whether it is picked, what a click and a double click do, and how to comment on it, where it can be.
-}
type alias Cell msg =
    { number : Int, kind : Kind, text : String, looking : Looking, onPick : msg, onOpen : msg, onComment : Maybe msg }


looked : Looking -> String
looked looking =
    case looking of
        Looked ->
            "true"

        Unlooked ->
            "false"


surface : { width : Width, keys : Json.Decode.Decoder ( msg, Bool ), head : Html msg, rail : Html msg, side : Maybe (Html msg), main : List (Html msg), over : Maybe (Html msg) } -> Html msg
surface shown =
    Html.section
        [ class "ed"
        , id "ed"
        , attribute "aria-label" "Editor"
        , attribute "tabindex" "-1"
        , attribute "data-width"
            (case shown.width of
                Beside ->
                    "beside"

                Full ->
                    "full"
            )
        , attribute "data-side"
            (Maybe.withDefault "shut" (Maybe.map (\_ -> "open") shown.side))
        , Html.Events.preventDefaultOn "keydown" shown.keys
        ]
        (shown.head :: shown.rail :: Maybe.withDefault [] (Maybe.map List.singleton shown.side) ++ [ Html.div [ class "ed-col" ] shown.main ] ++ Maybe.withDefault [] (Maybe.map List.singleton shown.over))


head : { place : Maybe Place, onPlace : msg, toggle : Maybe (Html msg), full : Maybe { width : Width, onPress : msg }, onClose : Maybe msg } -> Html msg
head shown =
    Html.header [ class "ed-head" ]
        ([ Html.button
            (class "ed-place"
                :: attribute "type" "button"
                :: Html.Events.onClick shown.onPlace
                :: Maybe.withDefault [ attribute "aria-label" "Choose a checkout: go to a file" ]
                    (Maybe.map (\place -> [ attribute "data-workspace-tone" place.tone, attribute "aria-label" ("Place: " ++ place.project ++ " · " ++ place.branch ++ ". Go to a file") ]) shown.place)
            )
            (Maybe.withDefault [ Html.span [ class "ed-place-branch" ] [ Html.text "Choose a checkout" ] ]
                (Maybe.map (\place -> [ Ui.Os.glyph "branch", Html.span [ class "ed-place-name" ] [ Html.text place.project ], Html.span [ class "ed-place-branch" ] [ Html.text place.branch ] ]) shown.place)
                ++ [ Ui.Os.glyph "chevron--down" ]
            )
         , Html.span [ class "ed-grow" ] []
         ]
            ++ Maybe.withDefault [] (Maybe.map (\toggle -> [ toggle ]) shown.toggle)
            ++ Maybe.withDefault []
                (Maybe.map
                    (\full ->
                        [ Html.button
                            [ class "ed-sq"
                            , attribute "type" "button"
                            , attribute "data-full" ""
                            , attribute "aria-pressed"
                                (case full.width of
                                    Full ->
                                        "true"

                                    Beside ->
                                        "false"
                                )
                            , Html.Events.onClick full.onPress
                            ]
                            [ Ui.Os.glyph "maximize", Html.text "Full width"
                            ]
                        ]
                    )
                    shown.full
                )
            ++ Maybe.withDefault [] (Maybe.map (\onClose -> [ Html.button [ class "ed-sq ed-icon", attribute "type" "button", attribute "aria-label" "Close the editor", Html.Events.onClick onClose ] [ Ui.Os.glyph "close" ] ]) shown.onClose)
        )


rail : List (Rail msg) -> Html msg
rail items =
    Html.nav [ class "ed-rail", attribute "aria-label" "Editor views" ]
        (List.map
            (\item ->
                Html.button
                    [ attribute "type" "button"
                    , attribute "data-rail" item.label
                    , attribute "aria-pressed" (looked item.looking)
                    , attribute "aria-label" (item.label ++ Maybe.withDefault "" (Maybe.map (\count -> ", " ++ String.fromInt count.count ++ " " ++ count.said) item.badge) ++ " (" ++ item.keys ++ ")")
                    , Html.Events.onClick item.onPress
                    ]
                    (Ui.Os.glyph item.glyph :: Maybe.withDefault [] (Maybe.map (\count -> [ Html.span [ class "ed-badge", attribute "aria-hidden" "true" ] [ Html.text (String.fromInt count.count) ] ]) item.badge))
            )
            items
        )


panel : { title : String, onHide : msg, sub : List (Html msg), body : List (Html msg) } -> Html msg
panel shown =
    Html.aside [ class "ed-side", attribute "aria-label" shown.title ]
        (Html.div [ class "ed-panel-head" ]
            [ Html.h2 [] [ Html.text shown.title ]
            , Html.button [ class "ed-sq ed-icon ed-hide", attribute "type" "button", attribute "aria-label" ("Hide " ++ shown.title), Html.Events.onClick shown.onHide ] [ Ui.Os.glyph "close" ]
            ]
            :: shown.sub
            ++ [ Html.div [ class "ed-panel-body" ] shown.body ]
        )


sub : { lead : Maybe String, text : String } -> Html msg
sub shown =
    Html.p [ class "ed-sub" ] (Maybe.withDefault [] (Maybe.map (\lead -> [ Html.span [] [ Html.text lead ] ]) shown.lead) ++ [ Html.text shown.text ])


note : String -> Html msg
note words =
    Html.p [ class "ed-note" ] [ Html.text words ]


group : String -> Html msg
group words =
    Html.p [ class "ed-group" ] [ Html.text words ]


treeFolder : { name : String, depth : Int } -> Html msg
treeFolder shown =
    Html.p [ class "ed-tree ed-tree-dir", attribute "data-depth" (String.fromInt (min 8 shown.depth)) ] [ Ui.Os.glyph "folder", Html.text shown.name ]


treeFile : { path : String, name : String, depth : Int, mark : Maybe String, looking : Looking, onOpen : msg } -> Html msg
treeFile shown =
    Html.button
        [ class "ed-tree ed-tree-file"
        , attribute "type" "button"
        , attribute "data-depth" (String.fromInt (min 8 shown.depth))
        , attribute "data-path" shown.path
        , attribute "aria-current" (looked shown.looking)
        , Html.Events.onClick shown.onOpen
        ]
        (Ui.Os.glyph "document" :: Html.span [ class "ed-tree-name" ] [ Html.text shown.name ] :: Maybe.withDefault [] (Maybe.map (\mark -> [ Html.span [ class "ed-tree-mark" ] [ Html.text mark ] ]) shown.mark))


search : { value : String, label : String, onInput : String -> msg } -> Html msg
search shown =
    Html.div [ class "ed-find" ]
        [ Html.input
            [ id "ed-find"
            , attribute "type" "search"
            , attribute "placeholder" "Search"
            , attribute "aria-label" shown.label
            , attribute "autocomplete" "off"
            , property "value" (Json.Encode.string shown.value)
            , Html.Events.onInput shown.onInput
            ]
            []
        ]


hitFile : { name : String, dir : String, count : Int } -> Html msg
hitFile shown =
    Html.p [ class "ed-hit-file" ] [ Ui.Os.glyph "document", Html.strong [] [ Html.text shown.name ], Html.span [ class "ed-dir" ] [ Html.text shown.dir ], Html.span [ class "ed-hit-count" ] [ Html.text (String.fromInt shown.count) ] ]


hit : { line : Int, text : String, query : String, onOpen : msg } -> Html msg
hit shown =
    let
        trimmed =
            String.trimLeft shown.text

        at =
            Maybe.withDefault -1 (List.head (String.indexes (String.toLower shown.query) (String.toLower trimmed)))

        cut =
            if at < 0 then
                [ Html.text trimmed ]

            else
                [ Html.text (String.left at trimmed)
                , Html.mark [] [ Html.text (String.slice at (at + String.length shown.query) trimmed) ]
                , Html.text (String.dropLeft (at + String.length shown.query) trimmed)
                ]
    in
    Html.button [ class "ed-hit", attribute "type" "button", Html.Events.onClick shown.onOpen ] [ Html.span [ class "ed-no" ] [ Html.text (String.fromInt shown.line) ], Html.code [] cut ]


change : { path : String, status : String, statusLabel : String, name : String, dir : String, added : Int, removed : Int, comments : Int, looking : Looking, onOpen : msg, acts : Acts msg } -> Html msg
change shown =
    Html.div
        [ class "ed-cf-row"
        , attribute "data-file" shown.path
        , attribute "data-looked" (looked shown.looking)
        , attribute "data-decided"
            (case shown.acts of
                Decided ->
                    "true"

                _ ->
                    "false"
            )
        ]
        [ Html.button [ class "ed-cf", attribute "type" "button", attribute "role" "option", attribute "aria-selected" (looked shown.looking), Html.Events.onClick shown.onOpen ]
            [ Html.span [ class "ed-cf-st", attribute "aria-label" shown.statusLabel ] [ Html.text shown.status ]
            , Html.span [ class "ed-cf-nm" ] [ Html.span [] [ Html.text shown.name ], Html.span [ class "ed-dir" ] [ Html.text shown.dir ] ]
            , Html.span [ class "ed-cf-cnt" ]
                ((if shown.comments > 0 then
                    [ Html.span [ class "ed-cf-said", attribute "aria-label" (comments shown.comments) ] [ Ui.Os.glyph "chat", Html.text (String.fromInt shown.comments) ] ]

                  else
                    []
                 )
                    ++ counted shown
                )
            ]
        , case shown.acts of
            Deciding deciding ->
                Html.span [ class "ed-cf-acts" ]
                    [ Html.button [ class "ed-btn2", attribute "type" "button", attribute "data-rule" "discard", attribute "aria-label" ("Discard " ++ shown.name), Html.Events.onClick deciding.discard ] [ Html.text "Discard" ]
                    , Html.button [ class "ed-btn2", attribute "type" "button", attribute "data-rule" "accept", attribute "aria-label" ("Accept " ++ shown.name), Html.Events.onClick deciding.accept ] [ Html.text "Accept" ]
                    ]

            Discarding discard ->
                Html.span [ class "ed-cf-acts" ]
                    [ Html.button [ class "ed-btn2", attribute "type" "button", attribute "data-rule" "discard", attribute "aria-label" ("Discard " ++ shown.name), Html.Events.onClick discard ] [ Html.text "Discard" ] ]

            _ ->
                Html.text ""
        ]


trust : { review : msg, trustChat : msg, trustAll : msg } -> Html msg
trust shown =
    Html.div [ class "ed-trust", attribute "role" "group", attribute "aria-label" "Review or trust" ]
        [ Html.p [] [ Html.strong [] [ Html.text "These edits are on disk already." ], Html.text " The agent did not wait for you. Review them file by file, or trust its edits?" ]
        , Html.div [ class "ed-trust-acts" ]
            [ Html.button [ class "ed-btn2", attribute "type" "button", attribute "data-trust" "review_each", Html.Events.onClick shown.review ] [ Html.text "Review each" ]
            , Html.button [ class "ed-btn2", attribute "type" "button", attribute "data-trust" "trust_chat", Html.Events.onClick shown.trustChat ] [ Html.text "Trust this chat" ]
            , Html.button [ class "ed-btn2", attribute "type" "button", attribute "data-trust" "trust_all", Html.Events.onClick shown.trustAll ] [ Html.text "Trust all chats" ]
            ]
        ]


review : { files : Int, added : Int, removed : Int, base : String, done : String, acts : Bar msg } -> Html msg
review shown =
    Html.div [ class "ed-review" ]
        (Html.span [ class "ed-review-text" ]
            (case ( shown.acts, shown.files ) of
                ( Ruled, 0 ) ->
                    [ Html.text
                        ("Nothing left to decide"
                            ++ (if String.isEmpty shown.done then
                                    ""

                                else
                                    " · " ++ shown.done
                               )
                        )
                    ]

                _ ->
                    [ Html.text
                        ("All changes · "
                            ++ String.fromInt shown.files
                            ++ (if shown.files == 1 then
                                    " file · "

                                else
                                    " files · "
                               )
                        )
                    ]
                        ++ counted shown
                        ++ [ Html.span [ class "ed-quiet" ]
                                [ Html.text
                                    (" against "
                                        ++ shown.base
                                        ++ (if String.isEmpty shown.done then
                                                ""

                                            else
                                                " · " ++ shown.done
                                           )
                                    )
                                ]
                           ]
            )
            :: (case shown.acts of
                    Ruling deciding ->
                        [ Html.button [ class "ed-btn2", attribute "type" "button", attribute "data-rule-all" "discard", Html.Events.onClick deciding.discard ] [ Html.text "Discard all" ]
                        , Html.button [ class "ed-btn1", attribute "type" "button", attribute "data-rule-all" "accept", Html.Events.onClick deciding.accept ] [ Html.text "Accept all" ]
                        ]

                    Trusting onReview ->
                        [ Html.button [ class "ed-btn2", attribute "type" "button", attribute "data-trust" "review_each", Html.Events.onClick onReview ] [ Html.text "Review each" ] ]

                    Ruled ->
                        []
               )
        )


comments : Int -> String
comments count =
    case count of
        0 ->
            "no comments"

        1 ->
            "1 comment"

        _ ->
            String.fromInt count ++ " comments"


pullReview : { files : Int, added : Int, removed : Int, base : String, bar : PullBar msg } -> Html msg
pullReview shown =
    Html.div [ class "ed-review" ]
        (case shown.bar of
            Draft draft ->
                [ Html.span [ class "ed-review-text" ]
                    (Html.text
                        (String.fromInt shown.files
                            ++ (if shown.files == 1 then
                                    " file · "

                                else
                                    " files · "
                               )
                        )
                        :: counted shown
                        ++ [ Html.span [ class "ed-quiet" ] [ Html.text (" into " ++ shown.base ++ " · " ++ comments draft.unsent ++ ", not sent yet") ] ]
                    )
                , Html.button [ class "ed-btn1", attribute "type" "button", attribute "data-review" "send", Html.Events.onClick draft.onSend ] [ Html.text "Send review…" ]
                ]

            Delivered delivered ->
                [ Html.span [ class "ed-review-text" ] [ Html.text ("Sent to GitHub · " ++ comments delivered.sent), Html.span [ class "ed-quiet" ] [ Html.text (" · " ++ delivered.said) ] ]
                , Html.a [ class "ed-btn2", attribute "href" delivered.link, attribute "target" "_blank", attribute "rel" "noopener" ] [ Html.text "Open on GitHub" ]
                ]
        )


remark : { by : String, on : Maybe String, text : String, standing : Standing msg } -> Html msg
remark shown =
    Html.div [ class "ed-remark" ]
        [ Html.div [ class "ed-remark-by" ]
            (Html.span [] [ Html.text shown.by ]
                :: Maybe.withDefault [] (Maybe.map (\on -> [ Html.span [] [ Html.text on ] ]) shown.on)
                ++ (case shown.standing of
                        Unsent unsent ->
                            [ Html.span [] [ Html.text "Not sent yet" ]
                            , Html.span [ class "ed-grow" ] []
                            , Html.button [ class "ed-link", attribute "type" "button", Html.Events.onClick unsent.edit ] [ Html.text "Edit" ]
                            , Html.button [ class "ed-link", attribute "type" "button", Html.Events.onClick unsent.remove ] [ Html.text "Remove" ]
                            ]

                        Sent ->
                            [ Html.span [] [ Html.text "Sent" ] ]
                   )
            )
        , Html.p [] [ Html.text shown.text ]
        ]


handing : Sending -> { ready : String, handed : String } -> { attributes : List (Html.Attribute msg), label : Html msg }
handing sending said =
    case sending of
        Writing ->
            { attributes = [], label = Html.text said.ready }

        Handed ->
            { attributes = [ Html.Attributes.disabled True ], label = Html.text said.handed }


commentBox : { text : String, sending : Sending, onInput : String -> msg, onCancel : msg, onAsk : msg, onAdd : msg } -> Html msg
commentBox shown =
    let
        adding =
            handing shown.sending { ready = "Add to review", handed = "Adding…" }
    in
    Html.div [ class "ed-cbox" ]
        [ Html.textarea
            [ id "ed-comment"
            , attribute "aria-label" "Comment on this line"
            , attribute "rows" "3"
            , property "value" (Json.Encode.string shown.text)
            , Html.Events.onInput shown.onInput
            ]
            []
        , Html.div [ class "ed-cbox-acts" ]
            [ Html.span [ class "ed-cbox-helper" ] [ Html.text "Kept in your review. Nothing goes to GitHub yet." ]
            , Html.button [ class "ed-btn2", attribute "type" "button", Html.Events.onClick shown.onCancel ] [ Html.text "Cancel" ]
            , Html.button [ class "ed-btn2", attribute "type" "button", Html.Events.onClick shown.onAsk ] [ Html.text "Ask the agent" ]
            , Html.button ([ class "ed-btn1", attribute "type" "button", Html.Events.onClick shown.onAdd ] ++ adding.attributes) [ adding.label ]
            ]
        ]


sendReview : { number : Int, author : String, unsent : Int, answers : List (Option msg), words : String, sending : Sending, onWords : String -> msg, onLater : msg, onSend : msg } -> Html msg
sendReview shown =
    let
        going =
            handing shown.sending { ready = "Send to GitHub", handed = "Sending…" }
    in
    Html.div [ class "ed-send-wrap" ]
        [ Html.section [ class "ed-send", attribute "role" "dialog", attribute "aria-modal" "true", attribute "aria-label" "Send your review" ]
            [ Html.h2 [] [ Html.text ("Send your review of #" ++ String.fromInt shown.number ++ "?") ]
            , Html.p []
                [ Html.text
                    ("It goes to GitHub under your name"
                        ++ (if shown.unsent > 0 then
                                ", with " ++ comments shown.unsent ++ " on the lines. "

                            else
                                ". "
                           )
                        ++ shown.author
                        ++ " gets a notification."
                    )
                ]
            , Html.fieldset [ attribute "aria-label" "Your answer" ]
                (List.map
                    (\answer ->
                        Html.label []
                            [ Html.input [ attribute "type" "radio", attribute "name" "ed-answer", Html.Attributes.checked (answer.looking == Looked), Html.Events.onClick answer.onPress ] []
                            , Html.text answer.label
                            ]
                    )
                    shown.answers
                )
            , Html.textarea [ id "ed-words", attribute "aria-label" "A few words for the whole review", attribute "placeholder" "A few words for the whole review", property "value" (Json.Encode.string shown.words), Html.Events.onInput shown.onWords ] []
            , Html.div [ class "ed-send-acts" ]
                [ Html.button [ class "ed-btn2", attribute "type" "button", Html.Events.onClick shown.onLater ] [ Html.text "Not now" ]
                , Html.button ([ class "ed-btn1", attribute "type" "button", attribute "data-review" "go", Html.Events.onClick shown.onSend ] ++ going.attributes) [ going.label ]
                ]
            ]
        ]


seg : { label : String, options : List (Option msg) } -> Html msg
seg shown =
    Html.div [ class "ed-seg", attribute "role" "group", attribute "aria-label" shown.label ]
        (List.map (\option -> Html.button [ attribute "type" "button", attribute "aria-pressed" (looked option.looking), Html.Events.onClick option.onPress ] [ Html.text option.label ]) shown.options)


tabs : List (Tab msg) -> Html msg
tabs open =
    Html.div [ class "ed-tabs", attribute "role" "tablist", attribute "aria-label" "Open files" ]
        (List.map
            (\one ->
                Html.div [ class "ed-tab", attribute "role" "tab", attribute "aria-selected" (looked one.looking) ]
                    (Html.button [ class "ed-tab-pick", attribute "type" "button", Html.Events.onClick one.onPick ]
                        (Ui.Os.glyph "document"
                            :: Html.span [ class "ed-tab-name" ] [ Html.text one.name ]
                            :: Maybe.withDefault [] (Maybe.map (\kind -> [ Html.span [ class "ed-tab-kind" ] [ Html.text kind ] ]) one.kind)
                        )
                        :: [ Html.button [ class "ed-tab-x", attribute "type" "button", attribute "aria-label" ("Close " ++ one.name), Html.Events.onClick one.onClose ] [ Ui.Os.glyph "close" ] ]
                    )
            )
            open
        )


counted : { a | added : Int, removed : Int } -> List (Html msg)
counted lines =
    List.intersperse (Html.text " ")
        ((if lines.added > 0 then
            [ Html.span [ class "ed-plus" ] [ Html.text ("+" ++ String.fromInt lines.added) ] ]

          else
            []
         )
            ++ (if lines.removed > 0 then
                    [ Html.span [ class "ed-minus" ] [ Html.text ("−" ++ String.fromInt lines.removed) ] ]

                else
                    []
               )
        )


fileBar : { dir : String, name : String, counts : Maybe { added : Int, removed : Int }, layout : Maybe (Html msg), toggle : Maybe (Html msg), acts : Acts msg } -> Html msg
fileBar shown =
    Html.nav [ class "ed-fbar", attribute "aria-label" "File" ]
        (Html.span [ class "ed-crumb" ]
            (Html.span [ class "ed-path" ] [ Html.span [ class "ed-dir" ] [ Html.text shown.dir ], Html.strong [] [ Html.text shown.name ] ]
                :: Maybe.withDefault [] (Maybe.map (\counts -> [ Html.span [ class "ed-crumb-cnt" ] (counted counts) ]) shown.counts)
            )
            :: Maybe.withDefault [] (Maybe.map (\layout -> [ Html.span [ class "ed-fbar-layout" ] [ layout ] ]) shown.layout)
            ++ Maybe.withDefault [] (Maybe.map (\toggle -> [ Html.span [ class "ed-fbar-toggle" ] [ toggle, Html.span [ class "ed-keys" ] [ Html.text "⌘D" ] ] ]) shown.toggle)
            ++ (case shown.acts of
                    Deciding deciding ->
                        [ Html.span [ class "ed-fbar-acts" ]
                            [ Html.button [ class "ed-btn2", attribute "type" "button", attribute "data-rule" "discard", Html.Events.onClick deciding.discard ] [ Html.text "Discard" ]
                            , Html.button [ class "ed-btn2", attribute "type" "button", attribute "data-rule" "accept", Html.Events.onClick deciding.accept ] [ Html.text "Accept" ]
                            ]
                        ]

                    Discarding discard ->
                        [ Html.span [ class "ed-fbar-acts" ] [ Html.button [ class "ed-btn2", attribute "type" "button", attribute "data-rule" "discard", Html.Events.onClick discard ] [ Html.text "Discard" ] ] ]

                    _ ->
                        []
               )
        )


diff : { label : String, rows : List (Html msg) } -> Html msg
diff shown =
    Html.div [ class "ed-body", attribute "role" "grid", attribute "aria-label" shown.label ] shown.rows


hunkHead : { text : String, context : Maybe String, looking : Looking } -> Html msg
hunkHead shown =
    Html.p [ class "ed-hunk", attribute "data-looked" (looked shown.looking) ]
        (Html.span [] [ Html.text shown.text ] :: Maybe.withDefault [] (Maybe.map (\context -> [ Html.span [ class "ed-hunk-fn" ] [ Html.text (String.trim context) ] ]) shown.context))


kindName : Kind -> String
kindName kind =
    case kind of
        Kept ->
            "kept"

        Added ->
            "added"

        Removed ->
            "removed"


sign : Kind -> String
sign kind =
    case kind of
        Kept ->
            ""

        Added ->
            "+"

        Removed ->
            "−"


commenting : Maybe msg -> List (Html msg)
commenting onComment =
    Maybe.withDefault [] (Maybe.map (\comment -> [ Html.button [ attribute "type" "button", attribute "data-comment" "", Html.Events.stopPropagationOn "click" (Json.Decode.succeed ( comment, True )) ] [ Html.text "Comment" ] ]) onComment)


diffLine : { old : Maybe Int, new : Maybe Int, kind : Kind, text : String, looking : Looking, onPick : msg, onOpen : msg, onComment : Maybe msg } -> Html msg
diffLine shown =
    let
        number found =
            Maybe.withDefault "" (Maybe.map String.fromInt found)
    in
    Html.div
        [ class "ed-dl"
        , attribute "data-kind" (kindName shown.kind)
        , attribute "data-looked" (looked shown.looking)
        , attribute "data-line" (number shown.new)
        , Html.Events.onClick shown.onPick
        , Html.Events.onDoubleClick shown.onOpen
        ]
        [ Html.span [ class "ed-no ed-no-old" ] [ Html.text (number shown.old) ]
        , Html.span [ class "ed-no ed-no-new" ] [ Html.text (number shown.new) ]
        , Html.span [ class "ed-no ed-no-one" ]
            [ Html.text
                (case shown.kind of
                    Removed ->
                        number shown.old

                    _ ->
                        number shown.new
                )
            ]
        , Html.span [ class "ed-bar" ] []
        , Html.span [ class "ed-sg" ] [ Html.text (sign shown.kind) ]
        , Html.code [] [ Html.text shown.text ]
        , Html.span [ class "ed-acts" ] (commenting shown.onComment ++ [ Html.button [ attribute "type" "button", Html.Events.onClick shown.onOpen ] [ Html.text "Open file", Html.span [ class "ed-keys" ] [ Html.text "↵" ] ] ])
        ]


splitRow : { left : Maybe (Cell msg), right : Maybe (Cell msg) } -> Html msg
splitRow shown =
    let
        cell found =
            Maybe.withDefault (Html.div [ class "ed-dl ed-dl-empty" ] [ Html.span [ class "ed-no" ] [], Html.span [ class "ed-bar" ] [], Html.span [ class "ed-sg" ] [], Html.code [] [] ])
                (Maybe.map
                    (\one ->
                        Html.div
                            [ class "ed-dl"
                            , attribute "data-kind" (kindName one.kind)
                            , attribute "data-looked" (looked one.looking)
                            , Html.Events.onClick one.onPick
                            , Html.Events.onDoubleClick one.onOpen
                            ]
                            (Html.span [ class "ed-no" ] [ Html.text (String.fromInt one.number) ]
                                :: Html.span [ class "ed-bar" ] []
                                :: Html.span [ class "ed-sg" ] [ Html.text (sign one.kind) ]
                                :: Html.code [] [ Html.text one.text ]
                                :: (case commenting one.onComment of
                                        [] ->
                                            []

                                        acts ->
                                            [ Html.span [ class "ed-acts" ] acts ]
                                   )
                            )
                    )
                    found
                )
    in
    Html.div [ class "ed-split" ] [ cell shown.left, cell shown.right ]


fileView : { path : String, text : String, version : String, line : Int, stamp : Int } -> Html msg
fileView shown =
    Html.div [ class "ed-code" ]
        [ Html.node "x-editor"
            [ class "ed-editor"
            , property "doc" (Json.Encode.object [ ( "path", Json.Encode.string shown.path ), ( "text", Json.Encode.string shown.text ), ( "version", Json.Encode.string shown.version ), ( "language", Json.Encode.string "" ) ])
            , property "mode" (Json.Encode.string "read")
            , property "reveal" (Json.Encode.object [ ( "stamp", Json.Encode.int shown.stamp ), ( "line", Json.Encode.int shown.line ), ( "column", Json.Encode.int 1 ) ])
            ]
            []
        ]


empty : { title : String, text : String } -> Html msg
empty shown =
    Html.div [ class "ed-start" ] [ Html.h2 [] [ Html.text shown.title ], Html.p [] [ Html.text shown.text ] ]


hints : List String -> Html msg
hints words =
    Html.footer [ class "ed-foot" ] (List.map (\word -> Html.span [] [ Html.text word ]) words)


hosted : String -> Html msg
hosted key =
    Html.node "x-slot" [ attribute "surface" key, class "ed-slot" ] []


opener : { said : String, helper : String, onSay : String -> msg, recent : List (Recent msg) } -> Html msg
opener shown =
    Html.div [ class "ed-start" ]
        [ Html.div [ class "ed-start-col" ]
            (Html.label [ class "ed-field" ]
                [ Html.span [ class "ed-field-label" ] [ Html.text "Open a file" ]
                , Html.input
                    [ id "ed-say"
                    , attribute "placeholder" "Say a file or project…"
                    , attribute "autocomplete" "off"
                    , property "value" (Json.Encode.string shown.said)
                    , Html.Events.onInput shown.onSay
                    ]
                    []
                , Html.span [ class "ed-field-helper" ] [ Html.text shown.helper ]
                ]
                :: (case shown.recent of
                        [] ->
                            []

                        _ ->
                            [ Html.h2 [] [ Html.text "Recent files" ]
                            , Html.div [ class "ed-files" ]
                                (List.map
                                    (\one ->
                                        Html.button [ class "ed-frow", attribute "type" "button", attribute "data-path" (one.dir ++ one.name), Html.Events.onClick one.onOpen ]
                                            [ Ui.Os.glyph "document"
                                            , Html.span [ class "ed-frow-nm" ] [ Html.span [] [ Html.text one.name ], Html.span [ class "ed-dir" ] [ Html.text one.dir ] ]
                                            , Html.span [ class "ed-frow-where", attribute "data-workspace-tone" one.place.tone ] [ Ui.Os.glyph "folder", Html.text (one.place.project ++ " · " ++ one.place.branch) ]
                                            ]
                                    )
                                    shown.recent
                                )
                            ]
                   )
            )
        ]


bottom : { title : String, onHide : msg, body : List (Html msg) } -> Html msg
bottom shown =
    Html.section [ class "ed-bottom", attribute "aria-label" shown.title ]
        [ Html.div [ class "ed-panel-head" ]
            [ Html.h2 [] [ Html.text shown.title ]
            , Html.button [ class "ed-sq ed-icon", attribute "type" "button", attribute "aria-label" ("Hide " ++ shown.title), Html.Events.onClick shown.onHide ] [ Ui.Os.glyph "close" ]
            ]
        , Html.div [ class "ed-bottom-body" ] shown.body
        ]
