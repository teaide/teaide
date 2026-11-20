module StripeApp exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Live
import Stripe
import Widget


{-| Whether an account moves real money or is a sandbox.
-}
type Mode
    = Live
    | Sandbox


type alias Account =
    { context : String, mode : Mode, name : String }


type alias Balance =
    { available : Int, pending : Int, currency : String }


type alias Failure =
    { code : String, decline : String, message : String }


{-| Where a payment stands; a failed one carries Stripe's last payment error.
-}
type Charge
    = Paid
    | Processing
    | Failed Failure
    | Voided
    | Waiting String


type alias Intent =
    { id : String, amount : Int, currency : String, customer : String, description : String, created : Int, charge : Charge, subscription : String }


{-| Whether a customer's last invoice went unpaid.
-}
type Standing
    = InGoodStanding
    | Delinquent


type alias Customer =
    { id : String, name : String, email : String, description : String, created : Int, standing : Standing }


type alias Price =
    { id : String, nickname : String, amount : Int, interval : String }


{-| Whether an active subscription renews or ends with its period.
-}
type Ending
    = Renews
    | EndsAtPeriodEnd


{-| Where a subscription stands.
-}
type Status
    = Active Ending
    | PastDue
    | Ended Int
    | OtherStatus String


type alias Subscription =
    { id : String, customer : String, status : Status, price : Price, item : String, created : Int, periodEnd : Int }


type alias Refund =
    { id : String, intent : String, amount : Int, reason : String, created : Int }


{-| Which screen of the app is open.
-}
type Place
    = Home
    | Payments
    | PaymentPage String
    | Customers
    | CustomerPage String
    | Subscriptions
    | SubscriptionPage String


{-| Which payments the list shows.
-}
type Filter
    = AllPayments
    | Succeeded
    | FailedOnly
    | Refunded


{-| The dialog that is open and what has been typed into it.
-}
type Draft
    = Closed
    | RefundDraft Intent { amount : String, reason : String }
    | CancelDraft Subscription
    | SwitchDraft Subscription String


{-| Which input of the refund dialog the person changed.
-}
type Slot
    = AmountSlot
    | ReasonSlot


{-| The last change sent to Stripe and how it ended.
-}
type Outcome
    = Quiet
    | Working String
    | Done String
    | Refused String String


type alias Model =
    { accounts : Feed.Feed (List Account)
    , balance : Feed.Feed Balance
    , intents : Feed.Feed (List Intent)
    , customers : Feed.Feed (List Customer)
    , subscriptions : Feed.Feed (List Subscription)
    , refunds : Feed.Feed (List Refund)
    , prices : Feed.Feed (List Price)
    , place : Place
    , filter : Filter
    , query : String
    , draft : Draft
    , outcome : Outcome
    }


