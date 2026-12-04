module Threads exposing (Action(..), Event(..), Frame(..), Listing(..), Panel, Row, decode, empty, skeleton, source, view)

{-| The history of Ask threads, as Zed's history panel lists them: a search, which threads (recent, pinned, shared, archived), and a row per thread with its title, time, who started it, the avatars of everyone who wrote in it, a Shared tag and an overflow menu.
-}

import Conversation exposing (Author(..), Pin(..), Place, Shelf(..), Visibility(..))
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Json.Decode as Decode
import Json.Encode as Encode
import Skeleton
import Widget


type Listing
    = Recent
    | PinnedOnly
    | SharedOnly
    | ArchivedOnly


type alias Row =
    { id : String
    , title : String
    , updated : String
    , starter : Author
    , origin : Maybe Place
    , linked : List Place
    , authors : List Author
    , turns : Int
    , pin : Pin
    , shelf : Shelf
    , visibility : Visibility
    }


{-| What the panel searches for, which threads and which worktree it lists, and what the core answered, with every worktree that has threads.
-}
type alias Panel =
    { query : String, listing : Listing, worktree : Maybe String, rows : List Row, total : Int, places : List Place }


{-| What can be done to one thread from its overflow menu.
-}
type Action
    = Rename
    | Pin
    | Unpin
    | Archive
    | Restore
    | Share
    | Unshare
    | Export
    | Delete


type Event
    = Opened String
    | Searched String
    | Listed Listing
    | Located (Maybe String)
    | Acted Row Action


empty : Panel
empty =
    { query = "", listing = Recent, worktree = Nothing, rows = [], total = 0, places = [] }


source : Panel -> String
source panel =
    "mcp:agents/threads?"
        ++ Encode.encode 0
            (Encode.object
                [ ( "query", Encode.string panel.query )
                , ( "state"
                  , Encode.string
                        (case panel.listing of
                            Recent ->
                                "current"

                            PinnedOnly ->
                                "pinned"

                            SharedOnly ->
                                "shared"

                            ArchivedOnly ->
                                "archived"
                        )
                  )
                , ( "limit", Encode.int 50 )
                , ( "worktree", Maybe.withDefault Encode.null (Maybe.map Encode.string panel.worktree) )
                ]
            )


decode : Decode.Decoder { rows : List Row, total : Int, places : List Place }
decode =
    let
        word yes no wanted =
            Decode.map
                (\written ->
                    if written == wanted then
                        yes

                    else
                        no
                )
                Decode.string

        row =
            Decode.map8
                (\id title updated ( starter, origin, linked ) authors turns ( pin, shelf ) visibility ->
                    { id = id, title = title, updated = updated, starter = starter, origin = origin, linked = linked, authors = authors, turns = turns, pin = pin, shelf = shelf, visibility = visibility }
                )
                (Decode.field "id" Decode.string)
                (Decode.field "title" Decode.string)
                (Decode.field "updated" Decode.string)
                (Decode.map3 (\starter origin linked -> ( starter, origin, linked ))
                    (Decode.field "starter" Conversation.author)
                    (Decode.field "origin" (Decode.nullable Conversation.place))
                    (Decode.field "linked" (Decode.list Conversation.place))
                )
                (Decode.field "authors" (Decode.list Conversation.author))
                (Decode.field "turns" Decode.int)
                (Decode.map2 Tuple.pair (Decode.field "pin" (word Pinned Unpinned "pinned")) (Decode.field "shelf" (word Archived Current "archived")))
                (Decode.field "visibility" (word Shared Private "shared"))
    in
    Decode.map3 (\rows total places -> { rows = rows, total = total, places = places })
        (Decode.field "threads" (Decode.list row))
        (Decode.field "total" Decode.int)
        (Decode.field "places" (Decode.list Conversation.place))


{-| Where the history shows: the header's panel or a pane of a workspace pack.
-}
type Frame
    = HeaderPanel
    | Pane


frame : Frame -> List (Html.Attribute msg) -> List (Html msg) -> Html msg
frame place attributes children =
    case place of
        HeaderPanel ->
            Html.node "cds-header-panel"
                (attribute "expanded" "" :: attribute "aria-label" "Threads" :: class "notices-panel" :: attributes)
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-5 notices-body" ] (Html.h2 [ class "cds--type-heading-compact-02" ] [ Html.text "Threads" ] :: children) ]

        Pane ->
            Html.div (class "cds--stack-vertical cds--stack-scale-4 threads-pane" :: attributes) children


