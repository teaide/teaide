module Desk exposing (Context, Model, Msg, closed, empty, hosted, landed, update, view)

{-| The dock's Editor (board H4, answer B, `Editor.dc.html?start=dock`): the editor surface without Back to chat. Its head names the window's checkout, its rail opens Files (the Explorer), Search, Changes, Problems and Terminal, its column shows the open files' tabs and the file on screen, or Open a file with the recent files when none is open.
-}

import Html exposing (Html)
import Json.Decode as Decode
import Surface
import Ui.Editor exposing (Looking(..))


{-| The panel beside the editor column.
-}
type Panel
    = FilesPanel
    | SearchPanel
    | ChangesPanel


{-| The panel under the editor column.
-}
type Below
    = ProblemsBelow
    | TerminalBelow


{-| The panels shown beside and under the editor column, and the files closed here, latest first.
-}
type alias Model =
    { panel : Maybe Panel, below : Maybe Below, closed : List String }


{-| A rail item pressed, or a panel hidden.
-}
type Msg
    = Railed Panel
    | Lowered Below
    | Hid
    | Raised


{-| What the surface is drawn for: the window's checkout, the open files and the one on screen, the files opened lately, the screen, the problems' panel, and what opening, closing, saying a file and the place switcher do.
-}
type alias Context msg =
    { place : Maybe Ui.Editor.Place
    , open : List String
    , shown : Maybe String
    , recent : List String
    , device : Surface.Device
    , problems : Html msg
    , wrap : Msg -> msg
    , onOpen : String -> msg
    , onClose : String -> msg
    , onSay : String -> msg
    , onPlace : msg
    }


empty : Model
empty =
    { panel = Nothing, below = Nothing, closed = [] }


landed : Surface.Device -> Model -> Model
landed device model =
    case device of
        Surface.Phone ->
            { model | panel = Nothing }

        Surface.Desk ->
            model


closed : String -> Model -> Model
closed path model =
    { model | closed = path :: List.filter ((/=) path) model.closed }


update : Msg -> Model -> Model
update msg model =
    case msg of
        Railed panel ->
            { model
                | panel =
                    if model.panel == Just panel then
                        Nothing

                    else
                        Just panel
            }

        Lowered below ->
            { model
                | below =
                    if model.below == Just below then
                        Nothing

                    else
                        Just below
            }

        Hid ->
            { model | panel = Nothing }

        Raised ->
            { model | below = Nothing }


hosted : Context msg -> Model -> List String
hosted context model =
    List.filterMap identity
        [ Maybe.map (\path -> "tab:" ++ path) context.shown
        , Maybe.andThen
            (\panel ->
                case panel of
                    FilesPanel ->
                        Just "view:explorer"

                    SearchPanel ->
                        Just "view:search"

                    ChangesPanel ->
                        Nothing
            )
            model.panel
        , Maybe.andThen
            (\below ->
                case below of
                    TerminalBelow ->
                        Just "view:terminal"

                    ProblemsBelow ->
                        Nothing
            )
            model.below
        ]


