module Ui.ModelSettings exposing (Event(..), Model, Origin(..), changed, chip, chosen, closed, empty, form, picker, refused, saved, update)

import Html exposing (Html)
import Html.Attributes exposing (attribute, checked, class, disabled, id, name, selected, type_, value)
import Html.Events exposing (on, onClick, onInput, onSubmit)
import Json.Decode as Decode
import Protocol exposing (ConfiguredModel(..), ModelKey(..), ProjectModels, SessionRef)


type Origin
    = FromHome
    | FromChats


type Provider
    = Codex
    | Claude
    | Anthropic
    | Replay


type Screen
    = Closed
    | Settings { origin : Origin, choice : ConfiguredModel, key : String, phase : EditPhase }
    | Picking SessionRef (Maybe String)


type EditPhase
    = Reading
    | Drafting (Maybe String)
    | Saving


type alias Model =
    { current : Maybe ProjectModels, choices : List ( SessionRef, Maybe ConfiguredModel ), screen : Screen }


type Event
    = Open Origin
    | PickIn (Maybe SessionRef)
    | Close
    | ProviderPicked Provider
    | ModelPicked String
    | EffortPicked String
    | KeyEntered String
    | ReplayEntered String
    | Save
    | Use SessionRef (Maybe ConfiguredModel)


empty : Model
empty =
    { current = Nothing, choices = [], screen = Closed }


closed : Model -> Maybe Origin
closed model =
    case model.screen of
        Closed ->
            Nothing

        Settings edit ->
            Just edit.origin

        Picking _ _ ->
            Just FromChats


changed : { settings : ProjectModels, session : Maybe SessionRef, choice : Maybe ConfiguredModel } -> Model -> Model
changed next model =
    { model
        | current = Just next.settings
        , screen =
            case ( model.screen, next.session ) of
                ( Settings edit, Nothing ) ->
                    case edit.phase of
                        Reading ->
                            Settings { edit | choice = Maybe.withDefault (baseline Codex) next.settings.defaultChoice, phase = Drafting Nothing }

                        _ ->
                            model.screen

                _ ->
                    model.screen
        , choices =
            Maybe.withDefault model.choices
                (Maybe.map
                    (\session -> ( session, next.choice ) :: List.filter (\( known, _ ) -> known /= session) model.choices)
                    next.session
                )
    }


saved : ProjectModels -> Model -> Model
saved settings model =
    { model
        | current = Just settings
        , screen =
            case model.screen of
                Settings { phase } ->
                    if phase == Saving then Closed else model.screen

                _ ->
                    model.screen
    }


chosen : { session : SessionRef, choice : Maybe ConfiguredModel } -> Model -> Model
chosen update_ model =
    { model
        | choices = ( update_.session, update_.choice ) :: List.filter (\( session, _ ) -> session /= update_.session) model.choices
        , screen =
            case model.screen of
                Picking session _ ->
                    if session == update_.session then Closed else model.screen

                _ ->
                    model.screen
    }


refused : String -> Model -> Model
refused reason model =
    case model.screen of
        Settings edit ->
            { model | screen = Settings { edit | phase = Drafting (Just reason) } }

        Picking session _ ->
            { model | screen = Picking session (Just reason) }

        Closed ->
            model


provider : ConfiguredModel -> Provider
provider choice =
    case choice of
        CodexModel _ ->
            Codex

        ClaudeModel _ ->
            Claude

        AnthropicModel _ ->
            Anthropic

        ReplayModel _ ->
            Replay


baseline : Provider -> ConfiguredModel
baseline kind =
    case kind of
        Codex ->
            CodexModel { model = "gpt-6-luna", effort = "xhigh" }

        Claude ->
            ClaudeModel { model = "claude-opus-5-5" }

        Anthropic ->
            AnthropicModel { model = "claude-opus-5-5" }

        Replay ->
            ReplayModel { script = "" }


models : Provider -> List ( String, String )
models kind =
    case kind of
        Codex ->
            [ ( "gpt-6-luna", "GPT-6 Luna" ), ( "gpt-6.2-astra", "GPT-6.2 Astra" ), ( "gpt-6.2-sol", "GPT-6.2 Sol" ) ]

        Claude ->
            [ ( "claude-opus-5-5", "Claude Opus 5.5" ), ( "claude-sonnet-5-5", "Claude Sonnet 5.5" ) ]

        Anthropic ->
            [ ( "claude-opus-5-5", "Claude Opus 5.5" ), ( "claude-sonnet-5-5", "Claude Sonnet 5.5" ) ]

        Replay ->
            []


