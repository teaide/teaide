module FirstRun exposing (Facts, Msg(..), Source(..), Started(..), Suggestion, Wait(..), answered, blocked, waiting, checklist, draftOf, explain, explanation, fold, held, initializing, notice, onPhone, opened, opener, point, pointed, unpoint, readyBar, refresh, refusal, repositoryBlock, sent, standing, suggestionsBlock, unread, whereFrom)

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


{-| Whether the explanation of how to set a model up is open, and the control that opened it (focus goes back there).
-}
type Explaining
    = Folded
    | Unfolded String


{-| What a goal waits for: the repository, or a model, which a summon by name does not need.
-}
type Wait
    = ForRepository String
    | ForModel String


{-| A goal the person wrote that waits in the field: why, or that nothing is in the way any more.
-}
type Hold
    = Free
    | Held String
    | Ready


{-| How the last attempt to make the project a repository went.
-}
type Attempt
    = NotTried
    | Trying
    | Refused String


{-| Whether the project has had a goal yet.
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
    , pointed : Maybe Int
    , turn : Int
    }


type Msg
    = UseSuggestion Suggestion
    | SetUpModel String
    | FoldExplanation
    | InitRepository
    | WriteGoal


unread : Facts
unread =
    { name = "", environment = KeyUnread, repository = Unread, model = Nothing, suggestions = [], explaining = Folded, hold = Free, initializing = NotTried, pointed = Nothing, turn = 0 }


call : String -> String -> Command
call key tool =
    ToolCall { call = "firstrun:" ++ key, integration = "node", tool = tool, arguments = Encode.object [] }


opened : List Command
opened =
    [ call "here" "here", call "suggestions" "suggestions" ]


refresh : List Command
refresh =
    [ call "here" "here" ]


turned : Facts -> Facts
turned facts =
    { facts | turn = facts.turn + 1 }


explain : String -> Facts -> Facts
explain from facts =
    turned { facts | explaining = Unfolded from }


fold : Facts -> Facts
fold facts =
    turned { facts | explaining = Folded }


opener : Facts -> Maybe String
opener facts =
    case facts.explaining of
        Unfolded from ->
            Just from

        Folded ->
            Nothing


held : String -> Facts -> Facts
held reason facts =
    turned { facts | hold = Held reason }


sent : Facts -> Facts
sent facts =
    turned { facts | hold = Free, pointed = Nothing }


initializing : Facts -> Facts
initializing facts =
    turned { facts | initializing = Trying }


unpoint : Facts -> Facts
unpoint facts =
    turned { facts | pointed = Nothing }


point : Int -> Facts -> Facts
point by facts =
    case List.length facts.suggestions of
        0 ->
            facts

        count ->
            turned
                { facts
                    | pointed =
                    Just
                        (Maybe.withDefault
                            (if by > 0 then
                                0

                             else
                                count - 1
                            )
                            (Maybe.map (\at -> modBy count (at + by)) facts.pointed)
                        )
                }


pointed : Facts -> Maybe Suggestion
pointed facts =
    Maybe.andThen (\at -> List.head (List.drop at facts.suggestions)) facts.pointed


blocked : Facts -> Maybe String
blocked facts =
    Maybe.map
        (\wait ->
            case wait of
                ForRepository reason ->
                    reason

                ForModel reason ->
                    reason
        )
        (waiting facts)


waiting : Facts -> Maybe Wait
waiting facts =
    case facts.repository of
        NoRepository ->
            Just (ForRepository "the folder is a git repository")

        Unborn _ ->
            Just (ForRepository "the repository has its first commit")

        _ ->
            Maybe.andThen
                (\setup ->
                    case setup of
                        ModelSetup.Set { key } ->
                            case key of
                                ModelSetup.Missing variable ->
                                    Just (ForModel (variable ++ " is set"))

                                ModelSetup.Present _ ->
                                    Nothing

                                ModelSetup.NotNeeded ->
                                    Nothing

                        ModelSetup.Unset ->
                            Just (ForModel "a model is set up")

                        ModelSetup.Unreadable _ ->
                            Just (ForModel ".teaide/model.json names a model")
                )
                facts.model


