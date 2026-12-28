module Ui.Helpers exposing (Fold(..), Shown, State(..), view)

{-| The helpers an agent started together (board G): who does what, and what each does this moment. The model's own mark is the sign of life; a finished one leaves its answer.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class)
import Html.Events exposing (onClick)
import Html.Keyed
import Steps
import Ui.Os


{-| Whether a helper's steps are in sight.
-}
type Fold
    = Folded
    | Open


{-| Where a helper is: at work, at work while it is being stopped, done with an answer whose first words stand in the row, ended by the person, or ended by what broke it.
-}
type State msg
    = Works { doing : String, stop : msg }
    | Stopping { doing : String }
    | Answered { lead : String, whole : Maybe (Html msg) }
    | Stopped
    | Broke String


{-| One helper: its key, its model's mark and name, how long it has worked, what it did, and what its row does.
-}
type alias Shown msg =
    { key : String
    , name : String
    , model : String
    , brand : String
    , seconds : Float
    , state : State msg
    , did : List { kind : Steps.Kind, said : String, trouble : Maybe String, took : String }
    , fold : Fold
    , onFold : Fold -> msg
    }


view : Shown msg -> List (Shown msg) -> Html msg
view first rest =
    let
        one shown =
            let
                ( expanded, next ) =
                    case shown.fold of
                        Folded ->
                            ( "false", Open )

                        Open ->
                            ( "true", Folded )

                ( standing, words ) =
                    case shown.state of
                        Works { doing } ->
                            ( "works", doing )

                        Stopping { doing } ->
                            ( "works", doing )

                        Answered { lead } ->
                            ( "over", lead )

                        Stopped ->
                            ( "over", "You stopped it." )

                        Broke why ->
                            ( "over", why )

                mark =
                    if List.member shown.brand [ "claude", "openai", "qwen", "anthropic", "deepseek", "gemini", "openrouter" ] then
                        Html.span [ class "hp-drawn", attribute "style" ("--mark: url(/icons/models/" ++ shown.brand ++ ".svg)") ] []

                    else
                        Ui.Os.glyph "bot"

                stopping =
                    case shown.state of
                        Works { stop } ->
                            [ Html.button [ class "hs-ghost hp-stop", attribute "type" "button", onClick stop ] [ Html.text "Stop this helper" ] ]

                        Stopping _ ->
                            [ Html.button [ class "hs-ghost hp-stop", attribute "type" "button", attribute "aria-disabled" "true" ] [ Html.text "Stopping…" ] ]

                        _ ->
                            []

                whole =
                    case shown.state of
                        Answered answer ->
                            Maybe.withDefault [] (Maybe.map (\body -> [ Html.div [ class "hp-answer" ] [ body ] ]) answer.whole)

                        _ ->
                            []

                step done =
                    let
                        { tone, glyph } =
                            Steps.mark done.kind
                    in
                    Html.li []
                        [ Html.span [ class "ch-act-icon", attribute "data-step" tone ] [ Ui.Os.glyph glyph ]
                        , Html.span []
                            (Html.text done.said
                                :: Maybe.withDefault [] (Maybe.map (\trouble -> [ Html.text " ", Html.span [ class "ch-act-bad" ] [ Html.text trouble ] ]) done.trouble)
                            )
                        , Html.time [] [ Html.text done.took ]
                        ]
            in
            Html.div [ class "hp-one", attribute "data-brand" shown.brand, attribute "data-standing" standing ]
                (Html.button [ class "hp-row", attribute "type" "button", attribute "aria-expanded" expanded, onClick (shown.onFold next) ]
                    [ Html.span [ class "hp-mark" ] [ mark ]
                    , Html.Keyed.node "span"
                        [ class "hp-text" ]
                        [ ( "name", Html.span [ class "hp-name" ] [ Html.text shown.name, Html.small [] [ Html.text shown.model ] ] )
                        , ( words, Html.span [ class "hp-doing" ] [ Html.text words ] )
                        ]
                    , Html.time [] [ Html.text (Steps.lasted shown.seconds) ]
                    , Html.span [ class "hp-turn" ] [ Ui.Os.glyph "chevron--right" ]
                    ]
                    :: (case shown.fold of
                            Folded ->
                                []

                            Open ->
                                [ Html.div [ class "hp-inside" ] (whole ++ [ Html.ul [ class "hp-trail" ] (List.map step shown.did) ] ++ stopping) ]
                       )
                )
    in
    Html.section [ class "hp", attribute "role" "group", attribute "aria-label" "Helpers" ]
        [ Html.Keyed.node "div" [ class "hp-all" ] (List.map (\shown -> ( shown.key, one shown )) (first :: rest)) ]
