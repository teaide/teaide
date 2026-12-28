module Ui.Chat exposing (Action, Addressee, Beside, Callee, Calling, Leader(..), To, ToList(..), Git(..), Lane, Room, Speaker, Task, OpenWith, Openers(..), Attached, Change(..), Checkout(..), Choice, Chosen(..), Delivery(..), Dictated(..), Ear(..), Folder, Listing(..), Microphone(..), Mark(..), Pane(..), Panel(..), Pick, Picture(..), Pin(..), Place(..), Queued, Removal, Row, Runs(..), Standing(..), Trouble(..), Touched, Turn(..), Voice(..), Workspace, Writer(..), beside, composer, cover, headTrashId, inkOf, keepId, list, liveWidget, newId, order, reminder, rowId, trashId, thread, tone, unopened, view)

{-| The Chats app's components (the mock-ups G, the phone and Chats across projects): the list of chats with its rows, the thread column read like a conversation (the person's words and pictures as a bubble, the agent's words as text, each action as one plain line that opens to its output or diff, two or more in a row folded into one summary line that opens to them, one live line while it works, a decision card, a widget card, the trust asked in place, what stops a chat from starting), and the composer with Attach, the microphone, the model chip and Send. Styled by the OS layer's sheet, `home.css`.
-}

import Char
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Json.Decode
import Json.Encode
import Protocol
import Steps
import Ui.Answer
import Ui.Editor
import Ui.Os
import Ui.Running


{-| Who writes in the composer: one of this computer's own people, a guest who may write, told what they may do here, or a guest who only reads, told so in place of the composer.
-}
type Writer
    = Owning
    | Visiting String
    | Reading String


{-| Which pane a phone shows: the list, or the thread pushed in over it.
-}
type Pane
    = ListShown
    | ThreadShown Panel


type Panel
    = PanelOpen
    | PanelClosed


{-| Whose words a message is: the person's at this screen, or someone else's in the chat, each with their face.
-}
type Voice
    = Yours Ui.Os.Person
    | Theirs Ui.Os.Person


{-| A message waiting in the queue: its words, whose they are, and what Move up, Send now and Remove do.
-}
type alias Queued msg =
    { text : String, from : Voice, raise : msg, send : msg, remove : msg }


{-| The @ picker over the composer: who can be called, the one the arrow keys point at (any whole number, taken round the list), and what moving the pointer by a step and Escape do.
-}
type alias Calling msg =
    { callees : ( Callee msg, List (Callee msg) ), pointed : Int, onStep : Int -> msg, onShut : msg }


{-| The To chip's list of who answers: shut, or open with a row pointed.
-}
type ToList
    = ToShut
    | ToOpen Int


{-| What leads a row of the To list: an agent's face, or the group glyph for everyone here.
-}
type Leader
    = AgentLed Ui.Os.Face
    | AllLed


{-| One answer to "who answers": what leads it, its name, where it thinks and who pays, and what picking it does.
-}
type alias Addressee msg =
    { leader : Leader, name : String, detail : String, onPick : msg }


{-| The To chip in a room of two agents or more: who may answer, the chosen one, the list, and what pointing at a row, moving the pointer by a step and Escape do.
-}
type alias To msg =
    { rows : ( Addressee msg, List (Addressee msg) ), chosen : Int, listed : ToList, onPoint : Int -> msg, onStep : Int -> msg, onShut : msg }


{-| Someone the @ picker offers: their face, their name, where they are, and what choosing them does.
-}
type alias Callee msg =
    { face : Ui.Os.Face, name : String, detail : String, onPick : msg }


type Delivery msg
    = Ordinary
    | WaitingQueue (List (Queued msg))
    | DuringWork { queued : List (Queued msg), stop : Maybe msg }


{-| Chats show a status while work is active, waiting for the person, or failed.
-}
type Standing
    = NeedsYou
    | Working
    | Failed
    | Idle


{-| Where a chat runs in its project: the main folder on its branch, a worktree, or General's scratch folder.
-}
type Checkout
    = MainFolder (Maybe String)
    | Worktree { name : String, branch : String }
    | Scratch


{-| A project a chat belongs to: its id, its name, its folder and the checkout the chat runs in.
-}
type alias Workspace =
    { project : String, name : String, path : String, checkout : Checkout }


{-| Where a chat is: not in a project yet (its first message decides), or in a project's checkout.
-}
type Place
    = Unfiled
    | Placed Workspace
    | Away


{-| A project in the list as a folder: the project, its chats, and what its + does (none for a guest, who starts no chat).
-}
type alias Folder msg =
    { workspace : Workspace, rows : List (Row msg), onNew : Maybe msg }


{-| The head of the chats list: the whole directory under its title, or the sidebar beside a thread, whose All chats goes back to the directory.
-}
type Listing msg
    = Directory
    | Sidebar msg


{-| What running code from a folder lets run: the agent's own commands, or the programs the folder brings.
-}
type Runs
    = Commands (List String)
    | Programs (List String)


{-| A checkout the Change menu offers: its words, where it is and who made it, whether the chat runs there, and what picking it does.
-}
type alias Pick msg =
    { title : String, detail : String, chosen : Chosen, onPick : msg }


{-| Whether the chat runs in a checkout the menu offers.
-}
type Chosen
    = RunsHere
    | RunsElsewhere


{-| The Change menu under the composer: closed, with what opens it, or open with the checkouts, a new worktree where the project has git, and what closes it.
-}
type Change msg
    = MenuClosed msg
    | MenuOpen { picks : List (Pick msg), worktree : Maybe { detail : String, onPick : msg }, close : msg }


{-| The mark of the model that answered a chat last, or the plain chat glyph when it is not known.
-}
type Mark
    = Brand { brand : String, model : String }
    | Plain


{-| A chat in the list: its key, its title, where it runs, how it stands, its model's mark, the others looking at it now, and what picking it does.
-}
type alias Row msg =
    { key : String, title : String, place : Place, standing : Standing, mark : Mark, viewers : List Ui.Os.Person, removal : Maybe (Removal msg), onPick : msg }


{-| Taking a chat off the list: its trash button's name, what pressing it does, and, once pressed, the question in place with what Cancel and the verb do (told the row the list shows next).
-}
type alias Removal msg =
    { label : String, onAsk : msg, asked : Maybe { question : String, detail : String, verb : String, onKeep : msg, onGo : Maybe String -> msg } }


{-| A button of a card: its words and what pressing it does.
-}
type alias Choice msg =
    { label : String, onPress : msg }


{-| Whether a widget is on the home screen, and what pressing its button does: pin it, or take it off.
-}
type Pin msg
    = OnHome msg
    | OffHome msg


{-| What the browser can hear with: its own speech recogniser, a microphone it can record, or neither.
-}
type Ear
    = BrowserSpeech
    | BrowserRecorder
    | BrowserDeaf


{-| What the composer's dictation element tells: the microphone pressed (the browser's ear, and the draft split at the caret), words the browser heard so far, a take for the core opened, one of its numbered chunks of audio, the take finished after so many chunks, the browser's recogniser refusing service, a fault, the recogniser stopping by itself, or Enter or Esc pressed to stop.
-}
type Dictated
    = DictationPressed Ear { before : String, after : String }
    | DictationHeard { final : String, interim : String }
    | DictationStarted String
    | DictationChunk { take : String, number : Int, pcm : String }
    | DictationFinished { take : String, chunks : Int }
    | DictationUnserved
    | DictationFaulted String
    | DictationEnded
    | DictationStopped


{-| The composer's microphone: off, starting, listening with the browser's recogniser, recording for the core, writing down the last clip, or why it cannot listen.
-}
type Microphone
    = MicrophoneOff
    | MicrophoneStarting
    | MicrophoneHearing
    | MicrophoneOpening
    | MicrophoneRecording
    | MicrophoneWriting
    | MicrophoneUnable String


{-| Where a picture's bytes are: a file the core keeps for the chat, or a draft's data in the page.
-}
type Picture
    = Kept String
    | Drafted String


{-| A file that goes with the person's words: its name, media type and bytes, and what was waiting for the person when it is one (board M).
-}
type alias Attached =
    { name : String, media : String, picture : Picture, item : Maybe Protocol.WaitingItem }


{-| One action as a line: its kind, what it acted on, the agent's own words for it, a fact told at its end, what kept it from its end, and the output it opens to.
-}
type alias Action =
    { kind : Steps.Kind, target : String, said : Maybe String, result : String, trouble : Trouble, output : String }


{-| Whether an action came to its end: it did, it failed, or the person ended it.
-}
type Trouble
    = Fine
    | Went String
    | Cut String


{-| A file an agent changed, as a line that opens its diff: Created or Edited, its path, the lines added and removed, whether the editor shows it now, and what pressing it does.
-}
type alias Touched msg =
    { verb : String, path : String, added : Int, removed : Int, looking : Ui.Editor.Looking, open : msg, with : Maybe (OpenWith msg) }


{-| A file an agent read, as a line that opens it.
-}
type alias FileRead msg =
    { path : String, looking : Ui.Editor.Looking, open : msg }


{-| Whether an Edited line's Open with menu is open.
-}
type Openers
    = OpenersShut
    | OpenersShown


{-| Open with ▾ on an Edited line (board K).
-}
type alias OpenWith msg =
    { via : Maybe String, openers : Openers, toggle : msg, choices : List { title : String, mark : String, note : String, open : msg }, always : List { label : String, set : msg } }


{-| A widget opened beside the chat with what a line shows.
-}
type alias Beside msg =
    { title : String, about : String, body : Html msg, close : msg }


{-| Who a room's line is from: a face, the person whose lane it works in (an agent's), and whom it answers.
-}
type alias Speaker =
    { face : Ui.Os.Face, lane : Maybe Ui.Os.Person, answering : Maybe String }


{-| What git holds of a checkpoint: behind Show in git, or shown, each command (starting `$`) with what it printed.
-}
type Git msg
    = GitHidden msg
    | GitShown { lines : List String, hide : msg }


{-| A task of a room's plan: its number and title, who holds it, what it holds and its lease (or open), and its buttons.
-}
type alias Task msg =
    { title : String, holder : Maybe Ui.Os.Person, detail : String, presses : List (Choice msg) }


{-| An agent's face in a room's header, over its lane owner's ink, and what pressing it opens.
-}
type alias Lane msg =
    { agent : Ui.Os.Face, lane : Ui.Os.Person, open : msg }


{-| A room under a chat's title: its branch, how many agents work now, its head, the lanes that lack it, and its agents.
-}
type alias Room msg =
    { branch : String, working : Int, head : String, behind : Int, lanes : List (Lane msg) }


asked : { question : String, command : Maybe String } -> List (Html msg)
asked { question, command } =
    Maybe.withDefault [ Html.text question ]
        (Maybe.andThen
            (\line ->
                Maybe.map
                    (\at -> [ Html.text (String.left at question), Html.code [ class "w-md-code" ] [ Html.text line ], Html.text (String.dropLeft (at + String.length line) question) ])
                    (List.head (String.indexes line question))
            )
            command
        )


{-| A turn in the thread: the person's words and files, an action, the live line, a failure, an answer drawn by the caller, a decision the agent waits on, the trust asked before code runs, a widget made, what stops the chat from starting with the way out, a failure in plain words with its report under Details, a project opened in this window with a new chat there or staying, or the empty thread's invitation.
-}
type Turn msg
    = You { text : String, attached : List Attached, from : Voice }
    | Acted Action
    | Activity (List String)
    | Doing (Ui.Running.Shown msg) (List (Ui.Running.Shown msg))
    | Replied { body : Html msg, worked : Maybe Float }
    | Stopped
    | Broke String
    | Answer (Html msg)
    | Asked { question : String, command : Maybe String }
    | Decision { id : String, question : String, command : Maybe String, choices : List (Choice msg) }
    | WorkspaceChoices { project : String, first : { label : String, path : String, open : msg }, rest : List { label : String, path : String, open : msg } }
    | Edited (List (Touched msg))
    | Read (FileRead msg)
    | Reads (FileRead msg) (List (FileRead msg))
    | Changed { files : Int, added : Int, removed : Int, open : msg }
    | Pull { title : String, number : Int, by : String, changed : Maybe { files : Int, added : Int, removed : Int }, checks : Maybe String }
    | Reviewed { said : String, open : msg }
    | Made { widget : String, name : String, open : msg, pin : Maybe (Pin msg) }
    | WidgetPreview { title : String, body : Html msg, keep : msg, revise : msg }
    | WidgetRunning { widget : String, title : String, body : Maybe (Html msg), undo : Maybe msg, pin : Maybe (Pin msg) }
    | WidgetUndone String
    | Trust { project : String, folder : String, runs : Runs, allow : msg, later : msg }
    | Capability { capability : Protocol.TurnCapability, agent : String, why : String, command : Maybe String, place : String, answer : Protocol.CapabilityReply -> msg }
    | Pointed { from : Voice, card : Html msg }
    | Filed { text : String, keep : Maybe (Choice msg) }
    | Blocked { title : String, body : String, snippets : List String, way : Maybe (Choice msg) }
    | Failure { said : String, report : String }
    | Invitation String
    | Offer (Choice msg)
    | Appeared { widget : String, title : String, body : Html msg }
    | Asks { title : String, rights : List String, access : Maybe Protocol.AppAccess, allow : msg, later : msg }
    | By Speaker (Turn msg)
    | Line { verb : String, target : String, counts : Maybe { added : Int, removed : Int }, by : String, git : Maybe (Git msg) }
    | Plan (List (Task msg))



