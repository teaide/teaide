port module Answered exposing (main)

{-| An agent's answer drawn on its own, for markdown.mjs: the page sends the text, and reads what Markdown made of it.
-}

import Browser
import Html
import Markdown
import Suggestion


port texts : (String -> msg) -> Sub msg


type Msg
    = Received String
    | Pressed


main : Program () String Msg
main =
    Browser.element
        { init = \_ -> ( "", Cmd.none )
        , update =
            \msg text ->
                case msg of
                    Received next ->
                        ( next, Cmd.none )

                    Pressed ->
                        ( text, Cmd.none )
        , view =
            \text ->
                Html.main_ []
                    [ Html.section [] (List.map (\said -> Html.output [] [ Html.text said ]) (Markdown.applicable { root = Just "/work/alpha", widget = \_ -> Nothing, file = \_ -> Nothing, apply = Suggestion.asked, say = \_ -> Nothing } text))
                    , Markdown.view
                        { root = Just "/work/alpha"
                        , widget = \_ -> Nothing
                        , file = \_ -> Just Pressed
                        , apply = \_ -> Just Pressed
                        , say = \_ -> Just Pressed
                        }
                        text
                    ]
        , subscriptions = \_ -> texts Received
        }
