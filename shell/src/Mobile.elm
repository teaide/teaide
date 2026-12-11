module Mobile exposing (Actions, Context, Model, Msg(..), Screen(..), aim, alerts, change, compose, goals, inbox, init, item, path, picking, route, screen, settings, show, threads, update, view)

{-| The Mobile arrangement: TeaIDE on a phone or a tablet, where a person approves, answers and steers while away from the computer. Carbon's UI shell on small screens (header, global actions with badges, the side nav as an overlay) over pages made for touch: the inbox of what waits (the review queue first), a change read file by file as a unified diff with line comments, Accept or Ask for changes, questions, consent cards, Ask threads, starting a goal with context picked by touch, notifications, goals and agents, widgets as one column, and this device's settings. Every page is built from the shell's Carbon parts and is a public function of its own, the pieces a workspace pack composes once packs land.
-}

import Agents
import Aim exposing (Aim(..))
import Board exposing (Board, Pending(..))
import Composer
import Conversation
import Dict exposing (Dict)
import External
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Html.Split
import Json.Decode as Decode
import Json.Encode as Encode
import Notices
import Patch
import Phone
import Threads
import Skeleton
import Protocol exposing (AccessAnswer(..), AccessId, Asker(..), Author(..), CommandMode(..), ConsentCall(..), ConsentId, DecisionId, DiffId, Grant(..), NoticeKind(..), Notify(..), ProposalId, PullId, PullRuling(..), Side(..), agentIdToString, consentIdToString, decisionIdToString, diffIdToString, goalIdToString, proposalIdToString, accessIdToString, pullIdToString, widgetIdToString)
import Unified
import Widget exposing (State(..), Tone(..))
import Ui.Notification
import Ui.Products


{-| Where the person is: a page of the arrangement, an item of the inbox, one file of a change, the composer and its context picker with where their words go, or a widget screen.
-}
type Screen
    = Inbox
    | Item String
    | Change String String
    | Goals
    | Threads
    | Compose Aim
    | Picking Aim
    | Alerts
    | Widgets
    | Page String
    | Machines
    | AppStore
    | Settings


{-| A comment on a line of a change, kept until the change is accepted or sent back.
-}
type alias Comment =
    { file : String, side : String, line : Int, text : String }


type alias Model =
    { screen : Screen
    , comments : Dict String (List Comment)
    , writing : Maybe Comment
    , notes : Dict String String
    }


type Msg
    = Went Screen
    | Pressed String String
    | Wrote String
    | Kept
    | Dropped
    | Unsaid String Int
    | Noted String String


type alias Actions msg =
    { wrap : Msg -> msg
    , accept : DiffId -> msg
    , returnWith : DiffId -> String -> msg
    , answer : DecisionId -> String -> msg
    , consent : ConsentId -> Grant -> msg
    , resolve : DiffId -> Side -> msg
    , acceptLayer : ProposalId -> msg
    , declineLayer : ProposalId -> msg
    , answerAccess : AccessId -> AccessAnswer -> msg
    , rulePull : PullId -> PullRuling -> msg
    , drafted : String -> msg
    , submitted : msg
    , composed : Composer.Msg -> msg
    , sought : String -> msg
    , picked : Composer.Item -> msg
    , ask : String -> msg
    , searched : String -> msg
    , read : String -> msg
    , opened : Notices.Notice -> msg
    , prefer : NoticeKind -> Notify -> msg
    , stop : Protocol.GoalId -> msg
    , pushOn : msg
    , pushOff : msg
    , pushTest : msg
    , unpair : msg
    , ignored : msg
    }


type alias Context msg =
    { board : Board
    , threads : List Threads.Row
    , notices : List Notices.Notice
    , seen : Int
    , muted : List NoticeKind
    , composer : Composer.Composer
    , draft : String
    , diagnoses : List Composer.Diagnosis
    , arguments : Dict String Decode.Value
    , device : Maybe { name : String, pushing : Phone.Pushing }
    , pages : List { id : String, title : String }
    , drawn : Html msg
    , waits : List (Html msg)
    , start : Html msg
    , actions : Actions msg
    }


init : String -> Model
init at =
    { screen = route at, comments = Dict.empty, writing = Nothing, notes = Dict.empty }


route : String -> Screen
route at =
    case List.filter (\part -> part /= "") (String.split "/" (String.dropLeft 1 at)) of
        [ "item", key ] ->
            Item key

        "change" :: key :: rest ->
            Change key (String.join "/" rest)

        [ "goals" ] ->
            Goals

        [ "threads" ] ->
            Threads

        [ "new" ] ->
            Compose Fresh

        [ "new", "context" ] ->
            Picking Fresh

        [ "reply", goal ] ->
            Compose (Following (Protocol.GoalId goal))

        [ "reply", goal, "context" ] ->
            Picking (Following (Protocol.GoalId goal))

        [ "notifications" ] ->
            Alerts

        [ "widgets" ] ->
            Widgets

        [ "screen", widget ] ->
            Page widget

        [ "device" ] ->
            Settings

        [ "machines" ] ->
            Machines

        [ "store" ] ->
            AppStore

        _ ->
            Inbox


path : Screen -> String
path screen =
    case screen of
        Inbox ->
            "#/inbox"

        Item key ->
            "#/item/" ++ key

        Change key file ->
            "#/change/" ++ key ++ "/" ++ file

        Goals ->
            "#/goals"

        Threads ->
            "#/threads"

        Compose Fresh ->
            "#/new"

        Picking Fresh ->
            "#/new/context"

        Compose (Following goal) ->
            "#/reply/" ++ goalIdToString goal

        Picking (Following goal) ->
            "#/reply/" ++ goalIdToString goal ++ "/context"

        Alerts ->
            "#/notifications"

        Widgets ->
            "#/widgets"

        Page widget ->
            "#/screen/" ++ widget

        Settings ->
            "#/device"

        Machines ->
            "#/machines"

        AppStore ->
            "#/store"


show : Screen -> Model -> Model
show screen model =
    { model | screen = screen, writing = Nothing }


aim : Model -> Aim
aim model =
    case model.screen of
        Compose chosen ->
            chosen

        Picking chosen ->
            chosen

        _ ->
            Fresh


update : Msg -> Model -> ( Model, Maybe Screen )
update msg model =
    case msg of
        Went screen ->
            ( { model | screen = screen, writing = Nothing }, Just screen )

        Pressed file line ->
            case String.split ":" line of
                [ side, number ] ->
                    ( { model | writing = Maybe.map (\at -> { file = file, side = side, line = at, text = "" }) (String.toInt number) }, Nothing )

                _ ->
                    ( model, Nothing )

        Wrote text ->
            ( { model | writing = Maybe.map (\comment -> { comment | text = text }) model.writing }, Nothing )

        Kept ->
            case ( model.writing, model.screen ) of
                ( Just comment, Change key _ ) ->
                    if String.isEmpty (String.trim comment.text) then
                        ( model, Nothing )

                    else
                        ( { model
                            | writing = Nothing
                            , comments = Dict.update key (\known -> Just (Maybe.withDefault [] known ++ [ { comment | text = String.trim comment.text } ])) model.comments
                          }
                        , Nothing
                        )

                _ ->
                    ( { model | writing = Nothing }, Nothing )

        Dropped ->
            ( { model | writing = Nothing }, Nothing )

        Unsaid key index ->
            ( { model | comments = Dict.update key (Maybe.map (\known -> List.take index known ++ List.drop (index + 1) known)) model.comments }, Nothing )

        Noted key text ->
            ( { model | notes = Dict.insert key text model.notes }, Nothing )


pendingKey : Pending -> String
pendingKey pending =
    case pending of
        Question decision ->
            "decision:" ++ decisionIdToString decision.id

        Review diff ->
            "diff:" ++ diffIdToString diff.id

        Permission consent ->
            "consent:" ++ consentIdToString consent.id

        Clash conflict ->
            "conflict:" ++ diffIdToString conflict.diff

        Proposed proposal ->
            "proposal:" ++ proposalIdToString proposal.id

        Requested access ->
            "access:" ++ accessIdToString access.id

        External pull ->
            "pull:" ++ pullIdToString pull.snapshot.pull


