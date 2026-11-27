module FirstRun exposing (Facts, Msg(..), Placement(..), Source(..), Started(..), Suggestion, answered, blocked, checklist, draftOf, explain, fold, held, opened, readyBar, refresh, repositoryBlock, suggestionsBlock, unread)

{-| What comes before a project's first goal: its repository, the model its agents use, the goals its repository suggests.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import ModelSetup
import Protocol exposing (Command(..))
import Widget


type Repository
    = Unread
    | OnBranch String
    | Detached String
    | Unborn String
    | NoRepository


{-| Where a suggestion comes from, as the core found it in the repository.
-}
type Source
    = Marker { marker : String, path : String, line : Int }
    | Failing { test : String, path : Maybe String }
    | Issue Int


type alias Suggestion =
    { goal : String, source : Source }


{-| Whether the explanation of how to set a model up is open.
-}
type Explaining
    = Folded
    | Unfolded


{-| A goal the person wrote that waits in the composer, and why.
-}
type Hold
    = Free
    | Held String


{-| How the last attempt to make the project a repository went.
-}
type Attempt
    = NotTried
    | Refused String


{-| Whether the project has had a goal yet: the setup shows only before the first.
-}
type Started
    = NoGoalYet
    | GoalsGiven


{-| How far one step before the first goal is: read yet or not, done, in the way, or still to do.
-}
type Standing
    = Reading
    | Done
    | InTheWay
    | ToDo


{-| Where the setup is drawn: in the empty editor area (the Classic IDE), or with the composer (every other place).
-}
type Placement
    = InEditor
    | InComposer


{-| Whether TeaIDE's environment holds an Anthropic key, as node.here reads ANTHROPIC_API_KEY.
-}
type Environment
    = KeyUnread
    | KeyInEnvironment
    | NoKeyInEnvironment


type alias Facts =
    { name : String
    , environment : Environment
    , repository : Repository
    , model : Maybe ModelSetup.Setup
    , suggestions : List Suggestion
    , explaining : Explaining
    , hold : Hold
    , initializing : Attempt
    }


type Msg
    = UseSuggestion Suggestion
    | SetUpModel
    | FoldExplanation
    | InitRepository
    | WriteGoal


unread : Facts
unread =
    { name = "", environment = KeyUnread, repository = Unread, model = Nothing, suggestions = [], explaining = Folded, hold = Free, initializing = NotTried }


call : String -> String -> Command
call key tool =
    ToolCall { call = "firstrun:" ++ key, integration = "node", tool = tool, arguments = Encode.object [] }


opened : List Command
opened =
    [ call "here" "here", call "suggestions" "suggestions" ]


refresh : List Command
refresh =
    [ call "here" "here" ]


explain : Facts -> Facts
explain facts =
    { facts | explaining = Unfolded }


fold : Facts -> Facts
fold facts =
    { facts | explaining = Folded }


held : String -> Facts -> Facts
held reason facts =
    { facts | hold = Held reason }


blocked : Facts -> Maybe String
blocked facts =
    case facts.repository of
        NoRepository ->
            Just "Your goal waits here until the folder is a git repository."

        Unborn _ ->
            Just "Your goal waits here until the repository has its first commit."

        _ ->
            Maybe.andThen
                (\setup ->
                    case setup of
                        ModelSetup.Set { key } ->
                            case key of
                                ModelSetup.Missing variable ->
                                    Just ("Your goal waits here until " ++ variable ++ " is set.")

                                ModelSetup.Present _ ->
                                    Nothing

                                ModelSetup.NotNeeded ->
                                    Nothing

                        ModelSetup.Unset ->
                            Just "Your goal waits here until a model is set up."

                        ModelSetup.Unreadable _ ->
                            Just "Your goal waits here until .teaide/model.json names a model."
                )
                facts.model


answered : String -> Result String Decode.Value -> Facts -> ( Facts, List Command )
answered key outcome facts =
    case ( String.dropLeft (String.length "firstrun:") key, outcome ) of
        ( "here", Ok value ) ->
            let
                read =
                    Decode.map4 (\name found setup environment -> { name = name, repository = found, model = setup, environment = environment })
                        (Decode.oneOf [ Decode.field "name" Decode.string, Decode.succeed "" ])
                        (Decode.field "repository"
                            (Decode.oneOf
                                [ Decode.map OnBranch (Decode.field "on" Decode.string)
                                , Decode.map Detached (Decode.field "detached" Decode.string)
                                , Decode.map Unborn (Decode.field "unborn" Decode.string)
                                , Decode.succeed NoRepository
                                ]
                            )
                        )
                        (Decode.field "model" ModelSetup.decoder)
                        (Decode.oneOf
                            [ Decode.at [ "environment", "anthropic", "key" ] Decode.string
                                |> Decode.map
                                    (\state ->
                                        if state == "present" then
                                            KeyInEnvironment

                                        else
                                            NoKeyInEnvironment
                                    )
                            , Decode.succeed KeyUnread
                            ]
                        )
            in
            case Decode.decodeValue read value of
                Ok found ->
                    let
                        next =
                            { facts | name = found.name, repository = found.repository, model = Just found.model, environment = found.environment }
                    in
                    ( { next
                        | hold =
                            case blocked next of
                                Nothing ->
                                    Free

                                Just _ ->
                                    facts.hold
                      }
                    , []
                    )

                Err _ ->
                    ( facts, [] )

        ( "suggestions", Ok value ) ->
            let
                source =
                    Decode.field "kind" Decode.string
                        |> Decode.andThen
                            (\kind ->
                                case kind of
                                    "marker" ->
                                        Decode.map3 (\marker path line -> Marker { marker = marker, path = path, line = line })
                                            (Decode.field "marker" Decode.string)
                                            (Decode.field "path" Decode.string)
                                            (Decode.field "line" Decode.int)

                                    "failing" ->
                                        Decode.map2 (\test path -> Failing { test = test, path = path }) (Decode.field "test" Decode.string) (Decode.maybe (Decode.field "path" Decode.string))

                                    "issue" ->
                                        Decode.map Issue (Decode.field "number" Decode.int)

                                    other ->
                                        Decode.fail other
                            )
            in
            ( { facts
                | suggestions =
                    Result.withDefault facts.suggestions
                        (Decode.decodeValue (Decode.field "suggestions" (Decode.list (Decode.map2 Suggestion (Decode.field "goal" Decode.string) (Decode.field "source" source)))) value)
              }
            , []
            )

        ( "init", Ok _ ) ->
            ( { facts | initializing = NotTried }, opened )

        ( "init", Err text ) ->
            ( { facts | initializing = Refused text }, [] )

        _ ->
            ( facts, [] )


repositoryAsk : Facts -> Maybe { title : String, body : String, action : String }
repositoryAsk facts =
    case facts.repository of
        NoRepository ->
            Just
                { title = "This folder is not a git repository yet"
                , body = "Agents work on branches of their own, so the project needs git. TeaIDE runs git init, keeps its own state out of git and commits the files that are here."
                , action = "Make it a repository"
                }

        Unborn branch ->
            Just
                { title = "The repository has no commit yet"
                , body = "Agents branch from a commit. TeaIDE commits the files git does not ignore as the first commit on " ++ branch ++ "."
                , action = "Make the first commit"
                }

        _ ->
            Nothing


refusal : Facts -> List (Html msg)
refusal facts =
    case facts.initializing of
        Refused problem ->
            [ Html.p [ class "fr-problem cds--type-label-01", attribute "role" "alert" ] [ Html.text problem ] ]

        NotTried ->
            []


explanation : (Msg -> msg) -> Facts -> List (Html msg)
explanation wrap facts =
    let
        option title snippet =
            [ Html.dt [ class "cds--type-label-01" ] [ Html.text title ]
            , Html.dd [ class "fr-snippet" ]
                [ Html.code [ class "cds--type-code-01" ] [ Html.text snippet ]
                , Html.node "cds-copy-button" [ attribute "feedback" "Copied", attribute "button-label" "Copy" ] [ Html.text snippet ]
                ]
            ]
    in
    case facts.explaining of
        Unfolded ->
            [ Html.div [ class "fr-explain", id "fr-explain", attribute "role" "region", attribute "aria-label" "Setting up a model", attribute "tabindex" "-1" ]
                [ Html.div [ class "fr-explain-head" ]
                    [ Html.p [ class "cds--type-heading-compact-01" ] [ Html.text "Set up a model" ]
                    , Html.node "cds-icon-button"
                        [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "left", Html.Events.onClick (wrap FoldExplanation) ]
                        [ Widget.icon "close" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text "Close" ] ]
                    ]
                , Html.p [ class "cds--type-body-compact-01 fr-explain-body" ] [ Html.text "The project's .teaide/model.json names the model its agents use. Save one of these as that file; TeaIDE reads it within seconds." ]
                , Html.dl [ class "fr-explain-list" ]
                    (option
                        (case facts.environment of
                            KeyInEnvironment ->
                                "Claude: ANTHROPIC_API_KEY is set where TeaIDE runs"

                            NoKeyInEnvironment ->
                                "Claude: needs ANTHROPIC_API_KEY where TeaIDE runs; it is not set now"

                            KeyUnread ->
                                "Claude, with your key in ANTHROPIC_API_KEY"
                        )
                        "{\"provider\": \"anthropic\", \"model\": \"claude-opus-5-5\"}"
                        ++ option "A program on this machine that reads the prompt on stdin" "{\"provider\": \"command\", \"command\": \"claude\", \"args\": [\"-p\"]}"
                    )
                ]
            ]

        Folded ->
            []


