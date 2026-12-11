port module Walked exposing (main)

{-| The shell's Visits on its own, for visits.mjs: a run of arrivals and steps back and forward over numbered places, folded through Visits in order; after every step it tells the page where Back and Forward would go and where a step went.
-}

import Browser
import Html
import Json.Decode as Decode
import Json.Encode as Encode
import Visits exposing (Visits)


port runs : (Decode.Value -> msg) -> Sub msg


port told : Encode.Value -> Cmd msg


{-| A step of a run: the app arrived at a place from another (or from nowhere), or the person stepped back or forward from where they are.
-}
type Step
    = Arrived (Maybe Int) Int
    | Back Int
    | Forward Int


type Msg
    = Received Decode.Value


main : Program Decode.Value () Msg
main =
    Browser.element
        { init = \_ -> ( (), Cmd.none )
        , update = update
        , view = \_ -> Html.text ""
        , subscriptions = \_ -> runs Received
        }


update : Msg -> () -> ( (), Cmd Msg )
update msg () =
    case msg of
        Received value ->
            let
                step =
                    Decode.field "kind" Decode.string
                        |> Decode.andThen
                            (\kind ->
                                case kind of
                                    "arrive" ->
                                        Decode.map2 Arrived (Decode.field "left" (Decode.nullable Decode.int)) (Decode.field "came" Decode.int)

                                    "back" ->
                                        Decode.map Back (Decode.field "now" Decode.int)

                                    _ ->
                                        Decode.map Forward (Decode.field "now" Decode.int)
                            )

                maybe found =
                    Maybe.withDefault Encode.null (Maybe.map Encode.int found)

                played =
                    List.foldl
                        (\each ( visits, lines ) ->
                            let
                                ( next, went ) =
                                    case each of
                                        Arrived left came ->
                                            ( Visits.arrive identity { left = left, came = came } visits, Nothing )

                                        Back now ->
                                            Maybe.withDefault ( visits, Nothing ) (Maybe.map (\( place, stepped ) -> ( stepped, Just place )) (Visits.back now visits))

                                        Forward now ->
                                            Maybe.withDefault ( visits, Nothing ) (Maybe.map (\( place, stepped ) -> ( stepped, Just place )) (Visits.forward now visits))
                            in
                            ( next, lines ++ [ Encode.object [ ( "earlier", maybe (Visits.earlier next) ), ( "later", maybe (Visits.later next) ), ( "went", maybe went ) ] ] )
                        )
                        ( Visits.none, [] )
                        (Result.withDefault [] (Decode.decodeValue (Decode.list step) value))
            in
            ( (), told (Encode.list identity (Tuple.second played)) )