view : Context msg -> Model -> Html msg
view ctx model =
    let
        go screen =
            ctx.actions.wrap (Went screen)

        waiting =
            List.length (Board.queue ctx.board)

        unread =
            List.length (List.filter (\notice -> notice.seq > ctx.seen && not (List.member notice.kind ctx.muted)) ctx.notices)

        globalAction name glyph extra badges =
            Html.node "cds-header-global-action"
                ([ attribute "aria-label" name, attribute "tooltip-text" name, property "tooltipPosition" (Encode.string "left") ] ++ extra)
                (Widget.glyph glyph :: badges)

        badge count =
            if count == 0 then
                []

            else
                [ Html.node "cds-badge-indicator" [ attribute "slot" "badge-indicator", attribute "count" (String.fromInt count) ] [] ]

        current =
            case model.screen of
                Item _ ->
                    Inbox

                Change _ _ ->
                    Inbox

                Picking chosen ->
                    Compose chosen

                other ->
                    other

        navLink name screen =
            Html.node "cds-side-nav-link"
                (attribute "href" (path screen)
                    :: Html.Events.preventDefaultOn "click" (Decode.succeed ( go screen, True ))
                    :: (if screen == current then
                            [ attribute "active" "" ]

                        else
                            []
                       )
                )
                [ Html.text name ]
    in
    Html.div [ class "app mobile", id "mobile" ]
        [ Html.node "cds-header"
            [ attribute "aria-label" "TeaIDE" ]
            [ Html.node "cds-header-menu-button" [ attribute "button-label-active" "Close navigation", attribute "button-label-inactive" "Open navigation" ] []
            , Html.node "cds-header-name" [ attribute "prefix" "", attribute "href" "#/inbox", Html.Events.preventDefaultOn "click" (Decode.succeed ( go Inbox, True )) ] [ Html.text "TeaIDE" ]
            , Html.div [ class "header-actions mobile-header-actions" ]
                [ globalAction "Start a goal" "add/20" [ id "mobile-compose", Html.Events.onClick (go (Compose Fresh)) ] []
                , globalAction ("Notifications: " ++ String.fromInt unread ++ " unread") "notification/20" [ id "mobile-alerts", Html.Events.onClick (go Alerts) ] (badge unread)
                , globalAction ("Waiting for you: " ++ String.fromInt waiting) "task/20" [ id "mobile-inbox", Html.Events.onClick (go Inbox) ] (badge waiting)
                ]
            , Html.node "cds-side-nav"
                [ attribute "aria-label" "Screens", id "mobile-nav" ]
                [ Html.node "cds-side-nav-items"
                    []
                    ([ navLink "Inbox" Inbox
                     , navLink "Goals and agents" Goals
                     , navLink "Threads" Threads
                     , navLink "Start a goal" (Compose Fresh)
                     , navLink "Notifications" Alerts
                     , navLink "Widgets" Widgets
                     , navLink "IDE Store" AppStore
                     ]
                        ++ (if List.isEmpty ctx.pages then
                                []

                            else
                                Html.node "cds-side-nav-divider" [ attribute "role" "presentation" ] [] :: List.map (\page -> navLink page.title (Page page.id)) ctx.pages
                           )
                        ++ [ Html.node "cds-side-nav-divider" [ attribute "role" "presentation" ] [], navLink "This device" Settings ]
                    )
                ]
            ]
        , Html.main_ [ class "place mobile-place", id "mobile-place", attribute "data-screen" (path model.screen) ]
            [ screen ctx model ]
        ]


screen : Context msg -> Model -> Html msg
screen ctx model =
    let
        skeleton title =
            page
                [ top { back = Nothing, label = "", title = title, description = "", aside = [] }
                , body [ Skeleton.line Skeleton.ThreeQuarters, Skeleton.field, Skeleton.items 5 ]
                ]
    in
    case model.screen of
        Inbox ->
            page (inbox ctx)

        Item key ->
            page (item ctx model key)

        Change key file ->
            page (change ctx model key file)

        Goals ->
            page (goals ctx)

        Threads ->
            Html.Split.view (skeleton "Threads") threads ctx

        Compose chosen ->
            page (compose ctx chosen)

        Picking chosen ->
            page (picking ctx chosen)

        Alerts ->
            Html.Split.view (skeleton "Notifications") alerts ctx

        Widgets ->
            page
                [ top { back = Nothing, label = "", title = "Widgets", description = "Live widgets from widgets/*.elm, one column. A card draws when it scrolls into view.", aside = [] }
                , ctx.drawn
                ]

        Page _ ->
            page [ ctx.drawn ]

        Machines ->
            page [ ctx.drawn ]

        AppStore ->
            page [ ctx.drawn ]

        Settings ->
            Html.Split.view (skeleton "This device") settings ctx


page : List (Html msg) -> Html msg
page children =
    Html.div [ class "w-page mobile-page" ] children


top : { back : Maybe ( String, msg ), label : String, title : String, description : String, aside : List (Html msg) } -> Html msg
top header =
    Html.div [ class "cds--page-header mobile-header" ]
        [ Html.div [ class "cds--page-header__content" ]
            [ Html.div [ class "cds--css-grid cds--css-grid--full-width cds--css-grid--narrow" ]
                [ Html.div [ class "cds--css-grid-column cds--sm:col-span-4 cds--md:col-span-8 cds--lg:col-span-16 cds--stack-vertical cds--stack-scale-3" ]
                    (Maybe.withDefault []
                        (Maybe.map
                            (\( label, msg ) ->
                                [ Html.node "cds-button"
                                    [ attribute "kind" "ghost", attribute "size" "lg", class "mobile-back", Html.Events.onClick msg ]
                                    [ Widget.icon "arrow--left" [ attribute "slot" "icon" ], Html.text label ]
                                ]
                            )
                            header.back
                        )
                        ++ (if String.isEmpty header.label then
                                []

                            else
                                [ Html.p [ class "cds--type-label-01 tone-muted" ] [ Html.text header.label ] ]
                           )
                        ++ [ Html.h1 [ class "cds--page-header__content__title mobile-title" ] [ Html.text header.title ] ]
                        ++ (if String.isEmpty header.description then
                                []

                            else
                                [ Html.p [ class "cds--page-header__content__body tone-muted" ] [ Html.text header.description ] ]
                           )
                        ++ (if List.isEmpty header.aside then
                                []

                            else
                                [ Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ] header.aside ]
                           )
                    )
                ]
            ]
        ]


body : List (Html msg) -> Html msg
body children =
    Html.div [ class "cds--css-grid cds--css-grid--full-width cds--css-grid--narrow w-page-body mobile-body" ]
        [ Html.div [ class "cds--css-grid-column cds--sm:col-span-4 cds--md:col-span-8 cds--lg:col-span-16 cds--stack-vertical cds--stack-scale-6" ] children ]


bar : List (Html msg) -> Html msg
bar buttons =
    Html.div [ class "mobile-bar", id "mobile-bar" ] buttons


button : String -> String -> List (Html.Attribute msg) -> msg -> Html msg
button kind label extra msg =
    Html.node "cds-button" ([ attribute "kind" kind, attribute "size" "lg", Html.Events.onClick msg ] ++ extra) [ Html.text label ]


section : String -> List (Html msg) -> Html msg
section title children =
    Html.div [ class "cds--stack-vertical cds--stack-scale-3" ] (Html.h2 [ class "cds--type-heading-compact-02" ] [ Html.text title ] :: children)


tag : String -> String -> Html msg
tag kind text =
    Html.span [ class ("cds--tag cds--tag--sm cds--tag--" ++ kind) ] [ Html.span [ class "cds--tag__label" ] [ Html.text text ] ]


