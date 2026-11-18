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
    { available : Int, pending : Int }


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
    , orders : Feed (List Slice)
    , outcome : Outcome
    }


type Msg
    = GotBalance (Feed Balance)
    | GotIntents (Feed (List Intent))
    | GotOrders (Feed (List Slice))
    | Refund String
    | Refunding String (Result String Decode.Value)


main =
    Live.program
        { init = ( { balance = Waiting, intents = Waiting, orders = Waiting, outcome = Quiet }, Cmd.none )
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


sql : String
sql =
    "SELECT status, count(*) FROM orders GROUP BY status"


subscriptions : Model -> Sub Msg
subscriptions _ =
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
                            Decode.fail ("неизвестный статус " ++ status)
                )
                (Decode.field "status" Decode.string)
                (Decode.field "amount" Decode.int)
                (Decode.field "amount_refunded" Decode.int)
                (Decode.field "error" Decode.string)
                |> Decode.andThen identity
    in
    Sub.batch
        [ Stripe.retrieveBalanceFeed (Encode.object [])
            (\value -> GotBalance (feed (Decode.map2 Balance (Decode.field "available" Decode.int) (Decode.field "pending" Decode.int)) value))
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
        , Postgres.queryFeed (Encode.object [ ( "sql", Encode.string sql ) ])
            (\value ->
                GotOrders
                    (feed
                        (Decode.field "rows"
                            (Decode.list (Decode.map2 Slice (Decode.field "status" Decode.string) (Decode.field "count" Decode.int)))
                        )
                        value
                    )
            )
        ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotBalance balance ->
            ( { model | balance = balance }, Cmd.none )

        GotIntents intents ->
            ( { model | intents = intents }, Cmd.none )

        GotOrders orders ->
            ( { model | orders = orders }, Cmd.none )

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
            Widget.emptyState Widget.Unexpected "Не удалось прочитать" why []


rubles : Int -> String
rubles kopecks =
    let
        grouped digits =
            if String.length digits <= 3 then
                digits

            else
                grouped (String.dropRight 3 digits) ++ " " ++ String.right 3 digits
    in
    grouped (String.fromInt (kopecks // 100)) ++ " ₽"


view : Model -> Widget.Widget Msg
view model =
    let
        outcome =
            case model.outcome of
                Quiet ->
                    []

                Asking id ->
                    [ Widget.loading Widget.Active ("Возврат по " ++ id ++ ": ждёт подтверждения") ]

                Did id ->
                    [ Widget.notification Widget.Success "Возврат оформлен" id ]

                Refused id why ->
                    [ Widget.notification Widget.Error ("Возврат по " ++ id) why ]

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
                    Widget.tag Widget.Green "оплачен"

                Refunded ->
                    Widget.tag Widget.Teal "возвращён"

                Processing ->
                    Widget.tag Widget.Blue "в обработке"

                Declined _ ->
                    Widget.tag Widget.Red "отказ"

                Canceled ->
                    Widget.tag Widget.WarmGray "отменён"

        detail intent =
            case intent.charge of
                Declined error ->
                    Widget.toned Widget.Danger error

                _ ->
                    Widget.muted intent.description

        action intent =
            case intent.charge of
                Paid left ->
                    Widget.tonedButton Widget.Danger ("Вернуть " ++ rubles left) (Refund intent.id)

                _ ->
                    Widget.muted ""
    in
    Widget.screen "Платежи"
        (Widget.page
            { title = "Платежи"
            , subtitle = "Stripe и заказы в базе за сегодня"
            , actions = []
            , body =
                Widget.column
                    (outcome
                        ++ [ shown
                                (\intents ->
                                    Widget.notifications
                                        (declined intents
                                            |> List.map (\( intent, error ) -> { kind = Widget.Warning, title = intent.description ++ " · " ++ rubles intent.amount, text = error })
                                        )
                                )
                                model.intents
                           , Widget.dashboard
                                [ shown (\balance -> Widget.metric "Доступно, ₽" (toFloat (balance.available // 100))) model.balance
                                , shown (\balance -> Widget.metric "В ожидании, ₽" (toFloat (balance.pending // 100))) model.balance
                                , shown (\intents -> Widget.metric "Оплачено сегодня, ₽" (toFloat (charged intents // 100))) model.intents
                                , shown (\intents -> Widget.metric "Отказов сегодня" (toFloat (List.length (declined intents)))) model.intents
                                ]
                           , Widget.grid
                                [ ( 11
                                  , Widget.card "Stripe: платежи"
                                        (shown
                                            (\intents ->
                                                Widget.table [ "Платёж", "Клиент", "Сумма", "Статус", "Подробности", "" ]
                                                    (List.map
                                                        (\intent ->
                                                            [ Widget.code intent.id
                                                            , Widget.text intent.customer
                                                            , Widget.text (rubles intent.amount)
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
                                  , Widget.card "Postgres: заказы по статусам"
                                        (shown
                                            (\slices -> Widget.chart Widget.DonutChart "orders" (List.map (\slice -> { group = slice.status, key = slice.status, value = toFloat slice.count }) slices))
                                            model.orders
                                        )
                                        [ Widget.code sql ]
                                  )
                                ]
                           ]
                    )
            }
        )