view : Context msg -> Model -> Html msg
view context model =
    let
        split path =
            case List.reverse (String.split "/" path) of
                name :: dirs ->
                    ( name
                    , if List.isEmpty dirs then
                        ""

                      else
                        String.join "/" (List.reverse dirs) ++ "/"
                    )

                [] ->
                    ( path, "" )

        lookedIf shown =
            if shown then
                Looked

            else
                Unlooked

        placeText =
            Maybe.withDefault "this checkout"
                (Maybe.map
                    (\place ->
                        if String.isEmpty place.branch then
                            place.project

                        else
                            place.project ++ " · " ++ place.branch
                    )
                    context.place
                )

        side panel =
            case panel of
                FilesPanel ->
                    Ui.Editor.panel { title = "Files", onHide = context.wrap Hid, sub = [], body = [ Ui.Editor.hosted "view:explorer" ] }

                SearchPanel ->
                    Ui.Editor.panel { title = "Search", onHide = context.wrap Hid, sub = [], body = [ Ui.Editor.hosted "view:search" ] }

                ChangesPanel ->
                    Ui.Editor.panel
                        { title = "Changes"
                        , onHide = context.wrap Hid
                        , sub = []
                        , body = [ Ui.Editor.note (placeText ++ " has no chat’s changes open here. A chat’s Changed files line opens its changes beside it.") ]
                        }

        below =
            Maybe.withDefault []
                (Maybe.map
                    (\shown ->
                        case shown of
                            ProblemsBelow ->
                                [ Ui.Editor.bottom { title = "Problems", onHide = context.wrap Raised, body = [ context.problems ] } ]

                            TerminalBelow ->
                                [ Ui.Editor.bottom { title = "Terminal", onHide = context.wrap Raised, body = [ Ui.Editor.hosted "view:terminal" ] } ]
                    )
                    model.below
                )

        tabs =
            case ( context.device, context.open ) of
                ( Surface.Phone, _ :: _ :: _ ) ->
                    drawnTabs

                ( Surface.Desk, _ :: _ ) ->
                    drawnTabs

                _ ->
                    []

        drawnTabs =
            [ Ui.Editor.tabs
                (List.map
                    (\path ->
                        { name = Tuple.first (split path)
                        , kind = Nothing
                        , looking = lookedIf (context.shown == Just path)
                        , onPick = context.onOpen path
                        , onClose = context.onClose path
                        }
                    )
                    context.open
                )
            ]

        column =
            Maybe.withDefault
                [ Ui.Editor.opener
                    { said = ""
                    , helper =
                        case context.device of
                            Surface.Phone ->
                                "Searches every file of " ++ placeText ++ "."

                            Surface.Desk ->
                                "⌘P searches every file of " ++ placeText ++ "."
                    , onSay = context.onSay
                    , recent =
                        Maybe.withDefault []
                            (Maybe.map
                                (\place ->
                                    List.map
                                        (\path -> { name = Tuple.first (split path), dir = Tuple.second (split path), place = place, onOpen = context.onOpen path })
                                        (List.take 8 (context.recent ++ List.filter (\path -> not (List.member path context.recent)) model.closed))
                                )
                                context.place
                            )
                    }
                ]
                (Maybe.map
                    (\path ->
                        [ Ui.Editor.fileBar { dir = Tuple.second (split path), name = Tuple.first (split path), counts = Nothing, layout = Nothing, toggle = Nothing, acts = Ui.Editor.Unchanged }
                        , Ui.Editor.hosted ("tab:" ++ path)
                        ]
                    )
                    context.shown
                )

        hints =
            case ( context.device, context.shown ) of
                ( Surface.Desk, Just _ ) ->
                    [ Ui.Editor.hints [ "⌘P go to file", "⌘-click a name: definition" ] ]

                _ ->
                    []

        railItem label keys glyph looking onPress =
            { label = label, keys = keys, glyph = glyph, looking = looking, badge = Nothing, onPress = onPress }
    in
    Ui.Editor.surface
        { width = Ui.Editor.Full
        , keys = Decode.fail "the dock's Editor leaves keys to the shell"
        , head = Ui.Editor.head { place = context.place, onPlace = context.onPlace, toggle = Nothing, full = Nothing, onClose = Nothing }
        , rail =
            Ui.Editor.rail
                [ railItem "Files" "⌘⇧E" "folder/20" (lookedIf (model.panel == Just FilesPanel)) (context.wrap (Railed FilesPanel))
                , railItem "Search" "⌘⇧F" "search/20" (lookedIf (model.panel == Just SearchPanel)) (context.wrap (Railed SearchPanel))
                , railItem "Changes" "⌘⇧G" "branch/20" (lookedIf (model.panel == Just ChangesPanel)) (context.wrap (Railed ChangesPanel))
                , railItem "Problems" "⌘⇧M" "warning--alt/20" (lookedIf (model.below == Just ProblemsBelow)) (context.wrap (Lowered ProblemsBelow))
                , railItem "Terminal" "⌃`" "terminal" (lookedIf (model.below == Just TerminalBelow)) (context.wrap (Lowered TerminalBelow))
                ]
        , side = Maybe.map side model.panel
        , main = tabs ++ column ++ below ++ hints
        , over = Nothing
        }
