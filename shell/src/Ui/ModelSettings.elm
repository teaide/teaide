module Ui.ModelSettings exposing (Event(..), LinkedChat, Model, Origin(..), Thinking(..), actions, changed, chip, chosen, closed, empty, form, partner, picker, quick, refused, saved, unpaired, update)

import Html exposing (Html)
import Html.Attributes exposing (attribute, checked, class, disabled, id, name, selected, type_, value)
import Html.Events exposing (on, onClick, onInput, onSubmit)
import Json.Decode as Decode
import Protocol exposing (BuildKind(..), ConfiguredModel(..), ModelAge(..), ModelBrand(..), ModelKey(..), ProjectModels, SessionRef)
import Ui.Os


type Origin
    = FromHome
    | FromChats
    | FromCommands


{-| Where a chat's model comes from, as the settings list it.
-}
type Provider
    = Anthropic
    | Brand ModelBrand
    | Compatible
    | Claude
    | Codex
    | Command
    | Replay


{-| The groups the sources are listed in: called with a key, run as the person, or recorded for tests.
-}
type Group
    = WithKey
    | OwnAgent
    | ForTests


{-| A row of the provider list: a chat model's provider, or dictation.
-}
type Section
    = Chatting Provider
    | Dictating


{-| What the settings panel edits: the project's chat model, the command line of Any command as typed, or the cloud recogniser dictation uses (an empty base URL leaves dictation to the browser or this machine).
-}
type Panel
    = ModelPanel
    | CommandPanel String
    | DictationPanel { baseUrl : String, model : String }


{-| A tab of the settings screen.
-}
type Tab
    = OnModel
    | OnChats


type Screen
    = Closed
    | Apps Origin
    | Settings { origin : Origin, choice : ConfiguredModel, key : String, phase : EditPhase, panel : Panel }
    | Picking (Maybe SessionRef) (Maybe String)
    | Quick { project : String, page : QuickPage, phase : EditPhase }


{-| An app with access to chats: its rights, the way back into the bar when it was taken out of it, and the way to take its access away.
-}
type alias Access msg =
    { title : String, rights : List String, back : Maybe (Ui.Os.Action msg), remove : Ui.Os.Action msg }


type alias LinkedChat =
    { session : SessionRef, title : String }


type QuickPage
    = Scope LinkedChat
    | Models Destination


type Destination
    = ProjectOnly
    | ProjectFor LinkedChat
    | ChatFor LinkedChat


type EditPhase
    = Reading
    | Drafting (Maybe String)
    | Saving


{-| Whether a chat can have a task thought through by two models: a chat with one agent can, a room or a goal cannot.
-}
type Thinking
    = InPairs
    | Alone


{-| The project's models, each chat's choice, what the providers offer, the chat whose next message two models think through and with whom, and the screen.
-}
type alias Model =
    { current : Maybe ProjectModels, choices : List ( SessionRef, Maybe ConfiguredModel ), offered : List Protocol.ProviderAction, paired : Maybe { chat : Maybe SessionRef, partner : ConfiguredModel }, screen : Screen }


type Event
    = Open Origin
    | PickIn (Maybe SessionRef)
    | Close
    | ProviderPicked Provider
    | DictationPicked
    | ModelsShown
    | ChatsShown
    | ModelPicked String
    | EffortPicked String
    | KeyEntered String
    | BaseUrlEntered String
    | ReplayEntered String
    | CommandEntered String
    | Save
    | Use SessionRef (Maybe ConfiguredModel)
    | OpenQuick String (Maybe LinkedChat)
    | QuickScope Destination
    | QuickBack
    | UseDefault ConfiguredModel
    | ThinkWith (Maybe SessionRef) ConfiguredModel


empty : Model
empty =
    { current = Nothing, choices = [], offered = [], paired = Nothing, screen = Closed }


actions : Model -> List Protocol.ProviderAction
actions model =
    model.offered


closed : Model -> Maybe Origin
closed model =
    case model.screen of
        Closed ->
            Nothing

        Apps origin ->
            Just origin

        Settings edit ->
            Just edit.origin

        Picking _ _ ->
            Just FromChats

        Quick _ ->
            Just FromCommands