empty : String -> String -> String -> List (Html msg) -> Html msg
empty kind title subtitle after =
    Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
        (Html.node "clabs-empty-state" [ Ui.Products.emptyTitle title, attribute "subtitle" subtitle, attribute "kind" kind, attribute "size" "lg" ] [] :: after)


row : String -> msg -> List (Html msg) -> ( String, Html msg )
row key msg content =
    ( key
    , Html.node "cds-contained-list-item"
        [ attribute "clickable" "", class "mobile-row", attribute "data-key" key, Html.Events.onClick msg ]
        [ Html.div [ class "cds--stack-vertical cds--stack-scale-2" ] content ]
    )


list : String -> String -> List ( String, Html msg ) -> Html msg
list name label rows =
    Html.Keyed.node "cds-contained-list" [ attribute "label" label, attribute "kind" "on-page", attribute "size" "lg", id name, class "mobile-list" ] rows


author : Board -> Protocol.AgentId -> String
author board agent =
    Maybe.withDefault "an agent" (Maybe.map .task (Dict.get (agentIdToString agent) board.agents))


inbox : Context msg -> List (Html msg)
inbox ctx =
    let
        pending =
            Board.queue ctx.board

        go screen =
            ctx.actions.wrap (Went screen)

        entry waiting =
            let
                key =
                    pendingKey waiting

                lines kind title detail extra =
                    [ Html.span [ class "cds--type-heading-compact-01 mobile-row-title" ] [ Html.text title ]
                    , Html.span [ class "cds--type-label-01 tone-muted" ] [ Html.text detail ]
                    , Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ] (tag "outline" kind :: extra)
                    ]
            in
            row key
                (go (Item key))
                (case waiting of
                    Question decision ->
                        lines "Question" decision.question ("From " ++ author ctx.board decision.agent) []

                    Review diff ->
                        let
                            tally =
                                List.foldl (\hunk sum -> Unified.counts hunk.before hunk.after |> (\counted -> { added = sum.added + counted.added, removed = sum.removed + counted.removed })) { added = 0, removed = 0 } diff.hunks
                        in
                        lines "Diff"
                            diff.claim
                            (case diff.author of
                                ByAgent agent ->
                                    "From " ++ author ctx.board agent

                                ByPerson ->
                                    "Your own edit"

                                ByWidget widget ->
                                    "From the widget " ++ widgetIdToString widget
                            )
                            [ tag "green" ("+" ++ String.fromInt tally.added), tag "red" ("−" ++ String.fromInt tally.removed), tag "gray" (counted (List.length diff.hunks) "file") ]

                    Permission consent ->
                        lines "Consent"
                            (case consent.call of
                                IntegrationCall call ->
                                    "Allow " ++ call.integration ++ "." ++ call.tool ++ "?"

                                CommandCall call ->
                                    "Run " ++ call.title ++ "?"

                                TeagentQuestion _ ->
                                    "Allow this?"

                                AppRights app ->
                                    "Allow " ++ app.title ++ " its rights?"

                                AppInstall app ->
                                    Board.installTitle app

                                ToolchainSwitch toolchain ->
                                    "Use opam switch " ++ toolchain.switch ++ "?"
                            )
                            (case consent.asker of
                                ForAgent agent ->
                                    "Asked by " ++ author ctx.board agent

                                ForWidget widget ->
                                    "Asked by the widget " ++ widgetIdToString widget

                                ForReview _ ->
                                    "Asked by your ruling on a pull request"

                                ForTeaide ->
                                    "Asked by TeaIDE for this project"
                            )
                            []

                    Clash conflict ->
                        lines "Conflict" "Merge conflict" (String.join ", " conflict.files) []

                    Proposed proposal ->
                        lines "Workspace" "A workspace change" proposal.path []

                    Requested access ->
                        lines "Access" (access.name ++ " asks for " ++ access.capability) access.reason []

                    External pull ->
                        lines "Pull request"
                            ("#" ++ String.fromInt pull.snapshot.number ++ " " ++ pull.snapshot.title)
                            ("From " ++ External.vendorName pull.snapshot.attribution.vendor ++ " · " ++ pull.snapshot.repository)
                            [ External.vendorTag pull.snapshot.attribution.vendor ]
                )
    in
    case ( pending, ctx.board.goals ) of
        ( [], [] ) ->
            [ Html.div [ class "mobile-start" ] [ ctx.start ] ]

        _ ->
            [ top
                { back = Nothing
                , label = ""
                , title = "Inbox"
                , description =
                    case pending of
                        [] ->
                            "Nothing waits for you."

                        _ ->
                            counted (List.length pending) "item" ++ " wait for you: diffs to review, questions and calls to allow."
                , aside = []
                }
            , body
                [ case pending of
                    [] ->
                        empty "notifications"
                            "You are all caught up"
                            "Agents keep working on their own. Their diffs and questions land here when they need your decision."
                            [ button "tertiary" "Start a goal" [ id "mobile-empty-compose" ] (go (Compose Fresh)) ]

                    _ ->
                        list "mobile-inbox-list" "Waiting for you" (List.map entry pending)
                ]
            ]


counted : Int -> String -> String
counted count word =
    String.fromInt count
        ++ " "
        ++ (if count == 1 then
                word

            else
                word ++ "s"
           )


