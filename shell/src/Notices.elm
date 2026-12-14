module Notices exposing (Attention(..), Detail(..), Notice, Notices, Permission(..), Settings, Target(..), arrived, attention, body, decodeFeed, decodeSettings, decodeTarget, empty, encodeTarget, kindWord, permission, settled, skeleton, title, tuning, view)

{-| What the person hears about, from the agents.notifications tool: the header's notification panel with its unread count, the per-kind choices of this viewer, and which new notices become OS notifications.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id)
import Html.Events
import Html.Keyed
import Json.Decode as Decode
import Json.Encode as Encode
import Protocol exposing (CommandMode(..), NoticeKind(..), Notify(..))


{-| What a notice opens when the person picks it.
-}
type Target
    = OnDecision String
    | OnConsent String
    | OnDiff String
    | OnConflict String
    | OnAgent String
    | OnGoal String
    | OnQuestion String


{-| What a notice says beside its kind, as the core sent it.
-}
type Detail
    = Said String
    | Called { integration : String, tool : String }
    | Files (List String)
    | Named String


{-| A notice as the core sent it; `said` names the real asker of a consent and its call, as the card at the control says it.
-}
type alias Notice =
    { seq : Int, time : String, kind : NoticeKind, target : Target, agent : Maybe String, goal : Maybe String, detail : Detail, said : Maybe String }


{-| The viewer's choices: Ask or Goal, which kinds stay quiet, and the newest notice read.
-}
type alias Settings =
    { mode : CommandMode, muted : List NoticeKind, seen : Int }


{-| Whether the browser lets the page show OS notifications.
-}
type Permission
    = Undecided
    | Granted
    | Denied
    | Unsupported


{-| Whether the person looks at the page.
-}
type Attention
    = Watching
    | Away


{-| The feed as the shell knows it: nothing yet, or the notices and the newest one already announced.
-}
type Notices
    = Unheard
    | Heard { notices : List Notice, announced : Int }


empty : Notices
empty =
    Unheard


permission : String -> Permission
permission word =
    case word of
        "granted" ->
            Granted

        "denied" ->
            Denied

        "default" ->
            Undecided

        _ ->
            Unsupported


attention : String -> Attention
attention word =
    case word of
        "away" ->
            Away

        _ ->
            Watching


kindOf : String -> Decode.Decoder NoticeKind
kindOf word =
    case word of
        "question" ->
            Decode.succeed AboutQuestion

        "consent" ->
            Decode.succeed AboutConsent

        "diff" ->
            Decode.succeed AboutDiff

        "conflict" ->
            Decode.succeed AboutConflict

        "finished" ->
            Decode.succeed AboutFinish

        "failed" ->
            Decode.succeed AboutFailure

        "goal_ended" ->
            Decode.succeed AboutGoalEnd

        "answered" ->
            Decode.succeed AboutAnswer

        other ->
            Decode.fail other


kindWord : NoticeKind -> String
kindWord kind =
    case kind of
        AboutQuestion ->
            "question"

        AboutConsent ->
            "consent"

        AboutDiff ->
            "diff"

        AboutConflict ->
            "conflict"

        AboutFinish ->
            "finished"

        AboutFailure ->
            "failed"

        AboutGoalEnd ->
            "goal_ended"

        AboutAnswer ->
            "answered"




decodeFeed : Decode.Decoder (List Notice)
decodeFeed =
    let
        detail =
            Protocol.constructorDecoder
                |> Decode.andThen
                    (\constructor ->
                        Decode.index 1
                            (case constructor of
                                "said" ->
                                    Decode.map Said Decode.string

                                "called" ->
                                    Decode.map2 (\integration tool -> Called { integration = integration, tool = tool }) (Decode.field "integration" Decode.string) (Decode.field "tool" Decode.string)

                                "files" ->
                                    Decode.map Files (Decode.list Decode.string)

                                _ ->
                                    Decode.map Named Protocol.constructorDecoder
                            )
                    )
    in
    Decode.field "notifications"
        (Decode.list
            (Decode.map8 Notice
                (Decode.field "seq" Decode.int)
                (Decode.field "time" Decode.string)
                (Decode.field "kind" Decode.string |> Decode.andThen kindOf)
                (Decode.field "target" decodeTarget)
                (Decode.oneOf [ Decode.at [ "agent", "task" ] (Decode.nullable Decode.string), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.at [ "goal", "text" ] (Decode.nullable Decode.string), Decode.succeed Nothing ])
                (Decode.field "detail" detail)
                (Decode.oneOf [ Decode.field "said" (Decode.nullable Decode.string), Decode.succeed Nothing ])
            )
        )


decodeTarget : Decode.Decoder Target
decodeTarget =
    Decode.map2 Tuple.pair (Decode.field "kind" Decode.string) (Decode.field "id" Decode.string)
        |> Decode.andThen
            (\( kind, key ) ->
                case kind of
                    "decision" ->
                        Decode.succeed (OnDecision key)

                    "consent" ->
                        Decode.succeed (OnConsent key)

                    "diff" ->
                        Decode.succeed (OnDiff key)

                    "conflict" ->
                        Decode.succeed (OnConflict key)

                    "agent" ->
                        Decode.succeed (OnAgent key)

                    "goal" ->
                        Decode.succeed (OnGoal key)

                    "question" ->
                        Decode.succeed (OnQuestion key)

                    other ->
                        Decode.fail other
            )


encodeTarget : Target -> Encode.Value
encodeTarget target =
    let
        object kind key =
            Encode.object [ ( "kind", Encode.string kind ), ( "id", Encode.string key ) ]
    in
    case target of
        OnDecision key ->
            object "decision" key

        OnConsent key ->
            object "consent" key

        OnDiff key ->
            object "diff" key

        OnConflict key ->
            object "conflict" key

        OnAgent key ->
            object "agent" key

        OnGoal key ->
            object "goal" key

        OnQuestion key ->
            object "question" key


decodeSettings : Decode.Decoder Settings
decodeSettings =
    Decode.map3 Settings
        (Decode.field "mode" Decode.string
            |> Decode.andThen
                (\mode ->
                    case mode of
                        "ask" ->
                            Decode.succeed AskMode

                        _ ->
                            Decode.succeed GoalMode
                )
        )
        (Decode.field "notify"
            (Decode.list
                (Decode.map2 Tuple.pair (Decode.field "kind" Decode.string |> Decode.andThen kindOf) (Decode.field "choice" Decode.string))
                |> Decode.map (List.filterMap (\( kind, choice ) -> if choice == "off" then Just kind else Nothing))
            )
        )
        (Decode.field "seen" Decode.int)


{-| Takes a new feed: the notices to announce as OS notifications (none for the first feed, which is history), and the feed kept.
-}
arrived : List Notice -> Notices -> ( Notices, List Notice )
arrived notices known =
    let
        newest =
            List.foldl (\notice top -> max top notice.seq) 0 notices
    in
    case known of
        Unheard ->
            ( Heard { notices = notices, announced = newest }, [] )

        Heard heard ->
            ( Heard { notices = notices, announced = max heard.announced newest }
            , List.reverse (List.filter (\notice -> notice.seq > heard.announced) notices)
            )


{-| The notices of a feed, or none before the first one.
-}
settled : Notices -> List Notice
settled known =
    case known of
        Unheard ->
            []

        Heard heard ->
            heard.notices


title : Notice -> String
title notice =
    case notice.kind of
        AboutQuestion ->
            "An agent asks you"

        AboutConsent ->
            Maybe.withDefault
                (case notice.agent of
                    Just _ ->
                        "An agent wants your consent"

                    Nothing ->
                        "Your consent is asked"
                )
                (Maybe.andThen (\said -> List.head (String.lines said)) notice.said)

        AboutDiff ->
            "A diff to review"

        AboutConflict ->
            "A merge conflict"

        AboutFinish ->
            "An agent finished"

        AboutFailure ->
            "An agent failed"

        AboutGoalEnd ->
            "A goal ended"

        AboutAnswer ->
            "Your question is answered"


body : Notice -> String
body notice =
    let
        said =
            case notice.detail of
                Said text ->
                    Maybe.withDefault text (List.head (String.lines text))

                Called call ->
                    "Allow " ++ call.integration ++ "." ++ call.tool ++ "?"

                Files files ->
                    "In " ++ String.join ", " files

                Named word ->
                    String.replace "_" " " word
    in
    case ( notice.kind, notice.agent, notice.goal ) of
        ( AboutGoalEnd, _, Just goal ) ->
            goal ++ " · " ++ said

        ( _, Just task, _ ) ->
            said ++ " · " ++ task

        _ ->
            said


skeleton : Html msg
skeleton =
    Html.div [ attribute "aria-busy" "true" ]
        [ Html.node "cds-notification-panel"
            [ id "notifications-panel-loading", attribute "open" "", attribute "title-text" "Notifications", attribute "empty-state-label" "Loading the notifications…" ]
            []
        ]


view :
    { open : Notice -> msg, readAll : msg, hush : Notify -> msg, close : msg, keep : msg, tune : msg, queue : msg }
    -> Settings
    -> Int
    -> Notices
    -> Html msg
view actions settings seen known =
    let
        item notice =
            ( String.fromInt notice.seq
            , Html.node "cds-notification"
                [ attribute "slot"
                    (if notice.seq > seen then
                        "today"

                     else
                        "previous"
                    )
                , attribute "type"
                    (case notice.kind of
                        AboutQuestion ->
                            "warning"

                        AboutConsent ->
                            "warning"

                        AboutConflict ->
                            "error"

                        AboutFailure ->
                            "error"

                        AboutFinish ->
                            "success"

                        AboutGoalEnd ->
                            "success"

                        AboutDiff ->
                            "informational"

                        AboutAnswer ->
                            "informational"
                    )
                , attribute "data-seq" (String.fromInt notice.seq)
                , Html.Events.onClick (actions.open notice)
                , Html.Events.on "cds-notification-dismiss" (Decode.succeed actions.readAll)
                ]
                [ Html.span [ attribute "slot" "title" ] [ Html.text (title notice) ]
                , Html.span [ attribute "slot" "description" ] [ Html.text (body notice ++ " · " ++ notice.time) ]
                ]
            )
    in
    Html.Keyed.node "cds-notification-panel"
        [ id "notifications-panel"
         , attribute "open" ""
         , attribute "title-text" "Notifications"
         , attribute "today-text" "New"
         , attribute "previous-text" "Earlier"
         , attribute "dismiss-all-label" "Mark all read"
         , attribute "donot-disturb-label" "Do not disturb"
         , attribute "empty-state-label" "Nothing happened yet. Questions, consents, diffs, conflicts, finished agents and answers show up here."
         , Html.Events.on "cds-notification-dismiss-all" (Decode.succeed actions.readAll)
         , Html.Events.on "cds-notification-donot-disturb-change"
            (Decode.map
                (\quiet ->
                    actions.hush
                        (if quiet then
                            NotifyOff

                         else
                            NotifyOn
                        )
                )
                (Decode.at [ "detail", "triggeredBy", "toggled" ] Decode.bool)
            )
         , Html.Events.preventDefaultOn "cds-notification-panel-beingclosed"
            (let
                idAt path =
                    Decode.oneOf [ Decode.at ("detail" :: "triggeredBy" :: path ++ [ "id" ]) Decode.string, Decode.succeed "" ]
             in
             Decode.map
                (\ids ->
                    if List.member "notifications-action" ids then
                        ( actions.keep, True )

                    else
                        ( actions.close, True )
                )
                (Decode.map3 (\own parent grand -> [ own, parent, grand ]) (idAt []) (idAt [ "parentElement" ]) (idAt [ "parentElement", "parentElement" ]))
            )
         , Html.Events.on "cds-notification-click-outside" (Decode.succeed actions.close)
        ]
        (List.map item (List.take 30 (settled known))
            ++ [ ( "footer"
                 , Html.node "cds-notification-footer"
                    [ attribute "slot" "footer"
                    , attribute "view-all-label" "Open the review queue"
                    , Html.Events.on "cds-notification-view-all" (Decode.succeed actions.queue)
                    , Html.Events.on "cds-notification-settings" (Decode.succeed actions.tune)
                    ]
                    []
                 )
               ]
        )


tuning :
    { allow : msg, prefer : NoticeKind -> Notify -> msg, close : msg }
    -> Permission
    -> Settings
    -> Html msg
tuning actions allowed settings =
    let
        preferenceText kind =
            case kind of
                AboutQuestion ->
                    "An agent asks a question"

                AboutConsent ->
                    "A widget or an agent wants consent"

                AboutDiff ->
                    "A diff waits for review"

                AboutConflict ->
                    "A merge conflicts"

                AboutFinish ->
                    "An agent finishes"

                AboutFailure ->
                    "An agent fails"

                AboutGoalEnd ->
                    "A goal ends"

                AboutAnswer ->
                    "A question is answered"

        permissionNote =
            case allowed of
                Undecided ->
                    Html.node "cds-button" [ attribute "kind" "tertiary", attribute "size" "sm", id "notifications-allow", Html.Events.onClick actions.allow ] [ Html.text "Turn on OS notifications" ]

                Granted ->
                    Html.p [ class "cds--type-helper-text-01" ] [ Html.text "OS notifications are on while TeaIDE is in the background." ]

                Denied ->
                    Html.p [ class "cds--type-helper-text-01" ] [ Html.text "The browser blocks notifications for this page; allow them in its site settings." ]

                Unsupported ->
                    Html.p [ class "cds--type-helper-text-01" ] [ Html.text "This browser has no OS notifications." ]

        preference kind =
            Html.node "cds-checkbox"
                ([ attribute "data-kind" (kindWord kind)
                 , Html.Events.on "cds-checkbox-changed"
                    (Decode.map
                        (\checked ->
                            actions.prefer kind
                                (if checked then
                                    NotifyOn

                                 else
                                    NotifyOff
                                )
                        )
                        (Decode.at [ "detail", "checked" ] Decode.bool)
                    )
                 ]
                    ++ (if List.member kind settings.muted then
                            []

                        else
                            [ attribute "checked" "" ]
                       )
                )
                [ Html.text (preferenceText kind) ]
    in
    Html.node "cds-modal"
        [ attribute "open" "", attribute "size" "sm", id "notifications-settings", Html.Events.on "cds-modal-closed" (Decode.succeed actions.close) ]
        [ Html.node "cds-modal-header" []
            [ Html.node "cds-modal-close-button" [] []
            , Html.node "cds-modal-heading" [] [ Html.text "Notification settings" ]
            ]
        , Html.node "cds-modal-body" []
            [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                [ permissionNote
                , Html.node "cds-checkbox-group"
                    [ attribute "legend-text" "Notify me when" ]
                    (List.map preference [ AboutQuestion, AboutConsent, AboutDiff, AboutConflict, AboutFinish, AboutFailure, AboutGoalEnd, AboutAnswer ])
                ]
            ]
        ]