view : Pane -> { list : Html msg, thread : Html msg, surface : Maybe (Html msg) } -> Html msg
view pane drawn =
    Html.div
        [ class
            ((case pane of
                ThreadShown PanelOpen ->
                    "ch ch-threaded ch-with-panel"

                ThreadShown PanelClosed ->
                    "ch ch-threaded"

                ListShown ->
                    "ch ch-listed"
             )
                ++ Maybe.withDefault "" (Maybe.map (\_ -> " ch-surfaced") drawn.surface)
            )
        ]
        (drawn.list :: drawn.thread :: Maybe.withDefault [] (Maybe.map List.singleton drawn.surface))


counted : { a | added : Int, removed : Int } -> List (Html msg)
counted lines =
    List.intersperse (Html.text " ")
        ((if lines.added > 0 then
            [ Html.span [ class "ch-plus" ] [ Html.text ("+" ++ String.fromInt lines.added) ] ]

          else
            []
         )
            ++ (if lines.removed > 0 then
                    [ Html.span [ class "ch-minus" ] [ Html.text ("−" ++ String.fromInt lines.removed) ] ]

                else
                    []
               )
        )


placeWords : Workspace -> String
placeWords workspace =
    case workspace.checkout of
        MainFolder (Just branch) ->
            workspace.name ++ " · " ++ branch

        MainFolder Nothing ->
            workspace.name

        Worktree worktree ->
            workspace.name ++ " · " ++ worktree.branch

        Scratch ->
            "Without a workspace"


tone : Workspace -> String
tone workspace =
    let
        hue =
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

        slot =
            workspace.project
                |> String.dropLeft 1
                |> String.toInt
                |> Maybe.map (\number -> number - 1)
                |> Maybe.withDefault (String.foldl (\letter value -> 31 * value + Char.toCode letter) 0 workspace.name)
    in
    case workspace.checkout of
        Scratch ->
            "neutral"

        _ ->
            hue


waited : Protocol.WaitingItem -> Html msg
waited item =
    let
        ( name, title ) =
            case item.source of
                Protocol.FromSentry ->
                    ( "sentry", "Sentry" )

                Protocol.FromGithub ->
                    ( "github", "GitHub" )

                Protocol.FromLinear ->
                    ( "linear", "Linear" )

                Protocol.FromDatadog ->
                    ( "datadog", "Datadog" )

                Protocol.FromStripe ->
                    ( "stripe", "Stripe" )

                Protocol.FromGrafana ->
                    ( "grafana", "Grafana" )
    in
    Html.div [ class "ch-waited", attribute "data-waited" item.key ]
        [ Html.img [ class "ch-waited-mark", attribute "src" ("/icons/apps/" ++ name ++ ".svg"), attribute "alt" "" ] []
        , Html.div [ class "ch-waited-body" ]
            ([ Html.div [] [ Html.text (title ++ " · " ++ item.title) ]
             , Html.div [ class "ch-waited-meta" ] [ Html.text (String.join " · " (List.filter (not << String.isEmpty) [ item.meta, "from Waiting for you" ])) ]
             ]
                ++ (case item.detail of
                        [] ->
                            []

                        lines ->
                            [ Html.code [ class "ch-waited-code" ] [ Html.text (String.join "\n" (List.take 6 lines)) ] ]
                   )
                ++ (if String.isEmpty item.link then
                        []

                    else
                        [ Html.a [ class "ch-waited-link", attribute "href" item.link, attribute "target" "_blank", attribute "rel" "noopener" ] [ Html.text ("Open in " ++ title ++ " ↗") ] ]
                   )
            )
        ]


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


rowId : String -> String
rowId key =
    "ch-row-" ++ key


trashId : String -> String
trashId key =
    "ch-trash-" ++ key


headTrashId : String
headTrashId =
    "ch-trash"


keepId : String
keepId =
    "ch-keep"


newId : String
newId =
    "ch-new"


trash : String -> Removal msg -> Html msg
trash name removal =
    Html.button [ class "ch-trash", id name, attribute "type" "button", attribute "aria-label" removal.label, Html.Events.onClick removal.onAsk ] [ Ui.Os.glyph "trash-can" ]


confirm : Maybe String -> { question : String, detail : String, verb : String, onKeep : msg, onGo : Maybe String -> msg } -> Html msg
confirm next asked =
    Html.div
        [ class "ch-confirm"
        , attribute "role" "group"
        , attribute "aria-label" asked.question
        , Html.Events.custom "keydown"
            (Json.Decode.andThen
                (\key ->
                    case key of
                        "Escape" ->
                            Json.Decode.succeed { message = asked.onKeep, stopPropagation = True, preventDefault = True }

                        _ ->
                            Json.Decode.fail key
                )
                (Json.Decode.field "key" Json.Decode.string)
            )
        ]
        [ Html.span [ class "ch-confirm-text" ] [ Html.strong [] [ Html.text asked.question ], Html.small [] [ Html.text asked.detail ] ]
        , Html.span [ class "ch-confirm-acts" ]
            [ Html.button [ class "hs-press hs-press-medium", id keepId, attribute "type" "button", Html.Events.onClick asked.onKeep ] [ Html.text "Cancel" ]
            , Html.button [ class "hs-press hs-press-medium hs-press-destroying", attribute "type" "button", Html.Events.onClick (asked.onGo next) ] [ Html.text asked.verb ]
            ]
        ]


laid : List (Folder msg) -> List (Folder msg)
laid folders =
    let
        ( scratch, projects ) =
            List.partition (\found -> found.workspace.checkout == Scratch) folders
    in
    projects ++ scratch


order : List (Folder msg) -> String -> Maybe String
order folders key =
    let
        beside_ rows =
            case rows of
                one :: other :: rest ->
                    if one == key then
                        Just other

                    else if other == key then
                        Just (Maybe.withDefault one (List.head rest))

                    else
                        beside_ (other :: rest)

                _ ->
                    Nothing
    in
    beside_ (List.map .key (List.concatMap .rows (laid folders)))


list : { picked : Maybe String, folders : List (Folder msg), onNew : Maybe msg, listing : Listing msg } -> Html msg
list shown =
    let
        chat found row =
            let
                removal =
                    case shown.listing of
                        Directory ->
                            row.removal

                        Sidebar _ ->
                            Nothing

                mark =
                    case row.mark of
                        Brand brand ->
                            Html.img
                                [ class "ch-row-mark"
                                , attribute "src" ("/icons/models/" ++ brand.brand ++ ".svg")
                                , attribute "alt" brand.model
                                , attribute "width" "16"
                                , attribute "height" "16"
                                ]
                                []

                        Plain ->
                            Ui.Os.glyph "chat"

                ( standing, said ) =
                    case row.standing of
                        NeedsYou ->
                            ( "needs you", Ui.Os.word Ui.Os.Asking "Needs you" )

                        Working ->
                            ( "working", Ui.Os.word Ui.Os.Busy "Working" )

                        Failed ->
                            ( "failed", Ui.Os.word Ui.Os.Bad "Failed" )

                        Idle ->
                            ( ""
                            , Html.text
                                (case row.place of
                                    Unfiled ->
                                        "Not in a project yet"

                                    Placed workspace ->
                                        placeWords workspace

                                    Away ->
                                        found.workspace.name
                                )
                            )
                picked =
                    if Just row.key == shown.picked then
                        [ class "ch-row ch-on", attribute "aria-current" "page" ]

                    else
                        [ class "ch-row" ]
            in
            Html.li []
              (Maybe.withDefault
                (Html.button
                    (picked
                        ++ [ attribute "type" "button"
                           , id (rowId row.key)
                           , attribute "data-chat" row.key
                           , attribute "data-standing" standing
                           , Html.Events.onClick row.onPick
                           ]
                    )
                    ([ mark
                     , Html.span [ class "ch-row-text" ]
                        [ Html.strong [ class "ch-row-title" ] [ Html.text row.title ]
                        , Html.span [ class "ch-row-word" ] [ said ]
                        ]
                     ]
                        ++ (case row.viewers of
                                [] ->
                                    []

                                viewers ->
                                    [ Html.span [ class "ch-row-people", attribute "aria-label" (String.join ", " (List.map .name viewers) ++ " looking") ] (List.map (Ui.Os.person Ui.Os.Face20) viewers) ]
                           )
                        ++ [ Ui.Os.glyph "chevron--right" ]
                    )
                    :: Maybe.withDefault [] (Maybe.map (\each -> [ trash (trashId row.key) each ]) removal)
                )
                (Maybe.map (\asked -> [ confirm (order shown.folders row.key) asked ]) (Maybe.andThen .asked removal))
              )

        group found =
            let
                ( glyph, name ) =
                    case found.workspace.checkout of
                        Scratch ->
                            ( "chat", "Without a workspace" )

                        _ ->
                            ( "folder", found.workspace.name )
            in
            Html.section [ class "ch-group", attribute "data-project" found.workspace.project, attribute "data-workspace-tone" (tone found.workspace) ]
                (Html.div [ class "ch-group-head" ]
                    ([ Ui.Os.glyph glyph, Html.h2 [] [ Html.strong [] [ Html.text name ] ] ]
                        ++ Maybe.withDefault []
                            (Maybe.map
                                (\onNew ->
                                    [ Html.button
                                        [ class "ch-group-new"
                                        , attribute "type" "button"
                                        , attribute "data-chat-new-in" found.workspace.project
                                        , attribute "aria-label" ("New chat in " ++ found.workspace.name)
                                        , Html.Events.onClick onNew
                                        ]
                                        [ Html.span [ attribute "aria-hidden" "true" ] [ Html.text "+" ], Html.text " New chat" ]
                                    ]
                                )
                                found.onNew
                            )
                    )
                    :: (case found.rows of
                            [] ->
                                []

                            _ ->
                                [ Html.Keyed.node "ul" [] (List.map (\row -> ( row.key, chat found row )) found.rows) ]
                       )
                )
    in
    Html.Keyed.node "nav" [ class "ch-list", attribute "aria-label" "All chats" ]
        (( "", Html.header [ class "ch-list-head" ]
            ((case shown.listing of
                Directory ->
                    Html.h1 [ class "ch-large" ] [ Html.text "All chats" ]

                Sidebar onBack ->
                    Html.button [ class "ch-back ch-list-back", attribute "type" "button", Html.Events.onClick onBack ]
                        [ Ui.Os.glyph "chat", Html.text "All chats", Ui.Os.glyph "chevron--right" ]
             )
                :: Maybe.withDefault []
                    (Maybe.map
                        (\onNew ->
                            [ Html.button [ class "ch-new", id newId, attribute "type" "button", attribute "data-chat-new" "", Html.Events.onClick onNew ]
                                [ Html.span [ attribute "aria-hidden" "true" ] [ Html.text "+" ], Html.text " New chat" ]
                            ]
                        )
                        shown.onNew
                    )
            ) )
            :: List.map (\found -> ( "in " ++ found.workspace.project, group found )) (laid shown.folders)
        )


