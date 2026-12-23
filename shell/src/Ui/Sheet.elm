module Ui.Sheet exposing (Chosen(..), Fact, Git(..), Entry, Key(..), Language, Place, Preview, Row, Sheet, Size(..), Step(..), arrived, connected, detail, entries, field, group, places, preview, row, search, split, standing, steps, view, waiting, wide)

{-| A command's own screen under Home's prompt (board O): compact above the dock, or roomy over Home.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode


{-| The sheet under the prompt, or the roomy dialog over Home.
-}
type Size
    = Compact
    | Roomy


{-| Whether a row is the one Enter acts on.
-}
type Chosen
    = Chosen
    | Unchosen


{-| The keys a sheet answers while focus is inside it.
-}
type Key
    = Escape
    | Enter
    | CommandEnter
    | Tab
    | Up
    | Down


{-| Where a step of work under way stands.
-}
type Step
    = Done
    | Now
    | Ahead


type alias Sheet msg =
    { icon : String
    , title : String
    , said : String
    , size : Size
    , resize : Maybe msg
    , close : msg
    , keys : List ( Key, msg )
    , body : List (Html msg)
    , help : String
    , ask : Maybe msg
    , cancel : msg
    , primary : { label : String, onPress : msg }
    }


type alias Row msg =
    { icon : String, title : String, detail : String, aside : String, chosen : Chosen, onPress : msg, onOpen : msg }


{-| A place at the left of the roomy view: a recent project or a folder.
-}
type alias Place msg =
    { icon : String, title : String, chosen : Chosen, onPress : msg }


{-| How a folder stands in git: a clean repository, one with changes, or no repository.
-}
type Git
    = Clean
    | Changed
    | NoGit


{-| A folder in the roomy view's listing: its name, its git state in words, and when it last changed.
-}
type alias Entry msg =
    { icon : String, name : String, git : String, tone : Git, when : String, chosen : Chosen, onPress : msg, onOpen : msg }


{-| A language of the previewed folder and its share in percent.
-}
type alias Language =
    { name : String, share : Int }


type alias Fact =
    { term : String, value : String }


type alias Preview =
    { title : String, line : String, languages : List Language, facts : List Fact, readme : Maybe { name : String, text : String } }


glyph : String -> Html msg
glyph name =
    Html.node "x-icon" [ property "glyph" (Encode.string name), class "cs-glyph", attribute "aria-hidden" "true" ] []


view : Sheet msg -> List (Html msg)
view sheet =
    let
        help =
            Html.p [ class "cs-help" ] [ Html.text sheet.help ]

        grow =
            Html.span [ class "cs-grow" ] []

        ask =
            Maybe.withDefault [] (Maybe.map (\msg -> [ Html.button [ class "cs-ask", attribute "type" "button", Html.Events.onClick msg ] [ Html.text "Ask an agent instead" ] ]) sheet.ask)

        footer =
            Html.footer [ class "cs-foot" ]
                ((case sheet.size of
                    Compact ->
                        ask ++ [ grow ]

                    Roomy ->
                        help :: grow :: ask
                 )
                    ++ [ cancelOf sheet.cancel
                       , Html.button [ class "cs-primary", attribute "type" "button", Html.Events.onClick sheet.primary.onPress ] [ Html.text sheet.primary.label ]
                       ]
                )
    in
    framed sheet
        (case sheet.size of
            Compact ->
                sheet.body ++ [ help, footer ]

            Roomy ->
                sheet.body ++ [ footer ]
        )


{-| A compact sheet while its work runs: what it does so far, a help line, and only Cancel.
-}
waiting : { icon : String, title : String, said : String, close : msg, keys : List ( Key, msg ), body : List (Html msg), help : String, cancel : msg } -> List (Html msg)
waiting sheet =
    framed { icon = sheet.icon, title = sheet.title, said = sheet.said, size = Compact, resize = Nothing, close = sheet.close, keys = sheet.keys }
        (sheet.body
            ++ [ Html.p [ class "cs-help" ] [ Html.text sheet.help ]
               , Html.footer [ class "cs-foot" ] [ Html.span [ class "cs-grow" ] [], cancelOf sheet.cancel ]
               ]
        )


{-| A compact sheet of a place just reached: what is there, a way to leave it, and the one thing to do next.
-}
arrived : { icon : String, title : String, said : String, close : msg, keys : List ( Key, msg ), body : List (Html msg), help : String, leave : { label : String, onPress : msg }, primary : { label : String, onPress : msg } } -> List (Html msg)
arrived sheet =
    framed { icon = sheet.icon, title = sheet.title, said = sheet.said, size = Compact, resize = Nothing, close = sheet.close, keys = sheet.keys }
        (sheet.body
            ++ [ Html.p [ class "cs-help" ] [ Html.text sheet.help ]
               , Html.footer [ class "cs-foot" ]
                    [ Html.span [ class "cs-grow" ] []
                    , Html.button [ class "cs-secondary", attribute "type" "button", Html.Events.onClick sheet.leave.onPress ] [ Html.text sheet.leave.label ]
                    , Html.button [ class "cs-primary", attribute "type" "button", Html.Events.onClick sheet.primary.onPress ] [ Html.text sheet.primary.label ]
                    ]
               ]
        )


{-| A line that says how something stands and is not pressed.
-}
standing : { icon : String, title : String, detail : String, aside : String, chosen : Step } -> Html msg
standing config =
    Html.div [ class "cs-row" ]
        [ glyph config.icon
        , Html.span [ class "cs-row-t" ] [ Html.b [] [ Html.text config.title ], Html.small [] [ Html.text config.detail ] ]
        , Html.span
            [ class
                (case config.chosen of
                    Done ->
                        "cs-row-x cs-ok"

                    _ ->
                        "cs-row-x"
                )
            ]
            [ Html.text config.aside ]
        ]


cancelOf : msg -> Html msg
cancelOf msg =
    Html.button [ class "cs-secondary", attribute "type" "button", Html.Events.onClick msg ] [ Html.text "Cancel" ]


framed : { a | icon : String, title : String, said : String, size : Size, resize : Maybe msg, close : msg, keys : List ( Key, msg ) } -> List (Html msg) -> List (Html msg)
framed sheet inside =
    let
        said =
            Html.p [ class "cs-say", attribute "role" "status" ] [ glyph "chat", Html.span [] [ Html.text sheet.said ] ]

        keyed =
            Html.Events.preventDefaultOn "keydown"
                (Decode.map3
                    (\key command shift ->
                        case ( key, command, shift ) of
                            ( "Escape", _, _ ) ->
                                Just Escape

                            ( "Enter", True, _ ) ->
                                Just CommandEnter

                            ( "Enter", False, _ ) ->
                                Just Enter

                            ( "Tab", _, False ) ->
                                Just Tab

                            ( "ArrowUp", _, _ ) ->
                                Just Up

                            ( "ArrowDown", _, _ ) ->
                                Just Down

                            _ ->
                                Nothing
                    )
                    (Decode.field "key" Decode.string)
                    (Decode.map2 (||) (Decode.field "metaKey" Decode.bool) (Decode.field "ctrlKey" Decode.bool))
                    (Decode.field "shiftKey" Decode.bool)
                    |> Decode.andThen
                        (\pressed ->
                            Maybe.withDefault (Decode.fail "not a sheet key")
                                (Maybe.map (\msg -> Decode.succeed ( msg, True ))
                                    (Maybe.andThen (\key -> List.head (List.filterMap (\( wanted, msg ) -> if wanted == key then Just msg else Nothing) sheet.keys)) pressed)
                                )
                        )
                )

        resize =
            Maybe.withDefault []
                (Maybe.map
                    (\msg ->
                        [ Html.button
                            [ class
                                (case sheet.size of
                                    Compact ->
                                        "cs-x cs-expand"

                                    Roomy ->
                                        "cs-x cs-collapse"
                                )
                            , attribute "type" "button"
                            , attribute "aria-label"
                                (case sheet.size of
                                    Compact ->
                                        "Larger view (⌘↩)"

                                    Roomy ->
                                        "Smaller view (⌘↩)"
                                )
                            , Html.Events.onClick msg
                            ]
                            [ Html.span [ class "cs-mask", attribute "aria-hidden" "true" ] [] ]
                        ]
                    )
                    sheet.resize
                )

        header =
            Html.header [ class "cs-head" ]
                ([ glyph sheet.icon, Html.h2 [] [ Html.text sheet.title ] ]
                    ++ resize
                    ++ [ Html.button [ class "cs-x", attribute "type" "button", attribute "aria-label" "Close", Html.Events.onClick sheet.close ] [ glyph "close" ] ]
                )
    in
    case sheet.size of
        Compact ->
            [ said
            , Html.section [ class "cs-sheet", attribute "role" "dialog", attribute "aria-label" sheet.title, keyed ]
                (header :: inside)
            ]

        Roomy ->
            [ Html.div [ class "cs-scrim", Html.Events.onClick sheet.close ] []
            , Html.section [ class "cs-sheet cs-roomy", attribute "role" "dialog", attribute "aria-modal" "true", attribute "aria-label" sheet.title, keyed ]
                (header :: said :: inside)
            ]


field : { id : String, label : String, value : String, placeholder : String, onInput : String -> msg } -> Html msg
field config =
    Html.div [ class "cs-field" ]
        [ Html.label [ attribute "for" config.id ] [ Html.text config.label ]
        , Html.input
            [ id config.id
            , attribute "placeholder" config.placeholder
            , attribute "autocomplete" "off"
            , attribute "spellcheck" "false"
            , property "value" (Encode.string config.value)
            , Html.Events.onInput config.onInput
            ]
            []
        ]


group : String -> List (Html msg) -> Html msg
group title rows =
    Html.div [ class "cs-group" ] (Html.h3 [] [ Html.text title ] :: rows)


chosenClass : String -> Chosen -> String
chosenClass base chosen =
    case chosen of
        Chosen ->
            base ++ " cs-on"

        Unchosen ->
            base


row : Row msg -> Html msg
row config =
    rowWith "cs-row-x" config


{-| A row whose aside says it is already connected, in the success tone.
-}
connected : Row msg -> Html msg
connected config =
    rowWith "cs-row-x cs-ok" config


rowWith : String -> Row msg -> Html msg
rowWith aside config =
    Html.button
        [ class (chosenClass "cs-row" config.chosen)
        , attribute "type" "button"
        , attribute "aria-current"
            (case config.chosen of
                Chosen ->
                    "true"

                Unchosen ->
                    "false"
            )
        , Html.Events.onClick config.onPress
        , Html.Events.onDoubleClick config.onOpen
        ]
        [ glyph config.icon
        , Html.span [ class "cs-row-t" ] [ Html.b [] [ Html.text config.title ], Html.small [] [ Html.text config.detail ] ]
        , Html.span [ class aside ] [ Html.text config.aside ]
        ]


steps : List { step : Step, text : String, aside : String } -> Html msg
steps shown =
    Html.ol [ class "cs-steps" ]
        (List.map
            (\one ->
                Html.li
                    [ class
                        (case one.step of
                            Done ->
                                "cs-step cs-done"

                            Now ->
                                "cs-step cs-now"

                            Ahead ->
                                "cs-step"
                        )
                    , attribute "aria-current"
                        (case one.step of
                            Now ->
                                "step"

                            Done ->
                                "false"

                            Ahead ->
                                "false"
                        )
                    ]
                    [ Html.span [ class "cs-dot", attribute "aria-hidden" "true" ] []
                    , Html.span [ class "cs-step-t" ] [ Html.text one.text ]
                    , Html.small [] [ Html.text one.aside ]
                    ]
            )
            shown
        )


{-| A field to narrow a list by, its label read only by screen readers.
-}
search : { id : String, label : String, value : String, onInput : String -> msg } -> Html msg
search config =
    Html.div [ class "cs-field" ]
        [ Html.label [ attribute "for" config.id, class "cs-sr" ] [ Html.text config.label ]
        , Html.input
            [ id config.id
            , attribute "placeholder" config.label
            , attribute "autocomplete" "off"
            , attribute "spellcheck" "false"
            , property "value" (Encode.string config.value)
            , Html.Events.onInput config.onInput
            ]
            []
        ]


{-| The roomy view of a list and the chosen item's detail: the list at the left, the detail beside it.
-}
split : { label : String, side : List (Html msg), detail : List (Html msg) } -> Html msg
split parts =
    Html.div [ class "cs-wide cs-split" ]
        [ Html.nav [ class "cs-side", attribute "aria-label" parts.label ] parts.side
        , Html.aside [ class "cs-preview cs-detail" ] parts.detail
        ]


detail : { title : String, line : String, facts : List Fact, groups : List (Html msg) } -> List (Html msg)
detail shown =
    [ Html.h3 [ class "cs-preview-title" ] [ Html.text shown.title ]
    , Html.p [ class "cs-preview-line" ] [ Html.text shown.line ]
    , Html.dl [ class "cs-facts" ] (List.concatMap (\fact -> [ Html.dt [] [ Html.text fact.term ], Html.dd [] [ Html.text fact.value ] ]) shown.facts)
    ]
        ++ shown.groups


places : List ( String, List (Place msg) ) -> Html msg
places groups =
    Html.nav [ class "cs-side", attribute "aria-label" "Places" ]
        (List.map
            (\( title, rows ) ->
                Html.div [ class "cs-group" ]
                    (Html.h3 [] [ Html.text title ]
                        :: List.map
                            (\place ->
                                Html.button [ class (chosenClass "cs-place" place.chosen), attribute "type" "button", Html.Events.onClick place.onPress ]
                                    [ glyph place.icon, Html.span [] [ Html.text place.title ] ]
                            )
                            rows
                    )
            )
            (List.filter (\( _, rows ) -> not (List.isEmpty rows)) groups)
        )


entries : { label : String, status : Maybe String, rows : List (Entry msg) } -> Html msg
entries listing =
    Html.div [ class "cs-list", attribute "role" "table", attribute "aria-label" listing.label ]
        (Html.div [ class "cs-entry cs-entry-head", attribute "role" "row" ]
            [ Html.span [ attribute "role" "columnheader" ] [ Html.text "Name" ]
            , Html.span [ attribute "role" "columnheader" ] [ Html.text "Git" ]
            , Html.span [ attribute "role" "columnheader" ] [ Html.text "Changed" ]
            ]
            :: List.map
                (\entry ->
                    Html.button
                        [ class (chosenClass "cs-entry" entry.chosen)
                        , attribute "type" "button"
                        , attribute "role" "row"
                        , attribute "aria-current"
                            (case entry.chosen of
                                Chosen ->
                                    "true"

                                Unchosen ->
                                    "false"
                            )
                        , Html.Events.onClick entry.onPress
                        , Html.Events.onDoubleClick entry.onOpen
                        ]
                        [ Html.span [ attribute "role" "cell", class "cs-name" ] [ glyph entry.icon, Html.span [] [ Html.text entry.name ] ]
                        , Html.span
                            [ attribute "role" "cell"
                            , class
                                (case entry.tone of
                                    Clean ->
                                        "cs-git"

                                    Changed ->
                                        "cs-git cs-changed"

                                    NoGit ->
                                        "cs-git cs-nogit"
                                )
                            ]
                            [ Html.text entry.git ]
                        , Html.span [ attribute "role" "cell", class "cs-when" ] [ Html.text entry.when ]
                        ]
                )
                listing.rows
            ++ Maybe.withDefault [] (Maybe.map (\status -> [ Html.p [ class "cs-help cs-status" ] [ Html.text status ] ]) listing.status)
        )


preview : Maybe Preview -> Html msg
preview shown =
    Html.aside [ class "cs-preview", attribute "aria-label" (Maybe.withDefault "Preview" (Maybe.map .title shown)) ]
        (Maybe.withDefault []
            (Maybe.map
                (\folder ->
                    [ Html.h3 [ class "cs-preview-title" ] [ Html.text folder.title ]
                    , Html.p [ class "cs-preview-line" ] [ Html.text folder.line ]
                    ]
                        ++ (case folder.languages of
                                [] ->
                                    []

                                languages ->
                                    [ Html.div [ class "cs-langs", attribute "aria-hidden" "true" ]
                                        (List.indexedMap (\at language -> Html.span [ class ("cs-lang-" ++ String.fromInt (modBy 6 at)), attribute "style" ("flex:" ++ String.fromInt (max 1 language.share)) ] []) languages)
                                    , Html.p [ class "cs-lang-names" ]
                                        (List.indexedMap (\at language -> Html.span [] [ Html.i [ class ("cs-lang-" ++ String.fromInt (modBy 6 at)) ] [], Html.text (language.name ++ " " ++ String.fromInt language.share ++ "%") ]) languages)
                                    ]
                           )
                        ++ [ Html.dl [ class "cs-facts" ] (List.concatMap (\fact -> [ Html.dt [] [ Html.text fact.term ], Html.dd [] [ Html.text fact.value ] ]) folder.facts) ]
                        ++ Maybe.withDefault [] (Maybe.map (\readme -> [ Html.div [ class "cs-readme" ] [ Html.span [] [ Html.text readme.name ], Html.pre [] [ Html.text readme.text ] ] ]) folder.readme)
                )
                shown
            )
        )


wide : List (Html msg) -> Html msg
wide children =
    Html.div [ class "cs-wide" ] children