draftOf : Suggestion -> String
draftOf suggestion =
    case suggestion.source of
        Marker _ ->
            Maybe.withDefault suggestion.goal (List.head (String.split " (" suggestion.goal))

        Failing _ ->
            suggestion.goal

        Issue _ ->
            suggestion.goal


suggestionRows : (Msg -> msg) -> Facts -> List (Html msg)
suggestionRows wrap facts =
    let
        whereFrom source =
            case source of
                Marker marker ->
                    marker.marker ++ " · " ++ marker.path ++ ":" ++ String.fromInt marker.line

                Failing failing ->
                    "Failing test" ++ Maybe.withDefault "" (Maybe.map (\path -> " · " ++ path) failing.path)

                Issue number ->
                    "Issue #" ++ String.fromInt number
    in
    case facts.suggestions of
        [] ->
            []

        found ->
            [ Html.div [ class "fr-suggestions", attribute "role" "group", attribute "aria-label" "Goals this repository suggests" ]
                (Html.p [ class "fr-suggestions-label cds--type-label-01" ] [ Html.text "From this repository" ]
                    :: List.map
                        (\suggestion ->
                            Html.button
                                [ class "fr-suggestion", attribute "type" "button", Html.Events.onClick (wrap (UseSuggestion suggestion)) ]
                                [ Html.span [ class "fr-suggestion-text cds--type-body-compact-01" ] [ Html.text (draftOf suggestion) ]
                                , Html.span [ class "fr-suggestion-source cds--type-code-01" ] [ Html.text (whereFrom suggestion.source) ]
                                ]
                        )
                        found
                )
            ]