skeleton : Frame -> Html msg
skeleton place =
    frame place [ id "threads-panel-loading", attribute "aria-busy" "true" ] [ Skeleton.field, Skeleton.items 6 ]


view : Frame -> (Event -> msg) -> Panel -> Html msg
view place wrap panel =
    let
        browsing =
            let
                name who =
                    case who of
                        Person person ->
                            person.name

                        Assistant model ->
                            "Assistant · " ++ model

                when updated =
                    String.replace "T" " " (String.replace "Z" " UTC" (String.left 16 updated ++ "Z"))

                menu row =
                    Html.node "cds-overflow-menu"
                        [ attribute "enable-v12-overflowmenu" ""
                        , attribute "kind" "ghost"
                        , attribute "label" ("Options for " ++ row.title)
                        , attribute "size" "sm"
                        , attribute "slot" "action"
                        , class "threads-menu"
                        ]
                        [ Widget.icon "overflow-menu--vertical" [ attribute "slot" "icon" ]
                        , Html.node "cds-menu"
                            []
                            (List.map
                                (\( label, action, extra ) ->
                                    Html.node "cds-menu-item" (attribute "label" label :: attribute "data-action" label :: Html.Events.onClick (wrap (Acted row action)) :: extra) []
                                )
                                [ ( "Rename", Rename, [] )
                                , case row.pin of
                                    Pinned ->
                                        ( "Unpin", Unpin, [] )

                                    Unpinned ->
                                        ( "Pin", Pin, [] )
                                , case row.shelf of
                                    Archived ->
                                        ( "Restore", Restore, [] )

                                    Current ->
                                        ( "Archive", Archive, [] )
                                , case row.visibility of
                                    Shared ->
                                        ( "Make private", Unshare, [] )

                                    Private ->
                                        ( "Share through git", Share, [] )
                                , ( "Export as Markdown", Export, [] )
                                , ( "Delete", Delete, [ attribute "kind" "danger" ] )
                                ]
                            )
                        ]


                item row =
                    ( row.id
                    , Html.node "cds-contained-list-item"
                        [ attribute "clickable" "", attribute "data-thread" row.id, class "threads-item", Html.Events.on "cds-contained-list-item-click" (Decode.succeed (wrap (Opened row.id))) ]
                        [ Html.div [ class "cds--stack-vertical cds--stack-scale-2" ]
                            [ Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ]
                                (Html.span [ class "cds--type-heading-compact-01 threads-title" ] [ Html.text row.title ]
                                    :: (case row.pin of
                                            Pinned ->
                                                [ Widget.icon "pin--filled" [ attribute "aria-label" "Pinned", class "threads-pin" ] ]

                                            Unpinned ->
                                                []
                                       )
                                    ++ (case row.visibility of
                                            Shared ->
                                                [ Html.span [ class "cds--tag cds--tag--sm cds--tag--teal threads-shared" ] [ Html.span [ class "cds--tag__label" ] [ Html.text "Shared" ] ] ]

                                            Private ->
                                                []
                                       )
                                )
                            , Html.span [ class "cds--type-label-01 tone-muted" ]
                                [ Html.text (when row.updated ++ " · " ++ name row.starter ++ " · " ++ String.fromInt row.turns ++ " turns") ]
                            , Html.span [ class "cds--type-label-01 tone-muted threads-place" ]
                                [ Html.text
                                    (String.join ", "
                                        (Maybe.withDefault [] (Maybe.map (\at -> [ "Started on " ++ Conversation.placeText at ]) row.origin)
                                            ++ (if List.isEmpty row.linked then
                                                    []

                                                else
                                                    [ String.fromInt (List.length row.linked) ++ " agent worktrees" ]
                                               )
                                        )
                                    )
                                ]
                            , Html.div [ class "cds--stack-horizontal cds--stack-scale-2 threads-authors" ]
                                (List.filterMap
                                    (\who ->
                                        case who of
                                            Person person ->
                                                Just (Html.node "cds-user-avatar" [ attribute "name" person.name, attribute "size" "sm", attribute "title" person.name ] [])

                                            Assistant _ ->
                                                Nothing
                                    )
                                    row.authors
                                )
                            ]
                        , menu row
                        ]
                    )

                switcherItem listing value label =
                    Html.node "cds-content-switcher-item"
                        (attribute "value" value
                            :: (if listing == panel.listing then
                                    [ attribute "selected" "" ]

                                else
                                    []
                               )
                        )
                        [ Html.text label ]
            in
            [ Html.node "cds-search"
                        [ id "threads-search"
                        , attribute "size" "sm"
                        , attribute "label-text" "Search threads"
                        , attribute "placeholder" "Search threads"
                        , attribute "close-button-label-text" "Clear"
                        , property "value" (Encode.string panel.query)
                        , Html.Events.on "cds-search-input" (Decode.map (wrap << Searched) (Decode.at [ "detail", "value" ] Decode.string))
                        ]
                        []
                    , Html.node "cds-content-switcher"
                        [ attribute "size" "sm"
                        , attribute "low-contrast" ""
                        , id "threads-listing"
                        , Html.Events.on "cds-content-switcher-selected"
                            (Decode.at [ "detail", "item", "value" ] Decode.string
                                |> Decode.andThen
                                    (\value ->
                                        case value of
                                            "recent" ->
                                                Decode.succeed (wrap (Listed Recent))

                                            "pinned" ->
                                                Decode.succeed (wrap (Listed PinnedOnly))

                                            "shared" ->
                                                Decode.succeed (wrap (Listed SharedOnly))

                                            "archived" ->
                                                Decode.succeed (wrap (Listed ArchivedOnly))

                                            other ->
                                                Decode.fail other
                                    )
                            )
                        ]
                        [ switcherItem Recent "recent" "Recent", switcherItem PinnedOnly "pinned" "Pinned", switcherItem SharedOnly "shared" "Shared", switcherItem ArchivedOnly "archived" "Archived" ]
                    , Html.node "cds-dropdown"
                        [ id "threads-worktree"
                        , attribute "size" "sm"
                        , attribute "title-text" "Worktree"
                        , attribute "label" "All worktrees"
                        , attribute "value" (Maybe.withDefault "" panel.worktree)
                        , Html.Events.on "cds-dropdown-selected"
                            (Decode.at [ "detail", "item", "value" ] Decode.string
                                |> Decode.map
                                    (\value ->
                                        wrap
                                            (Located
                                                (if value == "" then
                                                    Nothing

                                                 else
                                                    Just value
                                                )
                                            )
                                    )
                            )
                        ]
                        (Html.node "cds-dropdown-item" [ attribute "value" "" ] [ Html.text "All worktrees" ]
                            :: List.map (\at -> Html.node "cds-dropdown-item" [ attribute "value" at.worktree ] [ Html.text (Conversation.placeText at) ])
                                (List.foldl
                                    (\at kept ->
                                        if List.any (\known -> known.worktree == at.worktree) kept then
                                            kept

                                        else
                                            kept ++ [ at ]
                                    )
                                    []
                                    panel.places
                                )
                        )
                    , case ( panel.rows, panel.query ) of
                        ( [], "" ) ->
                            Html.node "clabs-empty-state"
                                [ attribute "title" "No threads here yet"
                                , attribute "subtitle" "Switch the command line to Ask and ask about the project: every question starts a thread you can follow up, fork and share."
                                , attribute "kind" "noData"
                                , attribute "size" "sm"
                                , id "threads-empty"
                                ]
                                []

                        ( [], _ ) ->
                            Html.node "clabs-empty-state"
                                [ attribute "title" "No thread matches"
                                , attribute "subtitle" "Every word of the search must start a word of the thread. Try fewer or shorter words."
                                , attribute "kind" "noData"
                                , attribute "size" "sm"
                                , id "threads-empty"
                                ]
                                []

                        ( rows, _ ) ->
                            Html.Keyed.node "cds-contained-list"
                                [ attribute "label" (String.fromInt panel.total ++ " threads"), attribute "kind" "on-page", attribute "size" "sm", id "threads-list" ]
                                (List.map item rows)
                    ]
    in
    frame place [ id "threads-panel" ] browsing
