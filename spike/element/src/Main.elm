module Main exposing (main)

import Browser
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import Time


type Dialog
    = Shown
    | Hidden


type alias Model =
    { tick : Int, version : Int, accepted : List Int, dialog : Dialog, presses : Int }


type Msg
    = Ticked Time.Posix
    | Accepted Int
    | NextVersion
    | Pressed
    | DialogClosed


main : Program () Model Msg
main =
    Browser.element
        { init = \_ -> ( { tick = 0, version = 1, accepted = [], dialog = Hidden, presses = 0 }, Cmd.none )
        , update = \msg model -> ( update msg model, Cmd.none )
        , view = view
        , subscriptions = \_ -> Time.every 100 Ticked
        }


update : Msg -> Model -> Model
update msg model =
    case msg of
        Ticked _ ->
            { model | tick = model.tick + 1 }

        Accepted chunk ->
            { model | accepted = chunk :: model.accepted }

        NextVersion ->
            { model | version = model.version + 1 }

        Pressed ->
            { model | presses = model.presses + 1, dialog = Shown }

        DialogClosed ->
            { model | dialog = Hidden }


source : Int -> String
source version =
    List.range 1 60
        |> List.map
            (\line ->
                if modBy 17 line == 0 then
                    "let value_" ++ String.fromInt line ++ " = compute " ++ String.fromInt (line * version)

                else
                    "let value_" ++ String.fromInt line ++ " = " ++ String.fromInt line
            )
        |> String.join "\n"


doc : Int -> Encode.Value
doc version =
    Encode.object
        [ ( "before", Encode.string (source 1) )
        , ( "after", Encode.string (source (version + 1)) )
        ]


view : Model -> Html Msg
view model =
    Html.div [ class "page" ]
        [ Html.p [ id "tick" ] [ Html.text ("tick " ++ String.fromInt model.tick) ]
        , Html.p [ id "accepted" ]
            [ Html.text ("accepted: " ++ String.join "," (List.map String.fromInt (List.reverse model.accepted))) ]
        , Html.node "x-diff"
            [ property "doc" (doc model.version)
            , Html.Events.on "hunk-accept" (Decode.map Accepted (Decode.field "detail" Decode.int))
            ]
            []
        , Html.button [ id "next", Html.Events.onClick NextVersion ] [ Html.text "next version" ]
        , Html.node "wa-button"
            [ id "open", attribute "variant" "brand", Html.Events.onClick Pressed ]
            [ Html.text ("open dialog · " ++ String.fromInt model.presses) ]
        , Html.node "wa-dialog"
            [ attribute "label" "Agent question"
            , property "open" (Encode.bool (model.dialog == Shown))
            , Html.Events.on "wa-after-hide" (Decode.succeed DialogClosed)
            ]
            [ Html.p [] [ Html.text ("Tick inside the dialog: " ++ String.fromInt model.tick) ] ]
        ]