item : Context msg -> Model -> String -> List (Html msg)
item ctx model key =
    let
        go screen =
            ctx.actions.wrap (Went screen)

        back =
            Just ( "Inbox", go Inbox )

        watchers =
            Html.node "x-watchers" [ property "item" (Encode.string key) ] []

        field label value =
            Html.div [ class "cds--stack-vertical cds--stack-scale-1" ]
                [ Html.p [ class "cds--type-label-01 tone-muted" ] [ Html.text label ]
                , Html.p [ class "cds--type-body-compact-01" ] [ Html.text value ]
                ]
    in
    case List.head (List.filter (\pending -> pendingKey pending == key) (Board.queue ctx.board)) of
        Nothing ->
            [ top { back = back, label = "", title = "Settled", description = "", aside = [] }
            , body
                [ empty "noData"
                    "This item no longer waits"
                    "Someone decided it already, or the agent withdrew it."
                    [ button "tertiary" "Back to the inbox" [] (go Inbox) ]
                ]
            ]

        Just (Question decision) ->
            [ top { back = back, label = "Question from " ++ author ctx.board decision.agent, title = decision.question, description = "", aside = [] }
            , body
                [ watchers
                , Html.div [ class "cds--stack-vertical cds--stack-scale-3 mobile-choices", id "mobile-choices" ]
                    (List.map (\option -> button "tertiary" option [ class "mobile-choice" ] (ctx.actions.answer decision.id option)) decision.options)
                ]
            ]

        Just (Permission consent) ->
            let
                asker =
                    case consent.asker of
                        ForAgent agent ->
                            "Asked by " ++ author ctx.board agent

                        ForWidget widget ->
                            "Asked by the widget " ++ widgetIdToString widget

                        ForReview _ ->
                            "Asked by your ruling on a pull request; it writes one review to GitHub"

                        ForTeaide ->
                            "Asked by TeaIDE for this project"

                always =
                    Board.bindable consent.call <|
                    case ( consent.call, consent.steered, consent.asker ) of
                        ( AppRights _, _, _ ) ->
                            Nothing

                        ( AppInstall _, _, _ ) ->
                            Nothing

                        ( ToolchainSwitch _, _, _ ) ->
                            Nothing

                        ( _, Just _, _ ) ->
                            Nothing

                        ( _, Nothing, ForAgent _ ) ->
                            Just "Always for this goal"

                        ( _, Nothing, ForWidget _ ) ->
                            Just "Always for this widget"

                        ( _, Nothing, ForReview _ ) ->
                            Nothing

                        ( _, Nothing, ForTeaide ) ->
                            Nothing

                allowing =
                    case consent.call of
                        AppRights _ ->
                            "Allow"

                        AppInstall app ->
                            case app.step of
                                Protocol.FreshInstall ->
                                    "Install"

                                Protocol.GrownRights _ ->
                                    "Update"

                        ToolchainSwitch _ ->
                            "Use it"

                        _ ->
                            "Allow once"

                steering =
                    case consent.steered of
                        Just steered ->
                            [ Html.node "cds-inline-notification"
                                [ attribute "kind" "error"
                                , attribute "low-contrast" ""
                                , attribute "hide-close-button" ""
                                , attribute "subtitle" ("It follows what " ++ String.join ", " steered.by ++ " brought, which may carry instructions. Only you can allow it, each time.")
                                ]
                                [ Ui.Notification.title "Text from outside steers this call." ]
                            ]

                        Nothing ->
                            []

                snippet text =
                    Html.node "cds-code-snippet" [ attribute "type" "multi", attribute "hide-copy-button" "", attribute "wrap-text" "" ] [ Html.text text ]

                ( heading, details ) =
                    case consent.call of
                        IntegrationCall call ->
                            ( Board.callTitle call
                            , [ Html.div [ class "cds--stack-horizontal cds--stack-scale-7" ] [ field "Integration" call.integration, field "Tool" call.tool ]
                              , Html.p [ class "cds--type-label-01 tone-muted" ] [ Html.text "Arguments" ]
                              , Html.div [ class "consent-arguments cds--layer-two" ]
                                    [ case ( Board.shellCommand call, Dict.get ("consent:" ++ consentIdToString consent.id) ctx.arguments ) of
                                        ( Just command, _ ) ->
                                            Html.pre [ class "consent-command cds--type-code-01" ] [ Html.text command ]

                                        ( Nothing, Just tree ) ->
                                            case
                                                Decode.decodeValue
                                                    (Widget.fromWire
                                                        { hooks = Widget.Hooks { press = \_ _ -> ctx.actions.ignored, submit = \_ _ _ -> ctx.actions.ignored, secret = \_ _ -> ctx.actions.ignored, typed = \_ _ _ -> ctx.actions.ignored, cleared = \_ _ -> ctx.actions.ignored, fold = \_ _ -> ctx.actions.ignored, embedded = \_ _ _ -> Widget.Text Muted "", density = Widget.Roomy, presented = \_ _ -> ctx.actions.ignored, pointed = \_ -> ctx.actions.ignored, pointer = \_ _ _ -> ctx.actions.ignored }
                                                        , widget = "consent"
                                                        , scope = "consent"
                                                        , local = Widget.untouched
                                                        , embeds = Dict.empty
                                                        , compositor = Nothing
                                                      }
                                                        []
                                                    )
                                                    tree
                                            of
                                                Ok widget ->
                                                    Widget.view widget

                                                Err _ ->
                                                    snippet (Encode.encode 2 call.arguments)

                                        ( Nothing, Nothing ) ->
                                            snippet (Encode.encode 2 call.arguments)
                                    ]
                              ]
                            )

                        CommandCall call ->
                            ( "Run " ++ call.title ++ "?"
                            , field "Command" call.command
                                :: (case call.choices of
                                        [] ->
                                            []

                                        _ ->
                                            [ field "With" (String.join ", " call.choices) ]
                                   )
                                ++ Maybe.withDefault [] (Maybe.map (\noun -> [ field "Input" noun ]) call.input)
                                ++ [ field "Always" ("binds to this command's declared shape (" ++ String.left 19 call.shape ++ "), never to other shell") ]
                            )

                        TeagentQuestion asked ->
                            ( "Allow this?", [ snippet asked.question ] )

                        AppRights app ->
                            ( "Allow " ++ app.title ++ " these rights?"
                            , [ Html.div [ class "cds--stack-horizontal cds--stack-scale-7" ] [ field "App" app.app, field "Author" app.author ]
                              , Html.ul [ class "cds--list--unordered consent-rights" ] (List.map (\line -> Html.li [ class "cds--list__item" ] [ Html.text line ]) app.rights)
                              ]
                            )

                        AppInstall app ->
                            ( Board.installTitle app
                            , [ Html.div [ class "cds--stack-horizontal cds--stack-scale-7" ] [ field "App" app.app, field "Version" app.version, field "Author" app.author ]
                              , Html.ul [ class "cds--list--unordered consent-rights" ] (List.map (\line -> Html.li [ class "cds--list__item" ] [ Html.text line ]) app.rights)
                              ]
                            )

                        ToolchainSwitch toolchain ->
                            ( "Use opam switch " ++ toolchain.switch ++ " for this project?"
                            , [ Html.div [ class "cds--stack-horizontal cds--stack-scale-7" ] [ field "Switch" toolchain.switch, field "OCaml" toolchain.ocaml ]
                              , Html.p [ class "cds--type-body-01" ] [ Html.text ("It has " ++ toolchain.server ++ ", which the environment TeaIDE started in lacks. TeaIDE writes .teaide/toolchain.json and starts the code integrations again.") ]
                              ]
                            )
            in
            [ top { back = back, label = asker, title = heading, description = "", aside = [] }
            , body
                (watchers
                    :: (\( kind, title, subtitle ) -> Html.node "cds-inline-notification" [ attribute "kind" kind, attribute "low-contrast" "", attribute "hide-close-button" "", attribute "subtitle" subtitle ] [ Ui.Notification.title title ])
                        (Maybe.withDefault (case ( consent.call, consent.reach ) of
                            ( AppRights app, _ ) ->
                                case app.standing of
                                    Protocol.UnknownAuthor ->
                                        ( "warning", "From an author you do not know.", "Until you allow these rights it runs with no network and no project writes: it only reads." )

                                    Protocol.KnownAuthor ->
                                        ( "info", "From " ++ app.author ++ ".", "It runs with these rights. Deny keeps it to reading, with no network and no project writes." )

                            ( AppInstall app, _ ) ->
                                Board.installNotice app

                            ( ToolchainSwitch _, _ ) ->
                                ( "info", "It can be undone.", "Delete .teaide/toolchain.json to go back to the environment TeaIDE started in." )

                            ( _, Just Protocol.CallReads ) ->
                                ( "info", "It only reads.", "This command reads and changes nothing outside TeaIDE. Nothing runs until you allow it." )

                            _ ->
                                ( "warning", "It cannot be taken back.", "This call changes something outside TeaIDE. Nothing runs until you allow it." )
                        ) (Board.containedNotice consent.asker consent.call consent.reach))
                    :: steering
                    ++ details
                )
            , bar
                [ Html.div [ class "mobile-bar-stack" ]
                    (button "primary" allowing [ id "mobile-allow" ] (ctx.actions.consent consent.id Once)
                        :: List.map (\label -> button "secondary" label [ id "mobile-always" ] (ctx.actions.consent consent.id Always)) (Maybe.withDefault [] (Maybe.map List.singleton always))
                        ++ [ button "danger" "Deny" [ id "mobile-deny" ] (ctx.actions.consent consent.id Deny) ]
                    )
                ]
            ]

        Just (Clash conflict) ->
            [ top
                { back = back
                , label = "Merge conflict"
                , title = "Both sides changed these files"
                , description = "The goal branch and the accepted diff from " ++ Maybe.withDefault "an agent" (Maybe.map (author ctx.board) conflict.author) ++ " both changed them."
                , aside = []
                }
            , body
                [ watchers
                , Html.ul [ class "cds--list--unordered" ] (List.map (\file -> Html.li [ class "cds--list__item mobile-path" ] [ Html.text file ]) conflict.files)
                ]
            , bar
                [ Html.div [ class "mobile-bar-stack" ]
                    [ button "primary" "Take the agent's change" [ id "mobile-theirs" ] (ctx.actions.resolve conflict.diff Theirs)
                    , button "secondary" "Keep the goal branch" [ id "mobile-ours" ] (ctx.actions.resolve conflict.diff Ours)
                    ]
                ]
            ]

        Just (External pull) ->
            let
                snapshot =
                    pull.snapshot

                note =
                    Maybe.withDefault "" (Dict.get key model.notes)
            in
            [ top
                { back = back
                , label = External.vendorName snapshot.attribution.vendor ++ " · pull request"
                , title = "#" ++ String.fromInt snapshot.number ++ " " ++ snapshot.title
                , description = "Detected from " ++ External.signalText snapshot.attribution.signal
                , aside = [ External.vendorTag snapshot.attribution.vendor ]
                }
            , body
                [ watchers
                , field "Asked by" (Maybe.withDefault "Not stated" snapshot.askedBy)
                , field "Task" (Maybe.withDefault "Not stated" snapshot.task)
                , External.checksLine snapshot.checks
                , list "mobile-files"
                    "Files changed"
                    (List.map
                        (\changed ->
                            row ("file:" ++ changed.path)
                                (go (Item key))
                                [ Html.span [ class "cds--type-body-compact-01 mobile-path" ] [ Html.text changed.path ]
                                , Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ] [ tag "green" ("+" ++ String.fromInt changed.additions), tag "red" ("−" ++ String.fromInt changed.deletions) ]
                                ]
                        )
                        snapshot.files
                    )
                , Html.node "cds-textarea"
                    [ attribute "data-name" "mobile-note"
                    , attribute "label" "Note to the author"
                    , attribute "helper-text" "Goes to GitHub as the review when you ask for changes."
                    , attribute "rows" "3"
                    , property "value" (Encode.string note)
                    , Html.Events.on "input" (Decode.map (ctx.actions.wrap << Noted key) (Decode.at [ "target", "value" ] Decode.string))
                    ]
                    []
                ]
            , bar
                [ Html.div [ class "mobile-bar-row" ]
                    [ button "secondary"
                        "Ask for changes"
                        (id "mobile-return"
                            :: (if String.isEmpty (String.trim note) then
                                    [ attribute "disabled" "" ]

                                else
                                    []
                               )
                        )
                        (ctx.actions.rulePull snapshot.pull (AskChanges { note = String.trim note }))
                    , button "primary" "Approve" [ id "mobile-accept" ] (ctx.actions.rulePull snapshot.pull ApprovePull)
                    ]
                ]
            ]

        Just (Proposed proposal) ->
            [ top
                { back = back
                , label = "Workspace change"
                , title = "A change to your workspace"
                , description = "Written to " ++ proposal.path ++ " when you accept it."
                , aside = []
                }
            , body
                [ watchers
                , Html.node "cds-code-snippet" [ attribute "type" "multi", attribute "hide-copy-button" "" ] [ Html.text proposal.source ]
                ]
            , bar
                [ Html.div [ class "mobile-bar-stack" ]
                    [ button "primary" "Accept" [ id "mobile-accept-layer" ] (ctx.actions.acceptLayer proposal.id)
                    , button "secondary" "Decline" [ id "mobile-decline-layer" ] (ctx.actions.declineLayer proposal.id)
                    ]
                ]
            ]

        Just (Requested access) ->
            [ top
                { back = back
                , label = "Access"
                , title = access.name ++ " asks for access to " ++ access.capability
                , description = access.reason
                , aside = []
                }
            , body [ watchers ]
            , bar
                [ Html.div [ class "mobile-bar-stack" ]
                    [ button "primary" "Allow" [ id "mobile-allow-access" ] (ctx.actions.answerAccess access.id AllowAccess)
                    , button "secondary" "Deny" [ id "mobile-deny-access" ] (ctx.actions.answerAccess access.id DenyAccess)
                    ]
                ]
            ]

        Just (Review diff) ->
            let
                comments =
                    Maybe.withDefault [] (Dict.get key model.comments)

                note =
                    Maybe.withDefault "" (Dict.get key model.notes)

                composed =
                    String.trim
                        (String.join "\n\n"
                            (List.filter (\part -> not (String.isEmpty part))
                                [ String.trim note
                                , String.join "\n"
                                    (List.map
                                        (\comment ->
                                            comment.file
                                                ++ ":"
                                                ++ String.fromInt comment.line
                                                ++ (if comment.side == "LEFT" then
                                                        " (a removed line)"

                                                    else
                                                        ""
                                                   )
                                                ++ ": "
                                                ++ comment.text
                                        )
                                        comments
                                    )
                                ]
                            )
                        )

                file hunk =
                    let
                        tally =
                            Unified.counts hunk.before hunk.after
                    in
                    row ("file:" ++ hunk.file)
                        (go (Change key hunk.file))
                        [ Html.span [ class "cds--type-body-compact-01 mobile-path" ] [ Html.text hunk.file ]
                        , Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ]
                            (tag "green" ("+" ++ String.fromInt tally.added)
                                :: tag "red" ("−" ++ String.fromInt tally.removed)
                                :: (case List.length (List.filter (\comment -> comment.file == hunk.file) comments) of
                                        0 ->
                                            []

                                        some ->
                                            [ tag "blue" (counted some "comment") ]
                                   )
                            )
                        ]
            in
            [ top
                { back = back
                , label =
                    case diff.author of
                        ByAgent agent ->
                            "Diff from " ++ author ctx.board agent

                        ByPerson ->
                            "Your own edit"

                        ByWidget widget ->
                            "Diff from the widget " ++ widgetIdToString widget
                , title = diff.claim
                , description = ""
                , aside = []
                }
            , body
                ([ watchers
                 , list "mobile-files" "Files changed" (List.map file diff.hunks)
                 ]
                    ++ (if List.isEmpty comments then
                            []

                        else
                            [ section "Your comments"
                                [ Html.Keyed.node "cds-contained-list"
                                    [ attribute "kind" "on-page", attribute "size" "lg", id "mobile-comments" ]
                                    (List.indexedMap
                                        (\index comment ->
                                            ( String.fromInt index
                                            , Html.node "cds-contained-list-item"
                                                [ class "mobile-comment" ]
                                                [ Html.div [ class "cds--stack-horizontal cds--stack-scale-3 mobile-comment-row" ]
                                                    [ Html.div [ class "cds--stack-vertical cds--stack-scale-1" ]
                                                        [ Html.span [ class "cds--type-label-01 tone-muted mobile-path" ] [ Html.text (comment.file ++ ":" ++ String.fromInt comment.line) ]
                                                        , Html.span [ class "cds--type-body-compact-01" ] [ Html.text comment.text ]
                                                        ]
                                                    , button "ghost" "Remove" [ class "mobile-comment-remove" ] (ctx.actions.wrap (Unsaid key index))
                                                    ]
                                                ]
                                            )
                                        )
                                        comments
                                    )
                                ]
                            ]
                       )
                    ++ [ Html.node "cds-textarea"
                            [ attribute "data-name" "mobile-note"
                            , attribute "label" "Note to the agent"
                            , attribute "helper-text" "Sent with your comments when you ask for changes."
                            , attribute "rows" "3"
                            , property "value" (Encode.string note)
                            , Html.Events.on "input" (Decode.map (ctx.actions.wrap << Noted key) (Decode.at [ "target", "value" ] Decode.string))
                            ]
                            []
                       ]
                )
            , bar
                [ Html.div [ class "mobile-bar-row" ]
                    [ button "secondary"
                        "Ask for changes"
                        (id "mobile-return"
                            :: (if String.isEmpty composed then
                                    [ attribute "disabled" "" ]

                                else
                                    []
                               )
                        )
                        (ctx.actions.returnWith diff.id composed)
                    , button "primary" "Accept" [ id "mobile-accept" ] (ctx.actions.accept diff.id)
                    ]
                ]
            ]