changed : { a | settings : ProjectModels, session : Maybe SessionRef, choice : Maybe ConfiguredModel, actions : Maybe (List Protocol.ProviderAction) } -> Model -> Model
changed next model =
    { model
        | current = Just next.settings
        , offered = Maybe.withDefault [] next.actions
        , screen =
            case ( model.screen, next.session ) of
                ( Settings edit, Nothing ) ->
                    case edit.phase of
                        Reading ->
                            let
                                choice =
                                    Maybe.withDefault (baseline { model | current = Just next.settings } Anthropic) next.settings.defaultChoice
                            in
                            Settings { edit | choice = choice, panel = panelFor choice, phase = Drafting Nothing }

                        _ ->
                            if List.member edit.choice (List.map (\kind -> baseline empty kind) [ Codex, Claude, Anthropic ]) then
                                Settings { edit | choice = baseline { model | current = Just next.settings } (provider edit.choice) }

                            else
                                model.screen

                ( Quick quick_, _ ) ->
                    case quick_.phase of
                        Reading ->
                            Quick { quick_ | phase = Drafting Nothing }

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


saved : { settings : ProjectModels, actions : Maybe (List Protocol.ProviderAction) } -> Model -> Model
saved next model =
    { model
        | current = Just next.settings
        , offered = Maybe.withDefault [] next.actions
        , screen =
            case model.screen of
                Settings { phase } ->
                    if phase == Saving then Closed else model.screen

                Picking Nothing _ ->
                    Closed

                Quick { page, phase } ->
                    case ( page, phase ) of
                        ( Models ProjectOnly, Saving ) ->
                            Closed

                        ( Models (ProjectFor _), Saving ) ->
                            Closed

                        _ ->
                            model.screen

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
                    if session == Just update_.session then Closed else model.screen

                Quick { page, phase } ->
                    case ( page, phase ) of
                        ( Models (ChatFor chat), Saving ) ->
                            if chat.session == update_.session then Closed else model.screen

                        _ ->
                            model.screen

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

        Quick quick_ ->
            { model | screen = Quick { quick_ | phase = Drafting (Just reason) } }

        Closed ->
            model

        Apps _ ->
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

        BrandModel branded ->
            Brand branded.brand

        OpenaiModel _ ->
            Compatible

        CommandModel _ ->
            Command

        ReplayModel _ ->
            Replay


group : Provider -> Group
group kind =
    case kind of
        Anthropic ->
            WithKey

        Brand _ ->
            WithKey

        Compatible ->
            WithKey

        Claude ->
            OwnAgent

        Codex ->
            OwnAgent

        Command ->
            OwnAgent

        Replay ->
            ForTests


sourceName : Provider -> String
sourceName kind =
    case kind of
        Anthropic ->
            "Anthropic"

        Brand BrandOpenai ->
            "OpenAI"

        Brand BrandOpenrouter ->
            "OpenRouter"

        Brand BrandQwen ->
            "Qwen"

        Brand BrandDeepseek ->
            "DeepSeek"

        Brand BrandGemini ->
            "Gemini"

        Compatible ->
            "Another OpenAI-compatible address"

        Claude ->
            "Claude Code"

        Codex ->
            "Codex"

        Command ->
            "Any command"

        Replay ->
            "Replay"


keysAt : ModelBrand -> String
keysAt brand =
    case brand of
        BrandOpenai ->
            "platform.openai.com"

        BrandOpenrouter ->
            "openrouter.ai/keys"

        BrandQwen ->
            "Alibaba Cloud Model Studio"

        BrandDeepseek ->
            "platform.deepseek.com"

        BrandGemini ->
            "aistudio.google.com"


markOf : Provider -> String
markOf kind =
    case kind of
        Anthropic ->
            "anthropic"

        Brand BrandOpenai ->
            "openai"

        Brand BrandOpenrouter ->
            "openrouter"

        Brand BrandQwen ->
            "qwen"

        Brand BrandDeepseek ->
            "deepseek"

        Brand BrandGemini ->
            "gemini"

        Compatible ->
            "address"

        Claude ->
            "claude-code"

        Codex ->
            "codex"

        Command ->
            "command"

        Replay ->
            "replay"


panelFor : ConfiguredModel -> Panel
panelFor choice =
    case choice of
        CommandModel command ->
            CommandPanel (String.join " " (command.command :: command.args))

        _ ->
            ModelPanel


baseline : Model -> Provider -> ConfiguredModel
baseline model kind =
    let
        first =
            Maybe.withDefault "" (List.head (List.map .model (offers model kind)))
    in
    case kind of
        Codex ->
            CodexModel { model = first, effort = "xhigh" }

        Claude ->
            ClaudeModel { model = first }

        Anthropic ->
            AnthropicModel { model = first }

        Brand brand ->
            BrandModel { brand = brand, model = first }

        Compatible ->
            OpenaiModel { baseUrl = "http://localhost:11434/v1", model = "qwen3-coder:30b" }

        Command ->
            CommandModel { command = "ollama", args = [ "run", "qwen3-coder:30b" ] }

        Replay ->
            ReplayModel { script = "" }


offers : Model -> Provider -> List Protocol.OfferedModel
offers model kind =
    let
        told source =
            Maybe.withDefault [] (Maybe.map source (Maybe.andThen .offered model.current))

        known =
            List.map (\code -> { model = code, name = code, age = CurrentModel })
    in
    case kind of
        Codex ->
            told .codex

        Claude ->
            told .claude

        Anthropic ->
            case told .anthropic of
                [] ->
                    told .claude

                names ->
                    names

        Brand BrandOpenai ->
            case told .codex of
                [] ->
                    known [ "gpt-6.3-astra" ]

                names ->
                    names

        Brand BrandOpenrouter ->
            known [ "anthropic/claude-sonnet-5.6", "openai/gpt-6.3-astra", "qwen/qwen3-coder", "deepseek/deepseek-chat" ]

        Brand BrandQwen ->
            known [ "qwen3-coder-plus", "qwen3-max" ]

        Brand BrandDeepseek ->
            known [ "deepseek-chat", "deepseek-reasoner" ]

        Brand BrandGemini ->
            known [ "gemini-3-pro", "gemini-3-flash" ]

        Compatible ->
            []

        Command ->
            []

        Replay ->
            []


{-| Every model a source offers, for a list to choose from: its code and its words.
-}
listed : Model -> ConfiguredModel -> List ( String, String )
listed model choice =
    List.map
        (\offer ->
            ( offer.model
            , case label (named offer.model choice) of
                words ->
                    if words == offer.model then
                        offer.name

                    else
                        words
            )
        )
        (offers model (provider choice))


{-| What a menu puts forward: each source's current models, and those already chosen.
-}
menu : Maybe SessionRef -> Model -> List ConfiguredModel
menu session model =
    let
        held =
            List.filterMap identity [ choiceFor session model, Maybe.andThen .defaultChoice model.current ]

        distinct =
            List.foldl
                (\one kept ->
                    if List.member one kept then
                        kept

                    else
                        kept ++ [ one ]
                )
                []
    in
    Maybe.withDefault [] (Maybe.map .profiles model.current)
        |> List.concatMap
            (\profile ->
                List.map (\offer -> named offer.model profile) (List.filter (\offer -> offer.age == CurrentModel) (offers model (provider profile)))
                    ++ (profile :: List.filter (\choice -> provider choice == provider profile) held)
            )
        |> distinct


label : ConfiguredModel -> String
label choice =
    let
        name_ =
            case choice of
                CodexModel codex ->
                    codex.model

                ClaudeModel claude ->
                    claude.model

                AnthropicModel anthropic ->
                    anthropic.model

                BrandModel branded ->
                    branded.model

                OpenaiModel endpoint ->
                    endpoint.model

                CommandModel command ->
                    Maybe.withDefault command.command (List.head (List.reverse (String.split "/" command.command)))

                ReplayModel _ ->
                    "Replay"

        capital word =
            String.toUpper (String.left 1 word) ++ String.dropLeft 1 word

        number part =
            not (String.isEmpty part) && String.all Char.isDigit part
    in
    case String.split "-" (Maybe.withDefault name_ (List.head (String.split "[" name_))) of
        [ word ] ->
            if not (String.isEmpty word) && String.all Char.isAlpha word && List.member (provider choice) [ Claude, Anthropic ] then
                "Claude " ++ capital word

            else
                name_

        "claude" :: kind :: major :: rest ->
            if String.all Char.isAlpha kind && number major then
                "Claude "
                    ++ capital kind
                    ++ " "
                    ++ major
                    ++ Maybe.withDefault "" (Maybe.andThen (\minor -> if number minor && String.length minor <= 2 then Just ("." ++ minor) else Nothing) (List.head rest))

            else
                name_

        "gpt" :: version :: rest ->
            String.join " " (("GPT-" ++ version) :: List.map capital rest)

        _ ->
            name_


named : String -> ConfiguredModel -> ConfiguredModel
named model choice =
    case choice of
        CodexModel codex ->
            CodexModel { codex | model = model }

        ClaudeModel _ ->
            ClaudeModel { model = model }

        AnthropicModel _ ->
            AnthropicModel { model = model }

        BrandModel branded ->
            BrandModel { branded | model = model }

        OpenaiModel endpoint ->
            OpenaiModel { endpoint | model = model }

        CommandModel _ ->
            choice

        ReplayModel _ ->
            choice


update : Event -> Model -> ( Model, Maybe Protocol.Command )
update event model =
    let
        openAt origin =
            ( { model
                | screen =
                    let
                        choice =
                            Maybe.withDefault (baseline model Anthropic) (Maybe.andThen .defaultChoice model.current)
                    in
                    Settings
                        { origin = origin
                        , choice = choice
                        , key = ""
                        , phase = Reading
                        , panel = panelFor choice
                        }
              }
            , Just (Protocol.ModelSettings { session = Nothing })
            )
    in
    case ( event, model.screen ) of
        ( Open origin, _ ) ->
            openAt origin

        ( PickIn session, _ ) ->
            case Maybe.andThen .defaultLabel model.current of
                Just _ ->
                    ( { model | screen = Picking session Nothing }, Just (Protocol.ModelSettings { session = session }) )

                Nothing ->
                    openAt FromChats

        ( ThinkWith session with, Picking _ _ ) ->
            ( { model
                | screen = Closed
                , paired =
                    if partner session model == Just with then
                        Nothing

                    else
                        Just { chat = session, partner = with }
              }
            , Nothing
            )

        ( UseDefault choice, Picking Nothing _ ) ->
            ( model, Just (Protocol.ModelConfigure { choice = choice, key = Nothing }) )

        ( Close, _ ) ->
            ( { model | screen = Closed }, Nothing )

        ( DictationPicked, Settings edit ) ->
            ( { model
                | screen =
                    Settings
                        { edit
                            | key = ""
                            , phase = Drafting Nothing
                            , panel =
                                case Maybe.map .dictation model.current of
                                    Just (Protocol.DictationCloud cloud) ->
                                        DictationPanel { baseUrl = cloud.baseUrl, model = cloud.model }

                                    _ ->
                                        DictationPanel { baseUrl = "", model = "" }
                        }
              }
            , Nothing
            )

        ( ModelsShown, Apps origin ) ->
            openAt origin

        ( ChatsShown, Settings edit ) ->
            ( { model | screen = Apps edit.origin }, Nothing )

        ( ProviderPicked kind, Settings edit ) ->
            let
                choice =
                    Maybe.withDefault (baseline model kind)
                        (Maybe.andThen (\current -> List.head (List.filter (\profile -> provider profile == kind) current.profiles)) model.current)
            in
            ( { model | screen = Settings { edit | choice = choice, key = "", phase = Drafting Nothing, panel = panelFor choice } }
            , Nothing
            )

        ( ModelPicked name_, Settings edit ) ->
            case edit.panel of
                DictationPanel cloud ->
                    ( { model | screen = Settings { edit | panel = DictationPanel { cloud | model = name_ }, phase = Drafting Nothing } }, Nothing )

                ModelPanel ->
                    ( { model | screen = Settings { edit | choice = named name_ edit.choice, phase = Drafting Nothing } }, Nothing )

                CommandPanel _ ->
                    ( model, Nothing )

        ( EffortPicked effort, Settings edit ) ->
            case edit.choice of
                CodexModel codex ->
                    ( { model | screen = Settings { edit | choice = CodexModel { codex | effort = effort }, phase = Drafting Nothing } }, Nothing )

                _ ->
                    ( model, Nothing )

        ( KeyEntered key, Settings edit ) ->
            ( { model | screen = Settings { edit | key = key, phase = Drafting Nothing } }, Nothing )

        ( BaseUrlEntered url, Settings edit ) ->
            case ( edit.panel, edit.choice ) of
                ( DictationPanel cloud, _ ) ->
                    ( { model | screen = Settings { edit | panel = DictationPanel { cloud | baseUrl = url }, phase = Drafting Nothing } }, Nothing )

                ( ModelPanel, OpenaiModel endpoint ) ->
                    ( { model | screen = Settings { edit | choice = OpenaiModel { endpoint | baseUrl = url }, phase = Drafting Nothing } }, Nothing )

                _ ->
                    ( model, Nothing )

        ( CommandEntered line, Settings edit ) ->
            ( { model | screen = Settings { edit | panel = CommandPanel line, phase = Drafting Nothing } }, Nothing )

        ( ReplayEntered script, Settings edit ) ->
            ( { model | screen = Settings { edit | choice = ReplayModel { script = script }, phase = Drafting Nothing } }, Nothing )

        ( Save, Settings edit ) ->
            case edit.phase of
                Saving ->
                    ( model, Nothing )

                _ ->
                    ( { model | screen = Settings { edit | phase = Saving } }
                    , Just
                        (case edit.panel of
                            DictationPanel cloud ->
                                Protocol.DictationConfigure { baseUrl = cloud.baseUrl, model = cloud.model, key = if String.isEmpty edit.key then Nothing else Just edit.key }

                            ModelPanel ->
                                Protocol.ModelConfigure { choice = edit.choice, key = if String.isEmpty edit.key then Nothing else Just edit.key }

                            CommandPanel line ->
                                Protocol.ModelConfigure
                                    { choice =
                                        case String.words line of
                                            program :: args ->
                                                CommandModel { command = program, args = args }

                                            [] ->
                                                CommandModel { command = "", args = [] }
                                    , key = Nothing
                                    }
                        )
                    )

        ( Use session choice, Picking _ _ ) ->
            ( model, Just (Protocol.ChatModel { session = session, choice = choice }) )

        ( OpenQuick project linked, _ ) ->
            ( { model | screen = Quick { project = project, page = Maybe.withDefault (Models ProjectOnly) (Maybe.map Scope linked), phase = Reading } }
            , Just (Protocol.ModelSettings { session = Maybe.map .session linked })
            )

        ( QuickScope destination, Quick quick_ ) ->
            ( { model | screen = Quick { quick_ | page = Models destination, phase = Drafting Nothing } }, Nothing )

        ( QuickBack, Quick quick_ ) ->
            case quick_.page of
                Models (ProjectFor linked) ->
                    ( { model | screen = Quick { quick_ | page = Scope linked, phase = Drafting Nothing } }, Nothing )

                Models (ChatFor linked) ->
                    ( { model | screen = Quick { quick_ | page = Scope linked, phase = Drafting Nothing } }, Nothing )

                _ ->
                    ( { model | screen = Closed }, Nothing )

        ( Use session choice, Quick quick_ ) ->
            if quick_.phase == Saving then
                ( model, Nothing )

            else
                ( { model | screen = Quick { quick_ | phase = Saving } }, Just (Protocol.ChatModel { session = session, choice = choice }) )

        ( UseDefault choice, Quick quick_ ) ->
            if quick_.phase == Saving then
                ( model, Nothing )

            else
                ( { model | screen = Quick { quick_ | phase = Saving } }, Just (Protocol.ModelConfigure { choice = choice, key = Nothing }) )

        _ ->
            ( model, Nothing )


choiceFor : Maybe SessionRef -> Model -> Maybe ConfiguredModel
choiceFor session model =
    Maybe.andThen (\wanted -> List.head (List.filterMap (\( known, choice ) -> if known == wanted then choice else Nothing) model.choices)) session


defaultLabel : Model -> Maybe String
defaultLabel model =
    Maybe.andThen (\current -> Maybe.withDefault current.defaultLabel (Maybe.map (Just << label) current.defaultChoice)) model.current


answering : Maybe SessionRef -> Model -> Maybe ConfiguredModel
answering session model =
    Maybe.withDefault (Maybe.andThen .defaultChoice model.current) (Maybe.map Just (choiceFor session model))


{-| Who could think a task through with the chat's model: every other model the project connected, or that model once more when it is the only one.
-}
partners : Maybe SessionRef -> Model -> List ConfiguredModel
partners session model =
    let
        first =
            Maybe.map provider (answering session model)

        connected =
            Maybe.withDefault [] (Maybe.map .profiles model.current)
    in
    case List.filter (\profile -> Just (provider profile) /= first) connected of
        [] ->
            connected

        others ->
            others


partner : Maybe SessionRef -> Model -> Maybe ConfiguredModel
partner session model =
    Maybe.andThen
        (\pair ->
            if pair.chat == session && List.member pair.partner (partners session model) then
                Just pair.partner

            else
                Nothing
        )
        model.paired


unpaired : Model -> Model
unpaired model =
    { model | paired = Nothing }


shortName : ConfiguredModel -> String
shortName choice =
    case provider choice of
        Claude ->
            "Claude"

        Anthropic ->
            "Claude"

        Codex ->
            "Codex"

        Brand brand ->
            sourceName (Brand brand)

        _ ->
            label choice


markFor : Maybe ConfiguredModel -> Html msg
markFor choice =
    let
        brand name =
            Html.img [ attribute "src" ("/icons/models/" ++ name ++ ".svg"), attribute "alt" "", attribute "width" "16", attribute "height" "16", class "hs-glyph" ] []
    in
    case choice of
        Just (CodexModel _) ->
            brand "openai"

        Just (ClaudeModel _) ->
            brand "claude"

        Just (AnthropicModel _) ->
            brand "claude"

        Just (BrandModel branded) ->
            brand (markOf (Brand branded.brand))

        Just (OpenaiModel endpoint) ->
            if String.startsWith "qwen" (String.toLower endpoint.model) then
                brand "qwen"

            else
                Ui.Os.glyph "bot"

        Just (CommandModel _) ->
            Ui.Os.glyph "terminal"

        Just (ReplayModel _) ->
            Ui.Os.glyph "bot"

        Nothing ->
            Ui.Os.glyph "bot"


chip : (Event -> msg) -> Origin -> Maybe String -> Maybe SessionRef -> Model -> String -> Html msg
chip event origin host session model anchor =
    let
        choice =
            choiceFor session model

        pair =
            case origin of
                FromChats ->
                    partner session model

                _ ->
                    Nothing

        title =
            Maybe.withDefault (Maybe.withDefault "Choose a model" (Maybe.withDefault (defaultLabel model) (Maybe.map (Just << label) choice)))
                (Maybe.map2 (\first second -> shortName first ++ " and " ++ (if shortName first == shortName second then "a second " else "") ++ shortName second) (answering session model) pair)
                ++ Maybe.withDefault "" (Maybe.map ((++) " on ") host)

        trail =
            case ( origin, choice, defaultLabel model ) of
                ( FromChats, Just _, _ ) ->
                    [ Html.span [ class "ms-scope hs-sr" ] [ Html.text "This chat" ] ]

                ( FromChats, Nothing, Just _ ) ->
                    [ Html.span [ class "ms-scope hs-sr" ] [ Html.text "Project default" ] ]

                ( FromChats, Nothing, Nothing ) ->
                    []

                ( FromHome, _, _ ) ->
                    [ Html.span [ attribute "aria-hidden" "true" ] [ Html.text "›" ] ]

                ( FromCommands, _, _ ) ->
                    [ Html.span [ attribute "aria-hidden" "true" ] [ Html.text "⌄" ] ]
    in
    Html.button
        [ type_ "button"
        , class "ms-chip"
        , id anchor
        , onClick (event (if origin == FromHome then Open FromHome else PickIn session))
        ]
        (markFor (answering session model) :: Maybe.withDefault [] (Maybe.map (\second -> [ markFor (Just second) ]) pair) ++ (Html.span [ class "ms-name" ] [ Html.text title ] :: trail))


form : (Event -> msg) -> List (Access msg) -> Model -> Html msg
form event apps model =
    let
        access =
            [ Html.div [ class "ms-heading" ]
                [ Html.div []
                    [ Html.h1 [ id "ms-title", attribute "tabindex" "-1" ] [ Html.text "Apps with access to chats" ]
                    , Html.p [] [ Html.text "Widgets you allowed into your chats. Nothing gets this by default." ]
                    ]
                ]
            , Html.ul [ class "ms-access" ]
                (List.map
                    (\app ->
                        Html.li [ attribute "data-access" app.title ]
                            [ Html.strong [] [ Html.text ("◉ " ++ app.title) ]
                            , Html.p [] [ Html.text (String.join " · " (List.map (\right -> Maybe.withDefault right (List.head (String.split " — " right))) app.rights)) ]
                            , Html.div []
                                (List.map (\action -> Html.button [ type_ "button", class "ms-link", onClick action.onPress ] [ Html.text action.label ])
                                    (Maybe.withDefault [] (Maybe.map List.singleton app.back) ++ [ app.remove ])
                                )
                            ]
                    )
                    apps
                )
            ]

        frame origin tab body =
            Html.section [ class "ms-screen", attribute "aria-labelledby" "ms-title", attribute "role" "dialog", attribute "aria-modal" "true", escape (event Close) ]
                [ Html.header [ class "ms-bar" ]
                    [ Html.button [ type_ "button", class "hs-bar-button", onClick (event Close) ]
                        [ Html.span [ attribute "aria-hidden" "true" ] [ Html.text "‹" ]
                        , Html.text
                            (case origin of
                                FromHome ->
                                    "Home"

                                FromChats ->
                                    "Chats"

                                FromCommands ->
                                    "Back"
                            )
                        ]
                    , Html.span [] [ Html.text "Settings" ]
                    ]
                , Html.main_ [ class "ms-settings" ]
                    (Html.div [ class "hs-cs ms-tabs", attribute "role" "radiogroup", attribute "aria-label" "Settings" ]
                        (List.map
                            (\( title, marked, picked ) ->
                                Html.button [ type_ "button", attribute "role" "radio", attribute "aria-checked" marked, attribute "data-settings" title, onClick (event picked) ] [ Html.text title ]
                            )
                            (case tab of
                                OnModel ->
                                    [ ( "Model", "true", ModelsShown ), ( "Chats", "false", ChatsShown ) ]

                                OnChats ->
                                    [ ( "Model", "false", ModelsShown ), ( "Chats", "true", ChatsShown ) ]
                            )
                        )
                        :: body
                    )
                ]
    in
    case model.screen of
        Settings edit ->
            let
                section =
                    case edit.panel of
                        DictationPanel _ ->
                            Dictating

                        CommandPanel _ ->
                            Chatting Command

                        ModelPanel ->
                            Chatting (provider edit.choice)

                saving =
                    edit.phase == Saving

                about kind =
                    case kind of
                        Compatible ->
                            Just "Ollama, vLLM, LM Studio or any server"

                        Claude ->
                            Just "Installed on this computer"

                        Codex ->
                            Just "Installed on this computer"

                        Command ->
                            Just "A program from the terminal"

                        Replay ->
                            Just "Recorded replies"

                        Anthropic ->
                            Nothing

                        Brand _ ->
                            Nothing

                sources =
                    List.map
                        (\( groupName, heading, description ) ->
                            ( heading
                            , description
                            , List.filter (\kind -> group kind == groupName) [ Anthropic, Brand BrandOpenai, Brand BrandOpenrouter, Brand BrandQwen, Brand BrandDeepseek, Brand BrandGemini, Compatible, Claude, Codex, Command, Replay ]
                            )
                        )
                        ([ ( WithKey, "With a key", "TeaIDE calls the provider with your API key." )
                         , ( OwnAgent, "Your own agent", "TeaIDE runs the program as you. What it signs in with is yours to decide." )
                         ]
                            ++ (case Maybe.map .build model.current of
                                    Just DevelopmentBuild ->
                                        [ ( ForTests, "For tests", "Dev build only." ) ]

                                    _ ->
                                        []
                               )
                        )

                sectionName =
                    case section of
                        Chatting kind ->
                            sourceName kind

                        Dictating ->
                            "Dictation"

                row candidate caption description glyph =
                    Html.label [ class "ms-provider" ]
                        [ Html.input
                            [ type_ "radio"
                            , name "provider"
                            , checked (candidate == section)
                            , on "change"
                                (Decode.succeed
                                    (event
                                        (case candidate of
                                            Chatting picked ->
                                                ProviderPicked picked

                                            Dictating ->
                                                DictationPicked
                                        )
                                    )
                                )
                            ]
                            []
                        , Html.span [ class "ms-source-name" ]
                            ([ glyph, Html.strong [] [ Html.text caption ] ] ++ Maybe.withDefault [] (Maybe.map (\words -> [ Html.small [] [ Html.text words ] ]) description))
                        ]

                grouped key heading description rows =
                    Html.div [ class "ms-source-group", attribute "role" "group", attribute "aria-labelledby" key ]
                        (Html.div [ class "ms-group-head" ] (Html.h3 [ id key ] [ Html.text heading ] :: Maybe.withDefault [] (Maybe.map (\words -> [ Html.p [] [ Html.text words ] ]) description))
                            :: rows
                        )

                select key heading kept options change =
                    Html.div [ class "ms-field" ]
                        [ Html.label [ attribute "for" key ] [ Html.text heading ]
                        , Html.select [ id key, value kept, disabled saving, onInput (event << change) ]
                            (List.map (\( code, words ) -> Html.option [ value code, selected (kept == code) ] [ Html.text words ])
                                (if List.any (\( code, _ ) -> code == kept) options || String.isEmpty kept then options else options ++ [ ( kept, kept ) ])
                            )
                        , Ui.Os.glyph "chevron--down"
                        ]

                typed key heading kind kept hint change =
                    Html.div [ class "ms-field" ]
                        [ Html.label [ attribute "for" key ] [ Html.text heading ]
                        , Html.input [ id key, type_ kind, disabled saving, attribute "autocomplete" "off", attribute "placeholder" hint, value kept, onInput (event << change) ] []
                        ]

                written key heading kept tip change =
                    Html.div [ class "ms-field" ]
                        ([ Html.label [ attribute "for" key ] [ Html.text heading ]
                         , Html.input
                            ([ id key, class "ms-mono", disabled saving, attribute "autocomplete" "off", attribute "spellcheck" "false", value kept, onInput (event << change) ]
                                ++ Maybe.withDefault [] (Maybe.map (\_ -> [ attribute "aria-describedby" (key ++ "-tip") ]) tip)
                            )
                            []
                         ]
                            ++ Maybe.withDefault [] (Maybe.map (\lines -> [ Html.p [ class "ms-tip", id (key ++ "-tip") ] (List.intersperse (Html.br [] []) (List.map Html.text lines)) ]) tip)
                        )

                keyed heading hint tip =
                    Html.div [ class "ms-field" ]
                        [ Html.label [ attribute "for" "ms-key" ] [ Html.text heading ]
                        , Html.input
                            [ id "ms-key"
                            , type_ "password"
                            , disabled saving
                            , attribute "autocomplete" "off"
                            , attribute "placeholder" hint
                            , attribute "aria-describedby" "ms-key-tip"
                            , value edit.key
                            , onInput (event << KeyEntered)
                            ]
                            []
                        , Html.p [ class "ms-tip", id "ms-key-tip" ] [ Html.text tip ]
                        ]

                runs program =
                    Html.p [] [ Html.text "TeaIDE runs ", Html.code [] [ Html.text program ], Html.text " on this computer as you." ]

                toggle =
                    case ( edit.panel, edit.choice ) of
                        ( DictationPanel cloud, _ ) ->
                            [ Html.p [] [ Html.text "Dictation runs on this machine by default (Parakeet, else whisper.cpp). To send your voice to a cloud instead, name an OpenAI-compatible transcription endpoint, such as Groq or OpenAI; leave the base URL empty to stay on this machine." ]
                            , typed "ms-base" "Base URL" "text" cloud.baseUrl "https://api.groq.com/openai/v1" BaseUrlEntered
                            , typed "ms-model" "Model" "text" cloud.model "whisper-large-v3-turbo" ModelPicked
                            , typed "ms-key"
                                "API key"
                                "password"
                                edit.key
                                (case Maybe.map .dictation model.current of
                                    Just (Protocol.DictationCloud { key }) ->
                                        if key == KeyAvailable then
                                            "Key already set"

                                        else
                                            "Enter an API key"

                                    _ ->
                                        "Or set GROQ_API_KEY or OPENAI_API_KEY"
                                )
                                KeyEntered
                            ]

                        ( CommandPanel line, _ ) ->
                            [ written "ms-command" "Command" line (Just [ "It gets the prompt on standard input and prints the answer. TeaIDE runs it in the project as you." ]) CommandEntered ]

                        ( ModelPanel, CodexModel codex ) ->
                            [ runs "codex"
                            , select "ms-model" "Model" codex.model (listed model edit.choice) ModelPicked
                            , select "ms-effort" "Reasoning effort" codex.effort [ ( "medium", "Medium" ), ( "high", "High" ), ( "xhigh", "Extra high" ) ] EffortPicked
                            ]

                        ( ModelPanel, ClaudeModel claude ) ->
                            [ runs "claude"
                            , select "ms-model" "Model" claude.model (listed model edit.choice) ModelPicked
                            ]

                        ( ModelPanel, AnthropicModel anthropic ) ->
                            [ keyed "Anthropic API key"
                                (if Maybe.map .anthropicKey model.current == Just KeyAvailable then "Key already set" else "Paste an API key")
                                "From console.anthropic.com. It stays on this computer."
                            , select "ms-model" "Model" anthropic.model (listed model edit.choice) ModelPicked
                            ]

                        ( ModelPanel, BrandModel branded ) ->
                            [ keyed (sourceName (Brand branded.brand) ++ " API key")
                                (if List.member branded.brand (Maybe.withDefault [] (Maybe.map .keyed model.current)) then "Key already set" else "Paste an API key")
                                ("From " ++ keysAt branded.brand ++ ". It stays on this computer.")
                            , select "ms-model" "Model" branded.model (listed model edit.choice) ModelPicked
                            ]

                        ( ModelPanel, OpenaiModel endpoint ) ->
                            [ written "ms-base" "Address" endpoint.baseUrl (Just [ "Ollama: http://localhost:11434/v1", "vLLM: http://localhost:8000/v1" ]) BaseUrlEntered
                            , written "ms-model" "Model" endpoint.model Nothing ModelPicked
                            , keyed "API key (optional)" "Not needed for a local server" "Leave it empty for Ollama, vLLM or another server on this computer."
                            ]

                        ( ModelPanel, CommandModel _ ) ->
                            []

                        ( ModelPanel, ReplayModel replay ) ->
                            [ Html.p [] [ Html.text "Replay uses recorded replies and makes no model calls." ]
                            , Html.div [ class "ms-field" ]
                                [ Html.label [ attribute "for" "ms-replay" ] [ Html.text "Replay file" ]
                                , Html.input [ id "ms-replay", value replay.script, disabled saving, onInput (event << ReplayEntered) ] []
                                ]
                            ]

                modelling =
                    [ Html.div [ class "ms-heading" ]
                        [ Html.div []
                            [ Html.h1 [ id "ms-title", attribute "tabindex" "-1" ] [ Html.text "Model" ]
                            , Html.p [] [ Html.text "Choose the default model for this project." ]
                            ]
                        , Html.span [ class "ms-current" ]
                            (case defaultLabel model of
                                Just shown ->
                                    [ Html.span [ class "ms-ready-dot", attribute "aria-hidden" "true" ] [], Html.text ("Project default · " ++ shown) ]

                                Nothing ->
                                    [ Html.span [ attribute "aria-hidden" "true" ] [], Html.text "No project default" ]
                            )
                        ]
                    , Html.form [ onSubmit (event Save) ]
                        [ Html.div [ class "ms-columns" ]
                            [ Html.fieldset [ class "ms-providers ms-sources", disabled saving ]
                                (Html.legend [ class "hs-sr" ] [ Html.text "Model source" ]
                                    :: List.indexedMap
                                        (\at ( heading, description, kinds ) ->
                                            grouped ("ms-group-" ++ String.fromInt at)
                                                heading
                                                (Just description)
                                                (List.map (\kind -> row (Chatting kind) (sourceName kind) (about kind) (Html.span [ class ("ms-mark ms-mark-" ++ markOf kind), attribute "aria-hidden" "true" ] [])) kinds)
                                        )
                                        sources
                                    ++ [ grouped "ms-group-voice" "Voice" Nothing [ row Dictating "Dictation" (Just "Speech to text in the composer") (Ui.Os.glyph "microphone") ] ]
                                )
                            , Html.section [ class "ms-details", attribute "aria-labelledby" "ms-details" ]
                                [ Html.h2 [ id "ms-details" ] [ Html.text sectionName ]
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
                                [ Html.text
                                    (case ( saving, edit.panel ) of
                                        ( True, _ ) ->
                                            "Saving…"

                                        ( False, DictationPanel _ ) ->
                                            "Save dictation"

                                        ( False, _ ) ->
                                            "Save project default"
                                    )
                                ]
                            ]
                        ]
                    ]
            in
            frame edit.origin OnModel modelling

        Apps origin ->
            frame origin OnChats access

        _ ->
            Html.text ""


picker : (Event -> msg) -> Thinking -> Model -> Html msg
picker event thinking model =
    case model.screen of
        Picking session issue ->
            let
                options =
                    menu session model

                row lead words sub state action =
                    Html.button
                        [ type_ "button", class "ms-option", attribute "aria-pressed" state, onClick (event action) ]
                        [ lead, Html.span [] (Html.text words :: Maybe.withDefault [] (Maybe.map (\line -> [ Html.small [] [ Html.text line ] ]) sub)), Ui.Os.glyph "checkmark" ]

                pressed state =
                    if state then
                        "true"

                    else
                        "false"

                called name among profile =
                    row (markFor (Just profile))
                        (name profile)
                        (if List.length (List.filter (\other -> name other == name profile) among) > 1 then
                            Just (sourceLine profile)

                         else
                            Nothing
                        )

                ( heading, answers ) =
                    case session of
                        Just chat ->
                            ( "Answers"
                            , row (Ui.Os.glyph "bot") "Project default" (defaultLabel model) (pressed (choiceFor session model == Nothing)) (Use chat Nothing)
                                :: List.map (\profile -> called label options profile (pressed (choiceFor session model == Just profile)) (Use chat (Just profile))) options
                            )

                        Nothing ->
                            ( "Answers in new chats"
                            , List.map (\profile -> called label options profile (pressed (answering Nothing model == Just profile)) (UseDefault profile)) options
                            )

                seconds =
                    partners session model

                pairs =
                    case ( thinking, seconds ) of
                        ( InPairs, _ :: _ ) ->
                            Html.p [ class "ms-group ms-pair" ] [ Html.text "Think a task through first, with" ]
                                :: List.map
                                    (\profile ->
                                        called
                                            (\other ->
                                                if Just (provider other) == Maybe.map provider (answering session model) then
                                                    "A second " ++ shortName other

                                                else
                                                    shortName other
                                            )
                                            seconds
                                            profile
                                            (pressed (partner session model == Just profile))
                                            (ThinkWith session profile)
                                    )
                                    seconds

                        _ ->
                            []
            in
            Html.div []
                [ Html.div [ class "ms-away", onClick (event Close) ] []
                , Html.section [ class "ms-picker", attribute "role" "dialog", attribute "aria-labelledby" "ms-picker-title", escape (event Close) ]
                    ([ Html.h2 [ id "ms-picker-title", class "hs-sr", attribute "tabindex" "-1" ] [ Html.text "Model for this chat" ]
                     , Html.p [ class "ms-group" ] [ Html.text heading ]
                     ]
                        ++ answers
                        ++ pairs
                        ++ [ Maybe.withDefault (Html.text "") (Maybe.map (\reason -> Html.p [ attribute "role" "alert" ] [ Html.text reason ]) issue)
                           , Html.button [ type_ "button", class "ms-option ms-pair", onClick (event (Open FromChats)) ] [ Ui.Os.glyph "settings", Html.text "Project model settings" ]
                           ]
                    )
                ]

        _ ->
            Html.text ""


sourceLine : ConfiguredModel -> String
sourceLine profile =
    let
        kind =
            provider profile
    in
    case group kind of
        WithKey ->
            sourceName kind ++ " · API key"

        OwnAgent ->
            sourceName kind ++ " · your own agent"

        ForTests ->
            sourceName kind


escape : msg -> Html.Attribute msg
escape close =
    on "keydown"
        (Decode.field "key" Decode.string
            |> Decode.andThen (\key -> if key == "Escape" then Decode.succeed close else Decode.fail key)
        )


quick : (Event -> msg) -> Model -> Html msg
quick event model =
    case model.screen of
        Quick shown ->
            let
                projectModel =
                    Maybe.withDefault "Choose a model" (defaultLabel model)

                disabledWhileSaving =
                    disabled (shown.phase == Saving)

                row caption detail marker action =
                    Html.button
                        ([ type_ "button", class "ms-option", disabledWhileSaving, onClick (event action) ]
                            ++ (case marker of
                                    "›" ->
                                        []

                                    "✓" ->
                                        [ attribute "aria-pressed" "true" ]

                                    _ ->
                                        [ attribute "aria-pressed" "false" ]
                               )
                        )
                        [ Html.span [] [ Html.text caption, Html.small [] [ Html.text detail ] ]
                        , Html.span [ attribute "aria-hidden" "true" ] [ Html.text marker ]
                        ]

                options =
                    menu
                        (case shown.page of
                            Models (ChatFor linked) ->
                                Just linked.session

                            _ ->
                                Nothing
                        )
                        model

                ( title, note, rows ) =
                    case shown.page of
                        Scope linked ->
                            ( "Change model"
                            , "Where should this change apply?"
                            , [ row "Current chat" (linked.title ++ " · " ++ Maybe.withDefault projectModel (Maybe.map label (choiceFor (Just linked.session) model))) "›" (QuickScope (ChatFor linked))
                              , row "Project default" (shown.project ++ " · " ++ projectModel) "›" (QuickScope (ProjectFor linked))
                              ]
                            )

                        Models destination ->
                            case destination of
                                ChatFor linked ->
                                    let
                                        current = choiceFor (Just linked.session) model
                                    in
                                    ( "Model for this chat"
                                    , linked.title ++ " · Applies to the next model call."
                                    , row "Use project default" projectModel (if current == Nothing then "✓" else "") (Use linked.session Nothing)
                                        :: List.map (\profile -> row (label profile) (sourceLine profile) (if current == Just profile then "✓" else "") (Use linked.session (Just profile))) options
                                    )

                                _ ->
                                    ( "Project default"
                                    , shown.project ++ " · Chats that use the project default follow this choice."
                                    , List.map (\profile -> row (label profile) (sourceLine profile) (if Maybe.andThen .defaultChoice model.current == Just profile then "✓" else "") (UseDefault profile)) options
                                    )

                feedback =
                    case shown.phase of
                        Saving ->
                            [ Html.p [ class "ms-quick-note", attribute "role" "status" ] [ Html.text "Saving…" ] ]

                        Drafting (Just reason) ->
                            [ Html.p [ class "ms-quick-note", attribute "role" "alert" ] [ Html.text reason ] ]

                        _ ->
                            []
            in
            Html.div [ class "ms-quick-layer" ]
                [ Html.div [ class "ms-quick-scrim", onClick (event Close) ] []
                , Html.section [ class "ms-quick", attribute "role" "dialog", attribute "aria-modal" "true", attribute "aria-labelledby" "ms-quick-title", escape (event Close) ]
                    ([ Html.header []
                        [ Html.button [ type_ "button", class "hs-bar-button", onClick (event QuickBack) ] [ Html.text "‹ Back" ]
                        , Html.h2 [ id "ms-quick-title", attribute "tabindex" "-1" ] [ Html.text title ]
                        , Html.button [ type_ "button", class "hs-bar-button", onClick (event Close) ] [ Html.text "Close" ]
                        ]
                     , Html.p [ class "ms-quick-note" ] [ Html.text note ]
                     ]
                        ++ rows
                        ++ (if List.isEmpty rows then [ row "Project model settings" "Configure a model" "›" (Open FromCommands) ] else [])
                        ++ feedback
                    )
                ]

        _ ->
            Html.text ""