answered : String -> Result String Decode.Value -> Facts -> ( Facts, List Command )
answered key outcome facts =
    Tuple.mapFirst turned
        (case ( String.dropLeft (String.length "firstrun:") key, outcome ) of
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
                                case ( blocked next, facts.hold ) of
                                    ( Nothing, Held _ ) ->
                                        Ready

                                    ( Just reason, Ready ) ->
                                        Held reason

                                    ( _, kept ) ->
                                        kept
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

            ( "init", Err report ) ->
                let
                    said =
                        Decode.map3 (\code step text -> { code = code, step = step, text = text })
                            (Decode.oneOf [ Decode.field "code" Decode.string, Decode.field "error" Decode.string ])
                            (Decode.oneOf [ Decode.field "step" Decode.string, Decode.succeed "" ])
                            (Decode.oneOf [ Decode.field "report" Decode.string, Decode.succeed "" ])

                    firstLine text =
                        Maybe.withDefault text (List.head (List.filter (not << String.isEmpty) (List.map String.trim (String.lines text))))

                    sentence =
                        case Decode.decodeString said report of
                            Ok found ->
                                if found.step == "commit" && (String.contains "user.email" found.text || String.contains "Author identity unknown" found.text) then
                                    "git needs your name and email for the first commit: run git config --global user.name \"Your Name\" and git config --global user.email you@example.com, then try again."

                                else if found.code == "already_a_repository" then
                                    "This folder is a git repository already."

                                else if found.code == "git_failed" then
                                    "git " ++ found.step ++ " did not finish: " ++ firstLine found.text

                                else
                                    firstLine found.text

                            Err _ ->
                                report
                in
                ( { facts | initializing = Refused sentence }, refresh )

            _ ->
                ( facts, [] )
        )


repositoryAsk : Facts -> Maybe { title : String, body : String, action : String }
repositoryAsk facts =
    case facts.repository of
        NoRepository ->
            Just
                { title = "This folder is not a git repository yet"
                , body = "Agents need git to branch. TeaIDE runs git init, writes a .gitignore for build output and secrets if there is none, keeps its own state out of git, and commits what is here."
                , action = "Make it a repository"
                }

        Unborn branch ->
            Just
                { title = "The repository has no commit yet"
                , body = "Agents branch from a commit. TeaIDE commits what git does not ignore as the first commit on " ++ branch ++ "."
                , action = "Make the first commit"
                }

        _ ->
            Nothing


refusal : Facts -> List (Html msg)
refusal facts =
    case facts.initializing of
        Refused problem ->
            [ Html.node "cds-inline-notification"
                [ class "fr-problem"
                , attribute "kind" "error"
                , attribute "low-contrast" ""
                , attribute "hide-close-button" ""
                , attribute "title" "Not a repository yet"
                , attribute "subtitle" problem
                , attribute "role" "alert"
                ]
                []
            ]

        Trying ->
            []

        NotTried ->
            []


repositoryAction : (Msg -> msg) -> String -> String -> { title : String, body : String, action : String } -> Facts -> List (Html msg)
repositoryAction wrap kind identity ask facts =
    case facts.initializing of
        Trying ->
            [ Html.node "cds-inline-loading" [ attribute "status" "active", class "fr-trying" ] [ Html.text "Making it a repository…" ] ]

        _ ->
            [ Html.node "cds-button" [ attribute "kind" kind, attribute "size" "sm", id identity, Html.Events.onClick (wrap InitRepository) ] [ Html.text ask.action ] ]


{-| What carries an expanded state: a plain button, or a Carbon button whose own button inside takes it (kit.js).
-}
type Control
    = Plain
    | Carbon


expanded : Control -> String -> Facts -> Html.Attribute msg
expanded control from facts =
    attribute
        (case control of
            Plain ->
                "aria-expanded"

            Carbon ->
                "data-aria-expanded"
        )
        (if opener facts == Just from then
            "true"

         else
            "false"
        )