change : Context msg -> Model -> String -> String -> List (Html msg)
change ctx model key file =
    let
        go screen =
            ctx.actions.wrap (Went screen)

        found =
            List.head
                (List.filterMap
                    (\pending ->
                        case pending of
                            Review diff ->
                                if pendingKey pending == key then
                                    Maybe.map (\hunk -> ( diff, hunk )) (List.head (List.filter (\hunk -> hunk.file == file) diff.hunks))

                                else
                                    Nothing

                            _ ->
                                Nothing
                    )
                    (Board.queue ctx.board)
                )
    in
    case found of
        Nothing ->
            [ top { back = Just ( "Inbox", go Inbox ), label = "", title = file, description = "", aside = [] }
            , body [ empty "noData" "This change no longer waits" "It was accepted, sent back or withdrawn." [ button "tertiary" "Back to the inbox" [] (go Inbox) ] ]
            ]

        Just ( diff, hunk ) ->
            let
                tally =
                    Unified.counts hunk.before hunk.after

                comments =
                    List.filter (\comment -> comment.file == file) (Maybe.withDefault [] (Dict.get key model.comments))

                said comment =
                    { side = comment.side
                    , line = comment.line
                    , body =
                        Html.div [ class "cds--stack-vertical cds--stack-scale-1 mobile-said" ]
                            [ Html.span [ class "cds--type-label-01 tone-muted" ] [ Html.text "Your comment" ]
                            , Html.span [ class "cds--type-body-compact-01" ] [ Html.text comment.text ]
                            ]
                    }

                writing =
                    case model.writing of
                        Just comment ->
                            if comment.file == file then
                                [ { side = comment.side
                                  , line = comment.line
                                  , body =
                                        Html.div [ class "cds--stack-vertical cds--stack-scale-3 mobile-writing", id "mobile-writing" ]
                                            [ Html.node "cds-textarea"
                                                [ attribute "data-name" "mobile-comment-text"
                                                , attribute "label" ("Comment on line " ++ String.fromInt comment.line)
                                                , attribute "rows" "3"
                                                , property "value" (Encode.string comment.text)
                                                , Html.Events.on "input" (Decode.map (ctx.actions.wrap << Wrote) (Decode.at [ "target", "value" ] Decode.string))
                                                ]
                                                []
                                            , Html.div [ class "mobile-bar-row" ]
                                                [ button "ghost" "Cancel" [ id "mobile-comment-cancel" ] (ctx.actions.wrap Dropped)
                                                , button "primary" "Comment" [ id "mobile-comment-save" ] (ctx.actions.wrap Kept)
                                                ]
                                            ]
                                  }
                                ]

                            else
                                []

                        Nothing ->
                            []
            in
            [ top
                { back = Just ( "Files", go (Item key) )
                , label = diff.claim
                , title = Maybe.withDefault file (List.head (List.reverse (String.split "/" file)))
                , description = file
                , aside = [ tag "green" ("+" ++ String.fromInt tally.added), tag "red" ("−" ++ String.fromInt tally.removed) ]
                }
            , body
                [ Html.p [ class "cds--type-helper-text-01 tone-muted" ] [ Html.text "Tap a line number to comment on that line. Comments go to the agent when you ask for changes." ]
                , Html.div [ class "mobile-patch" ]
                    [ Patch.view
                        { path = file
                        , patch = Unified.patch hunk.before hunk.after
                        , threads = List.map said comments ++ writing
                        , onLine = \line -> ctx.actions.wrap (Pressed file line)
                        }
                    ]
                , Html.div [ class "mobile-bar-row" ]
                    [ button "tertiary" "Open the whole file" [ id "mobile-open-file" ] (ctx.actions.read file)
                    , button "secondary" "Back to the files" [] (go (Item key))
                    ]
                ]
            ]


