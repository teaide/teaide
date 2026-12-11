module Diffing exposing (Item(..), Section(..), items, keyOf, picked, sectionOf, view)

{-| The Diff canvas in two sections the person switches between: Waiting for your review (the agents' changes, the merge conflicts accepting one ran into, pull requests from GitHub, and the goals' branches whose accepted work their branch lacks) and Your changes (their own working tree). The Diff switch in the header counts exactly the items Waiting for your review lists.
-}

import Board exposing (Board, Course(..))
import Changes exposing (Changes)
import Dict
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id)
import Html.Events
import Incoming exposing (Incoming, Listing(..))
import Json.Decode as Decode
import Protocol exposing (Author(..))
import Widget


{-| One item waiting for the person's review: what the board holds, or a goal's branch ahead of theirs to bring in.
-}
type Item
    = Waiting Board.Reviewing
    | BringIn { branch : String, into : String, goal : String, title : String, ahead : Int, files : Int }


{-| Which section of the canvas shows.
-}
type Section
    = ReviewSection
    | ChangesSection


items : Board -> Incoming -> List String -> List Item
items board incoming left =
    let
        goalOf branch =
            List.head
                (List.filter
                    (\goal ->
                        case goal.course of
                            Launched launched ->
                                launched.branch == branch

                            Ended ended _ ->
                                ended.branch == branch

                            Written ->
                                False
                    )
                    board.goals
                )
    in
    List.map Waiting (Board.reviewing board)
        ++ (case incoming.listing of
                Listed listing ->
                    List.filterMap
                        (\branch ->
                            Maybe.map
                                (\goal -> BringIn { branch = branch.name, into = listing.into, goal = Protocol.goalIdToString goal.id, title = goal.text, ahead = branch.ahead, files = List.length branch.files })
                                (goalOf branch.name)
                        )
                        (List.filter (\branch -> not (List.member branch.name left)) listing.branches)

                Unlisted ->
                    []
           )


keyOf : Item -> String
keyOf item =
    case item of
        Waiting (Board.Change diff) ->
            Protocol.diffIdToString diff.id

        Waiting (Board.Clashed conflict) ->
            "conflict:" ++ Protocol.diffIdToString conflict.diff

        Waiting (Board.Pulled pull) ->
            Protocol.pullIdToString pull.snapshot.pull

        BringIn bring ->
            "bring:" ++ bring.branch


picked : Maybe String -> List Item -> Maybe Item
picked chosen waiting =
    let
        newestChange =
            List.head
                (List.reverse
                    (List.filterMap
                        (\item ->
                            case item of
                                Waiting (Board.Change _) ->
                                    Just item

                                _ ->
                                    Nothing
                        )
                        waiting
                    )
                )

        fallback =
            case newestChange of
                Just _ ->
                    newestChange

                Nothing ->
                    List.head waiting
    in
    Maybe.withDefault fallback (Maybe.map (\key -> Maybe.withDefault fallback (Maybe.map Just (List.head (List.filter (\item -> keyOf item == key) waiting)))) chosen)


sectionOf : Maybe String -> List Item -> Changes -> Section
sectionOf chosen waiting changes =
    case ( chosen, waiting, Changes.count changes ) of
        ( Just "changes", _, _ ) ->
            ChangesSection

        ( Just "review", _, _ ) ->
            ReviewSection

        ( _, [], mine ) ->
            if mine > 0 then
                ChangesSection

            else
                ReviewSection

        ( _, _ :: _, _ ) ->
            ReviewSection


view :
    { section : String -> msg
    , pick : String -> msg
    , ruled : Widget.Ruling -> Html msg
    , review : String -> Html msg
    , bring : { branch : String, goal : String, title : String } -> Html msg
    , changes : () -> Html msg
    , board : Board
    }
    -> Section
    -> List Item
    -> Maybe Item
    -> Changes
    -> Html msg