explanation : (Msg -> msg) -> String -> Facts -> List (Html msg)
explanation wrap from facts =
    let
        option title snippet =
            [ Html.dt [ class "cds--type-label-01" ] [ Html.text title ]
            , Html.dd [ class "fr-snippet" ]
                [ Html.node "cds-code-snippet" [ attribute "type" "single", attribute "feedback" "Copied", attribute "copy-text" snippet ] [ Html.text snippet ] ]
            ]

        key =
            case facts.environment of
                KeyInEnvironment ->
                    [ Html.p [ class "fr-explain-key cds--type-label-01" ]
                        [ Widget.icon "checkmark--filled" [ class "fr-explain-key-icon fr-explain-key-icon--set" ]
                        , Html.code [ class "cds--type-code-01" ] [ Html.text "ANTHROPIC_API_KEY" ]
                        , Html.text " is set where TeaIDE runs."
                        ]
                    ]

                NoKeyInEnvironment ->
                    [ Html.node "cds-inline-notification"
                        [ class "fr-explain-missing"
                        , attribute "kind" "warning"
                        , attribute "low-contrast" ""
                        , attribute "hide-close-button" ""
                        , attribute "title" "ANTHROPIC_API_KEY is not set where TeaIDE runs"
                        , attribute "subtitle" "For Claude, export it in the shell you start TeaIDE from, then start TeaIDE again."
                        ]
                        []
                    ]

                KeyUnread ->
                    []
    in
    if opener facts == Just from then
        [ Html.div
            [ class "fr-explain cds--layer-two"
            , id "fr-explain"
            , attribute "role" "region"
            , attribute "aria-label" "Set up a model"
            , attribute "tabindex" "-1"
            , Html.Events.on "keydown"
                (Decode.field "key" Decode.string
                    |> Decode.andThen
                        (\pressed ->
                            if pressed == "Escape" then
                                Decode.succeed (wrap FoldExplanation)

                            else
                                Decode.fail pressed
                        )
                )
            ]
            ([ Html.div [ class "fr-explain-head" ]
                [ Html.p [ class "cds--type-heading-compact-01" ] [ Html.text "Set up a model" ]
                , Html.node "cds-icon-button"
                    [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "left", Html.Events.onClick (wrap FoldExplanation) ]
                    [ Widget.icon "close" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text "Close (Esc)" ] ]
                ]
             , Html.p [ class "cds--type-body-compact-01 fr-explain-body" ]
                [ Html.text "Save one of these as "
                , Html.code [ class "cds--type-code-01" ] [ Html.text ".teaide/model.json" ]
                , Html.text " in the project; TeaIDE reads it within seconds."
                ]
             , Html.dl [ class "fr-explain-list" ]
                (option "Claude, through the Anthropic API" "{\"provider\": \"anthropic\", \"model\": \"claude-opus-5-5\"}"
                    ++ option "A program on this machine, such as Claude Code" "{\"provider\": \"command\", \"command\": \"claude\", \"args\": [\"-p\"]}"
                )
             ]
                ++ key
            )
        ]

    else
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


whereFrom : Source -> String
whereFrom source =
    case source of
        Marker marker ->
            marker.marker ++ " · " ++ marker.path ++ ":" ++ String.fromInt marker.line

        Failing failing ->
            "Failing test" ++ Maybe.withDefault "" (Maybe.map (\path -> " · " ++ path) failing.path)

        Issue number ->
            "Issue #" ++ String.fromInt number


suggestionRows : (Msg -> msg) -> Facts -> List (Html msg)
suggestionRows wrap facts =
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
                                [ Widget.icon "idea" [ class "fr-suggestion-icon" ]
                                , Html.span [ class "fr-suggestion-text cds--type-body-compact-01" ] [ Html.text (draftOf suggestion) ]
                                , Html.span [ class "fr-suggestion-source cds--type-code-01" ] [ Html.text (whereFrom suggestion.source) ]
                                ]
                        )
                        found
                )
            ]