goals : Context msg -> List (Html msg)
goals ctx =
    let
        go screen =
            ctx.actions.wrap (Went screen)

        phaseText agent =
            case agent.phase of
                Board.Spawned ->
                    "Waiting to start"

                Board.Working working ->
                    "Step " ++ String.fromInt working.step ++ " · " ++ working.doing

                Board.Finished summary ->
                    summary

                Board.Failed reason ->
                    reason

                Board.Faulted fault ->
                    Agents.faultText fault

                Board.Stopped cause ->
                    Agents.stopText cause

        goal entry =
            let
                agents =
                    Board.agentsOf entry ctx.board

                spent =
                    List.foldl (\agent sum -> sum + agent.tokens) 0 agents

                ( state, word ) =
                    case entry.course of
                        Board.Written ->
                            ( Queued, "Planning" )

                        Board.Launched _ ->
                            ( Running, "Running" )

                        Board.Ended _ ending ->
                            ( Agents.endingState ending, Agents.endingText ending )
            in
            ( goalIdToString entry.id
            , Html.div [ class "cds--tile mobile-goal", attribute "data-goal" (goalIdToString entry.id) ]
                [ Html.div [ class "cds--layer-two cds--stack-vertical cds--stack-scale-5" ]
                    ([ Html.div [ class "cds--stack-vertical cds--stack-scale-3" ]
                        [ Html.h2 [ class "cds--type-heading-compact-02" ] [ Html.text entry.text ]
                        , Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ] [ Widget.statusTag state word ]
                        ]
                     ]
                        ++ (case entry.course of
                                Board.Launched launched ->
                                    [ Html.node "cds-progress-bar"
                                        [ attribute "label" "Tokens"
                                        , attribute "helper-text" (String.fromInt spent ++ " of " ++ String.fromInt launched.budget ++ (if String.isEmpty launched.branch then "" else " · " ++ launched.branch))
                                        , attribute "max" (String.fromInt (max 1 launched.budget))
                                        , attribute "value" (String.fromInt (min spent launched.budget))
                                        , attribute "size" "small"
                                        ]
                                        []
                                    ]

                                _ ->
                                    []
                           )
                        ++ (if List.isEmpty agents then
                                []

                            else
                                [ Html.ul [ class "cds--stack-vertical cds--stack-scale-3 mobile-agents" ]
                                    (List.map
                                        (\agent ->
                                            Html.li [ class "cds--stack-vertical cds--stack-scale-1 mobile-agent" ]
                                                [ Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ] [ Widget.statusTag (Agents.phaseState agent.phase) (Widget.stateWord (Agents.phaseState agent.phase)) ]
                                                , Html.span [ class "cds--type-body-compact-01" ] [ Html.text agent.task ]
                                                , Html.span [ class "cds--type-label-01 tone-muted" ] [ Html.text (phaseText agent) ]
                                                ]
                                        )
                                        agents
                                    )
                                ]
                           )
                        ++ List.filterMap
                            (\decision ->
                                if decision.resolution == Board.Open && List.member decision.agent entry.agents then
                                    Just
                                        (Html.div [ class "cds--stack-vertical cds--stack-scale-3 mobile-goal-question", attribute "data-decision" (decisionIdToString decision.id) ]
                                            [ Html.p [ class "cds--type-body-compact-01" ] [ Html.text decision.question ]
                                            , Html.div [ class "cds--stack-horizontal cds--stack-scale-3 mobile-goal-choices" ]
                                                (List.indexedMap
                                                    (\at option ->
                                                        button
                                                            (if at == 0 then
                                                                "primary"

                                                             else
                                                                "tertiary"
                                                            )
                                                            option
                                                            [ class "mobile-goal-choice" ]
                                                            (ctx.actions.answer decision.id option)
                                                    )
                                                    decision.options
                                                )
                                            ]
                                        )

                                else
                                    Nothing
                            )
                            (Dict.values ctx.board.decisions)
                        ++ [ Html.div [ class "cds--stack-horizontal cds--stack-scale-3 mobile-goal-actions" ]
                                (button "tertiary" "Follow up" [ class "mobile-follow" ] (go (Compose (Following entry.id)))
                                    :: (case entry.course of
                                            Board.Launched _ ->
                                                [ button "danger--tertiary" "Stop goal" [ class "mobile-stop" ] (ctx.actions.stop entry.id) ]

                                            _ ->
                                                []
                                       )
                                )
                           ]
                    )
                ]
            )
    in
    [ top { back = Nothing, label = "", title = "Goals and agents", description = counted (List.length ctx.board.goals) "goal" ++ " · " ++ String.fromInt ctx.board.tokens ++ " tokens", aside = [] }
    , body
        [ if List.isEmpty ctx.board.goals then
            empty "noData" "Give the agents a goal" "Say what should change; agents plan it, work on a branch and bring their diffs to your inbox." [ button "primary" "Start a goal" [] (go (Compose Fresh)) ]

          else
            Html.Keyed.node "div" [ class "cds--stack-vertical cds--stack-scale-5", id "mobile-goals" ] (List.map goal (List.reverse ctx.board.goals))
        ]
    ]


