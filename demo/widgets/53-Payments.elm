module Payments exposing (main)

import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Postgres
import Stripe
import Widget


{-| A feed as it arrives: not yet, parsed, or unreadable.
-}
type Feed a
    = Waiting
    | Ready a
    | Broken String


type alias Balance =
    { available : Int, pending : Int, currency : String }


type alias Grouping =
    { table : String, column : String }


{-| Where a payment stands; a paid one carries what can still be refunded, a declined one its error.
-}
type Charge
    = Paid Int
    | Refunded
    | Processing
    | Declined String
    | Canceled


type alias Intent =
    { id : String, amount : Int, customer : String, description : String, charge : Charge }


type alias Slice =
    { status : String, count : Int }


{-| The last refund asked for and how it ended.
-}
type Outcome
    = Quiet
    | Asking String
    | Did String
    | Refused String String


type alias Model =
    { balance : Feed Balance
    , intents : Feed (List Intent)
    , grouping : Feed (Maybe Grouping)
    , slices : Feed (List Slice)
    , outcome : Outcome
    }


type Msg
    = GotBalance (Feed Balance)
    | GotIntents (Feed (List Intent))
    | GotGrouping (Feed (Maybe Grouping))
    | GotSlices (Feed (List Slice))
    | Refund String
    | Refunding String (Result String Decode.Value)