reminder : { a | text : String, go : Ui.Os.Action msg, others : List (Ui.Os.Action msg) } -> Html msg
reminder shown =
    let
        press classes action =
            Html.button [ class classes, attribute "type" "button", Html.Events.onClick action.onPress ] [ Html.text action.label ]
    in
    Html.div [ class "ch-reminder" ]
        [ Html.p [] [ Html.text shown.text ]
        , Html.div [ class "ch-reminder-acts" ] (press "ch-reminder-go" shown.go :: List.map (press "ch-reminder-other") shown.others)
        ]


beside : Beside msg -> Html msg
beside shown =
    Html.section [ class "ch-beside", attribute "aria-label" shown.title ]
        [ Html.div [ class "ch-beside-head" ]
            [ Html.strong [] [ Html.text ("◆ " ++ shown.title) ]
            , Html.span [] [ Html.text shown.about ]
            , Html.button [ class "ch-beside-close", attribute "type" "button", attribute "aria-label" ("Close " ++ shown.title), Html.Events.onClick shown.close ] [ Html.text "✕" ]
            ]
        , Html.div [ class "ch-beside-body" ] [ shown.body ]
        ]


cover : { widget : String, title : String, body : Html msg, skip : msg } -> Html msg
cover shown =
    Html.div [ class "ch-cover", attribute "role" "dialog", attribute "aria-modal" "true", attribute "aria-label" shown.title, attribute "data-cover" shown.widget ]
        [ Html.p [ class "ch-cover-head" ] [ Html.text (String.toUpper shown.title ++ " · your widget · covers the screen when you allowed it") ]
        , Html.div [ class "ch-cover-body" ] [ shown.body ]
        , Html.button [ class "ch-cover-skip", attribute "type" "button", Html.Events.on "animationend" (Json.Decode.succeed shown.skip) ]
            [ Html.text "Skip this once (hold)", Html.span [ class "ch-cover-hold", attribute "aria-hidden" "true" ] [] ]
        ]


liveWidget : { title : String, body : Html msg, pin : Maybe (Pin msg) } -> Html msg
liveWidget shown =
    let
        pressed label msg =
            Html.button [ class "hs-ghost", attribute "type" "button", Html.Events.onClick msg ] [ Ui.Os.glyph "pin", Html.text label ]
    in
    Ui.Answer.widget
        { title = shown.title
        , actions =
            Maybe.withDefault []
                (Maybe.map
                    (\pin ->
                        case pin of
                            OnHome unpin ->
                                [ pressed "On Home" unpin ]

                            OffHome add ->
                                [ pressed "Add to Home" add ]
                    )
                    shown.pin
                )
        , body = shown.body
        }


