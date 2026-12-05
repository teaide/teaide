module Ui.Products exposing
    ( EmptyKind(..)
    , EmptySize(..)
    , Openness(..)
    , PanelSize(..)
    , Picture(..)
    , Placement(..)
    , Width(..)
    , emptyState
    , emptyTitle
    , pageHeader
    , sidePanel
    , tearsheet
    )

{-| Carbon for IBM Products patterns shipped in Carbon's web components: page header, side panel, tearsheet, empty state (C-X).
-}

import Html
import Html.Attributes exposing (attribute)
import Html.Events
import Json.Decode
import Json.Encode
import Ui


{-| What an empty state says: nothing yet, nothing found, a failure, no notifications, no tags, or no access.
-}
type EmptyKind
    = NoData
    | NotFound
    | Failed
    | Notifications
    | NoTags
    | Unauthorized


{-| Whether an empty state draws its kind's illustration, or only its words and actions (a dense pane).
-}
type Picture
    = Illustrated
    | WordsOnly


{-| The empty state's small form (in a panel or a card) and its large form (a page).
-}
type EmptySize
    = SmallEmpty
    | LargeEmpty


{-| Whether a side panel or a tearsheet shows.
-}
type Openness
    = Open
    | Closed


{-| The side panel's widths, extra small to extra extra large.
-}
type PanelSize
    = ExtraSmall
    | Small
    | Medium
    | Large
    | ExtraLarge
    | ExtraExtraLarge


{-| Which edge a side panel slides from.
-}
type Placement
    = FromRight
    | FromLeft


{-| The tearsheet's wide and narrow forms.
-}
type Width
    = Wide
    | Narrow


emptyTitle : String -> Html.Attribute msg
emptyTitle words =
    Html.Attributes.property "title" (Json.Encode.string words)


emptyState : EmptyKind -> EmptySize -> Picture -> { title : String, subtitle : String, actions : List (Ui.Block msg), links : List (Ui.Block msg) } -> Ui.Block msg
emptyState kind size picture empty =
    Ui.embed
        (Html.node "clabs-empty-state"
            [ Html.Attributes.property "title" (Json.Encode.string empty.title)
            , attribute "subtitle" empty.subtitle
            , attribute "kind"
                (case kind of
                    NoData ->
                        "noData"

                    NotFound ->
                        "notFound"

                    Failed ->
                        "error"

                    Notifications ->
                        "notifications"

                    NoTags ->
                        "noTags"

                    Unauthorized ->
                        "unauthorized"
                )
            , attribute "size"
                (case size of
                    SmallEmpty ->
                        "sm"

                    LargeEmpty ->
                        "lg"
                )
            ]
            ((case picture of
                Illustrated ->
                    []

                WordsOnly ->
                    [ Html.node "span" [ attribute "slot" "illustration" ] [] ]
             )
                ++ List.map (\action -> Html.node "span" [ attribute "slot" "action" ] [ Ui.blockHtml action ]) empty.actions
                ++ List.map (\link -> Html.node "span" [ attribute "slot" "link" ] [ Ui.blockHtml link ]) empty.links
            )
        )


pageHeader : { title : String, description : String, tags : List (Ui.Block msg), actions : List (Ui.Block msg) } -> Ui.Block msg
pageHeader header =
    Ui.embed
        (Html.node "cds-page-header"
            [ attribute "full-width-grid" "" ]
            [ Html.node "cds-page-header-content"
                [ Html.Attributes.property "title" (Json.Encode.string header.title), attribute "title-level" "h1" ]
                (List.map (\action -> Html.node "span" [ attribute "slot" "page-actions" ] [ Ui.blockHtml action ]) header.actions
                    ++ (if String.isEmpty header.description then
                            []

                        else
                            [ Html.node "cds-page-header-content-text" [] [ Html.text header.description ] ]
                       )
                    ++ (if List.isEmpty header.tags then
                            []

                        else
                            [ Ui.blockHtml (Ui.stack Ui.Horizontal Ui.Spacing03 header.tags) ]
                       )
                )
            ]
        )


sidePanel : PanelSize -> Placement -> Openness -> { title : String, label : String, body : List (Ui.Block msg), onClose : msg } -> Ui.Block msg
sidePanel size placement openness panel =
    Ui.embed
        (Html.node "cds-side-panel"
            ([ Html.Attributes.property "title" (Json.Encode.string panel.title)
             , attribute "label-text" panel.label
             , attribute "size"
                (case size of
                    ExtraSmall ->
                        "xs"

                    Small ->
                        "sm"

                    Medium ->
                        "md"

                    Large ->
                        "lg"

                    ExtraLarge ->
                        "xl"

                    ExtraExtraLarge ->
                        "2xl"
                )
             , attribute "placement"
                (case placement of
                    FromRight ->
                        "right"

                    FromLeft ->
                        "left"
                )
             , Html.Events.on "cds-side-panel-closed" (Json.Decode.succeed panel.onClose)
             ]
                ++ shown openness
            )
            (List.map Ui.blockHtml panel.body)
        )


tearsheet : Width -> Openness -> { label : String, title : String, description : String, body : List (Ui.Block msg), actions : List (Ui.Block msg), onClose : msg } -> Ui.Block msg
tearsheet width openness sheet =
    Ui.embed
        (Html.node "cds-tearsheet"
            ([ attribute "variant"
                (case width of
                    Wide ->
                        "wide"

                    Narrow ->
                        "narrow"
                )
             , attribute "aria-label" sheet.title
             , Html.Events.on "cds-tearsheet-closed" (Json.Decode.succeed sheet.onClose)
             ]
                ++ shown openness
            )
            [ Html.node "cds-tearsheet-header"
                [ attribute "slot" "header" ]
                [ Html.node "cds-tearsheet-header-content"
                    [ attribute "slot" "header-content", Html.Attributes.property "title" (Json.Encode.string sheet.title) ]
                    [ Html.node "span" [ attribute "slot" "label" ] [ Html.text sheet.label ]
                    , Html.node "span" [ attribute "slot" "description" ] [ Html.text sheet.description ]
                    ]
                ]
            , Html.node "cds-tearsheet-body" [ attribute "slot" "body" ] (List.map Ui.blockHtml sheet.body)
            , Html.node "cds-tearsheet-footer" [ attribute "slot" "footer" ] (List.map Ui.blockHtml sheet.actions)
            ]
        )


shown : Openness -> List (Html.Attribute msg)
shown openness =
    case openness of
        Open ->
            [ attribute "open" "" ]

        Closed ->
            []
