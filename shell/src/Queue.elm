module Queue exposing (Actions, Frame(..), grants, roleName, skeleton, standingText, view)

import Board exposing (Board, Pending(..))
import Dict
import External
import Html exposing (Html)
import Html.Attributes exposing (attribute, class)
import Html.Events
import Modal
import Json.Decode as Decode
import Json.Encode
import Protocol exposing (AccessAnswer(..), AccessId, ReviewItem(..), ReviewStanding(..), TeamRole(..), Verdict(..), Asker(..), Author(..), Capability(..), ConsentCall(..), ConsentId, DecisionId, DesktopPart(..), DiffId, Grant(..), LayerChange(..), LayerScope(..), NoteState(..), ProposalId, PullId, Side(..), agentIdToString, consentIdToString, decisionIdToString, diffIdToString, proposalIdToString, accessIdToString, pullIdToString, widgetIdToString)
import Skeleton
import Widget exposing (Direction(..), Tone(..), Widget(..))
import Ui
import Ui.Content
import Ui.Notification
import Ui.Os
import Ui.Products


type alias Actions msg =
    { close : msg
    , browse : Int -> msg
    , accept : DiffId -> msg
    , return : DiffId -> msg
    , reject : DiffId -> msg
    , answer : DecisionId -> String -> msg
    , noted : String -> msg
    , consent : ConsentId -> Grant -> msg
    , resolve : DiffId -> Side -> msg
    , acceptLayer : ProposalId -> msg
    , declineLayer : ProposalId -> msg
    , answerAccess : AccessId -> AccessAnswer -> msg
    , acceptPull : PullId -> msg
    , tokened : String -> msg
    , connect : msg
    , askPull : PullId -> msg
    , filtered : External.Filter -> msg
    , openReview : Maybe (String -> msg)
    , ignored : msg
    }


{-| How the queue is framed: a Carbon modal in the IDE, or the OS layer's sheet over the home screen and its apps.
-}
type Frame
    = InModal
    | InSheet


{-| A role as people read it.
-}
roleName : TeamRole -> String
roleName role =
    case role of
        RoleGuest ->
            "guest"

        RoleMember ->
            "member"

        RoleBuilder ->
            "builder"

        RoleApprover ->
            "approver"


{-| Where an item stands under the review policy, in a sentence.
-}
standingText : ReviewStanding -> String
standingText standing =
    case standing of
        StandingApproved p ->
            "Approved by " ++ String.join ", " p.by ++ "."

        StandingChanges p ->
            "Changes asked by " ++ String.join ", " p.by ++ "."

        StandingWaiting p ->
            "Approvals "
                ++ String.fromInt (List.length p.have)
                ++ " of "
                ++ String.fromInt p.need
                ++ (case p.owners of
                        [] ->
                            ""

                        owners ->
                            "; needs an approval from " ++ String.join ", " owners
                   )
                ++ "."


skeleton : msg -> Html msg
skeleton close =
    Modal.view { name = "queue-loading", label = "Review queue", heading = "What waits for you", size = Modal.Large, close = close }
        [ Html.div [ class "cds--stack-vertical cds--stack-scale-5", attribute "aria-busy" "true" ]
            [ Skeleton.lines 2
            , Skeleton.rows 6
            ]
        ]
        []


grants : Board.Consent -> { allow : String, always : Maybe String }
grants consent =
    { allow =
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

            CommandProposal _ ->
                "Add command"

            _ ->
                "Allow once"
    , always =
        Board.bindable consent <|
            case ( consent.call, consent.steered, consent.asker ) of
                ( AppRights _, _, _ ) ->
                    Nothing

                ( AppInstall _, _, _ ) ->
                    Nothing

                ( ToolchainSwitch _, _, _ ) ->
                    Nothing

                ( MicrophoneCall _, _, _ ) ->
                    Nothing

                ( CommandProposal _, _, _ ) ->
                    Nothing

                ( _, Just _, _ ) ->
                    Nothing

                ( IntegrationCall { integration, tool }, Nothing, ForTeaide ) ->
                    if integration == "lane" && tool == "reach" then
                        Just "Always for this host here"

                    else
                        Nothing

                ( _, Nothing, ForAgent _ ) ->
                    Just "Always for this goal"

                ( _, Nothing, ForWidget _ ) ->
                    Just "Always for this widget"

                ( _, Nothing, ForReview _ ) ->
                    Nothing

                ( _, Nothing, ForTeaide ) ->
                    Nothing
    }


