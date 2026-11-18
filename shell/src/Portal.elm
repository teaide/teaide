module Portal exposing (Actions, Edits(..), File(..), Portal, view)

import Html exposing (Html)
import Html.Attributes
import Html.Events
import Json.Decode
import Modal
import Widget exposing (Access(..), Direction(..), State(..), Tone(..), Widget(..))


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
    { close : msg, edit : msg, save : String -> msg, changed : msg, external : msg, staged : msg }


view : Actions msg -> Portal -> Html msg
view actions portal =
    let
        state =
            case ( portal.access, portal.edits ) of
                ( ReadOnly, _ ) ->
                    Status Queued "чтение · E — править"

                ( Writable, Clean ) ->
                    Status Running "правка · ⌘S — отправить в очередь"

                ( Writable, Dirty ) ->
                    Status Running "есть правки · ⌘S — отправить в очередь"

                ( Writable, Warned ) ->
                    Status NeedsYou "правки не отправлены · закрой ещё раз, чтобы выбросить"

        body =
            case portal.file of
                Loading ->
                    Text Muted "Открываю…"

                Loaded file ->
                    Editor
                        { path = portal.path
                        , text = file.text
                        , version = file.version
                        , access = portal.access
                        , onSave = actions.save
                        , onChange = actions.changed
                        }

                Missing _ ->
                    Text Muted ""

                Staged text ->
                    Editor
                        { path = portal.path
                        , text = text
                        , version = "staged"
                        , access = ReadOnly
                        , onSave = actions.save
                        , onChange = actions.changed
                        }

        footerButton kind label msg =
            Html.node "cds-modal-footer-button" [ Html.Attributes.attribute "kind" kind, Html.Events.onClick msg ] [ Html.text label ]
    in
    Modal.view { name = "portal", label = "Портал файла", heading = portal.path, size = Modal.Large, close = actions.close }
        (case portal.file of
            Missing missing ->
                [ Html.node "cds-inline-notification"
                    [ Html.Attributes.attribute "kind" "error"
                    , Html.Attributes.attribute "title" "Файл не открылся"
                    , Html.Attributes.attribute "subtitle" missing.reason
                    , Html.Events.on "cds-notification-closed" (Json.Decode.succeed actions.close)
                    ]
                    []
                ]

            Staged _ ->
                [ Widget.view (Status Queued "текст из дифф-а, файла ещё нет"), Html.div [ Html.Attributes.class "portal-body" ] [ Widget.view body ] ]

            _ ->
                [ Widget.view state, Html.div [ Html.Attributes.class "portal-body" ] [ Widget.view body ] ]
        )
        (case ( portal.file, portal.access ) of
            ( Missing missing, _ ) ->
                Maybe.withDefault [] (Maybe.map (\_ -> [ footerButton "primary" "Показать из дифф-а" actions.staged ]) missing.staged)

            ( Staged _, _ ) ->
                []

            ( _, ReadOnly ) ->
                [ footerButton "secondary" "Внешний редактор" actions.external, footerButton "primary" "Править · E" actions.edit ]

            ( _, Writable ) ->
                [ footerButton "secondary" "Внешний редактор" actions.external ]
        )
