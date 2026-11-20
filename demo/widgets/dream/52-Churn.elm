module Churn exposing (main)

import Feed exposing (Feed(..))
import Git
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Teaide
import Widget


{-| A file and its commits in each month of the period.
-}
type alias Row =
    { path : String, total : Int, counts : List Int }


{-| The months of the period and the busiest files in them.
-}
type alias Churn =
    { months : List String, rows : List Row }


type Model
    = Model { churn : Feed Churn, since : String }


type Msg
    = GotChurn Decode.Value
    | Since String
    | Open String
    | Opened (Result String Decode.Value)


periods : List ( String, String )
periods =
    [ ( "Last 6 months", "6.months" ), ( "Last year", "1.year" ), ( "Last 2 years", "2.years" ), ( "Last 4 years", "4.years" ) ]


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { churn = Waiting, since = "1.year" }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \(Model model) -> Git.gitChurnFeed (Encode.object [ ( "since", Encode.string model.since ), ( "limit", Encode.int 8 ) ]) GotChurn
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        GotChurn value ->
            let
                row =
                    Decode.map3 Row
                        (Decode.field "path" Decode.string)
                        (Decode.field "total" Decode.int)
                        (Decode.field "counts" (Decode.list Decode.int))
            in
            ( Model { model | churn = Feed.decode (Decode.map2 Churn (Decode.field "months" (Decode.list Decode.string)) (Decode.field "files" (Decode.list row))) value }, Cmd.none )

        Since label ->
            ( Model { model | churn = Waiting, since = Maybe.withDefault model.since (Maybe.map Tuple.second (List.head (List.filter (\( name, _ ) -> name == label) periods))) }, Cmd.none )

        Open path ->
            ( Model model, Live.attempt Opened (Teaide.openFile (Encode.object [ ( "path", Encode.string path ) ])) )

        Opened _ ->
            ( Model model, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    Widget.panel "Churn"
        [ Widget.muted "The files changed in the most commits, month by month: where the work went, and where it still goes."
        , Widget.dropdown "Period"
            (List.map Tuple.first periods)
            (Maybe.withDefault "Last year" (Maybe.map Tuple.first (List.head (List.filter (\( _, since ) -> since == model.since) periods))))
            Since
        , case model.churn of
            Waiting ->
                Widget.skeleton 8

            Refused error ->
                Widget.notification Widget.Error "git did not answer" (Encode.encode 0 error)

            Garbled report ->
                Widget.notification Widget.Error "The answer did not read" report

            Ready churn ->
                case churn.rows of
                    [] ->
                        Widget.emptyState Widget.NoData "No commits in this period" "Pick a longer period." []

                    rows ->
                        Widget.column
                            [ Widget.chart Widget.HeatmapChart
                                "Commits per month"
                                (List.concatMap
                                    (\row -> List.map2 (\month count -> { group = row.path, key = month, value = toFloat count }) churn.months row.counts)
                                    rows
                                )
                            , Widget.table [ "File", "Commits", "Busiest month" ]
                                (List.map
                                    (\row ->
                                        [ Widget.link row.path (Open row.path)
                                        , Widget.text (String.fromInt row.total)
                                        , Widget.muted
                                            (Maybe.withDefault ""
                                                (Maybe.map Tuple.first
                                                    (List.head (List.reverse (List.sortBy Tuple.second (List.map2 Tuple.pair churn.months row.counts))))
                                                )
                                            )
                                        ]
                                    )
                                    rows
                                )
                            ]
        ]
