module Start exposing (Adding(..), Editing(..), Entry, Event(..), Face, Fold(..), Session, Sharing(..), Showing(..), Switching(..), Tab(..), Tone(..), documentKey, idle, reference)

{-| The home screen's session (docs/home.md): the app on screen by its key, the recent apps the switcher steps through, the page on show, Edit home and the phone's folds; what a widget's live face draws; and what the person did on the home screen.
-}

import Look
import Html exposing (Html)
import Ui.Os
import Widget


{-| What fills the window: the home screen, or an app by its key.
-}
type Showing
    = Home
    | Showing String


{-| Whether the switcher is up, and the recent app it points at.
-}
type Switching
    = Resting
    | Switching Int


{-| Whether a home screen is being arranged (Edit home: a remove button on each widget and a row to add one) or used.
-}
type Editing
    = Using
    | Editing


{-| Whether something folded away on a home screen (the phone's pill of agents, the tray's other apps, a widget's sheet) is open.
-}
type Fold
    = Folded
    | Unfolded


{-| Whether the Share sheet is shut or open on one of its tabs.
-}
type Sharing
    = Unshared
    | Sharing Tab


{-| A tab of the Share sheet (board L): People, or Agents.
-}
type Tab
    = PeopleTab
    | AgentsTab Adding


{-| Whether the Agents tab lists the room's agents or offers the project's others to add.
-}
type Adding
    = Listing
    | Adding


{-| The home screen's session: the app on screen, the recent apps, the switcher, the chats seen with their turns, the page on show (0 is the prompt's), Edit home, the phone's pill, its tray's other apps, the account's sheet, the bar's app that is open, the Share sheet and its tab, and who is here now.
-}
type alias Session =
    { showing : Showing, recent : List String, switching : Switching, seen : List ( String, Int ), page : Int, editing : Editing, island : Fold, tray : Fold, account : Fold, extra : Maybe String, share : Sharing, here : Ui.Os.Gathering }


idle : Session
idle =
    { showing = Home, recent = [], switching = Resting, seen = [], page = 0, editing = Using, island = Folded, tray = Folded, account = Folded, extra = Nothing, share = Unshared, here = { you = Nothing, others = [] } }


documentKey : Widget.Ref -> Maybe String
documentKey ref =
    Maybe.map (\key -> "tab:" ++ key)
        (case ref of
            Widget.FileRef path ->
                Just path

            Widget.LineRef path _ ->
                Just path

            Widget.ReviewRef diff ->
                Just ("doc:review:" ++ diff)

            Widget.HostedRef name ->
                Just ("doc:widget:" ++ name)

            Widget.BoardRef ->
                Just "doc:board"

            Widget.GalleryRef ->
                Just "doc:gallery"

            Widget.ProjectsRef ->
                Just "doc:projects"

            Widget.StoreRef ->
                Just "doc:store"

            Widget.StoreIntegrationsRef ->
                Just "doc:store"

            Widget.NewestReviewRef ->
                Nothing

            Widget.AccountRef ->
                Nothing

            Widget.ThreadRef _ ->
                Nothing
        )


reference : String -> Maybe Widget.Ref
reference key =
    if String.startsWith "tab:doc:review:" key then
        Just (Widget.ReviewRef (String.dropLeft 15 key))

    else if String.startsWith "tab:doc:widget:" key then
        Just (Widget.HostedRef (String.dropLeft 15 key))

    else
        case key of
            "tab:doc:board" ->
                Just Widget.BoardRef

            "tab:doc:gallery" ->
                Just Widget.GalleryRef

            "tab:doc:projects" ->
                Just Widget.ProjectsRef

            "tab:doc:store" ->
                Just Widget.StoreRef

            _ ->
                if String.startsWith "tab:" key && not (String.contains ":" (String.dropLeft 4 key)) then
                    Just (Widget.FileRef (String.dropLeft 4 key))

                else
                    Nothing


{-| A tile's colour family, from the kind of thing it shows: a Carbon tag colour mixed quietly into the layer.
-}
type Tone
    = Blue
    | Purple
    | Magenta
    | Teal
    | Cyan
    | Green
    | Gray


{-| What a tile draws: its name, its icon, its tone, its face at its size (frames it flips through and its badge), and what keeps its data live (display markers).
-}
type alias Face msg =
    { title : String, icon : String, tone : Tone, inner : Html msg, live : List (Html msg) }


{-| What a widget draws on the home screen: its name, its icon, its tone, its face at its size (frames it flips through and its badge), and what keeps its data live (display markers).
-}
type alias Face msg =
    { title : String, icon : String, tone : Tone, inner : Html msg, live : List (Html msg) }


{-| Something the All apps list offers to open or pin.
-}
type alias Entry =
    { key : String, title : String, detail : String, icon : String }


{-| What the person did on the home screen: an app opened or left, the commands, the switcher stepped, the home indicator tapped (it ends a switch under way, or else goes Home), a page turned, the prompt written and sent, a question answered (its id and the answer), Edit home turned on or off, the phone's pill, its tray's other apps, the account's sheet opened or closed, an app in the bar opened or all of them shut, the Share sheet opened on a tab or shut, who is here now told; a widget taken off is `UnpinnedKey`, one put on `PinnedKey`.
-}
type Event
    = Opened String
    | WentBackToChat
    | WentBackWorkspace
    | WentBackFromEditor
    | Search
    | WentHome
    | Switched Int
    | SwitchedTo String
    | SwitchEnded
    | IndicatorTapped
    | UnpinnedKey String
    | PinnedKey String
    | Paged Int
    | Prompted String
    | Prompting
    | Answered String String
    | Edited Editing
    | Looked Look.Look
    | Islanded Fold
    | Trayed Fold
    | Accounted Fold
    | Barred (Maybe String)
    | Shared Sharing
    | Gathered Ui.Os.Gathering
