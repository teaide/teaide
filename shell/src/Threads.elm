module Threads exposing (Action(..), Event(..), Listing(..), Panel, Row, decode, empty, source, view)

{-| The history of Ask threads, as Zed's history panel lists them: a search, which threads (recent, pinned, shared, archived), and a row per thread with its title, time, who started it, the avatars of everyone who wrote in it, a Shared tag and an overflow menu.
-}

import Conversation exposing (Author(..), Pin(..), Shelf(..), Visibility(..))
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Json.Decode as Decode
import Json.Encode as Encode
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
    , origin : Author
    , authors : List Author
    , turns : Int
    , pin : Pin
    , shelf : Shelf
    , visibility : Visibility
    }


{-| What the panel searches for, which threads it lists, and what the core answered.
-}
type alias Panel =
    { query : String, listing : Listing, rows : List Row, total : Int }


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
    | Acted Row Action


empty : Panel
empty =
    { query = "", listing = Recent, rows = [], total = 0 }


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
                ]
            )


decode : Decode.Decoder ( List Row, Int )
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
                (\id title updated origin authors turns ( pin, shelf ) visibility ->
                    { id = id, title = title, updated = updated, origin = origin, authors = authors, turns = turns, pin = pin, shelf = shelf, visibility = visibility }
                )
                (Decode.field "id" Decode.string)
                (Decode.field "title" Decode.string)
                (Decode.field "updated" Decode.string)
                (Decode.field "origin" Conversation.author)
                (Decode.field "authors" (Decode.list Conversation.author))
                (Decode.field "turns" Decode.int)
                (Decode.map2 Tuple.pair (Decode.field "pin" (word Pinned Unpinned "pinned")) (Decode.field "shelf" (word Archived Current "archived")))
                (Decode.field "visibility" (word Shared Private "shared"))
    in
    Decode.map2 Tuple.pair (Decode.field "threads" (Decode.list row)) (Decode.field "total" Decode.int)


view : (Event -> msg) -> Panel -> Html msg
view wrap panel =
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
                        [ Html.text (when row.updated ++ " · " ++ name row.origin ++ " · " ++ String.fromInt row.turns ++ " turns") ]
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
    Html.node "cds-header-panel"
        [ id "threads-panel", attribute "expanded" "", attribute "aria-label" "Threads", class "notices-panel" ]
        [ Html.div [ class "cds--stack-vertical cds--stack-scale-5 notices-body" ]
            [ Html.h2 [ class "cds--type-heading-compact-02" ] [ Html.text "Threads" ]
            , Html.node "cds-search"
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
        ]