label : ConfiguredModel -> String
label choice =
    let
        name_ =
            case choice of
                CodexModel named ->
                    named.model

                ClaudeModel named ->
                    named.model

                AnthropicModel named ->
                    named.model

                ReplayModel _ ->
                    "Replay"
    in
    Maybe.withDefault name_ (List.head (List.filterMap (\( key, words ) -> if key == name_ then Just words else Nothing) (models (provider choice))))


named : String -> ConfiguredModel -> ConfiguredModel
named model choice =
    case choice of
        CodexModel codex ->
            CodexModel { codex | model = model }

        ClaudeModel _ ->
            ClaudeModel { model = model }

        AnthropicModel _ ->
            AnthropicModel { model = model }

        ReplayModel _ ->
            choice


update : Event -> Model -> ( Model, Maybe Protocol.Command )
update event model =
    let
        openAt origin =
            ( { model
                | screen =
                    Settings
                        { origin = origin
                        , choice = Maybe.withDefault (baseline Codex) (Maybe.andThen .defaultChoice model.current)
                        , key = ""
                        , phase = Reading
                        }
              }
            , Just (Protocol.ModelSettings { session = Nothing })
            )
    in
    case ( event, model.screen ) of
        ( Open origin, _ ) ->
            openAt origin

        ( PickIn (Just session), _ ) ->
            case Maybe.andThen .defaultLabel model.current of
                Just _ ->
                    ( { model | screen = Picking session Nothing }, Just (Protocol.ModelSettings { session = Just session }) )

                Nothing ->
                    openAt FromChats

        ( PickIn Nothing, _ ) ->
            openAt FromChats

        ( Close, _ ) ->
            ( { model | screen = Closed }, Nothing )

        ( ProviderPicked kind, Settings edit ) ->
            ( { model
                | screen =
                    Settings
                        { edit
                            | choice =
                                Maybe.withDefault (baseline kind)
                                    (Maybe.andThen (\current -> List.head (List.filter (\profile -> provider profile == kind) current.profiles)) model.current)
                            , key = ""
                            , phase = Drafting Nothing
                        }
              }
            , Nothing
            )

        ( ModelPicked name_, Settings edit ) ->
            ( { model | screen = Settings { edit | choice = named name_ edit.choice, phase = Drafting Nothing } }, Nothing )

        ( EffortPicked effort, Settings edit ) ->
            case edit.choice of
                CodexModel codex ->
                    ( { model | screen = Settings { edit | choice = CodexModel { codex | effort = effort }, phase = Drafting Nothing } }, Nothing )

                _ ->
                    ( model, Nothing )

        ( KeyEntered key, Settings edit ) ->
            ( { model | screen = Settings { edit | key = key, phase = Drafting Nothing } }, Nothing )

        ( ReplayEntered script, Settings edit ) ->
            ( { model | screen = Settings { edit | choice = ReplayModel { script = script }, phase = Drafting Nothing } }, Nothing )

        ( Save, Settings edit ) ->
            case edit.phase of
                Saving ->
                    ( model, Nothing )

                _ ->
                    ( { model | screen = Settings { edit | phase = Saving } }
                    , Just (Protocol.ModelConfigure { choice = edit.choice, key = if String.isEmpty edit.key then Nothing else Just edit.key })
                    )

        ( Use session choice, Picking _ _ ) ->
            ( model, Just (Protocol.ChatModel { session = session, choice = choice }) )

        _ ->
            ( model, Nothing )


choiceFor : Maybe SessionRef -> Model -> Maybe ConfiguredModel
choiceFor session model =
    Maybe.andThen (\wanted -> List.head (List.filterMap (\( known, choice ) -> if known == wanted then choice else Nothing) model.choices)) session


defaultLabel : Model -> Maybe String
defaultLabel model =
    Maybe.andThen (\current -> Maybe.withDefault current.defaultLabel (Maybe.map (Just << label) current.defaultChoice)) model.current


