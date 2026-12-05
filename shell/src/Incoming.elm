module Incoming exposing (Branch, Incoming, Label, Listing(..), Outcome(..), Preview, bringing, brought, decodeLabels, empty, listSource, listed, previewSource, previewed, refused, view)

{-| How the agents' accepted work reaches the person's branch. Agents write in worktrees of their own, each on its own branch; accepting a change merges it into its goal's branch. A goal's branch with commits the person's branch lacks waits on the Diff canvas as "Bring into <branch>": its preview is what merging it brings (git_preview, the files it changes since the two forked, in the review's diff), and the button merges it (git_merge) into the person's checkout.
-}

import Arrange exposing (Change)
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import Review
import Ui.Content
import Widget exposing (Act(..), Ref(..))


{-| A goal's branch ahead of the person's: its name, how many commits it has that theirs lacks, and the files it changes.
-}
type alias Branch =
    { name : String, ahead : Int, files : List String }


{-| The goals' branches as git_incoming last listed them, against the person's branch.
-}
type Listing
    = Unlisted
    | Listed { into : String, branches : List Branch }


{-| What a branch of the core's labels says it is: the goal it belongs to, the goal's words, and its agent and worktree when it is an agent's.
-}
type alias Label =
    { branch : String, goal : String, title : String, agent : String, agentTitle : String, worktree : String }


{-| What git_preview said merging a branch brings: the commits and the files, each as there and as on the branch when it can be drawn.
-}
type alias Preview =
    { branch : String, into : String, ahead : Int, files : List { path : String, status : String, texts : Maybe { before : String, after : String } } }


{-| How the last bring-in went.
-}
type Outcome
    = Quiet
    | Bringing String
    | Refused String
    | Brought { branch : String, into : String }


type alias Incoming =
    { listing : Listing, preview : Maybe Preview, labels : List Label, outcome : Outcome }


empty : Incoming
empty =
    { listing = Unlisted, preview = Nothing, labels = [], outcome = Quiet }


listSource : List String -> String
listSource branches =
    "mcp:git/git_incoming?" ++ Encode.encode 0 (Encode.object [ ( "branches", Encode.list Encode.string branches ) ])


previewSource : String -> String
previewSource branch =
    "mcp:git/git_preview?" ++ Encode.encode 0 (Encode.object [ ( "branch", Encode.string branch ) ])


decodeLabels : Decode.Decoder (List Label)
decodeLabels =
    Decode.list
        (Decode.map6 Label
            (Decode.field "branch" Decode.string)
            (Decode.field "goal" Decode.string)
            (Decode.field "title" Decode.string)
            (Decode.oneOf [ Decode.field "agent" Decode.string, Decode.succeed "" ])
            (Decode.oneOf [ Decode.field "agentTitle" Decode.string, Decode.succeed "" ])
            (Decode.oneOf [ Decode.field "worktree" Decode.string, Decode.succeed "" ])
        )


listed : Decode.Value -> Incoming -> Incoming
listed value incoming =
    let
        branch =
            Decode.map3 Branch
                (Decode.field "name" Decode.string)
                (Decode.field "ahead" Decode.int)
                (Decode.field "files" (Decode.list (Decode.field "path" Decode.string)))
    in
    case Decode.decodeValue (Decode.map2 (\into branches -> Listed { into = into, branches = branches }) (Decode.field "branch" Decode.string) (Decode.field "incoming" (Decode.list branch))) value of
        Ok listing ->
            { incoming | listing = listing }

        Err _ ->
            incoming


previewed : Decode.Value -> Incoming -> Incoming
previewed value incoming =
    let
        texts =
            Decode.field "tag" Decode.string
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "shown" ->
                                Decode.map2 (\before after -> Just { before = before, after = after }) (Decode.field "before" Decode.string) (Decode.field "after" Decode.string)

                            _ ->
                                Decode.succeed Nothing
                    )

        file =
            Decode.map3 (\path status shown -> { path = path, status = status, texts = shown }) (Decode.field "path" Decode.string) (Decode.field "status" Decode.string) (Decode.field "texts" texts)
    in
    case Decode.decodeValue (Decode.map4 Preview (Decode.field "branch" Decode.string) (Decode.field "into" Decode.string) (Decode.field "ahead" Decode.int) (Decode.field "files" (Decode.list file))) value of
        Ok preview ->
            { incoming | preview = Just preview }

        Err _ ->
            incoming


bringing : String -> Incoming -> Incoming
bringing branch incoming =
    { incoming | outcome = Bringing branch }


brought : Incoming -> Incoming
brought incoming =
    case ( incoming.outcome, incoming.listing ) of
        ( Bringing branch, Listed listing ) ->
            { incoming | outcome = Brought { branch = branch, into = listing.into }, listing = Listed { listing | branches = List.filter (\each -> each.name /= branch) listing.branches } }

        _ ->
            { incoming | outcome = Quiet }


