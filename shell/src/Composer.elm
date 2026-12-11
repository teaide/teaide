module Composer exposing (Composer, Item(..), Diagnosis, Mention, Msg(..), chosen, context, drafted, empty, encode, kindOf, label, listed, mentioning, answered, setMode, sourceLabel, suggestions, switcher, update, view, withItem)

{-| The command line's composer: Ask or Goal, the context items the person attached, and the @-mention list that offers files, symbols, terminals, commits and problems.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id)
import Html.Events
import Html.Keyed
import Json.Decode as Decode
import Json.Encode as Encode
import Protocol exposing (CommandMode(..), ContextSource(..))


{-| What a goal or a question is pointed at, before the core reads it.
-}
type Item
    = File String
    | Lines { path : String, first : Int, last : Int }
    | Selection { path : String, first : Int, last : Int, text : String }
    | Symbol { name : String, path : String, line : Int }
    | Terminal { id : String, title : String }
    | Output { terminal : String, text : String }
    | Commit { hash : String, subject : String }
    | Problem { path : String, line : Int, message : String }
    | Thread { id : String, title : String }


{-| A problem the Code screen knows, offered as a mention.
-}
type alias Diagnosis =
    { path : String, line : Int, message : String }


{-| An @-mention being typed: what follows the @, what each source answered for it, and the highlighted suggestion.
-}
type alias Mention =
    { query : String, files : List String, symbols : List Item, terminals : List Item, commits : List Item, chosen : Int }


{-| Whether the draft ends in an @-mention.
-}
type Mentioning
    = Quiet
    | Typing Mention


type alias Composer =
    { mode : CommandMode, items : List Item, mentioning : Mentioning }


type Msg
    = Moved Int
    | Picked Item
    | Removed Int
    | Switched CommandMode
    | Dismissed


empty : Composer
empty =
    { mode = GoalMode, items = [], mentioning = Quiet }


setMode : CommandMode -> Composer -> Composer
setMode mode composer =
    { composer | mode = mode }


withItem : Item -> Composer -> Composer
withItem item composer =
    if List.member item composer.items then
        composer

    else
        { composer | items = composer.items ++ [ item ] }


mentioning : Composer -> Maybe Mention
mentioning composer =
    case composer.mentioning of
        Quiet ->
            Nothing

        Typing mention ->
            Just mention


drafted : String -> Composer -> ( Composer, List Protocol.Command )
drafted draft composer =
    let
        last =
            Maybe.withDefault "" (List.head (List.reverse (String.split " " draft)))

        asks query =
            Protocol.FileList { query = query }
                :: Protocol.ToolCall { call = "mention:terminals", integration = "terminal", tool = "pty_list", arguments = Encode.object [] }
                :: Protocol.ToolCall { call = "mention:commits", integration = "git", tool = "git_log", arguments = Encode.object [] }
                :: (if String.length query >= 2 then
                        [ Protocol.ToolCall { call = "mention:symbols:" ++ query, integration = "lsp", tool = "lsp_workspace_symbols", arguments = Encode.object [ ( "query", Encode.string query ) ] } ]

                    else
                        []
                   )
    in
    case ( String.startsWith "@" last, composer.mentioning ) of
        ( True, Typing mention ) ->
            if mention.query == String.dropLeft 1 last then
                ( composer, [] )

            else
                ( { composer | mentioning = Typing { mention | query = String.dropLeft 1 last, chosen = 0 } }, asks (String.dropLeft 1 last) )

        ( True, Quiet ) ->
            ( { composer | mentioning = Typing { query = String.dropLeft 1 last, files = [], symbols = [], terminals = [], commits = [], chosen = 0 } }, asks (String.dropLeft 1 last) )

        ( False, _ ) ->
            ( { composer | mentioning = Quiet }, [] )


listed : String -> List String -> Composer -> Maybe Composer
listed query paths composer =
    case composer.mentioning of
        Typing mention ->
            if mention.query == query then
                Just { composer | mentioning = Typing { mention | files = List.take 6 paths } }

            else
                Nothing

        Quiet ->
            Nothing


answered : String -> Decode.Value -> Composer -> Maybe Composer
answered call value composer =
    let
        decoded decoder =
            Result.withDefault [] (Decode.decodeValue decoder value)
    in
    case composer.mentioning of
        Quiet ->
            Nothing

        Typing mention ->
            if call == "mention:terminals" then
                Just
                    { composer
                        | mentioning =
                            Typing
                                { mention
                                    | terminals =
                                        decoded
                                            (Decode.field "sessions"
                                                (Decode.list
                                                    (Decode.map2 (\key title -> Terminal { id = key, title = title })
                                                        (Decode.field "id" Decode.string)
                                                        (Decode.oneOf [ Decode.field "title" Decode.string, Decode.field "id" Decode.string ])
                                                    )
                                                )
                                            )
                                }
                    }

            else if call == "mention:commits" then
                Just
                    { composer
                        | mentioning =
                            Typing
                                { mention
                                    | commits =
                                        List.take 20
                                            (decoded
                                                (Decode.field "commits"
                                                    (Decode.list
                                                        (Decode.map2 (\hash subject -> Commit { hash = hash, subject = subject })
                                                            (Decode.field "hash" Decode.string)
                                                            (Decode.field "subject" Decode.string)
                                                        )
                                                    )
                                                )
                                            )
                                }
                    }

            else if call == "mention:symbols:" ++ mention.query then
                Just
                    { composer
                        | mentioning =
                            Typing
                                { mention
                                    | symbols =
                                        List.take 6
                                            (decoded
                                                (Decode.field "symbols"
                                                    (Decode.list
                                                        (Decode.map3 (\name path line -> Symbol { name = name, path = path, line = line })
                                                            (Decode.field "name" Decode.string)
                                                            (Decode.field "path" Decode.string)
                                                            (Decode.field "line" Decode.int)
                                                        )
                                                    )
                                                )
                                            )
                                }
                    }

            else if String.startsWith "mention:" call then
                Just composer

            else
                Nothing


suggestions : List Diagnosis -> Mention -> List Item
suggestions problems mention =
    let
        query =
            String.toLower mention.query

        matches text =
            String.contains query (String.toLower text)

        kept item =
            matches (label item)
    in
    List.take 12
        (List.map File mention.files
            ++ mention.symbols
            ++ List.filter kept mention.terminals
            ++ List.take 4 (List.filter kept mention.commits)
            ++ List.take 4 (List.filter kept (List.map Problem problems))
        )


chosen : List Diagnosis -> Composer -> Maybe Item
chosen problems composer =
    Maybe.andThen
        (\mention -> List.head (List.drop mention.chosen (suggestions problems mention)))
        (mentioning composer)


update : List Diagnosis -> Msg -> String -> Composer -> ( Composer, String )
update problems msg draft composer =
    case msg of
        Moved delta ->
            ( case composer.mentioning of
                Typing mention ->
                    { composer | mentioning = Typing { mention | chosen = clamp 0 (max 0 (List.length (suggestions problems mention) - 1)) (mention.chosen + delta) } }

                Quiet ->
                    composer
            , draft
            )

        Picked item ->
            let
                words =
                    String.split " " draft

                kept =
                    String.join " " (List.take (List.length words - 1) words)
            in
            ( withItem item { composer | mentioning = Quiet }
            , if String.isEmpty kept then
                ""

              else
                kept ++ " "
            )

        Removed index ->
            ( { composer | items = List.take index composer.items ++ List.drop (index + 1) composer.items }, draft )

        Switched mode ->
            ( { composer | mode = mode }, draft )

        Dismissed ->
            ( { composer | mentioning = Quiet }, draft )


kindOf : Item -> String
kindOf item =
    case item of
        File _ ->
            "File"

        Lines _ ->
            "Lines"

        Selection _ ->
            "Selection"

        Symbol _ ->
            "Symbol"

        Terminal _ ->
            "Terminal"

        Output _ ->
            "Output"

        Commit _ ->
            "Commit"

        Problem _ ->
            "Problem"

        Thread _ ->
            "Thread"


encode : Item -> Encode.Value
encode item =
    let
        object kind fields =
            Encode.object (( "kind", Encode.string kind ) :: fields)
    in
    case item of
        File path ->
            object "file" [ ( "path", Encode.string path ) ]

        Lines lines ->
            object "lines" [ ( "path", Encode.string lines.path ), ( "first", Encode.int lines.first ), ( "last", Encode.int lines.last ) ]

        Selection selection ->
            object "selection" [ ( "path", Encode.string selection.path ), ( "first", Encode.int selection.first ), ( "last", Encode.int selection.last ), ( "text", Encode.string selection.text ) ]

        Symbol symbol ->
            object "symbol" [ ( "name", Encode.string symbol.name ), ( "path", Encode.string symbol.path ), ( "line", Encode.int symbol.line ) ]

        Terminal terminal ->
            object "terminal" [ ( "terminal", Encode.string terminal.id ) ]

        Output output ->
            object "output" [ ( "terminal", Encode.string output.terminal ), ( "text", Encode.string output.text ) ]

        Commit commit ->
            object "commit" [ ( "hash", Encode.string commit.hash ) ]

        Problem problem ->
            object "problem" [ ( "path", Encode.string problem.path ), ( "line", Encode.int problem.line ), ( "message", Encode.string problem.message ) ]

        Thread thread ->
            object "conversation" [ ( "conversation", Encode.string thread.id ) ]


label : Item -> String
label item =
    case item of
        File path ->
            path

        Lines lines ->
            lines.path
                ++ ":"
                ++ String.fromInt lines.first
                ++ (if lines.last == lines.first then
                        ""

                    else
                        "–" ++ String.fromInt lines.last
                   )

        Selection selection ->
            spanned selection.path selection.first selection.last

        Symbol symbol ->
            symbol.name ++ " · " ++ symbol.path ++ ":" ++ String.fromInt symbol.line

        Terminal terminal ->
            "Terminal " ++ terminal.title

        Output output ->
            "Output of terminal " ++ output.terminal

        Commit commit ->
            String.left 7 commit.hash ++ " " ++ commit.subject

        Problem problem ->
            problem.path ++ ":" ++ String.fromInt problem.line ++ " " ++ problem.message

        Thread thread ->
            thread.title


sourceLabel : ContextSource -> String
sourceLabel source =
    case source of
        OfFile file ->
            file.path

        OfLines lines ->
            spanned lines.path lines.first lines.last

        OfSelection selection ->
            spanned selection.path selection.first selection.last

        OfSymbol symbol ->
            symbol.name ++ " · " ++ symbol.path ++ ":" ++ String.fromInt symbol.line

        OfTerminal terminal ->
            "Terminal " ++ terminal.terminal

        OfOutput output ->
            "Output of terminal " ++ output.terminal

        OfCommit commit ->
            "Commit " ++ String.left 7 commit.hash

        OfDiff diff ->
            "Changes in " ++ diff.path

        OfAttachment attachment ->
            attachment.name

        OfProblem problem ->
            problem.path ++ ":" ++ String.fromInt problem.line

        OfUrl url ->
            url.url

        OfTool tool ->
            tool.integration ++ "." ++ tool.tool

        OfGoal goal ->
            "Goal " ++ Protocol.goalIdToString goal.goal

        OfConversation conversation ->
            "Thread " ++ String.right 6 (Protocol.conversationIdToString conversation.conversation)


spanned : String -> Int -> Int -> String
spanned path first last =
    if first == last then
        path ++ ":" ++ String.fromInt first

    else
        path ++ ":" ++ String.fromInt first ++ "–" ++ String.fromInt last




switcher : (Msg -> msg) -> Composer -> Html msg
switcher wrap composer =
    Html.node "cds-content-switcher"
        [ attribute "size" "sm"
        , attribute "low-contrast" ""
        , id "command-mode"
        , attribute "value"
            (case composer.mode of
                GoalMode ->
                    "goal"

                AskMode ->
                    "ask"
            )
        , Html.Events.on "cds-content-switcher-selected"
            (Decode.at [ "detail", "item", "value" ] Decode.string
                |> Decode.andThen
                    (\value ->
                        case value of
                            "ask" ->
                                Decode.succeed (wrap (Switched AskMode))

                            "goal" ->
                                Decode.succeed (wrap (Switched GoalMode))

                            other ->
                                Decode.fail other
                    )
            )
        ]
        [ Html.node "cds-content-switcher-item"
            (attribute "value" "goal"
                :: (case composer.mode of
                        GoalMode ->
                            [ attribute "selected" "" ]

                        AskMode ->
                            []
                   )
            )
            [ Html.text "Goal" ]
        , Html.node "cds-content-switcher-item"
            (attribute "value" "ask"
                :: (case composer.mode of
                        AskMode ->
                            [ attribute "selected" "" ]

                        GoalMode ->
                            []
                   )
            )
            [ Html.text "Ask" ]
        ]


view : List Diagnosis -> (Msg -> msg) -> Composer -> Html msg
view problems wrap composer =
    Html.div [ class "cds--layer-one command-panel", id "command-panel" ]
        [ Html.div [ class "cds--stack-vertical cds--stack-scale-3" ]
            (Html.div [ class "cds--stack-horizontal cds--stack-scale-3 command-panel-head" ]
                [ switcher wrap composer
                , Html.p [ class "cds--type-helper-text-01 tone-muted" ]
                    [ Html.text
                        (case composer.mode of
                            GoalMode ->
                                "Agents plan and change code; diffs come to the review queue. Type @ to add context."

                            AskMode ->
                                "A read-only answer with sources; nothing changes and no goal starts. Type @ to add context."
                        )
                    ]
                ]
                :: context problems wrap composer
            )
        ]


context : List Diagnosis -> (Msg -> msg) -> Composer -> List (Html msg)
context problems wrap composer =
    let
        tags =
            Html.Keyed.node "div"
                [ class "cds--stack-horizontal cds--stack-scale-3 command-context", attribute "aria-label" "Context" ]
                (List.indexedMap
                    (\index item ->
                        ( kindOf item ++ ":" ++ label item
                        , Html.node "cds-dismissible-tag"
                            [ attribute "size" "sm"
                            , attribute "type" "gray"
                            , attribute "text" (label item)
                            , attribute "tag-title" (kindOf item)
                            , attribute "dismiss-tooltip-label" "Remove from the context"
                            , Html.Events.on "cds-dismissible-tag-closed" (Decode.succeed (wrap (Removed index)))
                            ]
                            []
                        )
                    )
                    composer.items
                )

        menu =
            case composer.mentioning of
                Quiet ->
                    []

                Typing mention ->
                    case suggestions problems mention of
                        [] ->
                            [ Html.div [ class "cds--list-box cds--list-box--expanded command-mentions" ]
                                [ Html.div [ class "cds--list-box__menu", attribute "role" "listbox", attribute "aria-label" "Mentions", id "command-mentions" ]
                                    [ Html.div [ class "cds--list-box__menu-item" ] [ Html.div [ class "cds--list-box__menu-item__option cds--type-helper-text-01" ] [ Html.text "Type after @ to find files, symbols, terminals, commits and problems" ] ] ]
                                ]
                            ]

                        offered ->
                            [ Html.div [ class "cds--list-box cds--list-box--expanded command-mentions" ]
                                [ Html.div [ class "cds--list-box__menu", attribute "role" "listbox", attribute "aria-label" "Mentions", id "command-mentions" ]
                                    (List.indexedMap
                                        (\index item ->
                                            Html.div
                                                [ class
                                                    (if index == mention.chosen then
                                                        "cds--list-box__menu-item cds--list-box__menu-item--highlighted"

                                                     else
                                                        "cds--list-box__menu-item"
                                                    )
                                                , attribute "role" "option"
                                                , attribute "data-kind" (String.toLower (kindOf item))
                                                , Html.Events.preventDefaultOn "mousedown" (Decode.succeed ( wrap (Picked item), True ))
                                                ]
                                                [ Html.div [ class "cds--list-box__menu-item__option command-mention" ]
                                                    [ Html.span [ class "cds--tag cds--tag--sm cds--tag--outline" ] [ Html.span [ class "cds--tag__label" ] [ Html.text (kindOf item) ] ]
                                                    , Html.span [ class "cds--type-body-compact-01" ] [ Html.text (label item) ]
                                                    ]
                                                ]
                                        )
                                        offered
                                    )
                                ]
                            ]
    in
    (if List.isEmpty composer.items then
        []

     else
        [ tags ]
    )
        ++ menu
