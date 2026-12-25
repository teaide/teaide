module Conversation exposing (Author(..), Body(..), Pending, Pin(..), Place, Shelf(..), Talk(..), Thread, Turn, Visibility(..), author, decode, place, placeText, sharedThread, skeleton, source, view)

{-| One Ask thread as the core's `agents.thread` tool reads it, and the modal that shows it: every turn under its author's colour tag, answers with their sources, the session that is answering now, who else is in the thread, and a follow-up field.
-}

import Composer
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import Markdown
import Modal
import Skeleton
import Protocol exposing (Citation, ContextItem, QuestionFault(..))
import Ui.Chat
import Ui.Notification


{-| Who wrote a turn: a person with their Carbon tag colour, or the read-only session and its model.
-}
type Author
    = Person { name : String, colour : String }
    | Assistant String


type Body
    = Said { text : String, context : List ContextItem, steps : List String }
    | Answered { text : String, sources : List Citation }
    | Unanswered QuestionFault


type alias Turn =
    { id : String, author : Author, time : String, body : Body }


{-| The read-only session answering the newest turn, and the steps it has taken.
-}
type alias Pending =
    { question : String, steps : List String }


type Visibility
    = Private
    | Shared


{-| A worktree relative to the main checkout ("." for the checkout itself), and its branch.
-}
type alias Place =
    { worktree : String, branch : Maybe String }


type Pin
    = Pinned
    | Unpinned


type Shelf
    = Current
    | Archived


type alias Thread =
    { id : String
    , title : String
    , turns : List Turn
    , pending : Maybe Pending
    , visibility : Visibility
    , pin : Pin
    , shelf : Shelf
    , forkedFrom : Maybe String
    , file : Maybe String
    , origin : Maybe Place
    , linked : List Place
    }


{-| The thread the modal shows: one being started from a question, or one the core already holds, with the follow-up being written.
-}
type Talk
    = Starting String
    | Talking { id : String, draft : String }


source : String -> String
source id =
    "mcp:agents/thread?" ++ Encode.encode 0 (Encode.object [ ( "thread", Encode.string id ) ])


place : Decode.Decoder Place
place =
    Decode.map2 Place (Decode.field "worktree" Decode.string) (Decode.field "branch" (Decode.nullable Decode.string))


placeText : Place -> String
placeText at =
    let
        worktree =
            if at.worktree == "." then
                "the main checkout"

            else
                at.worktree
    in
    Maybe.withDefault worktree (Maybe.map (\branch -> branch ++ " in " ++ worktree) at.branch)


author : Decode.Decoder Author
author =
    Protocol.constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "person" ->
                        Decode.index 1 (Decode.map2 (\name colour -> Person { name = name, colour = colour }) (Decode.field "name" Decode.string) (Decode.field "colour" Decode.string))

                    "assistant" ->
                        Decode.index 1 (Decode.map Assistant (Decode.field "model" Decode.string))

                    other ->
                        Decode.fail other
            )


decode : Decode.Decoder Thread
decode =
    let
        turn =
            Decode.map4 Turn
                (Decode.field "id" Decode.string)
                (Decode.field "author" author)
                (Decode.field "time" Decode.string)
                (Decode.field "kind" Decode.string
                    |> Decode.andThen
                        (\kind ->
                            case kind of
                                "said" ->
                                    Decode.map3 (\text context steps -> Said { text = text, context = context, steps = steps })
                                        (Decode.field "text" Decode.string)
                                        (Decode.field "context" (Decode.list Protocol.contextItemDecoder))
                                        (Decode.field "steps" (Decode.list Decode.string))

                                "answered" ->
                                    Decode.map2 (\text sources -> Answered { text = text, sources = sources }) (Decode.field "text" Decode.string) (Decode.field "sources" (Decode.list Protocol.citationDecoder))

                                "unanswered" ->
                                    Decode.map Unanswered (Decode.field "fault" Protocol.questionFaultDecoder)

                                other ->
                                    Decode.fail other
                        )
                )

        word yes no wanted =
            Decode.map
                (\written ->
                    if written == wanted then
                        yes

                    else
                        no
                )
                Decode.string
    in
    Decode.map8
        (\id title turns pending visibility pin shelf ( forkedFrom, file, ( origin, linked ) ) ->
            { id = id, title = title, turns = turns, pending = pending, visibility = visibility, pin = pin, shelf = shelf, forkedFrom = forkedFrom, file = file, origin = origin, linked = linked }
        )
        (Decode.field "id" Decode.string)
        (Decode.field "title" Decode.string)
        (Decode.field "turns" (Decode.list turn))
        (Decode.field "pending" (Decode.nullable (Decode.map2 Pending (Decode.field "question" Decode.string) (Decode.field "steps" (Decode.list Decode.string)))))
        (Decode.field "visibility" (word Shared Private "shared"))
        (Decode.field "pin" (word Pinned Unpinned "pinned"))
        (Decode.field "shelf" (word Archived Current "archived"))
        (Decode.map3 (\forkedFrom file placed -> ( forkedFrom, file, placed ))
            (Decode.field "fork" (Decode.nullable (Decode.map (Maybe.withDefault "another thread") (Decode.field "title" (Decode.nullable Decode.string)))))
            (Decode.field "file" (Decode.nullable Decode.string))
            (Decode.map2 Tuple.pair (Decode.field "origin" (Decode.nullable place)) (Decode.field "linked" (Decode.list place)))
        )