repositoryBlock : (Msg -> msg) -> Placement -> Facts -> List (Html msg)
repositoryBlock wrap placement facts =
    case ( placement, repositoryAsk facts ) of
        ( InComposer, Just ask ) ->
            [ Html.div [ class "fr-repo", attribute "role" "group", attribute "aria-label" ask.title ]
                ([ Html.p [ class "fr-repo-title cds--type-heading-compact-01" ] [ Html.text ask.title ]
                 , Html.p [ class "fr-repo-body cds--type-body-compact-01" ] [ Html.text ask.body ]
                 , Html.node "cds-button" [ attribute "kind" "tertiary", attribute "size" "sm", id "fr-init", Html.Events.onClick (wrap InitRepository) ] [ Html.text ask.action ]
                 ]
                    ++ refusal facts
                )
            ]

        _ ->
            []


readyBar : (Msg -> msg) -> Placement -> Facts -> List (Html msg)
readyBar wrap placement facts =
    case ( placement, Maybe.andThen ModelSetup.blocker facts.model ) of
        ( InComposer, Just reason ) ->
            [ Html.span [ class "fr-model cds--type-label-01" ]
                [ Html.span [ class "fr-model-reason" ] [ Html.text reason ]
                , Html.button
                    [ class "fr-link cds--type-label-01"
                    , attribute "type" "button"
                    , id "fr-set-up"
                    , attribute "aria-controls" "fr-explain"
                    , attribute "aria-expanded"
                        (case facts.explaining of
                            Unfolded ->
                                "true"

                            Folded ->
                                "false"
                        )
                    , Html.Events.onClick (wrap SetUpModel)
                    ]
                    [ Html.text "Set up a model" ]
                ]
            ]

        _ ->
            []


suggestionsBlock : (Msg -> msg) -> Placement -> Started -> String -> Facts -> List (Html msg)
suggestionsBlock wrap placement started draft facts =
    (case facts.hold of
        Held reason ->
            [ Html.node "cds-inline-notification"
                [ class "fr-held"
                , attribute "kind" "info"
                , attribute "low-contrast" ""
                , attribute "hide-close-button" ""
                , attribute "title" "Not sent yet"
                , attribute "subtitle" reason
                , attribute "role" "status"
                ]
                []
            ]

        Free ->
            []
    )
        ++ (case placement of
                InComposer ->
                    explanation wrap facts
                        ++ (case ( started, String.isEmpty (String.trim draft) ) of
                                ( NoGoalYet, True ) ->
                                    suggestionRows wrap facts

                                _ ->
                                    []
                           )

                InEditor ->
                    []
           )


