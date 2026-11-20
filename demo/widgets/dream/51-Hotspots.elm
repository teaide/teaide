module Hotspots exposing (main)

import Feed exposing (Feed(..))
import Git
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Teaide
import Widget


{-| A file that changes often, with its size now.
-}
type alias Hotspot =
    { path : String, commits : Int, lines : Int, score : Int }


type Model
    = Model { spots : Feed (List Hotspot), since : String }


type Msg
    = GotSpots Decode.Value
    | Since String
    | Open String
    | Opened (Result String Decode.Value)


periods : List ( String, String )
periods =
    [ ( "All history", "" ), ( "Last 2 years", "2.years" ), ( "Last year", "1.year" ), ( "Last 6 months", "6.months" ) ]


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { spots = Waiting, since = "" }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \(Model model) ->
                Git.gitHotspotsFeed
                    (Encode.object
                        (( "limit", Encode.int 15 )
                            :: (if String.isEmpty model.since then
                                    []

                                else
                                    [ ( "since", Encode.string model.since ) ]
                               )
                        )
                    )
                    GotSpots
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        GotSpots value ->
            let
                spot =
                    Decode.map4 Hotspot
                        (Decode.field "path" Decode.string)
                        (Decode.field "commits" Decode.int)
                        (Decode.field "lines" Decode.int)
                        (Decode.field "score" Decode.int)
            in
            ( Model { model | spots = Feed.decode (Decode.field "files" (Decode.list spot)) value }, Cmd.none )

        Since label ->
            ( Model
                { model
                    | spots = Waiting
                    , since = Maybe.withDefault model.since (Maybe.map Tuple.second (List.head (List.filter (\( name, _ ) -> name == label) periods)))
                }
            , Cmd.none
            )

        Open path ->
            ( Model model, Live.attempt Opened (Teaide.openFile (Encode.object [ ( "path", Encode.string path ) ])) )

        Opened _ ->
            ( Model model, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    Widget.panel "Hot spots"
        [ Widget.muted "Files that change often and are large: commits × lines now. Bugs and conflicts gather there."
        , Widget.dropdown "Period"
            (List.map Tuple.first periods)
            (Maybe.withDefault "All history" (Maybe.map Tuple.first (List.head (List.filter (\( _, since ) -> since == model.since) periods))))
            Since
        , case model.spots of
            Waiting ->
                Widget.skeleton 8

            Refused error ->
                Widget.notification Widget.Error "git did not answer" (Encode.encode 0 error)

            Garbled report ->
                Widget.notification Widget.Error "The answer did not read" report

            Ready [] ->
                Widget.emptyState Widget.NoData "No changes in this period" "Pick a longer period." []

            Ready spots ->
                Widget.column
                    [ Widget.chart Widget.LollipopChart "Score (commits × lines)" (List.map (\spot -> { group = "score", key = spot.path, value = toFloat spot.score }) (List.take 10 spots))
                    , Widget.table [ "File", "Commits", "Lines", "Score" ]
                        (List.map
                            (\spot ->
                                [ Widget.link spot.path (Open spot.path)
                                , Widget.text (String.fromInt spot.commits)
                                , Widget.text (String.fromInt spot.lines)
                                , Widget.text (String.fromInt spot.score)
                                ]
                            )
                            spots
                        )
                    ]
        ]
