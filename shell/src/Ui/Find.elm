module Ui.Find exposing (Aside(..), Group, Key(..), Row, form, inputId, optionId, view, waiting)

{-| The search window (board Q, `Search.dc.html`): one field over groups of rows, centred on a desktop and the whole screen on a phone.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode


{-| What a row says at its end: nothing, words, the keys that do the same, that it waits for the person, that it is connected, or how long ago it was.
-}
type Aside
    = Quiet
    | Said String
    | Keys String
    | Needs
    | Good String
    | Since Float


type alias Row msg =
    { key : String, icon : String, title : String, detail : String, aside : Aside, onPress : msg }


type alias Group msg =
    { title : String, rows : List (Row msg) }


{-| A key the field gives to the list under it.
-}
type Key
    = Down
    | Up
    | Enter
    | NextGroup
    | PreviousGroup


inputId : String
inputId =
    "file-search"


optionId : String -> String
optionId key =
    "fd-row-" ++ key


framed : { name : String, label : String, onClose : msg } -> List (Html msg) -> Html msg
framed config parts =
    Html.div [ class "fd-layer" ]
        [ Html.div [ class "fd-scrim", Html.Events.onClick config.onClose ] []
        , Html.section
            [ id config.name
            , class "fd"
            , attribute "role" "dialog"
            , attribute "aria-modal" "true"
            , attribute "aria-label" config.label
            , Html.Events.on "keyup"
                (Decode.field "key" Decode.string
                    |> Decode.andThen
                        (\key ->
                            if key == "Escape" then
                                Decode.succeed config.onClose

                            else
                                Decode.fail key
                        )
                )
            ]
            parts
        ]


leaving : msg -> List (Html msg)
leaving onClose =
    [ Html.kbd [ class "fd-kbd" ] [ Html.text "Esc" ]
    , Html.button [ class "fd-cancel", attribute "type" "button", Html.Events.onClick onClose ] [ Html.text "Cancel" ]
    ]


view : { hint : String, words : String, chosen : Maybe String, said : Maybe String, groups : List (Group msg), onWords : String -> msg, onKey : Key -> msg, onClose : msg } -> Html msg
view config =
    let
        keyed =
            Html.Events.preventDefaultOn "keydown"
                (Decode.map3 (\key shifted composing -> ( key, shifted, composing ))
                    (Decode.field "key" Decode.string)
                    (Decode.oneOf [ Decode.field "shiftKey" Decode.bool, Decode.succeed False ])
                    (Decode.oneOf [ Decode.field "isComposing" Decode.bool, Decode.succeed False ])
                    |> Decode.andThen
                        (\press ->
                            case press of
                                ( "Enter", _, False ) ->
                                    Decode.succeed ( config.onKey Enter, True )

                                ( "ArrowDown", _, False ) ->
                                    Decode.succeed ( config.onKey Down, True )

                                ( "ArrowUp", _, False ) ->
                                    Decode.succeed ( config.onKey Up, True )

                                ( "Tab", False, _ ) ->
                                    Decode.succeed ( config.onKey NextGroup, True )

                                ( "Tab", True, _ ) ->
                                    Decode.succeed ( config.onKey PreviousGroup, True )

                                ( key, _, _ ) ->
                                    Decode.fail key
                        )
                )

        aside shown =
            case shown of
                Quiet ->
                    []

                Said words ->
                    [ Html.span [ class "fd-row-x" ] [ Html.text words ] ]

                Keys keys ->
                    if String.isEmpty keys then
                        []

                    else
                        [ Html.span [ class "fd-row-x fd-keys" ] [ Html.text keys ] ]

                Needs ->
                    [ Html.span [ class "fd-row-x fd-need" ] [ Html.text "Needs you" ] ]

                Good words ->
                    [ Html.span [ class "fd-row-x fd-good" ] [ Html.text words ] ]

                Since at ->
                    [ Html.node "x-since" [ class "fd-row-x", attribute "start" (String.fromFloat at), attribute "kind" "ago" ] [] ]

        row one =
            let
                ( classes, selected ) =
                    if config.chosen == Just one.key then
                        ( "fd-row fd-on", "true" )

                    else
                        ( "fd-row", "false" )
            in
            Html.div
                [ class classes
                , id (optionId one.key)
                , attribute "role" "option"
                , attribute "aria-selected" selected
                , attribute "data-find" one.key
                , Html.Events.onClick one.onPress
                ]
                (Html.node "x-icon" [ property "glyph" (Encode.string one.icon), class "fd-glyph", attribute "aria-hidden" "true" ] []
                    :: Html.span [ class "fd-row-t" ]
                        (Html.b [] [ Html.text one.title ]
                            :: (if String.isEmpty one.detail then
                                    []

                                else
                                    [ Html.small [] [ Html.text one.detail ] ]
                               )
                        )
                    :: aside one.aside
                )

        group one =
            Html.div [ class "fd-group", attribute "role" "group", attribute "aria-label" one.title ]
                (Html.h3 [ attribute "aria-hidden" "true" ] [ Html.text one.title ] :: List.map row one.rows)
    in
    framed { name = "finder", label = "Search", onClose = config.onClose }
        [ Html.div [ class "fd-head" ]
            (Html.input
                [ id inputId
                , attribute "type" "text"
                , attribute "role" "combobox"
                , attribute "aria-label" "Search"
                , attribute "aria-expanded" "true"
                , attribute "aria-controls" "fd-list"
                , attribute "aria-activedescendant" (Maybe.withDefault "" (Maybe.map optionId config.chosen))
                , attribute "placeholder" config.hint
                , attribute "autocomplete" "off"
                , attribute "autocorrect" "off"
                , attribute "autocapitalize" "off"
                , attribute "spellcheck" "false"
                , property "value" (Encode.string config.words)
                , Html.Events.onInput config.onWords
                , keyed
                ]
                []
                :: leaving config.onClose
            )
        , Html.div [ class "fd-list", id "fd-list", attribute "role" "listbox", attribute "aria-label" "Results" ]
            (Maybe.withDefault [] (Maybe.map (\words -> [ Html.p [ class "fd-none", attribute "role" "status" ] [ Html.text words ] ]) config.said)
                ++ List.map group config.groups
            )
        , Html.div [ class "fd-foot", attribute "aria-hidden" "true" ]
            [ Html.span [] [ Html.text "↑↓ choose" ], Html.span [] [ Html.text "↵ open" ], Html.span [] [ Html.text "⇥ next group" ] ]
        ]


{-| The same window asking for what one tool needs, its actions at the foot.
-}
form : { name : String, title : String, onClose : msg, body : List (Html msg), acts : List (Html msg) } -> Html msg
form config =
    framed { name = config.name, label = config.title, onClose = config.onClose }
        [ Html.div [ class "fd-head" ] (Html.h2 [] [ Html.text config.title ] :: leaving config.onClose)
        , Html.div [ class "fd-body" ] config.body
        , Html.div [ class "fd-acts" ] config.acts
        ]


waiting : msg -> List (Html msg) -> Html msg
waiting onClose body =
    framed { name = "finder-loading", label = "Search", onClose = onClose }
        [ Html.div [ class "fd-head" ] (Html.h2 [] [ Html.text "Search" ] :: leaving onClose)
        , Html.div [ class "fd-body", attribute "aria-busy" "true" ] body
        ]