skeleton : msg -> Html msg
skeleton close =
    Modal.view { name = "ask-loading", label = "Ask · read-only", heading = "Thread", size = Modal.Large, close = close }
        [ Html.div [ class "cds--stack-vertical cds--stack-scale-5", attribute "aria-busy" "true" ]
            [ Skeleton.line Skeleton.Quarter
            , Skeleton.items 2
            , Skeleton.lines 6
            , Skeleton.field
            ]
        ]
        []


view :
    { close : msg, open : Citation -> msg, goal : Thread -> msg, draft : String -> msg, send : msg, fork : String -> msg }
    -> Talk
    -> Maybe Thread
    -> Html msg
view actions talk shown =
    let
        faultText : QuestionFault -> String
        faultText fault =
            case fault of
                AskNeverCompiled failed ->
                    "Its program never compiled: " ++ failed.report

                AskUnreachable _ ->
                    "The model could not be reached."

                AskExhausted ->
                    "It wrote too many programs without an answer."

                AskUnanswered ->
                    "The model gave no answer."

                AskHoleOpen hole ->
                    "It left a question open: " ++ hole.question

                AskStopped _ ->
                    "It was stopped."

                AskCrashed crashed ->
                    "It broke while it worked: " ++ crashed.reason

                AskNotStarted notStarted ->
                    notStarted.report

                AskNotOpened notOpened ->
                    Ui.Chat.unopened notOpened.project notOpened.cause

        footerButton kind label msg extra =
            Html.node "cds-modal-footer-button" (attribute "kind" kind :: Html.Events.onClick msg :: extra) [ Html.text label ]

        loading word =
            Html.node "cds-inline-loading" [ attribute "status" "active" ] [ Html.text word ]

        tag colour marker text extra =
            Html.span (class ("cds--tag cds--tag--sm cds--tag--" ++ colour ++ " " ++ marker) :: extra) [ Html.span [ class "cds--tag__label" ] [ Html.text text ] ]

        header turn =
            Html.div [ class "cds--stack-horizontal cds--stack-scale-3 conversation-meta" ]
                [ case turn.author of
                    Person person ->
                        tag person.colour "conversation-author" person.name [ attribute "data-author" person.name ]

                    Assistant model ->
                        tag "gray" "conversation-author" ("Answer · " ++ model) []
                , Html.span [ class "cds--type-label-01 tone-muted" ] [ Html.text turn.time ]
                ]

        sources citations =
            if List.isEmpty citations then
                []

            else
                [ Html.h4 [ class "cds--type-heading-compact-01" ] [ Html.text "Sources" ]
                , Html.ul [ class "cds--list--unordered ask-sources" ]
                    (List.map
                        (\citation ->
                            Html.li [ class "cds--list__item" ]
                                [ Html.node "cds-link"
                                    [ attribute "href" "#"
                                    , attribute "size" "sm"
                                    , Html.Events.preventDefaultOn "click" (Decode.succeed ( actions.open citation, True ))
                                    ]
                                    [ Html.text
                                        (Maybe.withDefault (citation.path ++ Maybe.withDefault "" (Maybe.map (\line -> ":" ++ String.fromInt line) citation.line))
                                            (Maybe.map (\thread -> "Shared thread " ++ thread) (sharedThread citation))
                                        )
                                    ]
                                ]
                        )
                        citations
                    )
                ]

        turnView turn =
            Html.article [ class "cds--stack-vertical cds--stack-scale-3 conversation-turn", attribute "data-turn" turn.id ]
                (header turn
                    :: (case turn.body of
                            Said said ->
                                Html.p [ class "cds--type-body-compact-01 conversation-said" ] [ Html.text said.text ]
                                    :: (if List.isEmpty said.context then
                                            []

                                        else
                                            [ Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ] (List.map (\item -> tag "gray" "conversation-context" (Composer.sourceLabel item.source) []) said.context) ]
                                       )
                                    ++ (if List.isEmpty said.steps then
                                            []

                                        else
                                            [ Html.div [ class "cds--stack-vertical cds--stack-scale-2 ask-steps" ]
                                                (List.indexedMap (\index step -> Html.p [ class "cds--type-body-compact-01 tone-muted ask-step" ] [ Html.text ("Step " ++ String.fromInt (index + 1) ++ " · " ++ step) ]) said.steps)
                                            ]
                                       )

                            Answered answered ->
                                Html.div [ class "ask-answer" ] [ Markdown.view { root = Nothing, widget = \_ -> Nothing, file = \_ -> Nothing, apply = \_ -> Nothing, say = \_ -> Nothing } answered.text ]
                                    :: sources answered.sources
                                    ++ [ Html.div []
                                            [ Html.node "cds-button"
                                                [ attribute "kind" "ghost", attribute "size" "sm", class "conversation-fork", Html.Events.onClick (actions.fork turn.id) ]
                                                [ Html.text "Fork from here" ]
                                            ]
                                       ]

                            Unanswered fault ->
                                [ Html.node "cds-inline-notification"
                                    [ attribute "kind" "error", attribute "low-contrast" "", attribute "hide-close-button" "", attribute "subtitle" (faultText fault) ]
                                    [ Ui.Notification.title "Not answered" ]
                                ]
                       )
                )

        pending thread =
            case thread.pending of
                Just _ ->
                    [ loading "Reading the project" ]

                Nothing ->
                    []

        followUp draft =
            Html.div [ class "cds--stack-vertical cds--stack-scale-3 conversation-follow-up" ]
                [ Html.node "cds-text-input"
                    [ id "conversation-follow-up"
                    , attribute "label" "Follow up"
                    , attribute "placeholder" "Ask a follow-up about the project"
                    , attribute "helper-text" "Enter sends. The earlier turns go with it, the newest first when they do not all fit."
                    , attribute "size" "md"
                    , property "value" (Encode.string draft)
                    , Html.Events.on "input" (Decode.map actions.draft (Decode.at [ "target", "value" ] Decode.string))
                    , Html.Events.on "keydown"
                        (Decode.field "key" Decode.string
                            |> Decode.andThen
                                (\key ->
                                    if key == "Enter" then
                                        Decode.succeed actions.send

                                    else
                                        Decode.fail key
                                )
                        )
                    ]
                    []
                , Html.div []
                    [ Html.node "cds-button" [ attribute "kind" "tertiary", attribute "size" "sm", id "conversation-send", Html.Events.onClick actions.send ] [ Html.text "Send" ] ]
                ]

        status thread =
            Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ]
                ((case thread.visibility of
                    Shared ->
                        tag "teal" "conversation-visibility" "Shared" [ id "conversation-shared" ]

                    Private ->
                        tag "gray" "conversation-visibility" "Private" [ id "conversation-private" ]
                 )
                    :: (case thread.forkedFrom of
                            Just title ->
                                [ tag "outline" "conversation-forked" ("Forked from " ++ title) [] ]

                            Nothing ->
                                []
                       )
                    ++ [ Html.node "x-watchers" [ property "item" (Encode.string ("conversation:" ++ thread.id)) ] [] ]
                )

        places thread =
            Html.div [ class "cds--stack-vertical cds--stack-scale-1" ]
                (Maybe.withDefault [] (Maybe.map (\at -> [ Html.span [ class "cds--type-label-01 tone-muted", id "conversation-origin" ] [ Html.text ("Started on " ++ placeText at) ] ]) thread.origin)
                    ++ List.map (\at -> Html.span [ class "cds--type-label-01 tone-muted conversation-linked" ] [ Html.text ("Agents worked on " ++ placeText at) ]) thread.linked
                )

        ( heading, body, draft ) =
            case ( talk, shown ) of
                ( Talking talking, Just thread ) ->
                    ( thread.title
                    , status thread :: places thread :: List.map turnView thread.turns ++ pending thread
                    , Just talking.draft
                    )

                ( Talking _, Nothing ) ->
                    ( "Thread", [ loading "Opening the thread" ], Nothing )

                ( Starting question, _ ) ->
                    ( question, [ loading "Starting a read-only session" ], Nothing )

        answered =
            Maybe.andThen
                (\thread ->
                    List.head
                        (List.filterMap
                            (\turn ->
                                case turn.body of
                                    Answered _ ->
                                        Just thread

                                    _ ->
                                        Nothing
                            )
                            thread.turns
                        )
                )
                shown
    in
    Modal.view
        { name = "ask"
        , label = "Ask · read-only"
        , heading = heading
        , size = Modal.Large
        , close = actions.close
        }
        [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
            (body
                ++ Maybe.withDefault [] (Maybe.map (\written -> [ followUp written ]) draft)
                ++ [ Html.p [ class "cds--type-helper-text-01 tone-muted" ] [ Html.text "Ask mode reads the project and changes nothing. Esc closes." ] ]
            )
        ]
        (footerButton "secondary" "Close" actions.close []
            :: (case answered of
                    Just thread ->
                        [ footerButton "primary" "Make it a goal" (actions.goal thread) [] ]

                    Nothing ->
                        [ footerButton "primary" "Make it a goal" actions.close [ attribute "disabled" "" ] ]
               )
        )


{-| The shared thread a source is, when it is a thread's sheet under `.teaide/threads/`.
-}
sharedThread : Citation -> Maybe String
sharedThread citation =
    if String.startsWith ".teaide/threads/" citation.path && String.endsWith ".jsonl" citation.path then
        Just (String.dropRight 6 (String.dropLeft 16 citation.path))

    else
        Nothing
