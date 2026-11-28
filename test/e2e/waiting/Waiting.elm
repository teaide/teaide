port module Waiting exposing (main)

{-| The Diff canvas's Waiting for your review on its own, for waiting.mjs: a log folded into the shell's Board and the goals' branches ahead of the person's, drawn with Diffing.view; the badge is the count the Diff switch shows, the same expression Main hands the chrome. After every case it tells the page the badge, so the page compares it with the rows drawn.
-}

import Board
import Browser
import Changes
import Diffing
import Html exposing (Html)
import Html.Attributes exposing (attribute, id)
import Incoming
import Json.Decode as Decode
import Json.Encode as Encode
import Protocol


port cases : (Decode.Value -> msg) -> Sub msg


port badges : Encode.Value -> Cmd msg


{-| The case drawn: the board its log folds into and the goals' branches git_incoming listed.
-}
type alias Model =
    { board : Board.Board, incoming : Incoming.Incoming }


type Msg
    = Received Decode.Value
    | Touched


main : Program Decode.Value Model Msg
main =
    Browser.element
        { init = \_ -> ( { board = Board.empty, incoming = Incoming.empty }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> cases Received
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Received value ->
            let
                events =
                    Result.withDefault [] (Decode.decodeValue (Decode.field "events" (Decode.list Protocol.eventDecoder)) value)

                board =
                    List.foldl Board.apply Board.empty events

                incoming =
                    Incoming.listed (Result.withDefault Encode.null (Decode.decodeValue (Decode.field "incoming" Decode.value) value)) Incoming.empty

                items =
                    Diffing.items board incoming
            in
            ( { board = board, incoming = incoming }
            , badges (Encode.object [ ( "badge", Encode.int (List.length items) ), ( "keys", Encode.list (Encode.string << Diffing.keyOf) items ) ])
            )

        Touched ->
            ( model, Cmd.none )


view : Model -> Html Msg
view model =
    let
        items =
            Diffing.items model.board model.incoming
    in
    Html.div [ id "drawn" ]
        [ Diffing.view
            { section = \_ -> Touched
            , pick = \_ -> Touched
            , ruled = \_ -> Html.text ""
            , review = \key -> Html.div [ attribute "data-page" key ] []
            , bring = \bring -> Html.div [ attribute "data-page" ("bring:" ++ bring.branch) ] []
            , changes = \_ -> Html.text ""
            , board = model.board
            }
            Diffing.ReviewSection
            items
            (Diffing.picked Nothing items)
            Changes.empty
        ]
