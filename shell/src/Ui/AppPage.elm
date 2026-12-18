module Ui.AppPage exposing (Action, Ask, Connect, Fact, First(..), Joined(..), Meta(..), Press(..), Right(..), Row, Screen, SignIn(..), Tone(..), Weight(..), connect, connected, page)

{-| Board N (docs/design/mockups/AppPage.dc.html): a Store app's page, connecting it, and its first screen once connected, styled in home.css under `ap-`.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property, src)
import Html.Events
import Json.Encode


{-| The colour of a row's dot and pill: review, failed, running, passed, or quiet.
-}
type Tone
    = Green
    | Red
    | Blue
    | Purple
    | Gray


{-| What a row shows at its right: a pill, a muted note, or nothing.
-}
type Right
    = Pill String
    | Note String
    | Bare


type alias Row =
    { tone : Tone, title : String, under : Maybe String, right : Right }


type alias Screen =
    { caption : String, rows : List Row }


{-| Something to ask an agent, with what it reaches ("Reads", "Asks you before it writes").
-}
type alias Ask msg =
    { words : String, reach : String, onAsk : msg }


type alias Fact =
    { title : String, says : String }


{-| A word under the app's name: its seal when a store vouches for it, or a plain word.
-}
type Meta
    = Verified String
    | Plain String


{-| How loud a page's action is.
-}
type Weight
    = Primary
    | Secondary
    | Quiet


type alias Action msg =
    { label : String, slot : String, weight : Weight, onPress : msg }


{-| Whether the Connect button takes a press now, waits for something to be typed, or is working.
-}
type Press msg
    = Can msg
    | Cannot
    | Busy String


{-| Signing in on the service's site: not started (its address once the server gave it), or waiting for the browser.
-}
type SignIn msg
    = NotStarted { url : Maybe String, onStart : msg }
    | Waiting { host : String, onCancel : msg }


{-| How the app connects: a token made on a site, values typed in, signing in on the service's site, or the person's own sign-in on this machine.
-}
type Joined msg
    = Token { site : String, link : Maybe String, placeholder : String, value : String, onInput : String -> msg, press : Press msg }
    | Fields { fields : List { label : String, placeholder : String, value : String, onInput : String -> msg }, press : Press msg }
    | SignInWith { service : String, signIn : SignIn msg }
    | OwnSignIn String


type alias Connect msg =
    { icon : Maybe String, title : String, promise : String, reach : List String, joined : Joined msg, problem : Maybe String }


{-| What the connected app shows at its left: rows from its server, its own surface, rows on their way, or why there are none.
-}
type First
    = Rows { title : String, count : String, rows : List Row }
    | Surface String
    | Coming
    | Unavailable String


icon : Int -> String -> Maybe String -> Html msg
icon size title source =
    case source of
        Just image ->
            Html.img [ class ("ap-icon ap-icon-" ++ String.fromInt size), src image, attribute "alt" "", Html.Attributes.width size, Html.Attributes.height size ] []

        Nothing ->
            Html.span [ class ("ap-icon ap-icon-letters ap-icon-" ++ String.fromInt size), attribute "aria-hidden" "true" ] [ Html.text (String.left 2 title) ]


toneName : Tone -> String
toneName tone =
    case tone of
        Green ->
            "green"

        Red ->
            "red"

        Blue ->
            "blue"

        Purple ->
            "purple"

        Gray ->
            "gray"


row : Row -> Html msg
row shown =
    Html.div [ class "ap-row" ]
        [ Html.span [ class ("ap-dot ap-dot-" ++ toneName shown.tone), attribute "aria-hidden" "true" ] []
        , Html.div [ class "ap-row-main" ]
            (Html.div [ class "ap-row-title" ] [ Html.text shown.title ]
                :: Maybe.withDefault [] (Maybe.map (\under -> [ Html.div [ class "ap-muted" ] [ Html.text under ] ]) shown.under)
            )
        , case shown.right of
            Pill word ->
                Html.span [ class ("ap-pill ap-pill-" ++ toneName shown.tone) ] [ Html.text word ]

            Note word ->
                Html.span [ class "ap-muted" ] [ Html.text word ]

            Bare ->
                Html.text ""
        ]


asking : Ask msg -> Html msg
asking ask =
    Html.button [ class "ap-ask", attribute "type" "button", Html.Events.onClick ask.onAsk ]
        [ Html.q [] [ Html.text ask.words ], Html.small [] [ Html.text ask.reach ] ]


label : String -> Html msg
label words =
    Html.h3 [ class "ap-label" ] [ Html.text words ]


page : { app : String, icon : Maybe String, title : String, promise : String, meta : List Meta, actions : List (Action msg), above : List (Html msg), screens : List Screen, asks : List (Ask msg), facts : List Fact } -> Html msg
page shown =
    let
        pressed : Action msg -> Html msg
        pressed action =
            Html.button
                [ class
                    (case action.weight of
                        Primary ->
                            "ap-press"

                        Secondary ->
                            "ap-press ap-press-second"

                        Quiet ->
                            "ap-press ap-press-quiet"
                    )
                , attribute "type" "button"
                , attribute "data-store" action.slot
                , Html.Events.onClick action.onPress
                ]
                [ Html.text action.label ]
    in
    Html.div [ class "ap-wrap", id "store-page", attribute "data-app" shown.app ]
        (shown.above
            ++ [ Html.section [ class "ap-hero" ]
                    [ icon 96 shown.title shown.icon
                    , Html.div [ class "ap-hero-words" ]
                        [ Html.h2 [] [ Html.text shown.title ]
                        , Html.p [ class "ap-promise" ] [ Html.text shown.promise ]
                        , Html.div [ class "ap-meta" ]
                            (List.map
                                (\meta ->
                                    case meta of
                                        Verified words ->
                                            Html.span [ class "ap-verified" ] [ Html.text ("✓ Verified · " ++ words) ]

                                        Plain words ->
                                            Html.span [] [ Html.text words ]
                                )
                                shown.meta
                            )
                        ]
                    , Html.div [ class "ap-cta" ] (List.map pressed shown.actions)
                    ]
               ]
            ++ (case shown.screens of
                    [] ->
                        []

                    screens ->
                        [ label "ITS SCREENS"
                        , Html.div [ class "ap-shots" ]
                            (List.map (\screen -> Html.div [ class "ap-shot" ] (Html.div [ class "ap-caption" ] [ Html.text screen.caption ] :: List.map row screen.rows)) screens)
                        ]
               )
            ++ [ label "ASK AN AGENT"
               , Html.div [ class "ap-asks" ] (List.map asking shown.asks)
               , label "SAFE BY DESIGN"
               , Html.div [ class "ap-facts" ] (List.map (\fact -> Html.div [ class "ap-fact" ] [ Html.b [] [ Html.text fact.title ], Html.span [] [ Html.text fact.says ] ]) shown.facts)
               ]
        )


connect : Connect msg -> Html msg
connect shown =
    let
        button press words =
            case press of
                Can message ->
                    Html.button [ id "ap-connect", class "ap-press ap-whole", attribute "type" "button", Html.Events.onClick message ] [ Html.text words ]

                Cannot ->
                    Html.button [ id "ap-connect", class "ap-press ap-whole", attribute "type" "button", attribute "disabled" "" ] [ Html.text words ]

                Busy doing ->
                    Html.button [ id "ap-connect", class "ap-press ap-whole", attribute "type" "button", attribute "aria-busy" "true" ] [ spinner, Html.text doing ]

        spinner =
            Html.span [ class "ap-spinner", attribute "aria-hidden" "true" ] []

        number press at =
            case press of
                Cannot ->
                    Html.span [ class "ap-step" ] [ Html.text (String.fromInt at) ]

                _ ->
                    Html.span [ class "ap-step ap-step-done" ] [ Html.text "✓" ]

        field value placeholder onInput slot =
            Html.input
                [ id slot
                , class "ap-field"
                , attribute "type" "password"
                , attribute "autocomplete" "off"
                , attribute "spellcheck" "false"
                , attribute "placeholder" placeholder
                , property "value" (Json.Encode.string value)
                , Html.Events.onInput onInput
                ]
                []

        reach =
            Html.div [ class "ap-scope" ] [ Html.b [] [ Html.text (shown.title ++ " will be able to") ], Html.ul [] (List.map (\line -> Html.li [] [ Html.text line ]) shown.reach) ]

        small words =
            Html.p [ class "ap-small" ] words

        problem =
            Maybe.withDefault [] (Maybe.map (\words -> [ Html.p [ class "ap-problem", attribute "role" "alert" ] [ Html.text words ] ]) shown.problem)

        steps =
            case shown.joined of
                Token token ->
                    [ Html.ol [ class "ap-steps" ]
                        [ Html.li []
                            [ number token.press 1
                            , Html.div []
                                (Html.text ("Create a token on " ++ token.site ++ ". The permissions are already filled in.")
                                    :: Maybe.withDefault []
                                        (Maybe.map
                                            (\link -> [ Html.div [ class "ap-gap" ] [ Html.a [ id "ap-open-site", class "ap-press ap-press-second", attribute "href" link, attribute "target" "_blank", attribute "rel" "noopener" ] [ Html.text ("Open " ++ token.site ++ " ↗") ] ] ])
                                            token.link
                                        )
                                )
                            ]
                        , Html.li [] [ Html.span [ class "ap-step" ] [ Html.text "2" ], Html.div [] [ Html.text "Paste it here.", field token.value token.placeholder token.onInput "ap-token" ] ]
                        ]
                    , reach
                    , button token.press "Connect"
                    ]
                        ++ problem
                        ++ [ small [ Html.text "The token stays in this app’s folder on this Mac. Remove it any time in Settings." ] ]

                Fields fields ->
                    [ Html.ol [ class "ap-steps" ]
                        (List.indexedMap
                            (\at each -> Html.li [] [ Html.span [ class "ap-step" ] [ Html.text (String.fromInt (at + 1)) ], Html.div [] [ Html.text each.label, field each.value each.placeholder each.onInput ("ap-field-" ++ String.fromInt (at + 1)) ] ])
                            fields.fields
                        )
                    , reach
                    , button fields.press "Connect"
                    ]
                        ++ problem
                        ++ [ small [ Html.text "What you type stays in this app’s folder on this Mac. Remove it any time in Settings." ] ]

                SignInWith signing ->
                    reach
                        :: (case signing.signIn of
                                NotStarted { url, onStart } ->
                                    case url of
                                        Just address ->
                                            Html.a [ id "ap-connect", class "ap-press ap-whole", attribute "href" address, attribute "target" "_blank", attribute "rel" "noopener", Html.Events.onClick onStart ] [ Html.text ("Sign in with " ++ signing.service) ]

                                        Nothing ->
                                            button (Busy ("Reaching " ++ signing.service ++ "…")) ""

                                Waiting _ ->
                                    button (Busy "Finish signing in in your browser") ""
                           )
                        :: problem
                        ++ [ case signing.signIn of
                                NotStarted _ ->
                                    small [ Html.text (signing.service ++ " opens in your browser. The token it gives stays on this Mac.") ]

                                Waiting { host, onCancel } ->
                                    small [ Html.text ("Waiting for " ++ host ++ " · "), Html.button [ id "ap-cancel", class "ap-ghost", attribute "type" "button", Html.Events.onClick onCancel ] [ Html.text "Cancel" ] ]
                           ]

                OwnSignIn how ->
                    [ reach, small [ Html.text how ] ] ++ problem
    in
    Html.div [ class "ap-connect", id "ap-connect-page" ]
        (icon 64 shown.title shown.icon
            :: Html.h2 [] [ Html.text ("Connect " ++ shown.title) ]
            :: Html.p [] [ Html.text shown.promise ]
            :: steps
        )


connected : { title : String, feeds : Maybe String, first : First, asks : List (Ask msg) } -> Html msg
connected shown =
    Html.div
        [ class
            (case shown.first of
                Surface _ ->
                    "ap-wrap ap-connected ap-wide"

                _ ->
                    "ap-wrap ap-connected"
            )
        , id "ap-connected"
        ]
        [ Html.div [ class "ap-banner", attribute "role" "status" ]
            [ Html.text "✓"
            , Html.div []
                [ Html.b [] [ Html.text (shown.title ++ " is connected.") ]
                , Html.text " "
                , Html.span [] [ Html.text (Maybe.withDefault "Ask an agent about it in any chat." (Maybe.map (\feeds -> feeds ++ " now arrive in Waiting for you.") shown.feeds)) ]
                ]
            ]
        , Html.div [ class "ap-cols" ]
            [ case shown.first of
                Rows rows ->
                    Html.div [ class "ap-list", id "ap-first" ]
                        (Html.div [ class "ap-list-head" ] [ Html.b [] [ Html.text rows.title ], Html.span [ class "ap-muted" ] [ Html.text rows.count ] ]
                            :: (case rows.rows of
                                    [] ->
                                        [ Html.p [ class "ap-list-empty ap-muted" ] [ Html.text "Nothing here right now." ] ]

                                    some ->
                                        List.map row some
                               )
                        )

                Surface key ->
                    Html.node "x-slot" [ attribute "surface" key, class "wb-slot ap-surface" ] []

                Coming ->
                    Html.div [ class "ap-list", id "ap-first", attribute "aria-busy" "true" ] [ Html.div [ class "ap-list-head" ] [ Html.b [] [ Html.text "Asking…" ] ] ]

                Unavailable why ->
                    Html.div [ class "ap-list", id "ap-first" ] [ Html.p [ class "ap-list-empty ap-muted" ] [ Html.text why ] ]
            , Html.div [ class "ap-side" ] (Html.h3 [ class "ap-label ap-label-first" ] [ Html.text "ASK AN AGENT" ] :: List.map asking shown.asks)
            ]
        ]
