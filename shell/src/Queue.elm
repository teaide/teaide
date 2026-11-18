module Queue exposing (Actions, view)

import Board exposing (Board, Pending(..))
import Dict
import Html exposing (Html)
import Html.Attributes exposing (attribute, class)
import Html.Events
import Modal
import Json.Encode
import Protocol exposing (Author(..), DecisionId, DiffId, agentIdToString, decisionIdToString, diffIdToString)
import Widget exposing (Direction(..), Tone(..), Widget(..))


type alias Actions msg =
    { close : msg
    , browse : Int -> msg
    , accept : DiffId -> msg
    , return : DiffId -> msg
    , answer : DecisionId -> String -> msg
    , noted : String -> msg
    }


view : Actions msg -> { position : Int, note : String } -> Board -> Html msg
view actions at board =
    let
        pending =
            Board.queue board

        count =
            List.length pending

        position =
            clamp 0 (max 0 (count - 1)) at.position

        author agent =
            Maybe.withDefault "an agent" (Maybe.map (\known -> "“" ++ known.task ++ "”") (Dict.get (agentIdToString agent) board.agents))

        place =
            if count == 0 then
                "Review queue"

            else
                "Review queue · " ++ String.fromInt (position + 1) ++ " of " ++ String.fromInt count

        hint text =
            Html.p [ class "cds--type-helper-text-01 tone-muted" ] [ Html.text text ]

        footerButton kind label msg =
            Html.node "cds-modal-footer-button" [ attribute "kind" kind, Html.Events.onClick msg ] [ Html.text label ]
    in
    case List.head (List.drop position pending) of
        Nothing ->
            Modal.view { name = "queue", label = place, heading = "Nothing waits for you", size = Modal.Medium, close = actions.close }
                [ Html.node "clabs-empty-state"
                    [ attribute "title" "You are all caught up"
                    , attribute "subtitle" "Agents keep working on their own. Their diffs and questions land here when they need your decision."
                    , attribute "kind" "notifications"
                    , attribute "size" "sm"
                    ]
                    []
                ]
                []

        Just (Question decision) ->
            Modal.view { name = "queue", label = place, heading = decision.question, size = Modal.Medium, close = actions.close }
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                    [ Widget.view (Text Muted ("Question from " ++ author decision.agent))
                    , Html.node "x-watchers" [ Html.Attributes.property "item" (Json.Encode.string ("decision:" ++ decisionIdToString decision.id)) ] []
                    , Widget.view
                        (Stack Row
                            (List.map
                                (\option -> Button { label = option, tone = Normal, onPress = actions.answer decision.id option })
                                decision.options
                            )
                        )
                    , hint "J / K to move through the queue · Esc to close"
                    ]
                ]
                []

        Just (Review diff) ->
            Modal.view { name = "queue", label = place, heading = diff.claim, size = Modal.Large, close = actions.close }
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                    (Widget.view
                        (Text Muted
                            (case diff.author of
                                ByAgent agent ->
                                    "Diff from " ++ author agent

                                ByPerson ->
                                    "Your own edit"
                            )
                        )
                        :: Html.node "x-watchers" [ Html.Attributes.property "item" (Json.Encode.string ("diff:" ++ diffIdToString diff.id)) ] []
                        :: List.map (\hunk -> Widget.view (Diff { file = hunk.file, language = "", before = hunk.before, after = hunk.after })) diff.hunks
                        ++ [ Widget.view
                                (Input
                                    { name = "return-note"
                                    , placeholder = "Note to the agent: the diff goes back for rework with it (Enter)"
                                    , value = at.note
                                    , onInput = actions.noted
                                    , onSubmit = actions.return diff.id
                                    }
                                )
                           , hint "A to accept · R to return with a note · J / K to move · Space to open the file · Esc to close"
                           ]
                    )
                ]
                [ footerButton "secondary" "Return" (actions.return diff.id)
                , footerButton "primary" "Accept" (actions.accept diff.id)
                ]