notice : String -> Facts -> List (Html msg)
notice draft facts =
    let
        note kind title subtitle =
            [ Html.node "cds-inline-notification"
                [ class "fr-held"
                , attribute "kind" kind
                , attribute "low-contrast" ""
                , attribute "hide-close-button" ""
                , attribute "title" title
                , attribute "subtitle" subtitle
                , attribute "role" "status"
                ]
                []
            ]
    in
    case ( facts.hold, String.isEmpty (String.trim draft) ) of
        ( Held reason, False ) ->
            note "info" "Not sent yet" ("It stays here until " ++ reason ++ "; then send it.")

        ( Ready, False ) ->
            note "success" "Ready to send" "Nothing is in the way any more: press Enter to send it."

        _ ->
            []


onPhone : String -> Facts -> List (Html msg)
onPhone draft facts =
    case ( notice draft facts, blocked facts ) of
        ( [], Just reason ) ->
            [ Html.node "cds-inline-notification"
                [ class "mobile-waits"
                , attribute "kind" "info"
                , attribute "low-contrast" ""
                , attribute "hide-close-button" ""
                , attribute "title" "Goals wait for now"
                , attribute "subtitle" ("What you write here waits until " ++ reason ++ " on your computer.")
                ]
                []
            ]

        ( said, _ ) ->
            said


standing : (Msg -> msg) -> Facts -> List (Html msg)
standing wrap facts =
    let
        link identity label message =
            Html.button
                [ class "sp-link cds--type-label-01"
                , attribute "type" "button"
                , id identity
                , Html.Events.onClick (wrap message)
                ]
                [ Html.text label ]
    in
    case ( repositoryAsk facts, facts.initializing, Maybe.andThen ModelSetup.blocker facts.model ) of
        ( Just _, Trying, _ ) ->
            [ Html.node "cds-inline-loading" [ attribute "status" "active", class "sp-trying" ] [ Html.text "Making it a repository…" ] ]

        ( Just ask, _, _ ) ->
            [ Html.span [ class "sp-state-text" ]
                [ Html.text
                    (case facts.repository of
                        Unborn _ ->
                            "No commit yet"

                        _ ->
                            "Not a git repository yet"
                    )
                ]
            , Html.span [ attribute "aria-hidden" "true", class "sp-dot" ] [ Html.text "·" ]
            , link "sp-init" ask.action InitRepository
            ]

        ( Nothing, _, Just reason ) ->
            [ Html.span [ class "sp-state-text" ] [ Html.text reason ]
            , Html.span [ attribute "aria-hidden" "true", class "sp-dot" ] [ Html.text "·" ]
            , Html.button
                [ class "sp-link cds--type-label-01"
                , attribute "type" "button"
                , id "sp-set-up"
                , attribute "aria-controls" "fr-explain"
                , expanded Plain "sp-set-up" facts
                , Html.Events.onClick (wrap (SetUpModel "sp-set-up"))
                ]
                [ Html.text "Set up a model" ]
            ]

        ( Nothing, _, Nothing ) ->
            Maybe.withDefault []
                (Maybe.map (\_ -> [ Widget.icon "branch" [ class "sp-state-icon" ], Html.span [ class "sp-state-text" ] [ Html.text "Agents make it on a branch; you review the diff" ] ]) facts.model)


repositoryBlock : (Msg -> msg) -> Facts -> List (Html msg)
repositoryBlock wrap facts =
    case repositoryAsk facts of
        Just ask ->
            [ Html.div [ class "fr-repo", attribute "role" "group", attribute "aria-label" ask.title ]
                ([ Html.p [ class "fr-repo-title cds--type-heading-compact-01" ] [ Html.text ask.title ]
                 , Html.p [ class "fr-repo-body cds--type-body-compact-01" ] [ Html.text ask.body ]
                 ]
                    ++ repositoryAction wrap "tertiary" "fr-init" ask facts
                    ++ refusal facts
                )
            ]

        Nothing ->
            []