type Msg
    = GotAccounts Json.Decode.Value
    | GotBalance Json.Decode.Value
    | GotIntents Json.Decode.Value
    | GotCustomers Json.Decode.Value
    | GotSubscriptions Json.Decode.Value
    | GotRefunds Json.Decode.Value
    | GotPrices Json.Decode.Value
    | Go Place
    | SetFilter Filter
    | Find String
    | Edit Draft
    | Type Slot String
    | Confirm
    | EndAtPeriodEnd Subscription Ending
    | Ran String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { accounts = Feed.Waiting
              , balance = Feed.Waiting
              , intents = Feed.Waiting
              , customers = Feed.Waiting
              , subscriptions = Feed.Waiting
              , refunds = Feed.Waiting
              , prices = Feed.Waiting
              , place = Home
              , filter = AllPayments
              , query = ""
              , draft = Closed
              , outcome = Quiet
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


accountsOf : Json.Decode.Decoder (List Account)
accountsOf =
    Json.Decode.field "accounts"
        (Json.Decode.list
            (Json.Decode.map3 Account
                (Json.Decode.field "stripe_context" Json.Decode.string)
                (Json.Decode.map
                    (\live ->
                        if live then
                            Live

                        else
                            Sandbox
                    )
                    (Json.Decode.field "livemode" Json.Decode.bool)
                )
                (Json.Decode.oneOf [ Json.Decode.field "name" Json.Decode.string, Json.Decode.succeed "" ])
            )
        )


operation : Account -> String -> List ( String, Json.Encode.Value ) -> Json.Encode.Value
operation account id parameters =
    Json.Encode.object
        [ ( "stripe_api_operation_id", Json.Encode.string id )
        , ( "parameters", Json.Encode.object parameters )
        , ( "stripe_context", Json.Encode.string account.context )
        , ( "livemode"
          , Json.Encode.bool
                (case account.mode of
                    Live ->
                        True

                    Sandbox ->
                        False
                )
          )
        ]


text : String -> Json.Decode.Decoder String
text name =
    Json.Decode.oneOf [ Json.Decode.field name Json.Decode.string, Json.Decode.succeed "" ]


listed : Json.Decode.Decoder a -> Json.Decode.Decoder (List a)
listed item =
    Json.Decode.field "data" (Json.Decode.list item)


balanceOf : Json.Decode.Decoder Balance
balanceOf =
    let
        first field =
            Json.Decode.field field (Json.Decode.index 0 (Json.Decode.field "amount" Json.Decode.int))
    in
    Json.Decode.map3 Balance
        (first "available")
        (first "pending")
        (Json.Decode.field "available" (Json.Decode.index 0 (Json.Decode.field "currency" Json.Decode.string)))


intentOf : Json.Decode.Decoder Intent
intentOf =
    Json.Decode.map8 Intent
        (Json.Decode.field "id" Json.Decode.string)
        (Json.Decode.field "amount" Json.Decode.int)
        (Json.Decode.field "currency" Json.Decode.string)
        (text "customer")
        (text "description")
        (Json.Decode.field "created" Json.Decode.int)
        (Json.Decode.field "status" Json.Decode.string
            |> Json.Decode.andThen
                (\status ->
                    case status of
                        "succeeded" ->
                            Json.Decode.succeed Paid

                        "processing" ->
                            Json.Decode.succeed Processing

                        "canceled" ->
                            Json.Decode.succeed Voided

                        _ ->
                            Json.Decode.oneOf
                                [ Json.Decode.field "last_payment_error" (Json.Decode.map3 Failure (text "code") (text "decline_code") (text "message")) |> Json.Decode.map Failed
                                , Json.Decode.succeed (Waiting status)
                                ]
                )
        )
        (Json.Decode.oneOf [ Json.Decode.at [ "metadata", "subscription" ] Json.Decode.string, Json.Decode.succeed "" ])


customerOf : Json.Decode.Decoder Customer
customerOf =
    Json.Decode.map6 Customer
        (Json.Decode.field "id" Json.Decode.string)
        (text "name")
        (text "email")
        (text "description")
        (Json.Decode.field "created" Json.Decode.int)
        (Json.Decode.map
            (\late ->
                if late then
                    Delinquent

                else
                    InGoodStanding
            )
            (Json.Decode.oneOf [ Json.Decode.field "delinquent" Json.Decode.bool, Json.Decode.succeed False ])
        )


priceOf : Json.Decode.Decoder Price
priceOf =
    Json.Decode.map4 Price
        (Json.Decode.field "id" Json.Decode.string)
        (text "nickname")
        (Json.Decode.oneOf [ Json.Decode.field "unit_amount" Json.Decode.int, Json.Decode.succeed 0 ])
        (Json.Decode.oneOf [ Json.Decode.at [ "recurring", "interval" ] Json.Decode.string, Json.Decode.succeed "" ])


subscriptionOf : Json.Decode.Decoder Subscription
subscriptionOf =
    let
        item =
            Json.Decode.at [ "items", "data" ] (Json.Decode.index 0 Json.Decode.value)

        fromItem decoder =
            item |> Json.Decode.andThen (\value -> Json.Decode.succeed (Json.Decode.decodeValue decoder value)) |> Json.Decode.andThen (Result.map Json.Decode.succeed >> Result.withDefault (Json.Decode.fail "item"))
    in
    Json.Decode.map7 Subscription
        (Json.Decode.field "id" Json.Decode.string)
        (text "customer")
        (Json.Decode.field "status" Json.Decode.string
            |> Json.Decode.andThen
                (\status ->
                    case status of
                        "active" ->
                            Json.Decode.map
                                (\ending ->
                                    if ending then
                                        Active EndsAtPeriodEnd

                                    else
                                        Active Renews
                                )
                                (Json.Decode.oneOf [ Json.Decode.field "cancel_at_period_end" Json.Decode.bool, Json.Decode.succeed False ])

                        "past_due" ->
                            Json.Decode.succeed PastDue

                        "canceled" ->
                            Json.Decode.map Ended (Json.Decode.oneOf [ Json.Decode.field "canceled_at" Json.Decode.int, Json.Decode.succeed 0 ])

                        other ->
                            Json.Decode.succeed (OtherStatus other)
                )
        )
        (fromItem (Json.Decode.field "price" priceOf))
        (fromItem (Json.Decode.field "id" Json.Decode.string))
        (Json.Decode.field "created" Json.Decode.int)
        (Json.Decode.oneOf [ fromItem (Json.Decode.field "current_period_end" Json.Decode.int), Json.Decode.field "current_period_end" Json.Decode.int, Json.Decode.succeed 0 ])


refundOf : Json.Decode.Decoder Refund
refundOf =
    Json.Decode.map5 Refund
        (Json.Decode.field "id" Json.Decode.string)
        (text "payment_intent")
        (Json.Decode.field "amount" Json.Decode.int)
        (text "reason")
        (Json.Decode.field "created" Json.Decode.int)


symbol : String -> String
symbol currency =
    case String.toLower currency of
        "usd" ->
            "$"

        "eur" ->
            "€"

        "gbp" ->
            "£"

        "rub" ->
            "₽"

        other ->
            String.toUpper other ++ " "


money : String -> Int -> String
money currency cents =
    let
        digits whole =
            if String.length whole <= 3 then
                whole

            else
                digits (String.dropRight 3 whole) ++ "," ++ String.right 3 whole
    in
    symbol currency ++ digits (String.fromInt (abs cents // 100)) ++ "." ++ String.padLeft 2 '0' (String.fromInt (modBy 100 (abs cents)))


date : Int -> String
date seconds =
    let
        pad number =
            String.padLeft 2 '0' (String.fromInt number)

        z =
            seconds // 86400 + 719468

        era =
            z // 146097

        doe =
            z - era * 146097

        yoe =
            (doe - doe // 1460 + doe // 36524 - doe // 146096) // 365

        doy =
            doe - (365 * yoe + yoe // 4 - yoe // 100)

        mp =
            (5 * doy + 2) // 153

        day =
            doy - (153 * mp + 2) // 5 + 1

        month =
            if mp < 10 then
                mp + 3

            else
                mp - 9

        year =
            if month <= 2 then
                yoe + era * 400 + 1

            else
                yoe + era * 400

        minutes =
            modBy 86400 seconds // 60
    in
    if seconds <= 0 then
        "—"

    else
        String.fromInt year ++ "-" ++ pad month ++ "-" ++ pad day ++ " " ++ pad (minutes // 60) ++ ":" ++ pad (modBy 60 minutes)


refundedOf : List Refund -> String -> Int
refundedOf refunds id =
    List.sum (List.map .amount (List.filter (\refund -> refund.intent == id) refunds))


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        (Stripe.listAvailableAccountsOrOrgsFeed (Json.Encode.object []) GotAccounts
            :: (case model.accounts of
                    Feed.Ready (account :: _) ->
                        [ Stripe.stripeApiReadFeed (operation account "GetBalance" []) GotBalance
                        , Stripe.stripeApiReadFeed (operation account "GetPaymentIntents" [ ( "limit", Json.Encode.int 100 ) ]) GotIntents
                        , Stripe.stripeApiReadFeed (operation account "GetCustomers" [ ( "limit", Json.Encode.int 100 ) ]) GotCustomers
                        , Stripe.stripeApiReadFeed (operation account "GetSubscriptions" [ ( "status", Json.Encode.string "all" ), ( "limit", Json.Encode.int 100 ) ]) GotSubscriptions
                        , Stripe.stripeApiReadFeed (operation account "GetRefunds" [ ( "limit", Json.Encode.int 100 ) ]) GotRefunds
                        , Stripe.stripeApiReadFeed (operation account "GetPrices" [ ( "limit", Json.Encode.int 100 ) ]) GotPrices
                        ]

                    _ ->
                        []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        write label id parameters =
            case model.accounts of
                Feed.Ready (account :: _) ->
                    ( { model | outcome = Working label, draft = Closed }, Live.attempt (Ran label) (Stripe.stripeApiWrite (operation account id parameters)) )

                _ ->
                    ( { model | draft = Closed }, Cmd.none )
    in
    case msg of
        GotAccounts value ->
            ( { model | accounts = Feed.decode accountsOf value }, Cmd.none )

        GotBalance value ->
            ( { model | balance = Feed.decode balanceOf value }, Cmd.none )

        GotIntents value ->
            ( { model | intents = Feed.decode (listed intentOf) value }, Cmd.none )

        GotCustomers value ->
            ( { model | customers = Feed.decode (listed customerOf) value }, Cmd.none )

        GotSubscriptions value ->
            ( { model | subscriptions = Feed.decode (listed subscriptionOf) value }, Cmd.none )

        GotRefunds value ->
            ( { model | refunds = Feed.decode (listed refundOf) value }, Cmd.none )

        GotPrices value ->
            ( { model | prices = Feed.decode (listed priceOf) value }, Cmd.none )

        Go place ->
            ( { model | place = place, draft = Closed }, Cmd.none )

        SetFilter filter ->
            ( { model | filter = filter }, Cmd.none )

        Find query ->
            ( { model | query = query }, Cmd.none )

        Edit draft ->
            ( { model | draft = draft }, Cmd.none )

        Type slot typed ->
            ( { model
                | draft =
                    case ( model.draft, slot ) of
                        ( RefundDraft intent fresh, AmountSlot ) ->
                            RefundDraft intent { fresh | amount = typed }

                        ( RefundDraft intent fresh, ReasonSlot ) ->
                            RefundDraft intent { fresh | reason = typed }

                        ( other, _ ) ->
                            other
              }
            , Cmd.none
            )

        Confirm ->
            case model.draft of
                Closed ->
                    ( model, Cmd.none )

                RefundDraft intent typed ->
                    let
                        cents =
                            Maybe.map (\amount -> round (amount * 100)) (String.toFloat (String.trim typed.amount))
                    in
                    write ("Refund " ++ intent.id)
                        "PostRefunds"
                        ([ ( "payment_intent", Json.Encode.string intent.id ) ]
                            ++ Maybe.withDefault [] (Maybe.map (\amount -> [ ( "amount", Json.Encode.int amount ) ]) cents)
                            ++ (if String.isEmpty typed.reason then
                                    []

                                else
                                    [ ( "reason", Json.Encode.string typed.reason ) ]
                               )
                        )

                CancelDraft subscription ->
                    write ("Cancel " ++ subscription.id) "DeleteSubscriptionsSubscriptionExposedId" [ ( "id", Json.Encode.string subscription.id ) ]

                SwitchDraft subscription price ->
                    write ("Switch " ++ subscription.id ++ " to " ++ price)
                        "PostSubscriptionsSubscriptionExposedId"
                        [ ( "id", Json.Encode.string subscription.id )
                        , ( "items", Json.Encode.list identity [ Json.Encode.object [ ( "id", Json.Encode.string subscription.item ), ( "price", Json.Encode.string price ) ] ] )
                        , ( "proration_behavior", Json.Encode.string "create_prorations" )
                        ]

        EndAtPeriodEnd subscription ending ->
            write
                (case ending of
                    EndsAtPeriodEnd ->
                        "Cancel " ++ subscription.id ++ " at period end"

                    Renews ->
                        "Resume " ++ subscription.id
                )
                "PostSubscriptionsSubscriptionExposedId"
                [ ( "id", Json.Encode.string subscription.id )
                , ( "cancel_at_period_end", Json.Encode.bool (ending == EndsAtPeriodEnd) )
                ]

        Ran label (Ok _) ->
            ( { model | outcome = Done label }, Cmd.none )

        Ran label (Err why) ->
            ( { model | outcome = Refused label why }, Cmd.none )


shown : (a -> Widget.Widget Msg) -> Feed.Feed a -> Widget.Widget Msg
shown draw feed =
    case feed of
        Feed.Waiting ->
            Widget.skeleton 4

        Feed.Ready value ->
            draw value

        Feed.Refused error ->
            Widget.notification Widget.Error "Stripe refused" (Json.Encode.encode 0 error)

        Feed.Garbled report ->
            Widget.notification Widget.Error "Unexpected answer from Stripe" report


chargeTag : Int -> Intent -> Widget.Widget Msg
chargeTag refunded intent =
    case intent.charge of
        Paid ->
            if refunded >= intent.amount then
                Widget.tag Widget.Teal "Refunded"

            else if refunded > 0 then
                Widget.tag Widget.Teal "Partially refunded"

            else
                Widget.tag Widget.Green "Succeeded"

        Processing ->
            Widget.tag Widget.Blue "Processing"

        Failed _ ->
            Widget.tag Widget.Red "Failed"

        Voided ->
            Widget.tag Widget.WarmGray "Canceled"

        Waiting status ->
            Widget.tag Widget.Gray status


reasonOf : Intent -> String
reasonOf intent =
    case intent.charge of
        Failed failure ->
            String.join " · " (List.filter (\part -> not (String.isEmpty part)) [ failure.code, failure.decline, failure.message ])

        _ ->
            ""


statusTag : Status -> Widget.Widget Msg
statusTag status =
    case status of
        Active Renews ->
            Widget.tag Widget.Green "Active"

        Active EndsAtPeriodEnd ->
            Widget.tag Widget.Purple "Cancels at period end"

        PastDue ->
            Widget.tag Widget.Red "Past due"

        Ended _ ->
            Widget.tag Widget.WarmGray "Canceled"

        OtherStatus other ->
            Widget.tag Widget.Gray other


plan : Price -> String
plan price =
    (if String.isEmpty price.nickname then
        price.id

     else
        price.nickname
    )
        ++ (if String.isEmpty price.interval then
                ""

            else
                " · " ++ String.fromInt (price.amount // 100) ++ "/" ++ price.interval
           )


duplicates : List Subscription -> List ( String, List Subscription )
duplicates all =
    let
        live =
            List.filter
                (\subscription ->
                    case subscription.status of
                        Active _ ->
                            True

                        PastDue ->
                            True

                        _ ->
                            False
                )
                all

        owners =
            List.foldl
                (\subscription seen ->
                    if List.member subscription.customer seen then
                        seen

                    else
                        seen ++ [ subscription.customer ]
                )
                []
                live
    in
    List.filterMap
        (\owner ->
            let
                theirs =
                    List.filter (\subscription -> subscription.customer == owner) live
            in
            case theirs of
                _ :: _ :: _ ->
                    Just ( owner, theirs )

                _ ->
                    Nothing
        )
        owners


screen : Model -> { tab : String, account : String, body : Widget.Widget Msg }
screen model =
    let
        currency =
            case model.balance of
                Feed.Ready balance ->
                    balance.currency

                _ ->
                    "usd"

        refunds =
            Feed.withDefault [] model.refunds

        customerName id =
            Maybe.withDefault id
                (Maybe.map
                    (\customer ->
                        if String.isEmpty customer.name then
                            customer.email

                        else
                            customer.name
                    )
                    (List.head (List.filter (\customer -> customer.id == id) (Feed.withDefault [] model.customers)))
                )

        customerLink id =
            if String.isEmpty id then
                Widget.muted "—"

            else
                Widget.link (customerName id) (Go (CustomerPage id))

        paymentRows intents =
            List.map
                (\intent ->
                    [ Widget.link (money intent.currency intent.amount) (Go (PaymentPage intent.id))
                    , chargeTag (refundedOf refunds intent.id) intent
                    , Widget.text intent.description
                    , customerLink intent.customer
                    , Widget.muted (date intent.created)
                    , Widget.toned Widget.Danger (reasonOf intent)
                    ]
                )
                intents

        paymentTable intents =
            if List.isEmpty intents then
                Widget.emptyState Widget.NoData "No payments" "Nothing matches this view." []

            else
                Widget.table [ "Amount", "Status", "Description", "Customer", "Date", "Failure reason" ] (paymentRows intents)

        subscriptionRows all =
            List.map
                (\subscription ->
                    [ customerLink subscription.customer
                    , Widget.link (plan subscription.price) (Go (SubscriptionPage subscription.id))
                    , statusTag subscription.status
                    , Widget.muted (date subscription.created)
                    , Widget.muted
                        (case subscription.status of
                            Ended at ->
                                "Canceled " ++ date at

                            Active EndsAtPeriodEnd ->
                                "Ends " ++ date subscription.periodEnd

                            _ ->
                                "Renews " ++ date subscription.periodEnd
                        )
                    , Widget.code subscription.id
                    ]
                )
                all

        subscriptionTable all =
            if List.isEmpty all then
                Widget.emptyState Widget.NoData "No subscriptions" "Nothing matches this view." []

            else
                Widget.table [ "Customer", "Plan", "Status", "Created", "Period", "ID" ] (subscriptionRows all)

        doubled =
            duplicates (Feed.withDefault [] model.subscriptions)

        alerts =
            List.map
                (\( owner, theirs ) ->
                    Widget.notification Widget.Warning
                        (customerName owner ++ " has " ++ String.fromInt (List.length theirs) ++ " live subscriptions")
                        (String.join ", " (List.map (\subscription -> plan subscription.price ++ " created " ++ date subscription.created) theirs))
                )
                doubled

        failed =
            List.filter
                (\intent ->
                    case intent.charge of
                        Failed _ ->
                            True

                        _ ->
                            False
                )
                (Feed.withDefault [] model.intents)

        overview =
            Widget.column
                (alerts
                    ++ [ Widget.dashboard
                            [ shown (\balance -> Widget.tonedMetric Widget.Good "Available" (toFloat balance.available / 100) (symbol balance.currency)) model.balance
                            , shown (\balance -> Widget.tonedMetric Widget.Normal "Pending" (toFloat balance.pending / 100) (symbol balance.currency)) model.balance
                            , shown
                                (\intents ->
                                    Widget.tonedMetric Widget.Normal
                                        "Gross volume"
                                        (toFloat (List.sum (List.map .amount (List.filter (\intent -> intent.charge == Paid) intents))) / 100)
                                        (symbol currency)
                                )
                                model.intents
                            , Widget.tonedMetric
                                (if List.isEmpty failed then
                                    Widget.Good

                                 else
                                    Widget.Danger
                                )
                                "Failed payments"
                                (toFloat (List.length failed))
                                ""
                            ]
                       , Widget.grid
                            [ ( 16, Widget.card "Recent payments" (shown (\intents -> paymentTable (List.take 6 intents)) model.intents) [ Widget.link "All payments" (Go Payments) ] )
                            , ( 16
                              , Widget.card "Failed payments"
                                    (if List.isEmpty failed then
                                        Widget.emptyState Widget.NoData "No failed payments" "Every payment went through." []

                                     else
                                        Widget.structuredList [ "Payment", "Why" ]
                                            (List.map (\intent -> [ Widget.link (money intent.currency intent.amount ++ " · " ++ customerName intent.customer) (Go (PaymentPage intent.id)), Widget.toned Widget.Danger (reasonOf intent) ]) failed)
                                    )
                                    []
                              )
                            ]
                       ]
                )

        filtered intents =
            List.filter
                (\intent ->
                    let
                        refunded =
                            refundedOf refunds intent.id

                        kept =
                            case ( model.filter, intent.charge ) of
                                ( AllPayments, _ ) ->
                                    True

                                ( Succeeded, Paid ) ->
                                    refunded < intent.amount

                                ( FailedOnly, Failed _ ) ->
                                    True

                                ( Refunded, Paid ) ->
                                    refunded > 0

                                _ ->
                                    False

                        found =
                            String.contains (String.toLower model.query) (String.toLower (intent.id ++ " " ++ intent.description ++ " " ++ customerName intent.customer))
                    in
                    kept && found
                )
                intents

        paymentsView =
            Widget.column
                [ Widget.toolbar
                    [ Widget.search "Search payments" Find
                    , Widget.select "Status"
                        [ "All", "Succeeded", "Failed", "Refunded" ]
                        (case model.filter of
                            AllPayments ->
                                "All"

                            Succeeded ->
                                "Succeeded"

                            FailedOnly ->
                                "Failed"

                            Refunded ->
                                "Refunded"
                        )
                        (\picked ->
                            SetFilter
                                (case picked of
                                    "Succeeded" ->
                                        Succeeded

                                    "Failed" ->
                                        FailedOnly

                                    "Refunded" ->
                                        Refunded

                                    _ ->
                                        AllPayments
                                )
                        )
                    ]
                , shown (\intents -> paymentTable (filtered intents)) model.intents
                ]

        paymentPage id =
            shown
                (\intents ->
                    case List.head (List.filter (\intent -> intent.id == id) intents) of
                        Just intent ->
                            let
                                refunded =
                                    refundedOf refunds intent.id

                                left =
                                    intent.amount - refunded

                                theirs =
                                    List.filter (\refund -> refund.intent == intent.id) refunds
                            in
                            Widget.column
                                [ Widget.breadcrumb [ ( "Payments", Go Payments ), ( intent.id, Go (PaymentPage intent.id) ) ]
                                , Widget.line [ Widget.heading (money intent.currency intent.amount), chargeTag refunded intent ]
                                , case intent.charge of
                                    Failed failure ->
                                        Widget.notification Widget.Error ("Payment failed: " ++ failure.code) (failure.message ++ (if String.isEmpty failure.decline then "" else " (" ++ failure.decline ++ ")"))

                                    _ ->
                                        Widget.none
                                , Widget.grid
                                    [ ( 8
                                      , Widget.card "Payment details"
                                            (Widget.keyValueWith
                                                [ ( "ID", Widget.code intent.id )
                                                , ( "Description", Widget.text intent.description )
                                                , ( "Customer", customerLink intent.customer )
                                                , ( "Created", Widget.text (date intent.created) )
                                                , ( "Amount", Widget.text (money intent.currency intent.amount) )
                                                , ( "Refunded", Widget.text (money intent.currency refunded) )
                                                , ( "Subscription"
                                                  , if String.isEmpty intent.subscription then
                                                        Widget.muted "—"

                                                    else
                                                        Widget.link intent.subscription (Go (SubscriptionPage intent.subscription))
                                                  )
                                                ]
                                            )
                                            (case intent.charge of
                                                Paid ->
                                                    if left > 0 then
                                                        [ Widget.tonedButton Widget.Danger "Refund" (Edit (RefundDraft intent { amount = String.fromFloat (toFloat left / 100), reason = "" })) ]

                                                    else
                                                        []

                                                _ ->
                                                    []
                                            )
                                      )
                                    , ( 8
                                      , Widget.card "Refunds"
                                            (if List.isEmpty theirs then
                                                Widget.emptyState Widget.NoData "No refunds" "Refunds of this payment show here." []

                                             else
                                                Widget.timeline (List.map (\refund -> { label = money intent.currency refund.amount ++ " refunded", note = date refund.created ++ " · " ++ refund.reason, step = Widget.Complete }) theirs)
                                            )
                                            []
                                      )
                                    ]
                                ]

                        Nothing ->
                            Widget.emptyState Widget.NotFound "No such payment" id [ Widget.button "All payments" (Go Payments) ]
                )
                model.intents

        isLive subscription =
            case subscription.status of
                Ended _ ->
                    False

                _ ->
                    True

        customersView =
            shown
                (\customers ->
                    Widget.column
                        [ Widget.search "Search customers" Find
                        , Widget.table [ "Customer", "Description", "Subscriptions" ]
                            (List.map
                                (\customer ->
                                    [ Widget.column
                                        [ Widget.link
                                            (if String.isEmpty customer.name then
                                                customer.email

                                             else
                                                customer.name
                                            )
                                            (Go (CustomerPage customer.id))
                                        , Widget.muted customer.email
                                        ]
                                    , Widget.column [ Widget.muted customer.description, Widget.muted ("since " ++ date customer.created) ]
                                    , Widget.text (String.fromInt (List.length (List.filter (\subscription -> subscription.customer == customer.id && isLive subscription) (Feed.withDefault [] model.subscriptions))))
                                    ]
                                )
                                (List.filter (\customer -> String.contains (String.toLower model.query) (String.toLower (customer.name ++ " " ++ customer.email ++ " " ++ customer.description))) customers)
                            )
                        ]
                )
                model.customers

        customerPage id =
            shown
                (\customers ->
                    case List.head (List.filter (\customer -> customer.id == id) customers) of
                        Just customer ->
                            let
                                theirs =
                                    List.filter (\subscription -> subscription.customer == id) (Feed.withDefault [] model.subscriptions)

                                paid =
                                    List.filter (\intent -> intent.customer == id) (Feed.withDefault [] model.intents)
                            in
                            Widget.column
                                ([ Widget.breadcrumb [ ( "Customers", Go Customers ), ( customer.name, Go (CustomerPage id) ) ] ]
                                    ++ List.map (\( _, doubles ) -> Widget.notification Widget.Warning "More than one live subscription" (String.join ", " (List.map .id doubles))) (List.filter (\( owner, _ ) -> owner == id) doubled)
                                    ++ [ Widget.grid
                                            [ ( 5
                                              , Widget.card customer.name
                                                    (Widget.keyValueWith
                                                        [ ( "ID", Widget.code customer.id )
                                                        , ( "Email", Widget.text customer.email )
                                                        , ( "Description", Widget.text customer.description )
                                                        , ( "Customer since", Widget.text (date customer.created) )
                                                        , ( "Standing"
                                                          , case customer.standing of
                                                                InGoodStanding ->
                                                                    Widget.tag Widget.Green "In good standing"

                                                                Delinquent ->
                                                                    Widget.tag Widget.Red "Delinquent"
                                                          )
                                                        ]
                                                    )
                                                    []
                                              )
                                            , ( 11
                                              , Widget.column
                                                    [ Widget.card "Subscriptions" (subscriptionTable theirs) []
                                                    , Widget.card "Payments" (paymentTable paid) []
                                                    ]
                                              )
                                            ]
                                       ]
                                )

                        Nothing ->
                            Widget.emptyState Widget.NotFound "No such customer" id [ Widget.button "All customers" (Go Customers) ]
                )
                model.customers

        subscriptionsView =
            shown
                (\all ->
                    Widget.column
                        (alerts
                            ++ [ Widget.tabs
                                    [ ( "Active", subscriptionTable (List.filter isLive all) )
                                    , ( "Canceled", subscriptionTable (List.filter (\subscription -> not (isLive subscription)) all) )
                                    , ( "All", subscriptionTable all )
                                    ]
                               ]
                        )
                )
                model.subscriptions

        subscriptionPage id =
            shown
                (\all ->
                    case List.head (List.filter (\subscription -> subscription.id == id) all) of
                        Just subscription ->
                            let
                                paid =
                                    List.filter (\intent -> intent.subscription == id) (Feed.withDefault [] model.intents)

                                actions =
                                    case subscription.status of
                                        Ended _ ->
                                            []

                                        Active EndsAtPeriodEnd ->
                                            [ Widget.button "Resume" (EndAtPeriodEnd subscription Renews)
                                            , Widget.tonedButton Widget.Danger "Cancel now" (Edit (CancelDraft subscription))
                                            ]

                                        _ ->
                                            [ Widget.button "Switch plan" (Edit (SwitchDraft subscription subscription.price.id))
                                            , Widget.button "Cancel at period end" (EndAtPeriodEnd subscription EndsAtPeriodEnd)
                                            , Widget.tonedButton Widget.Danger "Cancel now" (Edit (CancelDraft subscription))
                                            ]
                            in
                            Widget.column
                                [ Widget.breadcrumb [ ( "Subscriptions", Go Subscriptions ), ( subscription.id, Go (SubscriptionPage id) ) ]
                                , Widget.line [ Widget.heading (customerName subscription.customer ++ " · " ++ plan subscription.price), statusTag subscription.status ]
                                , Widget.grid
                                    [ ( 8
                                      , Widget.card "Subscription"
                                            (Widget.keyValueWith
                                                [ ( "ID", Widget.code subscription.id )
                                                , ( "Customer", customerLink subscription.customer )
                                                , ( "Price", Widget.code subscription.price.id )
                                                , ( "Amount", Widget.text (money currency subscription.price.amount ++ " / " ++ subscription.price.interval) )
                                                , ( "Created", Widget.text (date subscription.created) )
                                                , ( "Current period ends", Widget.text (date subscription.periodEnd) )
                                                ]
                                            )
                                            actions
                                      )
                                    , ( 8, Widget.card "Payments" (paymentTable paid) [] )
                                    ]
                                ]

                        Nothing ->
                            Widget.emptyState Widget.NotFound "No such subscription" id [ Widget.button "All subscriptions" (Go Subscriptions) ]
                )
                model.subscriptions

        outcome =
            case model.outcome of
                Quiet ->
                    []

                Working label ->
                    [ Widget.loading Widget.Active (label ++ "…") ]

                Done label ->
                    [ Widget.notification Widget.Success label "Done in Stripe" ]

                Refused label why ->
                    [ Widget.notification Widget.Error (label ++ " did not happen") why ]

        dialog =
            case model.draft of
                Closed ->
                    []

                RefundDraft intent typed ->
                    [ Widget.dangerDialog
                        { title = "Refund " ++ money intent.currency intent.amount ++ " to " ++ customerName intent.customer
                        , open = Widget.On
                        , body =
                            Widget.column
                                [ Widget.textInput "Amount" typed.amount (Type AmountSlot)
                                , Widget.dropdown "Reason" [ "duplicate", "fraudulent", "requested_by_customer" ] typed.reason (Type ReasonSlot)
                                , Widget.muted "Refunds take 5 to 10 days to appear on the customer's statement."
                                ]
                        , confirm = "Refund"
                        , onConfirm = Confirm
                        , onClose = Edit Closed
                        }
                    ]

                CancelDraft subscription ->
                    [ Widget.dangerDialog
                        { title = "Cancel " ++ plan subscription.price ++ " for " ++ customerName subscription.customer ++ "?"
                        , open = Widget.On
                        , body = Widget.text "The subscription ends now and the customer is not charged again."
                        , confirm = "Cancel subscription"
                        , onConfirm = Confirm
                        , onClose = Edit Closed
                        }
                    ]

                SwitchDraft subscription price ->
                    [ Widget.dialog
                        { title = "Switch the plan of " ++ customerName subscription.customer
                        , open = Widget.On
                        , body =
                            Widget.dropdown "Price"
                                (List.map .id (Feed.withDefault [] model.prices))
                                price
                                (\picked -> Edit (SwitchDraft subscription picked))
                        , confirm = "Switch"
                        , onConfirm = Confirm
                        , onClose = Edit Closed
                        }
                    ]

        account =
            case model.accounts of
                Feed.Ready (first :: _) ->
                    first.name
                        ++ " · "
                        ++ first.context
                        ++ (case first.mode of
                                Live ->
                                    " · live"

                                Sandbox ->
                                    " · sandbox"
                           )

                _ ->
                    "Connecting…"

        tab =
            case model.place of
                Home ->
                    "Home"

                Payments ->
                    "Payments"

                PaymentPage _ ->
                    "Payments"

                Customers ->
                    "Customers"

                CustomerPage _ ->
                    "Customers"

                Subscriptions ->
                    "Subscriptions"

                SubscriptionPage _ ->
                    "Subscriptions"

        body =
            case model.place of
                Home ->
                    overview

                Payments ->
                    paymentsView

                PaymentPage id ->
                    paymentPage id

                Customers ->
                    customersView

                CustomerPage id ->
                    customerPage id

                Subscriptions ->
                    subscriptionsView

                SubscriptionPage id ->
                    subscriptionPage id
    in
    { tab = tab, account = account, body = Widget.column (outcome ++ dialog ++ [ body ]) }


view : Model -> Widget.Widget Msg
view model =
    let
        drawn =
            screen model
    in
    Widget.screen "Stripe"
        (Widget.page
            { title = drawn.tab
            , subtitle = "Stripe · " ++ drawn.account
            , actions = []
            , body =
                Widget.column
                    [ Widget.toolbar
                        (List.map
                            (\( label, place ) ->
                                if label == drawn.tab then
                                    Widget.tonedButton Widget.Accent label (Go place)

                                else
                                    Widget.tonedButton Widget.Muted label (Go place)
                            )
                            [ ( "Home", Home ), ( "Payments", Payments ), ( "Customers", Customers ), ( "Subscriptions", Subscriptions ) ]
                        )
                    , drawn.body
                    ]
            }
        )