view handlers section waiting chosen changes =
    let
        tab value label count =
            Html.node "cds-tab"
                [ attribute "value" value, attribute "data-section" value, id ("diff-section-" ++ value) ]
                (Html.text label
                    :: (if count > 0 then
                            [ Html.span [ class "cds--tag cds--tag--sm cds--tag--gray wb-tab-count", attribute "data-count" value ] [ Html.span [ class "cds--tag__label" ] [ Html.text (String.fromInt count) ] ] ]

                        else
                            []
                       )
                )

        value =
            case section of
                ReviewSection ->
                    "review"

                ChangesSection ->
                    "changes"

        head =
            Html.div [ class "wb-diffing-head" ]
                [ Html.node "cds-tabs"
                    [ attribute "value" value
                    , class "wb-tabs wb-diffing-tabs"
                    , id "diff-sections"
                    , Html.Events.on "cds-tabs-selected" (Decode.map handlers.section (Decode.at [ "detail", "item", "value" ] Decode.string))
                    ]
                    [ tab "review" "Waiting for your review" (List.length waiting)
                    , tab "changes" "Your changes" (Changes.count changes)
                    ]
                ]

        agentTitle id =
            Maybe.withDefault id (Maybe.map .title (Dict.get id handlers.board.agents))

        row item =
            let
                ( glyph, title, meta ) =
                    case item of
                        Waiting (Board.Change diff) ->
                            ( "compare"
                            , diff.claim
                            , (case diff.author of
                                ByAgent agent ->
                                    agentTitle (Protocol.agentIdToString agent)

                                ByPerson ->
                                    "You"

                                ByWidget widget ->
                                    "Widget " ++ Protocol.widgetIdToString widget
                              )
                                ++ " · a change to review"
                            )

                        Waiting (Board.Clashed conflict) ->
                            ( "warning--alt--filled", "A merge conflict in " ++ String.join ", " conflict.files, "Accepting a change ran into it on the goal's branch" )

                        Waiting (Board.Pulled pull) ->
                            ( "compare", "#" ++ String.fromInt pull.snapshot.number ++ " " ++ pull.snapshot.title, "A pull request on GitHub" )

                        BringIn bring ->
                            ( "branch"
                            , "Bring into " ++ bring.into ++ ": " ++ bring.title
                            , String.fromInt bring.ahead
                                ++ (if bring.ahead == 1 then
                                        " commit"

                                    else
                                        " commits"
                                   )
                                ++ " on "
                                ++ bring.branch
                                ++ " · "
                                ++ String.fromInt bring.files
                                ++ (if bring.files == 1 then
                                        " file"

                                    else
                                        " files"
                                   )
                            )

                shown =
                    case Maybe.map keyOf chosen of
                        Just key ->
                            key == keyOf item

                        Nothing ->
                            False
            in
            Html.button
                ([ class "wb-awaiting-row", attribute "type" "button", attribute "data-waiting" (keyOf item), Html.Events.onClick (handlers.pick (keyOf item)) ]
                    ++ (if shown then
                            [ attribute "aria-current" "true" ]

                        else
                            []
                       )
                )
                [ Widget.icon glyph [ class "wb-awaiting-glyph" ]
                , Html.span [ class "wb-awaiting-text" ]
                    [ Html.span [ class "wb-awaiting-title cds--type-body-compact-01" ] [ Html.text title ]
                    , Html.span [ class "wb-awaiting-meta cds--type-label-01" ] [ Html.text meta ]
                    ]
                ]

        page =
            case chosen of
                Just (Waiting (Board.Change diff)) ->
                    handlers.review (Protocol.diffIdToString diff.id)

                Just (Waiting (Board.Pulled pull)) ->
                    handlers.review (Protocol.pullIdToString pull.snapshot.pull)

                Just (Waiting (Board.Clashed conflict)) ->
                    Html.div [ class "wb-canvas-empty wb-conflict", attribute "data-conflict" (Protocol.diffIdToString conflict.diff) ]
                        [ Html.p [ class "cds--type-heading-compact-01" ] [ Html.text ("Accepting the change ran into a conflict in " ++ String.join ", " conflict.files) ]
                        , Html.p [ class "cds--type-body-compact-01 wb-canvas-empty-text" ] [ Html.text "Both the goal's branch and the agent changed the same lines. Keep what the goal's branch has, or take the agent's change over it." ]
                        , Html.div [ class "wb-conflict-rulings" ] [ handlers.ruled (Widget.KeepBranch (Protocol.diffIdToString conflict.diff)), handlers.ruled (Widget.TakeChange (Protocol.diffIdToString conflict.diff)) ]
                        ]

                Just (BringIn bring) ->
                    handlers.bring { branch = bring.branch, goal = bring.goal, title = bring.title }

                Nothing ->
                    Html.div [ class "wb-canvas-empty", attribute "data-diff-empty" "" ]
                        [ Html.p [ class "cds--type-heading-compact-01" ] [ Html.text "Nothing to review yet" ]
                        , Html.p [ class "cds--type-body-compact-01 wb-canvas-empty-text" ]
                            [ Html.text "When an agent finishes a change, its diff waits here, file by file, with what it checked: you accept it or ask for changes. Accepted work then waits here to come into your branch. Your own edits are under Your changes." ]
                        ]
    in
    Html.div [ class "wb-diffing", attribute "data-section" value ]
        (head
            :: (case section of
                    ReviewSection ->
                        (case waiting of
                            [] ->
                                []

                            _ ->
                                [ Html.div [ class "wb-awaiting", attribute "role" "list", attribute "aria-label" "Waiting for your review" ] (List.map (\item -> Html.div [ class "wb-awaiting-item", attribute "role" "listitem" ] [ row item ]) waiting) ]
                        )
                            ++ [ page ]

                    ChangesSection ->
                        [ handlers.changes () ]
               )
        )