checklist : (Msg -> msg) -> Facts -> Html msg
checklist wrap facts =
    let
        step standing title detail action =
            let
                ( named, glyph ) =
                    case standing of
                        Reading ->
                            ( "reading", "circle-dash" )

                        Done ->
                            ( "done", "checkmark--filled" )

                        InTheWay ->
                            ( "blocked", "warning--alt--filled" )

                        ToDo ->
                            ( "todo", "circle-dash" )
            in
            Html.li [ class ("fr-step fr-step--" ++ named) ]
                [ Widget.icon glyph [ class "fr-step-icon" ]
                , Html.span [ class "fr-step-text" ]
                    [ Html.span [ class "fr-step-title cds--type-heading-compact-01" ] [ Html.text title ]
                    , Html.span [ class "fr-step-detail cds--type-body-compact-01" ] [ Html.text detail ]
                    ]
                , Html.span [ class "fr-step-action" ] action
                ]

        button kind label message extra =
            [ Html.node "cds-button" ([ attribute "kind" kind, attribute "size" "sm", Html.Events.onClick (wrap message) ] ++ extra) [ Html.text label ] ]

        ( repositoryKind, modelKind, goalKind ) =
            case ( repositoryAsk facts, Maybe.andThen ModelSetup.blocker facts.model ) of
                ( Just _, _ ) ->
                    ( "primary", "tertiary", "ghost" )

                ( Nothing, Just _ ) ->
                    ( "tertiary", "primary", "ghost" )

                ( Nothing, Nothing ) ->
                    ( "tertiary", "tertiary", "primary" )

        repository =
            case ( facts.repository, repositoryAsk facts ) of
                ( Unread, _ ) ->
                    step Reading "Repository" "Reading the checkout…" []

                ( OnBranch branch, _ ) ->
                    step Done "Repository" ("On " ++ branch ++ "; agents branch from here.") []

                ( Detached commit, _ ) ->
                    step Done "Repository" ("At commit " ++ commit ++ "; agents branch from here.") []

                ( _, Just ask ) ->
                    step InTheWay ask.title ask.body (button repositoryKind ask.action InitRepository [ id "fr-init" ])

                ( _, Nothing ) ->
                    step Reading "Repository" "" []

        model =
            case facts.model of
                Nothing ->
                    step Reading "Model" "Reading .teaide/model.json…" []

                Just setup ->
                    case ModelSetup.blocker setup of
                        Just _ ->
                            step InTheWay
                                "Model"
                                (ModelSetup.detail setup)
                                (button modelKind
                                    "Set up a model"
                                    SetUpModel
                                    [ id "fr-set-up-step"
                                    , attribute "aria-controls" "fr-explain"
                                    , attribute "aria-expanded"
                                        (case facts.explaining of
                                            Unfolded ->
                                                "true"

                                            Folded ->
                                                "false"
                                        )
                                    ]
                                )

                        Nothing ->
                            step Done "Model" (String.join " " (List.filter (not << String.isEmpty) [ ModelSetup.name setup ++ ".", ModelSetup.detail setup ])) []

        goal =
            step ToDo "First goal" "Say what should change; the change comes back to you as a diff to review." (button goalKind "Write a goal" WriteGoal [ id "fr-write-goal", attribute "title" "Write a goal (⌘I)" ])
    in
    Html.div [ class "fr-setup", attribute "data-setup" "" ]
        ([ Html.h2 [ class "fr-setup-title cds--type-heading-03" ]
            [ Html.text
                (if String.isEmpty facts.name then
                    "Set up for agents"

                 else
                    "Set up " ++ facts.name ++ " for agents"
                )
            ]
         , Html.ul [ class "fr-steps", attribute "aria-label" "Before the first goal" ] [ repository, model, goal ]
         ]
            ++ refusal facts
            ++ explanation wrap facts
            ++ suggestionRows wrap facts
            ++ [ Html.p [ class "fr-setup-keys cds--type-label-01" ]
                    (List.concatMap
                        (\( keys, text ) -> [ Html.span [ class "fr-setup-key" ] (List.map (\key -> Html.kbd [ class "wb-key cds--type-label-01" ] [ Html.text key ]) keys ++ [ Html.text text ]) ])
                        [ ( [ "⌘", "I" ], "Write a goal" ), ( [ "⌘", "P" ], "Find a file" ), ( [ "⇧", "⌘", "P" ], "Run a command" ), ( [ "⇧", "⌘", "F" ], "Find in files" ) ]
                    )
               ]
        )