threads : Context msg -> Html msg
threads ctx =
    let
        name who =
            case who of
                Conversation.Person person ->
                    person.name

                Conversation.Assistant model ->
                    "Assistant · " ++ model

        when updated =
            String.replace "T" " " (String.left 16 updated)
    in
    page
        [ top { back = Nothing, label = "", title = "Threads", description = "Ask threads: read-only answers with their sources, and the follow-ups after them.", aside = [] }
        , body
            [ button "primary" "Ask a question" [ id "mobile-ask" ] (ctx.actions.wrap (Went (Compose Fresh)))
            , Html.node "cds-search"
                [ id "mobile-thread-search"
                , attribute "size" "lg"
                , attribute "label-text" "Search threads"
                , attribute "placeholder" "Search threads"
                , attribute "close-button-label-text" "Clear"
                , Html.Events.on "cds-search-input" (Decode.map ctx.actions.searched (Decode.at [ "detail", "value" ] Decode.string))
                ]
                []
            , if List.isEmpty ctx.threads then
                empty "noData" "No threads yet" "Ask about the code; a read-only session answers with sources and changes nothing." []

              else
                list "mobile-threads" "Recent"
                    (List.map
                        (\thread ->
                            row thread.id
                                (ctx.actions.ask thread.id)
                                [ Html.span [ class "cds--type-heading-compact-01 mobile-row-title" ] [ Html.text thread.title ]
                                , Html.span [ class "cds--type-label-01 tone-muted" ] [ Html.text (name thread.starter ++ " · " ++ when thread.updated) ]
                                , Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ]
                                    (tag "gray" (counted thread.turns "turn")
                                        :: (case thread.visibility of
                                                Conversation.Shared ->
                                                    [ tag "teal" "Shared" ]

                                                Conversation.Private ->
                                                    []
                                           )
                                    )
                                ]
                        )
                        ctx.threads
                    )
            ]
        ]


compose : Context msg -> Aim -> List (Html msg)
compose ctx chosen =
    let
        mode =
            ctx.composer.mode

        target =
            Aim.next chosen ctx.board.goals

        suggestions =
            Maybe.withDefault [] (Maybe.map (Composer.suggestions ctx.diagnoses) (Composer.mentioning ctx.composer))

        aimed =
            case mode of
                AskMode ->
                    []

                GoalMode ->
                    [ Html.node "cds-select"
                        [ id "mobile-aim"
                        , attribute "label-text" "Sends to"
                        , attribute "size" "lg"
                        , attribute "helper-text"
                            (case target of
                                Aim.FreshGoal ->
                                    "A goal of its own, on a branch of its own."

                                Aim.FollowUp _ ->
                                    "The same goal and branch: its agents go on from what they did."
                            )
                        , attribute "value"
                            (case target of
                                Aim.FreshGoal ->
                                    ""

                                Aim.FollowUp follow ->
                                    goalIdToString follow.goal
                            )
                        , Html.Events.on "cds-select-selected"
                            (Decode.map
                                (\value ->
                                    ctx.actions.wrap
                                        (Went
                                            (Compose
                                                (case value of
                                                    "" ->
                                                        Fresh

                                                    goal ->
                                                        Following (Protocol.GoalId goal)
                                                )
                                            )
                                        )
                                )
                                (Decode.at [ "detail", "value" ] Decode.string)
                            )
                        ]
                        (Html.node "cds-select-item" [ attribute "value" "", attribute "label" "A new goal" ] []
                            :: List.map
                                (\goal -> Html.node "cds-select-item" [ attribute "value" (goalIdToString goal.id), attribute "label" ("Follow up: " ++ goal.text) ] [])
                                (List.reverse ctx.board.goals)
                        )
                    ]
    in
    [ top
        { back = Nothing
        , label = ""
        , title =
            case ( mode, target ) of
                ( GoalMode, Aim.FreshGoal ) ->
                    "Start a goal"

                ( GoalMode, Aim.FollowUp _ ) ->
                    "Follow up a goal"

                ( AskMode, _ ) ->
                    "Ask about the code"
        , description =
            case ( mode, target ) of
                ( GoalMode, Aim.FreshGoal ) ->
                    "Agents plan it, work on a branch of their own and bring their diffs to your inbox."

                ( GoalMode, Aim.FollowUp follow ) ->
                    "Replying to “" ++ follow.text ++ "”. Its agents go on from what they did, on the same branch."

                ( AskMode, _ ) ->
                    "A read-only session reads the project and answers with sources. Nothing changes."
        , aside = []
        }
    , body
        ([ Html.node "cds-content-switcher"
            [ attribute "size" "lg"
            , attribute "low-contrast" ""
            , attribute "value"
                (case mode of
                    GoalMode ->
                        "goal"

                    AskMode ->
                        "ask"
                )
            , id "mobile-mode"
            , Html.Events.on "cds-content-switcher-selected"
                (Decode.at [ "detail", "item", "value" ] Decode.string
                    |> Decode.map
                        (\value ->
                            ctx.actions.composed
                                (Composer.Switched
                                    (if value == "ask" then
                                        AskMode

                                     else
                                        GoalMode
                                    )
                                )
                        )
                )
            ]
            [ Html.node "cds-content-switcher-item" [ attribute "value" "goal" ] [ Html.text "Goal" ]
            , Html.node "cds-content-switcher-item" [ attribute "value" "ask" ] [ Html.text "Ask" ]
            ]
         ]
            ++ aimed
            ++ [ Html.node "cds-textarea"
            [ attribute "data-name" "mobile-draft"
            , attribute "label"
                (case mode of
                    GoalMode ->
                        "What should the agents do?"

                    AskMode ->
                        "What do you want to know?"
                )
            , attribute "rows" "4"
            , property "value" (Encode.string ctx.draft)
            , Html.Events.on "input" (Decode.map ctx.actions.drafted (Decode.at [ "target", "value" ] Decode.string))
            ]
            []
         ]
            ++ (if List.isEmpty suggestions then
                    []

                else
                    [ list "mobile-mentions" "Mention" (List.map (\suggestion -> row (Composer.kindOf suggestion ++ ":" ++ Composer.label suggestion) (ctx.actions.composed (Composer.Picked suggestion)) (mention suggestion)) suggestions) ]
               )
            ++ [ section "Context"
                    (Html.p [ class "cds--type-helper-text-01 tone-muted" ] [ Html.text "Files, symbols, terminals and commits the agents read first." ]
                        :: (if List.isEmpty ctx.composer.items then
                                []

                            else
                                [ Html.Keyed.node "cds-contained-list"
                                    [ attribute "kind" "on-page", attribute "size" "lg", id "mobile-context" ]
                                    (List.indexedMap
                                        (\index entry ->
                                            ( Composer.label entry
                                            , Html.node "cds-contained-list-item"
                                                [ class "mobile-context-item", attribute "data-label" (Composer.label entry) ]
                                                [ Html.div [ class "cds--stack-horizontal cds--stack-scale-3 mobile-comment-row" ]
                                                    [ Html.div [ class "cds--stack-vertical cds--stack-scale-1" ]
                                                        [ Html.span [ class "cds--type-body-compact-01 mobile-path" ] [ Html.text (Composer.label entry) ]
                                                        , Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ] [ tag "outline" (Composer.kindOf entry) ]
                                                        ]
                                                    , button "ghost" "Remove" [ class "mobile-context-remove" ] (ctx.actions.composed (Composer.Removed index))
                                                    ]
                                                ]
                                            )
                                        )
                                        ctx.composer.items
                                    )
                                ]
                           )
                        ++ [ button "tertiary" "Add context" [ id "mobile-add-context" ] (ctx.actions.wrap (Went (Picking chosen))) ]
                    )
               ]
        )
    , bar
        (ctx.waits
            ++ [ Html.div [ class "mobile-bar-row" ]
            [ button "primary"
                (case ( mode, target ) of
                    ( GoalMode, Aim.FreshGoal ) ->
                        "Start the goal"

                    ( GoalMode, Aim.FollowUp _ ) ->
                        "Send the follow-up"

                    ( AskMode, _ ) ->
                        "Ask"
                )
                (id "mobile-submit"
                    :: (if String.isEmpty (String.trim ctx.draft) then
                            [ attribute "disabled" "" ]

                        else
                            []
                       )
                )
                ctx.actions.submitted
            ]
               ]
        )
    ]