readyBar : (Msg -> msg) -> Facts -> List (Html msg)
readyBar wrap facts =
    case Maybe.andThen ModelSetup.blocker facts.model of
        Just reason ->
            [ Html.span [ class "fr-model cds--type-label-01" ]
                [ Html.span [ class "fr-model-reason" ] [ Html.text reason ]
                , Html.button
                    [ class "fr-link cds--type-label-01"
                    , attribute "type" "button"
                    , id "fr-set-up"
                    , attribute "aria-controls" "fr-explain"
                    , expanded Plain "fr-set-up" facts
                    , Html.Events.onClick (wrap (SetUpModel "fr-set-up"))
                    ]
                    [ Html.text "Set up a model" ]
                ]
            ]

        Nothing ->
            []


suggestionsBlock : (Msg -> msg) -> Started -> String -> Facts -> List (Html msg)
suggestionsBlock wrap started draft facts =
    notice draft facts
        ++ explanation wrap "fr-set-up" facts
        ++ (case ( started, String.isEmpty (String.trim draft) ) of
                ( NoGoalYet, True ) ->
                    suggestionRows wrap facts

                _ ->
                    []
           )


checklist : (Msg -> msg) -> Facts -> Html msg
checklist wrap facts =
    let
        step state title detail action below =
            let
                ( named, glyph ) =
                    case state of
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
                ([ Widget.icon glyph [ class "fr-step-icon" ]
                 , Html.span [ class "fr-step-text" ]
                    [ Html.span [ class "fr-step-title cds--type-heading-compact-01" ] [ Html.text title ]
                    , Html.span [ class "fr-step-detail cds--type-body-compact-01" ] [ Html.text detail ]
                    ]
                 , Html.span [ class "fr-step-action" ] action
                 ]
                    ++ (case below of
                            [] ->
                                []

                            _ ->
                                [ Html.div [ class "fr-step-below" ] below ]
                       )
                )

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
                    step Reading "Repository" "Reading the checkout…" [] []

                ( OnBranch branch, _ ) ->
                    step Done "Repository" ("On " ++ branch ++ "; agents branch from here.") [] []

                ( Detached commit, _ ) ->
                    step Done "Repository" ("At commit " ++ commit ++ "; agents branch from here.") [] []

                ( _, Just ask ) ->
                    step InTheWay ask.title ask.body (repositoryAction wrap repositoryKind "fr-init" ask facts) (refusal facts)

                ( _, Nothing ) ->
                    step Reading "Repository" "" [] []

        model =
            case facts.model of
                Nothing ->
                    step Reading "Model" "Reading .teaide/model.json…" [] []

                Just setup ->
                    case ModelSetup.blocker setup of
                        Just _ ->
                            step InTheWay
                                "Model"
                                (ModelSetup.detail setup)
                                (button modelKind
                                    "Set up a model"
                                    (SetUpModel "fr-set-up-step")
                                    [ id "fr-set-up-step"
                                    , attribute "aria-controls" "fr-explain"
                                    , expanded Carbon "fr-set-up-step" facts
                                    ]
                                )
                                (explanation wrap "fr-set-up-step" facts)

                        Nothing ->
                            step Done "Model" (String.join " " (List.filter (not << String.isEmpty) [ ModelSetup.name setup ++ ".", ModelSetup.detail setup ])) [] []

        goal =
            step ToDo "First goal" "Say what should change; it comes back as a diff for your review." (button goalKind "Write a goal" WriteGoal [ id "fr-write-goal", attribute "title" "Write a goal (⌘I)" ]) []
    in
    Html.div [ class "fr-setup", attribute "data-setup" "" ]
        ([ Html.h2 [ class "fr-setup-title cds--type-heading-compact-01" ]
            [ Html.text
                (if String.isEmpty facts.name then
                    "Before the first goal"

                 else
                    "Before " ++ facts.name ++ "'s first goal"
                )
            ]
         , Html.ul [ class "fr-steps", attribute "aria-label" "Before the first goal" ] [ repository, model, goal ]
         ]
            ++ suggestionRows wrap facts
        )