main =
    Live.program
        { init = ( { balance = Waiting, intents = Waiting, grouping = Waiting, slices = Waiting, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


feed : Decode.Decoder a -> Decode.Value -> Feed a
feed decoder value =
    case Decode.decodeValue decoder value of
        Ok data ->
            Ready data

        Err problem ->
            Broken (Decode.errorToString problem)


sql : Grouping -> String
sql grouping =
    "SELECT " ++ grouping.column ++ ", count(*) FROM " ++ grouping.table ++ " GROUP BY " ++ grouping.column


grouped : Model -> List Grouping
grouped model =
    case model.grouping of
        Ready (Just grouping) ->
            [ grouping ]

        _ ->
            []


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        charge =
            Decode.map4
                (\status amount refunded error ->
                    case status of
                        "succeeded" ->
                            if amount > refunded then
                                Decode.succeed (Paid (amount - refunded))

                            else
                                Decode.succeed Refunded

                        "processing" ->
                            Decode.succeed Processing

                        "requires_payment_method" ->
                            Decode.succeed (Declined error)

                        "canceled" ->
                            Decode.succeed Canceled

                        _ ->
                            Decode.fail ("unknown status " ++ status)
                )
                (Decode.field "status" Decode.string)
                (Decode.field "amount" Decode.int)
                (Decode.field "amount_refunded" Decode.int)
                (Decode.field "error" Decode.string)
                |> Decode.andThen identity
    in
    Sub.batch
        ([ Stripe.retrieveBalanceFeed (Encode.object [])
            (\value -> GotBalance (feed (Decode.map3 Balance (Decode.field "available" Decode.int) (Decode.field "pending" Decode.int) (Decode.field "currency" Decode.string)) value))
        , Stripe.listPaymentIntentsFeed (Encode.object [])
            (\value ->
                GotIntents
                    (feed
                        (Decode.field "payment_intents"
                            (Decode.list
                                (Decode.map5 Intent
                                    (Decode.field "id" Decode.string)
                                    (Decode.field "amount" Decode.int)
                                    (Decode.field "customer" Decode.string)
                                    (Decode.field "description" Decode.string)
                                    charge
                                )
                            )
                        )
                        value
                    )
            )
        , Postgres.listTablesFeed (Encode.object [])
            (\value ->
                let
                    scalar =
                        [ "text", "integer", "bigint", "numeric", "date", "timestamp", "jsonb", "uuid" ]

                    categorical name columns types =
                        List.filter (\column -> List.any (\( typed, kind ) -> typed == column && not (List.member kind scalar)) types) columns
                            |> List.head
                            |> Maybe.map (Grouping name)
                in
                GotGrouping
                    (feed
                        (Decode.field "tables"
                            (Decode.list
                                (Decode.map3 categorical
                                    (Decode.field "name" Decode.string)
                                    (Decode.field "columns" (Decode.list Decode.string))
                                    (Decode.field "types" (Decode.list (Decode.map2 Tuple.pair (Decode.field "column" Decode.string) (Decode.field "type" Decode.string))))
                                )
                            )
                            |> Decode.map (List.filterMap identity >> List.head)
                        )
                        value
                    )
            )
        ]
            ++ List.map
                (\grouping ->
                    Postgres.queryFeed (Encode.object [ ( "sql", Encode.string (sql grouping) ) ])
                        (\value ->
                            GotSlices
                                (feed
                                    (Decode.field "rows"
                                        (Decode.list
                                            (Decode.map2 Slice
                                                (Decode.field grouping.column
                                                    (Decode.oneOf
                                                        [ Decode.string
                                                        , Decode.map
                                                            (\truth ->
                                                                if truth then
                                                                    "true"

                                                                else
                                                                    "false"
                                                            )
                                                            Decode.bool
                                                        , Decode.null "null"
                                                        ]
                                                    )
                                                )
                                                (Decode.field "count" Decode.int)
                                            )
                                        )
                                    )
                                    value
                                )
                        )
                )
                (grouped model)
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotBalance balance ->
            ( { model | balance = balance }, Cmd.none )

        GotIntents intents ->
            ( { model | intents = intents }, Cmd.none )

        GotGrouping grouping ->
            ( { model | grouping = grouping }, Cmd.none )

        GotSlices slices ->
            ( { model | slices = slices }, Cmd.none )

        Refund id ->
            ( { model | outcome = Asking id }
            , Live.attempt (Refunding id) (Stripe.createRefund (Encode.object [ ( "payment_intent", Encode.string id ) ]))
            )

        Refunding id (Ok _) ->
            ( { model | outcome = Did id }, Cmd.none )

        Refunding id (Err why) ->
            ( { model | outcome = Refused id why }, Cmd.none )


shown : (a -> Widget.Widget Msg) -> Feed a -> Widget.Widget Msg
shown draw data =
    case data of
        Waiting ->
            Widget.skeleton 3

        Ready value ->
            draw value

        Broken why ->
            Widget.emptyState Widget.Unexpected "Could not read" why []


symbol : String -> String
symbol currency =
    case currency of
        "usd" ->
            "$"

        "eur" ->
            "€"

        "rub" ->
            "₽"

        other ->
            String.toUpper other


money : String -> Int -> String
money currency cents =
    let
        digits text =
            if String.length text <= 3 then
                text

            else
                digits (String.dropRight 3 text) ++ " " ++ String.right 3 text
    in
    digits (String.fromInt (cents // 100)) ++ " " ++ symbol currency


view : Model -> Widget.Widget Msg
view model =
    let
        currency =
            case model.balance of
                Ready balance ->
                    balance.currency

                _ ->
                    ""

        outcome =
            case model.outcome of
                Quiet ->
                    []

                Asking id ->
                    [ Widget.loading Widget.Active ("Refund for " ++ id ++ ": waiting for confirmation") ]

                Did id ->
                    [ Widget.notification Widget.Success "Refund issued" id ]

                Refused id why ->
                    [ Widget.notification Widget.Error ("Refund for " ++ id) why ]

        declined intents =
            List.filterMap
                (\intent ->
                    case intent.charge of
                        Declined error ->
                            Just ( intent, error )

                        _ ->
                            Nothing
                )
                intents

        charged intents =
            intents
                |> List.filterMap
                    (\intent ->
                        case intent.charge of
                            Paid left ->
                                Just left

                            _ ->
                                Nothing
                    )
                |> List.sum

        state intent =
            case intent.charge of
                Paid _ ->
                    Widget.tag Widget.Green "paid"

                Refunded ->
                    Widget.tag Widget.Teal "refunded"

                Processing ->
                    Widget.tag Widget.Blue "processing"

                Declined _ ->
                    Widget.tag Widget.Red "declined"

                Canceled ->
                    Widget.tag Widget.WarmGray "canceled"

        detail intent =
            case intent.charge of
                Declined error ->
                    Widget.toned Widget.Danger error

                _ ->
                    Widget.muted intent.description

        action intent =
            case intent.charge of
                Paid left ->
                    Widget.tonedButton Widget.Danger ("Refund " ++ money currency left) (Refund intent.id)

                _ ->
                    Widget.muted ""
    in
    Widget.screen "Payments"
        (Widget.page
            { title = "Payments"
            , subtitle = "Stripe payments and the database for today"
            , actions = []
            , body =
                Widget.column
                    (outcome
                        ++ [ shown
                                (\intents ->
                                    Widget.notifications
                                        (declined intents
                                            |> List.map (\( intent, error ) -> { kind = Widget.Warning, title = intent.description ++ " · " ++ money currency intent.amount, text = error })
                                        )
                                )
                                model.intents
                           , Widget.dashboard
                                [ shown (\balance -> Widget.metric ("Available, " ++ symbol currency) (toFloat (balance.available // 100))) model.balance
                                , shown (\balance -> Widget.metric ("Pending, " ++ symbol currency) (toFloat (balance.pending // 100))) model.balance
                                , shown (\intents -> Widget.metric ("Paid today, " ++ symbol currency) (toFloat (charged intents // 100))) model.intents
                                , shown (\intents -> Widget.metric "Declined today" (toFloat (List.length (declined intents)))) model.intents
                                ]
                           , Widget.grid
                                [ ( 11
                                  , Widget.card "Stripe: payments"
                                        (shown
                                            (\intents ->
                                                Widget.table [ "Payment", "Customer", "Amount", "Status", "Details", "" ]
                                                    (List.map
                                                        (\intent ->
                                                            [ Widget.code intent.id
                                                            , Widget.text intent.customer
                                                            , Widget.text (money currency intent.amount)
                                                            , state intent
                                                            , detail intent
                                                            , action intent
                                                            ]
                                                        )
                                                        intents
                                                    )
                                            )
                                            model.intents
                                        )
                                        []
                                  )
                                , ( 5
                                  , Widget.card ("Postgres: " ++ (grouped model |> List.map (\one -> one.table ++ " by " ++ one.column) |> String.concat))
                                        (shown
                                            (\slices -> Widget.chart Widget.DonutChart "rows" (List.map (\slice -> { group = slice.status, key = slice.status, value = toFloat slice.count }) slices))
                                            model.slices
                                        )
                                        (List.map (\one -> Widget.code (sql one)) (grouped model))
                                  )
                                ]
                           ]
                    )
            }
        )