chip : (Event -> msg) -> Origin -> Maybe SessionRef -> Model -> String -> Html msg
chip event origin session model anchor =
    let
        choice =
            choiceFor session model

        title =
            Maybe.withDefault "Choose a model" (Maybe.withDefault (defaultLabel model) (Maybe.map (Just << label) choice))

        scope =
            case ( origin, choice, defaultLabel model ) of
                ( FromChats, Just _, _ ) ->
                    [ Html.span [ class "ms-scope" ] [ Html.text "This chat" ] ]

                ( FromChats, Nothing, Just _ ) ->
                    [ Html.span [ class "ms-scope" ] [ Html.text "Project default" ] ]

                _ ->
                    []
    in
    Html.button
        [ type_ "button"
        , class "ms-chip"
        , id anchor
        , onClick (event (if origin == FromHome then Open FromHome else PickIn session))
        ]
        ([ Html.text title ] ++ scope ++ [ Html.span [ attribute "aria-hidden" "true" ] [ Html.text (if origin == FromHome then "›" else "⌄") ] ])


form : (Event -> msg) -> Model -> Html msg
form event model =
    case model.screen of
        Settings edit ->
            let
                kind =
                    provider edit.choice

                saving =
                    edit.phase == Saving

                providers =
                    [ ( Codex, "Codex CLI", "Your ChatGPT sign-in" )
                    , ( Claude, "Claude Code", "Your Claude sign-in" )
                    , ( Anthropic, "Anthropic API", "Your API key" )
                    , ( Replay, "Replay", "Recorded replies" )
                    ]

                providerName =
                    List.head (List.filterMap (\( candidate, title, _ ) -> if candidate == kind then Just title else Nothing) providers)
                        |> Maybe.withDefault ""

                select key title kept options change =
                    Html.div [ class "ms-field" ]
                        [ Html.label [ attribute "for" key ] [ Html.text title ]
                        , Html.select [ id key, value kept, disabled saving, onInput (event << change) ]
                            (List.map (\( code, words ) -> Html.option [ value code, selected (kept == code) ] [ Html.text words ]) options)
                        ]

                toggle =
                    case edit.choice of
                        CodexModel codex ->
                            [ Html.p [] [ Html.text "Uses the Codex CLI sign-in on the project’s machine." ]
                            , select "ms-model" "Model" codex.model (models kind) ModelPicked
                            , select "ms-effort" "Reasoning effort" codex.effort [ ( "medium", "Medium" ), ( "high", "High" ), ( "xhigh", "Extra high" ) ] EffortPicked
                            ]

                        ClaudeModel claude ->
                            [ Html.p [] [ Html.text "Uses the Claude Code sign-in on the project’s machine." ]
                            , select "ms-model" "Model" claude.model (models kind) ModelPicked
                            ]

                        AnthropicModel anthropic ->
                            [ Html.div [ class "ms-field" ]
                                [ Html.label [ attribute "for" "ms-key" ] [ Html.text "Anthropic API key" ]
                                , Html.input
                                    [ id "ms-key"
                                    , type_ "password"
                                    , disabled saving
                                    , attribute "autocomplete" "off"
                                    , attribute "placeholder" (if Maybe.map .anthropicKey model.current == Just KeyAvailable then "Key already set" else "Enter an API key")
                                    , value edit.key
                                    , onInput (event << KeyEntered)
                                    ]
                                    []
                                ]
                            , select "ms-model" "Model" anthropic.model (models kind) ModelPicked
                            ]

                        ReplayModel replay ->
                            [ Html.p [] [ Html.text "Replay uses recorded replies and makes no model calls." ]
                            , Html.div [ class "ms-field" ]
                                [ Html.label [ attribute "for" "ms-replay" ] [ Html.text "Replay file" ]
                                , Html.input [ id "ms-replay", value replay.script, disabled saving, onInput (event << ReplayEntered) ] []
                                ]
                            ]
            in
            Html.section [ class "ms-screen", attribute "aria-labelledby" "ms-title", attribute "role" "dialog", attribute "aria-modal" "true", escape (event Close) ]
                [ Html.header [ class "ms-bar" ]
                    [ Html.button [ type_ "button", class "hs-bar-button", onClick (event Close) ]
                        [ Html.span [ attribute "aria-hidden" "true" ] [ Html.text "‹" ]
                        , Html.text (if edit.origin == FromHome then "Home" else "Chats")
                        ]
                    , Html.span [] [ Html.text "Settings" ]
                    ]
                , Html.main_ [ class "ms-settings" ]
                    [ Html.div [ class "ms-heading" ]
                        [ Html.div []
                            [ Html.h1 [ id "ms-title", attribute "tabindex" "-1" ] [ Html.text "Model" ]
                            , Html.p [] [ Html.text "Choose the default model for this project." ]
                            ]
                        , Html.span [ class "ms-current" ]
                            (case defaultLabel model of
                                Just title ->
                                    [ Html.span [ class "ms-ready-dot", attribute "aria-hidden" "true" ] [], Html.text ("Project default · " ++ title) ]

                                Nothing ->
                                    [ Html.span [ attribute "aria-hidden" "true" ] [], Html.text "No project default" ]
                            )
                        ]
                    , Html.form [ onSubmit (event Save) ]
                        [ Html.div [ class "ms-columns" ]
                            [ Html.fieldset [ class "ms-providers", disabled saving ]
                                (Html.legend [] [ Html.text "Provider" ]
                                    :: List.map
                                        (\( candidate, title, description ) ->
                                            Html.label [ class "ms-provider" ]
                                                [ Html.input [ type_ "radio", name "provider", checked (candidate == kind), on "change" (Decode.succeed (event (ProviderPicked candidate))) ] []
                                                , Html.span [] [ Html.strong [] [ Html.text title ], Html.small [] [ Html.text description ] ]
                                                ]
                                        )
                                        providers
                                )
                            , Html.section [ class "ms-details", attribute "aria-labelledby" "ms-details" ]
                                [ Html.h2 [ id "ms-details" ] [ Html.text providerName ]
                                , Html.div [ class "ms-panel" ] toggle
                                ]
                            ]
                        , case edit.phase of
                            Drafting (Just issue) ->
                                Html.p [ class "ms-error", attribute "role" "alert" ] [ Html.text issue ]

                            _ ->
                                Html.text ""
                        , Html.div [ class "ms-actions" ]
                            [ Html.button [ type_ "button", class "hs-secondary", onClick (event Close) ] [ Html.text "Cancel" ]
                            , Html.button [ type_ "submit", class "hs-primary", disabled saving ]
                                [ Html.text (if saving then "Saving…" else "Save project default") ]
                            ]
                        ]
                    ]
                ]

        _ ->
            Html.text ""


