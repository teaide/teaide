module Finder exposing (Actions, Choice(..), Finder, chosenPath, view)

import Html exposing (Html)
import Modal
import Widget exposing (Direction(..), Tone(..), Widget(..))


type Choice
    = Browsing
    | OpenFirstWhenAnswered


type alias Finder =
    { query : String, answered : Maybe String, paths : List String, chosen : Int, choice : Choice }


type alias Actions msg =
    { typed : String -> msg, pick : String -> msg, close : msg, submit : msg }


chosenPath : Finder -> Maybe String
chosenPath finder =
    if finder.answered == Just finder.query then
        List.head (List.drop finder.chosen finder.paths)

    else
        Nothing


view : Actions msg -> Finder -> Html msg
view actions finder =
    Modal.view { name = "finder", label = "↑↓ — выбрать · Enter — открыть", heading = "Файл проекта", size = Modal.Medium, close = actions.close }
        [ Widget.view
            (Stack Column
                [ Input
                    { name = "file-search"
                    , placeholder = "Часть пути, например router"
                    , value = finder.query
                    , onInput = actions.typed
                    , onSubmit = actions.submit
                    }
                , if List.isEmpty finder.paths then
                    Text Muted "Ничего не нашлось."

                  else
                    Stack Column
                        (List.indexedMap
                            (\index path ->
                                Button
                                    { label = path
                                    , tone =
                                        if index == finder.chosen then
                                            Accent

                                        else
                                            Muted
                                    , onPress = actions.pick path
                                    }
                            )
                            finder.paths
                        )
                ]
            )
        ]
        []
