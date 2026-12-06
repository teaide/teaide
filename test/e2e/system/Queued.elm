port module Queued exposing (main)

{-| The system layer's queue on its own, for system.mjs: a run of items arriving (from several feeds, so a key may come twice), answered and put aside, folded in order; after every step it tells the page what the queue holds, its front and count, and the same seen from the home screen, where an agent's question stays in its card.
-}

import Browser
import Html
import Json.Decode as Decode
import Json.Encode as Encode
import System


port runs : (Decode.Value -> msg) -> Sub msg


port told : Encode.Value -> Cmd msg


{-| An item as a feed sent it: its key and whether it is a question.
-}
type alias Item =
    { key : String, kind : Kind }


{-| What an item is: an agent's question or anything else the layer holds.
-}
type Kind
    = Question
    | Other


{-| A step of a run: an item came, an item was answered (it leaves every feed), or the person put it aside.
-}
type Step
    = Came Item
    | Answered String
    | Aside String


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
                    Decode.field "step" Decode.string
                        |> Decode.andThen
                            (\named ->
                                case named of
                                    "came" ->
                                        Decode.map2 (\key question -> Came { key = key, kind = question })
                                            (Decode.field "key" Decode.string)
                                            (Decode.field "question" Decode.bool
                                                |> Decode.map
                                                    (\question ->
                                                        if question then
                                                            Question

                                                        else
                                                            Other
                                                    )
                                            )

                                    "answered" ->
                                        Decode.map Answered (Decode.field "key" Decode.string)

                                    _ ->
                                        Decode.map Aside (Decode.field "key" Decode.string)
                            )

                said held =
                    let
                        ( front, more ) =
                            case System.front held of
                                System.Showing item behind ->
                                    ( Encode.string item.key, behind )

                                System.Calm ->
                                    ( Encode.null, 0 )
                    in
                    [ ( "front", front ), ( "more", Encode.int more ), ( "waiting", Encode.int (System.waiting held) ), ( "items", Encode.list (.key >> Encode.string) (System.items held) ) ]

                played =
                    List.foldl
                        (\each ( fed, aside, lines ) ->
                            let
                                ( nextFed, nextAside ) =
                                    case each of
                                        Came item ->
                                            ( fed ++ [ item ], aside )

                                        Answered key ->
                                            ( List.filter (\item -> item.key /= key) fed, aside )

                                        Aside key ->
                                            ( fed, key :: aside )

                                held =
                                    System.queue { key = .key, aside = nextAside } nextFed

                                home =
                                    System.keep
                                        (\item ->
                                            case item.kind of
                                                Question ->
                                                    Nothing

                                                Other ->
                                                    Just item
                                        )
                                        held
                            in
                            ( nextFed, nextAside, lines ++ [ Encode.object (said held ++ [ ( "home", Encode.object (said home) ) ]) ] )
                        )
                        ( [], [], [] )
                        (Result.withDefault [] (Decode.decodeValue (Decode.list step) value))
            in
            ( (), told (Encode.list identity ((\( _, _, lines ) -> lines) played)) )
