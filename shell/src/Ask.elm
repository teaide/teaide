module Ask exposing (Question, apply, empty, thread)

{-| Questions asked in Ask mode, folded from the log: which thread each belongs to, so a notice about an answer opens its thread.
-}

import Dict exposing (Dict)
import Protocol exposing (Body(..), Event, QuestionId, conversationIdToString, questionIdToString)


type alias Question =
    { id : QuestionId, text : String, thread : Maybe String }


empty : Dict String Question
empty =
    Dict.empty


apply : Event -> Dict String Question -> Dict String Question
apply event questions =
    case event.body of
        QuestionAsked asked ->
            Dict.insert (questionIdToString asked.question) { id = asked.question, text = asked.text, thread = Maybe.map conversationIdToString asked.conversation } questions

        _ ->
            questions


thread : String -> Dict String Question -> Maybe String
thread key questions =
    Maybe.andThen .thread (Dict.get key questions)