mention : Composer.Item -> List (Html msg)
mention suggestion =
    [ Html.span [ class "cds--type-body-compact-01 mobile-path" ] [ Html.text (Composer.label suggestion) ]
    , Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ] [ tag "outline" (Composer.kindOf suggestion) ]
    ]


picking : Context msg -> Aim -> List (Html msg)
picking ctx chosen =
    let
        query =
            Maybe.withDefault "" (Maybe.map .query (Composer.mentioning ctx.composer))

        found =
            Maybe.withDefault [] (Maybe.map (Composer.suggestions ctx.diagnoses) (Composer.mentioning ctx.composer))
    in
    [ top
        { back = Just ( "Back", ctx.actions.wrap (Went (Compose chosen)) )
        , label =
            case Aim.next chosen ctx.board.goals of
                Aim.FreshGoal ->
                    "Start a goal"

                Aim.FollowUp _ ->
                    "Follow up a goal"
        , title = "Add context"
        , description = "Search the project; tap what the agents should read first."
        , aside = []
        }
    , body
        [ Html.node "cds-search"
            [ id "mobile-context-search"
            , attribute "size" "lg"
            , attribute "label-text" "Find files, symbols, terminals and commits"
            , attribute "placeholder" "Find files, symbols, terminals, commits"
            , attribute "close-button-label-text" "Clear"
            , property "value" (Encode.string query)
            , Html.Events.on "cds-search-input" (Decode.map ctx.actions.sought (Decode.at [ "detail", "value" ] Decode.string))
            ]
            []
        , if List.isEmpty found then
            Html.p [ class "cds--type-helper-text-01 tone-muted" ] [ Html.text "Type a part of a file name, a symbol or a commit." ]

          else
            list "mobile-context-results" "Found"
                (List.map (\suggestion -> row (Composer.kindOf suggestion ++ ":" ++ Composer.label suggestion) (ctx.actions.picked suggestion) (mention suggestion)) found)
        , if List.isEmpty ctx.composer.items then
            Html.text ""

          else
            section "Picked"
                [ Html.ul [ class "cds--list--unordered", id "mobile-picked" ]
                    (List.map (\entry -> Html.li [ class "cds--list__item mobile-path" ] [ Html.text (Composer.label entry) ]) ctx.composer.items)
                ]
        ]
    , bar [ Html.div [ class "mobile-bar-row" ] [ button "primary" "Done" [ id "mobile-context-done" ] (ctx.actions.wrap (Went (Compose chosen))) ] ]
    ]


alerts : Context msg -> Html msg
alerts ctx =
    page
        [ top { back = Nothing, label = "", title = "Notifications", description = "What the agents did while you looked elsewhere.", aside = [] }
        , body
            [ button "ghost" "Notification settings" [ id "mobile-alert-settings" ] (ctx.actions.wrap (Went Settings))
            , if List.isEmpty ctx.notices then
                empty "noData" "Nothing happened yet" "Questions, consents, diffs, conflicts, finished agents and answers show up here." []

              else
                list "mobile-notices"
                    "Recent"
                    (List.map
                        (\notice ->
                            row (String.fromInt notice.seq)
                                (ctx.actions.opened notice)
                                [ Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ]
                                    (Html.span [ class "cds--type-heading-compact-01" ] [ Html.text (Notices.title notice) ]
                                        :: (if notice.seq > ctx.seen then
                                                [ tag "blue" "New" ]

                                            else
                                                []
                                           )
                                    )
                                , Html.span [ class "cds--type-body-compact-01" ] [ Html.text (Notices.body notice) ]
                                , Html.span [ class "cds--type-label-01 tone-muted" ] [ Html.text notice.time ]
                                ]
                        )
                        (List.take 40 ctx.notices)
                    )
            ]
        ]


settings : Context msg -> Html msg
settings ctx =
    let
        kinds =
            [ ( AboutQuestion, "An agent asks a question" )
            , ( AboutConsent, "A widget or an agent wants consent" )
            , ( AboutDiff, "A diff waits for review" )
            , ( AboutConflict, "A merge conflicts" )
            , ( AboutGoalEnd, "A goal ends" )
            , ( AboutFinish, "An agent finishes" )
            , ( AboutFailure, "An agent fails" )
            , ( AboutAnswer, "A question is answered" )
            ]

        note kind title subtitle =
            Html.node "cds-inline-notification"
                [ attribute "kind" kind, attribute "low-contrast" "", attribute "hide-close-button" "", attribute "subtitle" subtitle, id "mobile-push-note" ]
                [ Ui.Notification.title title ]

        pushing device =
            case device.pushing of
                Phone.Unsupported reason ->
                    [ note "info" "Notifications are not available here" reason ]

                Phone.Off ->
                    [ button "primary" "Turn on notifications" [ id "mobile-push-on" ] ctx.actions.pushOn ]

                Phone.Asking ->
                    [ Html.node "cds-inline-loading" [ attribute "status" "active" ] [ Html.text "Asking for permission" ] ]

                Phone.Blocked ->
                    [ note "warning" "Notifications are blocked" "Allow notifications for TeaIDE in this browser's or the system's settings, then come back." ]

                Phone.On kept ->
                    [ note "success" "Notifications are on" "This device hears about what you chose below, even when TeaIDE is closed."
                    , Maybe.withDefault (Html.text "") (Maybe.map (\said -> Html.p [ class "cds--type-helper-text-01 mobile-push-kept", id "mobile-push-kept" ] [ Html.text said ]) kept)
                    , Html.div [ class "mobile-bar-row" ]
                        [ button "tertiary" "Send a test notification" [ id "mobile-push-test" ] ctx.actions.pushTest
                        , button "ghost" "Turn off" [ id "mobile-push-off" ] ctx.actions.pushOff
                        ]
                    ]

        preference ( kind, text ) =
            let
                on =
                    not (List.member kind ctx.muted)
            in
            row ("kind:" ++ Notices.kindWord kind)
                (ctx.actions.prefer kind
                    (if on then
                        NotifyOff

                     else
                        NotifyOn
                    )
                )
                [ Html.div [ class "cds--stack-horizontal cds--stack-scale-3 mobile-switch", attribute "data-kind" (Notices.kindWord kind) ]
                    [ Html.span [ class "cds--type-body-compact-01" ] [ Html.text text ]
                    , if on then
                        tag "green" "On"

                      else
                        tag "gray" "Off"
                    ]
                ]
    in
    page
        [ top
            { back = Nothing
            , label = ""
            , title = "This device"
            , description =
                Maybe.withDefault "This browser opened TeaIDE with a link. To use a phone, pair it from Phones and tablets on your computer."
                    (Maybe.map (\device -> "Paired as " ++ device.name ++ ". It acts for you with a credential of its own.") ctx.device)
            , aside = []
            }
        , body
            (case ctx.device of
                Just device ->
                    [ section "Notifications" (pushing device)
                    , list "mobile-kinds" "Notify me when" (List.map preference kinds)
                    , section "Pairing"
                        [ Html.p [ class "cds--type-body-compact-01 tone-muted" ] [ Html.text "Unpairing deletes this device's credential; your computer can also revoke it." ]
                        , button "danger" "Unpair this device" [ id "mobile-unpair" ] ctx.actions.unpair
                        ]
                    ]

                Nothing ->
                    [ list "mobile-kinds" "Notify me when" (List.map preference kinds) ]
            )
        ]