thread : { key : String, title : String, viewing : List Ui.Os.Person, typing : List Ui.Os.Person, agents : List Ui.Os.Face, room : Maybe (Room msg), share : Maybe msg, adder : Maybe (Ui.Os.Adder msg), onBack : Maybe msg, onToggle : Maybe msg, panel : Panel, removal : Maybe { removal : Removal msg, next : Maybe String }, workspace : Place, turns : List (Turn msg), composer : Html msg, onChanges : Maybe msg } -> Html msg
thread shown =
    let
        adding =
            Maybe.withDefault [] (Maybe.map (\each -> [ Ui.Os.adder Ui.Os.Face20 each ]) shown.adder)

        together =
            not (List.isEmpty shown.viewing)
                || List.any
                    (\turn ->
                        case turn of
                            You { from } ->
                                case from of
                                    Theirs _ ->
                                        True

                                    Yours _ ->
                                        False

                            Pointed { from } ->
                                case from of
                                    Theirs _ ->
                                        True

                                    Yours _ ->
                                        False

                            _ ->
                                False
                    )
                    shown.turns

        mine turn =
            case turn of
                You { from } ->
                    case from of
                        Yours _ ->
                            True

                        Theirs _ ->
                            False

                _ ->
                    False

        agent =
            Maybe.withDefault (Ui.Os.Unmarked { name = "Agent", colour = Ui.Os.Gray }) (List.head shown.agents)

        agentWho =
            Html.p [ class "ch-who", attribute "data-ink" (inkOf (Ui.Os.whose agent).colour), attribute "data-who" (Ui.Os.whose agent).name ] [ Ui.Os.drawFace Ui.Os.Face20 agent, Html.text (Ui.Os.whose agent).name ]

        spoken piece =
            case piece of
                Steps.Folded _ ->
                    Agent

                Steps.UnderWay { recent } ->
                    if List.isEmpty recent then
                        Aside

                    else
                        Agent

                Steps.Alone ( _, turn ) ->
                    case turn of
                        You _ ->
                            Person

                        Answer _ ->
                            Agent

                        Acted _ ->
                            Agent

                        Activity _ ->
                            Agent

                        Edited _ ->
                            Agent

                        Read _ ->
                            Agent

                        Reads _ _ ->
                            Agent

                        Replied _ ->
                            Agent

                        Changed _ ->
                            Agent

                        Made _ ->
                            Agent

                        Filed _ ->
                            Agent

                        By speaker _ ->
                            Spoken (String.join "\u{0000}" [ (Ui.Os.whose speaker.face).name, Maybe.withDefault "" (Maybe.map .name speaker.lane), Maybe.withDefault "" speaker.answering ])

                        _ ->
                            Aside

        speakerWho speaker =
            Html.p [ class "ch-who", attribute "data-ink" (inkOf (Ui.Os.whose speaker.face).colour), attribute "data-who" (Ui.Os.whose speaker.face).name ]
                ([ Ui.Os.drawFace Ui.Os.Face20 speaker.face
                 , Html.text (Ui.Os.whose speaker.face).name
                 ]
                    ++ Maybe.withDefault [] (Maybe.map (\lane -> [ Html.span [ class "ch-who-lane", attribute "data-ink" (inkOf lane.colour) ] [ Html.text ("· " ++ lane.name ++ "’s lane") ] ]) speaker.lane)
                    ++ Maybe.withDefault [] (Maybe.map (\whom -> [ Html.span [ class "ch-who-to" ] [ Html.text ("· answering " ++ whom) ] ]) speaker.answering)
                )

        labelled pieces =
            List.foldl
                (\piece ( before, drawnSoFar ) ->
                    let
                        now =
                            spoken piece

                        drawnPiece =
                            case piece of
                                Steps.Alone turn ->
                                    drawn turn

                                Steps.UnderWay { earlier, recent, now } ->
                                    Html.div [ class "ch-now" ]
                                        ((case earlier of
                                            [] ->
                                                []

                                            ( at, _ ) :: _ ->
                                                [ Html.node "details"
                                                    [ class "ch-steps", attribute "data-turn" ("steps-" ++ String.fromInt at) ]
                                                    [ Html.node "summary"
                                                        []
                                                        [ Html.text
                                                            (String.fromInt (List.length earlier)
                                                                ++ (if List.length earlier == 1 then
                                                                        " earlier step"

                                                                    else
                                                                        " earlier steps"
                                                                   )
                                                            )
                                                        ]
                                                    , Html.div [] (List.map drawn earlier)
                                                    ]
                                                ]
                                         )
                                            ++ List.map drawn recent
                                            ++ [ drawn now ]
                                        )

                                Steps.Folded folded ->
                                    Html.node "details"
                                        [ class "ch-steps", attribute "data-turn" ("steps-" ++ String.fromInt (Tuple.first folded.first)) ]
                                        [ Html.node "summary" [] [ Html.text folded.summary ]
                                        , Html.div [] (List.map drawn (folded.first :: folded.rest))
                                        ]
                    in
                    ( now
                    , drawnSoFar
                        ++ (case ( together, now, before ) of
                                ( _, Spoken key, Spoken previous ) ->
                                    if key == previous then
                                        [ drawnPiece ]

                                    else
                                        (case piece of
                                            Steps.Alone ( _, By speaker _ ) ->
                                                [ speakerWho speaker ]

                                            _ ->
                                                []
                                        )
                                            ++ [ drawnPiece ]

                                ( _, Spoken _, _ ) ->
                                    (case piece of
                                        Steps.Alone ( _, By speaker _ ) ->
                                            [ speakerWho speaker ]

                                        _ ->
                                            []
                                    )
                                        ++ [ drawnPiece ]

                                ( True, Agent, Person ) ->
                                    [ agentWho, drawnPiece ]

                                ( True, Agent, Aside ) ->
                                    [ agentWho, drawnPiece ]

                                _ ->
                                    [ drawnPiece ]
                           )
                    )
                )
                ( Aside, [] )
                pieces
                |> Tuple.second

        viewingWords first rest =
            case rest of
                [] ->
                    first.name ++ " is viewing"

                [ second ] ->
                    first.name ++ " and " ++ second.name ++ " are viewing"

                more ->
                    first.name ++ " and " ++ String.fromInt (List.length more) ++ " others are viewing"

        presenceWords =
            case ( shown.typing, shown.viewing ) of
                ( first :: rest, _ ) ->
                    typingWords first rest

                ( [], first :: rest ) ->
                    viewingWords first rest

                ( [], [] ) ->
                    ""

        button kind choice =
            Html.button [ class kind, attribute "type" "button", Html.Events.onClick choice.onPress ] [ Html.text choice.label ]

        icon kind =
            let
                ( tone, name ) =
                    case kind of
                        Steps.ReadFile ->
                            ( "read", "document" )

                        Steps.WebRead ->
                            ( "read", "document" )

                        Steps.Searched ->
                            ( "read", "search" )

                        Steps.Looked ->
                            ( "read", "search" )

                        Steps.WebSearched ->
                            ( "read", "search" )

                        Steps.Listed ->
                            ( "read", "folder" )

                        Steps.Browsed ->
                            ( "read", "view" )

                        Steps.Ran ->
                            ( "ran", "terminal" )

                        Steps.Used ->
                            ( "ran", "plug" )

                        Steps.ToolFailed ->
                            ( "ran", "plug" )

                        Steps.Failed ->
                            ( "ran", "terminal" )

                        Steps.Cloned ->
                            ( "edit", "branch" )

                        Steps.MadeWorktree ->
                            ( "edit", "branch" )

                        Steps.SwitchedModel ->
                            ( "plain", "bot" )

                        Steps.Edited ->
                            ( "edit", "edit" )

                        Steps.Opened ->
                            ( "plain", "folder" )

                        Steps.Moved ->
                            ( "plain", "arrow--right" )

            in
            Html.span [ class "ch-act-icon", attribute "data-step" tone ] [ Ui.Os.glyph name ]

        verb kind =
            Html.span [ class "ch-act-verb" ] [ Html.text (Steps.phrase kind).verb ]

        row action =
            [ icon action.kind
            , Html.span [ class "ch-act-what" ]
                (case action.said of
                    Just words ->
                        [ Html.text words ]

                    Nothing ->
                        [ verb action.kind, Html.text (" " ++ action.target) ]
                )
            , case action.trouble of
                Fine ->
                    Html.text ""

                Went words ->
                    Html.span [ class "ch-act-bad" ] [ Html.text words ]

                Cut words ->
                    Html.span [ class "ch-act-cut" ] [ Html.text words ]
            , Html.span [ class "ch-act-out" ] [ Html.text action.result ]
            ]

        looking shown_ =
            case shown_ of
                Ui.Editor.Looked ->
                    "true"

                Ui.Editor.Unlooked ->
                    "false"

        drawn ( at, turn ) =
            let
                placed =
                    attribute "data-turn" (String.fromInt at)
            in
            case turn of
                You said ->
                    let
                        ( pictures, files ) =
                            List.partition (\attached -> String.startsWith "image/" attached.media) said.attached

                        ( voice, someone, label ) =
                            case said.from of
                                Yours you ->
                                    ( "yours", you, [ Html.text "You" ] )

                                Theirs them ->
                                    ( "theirs", them, [ Ui.Os.person Ui.Os.Face20 them, Html.text them.name ] )

                        who =
                            if together then
                                [ Html.p [ class "ch-who", attribute "data-ink" (inkOf someone.colour), attribute "data-who" someone.name ] label ]

                            else
                                []
                    in
                    Html.div
                        (class "ch-you-wrap"
                            :: placed
                            :: (if together then
                                    [ attribute "data-voice" voice, attribute "data-ink" (inkOf someone.colour) ]

                                else
                                    []
                               )
                        )
                        (who
                            ++ (if List.isEmpty pictures then
                            []

                          else
                            [ Html.div [ class "ch-pics" ] (List.map (picture "ch-pic") pictures) ]
                         )
                            ++ List.map (\file -> Html.span [ class "ch-file" ] [ Ui.Os.glyph "document", Html.text file.name ]) (List.filter (\file -> file.item == Nothing) files)
                            ++ (case ( String.isEmpty said.text, List.filterMap .item files ) of
                                    ( True, [] ) ->
                                        []

                                    ( _, [] ) ->
                                        [ Html.p [ class "ch-you" ] [ Html.text said.text ] ]

                                    ( _, items ) ->
                                        [ Html.div [ class "ch-you" ] (Html.text said.text :: List.map waited items) ]
                               )
                        )

                Pointed pointed ->
                    let
                        ( voice, someone, label ) =
                            case pointed.from of
                                Yours you ->
                                    ( "yours", you, [ Html.text "You" ] )

                                Theirs them ->
                                    ( "theirs", them, [ Ui.Os.person Ui.Os.Face20 them, Html.text them.name ] )
                    in
                    Html.div
                        (class "ch-you-wrap"
                            :: placed
                            :: (if together then
                                    [ attribute "data-voice" voice, attribute "data-ink" (inkOf someone.colour) ]

                                else
                                    []
                               )
                        )
                        ((if together then
                            [ Html.p [ class "ch-who", attribute "data-ink" (inkOf someone.colour), attribute "data-who" someone.name ] label ]

                          else
                            []
                         )
                            ++ [ pointed.card ]
                        )

                Acted action ->
                    let
                        inside =
                            Maybe.withDefault "" (Maybe.map (\_ -> "$ " ++ action.target ++ "\n") action.said) ++ action.output
                    in
                    if String.isEmpty inside then
                        Html.p [ class "ch-act ch-step", placed ] (row action)

                    else
                        Html.node "details" [ class "ch-act", placed ]
                            [ Html.node "summary" [ class "ch-step" ] (row action)
                            , Html.pre [] [ Html.text inside ]
                            ]

                Activity steps ->
                    Html.node "details"
                        [ class "ch-activity", placed ]
                        [ Html.node "summary" [] [ Html.text "Work activity" ]
                        , Html.ol [] (List.map (\step -> Html.li [] [ Html.text step ]) steps)
                        ]

                Doing first rest ->
                    Ui.Running.view first rest

                Replied { body } ->
                    Html.div [ class "ch-agent", placed ] [ body ]

                Stopped ->
                    Html.p [ class "ch-act ch-step", placed ] [ Html.span [ class "ch-act-icon" ] [ Ui.Os.glyph "stop--filled" ], Html.span [ class "ch-act-what" ] [ Html.text "Stopped" ] ]

                Broke text ->
                    Html.p [ class "ch-broke", placed, attribute "data-steps" "broke" ] [ Ui.Os.word Ui.Os.Bad text ]

                Answer body ->
                    Html.div [ class "ch-agent", placed ] [ body ]

                Asked question ->
                    Html.div [ class "ch-agent", placed ] [ Html.p [ class "cds--type-body-01" ] (asked question) ]

                Decision decision ->
                    Html.section [ class "ch-decision", placed, attribute "aria-label" "Decision", attribute "data-decision" decision.id ]
                        [ Html.p [ class "ch-decision-label" ] [ Html.text "Needs you" ]
                        , Html.p [ class "ch-decision-question" ] (asked { question = decision.question, command = decision.command })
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
                        [ Html.strong [] [ Html.text found.project ]
                        , Html.ol []
                            (List.map
                                (\choice ->
                                    Html.li []
                                        [ button "hs-ghost" { label = "Open " ++ choice.label, onPress = choice.open }
                                        , Html.code [] [ Html.text choice.path ]
                                        ]
                                )
                                (found.first :: found.rest)
                            )
                        ]

                Edited files ->
                    Html.div [ class "ch-edits", placed ]
                        (List.map
                            (\file ->
                                let
                                    edited =
                                        Html.button
                                            [ class "ch-act ch-step ch-open"
                                            , attribute "type" "button"
                                            , attribute "data-file" file.path
                                            , attribute "data-opens" "diff"
                                            , attribute "aria-current" (looking file.looking)
                                            , Html.Events.onClick file.open
                                            ]
                                            ([ icon Steps.Edited
                                             , Html.span [ class "ch-act-what" ] [ Html.span [ class "ch-act-verb" ] [ Html.text file.verb ], Html.text (" " ++ file.path) ]
                                             , Html.span [] (counted file)
                                             ]
                                                ++ Maybe.withDefault [] (Maybe.andThen (\with -> Maybe.map (\via -> [ Html.span [ class "ch-via" ] [ Html.text "opens in ", Html.span [] [ Html.text via ] ] ]) with.via) file.with)
                                            )
                                in
                                Maybe.withDefault edited
                                    (Maybe.map
                                        (\with ->
                                            Html.div [ class "ch-edit" ]
                                                (edited
                                                    :: Html.button
                                                        [ class "ch-more"
                                                        , attribute "type" "button"
                                                        , attribute "aria-label" ("Open " ++ file.path ++ " with")
                                                        , attribute "aria-haspopup" "menu"
                                                        , attribute "aria-expanded"
                                                            (case with.openers of
                                                                OpenersShown ->
                                                                    "true"

                                                                OpenersShut ->
                                                                    "false"
                                                            )
                                                        , Html.Events.onClick with.toggle
                                                        ]
                                                        [ Html.text "▾" ]
                                                    :: (case with.openers of
                                                            OpenersShut ->
                                                                []

                                                            OpenersShown ->
                                                                [ Html.div [ class "ch-with", attribute "role" "menu", attribute "aria-label" ("Open " ++ file.path ++ "'s change with") ]
                                                                    (Html.p [ class "ch-with-head" ] [ Html.text ("Open " ++ file.path ++ "'s change with") ]
                                                                        :: List.map
                                                                            (\choice ->
                                                                                Html.button [ class "ch-with-row", attribute "type" "button", attribute "role" "menuitem", Html.Events.onClick choice.open ]
                                                                                    [ Html.text choice.title, Html.span [ class "ch-with-mark" ] [ Html.text choice.mark ], Html.span [ class "ch-with-note" ] [ Html.text choice.note ] ]
                                                                            )
                                                                            with.choices
                                                                        ++ (case with.always of
                                                                                [] ->
                                                                                    []

                                                                                kept ->
                                                                                    Html.hr [] []
                                                                                        :: List.map (\choice -> Html.button [ class "ch-with-row", attribute "type" "button", attribute "role" "menuitem", Html.Events.onClick choice.set ] [ Html.text choice.label ]) kept
                                                                           )
                                                                    )
                                                                ]
                                                       )
                                                )
                                        )
                                        file.with
                                    )
                            )
                            files
                        )

                Reads first rest ->
                    let
                        files =
                            first :: rest

                        named =
                            List.map (\read -> Maybe.withDefault read.path (List.head (List.reverse (String.split "/" read.path)))) files

                        told =
                            if List.length files <= 3 then
                                String.join ", " named

                            else
                                String.join ", " (List.take 2 named) ++ " and " ++ String.fromInt (List.length files - 2) ++ " more"
                    in
                    Html.node "details"
                        [ class "ch-steps ch-act", placed ]
                        [ Html.node "summary" [ class "ch-step" ] [ icon Steps.ReadFile, Html.span [ class "ch-act-what" ] [ verb Steps.ReadFile, Html.text (" " ++ told) ] ]
                        , Html.div [] (List.map (\read -> drawn ( at, Read read )) files)
                        ]

                Read read ->
                    Html.button
                        [ class "ch-act ch-step ch-open"
                        , placed
                        , attribute "type" "button"
                        , attribute "data-file" read.path
                        , attribute "data-opens" "file"
                        , attribute "aria-current" (looking read.looking)
                        , Html.Events.onClick read.open
                        ]
                        [ icon Steps.ReadFile
                        , Html.span [ class "ch-act-what" ] [ verb Steps.ReadFile, Html.text (" " ++ read.path) ]
                        , Html.span [ class "ch-open-go" ] [ Ui.Os.glyph "code", Html.text "Open" ]
                        ]

                Changed changed ->
                    Html.button [ class "ch-changed", placed, attribute "type" "button", attribute "aria-keyshortcuts" "Meta+Shift+G", Html.Events.onClick changed.open ]
                        [ Html.span []
                            (Html.text
                                ("Changed "
                                    ++ String.fromInt changed.files
                                    ++ (if changed.files == 1 then
                                            " file · "

                                        else
                                            " files · "
                                       )
                                )
                                :: counted changed
                            )
                        , Html.span [ class "ch-keys" ] [ Html.text "⌘⇧G" ]
                        ]

                Pull pull ->
                    Html.section [ class "ch-pull", placed, attribute "aria-label" ("Pull request #" ++ String.fromInt pull.number) ]
                        [ Html.h3 [] [ Html.text (pull.title ++ " "), Html.span [] [ Html.text ("#" ++ String.fromInt pull.number) ] ]
                        , Html.p []
                            (Html.span [] [ Html.text pull.by ]
                                :: Maybe.withDefault []
                                    (Maybe.map
                                        (\changed ->
                                            [ Html.span []
                                                (Html.text
                                                    (String.fromInt changed.files
                                                        ++ (if changed.files == 1 then
                                                                " file "

                                                            else
                                                                " files "
                                                           )
                                                    )
                                                    :: counted changed
                                                )
                                            ]
                                        )
                                        pull.changed
                                    )
                                ++ Maybe.withDefault [] (Maybe.map (\checks -> [ Html.span [] [ Html.text checks ] ]) pull.checks)
                            )
                        , Html.p [] [ Html.text "Opened in a folder of its own. Your branch is untouched." ]
                        ]

                Reviewed reviewed ->
                    Html.button [ class "ch-changed", placed, attribute "type" "button", attribute "data-review" "open", attribute "aria-keyshortcuts" "Meta+Shift+G", Html.Events.onClick reviewed.open ]
                        [ Html.span [] [ Html.text reviewed.said ], Html.span [ class "ch-keys" ] [ Html.text "⌘⇧G" ] ]

                Made made ->
                    Html.div [ class "ch-made", placed, attribute "data-made" made.widget ]
                        ([ Html.span [ class "ch-made-face" ] [ Html.span [ class "ch-made-kind" ] [ Html.text "Widget" ], Html.span [ class "ch-made-name" ] [ Html.text made.name ] ]
                         , Html.span [ class "ch-made-text" ] [ Html.text (made.name ++ " is ready.") ]
                         , button "hs-ghost" { label = "Open", onPress = made.open }
                         ]
                            ++ Maybe.withDefault []
                                (Maybe.map
                                    (\pin ->
                                        [ case pin of
                                            OnHome unpin ->
                                                button "hs-secondary ch-pin" { label = "On home", onPress = unpin }

                                            OffHome add ->
                                                button "hs-secondary ch-pin" { label = "Pin to home", onPress = add }
                                        ]
                                    )
                                    made.pin
                                )
                        )

                WidgetPreview preview ->
                    Html.div [ class "ch-widget-result", placed ]
                        [ Html.section [ class "ch-widget-live", attribute "aria-label" (preview.title ++ " preview") ]
                            [ Html.header [ class "ch-widget-header" ]
                                [ Html.span [] [ Html.strong [] [ Html.text preview.title ], Html.text " · Preview" ] ]
                            , preview.body
                            ]
                        , Html.div [ class "ch-decision-actions", attribute "role" "group", attribute "aria-label" "Preview feedback" ]
                            [ button "hs-primary" { label = "Keep this version", onPress = preview.keep }
                            , button "hs-secondary" { label = "Request changes", onPress = preview.revise }
                            ]
                        ]

                WidgetRunning made ->
                    Html.div [ class "ch-widget-result", placed, attribute "data-native-widget" made.widget ]
                        (Html.div [ class "ch-widget-status" ]
                            (Html.span [ attribute "role" "status" ] [ Html.text (made.title ++ " is running.") ]
                                :: Maybe.withDefault [] (Maybe.map (\undo -> [ button "hs-ghost" { label = "Undo", onPress = undo } ]) made.undo)
                            )
                            :: Maybe.withDefault []
                                (Maybe.map
                                    (\body ->
                                        [ liveWidget { title = made.title, body = body, pin = made.pin } ]
                                    )
                                    made.body
                                )
                        )

                WidgetUndone text ->
                    Html.div [ class "ch-widget-status", placed, attribute "role" "status" ] [ Html.text text ]

                Trust trust ->
                    let
                        listed words =
                            case List.reverse words of
                                last :: (_ :: _ as earlier) ->
                                    List.intersperse [ Html.text ", " ] (List.reverse earlier) ++ [ [ Html.text " and " ], last ]

                                _ ->
                                    words

                        commands =
                            case trust.runs of
                                Commands named ->
                                    List.concat (listed (List.map (\command -> [ Html.code [] [ Html.text command ] ]) named))

                                Programs named ->
                                    List.concat (listed (List.map (\program -> [ Html.text program ]) named))
                    in
                    Html.section [ class "ch-trust", placed, attribute "aria-label" ("Run code from " ++ trust.project) ]
                        [ Html.h3 [] [ Html.text ("Let TeaIDE run code from " ++ trust.project ++ "?") ]
                        , Html.p []
                            (Html.text "To go on, the agent wants to run "
                                :: commands
                                ++ [ Html.text " in "
                                   , Html.code [] [ Html.text trust.folder ]
                                   , Html.text " on this computer. TeaIDE has not run anything from this project before."
                                   ]
                            )
                        , Html.p [ class "ch-trust-small" ] [ Html.text "Reading and editing files does not need this. Without it the agent explains and edits, but runs nothing. Allowed projects are listed in Settings › Projects." ]
                        , Html.div [ class "ch-decision-actions" ]
                            [ Html.button [ class "hs-primary", attribute "type" "button", id "ch-trust-allow", Html.Events.onClick trust.allow ] [ Html.text ("Allow running code in " ++ trust.project) ]
                            , button "hs-secondary" { label = "Not now", onPress = trust.later }
                            ]
                        ]

                Capability asked ->
                    case asked.capability of
                        Protocol.CapabilityReading reading ->
                            drawn
                                ( at
                                , Decision
                                    { id = ""
                                    , question = asked.why
                                    , command = asked.command
                                    , choices =
                                        [ { label =
                                                case reading.reading of
                                                    Protocol.ReadingRuns ->
                                                        "Run it"

                                                    Protocol.ReadingOpens ->
                                                        "Allow it"
                                          , onPress = asked.answer Protocol.CapabilityOnce
                                          }
                                        , { label = "Not now", onPress = asked.answer Protocol.CapabilityNotNow }
                                        ]
                                    }
                                )

                        Protocol.CapabilityServer _ ->
                            Html.section [ class "ch-decision", placed, attribute "aria-label" "Decision", attribute "data-capability" "server" ]
                                (List.concat
                                    [ [ Html.p [ class "ch-decision-label" ] [ Html.text "Needs you" ]
                                      , Html.p [ class "ch-decision-question" ] [ Html.text asked.why ]
                                      ]
                                    , List.map (\given -> Html.code [ class "ch-blocked-code" ] [ Html.text given ]) (Maybe.withDefault [] (Maybe.map List.singleton asked.command))
                                    , [ Html.div [ class "ch-decision-actions" ]
                                            [ button "hs-primary" { label = "Allow once", onPress = asked.answer Protocol.CapabilityOnce }
                                            , button "hs-secondary" { label = "Always allow in " ++ asked.place, onPress = asked.answer Protocol.CapabilityAlways }
                                            , button "hs-secondary" { label = "Not now", onPress = asked.answer Protocol.CapabilityNotNow }
                                            ]
                                      ]
                                    ]
                                )

                        Protocol.CapabilityGithub github ->
                            let
                                ( what, always ) =
                                    case github.use of
                                        Protocol.GithubReads ->
                                            ( "It only reads. It runs outside the project sandbox, signed in as you."
                                            , [ button "hs-secondary" { label = "Always allow reading GitHub", onPress = asked.answer Protocol.CapabilityAlways } ]
                                            )

                                        Protocol.GithubMayChange ->
                                            ( "It can change something on GitHub, so I ask every time.", [] )
                            in
                            Html.section [ class "ch-github", placed, attribute "aria-label" "Needs you: run a command", attribute "data-capability" "github" ]
                                (List.concat
                                    [ [ Html.p [ class "ch-github-label" ] [ Html.text "Needs you" ]
                                      , Html.p [ class "ch-github-question" ] [ Html.text asked.why ]
                                      ]
                                    , Maybe.withDefault [] (Maybe.map (\line -> [ Html.code [ class "ch-github-line" ] [ Html.text line ] ]) asked.command)
                                    , [ Html.p [ class "ch-github-what" ] [ Html.text what ]
                                      , Html.div [ class "ch-github-actions", attribute "role" "group", attribute "aria-label" asked.why ]
                                            (button "hs-primary" { label = "Run it", onPress = asked.answer Protocol.CapabilityOnce }
                                                :: always
                                                ++ [ button "hs-ghost" { label = "Not now", onPress = asked.answer Protocol.CapabilityNotNow } ]
                                            )
                                      ]
                                    ]
                                )

                        Protocol.CapabilityCalls calls ->
                            drawn ( at, Filed { text = "Paused: used its " ++ String.fromInt calls.used ++ " calls. Continue?", keep = Just { label = "Continue", onPress = asked.answer Protocol.CapabilityOnce } } )

                        Protocol.CapabilityProjects projects ->
                            Html.section [ class "ch-trust", placed, attribute "aria-label" "Find projects in a folder" ]
                                [ Html.h3 [] [ Html.text "Let TeaIDE find projects in this folder?" ]
                                , Html.p [] [ Html.text "TeaIDE can look for and open projects under ", Html.code [] [ Html.text projects.folder ], Html.text " for this session." ]
                                , Html.div [ class "ch-decision-actions" ]
                                    [ button "hs-primary" { label = "Allow search", onPress = asked.answer Protocol.CapabilityOnce }
                                    , button "hs-secondary" { label = "Not now", onPress = asked.answer Protocol.CapabilityNotNow }
                                    ]
                                ]

                        Protocol.CapabilityWeb ->
                            Html.section [ class "ch-trust", placed, attribute "aria-label" "Search the web" ]
                                [ Html.h3 [] [ Html.text "Let the agent search the web?" ]
                                , Html.p []
                                    [ Html.text "To answer, the agent wants to search the web for "
                                    , Html.code [] [ Html.text asked.why ]
                                    , Html.text " and read the pages it finds. This chat cannot reach the web yet."
                                    ]
                                , Html.p [ class "ch-trust-small" ] [ Html.text "The search service sees the query, and the pages see a visit from this computer. Without it the agent answers from what it already knows and says it did not check. Places where the web is always allowed are listed in Settings › Projects." ]
                                , Html.div [ class "ch-decision-actions" ]
                                    [ Html.button [ class "hs-primary", attribute "type" "button", id "ch-capability-once", Html.Events.onClick (asked.answer Protocol.CapabilityOnce) ] [ Html.text "Allow once" ]
                                    , button "hs-secondary" { label = "Always allow in " ++ asked.place, onPress = asked.answer Protocol.CapabilityAlways }
                                    , button "hs-secondary" { label = "Not now", onPress = asked.answer Protocol.CapabilityNotNow }
                                    ]
                                ]

                        Protocol.CapabilityBrowser browser ->
                            Html.section [ class "ch-decision", placed, attribute "aria-label" "Decision", attribute "data-capability" "browser" ]
                                [ Html.p [ class "ch-decision-label" ] [ Html.text "▲ Needs you" ]
                                , Html.p [ class "ch-decision-question" ] [ Html.text (asked.agent ++ " wants the browser for this goal, signed in as you on " ++ browser.origin) ]
                                , Html.ul [ class "ch-decision-list" ]
                                    [ Html.li [] [ Html.text "It opens pages and clicks in TeaIDE's browser. You see every step here and can take the page at any time." ]
                                    , Html.li []
                                        [ Html.text
                                            (browser.origin
                                                ++ (if String.startsWith "/" browser.origin then
                                                        " is a file on this computer. "

                                                    else if String.startsWith "127.0.0.1" browser.origin || String.startsWith "localhost" browser.origin then
                                                        " is your dev server on this machine. "

                                                    else
                                                        " is a site on the web. "
                                                   )
                                                ++ asked.agent
                                                ++ " will use your sign-in there. It never sees the password or cookies."
                                            )
                                        ]
                                    , Html.li [] [ Html.text "It cannot change your project's files. A page on another site asks you first." ]
                                    ]
                                , Html.div [ class "ch-decision-actions" ]
                                    [ Html.button [ class "hs-primary", attribute "type" "button", id "ch-capability-once", Html.Events.onClick (asked.answer Protocol.CapabilityOnce) ] [ Html.text "Allow for this goal" ]
                                    , button "hs-secondary" { label = "Deny", onPress = asked.answer Protocol.CapabilityNotNow }
                                    ]
                                ]

                Blocked blocked ->
                    Html.section [ class "ch-blocked", placed, attribute "role" "alert", attribute "aria-label" blocked.title ]
                        (Html.p [ class "ch-blocked-title" ] [ Html.text blocked.title ]
                            :: Html.p [ class "ch-blocked-body" ] [ Html.text blocked.body ]
                            :: List.map (\snippet -> Html.code [ class "ch-blocked-code" ] [ Html.text snippet ]) blocked.snippets
                            ++ Maybe.withDefault [] (Maybe.map (\way -> [ Html.div [ class "ch-decision-actions" ] [ button "hs-primary" way ] ]) blocked.way)
                        )

                Failure failed ->
                    Html.section [ class "ch-blocked", placed, attribute "role" "alert", attribute "aria-label" failed.said, attribute "data-failed" "" ]
                        [ Html.p [ class "ch-blocked-title" ] [ Html.text failed.said ]
                        , Html.node "details"
                            [ class "ch-steps" ]
                            [ Html.node "summary" [] [ Html.text "Details" ]
                            , Html.code [ class "ch-blocked-code" ] [ Html.text failed.report ]
                            ]
                        ]

                Filed filed ->
                    Html.div [ class "ch-agent", placed, attribute "data-filed" "" ]
                        (Html.p [] [ Html.text filed.text ]
                            :: Maybe.withDefault [] (Maybe.map (\keep -> [ Html.div [ class "ch-decision-actions" ] [ button "hs-secondary" keep ] ]) filed.keep)
                        )

                Invitation text ->
                    Html.p [ class "ch-agent ch-empty" ] [ Html.text text ]

                Offer offer ->
                    Html.div [ class "ch-decision-actions", placed, attribute "data-offer" "" ] [ button "hs-primary" offer ]

                Appeared appeared ->
                    Html.section [ class "ch-appeared", placed, attribute "data-appeared" appeared.widget, attribute "aria-label" appeared.title ]
                        [ Html.p [ class "ch-appeared-head" ] [ Html.text ("◉ " ++ appeared.title ++ " · your widget · appears in chats") ]
                        , appeared.body
                        ]

                By _ inner ->
                    drawn ( at, inner )

                Line line ->
                    Html.div [ class "ch-line", placed ]
                        (Html.p [ class "ch-act" ]
                            ([ Html.span [ class "ch-act-verb" ] [ Html.text line.verb ]
                             , Html.text (" " ++ line.target)
                             ]
                                ++ Maybe.withDefault []
                                    (Maybe.map
                                        (\lines -> Html.text " " :: counted lines)
                                        line.counts
                                    )
                                ++ (if String.isEmpty line.by then
                                        []

                                    else
                                        [ Html.span [ class "ch-act-by" ] [ Html.text (" · " ++ line.by) ] ]
                                   )
                                ++ (case line.git of
                                        Just (GitHidden show) ->
                                            [ Html.button [ class "ch-act-git", attribute "type" "button", attribute "aria-expanded" "false", Html.Events.onClick show ] [ Html.text "Show in git" ] ]

                                        Just (GitShown shownGit) ->
                                            [ Html.button [ class "ch-act-git", attribute "type" "button", attribute "aria-expanded" "true", Html.Events.onClick shownGit.hide ] [ Html.text "Hide git" ] ]

                                        Nothing ->
                                            []
                                   )
                            )
                            :: (case line.git of
                                    Just (GitShown shownGit) ->
                                        [ Html.div [ class "ch-git", attribute "aria-label" "What your git holds" ]
                                            (List.map
                                                (\printed ->
                                                    if String.startsWith "$ " printed then
                                                        Html.code [ class "ch-git-command" ] [ Html.text printed ]

                                                    else
                                                        Html.code [] [ Html.text printed ]
                                                )
                                                shownGit.lines
                                            )
                                        ]

                                    _ ->
                                        []
                               )
                        )

                Plan tasks ->
                    Html.section [ class "ch-plan", placed, attribute "aria-label" "Plan" ]
                        [ Html.p [ class "ch-plan-head" ]
                            [ Html.strong [] [ Html.text "Plan" ]
                            , Html.span [] [ Html.text "written by the agents, editable by anyone here · a task is split, or given as 2 attempts" ]
                            ]
                        , Html.ol []
                            (List.map
                                (\task ->
                                    Html.li [ attribute "data-task" task.title ]
                                        [ Html.p []
                                            [ Html.span [] [ Html.text task.title ]
                                            , Html.small []
                                                (Maybe.withDefault [] (Maybe.map (\holder -> [ Html.span [ attribute "data-ink" (inkOf holder.colour) ] [ Html.text holder.name ], Html.text " · " ]) task.holder)
                                                    ++ [ Html.text task.detail ]
                                                )
                                            ]
                                        , Html.span [ class "ch-plan-actions" ] (List.map (button "hs-ghost") task.presses)
                                        ]
                                )
                                tasks
                            )
                        ]

                Asks asks ->
                    let
                        access =
                            Maybe.withDefault
                                { rows = List.map (\detail -> { label = Nothing, detail = detail }) asks.rights, excluded = [] }
                                asks.access

                        excluded =
                            case List.reverse access.excluded of
                                [] ->
                                    []

                                [ one ] ->
                                    [ Html.p [] [ Html.text ("No access to " ++ one ++ ".") ] ]

                                last :: rest ->
                                    [ Html.p [] [ Html.text ("No access to " ++ String.join ", " (List.reverse rest) ++ " or " ++ last ++ ".") ] ]
                    in
                    Html.section [ class "ch-asks", placed, attribute "aria-label" asks.title ]
                        ([ Html.h3 [] [ Html.text asks.title ] ]
                            ++ (case access.rows of
                                    [] ->
                                        []

                                    rows ->
                                        [ Html.h4 [] [ Html.text "Requested access" ]
                                        , Html.ul []
                                            (List.map
                                                (\row ->
                                                    Maybe.withDefault
                                                        (case String.split " — " row.detail of
                                                            said :: aside :: _ ->
                                                                Html.li []
                                                                    [ Html.text said
                                                                    , Html.small [] [ Html.text (String.toUpper (String.left 1 aside) ++ String.dropLeft 1 aside) ]
                                                                    ]

                                                            _ ->
                                                                Html.li [] [ Html.text row.detail ]
                                                        )
                                                        (Maybe.map
                                                            (\label -> Html.li [ attribute "data-labelled" "" ] [ Html.strong [] [ Html.text label ], Html.span [] [ Html.text row.detail ] ])
                                                            row.label
                                                        )
                                                )
                                                rows
                                            )
                                        ]
                               )
                            ++ excluded
                            ++ [ Html.div [ class "ch-decision-actions" ]
                                    [ button "hs-secondary" { label = "Not now", onPress = asks.later }
                                    , button "hs-primary" { label = "Allow access", onPress = asks.allow }
                                    ]
                               ]
                        )

    in
    Html.main_
        (class "ch-main"
            :: attribute "aria-label" shown.title
            :: Maybe.withDefault []
                (Maybe.map
                    (\changes ->
                        [ Html.Events.preventDefaultOn "keydown"
                            (Json.Decode.map4
                                (\key meta control shift ->
                                    case ( String.toLower key, meta || control, shift ) of
                                        ( "g", True, True ) ->
                                            Just changes

                                        _ ->
                                            Nothing
                                )
                                (Json.Decode.field "key" Json.Decode.string)
                                (Json.Decode.field "metaKey" Json.Decode.bool)
                                (Json.Decode.field "ctrlKey" Json.Decode.bool)
                                (Json.Decode.field "shiftKey" Json.Decode.bool)
                                |> Json.Decode.andThen (Maybe.withDefault (Json.Decode.fail "not ⌘⇧G") << Maybe.map (\found -> Json.Decode.succeed ( found, True )))
                            )
                        ]
                    )
                    shown.onChanges
                )
        )
        [ Html.div [ class "ch-head" ]
            ([ Html.div [ class "ch-head-lead" ]
                (Maybe.withDefault [] (Maybe.map (\onBack -> [ Html.button [ class "ch-back ch-thread-back", attribute "type" "button", attribute "aria-label" "All chats", Html.Events.onClick onBack ] [ Ui.Os.glyph "chevron--left", Html.span [ class "ch-back-word" ] [ Html.text "All chats" ] ] ]) shown.onBack))
            , Html.div [ class "ch-title" ]
                [ Html.h1 [] [ Html.text shown.title ]
                , Html.p
                    (class "ch-workspace"
                        :: (case shown.workspace of
                                Placed workspace ->
                                    [ attribute "data-workspace-tone" (tone workspace) ]

                                Unfiled ->
                                    [ attribute "data-workspace-tone" "neutral" ]

                                Away ->
                                    []
                           )
                    )
                    (let
                        ( glyph, words ) =
                            case shown.workspace of
                                Placed workspace ->
                                    let
                                        named =
                                            Maybe.withDefault (placeWords workspace) (Maybe.map (\_ -> workspace.name) shown.room)
                                    in
                                    case workspace.checkout of
                                        MainFolder _ ->
                                            ( [ Ui.Os.glyph "folder" ], named )

                                        Worktree _ ->
                                            ( [ Ui.Os.glyph "branch" ], named )

                                        Scratch ->
                                            ( [ Ui.Os.glyph "chat" ], placeWords workspace )

                                Unfiled ->
                                    ( [ Ui.Os.glyph "chat" ], "Not in a project yet" )

                                Away ->
                                    ( [], "" )
                     in
                     glyph
                        ++ [ Html.span [ class "ch-place" ]
                                (Html.text words
                                    :: (case shown.room of
                                Just room ->
                                    [ Html.text
                                        (" · "
                                            ++ room.branch
                                            ++ (case room.working of
                                                    0 ->
                                                        ""

                                                    1 ->
                                                        " · 1 agent working"

                                                    many ->
                                                        " · " ++ String.fromInt many ++ " agents working"
                                               )
                                        )
                                    , Html.span [ class "ch-room-head" ] [ Html.text (" · head " ++ String.left 7 room.head) ]
                                    , Html.span [ class "ch-sync" ]
                                        [ Html.text
                                            (case room.behind of
                                                0 ->
                                                    " · in sync"

                                                1 ->
                                                    " · 1 lane behind"

                                                many ->
                                                    " · " ++ String.fromInt many ++ " lanes behind"
                                            )
                                        ]
                                    ]

                                Nothing ->
                                    if together then
                                        [ Html.span [ class "ch-sync" ] [ Html.text " · in sync" ] ]

                                    else
                                        []
                                       )
                                )
                           ]
                    )
                ]
             , Html.div [ class "ch-head-trail" ]
                ((case ( shown.viewing, shown.room ) of
                        ( [], Nothing ) ->
                            []

                        ( first :: rest, Nothing ) ->
                            [ Html.p [ class "ch-here", attribute "data-viewing" "" ]
                                [ Html.span [ class "hs-people" ] (List.map (Ui.Os.person Ui.Os.Face20) (first :: rest) ++ List.map (\someone -> Html.span [ class "ch-here-agent" ] [ Ui.Os.drawFace Ui.Os.Face20 someone ]) shown.agents ++ adding)
                                , Html.span [ class "ch-here-words" ] [ Html.text (viewingWords first rest) ]
                                ]
                            ]

                        ( viewers, Just room ) ->
                            [ Html.div [ class "ch-here", attribute "data-viewing" "" ]
                                (Html.span [ class "hs-people" ]
                                    (List.map (Ui.Os.person Ui.Os.Face20) viewers
                                        ++ List.map
                                            (\lane ->
                                                Html.button
                                                    [ class "ch-lane"
                                                    , attribute "type" "button"
                                                    , attribute "data-ink" (inkOf lane.lane.colour)
                                                    , attribute "data-agent" (Ui.Os.whose lane.agent).name
                                                    , attribute "aria-label" ((Ui.Os.whose lane.agent).name ++ " (" ++ lane.lane.name ++ ")")
                                                    , Html.Events.onClick lane.open
                                                    ]
                                                    [ Ui.Os.drawFace Ui.Os.Face20 lane.agent ]
                                            )
                                            room.lanes
                                        ++ adding
                                    )
                                    :: (case viewers of
                                            first :: rest ->
                                                [ Html.span [ class "ch-here-words" ] [ Html.text (viewingWords first rest) ] ]

                                            [] ->
                                                []
                                       )
                                )
                            ]
                   )
                ++ Maybe.withDefault [] (Maybe.map (\share -> [ Html.button [ class "ch-share", attribute "type" "button", attribute "aria-label" "Share", attribute "data-share" "", Html.Events.onClick share ] [ Ui.Os.glyph "share" ] ]) shown.share)
                ++ Maybe.withDefault [] (Maybe.map (\each -> [ trash headTrashId each.removal ]) shown.removal)
                ++ Maybe.withDefault []
                    (Maybe.map
                        (\onToggle ->
                            [ Html.button
                       [ class "ch-back ch-panel-toggle"
                       , attribute "type" "button"
                       , attribute "aria-expanded"
                           (case shown.panel of
                               PanelOpen ->
                                   "true"

                               PanelClosed ->
                                   "false"
                           )
                       , Html.Events.onClick onToggle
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
                        )
                        shown.onToggle
                    )
                )
             ]
            )
        , Maybe.withDefault (Html.text "") (Maybe.andThen (\each -> Maybe.map (confirm each.next) each.removal.asked) shown.removal)
        , case ( together, shown.room ) of
            ( _, Just room ) ->
                Html.p [ class "ch-presence", attribute "data-presence" "" ]
                    [ Html.span [ class "ch-presence-words" ] [ Html.text presenceWords ]
                    , Html.span [ class "ch-presence-agent" ]
                        (List.map
                            (\lane ->
                                Html.button
                                    [ class "ch-lane"
                                    , attribute "type" "button"
                                    , attribute "data-ink" (inkOf lane.lane.colour)
                                    , attribute "aria-label" ((Ui.Os.whose lane.agent).name ++ " (" ++ lane.lane.name ++ ")")
                                    , Html.Events.onClick lane.open
                                    ]
                                    [ Ui.Os.drawFace Ui.Os.Face20 lane.agent ]
                            )
                            room.lanes
                            ++ [ Html.text (String.join ", " (List.map (\lane -> (Ui.Os.whose lane.agent).name) room.lanes)) ]
                        )
                    ]

            ( True, Nothing ) ->
                Html.p [ class "ch-presence", attribute "data-presence" "" ]
                    [ Html.span [ class "ch-presence-words" ] [ Html.text presenceWords ]
                    , Html.span [ class "ch-presence-agent" ] [ Ui.Os.drawFace Ui.Os.Face20 agent, Html.text (Ui.Os.whose agent).name ]
                    ]

            ( False, Nothing ) ->
                Html.text ""
        , Html.node "x-end"
            [ class "ch-scroll", property "key" (Json.Encode.string (shown.key ++ "#" ++ String.fromInt (List.length (List.filter mine shown.turns)))) ]
            [ Html.div [ class "ch-thread" ]
                (labelled
                    (Steps.fold
                        (\( _, turn ) ->
                            case turn of
                                Acted action ->
                                    Steps.Step { rows = 1, kinds = [ action.kind ] }

                                Edited files ->
                                    Steps.Step { rows = List.length files, kinds = List.map (\_ -> Steps.Edited) files }

                                Read _ ->
                                    Steps.Step { rows = 1, kinds = [ Steps.ReadFile ] }

                                Reads _ rest ->
                                    Steps.Step { rows = 1, kinds = Steps.ReadFile :: List.map (\_ -> Steps.ReadFile) rest }

                                You _ ->
                                    Steps.Asks

                                Replied { worked } ->
                                    Steps.Answers worked

                                Doing _ _ ->
                                    Steps.Now

                                _ ->
                                    Steps.Words
                        )
                        (List.foldr
                            (\( at, turn ) after ->
                                case ( turn, after ) of
                                    ( Read read, ( _, Read next ) :: rest ) ->
                                        ( at, Reads read [ next ] ) :: rest

                                    ( Read read, ( _, Reads next more ) :: rest ) ->
                                        ( at, Reads read (next :: more) ) :: rest

                                    _ ->
                                        ( at, turn ) :: after
                            )
                            []
                            (List.indexedMap Tuple.pair shown.turns)
                        )
                    )
                )
            ]
        , shown.composer
        ]


{-| Who a piece of the thread is from: a person, the agent, or neither (a card, a question, a live line).
-}
type Speaking
    = Person
    | Agent
    | Aside
    | Spoken String


inkOf : Ui.Os.Colour -> String
inkOf colour =
    case colour of
        Ui.Os.Purple ->
            "purple"

        Ui.Os.Teal ->
            "teal"

        Ui.Os.Cyan ->
            "cyan"

        Ui.Os.Magenta ->
            "magenta"

        Ui.Os.Green ->
            "green"

        Ui.Os.Blue ->
            "blue"

        Ui.Os.Red ->
            "red"

        Ui.Os.Gray ->
            "gray"


typingWords : Ui.Os.Person -> List Ui.Os.Person -> String
typingWords first rest =
    case rest of
        [] ->
            first.name ++ " is typing…"

        [ second ] ->
            first.name ++ " and " ++ second.name ++ " are typing…"

        more ->
            first.name ++ " and " ++ String.fromInt (List.length more) ++ " others are typing…"


composer :
    { draft : String
    , attached : List Attached
    , model : Html msg
    , picker : Html msg
    , hint : Maybe String
    , onInput : String -> msg
    , onSend : msg
    , onAttach : { name : String, media : String, data : String } -> msg
    , onRemove : Int -> msg
    , delivery : Delivery msg
    , runs : Place
    , change : Maybe (Change msg)
    , refusal : Maybe String
    , dictation : { microphone : Microphone, on : Dictated -> msg }
    , writer : Writer
    , typing : List Ui.Os.Person
    , calling : Maybe (Calling msg)
    , to : Maybe (To msg)
    }
    -> Html msg
composer field =
    let
        callees =
            Maybe.map (\calling -> ( calling, Tuple.first calling.callees :: Tuple.second calling.callees )) field.calling

        addressees =
            Maybe.map (\to -> ( to, Tuple.first to.rows :: Tuple.second to.rows )) field.to

        chosenRow =
            Maybe.andThen (\( to, rows ) -> List.head (List.drop (modBy (List.length rows) to.chosen) rows)) addressees

        leading leader =
            case leader of
                AgentLed face ->
                    Ui.Os.drawFace Ui.Os.Face20 face

                AllLed ->
                    Html.span [ class "ch-to-all", attribute "aria-hidden" "true" ] [ Ui.Os.glyph "group" ]

        chip =
            Maybe.map2
                (\( to, rows ) row ->
                    let
                        count =
                            List.length rows

                        picking at =
                            Maybe.withDefault (Json.Decode.fail "No row") (Maybe.map (\picked -> Json.Decode.succeed ( picked.onPick, True )) (List.head (List.drop (modBy count at) rows)))
                    in
                    Html.button
                        ([ class "ch-to"
                         , attribute "type" "button"
                         , attribute "aria-haspopup" "listbox"
                         , attribute "aria-controls" "ch-to-list"
                         , attribute "aria-expanded"
                            (case to.listed of
                                ToShut ->
                                    "false"

                                ToOpen _ ->
                                    "true"
                            )
                         , attribute "aria-label" ("Who answers: " ++ row.name)
                         , attribute "data-to" row.name
                         , Html.Events.onClick
                            (case to.listed of
                                ToShut ->
                                    to.onPoint to.chosen

                                ToOpen _ ->
                                    to.onShut
                            )
                         , Html.Events.preventDefaultOn "keydown"
                            (Json.Decode.andThen
                                (\pressed ->
                                    case ( pressed, to.listed ) of
                                        ( "ArrowDown", ToShut ) ->
                                            Json.Decode.succeed ( to.onPoint to.chosen, True )

                                        ( "ArrowUp", ToShut ) ->
                                            Json.Decode.succeed ( to.onPoint to.chosen, True )

                                        ( "ArrowDown", ToOpen _ ) ->
                                            Json.Decode.succeed ( to.onStep 1, True )

                                        ( "ArrowUp", ToOpen _ ) ->
                                            Json.Decode.succeed ( to.onStep -1, True )

                                        ( "Home", ToOpen _ ) ->
                                            Json.Decode.succeed ( to.onPoint 0, True )

                                        ( "End", ToOpen _ ) ->
                                            Json.Decode.succeed ( to.onPoint (count - 1), True )

                                        ( "Enter", ToOpen at ) ->
                                            picking at

                                        ( " ", ToOpen at ) ->
                                            picking at

                                        ( "Escape", ToOpen _ ) ->
                                            Json.Decode.succeed ( to.onShut, True )

                                        ( "Tab", ToOpen _ ) ->
                                            Json.Decode.succeed ( to.onShut, False )

                                        _ ->
                                            Json.Decode.fail "Not a list key"
                                )
                                (Json.Decode.field "key" Json.Decode.string)
                            )
                         ]
                            ++ (case to.listed of
                                    ToShut ->
                                        []

                                    ToOpen at ->
                                        [ attribute "aria-activedescendant" ("ch-to-" ++ String.fromInt (modBy count at)) ]
                               )
                        )
                        [ leading row.leader, Html.span [ class "ch-to-name" ] [ Html.text row.name ], Ui.Os.glyph "chevron--down" ]
                )
                addressees
                chosenRow

        toList =
            Maybe.andThen
                (\( to, rows ) ->
                    case to.listed of
                        ToShut ->
                            Nothing

                        ToOpen at ->
                            Just
                                (Html.div [ class "ch-mention ch-to-list", id "ch-to-list", attribute "role" "listbox", attribute "aria-label" "Who answers" ]
                                    (List.indexedMap
                                        (\index row ->
                                            Html.button
                                                [ id ("ch-to-" ++ String.fromInt index)
                                                , attribute "type" "button"
                                                , attribute "role" "option"
                                                , attribute "tabindex" "-1"
                                                , attribute "aria-selected"
                                                    (if index == modBy (List.length rows) at then
                                                        "true"

                                                     else
                                                        "false"
                                                    )
                                                , attribute "data-addressee" row.name
                                                , Html.Events.preventDefaultOn "mousedown" (Json.Decode.succeed ( row.onPick, True ))
                                                , Html.Events.onClick row.onPick
                                                ]
                                                [ leading row.leader
                                                , Html.span [ class "ch-mention-text" ] [ Html.span [] [ Html.text row.name ], Html.small [] [ Html.text row.detail ] ]
                                                ]
                                        )
                                        rows
                                    )
                                )
                )
                addressees

        queued messages =
            if List.isEmpty messages then
                []

            else
                [ Html.section [ class "ch-queued", attribute "aria-label" "Message queue" ]
                    [ Html.div [ class "ch-queued-head" ]
                        [ Html.strong [] [ Html.text ("Queued · " ++ String.fromInt (List.length messages)) ]
                        , Html.span [ class "ch-queued-note" ] [ Html.text "Anyone here can reorder, send now or remove" ]
                        ]
                    , Html.ol []
                        (List.indexedMap
                            (\at message ->
                                let
                                    ( name, someone ) =
                                        case message.from of
                                            Yours you ->
                                                ( "You", you )

                                            Theirs them ->
                                                ( them.name, them )
                                in
                                Html.li [ attribute "data-ink" (inkOf someone.colour), attribute "data-queued-by" name ]
                                    [ Html.strong [ class "ch-queued-by" ] [ Html.text name ]
                                    , Html.span [ class "ch-queued-text" ] [ Html.text message.text ]
                                    , Html.span [ class "ch-queued-actions" ]
                                        ((if at == 0 then
                                            []

                                          else
                                            [ Html.button [ class "ch-queued-icon", attribute "type" "button", attribute "aria-label" "Move up", Html.Events.onClick message.raise ] [ Ui.Os.glyph "arrow--up" ] ]
                                         )
                                            ++ [ Html.button [ class "ch-send-now", attribute "type" "button", Html.Events.onClick message.send ] [ Html.text "Send now" ]
                                               , Html.button [ class "ch-queued-icon", attribute "type" "button", attribute "aria-label" "Remove", Html.Events.onClick message.remove ] [ Ui.Os.glyph "close" ]
                                               ]
                                        )
                                    ]
                            )
                            messages
                        )
                    ]
                ]

        typingLine =
            case field.typing of
                [] ->
                    []

                first :: rest ->
                    [ Html.p [ class "ch-typing", attribute "data-typing" "" ]
                        [ Html.span [ class "hs-people" ] (List.map (Ui.Os.person Ui.Os.Face20) (first :: rest))
                        , Html.text (typingWords first rest)
                        ]
                    ]

        messages =
            case field.delivery of
                Ordinary ->
                    []

                WaitingQueue waiting ->
                    queued waiting

                DuringWork working ->
                    queued working.queued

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

        stopping =
            case field.dictation.microphone of
                MicrophoneStarting ->
                    Just (field.dictation.on DictationStopped)

                MicrophoneHearing ->
                    Just (field.dictation.on DictationStopped)

                MicrophoneOpening ->
                    Just (field.dictation.on DictationStopped)

                MicrophoneRecording ->
                    Just (field.dictation.on DictationStopped)

                _ ->
                    Nothing

        microphone =
            let
                detail decoder =
                    Json.Decode.map field.dictation.on (Json.Decode.field "detail" decoder)

                text name =
                    Json.Decode.field name Json.Decode.string

                told =
                    [ ( "dictation-pressed"
                      , detail
                            (Json.Decode.map3 (\ear before after -> DictationPressed ear { before = before, after = after })
                                (Json.Decode.map
                                    (\ear ->
                                        case ear of
                                            "speech" ->
                                                BrowserSpeech

                                            "record" ->
                                                BrowserRecorder

                                            _ ->
                                                BrowserDeaf
                                    )
                                    (text "ear")
                                )
                                (text "before")
                                (text "after")
                            )
                      )
                    , ( "dictation-heard", detail (Json.Decode.map2 (\final interim -> DictationHeard { final = final, interim = interim }) (text "final") (text "interim")) )
                    , ( "dictation-started", detail (Json.Decode.map DictationStarted (text "take")) )
                    , ( "dictation-chunk", detail (Json.Decode.map3 (\take number pcm -> DictationChunk { take = take, number = number, pcm = pcm }) (text "take") (Json.Decode.field "number" Json.Decode.int) (text "pcm")) )
                    , ( "dictation-finished", detail (Json.Decode.map2 (\take chunks -> DictationFinished { take = take, chunks = chunks }) (text "take") (Json.Decode.field "chunks" Json.Decode.int)) )
                    , ( "dictation-unserved", Json.Decode.succeed (field.dictation.on DictationUnserved) )
                    , ( "dictation-failed", detail (Json.Decode.map DictationFaulted (text "report")) )
                    , ( "dictation-ended", Json.Decode.succeed (field.dictation.on DictationEnded) )
                    ]

                live =
                    [ attribute "aria-label" "Stop dictation", attribute "aria-pressed" "true", attribute "data-recording" "" ]

                ( listen, button ) =
                    case field.dictation.microphone of
                        MicrophoneHearing ->
                            ( [ attribute "data-listen" "speech" ], live )

                        MicrophoneOpening ->
                            ( [ attribute "data-listen" "record" ], live )

                        MicrophoneRecording ->
                            ( [ attribute "data-listen" "record" ], live )

                        MicrophoneStarting ->
                            ( [], live )

                        MicrophoneWriting ->
                            ( [], [ attribute "aria-label" "Writing down what you said", Html.Attributes.disabled True ] )

                        _ ->
                            ( [], [ attribute "aria-label" "Dictate", attribute "aria-pressed" "false" ] )
            in
            Html.node "x-chat-dictation"
                (listen ++ List.map (\( name, decoder ) -> Html.Events.on name decoder) told)
                [ Html.button ([ class "ch-tool", attribute "type" "button", attribute "data-dictate" "" ] ++ button)
                    [ Ui.Os.glyph (Maybe.withDefault "microphone" (Maybe.map (\_ -> "stop--filled") stopping)) ]
                ]

        heard =
            let
                line role words =
                    [ Html.p [ class "ch-runs", attribute "role" role ] [ words ] ]
            in
            case field.dictation.microphone of
                MicrophoneStarting ->
                    line "status" (Ui.Os.word Ui.Os.Quiet "Starting dictation…")

                MicrophoneHearing ->
                    line "status" (Ui.Os.word Ui.Os.Quiet "Listening · press the microphone, Enter or Esc to stop")

                MicrophoneOpening ->
                    line "status" (Ui.Os.word Ui.Os.Quiet "Starting dictation…")

                MicrophoneRecording ->
                    line "status" (Ui.Os.word Ui.Os.Quiet "Listening · press the microphone, Enter or Esc to stop")

                MicrophoneWriting ->
                    line "status" (Ui.Os.word Ui.Os.Quiet "Writing down what you said…")

                MicrophoneUnable reason ->
                    line "alert" (Ui.Os.word Ui.Os.Bad reason)

                MicrophoneOff ->
                    []

        attaching =
            Json.Decode.at [ "detail" ]
                (Json.Decode.map3 (\name media data -> field.onAttach { name = name, media = media, data = data })
                    (Json.Decode.field "name" Json.Decode.string)
                    (Json.Decode.field "media" Json.Decode.string)
                    (Json.Decode.field "data" Json.Decode.string)
                )

        typed ( ( key, form ), words ) =
            [ Html.label [ class ("hs-sr ch-" ++ form), attribute "for" key ] [ Html.text "Message" ]
            , Html.textarea
                [ id key
                 , class ("ch-say ch-" ++ form)
                 , attribute "placeholder" words
                 , attribute "rows" "1"
                 , attribute "autocomplete" "off"
                 , attribute "autocorrect" "off"
                 , attribute "spellcheck" "false"
                 , attribute "writingsuggestions" "false"
                 , property "value" (Json.Encode.string field.draft)
                 , attribute "aria-activedescendant" (Maybe.withDefault "" (Maybe.map (\( calling, listed ) -> "ch-mention-" ++ String.fromInt (modBy (List.length listed) calling.pointed)) callees))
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
                                let
                                    pointedAt ( calling, listed ) =
                                        Maybe.withDefault (Json.Decode.fail "No callee") (Maybe.map (\callee -> Json.Decode.succeed ( callee.onPick, True )) (List.head (List.drop (modBy (List.length listed) calling.pointed) listed)))
                                in
                                case ( pressed, stopping, callees ) of
                                    ( "Enter", Just stop, _ ) ->
                                        Json.Decode.succeed ( stop, True )

                                    ( "Escape", Just stop, _ ) ->
                                        Json.Decode.succeed ( stop, True )

                                    ( "ArrowDown", Nothing, Just ( calling, _ ) ) ->
                                        Json.Decode.succeed ( calling.onStep 1, True )

                                    ( "ArrowUp", Nothing, Just ( calling, _ ) ) ->
                                        Json.Decode.succeed ( calling.onStep -1, True )

                                    ( "Enter", Nothing, Just found ) ->
                                        pointedAt found

                                    ( "Tab", Nothing, Just found ) ->
                                        pointedAt found

                                    ( "Escape", Nothing, Just ( calling, _ ) ) ->
                                        Json.Decode.succeed ( calling.onShut, True )

                                    ( "Enter", Nothing, Nothing ) ->
                                        Json.Decode.succeed ( field.onSend, True )

                                    _ ->
                                        Json.Decode.fail "Not a send key"
                            )
                    )
                 ]
                []
            ]

        placeholder =
            Maybe.withDefault standing field.hint

        standing =
            case ( Maybe.map (\row -> String.join " · " (List.take 1 (String.split " · " row.name))) chosenRow, field.writer, field.runs ) of
                ( Just name, Visiting _, _ ) ->
                    "Message " ++ name ++ "…"

                ( Just name, Owning, _ ) ->
                    "Message " ++ name ++ "…"

                ( _, Visiting _, _ ) ->
                    "Message the agents…"

                ( _, Reading _, _ ) ->
                    ""

                ( _, Owning, Unfiled ) ->
                    "Ask anything, or say what to work on…"

                ( _, Owning, Away ) ->
                    "Ask anything…"

                ( _, Owning, Placed { checkout, name } ) ->
                    case checkout of
                        Scratch ->
                            "Ask anything…"

                        _ ->
                            "Message " ++ name ++ "…"

        sending =
            case field.delivery of
                DuringWork { stop } ->
                    Maybe.map
                        (\halt ->
                            Html.button [ class "ch-send", attribute "type" "button", attribute "aria-label" "Stop", attribute "data-stop" "", Html.Events.onClick halt ] [ Ui.Os.glyph "stop--filled--alt" ]
                        )
                        stop

                _ ->
                    Nothing

        menu change =
            case change of
                MenuClosed open ->
                    [ Html.button [ class "ch-change", attribute "type" "button", attribute "aria-haspopup" "menu", attribute "aria-expanded" "false", Html.Events.onClick open ] [ Html.text "Change" ] ]

                MenuOpen opened ->
                    let
                        row kind pick title detail =
                            Html.button
                                ([ class kind, attribute "type" "button", Html.Events.onClick pick ] ++ title)
                                detail
                    in
                    [ Html.button [ class "ch-change", attribute "type" "button", attribute "aria-haspopup" "menu", attribute "aria-expanded" "true", Html.Events.onClick opened.close ] [ Html.text "Change" ]
                    , Html.div
                        [ class "ch-menu"
                        , attribute "role" "menu"
                        , attribute "aria-label" "Where this chat runs"
                        , Html.Events.on "keydown"
                            (Json.Decode.andThen
                                (\key ->
                                    if key == "Escape" then
                                        Json.Decode.succeed opened.close

                                    else
                                        Json.Decode.fail "Not Escape"
                                )
                                (Json.Decode.field "key" Json.Decode.string)
                            )
                        ]
                        (List.map
                            (\pick ->
                                row
                                    (case pick.chosen of
                                        RunsHere ->
                                            "ch-menu-row ch-on"

                                        RunsElsewhere ->
                                            "ch-menu-row"
                                    )
                                    pick.onPick
                                    [ attribute "role" "menuitemradio"
                                    , attribute "aria-checked"
                                        (case pick.chosen of
                                            RunsHere ->
                                                "true"

                                            RunsElsewhere ->
                                                "false"
                                        )
                                    ]
                                    [ Html.strong [] [ Html.text pick.title ], Html.small [] [ Html.text pick.detail ] ]
                            )
                            opened.picks
                            ++ Maybe.withDefault []
                                (Maybe.map
                                    (\worktree ->
                                        [ Html.hr [] []
                                        , row "ch-menu-row" worktree.onPick [ attribute "role" "menuitem" ] [ Html.strong [] [ Html.text "New worktree for this chat…" ], Html.small [] [ Html.text worktree.detail ] ]
                                        ]
                                    )
                                    opened.worktree
                                )
                        )
                    ]
    in
    case field.writer of
        Reading words ->
            Html.div [ class "ch-composer" ] [ Html.p [ class "ch-runs ch-guest", attribute "data-guest-note" "" ] [ Html.text words ] ]

        _ ->
            Html.Keyed.node "div"
                [ class "ch-composer" ]
                (List.indexedMap (\at line -> ( "typing" ++ String.fromInt at, line )) typingLine
            ++ List.indexedMap (\at message -> ( "queue" ++ String.fromInt at, message )) messages
            ++ Maybe.withDefault []
                (Maybe.map
                    (\calling ->
                        [ ( "calling"
                          , Html.div [ class "ch-mention", id "ch-mention", attribute "role" "listbox", attribute "aria-label" "Call someone" ]
                                (List.indexedMap
                                    (\at callee ->
                                        Html.button
                                            [ id ("ch-mention-" ++ String.fromInt at)
                                            , attribute "type" "button"
                                            , attribute "role" "option"
                                            , attribute "tabindex" "-1"
                                            , attribute "aria-selected"
                                                (if at == modBy (List.length (Tuple.second calling.callees) + 1) calling.pointed then
                                                    "true"

                                                 else
                                                    "false"
                                                )
                                            , attribute "data-callee" callee.name
                                            , Html.Events.preventDefaultOn "mousedown" (Json.Decode.succeed ( callee.onPick, True ))
                                            , Html.Events.onClick callee.onPick
                                            ]
                                            [ Ui.Os.drawFace Ui.Os.Face20 callee.face
                                            , Html.span [ class "ch-mention-text" ] [ Html.span [] [ Html.text callee.name ], Html.small [] [ Html.text callee.detail ] ]
                                            ]
                                    )
                                    (Tuple.first calling.callees :: Tuple.second calling.callees)
                                )
                          )
                        ]
                    )
                    field.calling
                )
            ++ Maybe.withDefault [] (Maybe.map (\list -> [ ( "to", list ) ]) toList)
            ++ [ ( "box"
                 , Html.Keyed.node "x-chat-attach"
                    [ class
                        (case field.writer of
                            Owning ->
                                "ch-box"

                            _ ->
                                "ch-box ch-box-plain"
                        )
                    , Html.Events.on "chat-attached" attaching
                    ]
                    (List.indexedMap (\at thumb -> ( "thumb" ++ String.fromInt at, thumb )) thumbs
                        ++ (case ( field.writer, chip ) of
                                ( Visiting _, Just drawn ) ->
                                    [ ( "to", drawn ) ]

                                _ ->
                                    []
                           )
                        ++ List.indexedMap (\at typing -> ( "say" ++ String.fromInt at, typing )) (List.concatMap typed [ ( ( "ch-say", "wide" ), placeholder ), ( ( "ch-say-phone", "narrow" ), placeholder ) ])
                        ++ [ ( "tools"
                             , Html.div [ class "ch-tools" ]
                                ((case field.writer of
                                    Owning ->
                                        Maybe.withDefault [] (Maybe.map List.singleton chip)
                                            ++ [ Html.button [ class "ch-tool", attribute "type" "button", attribute "data-attach" "", attribute "aria-label" "Attach files or images" ] [ Ui.Os.glyph "attachment" ]
                                            , Html.input [ attribute "type" "file", attribute "multiple" "", attribute "hidden" "", attribute "data-attach-files" "" ] []
                                            , microphone
                                            , Html.span [ class "ch-tools-gap" ] []
                                            , Html.div [ class "ch-model" ] [ field.model, field.picker ]
                                            ]

                                    Visiting _ ->
                                        []

                                    Reading _ ->
                                        []
                                 )
                                    ++ [ Maybe.withDefault
                                        (Html.button
                                            [ class "ch-send"
                                            , attribute "type" "button"
                                            , attribute "aria-label" "Send"
                                            , Html.Attributes.disabled (String.isEmpty (String.trim field.draft))
                                            , Html.Events.onClick field.onSend
                                            ]
                                            [ Ui.Os.glyph "send" ]
                                        )
                                        sending
                                     ]
                                )
                             )
                           ]
                    )
                 )
               ]
            ++ List.indexedMap (\at line -> ( "heard" ++ String.fromInt at, line )) heard
            ++ Maybe.withDefault [] (Maybe.map (\report -> [ ( "refusal", Html.p [ class "ch-runs", attribute "role" "alert" ] [ Ui.Os.word Ui.Os.Bad report ] ) ]) field.refusal)
            ++ (case field.writer of
                    Visiting words ->
                        [ ( "guest", Html.p [ class "ch-runs ch-guest", attribute "data-guest-note" "" ] [ Html.text words ] ) ]

                    Reading _ ->
                        []

                    Owning ->
                        []
               )
        )


unopened : String -> Protocol.UnopenedCause -> String
unopened project cause =
    (Maybe.withDefault project << List.head << List.filter (\part -> part /= "" && part /= ".git") << List.reverse << String.split "/") project
        ++ " didn’t open: "
        ++ (case cause of
                Protocol.CoreStopped ->
                    "its core stopped while starting."

                Protocol.CoreLate ->
                    "its core didn’t start."

                Protocol.DaemonSilent ->
                    "TeaIDE’s daemon didn’t answer."

                Protocol.ProjectUnknown ->
                    "TeaIDE doesn’t know it on this computer."

                Protocol.AddressUnsaid ->
                    "its core started but didn’t say where it listens."

                Protocol.OpenFailed ->
                    "something went wrong while opening it."
           )
