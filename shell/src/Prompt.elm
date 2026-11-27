module Prompt exposing (Completion, Group, Showing(..), view)

{-| The start prompt: a greeting, one wide field to begin with, what the field completes to, and one quiet line under it. A project's start surface draws it for a goal; the start surface with no project open draws it for a project to open.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id)
import Html.Events
import Json.Decode as Decode
import Widget


type alias Completion msg =
    { key : String, icon : String, title : String, detail : String, chord : List String, chosen : msg }


type alias Group msg =
    { label : String, rows : List (Completion msg) }


{-| When the completions show: only while the prompt has the focus (what an empty field suggests), or whenever there are some (answers to what was typed).
-}
type Showing
    = OnFocus
    | Steadily


view :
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
    -> Html msg
view config =
    let
        rows =
            List.concatMap .rows config.completions.groups

        optionId at =
            "sp-option-" ++ String.fromInt at

        option at row =
            Html.div
                [ class
                    (if config.completions.active == Just at then
                        "sp-option sp-option--active"

                     else
                        "sp-option"
                    )
                , id (optionId at)
                , attribute "role" "option"
                , attribute "data-key" row.key
                , attribute "aria-selected"
                    (if config.completions.active == Just at then
                        "true"

                     else
                        "false"
                    )
                , Html.Events.preventDefaultOn "mousedown" (Decode.succeed ( row.chosen, True ))
                ]
                [ Widget.icon row.icon [ class "sp-option-icon" ]
                , Html.span [ class "sp-option-title cds--type-body-compact-01" ] [ Html.text row.title ]
                , Html.span [ class "sp-option-detail cds--type-label-01" ] [ Html.text row.detail ]
                , Html.span [ class "sp-option-chord" ] (List.map (\key -> Html.kbd [ class "wb-key cds--type-label-01" ] [ Html.text key ]) row.chord)
                ]

        ( _, groups ) =
            List.foldl
                (\group ( offset, built ) ->
                    ( offset + List.length group.rows
                    , built
                        ++ [ Html.div [ class "sp-group", attribute "role" "group", attribute "aria-label" group.label ]
                                (Html.div [ class "sp-group-label cds--type-label-01", attribute "aria-hidden" "true" ] [ Html.text group.label ]
                                    :: List.indexedMap (\at row -> option (offset + at) row) group.rows
                                )
                           ]
                    )
                )
                ( 0, [] )
                config.completions.groups

        showing =
            case config.completions.showing of
                OnFocus ->
                    "sp-completions sp-completions--on-focus"

                Steadily ->
                    "sp-completions"

        listed =
            case rows of
                [] ->
                    []

                _ ->
                    [ Html.div [ class showing, id "sp-completions", attribute "role" "listbox", attribute "aria-label" config.label ] groups ]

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
                [ Html.h1 [ class "sp-heading cds--type-heading-03" ] [ Html.text heading ] ]
         )
            ++ [ Html.div [ class "sp-box" ]
                    (config.context
                        ++ [ Html.textarea
                                ([ id "start-prompt"
                                 , class "sp-field cds--type-body-02"
                                 , attribute "rows" "1"
                                 , attribute "aria-label" config.label
                                 , attribute "placeholder" config.placeholder
                                 , attribute "aria-controls" "sp-completions"
                                 , attribute "aria-autocomplete" "list"
                                 , attribute "autocomplete" "off"
                                 , attribute "spellcheck" "false"
                                 ]
                                    ++ described
                                    ++ config.field
                                )
                                []
                           , Html.div [ class "sp-bar" ] (config.tools ++ [ Html.span [ class "sp-spacer" ] [] ] ++ config.send)
                           ]
                    )
               ]
            ++ listed
            ++ config.after
            ++ [ Html.p [ class "sp-line cds--type-label-01" ]
                    [ Html.span [ class "sp-state" ] config.state
                    , Html.span [ class "sp-keys" ] keys
                    ]
               ]
        )
