module Ask exposing (Answer(..), Question, apply, empty, find, view)

{-| Questions asked in Ask mode, folded from the log, and the modal that streams one: its steps while the read-only session works, then the answer with its sources.
-}

import Composer
import Dict exposing (Dict)
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id)
import Html.Events
import Json.Decode as Decode
import Markdown
import Modal
import Protocol exposing (Body(..), Citation, ContextItem, Event, QuestionFault(..), QuestionId, questionIdToString)


{-| How far a question got.
-}
type Answer
    = Thinking
    | Answered { answer : String, sources : List Citation }
    | Failed QuestionFault


type alias Question =
    { id : QuestionId, text : String, items : List ContextItem, steps : List String, answer : Answer }


empty : Dict String Question
empty =
    Dict.empty


apply : Event -> Dict String Question -> Dict String Question
apply event questions =
    let
        changed question change =
            Dict.update (questionIdToString question) (Maybe.map change) questions
    in
    case event.body of
        QuestionAsked asked ->
            Dict.insert (questionIdToString asked.question) { id = asked.question, text = asked.text, items = asked.items, steps = [], answer = Thinking } questions

        QuestionStep step ->
            changed step.question (\question -> { question | steps = question.steps ++ [ step.description ] })

        QuestionAnswered answered ->
            changed answered.question (\question -> { question | answer = Answered { answer = answered.answer, sources = answered.sources } })

        QuestionFailed failed ->
            changed failed.question (\question -> { question | answer = Failed failed.fault })

        _ ->
            questions


find : String -> Dict String Question -> Maybe Question
find text questions =
    List.head (List.reverse (List.filter (\question -> question.text == text) (Dict.values questions)))


view : { close : msg, open : Citation -> msg, goal : Question -> msg } -> Maybe Question -> String -> Html msg
view actions shown text =
    let
        faultText : QuestionFault -> String
        faultText fault =
            case fault of
                AskNeverCompiled failed ->
                    "Its program never compiled: " ++ failed.report

                AskUnreachable _ ->
                    "The model could not be reached."

                AskExhausted ->
                    "It wrote too many programs without an answer."

                AskUnanswered ->
                    "The model gave no answer."

                AskHoleOpen hole ->
                    "It left a question open: " ++ hole.question

                AskStopped _ ->
                    "It was stopped."


        footerButton kind label msg extra =
            Html.node "cds-modal-footer-button" (attribute "kind" kind :: Html.Events.onClick msg :: extra) [ Html.text label ]

        loading word =
            Html.node "cds-inline-loading" [ attribute "status" "active" ] [ Html.text word ]

        steps question =
            if List.isEmpty question.steps then
                []

            else
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-2 ask-steps" ]
                    (List.indexedMap (\index step -> Html.p [ class "cds--type-body-compact-01 tone-muted ask-step" ] [ Html.text ("Step " ++ String.fromInt (index + 1) ++ " · " ++ step) ]) question.steps)
                ]

        items question =
            if List.isEmpty question.items then
                []

            else
                [ Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ]
                    (List.map
                        (\item -> Html.div [ class "cds--tag cds--tag--sm cds--tag--gray" ] [ Html.span [ class "cds--tag__label" ] [ Html.text (Composer.sourceLabel item.source) ] ])
                        question.items
                    )
                ]

        sources citations =
            [ Html.h4 [ class "cds--type-heading-compact-01" ] [ Html.text "Sources" ]
            , Html.ul [ class "cds--list--unordered ask-sources" ]
                (List.map
                    (\citation ->
                        Html.li [ class "cds--list__item" ]
                            [ Html.node "cds-link"
                                [ attribute "href" "#"
                                , attribute "size" "sm"
                                , Html.Events.preventDefaultOn "click" (Decode.succeed ( actions.open citation, True ))
                                ]
                                [ Html.text (citation.path ++ Maybe.withDefault "" (Maybe.map (\line -> ":" ++ String.fromInt line) citation.line)) ]
                            ]
                    )
                    citations
                )
            ]

        body =
            case shown of
                Nothing ->
                    [ loading "Starting a read-only session" ]

                Just question ->
                    items question
                        ++ steps question
                        ++ (case question.answer of
                                Thinking ->
                                    [ loading "Reading the project" ]

                                Answered answered ->
                                    Html.div [ class "ask-answer" ] [ Markdown.view answered.answer ]
                                        :: (if List.isEmpty answered.sources then
                                                []

                                            else
                                                sources answered.sources
                                           )

                                Failed fault ->
                                    [ Html.node "cds-inline-notification"
                                        [ attribute "kind" "error", attribute "low-contrast" "", attribute "hide-close-button" "", attribute "title" "The question was not answered", attribute "subtitle" (faultText fault) ]
                                        []
                                    ]
                           )
                        ++ [ Html.p [ class "cds--type-helper-text-01 tone-muted" ] [ Html.text "Ask mode reads the project and changes nothing. Esc closes." ] ]
    in
    Modal.view
        { name = "ask"
        , label =
            "Ask · "
                ++ Maybe.withDefault "read-only" (Maybe.map (\question -> questionIdToString question.id ++ " · read-only") shown)
        , heading = text
        , size = Modal.Large
        , close = actions.close
        }
        [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ] body ]
        (footerButton "secondary" "Close" actions.close []
            :: (case shown of
                    Just question ->
                        case question.answer of
                            Answered _ ->
                                [ footerButton "primary" "Make it a goal" (actions.goal question) [] ]

                            _ ->
                                [ footerButton "primary" "Make it a goal" actions.close [ attribute "disabled" "" ] ]

                    Nothing ->
                        [ footerButton "primary" "Make it a goal" actions.close [ attribute "disabled" "" ] ]
               )
        )

