module Todos exposing (main)

import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Teaide
import Widget
import Workspace


{-| A marker left in the code.
-}
type alias Marker =
    { path : String, line : Int, column : Int, word : String, text : String }


{-| How far the scan of the project has come.
-}
type Scan
    = Scanning (List Marker)
    | Scanned (List Marker)
    | Failed String


{-| Which markers the list shows.
-}
type Filter
    = Every
    | Only String


type Model
    = Model { scan : Scan, filter : Filter }


type Msg
    = GotPage (List Marker) (Result String Decode.Value)
    | Rescan
    | Show String
    | Open Marker
    | Opened (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { scan = Scanning [], filter = Every }, page [] 0 )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


page : List Marker -> Int -> Cmd Msg
page found cursor =
    Live.attempt (GotPage found)
        (Workspace.grep
            (Encode.object
                [ ( "pattern", Encode.string "\\b(TODO|FIXME|XXX)\\b" )
                , ( "regex", Encode.bool True )
                , ( "exclude", Encode.string "docs/**,*.md,*.html,*.js,*.css" )
                , ( "cursor", Encode.int cursor )
                ]
            )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        GotPage found (Ok value) ->
            let
                marker path =
                    Decode.map4 (\line column word text -> Marker path line column word (String.trim text))
                        (Decode.field "line" Decode.int)
                        (Decode.field "column" Decode.int)
                        (Decode.field "text" Decode.string)
                        (Decode.field "after" Decode.string)

                file =
                    Decode.field "path" Decode.string |> Decode.andThen (\path -> Decode.field "matches" (Decode.list (marker path)))

                answer =
                    Decode.map2 Tuple.pair (Decode.field "files" (Decode.list file)) (Decode.field "next" (Decode.nullable Decode.int))
            in
            case Decode.decodeValue answer value of
                Ok ( files, Just next ) ->
                    ( Model { model | scan = Scanning (found ++ List.concat files) }, page (found ++ List.concat files) next )

                Ok ( files, Nothing ) ->
                    ( Model { model | scan = Scanned (found ++ List.concat files) }, Cmd.none )

                Err error ->
                    ( Model { model | scan = Failed (Decode.errorToString error) }, Cmd.none )

        GotPage _ (Err why) ->
            ( Model { model | scan = Failed why }, Cmd.none )

        Rescan ->
            ( Model { model | scan = Scanning [] }, page [] 0 )

        Show word ->
            ( Model
                { model
                    | filter =
                        if word == "All" then
                            Every

                        else
                            Only word
                }
            , Cmd.none
            )

        Open marker ->
            ( Model model
            , Live.attempt Opened
                (Teaide.openFile (Encode.object [ ( "path", Encode.string marker.path ), ( "line", Encode.int marker.line ), ( "column", Encode.int marker.column ) ]))
            )

        Opened _ ->
            ( Model model, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        listed markers =
            let
                shown =
                    case model.filter of
                        Every ->
                            markers

                        Only word ->
                            List.filter (\marker -> marker.word == word) markers

                counted word =
                    String.fromInt (List.length (List.filter (\marker -> marker.word == word) markers))
            in
            Widget.column
                [ Widget.line [ Widget.stat "TODO" (counted "TODO"), Widget.stat "FIXME" (counted "FIXME"), Widget.stat "XXX" (counted "XXX") ]
                , Widget.dropdown "Show"
                    [ "All", "TODO", "FIXME", "XXX" ]
                    (case model.filter of
                        Every ->
                            "All"

                        Only word ->
                            word
                    )
                    Show
                , case shown of
                    [] ->
                        Widget.emptyState Widget.NoData "Nothing left to do" "No TODO, FIXME or XXX in the project's code." []

                    _ ->
                        Widget.table [ "Where", "Marker", "Note" ]
                            (List.map
                                (\marker ->
                                    [ Widget.link (marker.path ++ ":" ++ String.fromInt marker.line) (Open marker)
                                    , Widget.tag
                                        (if marker.word == "TODO" then
                                            Widget.Blue

                                         else
                                            Widget.Magenta
                                        )
                                        marker.word
                                    , Widget.text marker.text
                                    ]
                                )
                                shown
                            )
                ]
    in
    Widget.panel "To do"
        [ case model.scan of
            Scanning [] ->
                Widget.skeleton 6

            Scanning markers ->
                Widget.column [ Widget.loading Widget.Active "Scanning the project", listed markers ]

            Scanned markers ->
                listed markers

            Failed why ->
                Widget.notification Widget.Error "The scan did not run" why
        , Widget.tonedButton Widget.Normal "Scan again" Rescan
        ]
