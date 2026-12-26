module Prompt exposing (Completion, Config, Detail(..), Group, Showing(..), view, workspace)

{-| The start prompt: a question, one wide field to begin with, one quiet line under it, and what the field completes to. A project's start surface draws it for a goal; the start surface with no project open draws it for a project to open.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id)
import Html.Events
import Html.Keyed
import Json.Decode as Decode
import Widget


{-| A completion's second fact: a place (a path, a file and line, set in mono) or words.
-}
type Detail
    = Place String
    | Said String


{-| One completion: its place among every group's rows (what `active` points at), what it shows, and what choosing it sends.
-}
type alias Completion msg =
    { index : Int, key : String, icon : String, title : String, detail : Maybe Detail, chord : List String, chosen : msg }


type alias Group msg =
    { label : String, rows : List (Completion msg) }


{-| When the completions show: only while the prompt has the focus (what an empty field suggests), or whenever there are some (answers to what was typed).
-}
type Showing
    = OnFocus
    | Steadily


type alias Config msg =
    { heading : String
    , label : String
    , placeholder : String
    , field : List (Html.Attribute msg)
    , context : List (Html msg)
    , tools : List (Html msg)
    , send : List (Html msg)
    , completions : { groups : List (Group msg), active : Maybe Int, showing : Showing }
    , after : List (Html msg)
    , state : List (Html msg)
    , keys : List ( List String, String )
    }


view : Config msg -> Html msg
view config =
    draw config


workspace : Config msg -> Html msg
workspace config =
    draw { config | heading = "", state = [] }


draw : Config msg -> Html msg
draw config =
    let
        rows =
            List.concatMap .rows config.completions.groups

        optionId at =
            "sp-option-" ++ String.fromInt at

        option row =
            Html.div
                [ class
                    (if config.completions.active == Just row.index then
                        "sp-option sp-option--active"

                     else
                        "sp-option"
                    )
                , id (optionId row.index)
                , attribute "role" "option"
                , attribute "data-key" row.key
                , attribute "aria-selected"
                    (if config.completions.active == Just row.index then
                        "true"

                     else
                        "false"
                    )
                , Html.Events.preventDefaultOn "mousedown" (Decode.succeed ( row.chosen, True ))
                ]
                [ Widget.icon row.icon [ class "sp-option-icon" ]
                , Html.span [ class "sp-option-title cds--type-body-compact-01" ] [ Html.text row.title ]
                , Html.span [ class "sp-option-end" ]
                    ((case row.detail of
                        Just (Place text) ->
                            [ Html.span [ class "sp-option-detail cds--type-code-01" ] [ Html.text text ] ]

                        Just (Said text) ->
                            [ Html.span [ class "sp-option-detail cds--type-label-01" ] [ Html.text text ] ]

                        Nothing ->
                            []
                     )
                        ++ (case row.chord of
                                [] ->
                                    []

                                chord ->
                                    [ Html.span [ class "sp-option-chord" ] (List.map (\key -> Html.kbd [ class "wb-key cds--type-label-01" ] [ Html.text key ]) chord) ]
                           )
                    )
                ]

        groups =
            List.map
                (\group -> Html.div [ class "sp-group", attribute "role" "group", attribute "aria-label" group.label, attribute "data-label" group.label ] (List.map option group.rows))
                config.completions.groups

        showing =
            case config.completions.showing of
                OnFocus ->
                    "sp-completions sp-completions--on-focus"

                Steadily ->
                    "sp-completions"

        ( listed, controls ) =
            case rows of
                [] ->
                    ( [], [] )

                _ ->
                    ( [ Html.div [ class showing, id "sp-completions", attribute "role" "listbox", attribute "aria-label" (String.join ", " (List.map .label config.completions.groups)) ] groups ]
                    , [ attribute "aria-controls" "sp-completions" ]
                    )

        announced =
            Html.p [ class "sp-announce", id "sp-announce", attribute "role" "status" ]
                [ Html.text
                    (case List.length rows of
                        0 ->
                            ""

                        1 ->
                            "1 option. Down arrow to choose it."

                        count ->
                            String.fromInt count ++ " options. Down arrow to choose one."
                    )
                ]

        described =
            Maybe.withDefault [] (Maybe.map (\at -> [ attribute "aria-activedescendant" (optionId at) ]) config.completions.active)

        keys =
            List.map
                (\( chord, said ) ->
                    Html.span [ class "sp-key" ] (List.map (\key -> Html.kbd [ class "wb-key cds--type-label-01" ] [ Html.text key ]) chord ++ [ Html.text said ])
                )
                config.keys
    in
    Html.section [ class "sp", attribute "aria-label" config.label ]
        ((case config.heading of
            "" ->
                []

            heading ->
                [ Html.h1 [ class "sp-heading cds--type-heading-03", id "sp-heading" ] [ Html.text heading ] ]
         )
            ++ [ Html.Keyed.node "div"
                    [ class "sp-box" ]
                    (List.indexedMap (\at item -> ( "context-" ++ String.fromInt at, item )) config.context
                        ++ [ ( "field"
                             , Html.textarea
                                ([ id "start-prompt"
                                 , class "sp-field cds--type-body-02"
                                 , attribute "rows" "1"
                                 , attribute "aria-label" (String.join ": " (List.filter (not << String.isEmpty) [ config.heading, config.label ]))
                                 , attribute "aria-describedby" "sp-announce"
                                 , attribute "placeholder" config.placeholder
                                 , attribute "aria-autocomplete" "list"
                                 , attribute "autocomplete" "off"
                                 , attribute "autocorrect" "off"
                                 , attribute "spellcheck" "false"
                                 , attribute "writingsuggestions" "false"
                                 ]
                                    ++ controls
                                    ++ described
                                    ++ config.field
                                )
                                []
                             )
                           , ( "bar", Html.div [ class "sp-bar" ] (config.tools ++ [ Html.span [ class "sp-spacer" ] [] ] ++ config.send) )
                           ]
                    )
               , Html.p [ class "sp-line cds--type-label-01" ]
                    [ Html.span [ class "sp-state" ] config.state
                    , Html.span [ class "sp-keys" ] keys
                    ]
               ]
            ++ listed
            ++ config.after
            ++ [ announced ]
        )
