port module Main exposing (main)

import Browser
import Html exposing (Html)
import Html.Attributes exposing (id)
import Json.Decode as Decode


port inbound : (Decode.Value -> msg) -> Sub msg


port reconnect : Int -> Cmd msg


type Inbound
    = Event { seq : Int, kind : String }
    | Closed
    | Garbled


type alias Model =
    { last : Int, received : Int, gaps : Int, repeats : Int, reconnects : Int, garbled : Int }


main : Program () Model Inbound
main =
    Browser.element
        { init = \_ -> ( { last = 0, received = 0, gaps = 0, repeats = 0, reconnects = 0, garbled = 0 }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> inbound decode
        }


decode : Decode.Value -> Inbound
decode value =
    let
        event =
            Decode.map2 (\seq kind -> Event { seq = seq, kind = kind })
                (Decode.field "seq" Decode.int)
                (Decode.field "kind" Decode.string)

        message =
            Decode.field "tag" Decode.string
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "event" ->
                                Decode.field "event" event

                            "closed" ->
                                Decode.succeed Closed

                            _ ->
                                Decode.fail tag
                    )
    in
    Result.withDefault Garbled (Decode.decodeValue message value)


update : Inbound -> Model -> ( Model, Cmd Inbound )
update msg model =
    case msg of
        Event event ->
            if event.seq == model.last + 1 then
                ( { model | last = event.seq, received = model.received + 1 }, Cmd.none )

            else if event.seq <= model.last then
                ( { model | repeats = model.repeats + 1 }, Cmd.none )

            else
                ( { model | last = event.seq, received = model.received + 1, gaps = model.gaps + event.seq - model.last - 1 }, Cmd.none )

        Closed ->
            ( { model | reconnects = model.reconnects + 1 }, reconnect model.last )

        Garbled ->
            ( { model | garbled = model.garbled + 1 }, Cmd.none )


view : Model -> Html Inbound
view model =
    Html.dl []
        [ Html.dt [] [ Html.text "last" ]
        , Html.dd [ id "last" ] [ Html.text (String.fromInt model.last) ]
        , Html.dt [] [ Html.text "received" ]
        , Html.dd [ id "received" ] [ Html.text (String.fromInt model.received) ]
        , Html.dt [] [ Html.text "gaps" ]
        , Html.dd [ id "gaps" ] [ Html.text (String.fromInt model.gaps) ]
        , Html.dt [] [ Html.text "repeats" ]
        , Html.dd [ id "repeats" ] [ Html.text (String.fromInt model.repeats) ]
        , Html.dt [] [ Html.text "reconnects" ]
        , Html.dd [ id "reconnects" ] [ Html.text (String.fromInt model.reconnects) ]
        , Html.dt [] [ Html.text "garbled" ]
        , Html.dd [ id "garbled" ] [ Html.text (String.fromInt model.garbled) ]
        ]
