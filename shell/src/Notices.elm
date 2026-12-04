module Notices exposing (Attention(..), Detail(..), Notice, Notices, Permission(..), Settings, Target(..), arrived, attention, body, decodeFeed, decodeSettings, decodeTarget, empty, encodeTarget, kindWord, permission, settled, skeleton, title, view)

{-| What the person hears about, from the agents.notifications tool: the header's notification panel with its unread count, the per-kind choices of this viewer, and which new notices become OS notifications.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id)
import Html.Events
import Html.Keyed
import Json.Decode as Decode
import Json.Encode as Encode
import Protocol exposing (CommandMode(..), NoticeKind(..), Notify(..))
import Skeleton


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
    | Tagged String


type alias Notice =
    { seq : Int, time : String, kind : NoticeKind, target : Target, agent : Maybe String, goal : Maybe String, detail : Detail }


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
            Decode.oneOf
                [ Decode.map Said Decode.string
                , Decode.map2 (\integration tool -> Called { integration = integration, tool = tool }) (Decode.field "integration" Decode.string) (Decode.field "tool" Decode.string)
                , Decode.map Files (Decode.list Decode.string)
                , Decode.map Tagged (Decode.field "tag" Decode.string)
                , Decode.succeed (Tagged "")
                ]
    in
    Decode.field "notifications"
        (Decode.list
            (Decode.map7 Notice
                (Decode.field "seq" Decode.int)
                (Decode.field "time" Decode.string)
                (Decode.field "kind" Decode.string |> Decode.andThen kindOf)
                (Decode.field "target" decodeTarget)
                (Decode.oneOf [ Decode.at [ "agent", "task" ] (Decode.nullable Decode.string), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.at [ "goal", "text" ] (Decode.nullable Decode.string), Decode.succeed Nothing ])
                (Decode.field "detail" detail)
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
            "An agent wants your consent"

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
                    text

                Called call ->
                    "Allow " ++ call.integration ++ "." ++ call.tool ++ "?"

                Files files ->
                    "In " ++ String.join ", " files

                Tagged tag ->
                    String.replace "_" " " tag
    in
    case ( notice.kind, notice.agent, notice.goal ) of
        ( AboutGoalEnd, _, Just goal ) ->
            goal ++ " · " ++ said

        ( _, Just task, _ ) ->
            said ++ " · " ++ task

        _ ->
            said


panel : List (Html.Attribute msg) -> List (Html msg) -> List (Html msg) -> Html msg
panel attributes heading rest =
    Html.node "cds-header-panel"
        (attribute "expanded" "" :: attribute "aria-label" "Notifications" :: class "notices-panel" :: attributes)
        [ Html.div [ class "cds--stack-vertical cds--stack-scale-5 notices-body" ]
            (Html.div [ class "cds--stack-vertical cds--stack-scale-3" ] (Html.h2 [ class "cds--type-heading-compact-02" ] [ Html.text "Notifications" ] :: heading) :: rest)
        ]


skeleton : Html msg
skeleton =
    panel [ id "notifications-panel-loading", attribute "aria-busy" "true" ] [ Skeleton.line Skeleton.ThreeQuarters ] [ Skeleton.items 5, Skeleton.lines 8 ]


view :
    { open : Notice -> msg, allow : msg, prefer : NoticeKind -> Notify -> msg }
    -> Permission
    -> Settings
    -> Int
    -> Notices
    -> Html msg
view actions allowed settings seen known =
    let
        kinds : List NoticeKind
        kinds =
            [ AboutQuestion, AboutConsent, AboutDiff, AboutConflict, AboutFinish, AboutFailure, AboutGoalEnd, AboutAnswer ]

        preferenceText : NoticeKind -> String
        preferenceText kind =
            case kind of
                AboutQuestion ->
                    "An agent asks a question"

                AboutConsent ->
                    "An agent wants consent"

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


        notices =
            settled known

        choice kind =
            if List.member kind settings.muted then
                NotifyOff

            else
                NotifyOn

        permissionNote =
            case allowed of
                Undecided ->
                    [ Html.node "cds-button" [ attribute "kind" "tertiary", attribute "size" "sm", id "notifications-allow", Html.Events.onClick actions.allow ] [ Html.text "Turn on OS notifications" ] ]

                Granted ->
                    [ Html.p [ class "cds--type-helper-text-01 tone-muted" ] [ Html.text "OS notifications are on while TeaIDE is in the background." ] ]

                Denied ->
                    [ Html.p [ class "cds--type-helper-text-01 tone-muted" ] [ Html.text "The browser blocks notifications for this page; allow them in its site settings." ] ]

                Unsupported ->
                    [ Html.p [ class "cds--type-helper-text-01 tone-muted" ] [ Html.text "This browser has no OS notifications." ] ]

        row notice =
            ( String.fromInt notice.seq
            , Html.node "cds-contained-list-item"
                [ attribute "clickable" ""
                , attribute "data-seq" (String.fromInt notice.seq)
                , class "notice-item"
                , Html.Events.onClick (actions.open notice)
                ]
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-1" ]
                    [ Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ]
                        (Html.span [ class "cds--type-heading-compact-01" ] [ Html.text (title notice) ]
                            :: (if notice.seq > seen then
                                    [ Html.span [ class "cds--tag cds--tag--sm cds--tag--blue" ] [ Html.span [ class "cds--tag__label" ] [ Html.text "New" ] ] ]

                                else
                                    []
                               )
                        )
                    , Html.span [ class "cds--type-body-compact-01" ] [ Html.text (body notice) ]
                    , Html.span [ class "cds--type-label-01 tone-muted" ] [ Html.text notice.time ]
                    ]
                ]
            )

        preference kind =
            Html.node "cds-checkbox"
                ([ attribute "data-kind" (kindWord kind)
                 , Html.Events.on "cds-checkbox-changed"
                    (Decode.at [ "detail", "checked" ] Decode.bool
                        |> Decode.map
                            (\checked ->
                                actions.prefer kind
                                    (if checked then
                                        NotifyOn

                                     else
                                        NotifyOff
                                    )
                            )
                    )
                 ]
                    ++ (case choice kind of
                            NotifyOn ->
                                [ attribute "checked" "" ]

                            NotifyOff ->
                                []
                       )
                )
                [ Html.text (preferenceText kind) ]
    in
    panel [ id "notifications-panel" ]
        permissionNote
        [ if List.isEmpty notices then
            Html.node "clabs-empty-state"
                [ attribute "title" "Nothing happened yet"
                , attribute "subtitle" "Questions, consents, diffs, conflicts, finished agents and answers show up here."
                , attribute "kind" "noData"
                , attribute "size" "sm"
                ]
                []

          else
            Html.Keyed.node "cds-contained-list" [ attribute "label" "Recent", attribute "kind" "on-page", attribute "size" "sm" ] (List.map row (List.take 30 notices))
        , Html.node "cds-checkbox-group"
            [ attribute "legend-text" "Notify me when", class "notices-kinds" ]
            (List.map preference kinds)
        ]
