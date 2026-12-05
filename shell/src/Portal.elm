module Portal exposing (Actions, Edits(..), File(..), Portal, skeleton, view)

import Html exposing (Html)
import Html.Attributes exposing (attribute, class)
import Html.Events
import Json.Decode
import Modal
import Skeleton
import Widget exposing (Access(..), Support(..), Widget(..))
import Ui.Notification


type File
    = Loading
    | Loaded { text : String, version : String }
    | Missing { reason : String, staged : Maybe String }
    | Staged String


type Edits
    = Clean
    | Dirty
    | Warned


type alias Portal =
    { path : String, file : File, access : Access, edits : Edits }


type alias Actions msg =
    { close : msg, edit : msg, save : String -> msg, send : msg, changed : msg, external : msg, staged : msg }


skeleton : msg -> String -> Html msg
skeleton close path =
    Modal.view { name = "portal-loading", label = "File", heading = path, size = Modal.Large, close = close }
        [ Html.div [ class "cds--stack-vertical cds--stack-scale-5", attribute "aria-busy" "true" ]
            [ Skeleton.line Skeleton.Half
            , Skeleton.lines 8
            ]
        ]
        []


view : Actions msg -> Portal -> Html msg
view actions portal =
    let
        mode color glyph label hint =
            Html.div [ class "cds--stack-horizontal cds--stack-scale-4" ]
                [ Html.div [ class ("cds--tag cds--tag--sm cds--tag--" ++ color) ]
                    [ Html.div [ class "cds--tag__custom-icon" ] [ Widget.icon glyph [] ]
                    , Html.span [ class "cds--tag__label" ] [ Html.text label ]
                    ]
                , Html.span [ class "cds--type-helper-text-01 tone-muted" ] [ Html.text hint ]
                ]

        editor text version access =
            Html.div [ class "portal-body" ]
                [ Widget.view
                    (Editor
                        { path = portal.path
                        , text = text
                        , version = version
                        , access = access
                        , onSave = actions.save
                        , onChange = actions.changed
                        }
                    )
                ]

        footerButton kind label msg =
            Html.node "cds-modal-footer-button" [ attribute "kind" kind, Html.Events.onClick msg ] [ Html.text label ]
    in
    Modal.view { name = "portal", label = "File", heading = portal.path, size = Modal.Large, close = actions.close }
        [ Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
            (case portal.file of
                Loading ->
                    [ Widget.view (Skeleton 8) ]

                Missing missing ->
                    [ Html.node "cds-inline-notification"
                        [ attribute "kind" "error"
                        , attribute "low-contrast" ""
                        , attribute "subtitle" missing.reason
                        , Html.Events.on "cds-notification-closed" (Json.Decode.succeed actions.close)
                        ]
                        [ Ui.Notification.title "The file did not open" ]
                    ]

                Staged text ->
                    [ Widget.view (Notification { kind = Info, title = "Not on disk yet", subtitle = "This is the text a pending diff would write." })
                    , editor text "staged" ReadOnly
                    ]

                Loaded file ->
                    [ case ( portal.access, portal.edits ) of
                        ( ReadOnly, _ ) ->
                            mode "gray" "view" "Read only" "E to edit · Esc to close"

                        ( Writable, Warned ) ->
                            Widget.view (Notification { kind = Warning, title = "Edits not sent", subtitle = "Esc again discards them; ⌘S sends them to the review queue." })

                        ( Writable, _ ) ->
                            mode "blue" "edit" "Editing" "⌘S sends the edit to the review queue · Esc to close"
                    , editor file.text file.version portal.access
                    ]
            )
        ]
        (case ( portal.file, portal.access ) of
            ( Missing missing, _ ) ->
                Maybe.withDefault [] (Maybe.map (\_ -> [ footerButton "primary" "Show the text from the diff" actions.staged ]) missing.staged)

            ( Staged _, _ ) ->
                []

            ( Loading, _ ) ->
                []

            ( Loaded _, ReadOnly ) ->
                [ footerButton "secondary" "Open in external editor" actions.external, footerButton "primary" "Edit" actions.edit ]

            ( Loaded _, Writable ) ->
                [ footerButton "secondary" "Open in external editor" actions.external, footerButton "primary" "Send for review" actions.send ]
        )