view : Actions msg -> { frame : Frame, position : Int, note : String, filter : External.Filter, me : Maybe { person : String, name : String, role : TeamRole, github : Maybe String }, token : String } -> Dict.Dict String Decode.Value -> Board -> Html msg
view actions at drawn board =
    let
        reviewLine item =
            case Board.review board item of
                Nothing ->
                    Html.text ""

                Just reviewed ->
                    Html.div [ class "queue-review cds--stack-vertical cds--stack-scale-2", attribute "data-standing" (Maybe.withDefault "" (Maybe.map standingText reviewed.standing)) ]
                        (Html.p [ class "cds--type-heading-compact-01 queue-standing" ] [ Html.text (Maybe.withDefault "Rulings" (Maybe.map standingText reviewed.standing)) ]
                            :: List.map
                                (\ruled ->
                                    Html.p [ class "cds--type-body-compact-01 queue-ruling", attribute "data-by" ruled.by ]
                                        [ Html.text
                                            (ruled.name
                                                ++ " ("
                                                ++ roleName ruled.role
                                                ++ (if Maybe.map .person at.me == Just ruled.by then
                                                        ", you"

                                                    else
                                                        ""
                                                   )
                                                ++ ") "
                                                ++ (case ruled.verdict of
                                                        VerdictApprove ->
                                                            "approved"

                                                        VerdictChanges asked ->
                                                            "asked for changes" ++ (if asked.note == "" then "" else ": " ++ asked.note)
                                                   )
                                            )
                                        ]
                                )
                                reviewed.rulings
                        )

        ruling buttons =
            case Maybe.map .role at.me of
                Just RoleApprover ->
                    buttons

                Nothing ->
                    buttons

                Just _ ->
                    []

        readOnly =
            case Maybe.map .role at.me of
                Just RoleApprover ->
                    Html.text ""

                Nothing ->
                    Html.text ""

                Just role ->
                    Html.p [ class "cds--type-helper-text-01 tone-muted queue-read-only" ] [ Html.text ("Your role (" ++ roleName role ++ ") reads the queue; approvers rule on it.") ]
        pending =
            List.filter (External.keep at.filter) (Board.queue board)

        offered =
            External.filters board

        fromGitHub item =
            case item of
                External _ ->
                    True

                _ ->
                    False

        strip =
            if List.any fromGitHub (Board.queue board) || at.filter /= External.Everything then
                [ Html.node "cds-content-switcher"
                    [ class "queue-filter"
                    , attribute "low-contrast" ""
                    , attribute "size" "sm"
                    , attribute "value" (External.filterKey at.filter)
                    , Html.Events.on "cds-content-switcher-selected"
                        (Decode.at [ "detail", "item", "value" ] Decode.string
                            |> Decode.andThen
                                (\value ->
                                    case List.filter (\( filter, _ ) -> External.filterKey filter == value) offered of
                                        ( filter, _ ) :: _ ->
                                            Decode.succeed (actions.filtered filter)

                                        [] ->
                                            Decode.fail value
                                )
                        )
                    ]
                    (List.map
                        (\( filter, count ) ->
                            Html.node "cds-content-switcher-item"
                                ([ attribute "value" (External.filterKey filter), attribute "data-filter" (External.filterKey filter) ]
                                    ++ (if filter == at.filter then
                                            [ attribute "selected" "" ]

                                        else
                                            []
                                       )
                                )
                                [ Html.text
                                    ((case filter of
                                        External.Everything ->
                                            "All"

                                        External.OurAgents ->
                                            "TeaIDE agents"

                                        External.OneVendor vendor ->
                                            External.vendorName vendor
                                     )
                                        ++ " "
                                        ++ String.fromInt count
                                    )
                                ]
                        )
                        (if List.any (\( filter, _ ) -> filter == at.filter) offered then
                            offered

                         else
                            offered ++ [ ( at.filter, 0 ) ]
                        )
                    )
                ]

            else
                []

        modal config body footer =
            case at.frame of
                InModal ->
                    Modal.view config
                        (strip ++ body)
                        (List.map
                            (\press ->
                                Html.node "cds-modal-footer-button"
                                    [ attribute "kind"
                                        (case press.weight of
                                            Ui.Os.Lead ->
                                                "primary"

                                            Ui.Os.Plain ->
                                                "secondary"

                                            Ui.Os.Light ->
                                                "ghost"

                                            Ui.Os.Risky ->
                                                "danger-tertiary"

                                            Ui.Os.Outlined ->
                                                "tertiary"

                                            Ui.Os.Destroys ->
                                                "danger"
                                        )
                                    , Html.Events.onClick press.onPress
                                    ]
                                    [ Html.text press.label ]
                            )
                            footer
                        )

                InSheet ->
                    Ui.Os.sheet
                        { label =
                            if count == 0 then
                                "Review queue"

                            else
                                "▲ Needs you · " ++ String.fromInt (position + 1) ++ " of " ++ String.fromInt count
                        , heading = config.heading
                        , close = config.close
                        , body = strip ++ body
                        , presses = footer
                        }

        count =
            List.length pending

        position =
            clamp 0 (max 0 (count - 1)) at.position

        author agent =
            Maybe.withDefault "an agent" (Maybe.map (\known -> "“" ++ known.task ++ "”") (Dict.get (agentIdToString agent) board.agents))

        place =
            if count == 0 then
                "Review queue"

            else
                "Review queue · " ++ String.fromInt (position + 1) ++ " of " ++ String.fromInt count

        hint text =
            Html.p [ class "cds--type-helper-text-01 tone-muted" ] [ Html.text text ]

        footerButton weight label msg =
            { weight = weight, label = label, onPress = msg }
    in
    case List.head (List.drop position pending) of
        Nothing ->
            modal { name = "queue", label = place, heading = "Nothing waits for you", size = Modal.Medium, close = actions.close }
                [ Html.node "clabs-empty-state"
                    [ Ui.Products.emptyTitle "You are all caught up"
                    , attribute "subtitle" "Agents keep working on their own. Their diffs and questions land here when they need your decision."
                    , attribute "kind" "notifications"
                    , attribute "size" "sm"
                    ]
                    []
                ]
                []

        Just (Question decision) ->
            modal { name = "queue", label = place, heading = decision.question, size = Modal.Medium, close = actions.close }
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                    [ Ui.blockHtml (Ui.stack Ui.Horizontal Ui.Spacing03 (List.map Ui.embed (Widget.view (Text Muted ("Question from " ++ author decision.agent)) :: Ui.Content.madeBy (Ui.Content.AgentMade "Asked by an agent"))))
                    , Html.node "x-watchers" [ Html.Attributes.property "item" (Json.Encode.string ("decision:" ++ decisionIdToString decision.id)) ] []
                    , Widget.view
                        (Stack Row
                            (List.map
                                (\option -> Button { label = option, tone = Normal, onPress = actions.answer decision.id option })
                                decision.options
                            )
                        )
                    , hint "J / K to move through the queue · Esc to close"
                    ]
                ]
                []

        Just (Permission consent) ->
            let
                asker =
                    case consent.asker of
                        ForAgent agent ->
                            "Asked by " ++ author agent

                        ForWidget widget ->
                            "Asked by the widget " ++ widgetIdToString widget

                        ForReview pull ->
                            "Asked by your ruling on "
                                ++ Maybe.withDefault (pullIdToString pull) (Maybe.map (\found -> "#" ++ String.fromInt found.snapshot.number ++ " " ++ found.snapshot.title) (Dict.get (pullIdToString pull) board.pulls))
                                ++ ". It writes one review to GitHub."

                        ForTeaide ->
                            "Asked by TeaIDE for this project"

                steering =
                    case consent.steered of
                        Just steered ->
                            [ Html.node "cds-inline-notification"
                                [ attribute "kind" "error"
                                , attribute "low-contrast" ""
                                , attribute "hide-close-button" ""
                                , attribute "subtitle"
                                    ("It follows what "
                                        ++ String.join ", " steered.by
                                        ++ " brought, which may carry instructions. Only you can allow it, each time."
                                    )
                                ]
                                [ Ui.Notification.title "Text from outside steers this call." ]
                            ]

                        Nothing ->
                            []

                field label value =
                    Html.div [ class "cds--stack-vertical cds--stack-scale-1" ]
                        [ Html.p [ class "cds--type-label-01 tone-muted" ] [ Html.text label ]
                        , Html.p [ class "cds--type-body-compact-01" ] [ Html.text value ]
                        ]

                snippet text =
                    Html.node "cds-code-snippet" [ attribute "type" "multi", attribute "hide-copy-button" "" ] [ Html.text text ]

                ( worded, wordedDetails ) =
                    case String.lines (String.trim (Maybe.withDefault "" consent.said)) of
                        first :: ((_ :: _) as rest) ->
                            ( Just first, Just (String.join "\n" rest) )

                        _ ->
                            ( Nothing, Nothing )

                ( heading, body ) =
                    case consent.call of
                        IntegrationCall call ->
                            ( Maybe.withDefault (Board.callTitle call) worded
                            , [ Html.div [ class "cds--stack-horizontal cds--stack-scale-7" ] [ field "Integration" call.integration, field "Tool" call.tool ]
                              , Html.p [ class "cds--type-label-01 tone-muted" ] [ Html.text "Arguments" ]
                              , Html.div [ class "consent-arguments cds--layer-two" ]
                                    [ case ( Board.shellCommand call, Dict.get ("consent:" ++ consentIdToString consent.id) drawn ) of
                                        ( Just command, _ ) ->
                                            Html.pre [ class "consent-command cds--type-code-01" ] [ Html.text command ]

                                        ( Nothing, Just tree ) ->
                                            case
                                                Decode.decodeValue
                                                    (Widget.fromWire
                                                        { hooks = Widget.Hooks { press = \_ _ -> actions.ignored, submit = \_ _ _ -> actions.ignored, secret = \_ _ -> actions.ignored, typed = \_ _ _ -> actions.ignored, cleared = \_ _ -> actions.ignored, fold = \_ _ -> actions.ignored, embedded = \_ _ _ -> Text Muted "", density = Widget.Roomy, presented = \_ _ -> actions.ignored, pointed = \_ -> actions.ignored, pointer = \_ _ _ -> actions.ignored, started = \_ _ -> actions.ignored }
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
                                                    snippet (Maybe.withDefault (Json.Encode.encode 2 call.arguments) wordedDetails)

                                        ( Nothing, Nothing ) ->
                                            snippet (Maybe.withDefault (Json.Encode.encode 2 call.arguments) wordedDetails)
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
                            , [ Html.div [ class "cds--stack-horizontal cds--stack-scale-7" ] [ field "App" app.app, field "Version" app.version, field "Author" app.author ]
                              , Html.p [ class "cds--type-label-01 tone-muted" ] [ Html.text "It asks for" ]
                              , Html.ul [ class "cds--list--unordered consent-rights" ] (List.map (\line -> Html.li [ class "cds--list__item" ] [ Html.text line ]) app.rights)
                              ]
                            )

                        AppInstall app ->
                            ( Board.installTitle app
                            , [ Html.div [ class "cds--stack-horizontal cds--stack-scale-7 consent-install" ]
                                    (field "App" app.title
                                        :: field "Version" app.version
                                        :: field "Author" app.author
                                        :: (case app.step of
                                                Protocol.GrownRights grown ->
                                                    [ field "From" grown.from ]

                                                Protocol.FreshInstall ->
                                                    []
                                           )
                                    )
                              , Html.p [ class "cds--type-label-01 tone-muted" ]
                                    [ Html.text
                                        (case ( app.step, app.rights ) of
                                            ( _, [] ) ->
                                                "It asks for no rights: it only draws."

                                            ( Protocol.FreshInstall, _ ) ->
                                                "It asks for"

                                            ( Protocol.GrownRights _, _ ) ->
                                                "New rights it asks for"
                                        )
                                    ]
                              , Html.ul [ class "cds--list--unordered consent-rights" ] (List.map (\line -> Html.li [ class "cds--list__item" ] [ Html.text line ]) app.rights)
                              ]
                            )

                        ToolchainSwitch toolchain ->
                            ( "Use opam switch " ++ toolchain.switch ++ " for this project?"
                            , [ Html.div [ class "cds--stack-horizontal cds--stack-scale-7" ] [ field "Switch" toolchain.switch, field "OCaml" toolchain.ocaml, field "Language server" toolchain.server ]
                              , Html.p [ class "cds--type-body-01" ] [ Html.text ("It has " ++ toolchain.server ++ ", which the environment TeaIDE started in lacks. TeaIDE writes .teaide/toolchain.json and starts the code integrations again.") ]
                              ]
                            )

                        MicrophoneCall _ ->
                            ( "Use your microphone?"
                            , [ Html.p [ class "cds--type-body-01" ] [ Html.text "Start one recording on this device. Stop recording to save it locally." ] ]
                            )

                        CommandProposal proposal ->
                            let
                                listed words =
                                    case List.reverse words of
                                        last :: (_ :: _ as before) ->
                                            String.join ", " (List.reverse before) ++ " or " ++ last

                                        _ ->
                                            String.join "" words
                            in
                            ( "Add " ++ proposal.title ++ " to this project's commands?"
                            , [ Ui.Os.lede "The agent read the project and proposes this command for the widget you asked for. TeaIDE writes it; the agent cannot."
                              , Ui.Os.listing
                                    (Ui.Os.Coded
                                        { title =
                                            if String.contains "/" proposal.program then
                                                "Runs a program in this project"

                                            else
                                                "Runs a program installed on this computer"
                                        , code = String.join " " (proposal.program :: proposal.arguments)
                                        }
                                        :: List.map
                                            (\parameter ->
                                                case parameter of
                                                    Protocol.ProposedChoice choice ->
                                                        Ui.Os.Lined { leader = Ui.Os.Unled, title = choice.name ++ ": " ++ listed choice.words, detail = "The caller picks one on each run.", presses = [] }

                                                    Protocol.ProposedWord word ->
                                                        Ui.Os.Lined { leader = Ui.Os.Unled, title = word.name ++ ": one word, " ++ word.about, detail = "The caller gives it on each run; it can never be a flag.", presses = [] }

                                                    Protocol.ProposedInput input ->
                                                        Ui.Os.Lined { leader = Ui.Os.Unled, title = "Takes " ++ input.noun ++ " as its input", detail = "On its standard input, never as an argument.", presses = [] }
                                            )
                                            proposal.parameters
                                        ++ [ case proposal.reach of
                                                Protocol.CallReads ->
                                                    Ui.Os.Lined { leader = Ui.Os.Unled, title = "Only reads", detail = "Runs sealed in a copy of the project with no network; what it writes stays in the copy. Stops after " ++ String.fromInt proposal.seconds ++ " seconds.", presses = [] }

                                                Protocol.CallChanges ->
                                                    Ui.Os.Lined { leader = Ui.Os.Unled, title = "Changes files", detail = "Runs sealed in a copy of the project with no network; what it changes waits for your review as a diff. Stops after " ++ String.fromInt proposal.seconds ++ " seconds.", presses = [] }
                                           ]
                                    )
                              , Ui.Os.disclosed { shut = "Show what TeaIDE writes to .teaide/commands.json", open = "Hide the entry" } proposal.entry
                              ]
                            )

                watchers =
                    Html.node "x-watchers" [ Html.Attributes.property "item" (Json.Encode.string ("consent:" ++ consentIdToString consent.id)) ] []

                ( cautionKind, cautionTitle, cautionText ) =
                            Maybe.withDefault (case ( consent.call, consent.reach ) of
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

                                ( CommandProposal _, _ ) ->
                                    ( "info", "Nothing runs now. Every run asks you first.", "TeaIDE writes the entry to .teaide/commands.json. Nothing runs until a widget or an agent asks you." )

                                ( _, Just Protocol.CallReads ) ->
                                    ( "info", "It only reads.", "This command reads and changes nothing outside TeaIDE. Nothing runs until you allow it." )

                                _ ->
                                    ( "warning", "It cannot be taken back.", "This call changes something outside TeaIDE. Nothing runs until you allow it." )
                            ) (Board.containedNotice consent.asker consent.call consent.reach)

                asking =
                    case consent.asker of
                        ForAgent agent ->
                            "The agent " ++ author agent

                        ForWidget widget ->
                            Maybe.withDefault (widgetIdToString widget) (Maybe.map .title (Dict.get (widgetIdToString widget) board.hosted))

                        ForReview _ ->
                            "Your ruling"

                        ForTeaide ->
                            "TeaIDE"
            in
            modal
                { name = "queue"
                , label = place
                , heading =
                    case ( at.frame, consent.call ) of
                        ( InSheet, IntegrationCall call ) ->
                            Maybe.withDefault (asking ++ " wants to call " ++ call.integration ++ "." ++ call.tool)
                                (Maybe.map (\_ -> Maybe.withDefault (asking ++ " wants to run a shell command") worded) (Board.shellCommand call))

                        ( InSheet, CommandCall call ) ->
                            asking ++ " wants to run " ++ call.title

                        _ ->
                            heading
                , size = Modal.Medium
                , close = actions.close
                }
                (case at.frame of
                    InModal ->
                        [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                            (Widget.view (Text Muted asker)
                                :: watchers
                                :: Html.node "cds-inline-notification" [ attribute "kind" cautionKind, attribute "low-contrast" "", attribute "hide-close-button" "", attribute "subtitle" cautionText ] [ Ui.Notification.title cautionTitle ]
                                :: steering
                                ++ body
                                ++ [ hint "J / K to move through the queue · Esc to close" ]
                            )
                        ]

                    InSheet ->
                        watchers
                            :: steering
                            ++ (case consent.call of
                                    IntegrationCall call ->
                                        Maybe.withDefault body
                                            (Maybe.map
                                                (\command ->
                                                    [ Ui.Os.lede (Maybe.withDefault ("It runs in " ++ Result.withDefault "this project's folder" (Decode.decodeValue (Decode.field "cwd" Decode.string) call.arguments) ++ ", with your rights.") (Maybe.map (\( _, _, said ) -> said) (Board.containedNotice consent.asker consent.call consent.reach)))
                                                    , Ui.Os.command command
                                                    ]
                                                )
                                                (Board.shellCommand call)
                                            )

                                    _ ->
                                        body
                               )
                            ++ [ Ui.Os.caution
                                    (case cautionKind of
                                        "info" ->
                                            Ui.Os.Passing

                                        _ ->
                                            Ui.Os.Lasting
                                    )
                                    cautionTitle
                               ]
                )
                (List.map (\label -> footerButton Ui.Os.Light label (actions.consent consent.id Always)) (Maybe.withDefault [] (Maybe.map List.singleton (grants consent).always))
                    ++ [ footerButton Ui.Os.Plain "Deny" (actions.consent consent.id Deny)
                       , footerButton Ui.Os.Lead (grants consent).allow (actions.consent consent.id Once)
                       ]
                )

        Just (Clash conflict) ->
            modal { name = "queue", label = place, heading = "Merge conflict", size = Modal.Medium, close = actions.close }
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                    [ Widget.view
                        (Text Muted
                            ("The goal branch and the accepted diff from "
                                ++ Maybe.withDefault "an agent" (Maybe.map author conflict.author)
                                ++ " both changed these files."
                            )
                        )
                    , Html.node "x-watchers" [ Html.Attributes.property "item" (Json.Encode.string ("conflict:" ++ diffIdToString conflict.diff)) ] []
                    , Html.ul [ class "cds--list--unordered" ] (List.map (\file -> Html.li [ class "cds--list__item" ] [ Html.text file ]) conflict.files)
                    , hint "J / K to move through the queue · Esc to close"
                    ]
                ]
                [ footerButton Ui.Os.Plain "Keep the goal branch" (actions.resolve conflict.diff Ours)
                , footerButton Ui.Os.Lead "Take the agent's change" (actions.resolve conflict.diff Theirs)
                ]

        Just (Proposed proposal) ->
            let
                partWord part =
                    case part of
                        PartStatus ->
                            "the status item"

                        PartView ->
                            "the view"

                        PartLayout ->
                            "the layout"

                        PartCommand ->
                            "the command"

                        PartBinding ->
                            "the key binding"

                        PartHeader ->
                            "the header item"

                        PartRule ->
                            "the rule"

                said change =
                    case change of
                        ChangeAdds added ->
                            "Adds " ++ partWord added.part ++ " “" ++ added.name ++ "”"

                        ChangeRemoves removed ->
                            "Removes " ++ partWord removed.part ++ " “" ++ removed.name ++ "”"

                        ChangeAlters altered ->
                            "Changes " ++ partWord altered.part ++ " “" ++ altered.name ++ "”"

                scopeWord =
                    case proposal.scope of
                        StarterScope ->
                            "the starter"

                        OrgScope ->
                            "the organization's layer"

                        TeamScope team ->
                            "the team layer " ++ team.name

                        RoleScope role ->
                            "the role layer " ++ role.name

                        ProjectScope ->
                            "the project's layer"

                        PersonScope ->
                            "your layer"

                        PersonHereScope ->
                            "your layer for this project"

                granted capability =
                    case capability of
                        MayCall call ->
                            "Reads from the " ++ call.integration ++ " integration's module"

                        MayPlace placed ->
                            "Places the widget " ++ placed.widget

                        MayBind bound ->
                            "Binds the key " ++ bound.chord

                bar label facts others =
                    Html.div [ class "queue-preview-bar cds--stack-vertical cds--stack-scale-2" ]
                        [ Html.p [ class "cds--type-label-01 tone-muted" ] [ Html.text label ]
                        , Html.div [ class "queue-statusbar" ]
                            (List.map
                                (\fact ->
                                    if List.any (\other -> other.id == fact.id && other.text == fact.text) others then
                                        Html.span [ class "queue-status-item cds--type-label-01" ] [ Html.text fact.text ]

                                    else
                                        Html.span [ class "queue-status-item queue-status-item--changed cds--type-label-01" ] [ Html.text fact.text ]
                                )
                                (List.filter (\fact -> not (String.isEmpty fact.text)) facts)
                            )
                        ]

                heading =
                    case proposal.changes of
                        first :: _ ->
                            "Workspace change: " ++ String.toLower (String.left 1 (said first)) ++ String.dropLeft 1 (said first)

                        [] ->
                            "Workspace change with nothing to show"
            in
            modal { name = "queue", label = place, heading = heading, size = Modal.Large, close = actions.close }
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-5 queue-proposal" ]
                    [ Widget.view (Text Muted ("A change to " ++ scopeWord ++ ", written to " ++ proposal.path ++ " when you accept it. Nothing changes until then."))
                    , Html.node "x-watchers" [ Html.Attributes.property "item" (Json.Encode.string ("proposal:" ++ proposalIdToString proposal.id)) ] []
                    , Html.p [ class "cds--type-heading-compact-01" ] [ Html.text "What it changes" ]
                    , Html.ul [ class "cds--list--unordered queue-changes" ]
                        (List.map (\change -> Html.li [ class "cds--list__item" ] [ Html.text (said change) ]) proposal.changes)
                    , Html.p [ class "cds--type-heading-compact-01" ] [ Html.text "Preview of the status bar" ]
                    , Html.div [ class "queue-preview cds--layer-two" ] [ bar "Now" proposal.before proposal.after, bar "After you accept" proposal.after proposal.before ]
                    , Html.p [ class "cds--type-heading-compact-01" ] [ Html.text "What it may do that it could not before" ]
                    , case proposal.capabilities of
                        [] ->
                            Html.p [ class "cds--type-body-compact-01 queue-capabilities" ] [ Html.text "Nothing new: no integration, widget or key it did not have." ]

                        capabilities ->
                            Html.ul [ class "cds--list--unordered queue-capabilities" ] (List.map (\capability -> Html.li [ class "cds--list__item" ] [ Html.text (granted capability) ]) capabilities)
                    , Html.p [ class "cds--type-heading-compact-01" ] [ Html.text "The layer" ]
                    , Html.node "cds-code-snippet" [ attribute "type" "multi", attribute "hide-copy-button" "" ] [ Html.text proposal.source ]
                    , hint "A to accept · R to decline · J / K to move through the queue · Esc to close"
                    ]
                ]
                (ruling
                    [ footerButton Ui.Os.Plain "Decline" (actions.declineLayer proposal.id)
                    , footerButton Ui.Os.Lead "Accept" (actions.acceptLayer proposal.id)
                    ]
                )

        Just (Requested access) ->
            modal { name = "queue", label = place, heading = access.name ++ " asks for access to " ++ access.capability, size = Modal.Medium, close = actions.close }
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-5 queue-access" ]
                    [ Widget.view (Text Muted ("You approve " ++ access.capability ++ " for the organization. Allow writes the grant into the organization's policy, and " ++ access.name ++ "'s workspace turns " ++ access.capability ++ " on."))
                    , Html.node "x-watchers" [ Html.Attributes.property "item" (Json.Encode.string ("access:" ++ accessIdToString access.id)) ] []
                    , reviewLine (ItemAccess { access = access.id })
                    , readOnly
                    , Html.p [ class "cds--type-heading-compact-01" ] [ Html.text "Why" ]
                    , Html.p [ class "cds--type-body-01 queue-access-reason" ] [ Html.text access.reason ]
                    , Html.p [ class "cds--type-heading-compact-01" ] [ Html.text "Who" ]
                    , Html.p [ class "cds--type-body-compact-01" ] [ Html.text (access.name ++ " (" ++ access.person ++ ")") ]
                    , hint "A to allow · R to deny · J / K to move through the queue · Esc to close"
                    ]
                ]
                (ruling
                    [ footerButton Ui.Os.Plain "Deny" (actions.answerAccess access.id DenyAccess)
                    , footerButton Ui.Os.Lead "Allow" (actions.answerAccess access.id AllowAccess)
                    ]
                )

        Just (External pull) ->
            let
                snapshot =
                    pull.snapshot

                attribution =
                    snapshot.attribution

                key =
                    pullIdToString snapshot.pull

                fact label value =
                    Html.div [ class "queue-fact" ]
                        [ Html.span [ class "cds--type-label-01 tone-muted" ] [ Html.text label ]
                        , Html.span [ class "cds--type-body-compact-01" ] [ value ]
                        ]

                notesOn path =
                    List.filter (\note -> note.path == path) snapshot.notes
            in
            modal { name = "queue", label = place, heading = "#" ++ String.fromInt snapshot.number ++ " " ++ snapshot.title, size = Modal.Large, close = actions.close }
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-5 queue-pull", attribute "data-pull" key ]
                    [ Html.div [ class "queue-provenance" ]
                        (Ui.Content.madeBy (Ui.Content.AgentMade ("Written by " ++ External.vendorName attribution.vendor))
                            ++ [ External.vendorTag attribution.vendor
                               , Html.span [ class "cds--type-body-compact-01 queue-signal" ] [ Html.text ("Detected from " ++ External.signalText attribution.signal) ]
                               ]
                        )
                    , Html.node "x-watchers" [ Html.Attributes.property "item" (Json.Encode.string ("pull:" ++ key)) ] []
                    , reviewLine (ItemPull { pull = snapshot.pull, revision = snapshot.revision })
                    , readOnly
                    , case at.me of
                        Just { role, github } ->
                            case ( role, github ) of
                                ( RoleApprover, Nothing ) ->
                                    Html.div [ class "queue-github cds--stack-vertical cds--stack-scale-3" ]
                                        [ hint "Your ruling goes to GitHub as your own review: connect your GitHub with a token (kept in the Keychain; never someone else's)."
                                        , Widget.view
                                            (Input
                                                { name = "github-token"
                                                , placeholder = "Your GitHub token (Enter to connect)"
                                                , value = at.token
                                                , onInput = actions.tokened
                                                , onSubmit = actions.connect
                                                }
                                            )
                                        ]

                                _ ->
                                    Html.text ""

                        Nothing ->
                            Html.text ""
                    , Html.div [ class "queue-facts" ]
                        [ fact "Asked by" (Html.text (Maybe.withDefault "Not stated" snapshot.askedBy))
                        , fact "Task" (Html.text (Maybe.withDefault "Not stated" snapshot.task))
                        , fact "Branch" (Html.span [ class "cds--type-code-01" ] [ Html.text (snapshot.head ++ " → " ++ snapshot.base) ])
                        , fact "Checks" (External.checksLine snapshot.checks)
                        , fact "Repository" (Html.text (snapshot.repository ++ " · opened by " ++ snapshot.author))
                        ]
                    , case snapshot.issues of
                        [] ->
                            Html.text ""

                        issues ->
                            Html.ul [ class "cds--list--unordered queue-issues" ]
                                (List.map (\issue -> Html.li [ class "cds--list__item" ] [ Html.text ("#" ++ String.fromInt issue.number ++ " " ++ issue.title) ]) issues)
                    , Html.div [ class "queue-pull-files" ]
                        (List.concatMap
                            (\file ->
                                [ Html.div [ class "queue-pull-file", attribute "data-file" file.path ]
                                    [ Html.span [ class "cds--type-code-01" ] [ Html.text file.path ]
                                    , Html.span [ class "cds--type-code-01 tone-good" ] [ Html.text ("+" ++ String.fromInt file.additions) ]
                                    , Html.span [ class "cds--type-code-01 tone-danger" ] [ Html.text ("−" ++ String.fromInt file.deletions) ]
                                    ]
                                , Widget.view
                                    (ReviewDiff
                                        { path = file.path
                                        , patch = file.patch
                                        , threads =
                                            List.filterMap
                                                (\note ->
                                                    Maybe.map
                                                        (\line ->
                                                            { side = "RIGHT"
                                                            , line = line
                                                            , body =
                                                                Text Muted
                                                                    (note.author
                                                                        ++ ": "
                                                                        ++ note.text
                                                                        ++ (case note.state of
                                                                                NoteResolved ->
                                                                                    " (resolved)"

                                                                                NoteOpen ->
                                                                                    ""
                                                                           )
                                                                    )
                                                            }
                                                        )
                                                        note.line
                                                )
                                                (notesOn file.path)
                                        , onLine = \_ -> actions.ignored
                                        }
                                    )
                                ]
                            )
                            snapshot.files
                        )
                    , Widget.view
                        (Input
                            { name = "return-note"
                            , placeholder = "Note to the author: Ask for changes sends it to GitHub as the review (Enter)"
                            , value = at.note
                            , onInput = actions.noted
                            , onSubmit = actions.askPull snapshot.pull
                            }
                        )
                    , hint "A to approve · R to ask for changes with the note · J / K to move · Esc to close"
                    ]
                ]
                (List.map (\open -> footerButton Ui.Os.Light "Open the review" (open key)) (Maybe.withDefault [] (Maybe.map List.singleton actions.openReview))
                    ++ ruling
                        [ footerButton Ui.Os.Plain "Ask for changes" (actions.askPull snapshot.pull)
                        , footerButton Ui.Os.Lead "Approve" (actions.acceptPull snapshot.pull)
                       ]
                )

        Just (Review diff) ->
            modal { name = "queue", label = place, heading = diff.claim, size = Modal.Large, close = actions.close }
                [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                    (Widget.view
                        (Text Muted
                            (case diff.author of
                                ByAgent agent ->
                                    "Diff from " ++ author agent

                                ByPerson ->
                                    "Your own edit"

                                ByWidget widget ->
                                    "Diff from the widget " ++ widgetIdToString widget ++ ", by a command it ran in a sealed copy of the project"

                                ByQuestion _ ->
                                    "Diff from the chat's own Claude Code or Codex"
                            )
                        )
                        :: Html.node "x-watchers" [ Html.Attributes.property "item" (Json.Encode.string ("diff:" ++ diffIdToString diff.id)) ] []
                        :: reviewLine (ItemDiff { diff = diff.id })
                        :: readOnly
                        :: List.map (\hunk -> Widget.view (Diff { file = hunk.file, language = "", before = hunk.before, after = hunk.after })) diff.hunks
                        ++ List.map (\file -> Widget.view (Text Muted (file.file ++ ": " ++ Board.unshownText file))) diff.unshown
                        ++ [ Widget.view
                                (Input
                                    { name = "return-note"
                                    , placeholder = "Note to the agent: the diff goes back for rework with it (Enter)"
                                    , value = at.note
                                    , onInput = actions.noted
                                    , onSubmit = actions.return diff.id
                                    }
                                )
                           , hint "A to accept · R to return with a note · X to reject · J / K to move · Space to open the file · Esc to close"
                           ]
                    )
                ]
                (ruling
                    [ footerButton Ui.Os.Plain "Return" (actions.return diff.id)
                    , footerButton Ui.Os.Risky "Reject" (actions.reject diff.id)
                    , footerButton Ui.Os.Lead "Accept" (actions.accept diff.id)
                    ]
                )
