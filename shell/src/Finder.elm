module Finder exposing (Actions, Choice(..), Finder, chosenPath, view)

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import Modal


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
    Modal.view { name = "finder", label = "Project files", heading = "Find a file", size = Modal.Medium, close = actions.close }
        [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
            [ Html.node "cds-search"
                [ id "file-search"
                , attribute "size" "md"
                , attribute "label-text" "Path"
                , attribute "placeholder" "Part of a path, for example router"
                , attribute "close-button-label-text" "Clear"
                , attribute "data-modal-primary-focus" ""
                , property "value" (Encode.string finder.query)
                , Html.Events.on "cds-search-input" (Decode.map actions.typed (Decode.at [ "detail", "value" ] Decode.string))
                , Html.Events.on "keydown"
                    (Decode.field "key" Decode.string
                        |> Decode.andThen
                            (\key ->
                                if key == "Enter" then
                                    Decode.succeed actions.submit

                                else
                                    Decode.fail key
                            )
                    )
                ]
                []
            , case finder.paths of
                [] ->
                    if finder.answered == Just finder.query then
                        Html.node "clabs-empty-state"
                            [ attribute "title" "No matching files"
                            , attribute "subtitle" "Try a shorter or different part of the path."
                            , attribute "kind" "notFound"
                            , attribute "size" "sm"
                            ]
                            []

                    else
                        Html.text ""

                _ ->
                    Html.div [ class "cds--list-box cds--list-box--expanded w-results" ]
                        [ Html.div [ class "cds--list-box__menu", attribute "role" "listbox", attribute "aria-label" "Files" ]
                            (List.indexedMap
                                (\index path ->
                                    Html.div
                                        [ class
                                            (if index == finder.chosen then
                                                "cds--list-box__menu-item cds--list-box__menu-item--highlighted"

                                             else
                                                "cds--list-box__menu-item"
                                            )
                                        , attribute "role" "option"
                                        , attribute "aria-selected"
                                            (if index == finder.chosen then
                                                "true"

                                             else
                                                "false"
                                            )
                                        , Html.Events.onClick (actions.pick path)
                                        ]
                                        [ Html.div [ class "cds--list-box__menu-item__option cds--type-code-02" ] [ Html.text path ] ]
                                )
                                finder.paths
                            )
                        ]
            , Html.p [ class "cds--type-helper-text-01 tone-muted" ] [ Html.text "↑ ↓ to choose · Enter to open · Esc to close" ]
            ]
        ]
        []
