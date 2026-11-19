module Payments exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Live
import Postgres
import Stripe
import Widget


type alias Account =
    { context : String, livemode : Json.Encode.Value }


type alias Balance =
    { available : Int, pending : Int, currency : String }


type alias Grouping =
    { table : String, column : String }


{-| Where a payment stands, as Stripe reports it; a failed one carries its last payment error.
-}
type Status
    = Succeeded
    | Processing
    | Declined String
    | Canceled
    | Other String


type alias Intent =
    { id : String, amount : Int, customer : String, description : String, status : Status }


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
    { account : Feed.Feed Account
    , balance : Feed.Feed Balance
    , intents : Feed.Feed (List Intent)
    , refunds : Feed.Feed (List ( String, Int ))
    , names : Feed.Feed (List ( String, String ))
    , grouping : Feed.Feed (Maybe Grouping)
    , slices : Feed.Feed (List Slice)
    , outcome : Outcome
    }


type Msg
    = GotAccount Json.Decode.Value
    | GotBalance Json.Decode.Value
    | GotIntents Json.Decode.Value
    | GotRefunds Json.Decode.Value
    | GotNames Json.Decode.Value
    | GotGrouping Json.Decode.Value
    | GotSlices Json.Decode.Value
    | Refund String
    | Refunding String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { account = Feed.Waiting
              , balance = Feed.Waiting
              , intents = Feed.Waiting
              , refunds = Feed.Waiting
              , names = Feed.Waiting
              , grouping = Feed.Waiting
              , slices = Feed.Waiting
              , outcome = Quiet
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


operation : Account -> String -> List ( String, Json.Encode.Value ) -> Json.Encode.Value
operation account id parameters =
    Json.Encode.object
        [ ( "stripe_api_operation_id", Json.Encode.string id )
        , ( "parameters", Json.Encode.object parameters )
        , ( "stripe_context", Json.Encode.string account.context )
        , ( "livemode", account.livemode )
        ]


sql : Grouping -> String
sql grouping =
    "SELECT " ++ grouping.column ++ ", count(*) FROM " ++ grouping.table ++ " GROUP BY " ++ grouping.column


grouped : Model -> List Grouping
grouped model =
    case model.grouping of
        Feed.Ready (Just grouping) ->
            [ grouping ]

        _ ->
            []


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        ([ Stripe.listAvailableAccountsOrOrgsFeed (Json.Encode.object []) GotAccount
         , Postgres.listTablesFeed (Json.Encode.object []) GotGrouping
         ]
            ++ (case model.account of
                    Feed.Ready account ->
                        [ Stripe.stripeApiReadFeed (operation account "GetBalance" []) GotBalance
                        , Stripe.stripeApiReadFeed (operation account "GetPaymentIntents" [ ( "limit", Json.Encode.int 100 ) ]) GotIntents
                        , Stripe.stripeApiReadFeed (operation account "GetRefunds" [ ( "limit", Json.Encode.int 100 ) ]) GotRefunds
                        , Stripe.stripeApiReadFeed (operation account "GetCustomers" [ ( "limit", Json.Encode.int 100 ) ]) GotNames
                        ]

                    _ ->
                        []
               )
            ++ List.map (\grouping -> Postgres.queryFeed (Json.Encode.object [ ( "sql", Json.Encode.string (sql grouping) ) ]) GotSlices) (grouped model)
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        text name =
            Json.Decode.oneOf [ Json.Decode.field name Json.Decode.string, Json.Decode.succeed "" ]

        data decoder =
            Json.Decode.field "data" (Json.Decode.list decoder)
    in
    case msg of
        GotAccount value ->
            ( { model
                | account =
                    Feed.decode
                        (Json.Decode.field "accounts"
                            (Json.Decode.index 0 (Json.Decode.map2 Account (Json.Decode.field "stripe_context" Json.Decode.string) (Json.Decode.field "livemode" Json.Decode.value)))
                        )
                        value
              }
            , Cmd.none
            )

        GotBalance value ->
            let
                first field =
                    Json.Decode.field field (Json.Decode.index 0 (Json.Decode.field "amount" Json.Decode.int))
            in
            ( { model
                | balance =
                    Feed.decode (Json.Decode.map3 Balance (first "available") (first "pending") (Json.Decode.field "available" (Json.Decode.index 0 (Json.Decode.field "currency" Json.Decode.string)))) value
              }
            , Cmd.none
            )

        GotIntents value ->
            ( { model
                | intents =
                    Feed.decode
                        (data
                            (Json.Decode.map5 Intent
                                (Json.Decode.field "id" Json.Decode.string)
                                (Json.Decode.field "amount" Json.Decode.int)
                                (text "customer")
                                (text "description")
                                (Json.Decode.field "status" Json.Decode.string
                                    |> Json.Decode.andThen
                                        (\status ->
                                            case status of
                                                "succeeded" ->
                                                    Json.Decode.succeed Succeeded

                                                "processing" ->
                                                    Json.Decode.succeed Processing

                                                "canceled" ->
                                                    Json.Decode.succeed Canceled

                                                "requires_payment_method" ->
                                                    Json.Decode.map Declined
                                                        (Json.Decode.oneOf
                                                            [ Json.Decode.field "last_payment_error"
                                                                (Json.Decode.map2 (\code message -> code ++ ": " ++ message) (text "code") (text "message"))
                                                            , Json.Decode.succeed status
                                                            ]
                                                        )

                                                other ->
                                                    Json.Decode.succeed (Other other)
                                        )
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotRefunds value ->
            ( { model | refunds = Feed.decode (data (Json.Decode.map2 Tuple.pair (text "payment_intent") (Json.Decode.field "amount" Json.Decode.int))) value }, Cmd.none )

        GotNames value ->
            ( { model | names = Feed.decode (data (Json.Decode.map2 Tuple.pair (Json.Decode.field "id" Json.Decode.string) (text "name"))) value }, Cmd.none )

        GotGrouping value ->
            let
                scalar =
                    [ "text", "integer", "bigint", "numeric", "date", "timestamp", "jsonb", "uuid" ]

                categorical name columns types =
                    List.filter (\column -> List.any (\( typed, kind ) -> typed == column && not (List.member kind scalar)) types) columns
                        |> List.head
                        |> Maybe.map (Grouping name)
            in
            ( { model
                | grouping =
                    Feed.decode
                        (Json.Decode.field "tables"
                            (Json.Decode.list
                                (Json.Decode.map3 categorical
                                    (Json.Decode.field "name" Json.Decode.string)
                                    (Json.Decode.field "columns" (Json.Decode.list Json.Decode.string))
                                    (Json.Decode.field "types" (Json.Decode.list (Json.Decode.map2 Tuple.pair (Json.Decode.field "column" Json.Decode.string) (Json.Decode.field "type" Json.Decode.string))))
                                )
                            )
                            |> Json.Decode.map (List.filterMap identity >> List.head)
                        )
                        value
              }
            , Cmd.none
            )

        GotSlices value ->
            ( { model
                | slices =
                    Feed.decode
                        (Json.Decode.field "rows"
                            (Json.Decode.list
                                (Json.Decode.map2 Slice
                                    (Json.Decode.field (Maybe.withDefault "status" (Maybe.map .column (List.head (grouped model))))
                                        (Json.Decode.oneOf [ Json.Decode.string, Json.Decode.map (Json.Encode.encode 0) Json.Decode.value ])
                                    )
                                    (Json.Decode.field "count" Json.Decode.int)
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Refund id ->
            case model.account of
                Feed.Ready account ->
                    ( { model | outcome = Asking id }
                    , Live.attempt (Refunding id) (Stripe.stripeApiWrite (operation account "PostRefunds" [ ( "payment_intent", Json.Encode.string id ) ]))
                    )

                _ ->
                    ( model, Cmd.none )

        Refunding id (Ok _) ->
            ( { model | outcome = Did id }, Cmd.none )

        Refunding id (Err why) ->
            ( { model | outcome = Refused id why }, Cmd.none )


shown : (a -> Widget.Widget Msg) -> Feed.Feed a -> Widget.Widget Msg
shown draw feed =
    case feed of
        Feed.Waiting ->
            Widget.skeleton 3

        Feed.Ready value ->
            draw value

        Feed.Refused error ->
            Widget.emptyState Widget.Unexpected "Could not read" (Json.Encode.encode 0 error) []

        Feed.Garbled report ->
            Widget.emptyState Widget.Unexpected "Could not read" report []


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
        digits whole =
            if String.length whole <= 3 then
                whole

            else
                digits (String.dropRight 3 whole) ++ " " ++ String.right 3 whole
    in
    digits (String.fromInt (cents // 100)) ++ " " ++ symbol currency


view : Model -> Widget.Widget Msg
view model =
    let
        currency =
            case model.balance of
                Feed.Ready balance ->
                    balance.currency

                _ ->
                    ""

        refunded id =
            List.sum (List.map Tuple.second (List.filter (\( intent, _ ) -> intent == id) (Feed.withDefault [] model.refunds)))

        named id =
            Maybe.withDefault id (Maybe.map Tuple.second (List.head (List.filter (\( known, _ ) -> known == id) (Feed.withDefault [] model.names))))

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
                    case intent.status of
                        Declined error ->
                            Just ( intent, error )

                        _ ->
                            Nothing
                )
                intents

        left intent =
            case intent.status of
                Succeeded ->
                    intent.amount - refunded intent.id

                _ ->
                    0

        state intent =
            case intent.status of
                Succeeded ->
                    if left intent > 0 then
                        Widget.tag Widget.Green "paid"

                    else
                        Widget.tag Widget.Teal "refunded"

                Processing ->
                    Widget.tag Widget.Blue "processing"

                Declined _ ->
                    Widget.tag Widget.Red "declined"

                Canceled ->
                    Widget.tag Widget.WarmGray "canceled"

                Other status ->
                    Widget.tag Widget.Gray status

        detail intent =
            case intent.status of
                Declined error ->
                    Widget.toned Widget.Danger error

                _ ->
                    Widget.muted intent.description

        action intent =
            if left intent > 0 then
                Widget.tonedButton Widget.Danger ("Refund " ++ money currency (left intent)) (Refund intent.id)

            else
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
                                        (List.map (\( intent, error ) -> { kind = Widget.Warning, title = intent.description ++ " · " ++ money currency intent.amount, text = error }) (declined intents))
                                )
                                model.intents
                           , Widget.dashboard
                                [ shown (\balance -> Widget.metric ("Available, " ++ symbol currency) (toFloat (balance.available // 100))) model.balance
                                , shown (\balance -> Widget.metric ("Pending, " ++ symbol currency) (toFloat (balance.pending // 100))) model.balance
                                , shown (\intents -> Widget.metric ("Paid, " ++ symbol currency) (toFloat (List.sum (List.map left intents) // 100))) model.intents
                                , shown (\intents -> Widget.metric "Declined" (toFloat (List.length (declined intents)))) model.intents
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
                                                            , Widget.text (named intent.customer)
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
                                  , Widget.card ("Postgres: " ++ String.concat (List.map (\one -> one.table ++ " by " ++ one.column) (grouped model)))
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
