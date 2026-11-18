module Queue exposing (Actions, view)

import Board exposing (Board, Pending(..))
import Dict
import Html exposing (Html)
import Html.Attributes
import Html.Events
import Modal
import Protocol exposing (Author(..), DecisionId, DiffId, agentIdToString)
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
            Maybe.withDefault "агент" (Maybe.map .task (Dict.get (agentIdToString agent) board.agents))

        authored diff =
            case diff.author of
                ByAgent agent ->
                    "Дифф от «" ++ author agent ++ "»"

                ByPerson ->
                    "Твоя правка руками"

        place =
            if count == 0 then
                "Очередь решений"

            else
                "Очередь решений · " ++ String.fromInt (position + 1) ++ " из " ++ String.fromInt count ++ " · J/K листать · A принять · R вернуть · Space файл"

        footerButton kind label msg =
            Html.node "cds-modal-footer-button" [ Html.Attributes.attribute "kind" kind, Html.Events.onClick msg ] [ Html.text label ]
    in
    case List.head (List.drop position pending) of
        Nothing ->
            Modal.view { name = "queue", label = place, heading = "Ничего не ждёт тебя", size = Modal.Medium, close = actions.close }
                [ Widget.view (Text Muted "Агенты работают сами.") ]
                []

        Just (Question decision) ->
            Modal.view { name = "queue", label = place, heading = decision.question, size = Modal.Medium, close = actions.close }
                [ Widget.view
                    (Stack Column
                        [ Text Muted ("Вопрос от «" ++ author decision.agent ++ "»")
                        , Stack Row
                            (List.indexedMap
                                (\index option ->
                                    Button { label = String.fromInt (index + 1) ++ " · " ++ option, tone = Accent, onPress = actions.answer decision.id option }
                                )
                                decision.options
                            )
                        ]
                    )
                ]
                []

        Just (Review diff) ->
            Modal.view { name = "queue", label = place, heading = diff.claim, size = Modal.Large, close = actions.close }
                [ Widget.view
                    (Stack Column
                        (Text Muted (authored diff)
                            :: List.map (\hunk -> Diff { file = hunk.file, language = "", before = hunk.before, after = hunk.after }) diff.hunks
                            ++ [ Input
                                    { name = "return-note"
                                    , placeholder = "Замечание агенту: с ним дифф вернётся на переделку (Enter)"
                                    , value = at.note
                                    , onInput = actions.noted
                                    , onSubmit = actions.return diff.id
                                    }
                               ]
                        )
                    )
                ]
                [ footerButton "secondary" "Вернуть · R" (actions.return diff.id)
                , footerButton "primary" "Принять · A" (actions.accept diff.id)
                ]