refused : String -> Incoming -> Incoming
refused text incoming =
    { incoming | outcome = Refused text }


view : { bring : String -> msg, leave : String -> msg, arrange : Change -> msg, act : Act -> msg, presentation : String } -> Incoming -> { branch : String, goal : String, title : String } -> Html msg
view handlers incoming goal =
    let
        into =
            case incoming.listing of
                Listed listing ->
                    listing.into

                Unlisted ->
                    "your branch"

        workers =
            List.filter (\label -> label.goal == goal.goal && not (String.isEmpty label.agent)) incoming.labels

        explained =
            Html.div [ class "wb-incoming-how", attribute "data-incoming-how" "" ]
                [ Html.p [ class "cds--type-body-compact-01" ]
                    [ Html.text
                        ("The agents wrote this in worktrees of their own"
                            ++ (case workers of
                                    [] ->
                                        ""

                                    _ ->
                                        " (" ++ String.join ", " (List.map (\label -> label.worktree) workers) ++ ")"
                               )
                            ++ "; each change you accepted was merged into the goal's branch, "
                            ++ goal.branch
                            ++ ". Bringing it in merges "
                            ++ goal.branch
                            ++ " into "
                            ++ into
                            ++ ", your checkout. Here is what that brings."
                        )
                    ]
                ]

        said =
            case incoming.outcome of
                Refused text ->
                    [ Html.p [ class "wb-changes-said cds--type-body-compact-01 tone-danger", attribute "role" "alert" ] [ Html.text text ] ]

                Brought done ->
                    [ Html.p [ class "wb-changes-said cds--type-body-compact-01", attribute "data-brought" done.branch ] [ Html.text ("Brought " ++ done.branch ++ " into " ++ done.into ++ ".") ] ]

                Bringing _ ->
                    []

                Quiet ->
                    []

        button =
            Html.node "cds-button"
                ([ attribute "kind" "primary", attribute "size" "sm", class "wb-ruling", id "bring-in", attribute "data-ruling" ("Bring into " ++ into), Html.Events.onClick (handlers.bring goal.branch) ]
                    ++ (case incoming.outcome of
                            Bringing _ ->
                                [ attribute "disabled" "" ]

                            _ ->
                                []
                       )
                )
                [ Html.text ("Bring into " ++ into) ]

        letter status =
            case status of
                "added" ->
                    Review.AddedFile

                "deleted" ->
                    Review.DeletedFile

                "renamed" ->
                    Review.RenamedFile

                _ ->
                    Review.ModifiedFile

    in
    case Maybe.andThen (\preview -> if preview.branch == goal.branch then Just preview else Nothing) incoming.preview of
        Just preview ->
            Review.sheet
                { id = "bring:" ++ goal.branch
                , maker = Ui.Content.AgentMade "Written by an agent"
                , arrange = handlers.arrange
                , act = handlers.act
                , presentation = handlers.presentation
                , lead = explained :: said
                , decision =
                    [ Html.node "cds-button"
                        [ attribute "kind" "ghost", attribute "size" "sm", class "wb-ruling", id "leave-it", attribute "data-ruling" "Leave it on its branch", Html.Events.onClick (handlers.leave goal.branch) ]
                        [ Html.text ("Leave it on " ++ goal.branch) ]
                    , button
                    ]
                , files =
                    Review.Ungrouped
                        (List.map
                            (\file ->
                                let
                                    ( added, removed ) =
                                        Maybe.withDefault ( 0, 0 ) (Maybe.map Review.tally file.texts)
                                in
                                { path = file.path
                                , letter = letter file.status
                                , added = added
                                , removed = removed
                                , actions =
                                    [ Html.node "cds-icon-button"
                                        [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom-right", class "wb-review-open", Html.Events.onClick (handlers.act (OpenRef (FileRef file.path))) ]
                                        [ Widget.icon "launch" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text "Open the file" ] ]
                                    ]
                                , above =
                                    case file.texts of
                                        Just _ ->
                                            []

                                        Nothing ->
                                            [ Html.p [ class "wb-changes-note cds--type-body-compact-01" ] [ Html.text "A binary or very large file: not drawn here." ] ]
                                , diffs = Maybe.withDefault [] (Maybe.map (\shown -> [ { header = "", before = shown.before, after = shown.after } ]) file.texts)
                                , below = []
                                }
                            )
                            preview.files
                        )
                }

        Nothing ->
            Html.div [ class "wb-canvas-empty", attribute "data-incoming" "reading" ]
                [ Html.p [ class "cds--type-heading-compact-01" ] [ Html.text ("Reading what " ++ goal.branch ++ " brings…") ] ]