picker : (Event -> msg) -> Model -> Html msg
picker event model =
    case model.screen of
        Picking session issue ->
            let
                current =
                    choiceFor (Just session) model

                options =
                    Maybe.withDefault [] (Maybe.map .profiles model.current)
                        |> List.concatMap
                            (\profile ->
                                case provider profile of
                                    Replay ->
                                        [ profile ]

                                    kind ->
                                        List.map (\( code, _ ) -> named code profile) (models kind)
                            )

                row title sub choice =
                    Html.button
                        [ type_ "button", class "ms-option", attribute "aria-pressed" (if choice == current then "true" else "false"), onClick (event (Use session choice)) ]
                        [ Html.span [] [ Html.text title, Html.small [] [ Html.text sub ] ]
                        , Html.span [ attribute "aria-hidden" "true" ] [ Html.text (if choice == current then "✓" else "") ]
                        ]

                providerName choice =
                    case provider choice of
                        Codex -> "Codex CLI"
                        Claude -> "Claude Code"
                        Anthropic -> "Anthropic API"
                        Replay -> "Recorded replies"
            in
            Html.section [ class "ms-picker", attribute "role" "dialog", attribute "aria-labelledby" "ms-picker-title", escape (event Close) ]
                ([ Html.header []
                    [ Html.h2 [ id "ms-picker-title", attribute "tabindex" "-1" ] [ Html.text "Model for this chat" ]
                    , Html.button [ type_ "button", class "hs-bar-button", attribute "aria-label" "Close model picker", onClick (event Close) ] [ Html.text "×" ]
                    ]
                 , Html.p [] [ Html.text "Your choice applies to the next model call in this chat. The current call keeps its model." ]
                 , row "Project default" (Maybe.withDefault "" (defaultLabel model)) Nothing
                 ]
                    ++ List.map (\profile -> row (label profile) (providerName profile) (Just profile)) options
                    ++ [ Maybe.withDefault (Html.text "") (Maybe.map (\reason -> Html.p [ attribute "role" "alert" ] [ Html.text reason ]) issue)
                       , Html.button [ type_ "button", class "ms-option ms-accent", onClick (event (Open FromChats)) ] [ Html.text "Project model settings", Html.text "›" ]
                       ]
                )

        _ ->
            Html.text ""


escape : msg -> Html.Attribute msg
escape close =
    on "keydown"
        (Decode.field "key" Decode.string
            |> Decode.andThen (\key -> if key == "Escape" then Decode.succeed close else Decode.fail key)
        )
