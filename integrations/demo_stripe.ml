open Jsonkit.Primitives

module Wire = struct
  type listing = {
    object_ : string; [@key "object"]
    data : Derived.Foreign.t;
    has_more : bool;
    url : string;
  }
  [@@deriving to_json]

  type recurring = {
    interval : string;
    interval_count : int;
  }
  [@@deriving to_json]

  type customer = {
    id : string;
    object_ : string; [@key "object"]
    balance : int;
    created : int;
    currency : string;
    delinquent : bool;
    description : string;
    email : string;
    livemode : bool;
    metadata : Derived.Foreign.t;
    name : string;
  }
  [@@deriving to_json]

  type subscription = {
    id : string;
    object_ : string; [@key "object"]
    cancel_at_period_end : bool;
    cancel_at : Derived.Foreign.t;
    canceled_at : Derived.Foreign.t;
    created : int;
    currency : string;
    customer : string;
    items : Derived.Foreign.t;
    livemode : bool;
    metadata : Derived.Foreign.t;
    start_date : int;
    status : string;
  }
  [@@deriving to_json]

  type subscription_item = {
    id : string;
    object_ : string; [@key "object"]
    current_period_end : int;
    current_period_start : int;
    price : Derived.Foreign.t;
    quantity : int;
  }
  [@@deriving to_json]

  type payment = {
    id : string;
    object_ : string; [@key "object"]
    amount : int;
    amount_received : int;
    canceled_at : Derived.Foreign.t;
    created : int;
    currency : string;
    customer : string;
    description : string;
    last_payment_error : Derived.Foreign.t;
    latest_charge : Derived.Foreign.t;
    livemode : bool;
    metadata : Derived.Foreign.t;
    payment_method_types : Derived.Foreign.t;
    status : string;
  }
  [@@deriving to_json]

  type refund = {
    id : string;
    object_ : string; [@key "object"]
    amount : int;
    charge : string;
    created : int;
    currency : string;
    payment_intent : string;
    reason : Derived.Foreign.t;
    status : string;
  }
  [@@deriving to_json]

  type balance_sources = {
    card : int;
  }
  [@@deriving to_json]

  type balance = {
    object_ : string; [@key "object"]
    available : Derived.Foreign.t;
    livemode : bool;
    pending : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type accounts = {
    accounts : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type account = {
    stripe_context : string;
    livemode : bool;
    name : string;
  }
  [@@deriving to_json]

  type api_search = {
    openapi_spec_version : string;
    data : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type endpoint = {
    id : string;
    method_ : string; [@key "method"]
    path : string;
    summary : string;
  }
  [@@deriving to_json]

  type api_parameter = {
    type_ : string; [@key "type"]
    required : bool;
  }
  [@@deriving to_json]

  type parameters = {
    path : Derived.Foreign.t;
    query : Derived.Foreign.t;
    body : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type path_id = {
    type_ : string; [@key "type"]
    required : bool;
  }
  [@@deriving to_json]

  type price = {
    id : string;
    object_ : string; [@key "object"]
    active : bool;
    currency : string;
    nickname : string;
    product : string;
    recurring : recurring;
    type_ : string; [@key "type"]
    unit_amount : int;
  }
  [@@deriving to_json]

  type balance_amount = {
    amount : int;
    currency : string;
    source_types : balance_sources;
  }
  [@@deriving to_json]

  type endpoint_details = {
    id : string;
    method_ : string; [@key "method"]
    path : string;
    summary : string;
    parameters : parameters;
  }
  [@@deriving to_json]

  type path_parameters = {
    id : path_id;
  }
  [@@deriving to_json]
  type payment_error = {
    code : string;
    message : string;
    kind : string; [@key "type"]
    decline_code : string option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type payment_metadata = { subscription : string option [@option] [@drop_default] } [@@deriving to_json]

  module Read = struct
    open Derived.Lenient

    type arguments = {
      stripe_context : string option; [@option]
      livemode : bool option; [@option]
      parameters : Derived.Foreign.t option; [@option]
    }
    [@@deriving of_json]
    type item = { price : string option [@option] } [@@deriving of_json]
    type parameters = {
      limit : int option; [@option]
      amount : int option; [@option]
      items : Derived.Foreign.t list option; [@option]
      cancel_at_period_end : bool option; [@option]
    }
    [@@deriving of_json]
  end

end

(** A refund made in this session. *)
type refund = { id : string; intent : string; amount : int; reason : string; created : int }

(** One Stripe API operation the demo answers, with its query and body parameters. *)
type operation = { id : string; meth : string; path : string; summary : string; query : (string * string) list; body : (string * string) list }

let tools (world : World.Stripe.t) =
  let subscriptions = ref world.subscriptions in
  let refunds = ref [] in
  let now () = int_of_float (Unix.time ()) in
  let contains text word =
    let text = String.lowercase_ascii text and n = String.length word in
    let rec at i = i + n <= String.length text && (String.sub text i n = word || at (i + 1)) in
    at 0
  in
  let failure code id text = { Tool.code; id = Tool.Named id; text } in
  let list url data = (Wire.listing_to_json {
      object_ = "list";
      data = Derived.Foreign.taken (`List data);
      has_more = false;
      url = url;
    } :> Yojson.Safe.t) in
  let price_of id = List.find_opt (fun (price : World.Stripe.price) -> price.id = id) world.prices in
  let price_json (price : World.Stripe.price) =
    (Wire.price_to_json {
        id = price.id;
        object_ = "price";
        active = true;
        currency = world.currency;
        nickname = price.nickname;
        product = price.product;
        recurring = {
          interval = (match price.interval with `Month -> "month" | `Year -> "year");
          interval_count = 1;
        };
        type_ = "recurring";
        unit_amount = price.amount;
      } :> Yojson.Safe.t)
  in
  let customer_json (customer : World.Stripe.customer) =
    (Wire.customer_to_json {
        id = customer.id;
        object_ = "customer";
        balance = 0;
        created = customer.created;
        currency = world.currency;
        delinquent = (List.exists (fun (s : World.Stripe.subscription) -> s.customer = customer.id && s.standing = World.Stripe.Past_due) !subscriptions);
        description = customer.description;
        email = customer.email;
        livemode = false;
        metadata = Derived.Foreign.taken Derived.no_fields;
        name = customer.name;
      } :> Yojson.Safe.t)
  in
  let subscription_json (subscription : World.Stripe.subscription) =
    let status, ending, canceled =
      match subscription.standing with
      | World.Stripe.Active `Renews -> ("active", false, `Null)
      | Active `Ends_at_period_end -> ("active", true, `Null)
      | Past_due -> ("past_due", false, `Null)
      | Canceled at -> ("canceled", false, `Int at)
    in
    (Wire.subscription_to_json {
        id = subscription.id;
        object_ = "subscription";
        cancel_at_period_end = ending;
        cancel_at = Derived.Foreign.taken (if ending then `Int subscription.period_end else `Null);
        canceled_at = Derived.Foreign.taken (canceled);
        created = subscription.created;
        currency = world.currency;
        customer = subscription.customer;
        items = Derived.Foreign.taken (list
            ("/v1/subscription_items?subscription=" ^ subscription.id)
            [
              (Wire.subscription_item_to_json {
                  id = subscription.item;
                  object_ = "subscription_item";
                  current_period_end = subscription.period_end;
                  current_period_start = (subscription.period_end - match Option.map (fun (p : World.Stripe.price) -> p.interval) (price_of subscription.price) with Some `Year -> 31_536_000 | Some `Month | None -> 2_592_000);
                  price = Derived.Foreign.taken (Option.fold ~none:(`String subscription.price) ~some:price_json (price_of subscription.price));
                  quantity = 1;
                } :> Yojson.Safe.t);
            ]);
        livemode = false;
        metadata = Derived.Foreign.taken Derived.no_fields;
        start_date = subscription.created;
        status = status;
      } :> Yojson.Safe.t)
  in
  let refunded id = List.fold_left (fun sum (refund : refund) -> if refund.intent = id then sum + refund.amount else sum) 0 !refunds in
  let intent_json (intent : World.Stripe.intent) =
    let status, error =
      match intent.outcome with
      | World.Stripe.Succeeded -> ("succeeded", `Null)
      | Processing -> ("processing", `Null)
      | Canceled -> ("canceled", `Null)
      | Failed { code; decline_code; message } ->
          ( "requires_payment_method",
            (Wire.payment_error_to_json
               { code; message; kind = (if decline_code = "" then "invalid_request_error" else "card_error");
                 decline_code = (if decline_code = "" then None else Some decline_code) }
              :> Yojson.Safe.t) )
    in
    (Wire.payment_to_json {
        id = intent.id;
        object_ = "payment_intent";
        amount = intent.amount;
        amount_received = (if intent.outcome = World.Stripe.Succeeded then intent.amount else 0);
        canceled_at = Derived.Foreign.taken (if intent.outcome = World.Stripe.Canceled then `Int (intent.created + 3_600) else `Null);
        created = intent.created;
        currency = world.currency;
        customer = intent.customer;
        description = intent.description;
        last_payment_error = Derived.Foreign.taken (error);
        latest_charge = Derived.Foreign.taken (if intent.outcome = World.Stripe.Succeeded then `String ("ch_" ^ String.sub intent.id 3 (String.length intent.id - 3)) else `Null);
        livemode = false;
        metadata = Derived.Foreign.of_json (Wire.payment_metadata_to_json { subscription = (if intent.subscription = "" then None else Some intent.subscription) });
        payment_method_types = Derived.Foreign.taken (`List [ `String "card" ]);
        status = status;
      } :> Yojson.Safe.t)
  in
  let refund_json (refund : refund) =
    (Wire.refund_to_json {
        id = refund.id;
        object_ = "refund";
        amount = refund.amount;
        charge = ("ch_" ^ String.sub refund.intent 3 (String.length refund.intent - 3));
        created = refund.created;
        currency = world.currency;
        payment_intent = refund.intent;
        reason = Derived.Foreign.taken (if refund.reason = "" then `Null else `String refund.reason);
        status = "succeeded";
      } :> Yojson.Safe.t)
  in
  let operations =
    [
      { id = "GetBalance"; meth = "GET"; path = "/v1/balance"; summary = "Retrieve balance"; query = []; body = [] };
      { id = "GetCustomers"; meth = "GET"; path = "/v1/customers"; summary = "List all customers"; query = [ ("email", "string"); ("limit", "integer") ]; body = [] };
      { id = "GetCustomersCustomer"; meth = "GET"; path = "/v1/customers/{id}"; summary = "Retrieve a customer"; query = []; body = [] };
      { id = "GetPaymentIntents"; meth = "GET"; path = "/v1/payment_intents"; summary = "List all PaymentIntents"; query = [ ("customer", "string"); ("limit", "integer") ]; body = [] };
      { id = "GetPaymentIntentsIntent"; meth = "GET"; path = "/v1/payment_intents/{id}"; summary = "Retrieve a PaymentIntent"; query = []; body = [] };
      { id = "GetSubscriptions"; meth = "GET"; path = "/v1/subscriptions"; summary = "List subscriptions"; query = [ ("customer", "string"); ("price", "string"); ("status", "string"); ("limit", "integer") ]; body = [] };
      { id = "GetSubscriptionsSubscriptionExposedId"; meth = "GET"; path = "/v1/subscriptions/{id}"; summary = "Retrieve a subscription"; query = []; body = [] };
      { id = "GetRefunds"; meth = "GET"; path = "/v1/refunds"; summary = "List all refunds"; query = [ ("payment_intent", "string"); ("limit", "integer") ]; body = [] };
      { id = "GetPrices"; meth = "GET"; path = "/v1/prices"; summary = "List all prices"; query = [ ("limit", "integer") ]; body = [] };
      { id = "PostRefunds"; meth = "POST"; path = "/v1/refunds"; summary = "Create refund"; query = []; body = [ ("payment_intent", "string"); ("amount", "integer"); ("reason", "string") ] };
      { id = "PostSubscriptionsSubscriptionExposedId"; meth = "POST"; path = "/v1/subscriptions/{id}"; summary = "Update a subscription"; query = []; body = [ ("cancel_at_period_end", "boolean"); ("items", "array"); ("proration_behavior", "string") ] };
      { id = "DeleteSubscriptionsSubscriptionExposedId"; meth = "DELETE"; path = "/v1/subscriptions/{id}"; summary = "Cancel a subscription"; query = []; body = [ ("invoice_now", "boolean"); ("prorate", "boolean") ] };
    ]
  in
  let input arguments =
    Result.value ~default:{ Wire.Read.stripe_context = None; livemode = None; parameters = None }
      (Derived.read Wire.Read.arguments_of_json arguments)
  in
  let parameters_of json =
    Result.value ~default:{ Wire.Read.limit = None; amount = None; items = None; cancel_at_period_end = None }
      (Derived.read Wire.Read.parameters_of_json json)
  in
  let account arguments =
    let given = input arguments in
    match (given.stripe_context, given.livemode) with
    | None, _ -> Error (failure "missing_argument" "stripe_context" "Missing argument stripe_context; call list_available_accounts_or_orgs first")
    | Some context, _ when context <> world.account -> Error (failure "unknown_account" context ("No account " ^ context ^ " in this session"))
    | Some _, Some false -> Ok ()
    | Some _, Some true -> Error (failure "livemode_mismatch" world.account "The account is a sandbox: pass livemode false")
    | Some _, _ -> Error (failure "missing_argument" "livemode" "Missing argument livemode")
  in
  let parameter parameters names = List.find_map (fun name -> By_fields.text parameters name) names in
  let path parameters names thing =
    Option.to_result ~none:(failure "parameter_missing" (List.hd names) ("Missing path parameter " ^ List.hd names ^ " of the " ^ thing)) (parameter parameters ("id" :: names))
  in
  let limited parameters items = List.filteri (fun i _ -> i < Option.value ~default:10 (parameters_of parameters).limit) items in
  let subscription_by id = Option.to_result ~none:(failure "resource_missing" id ("No such subscription: '" ^ id ^ "'")) (List.find_opt (fun (s : World.Stripe.subscription) -> s.id = id) !subscriptions) in
  let intent_by id = Option.to_result ~none:(failure "resource_missing" id ("No such payment_intent: '" ^ id ^ "'")) (List.find_opt (fun (i : World.Stripe.intent) -> i.id = id) world.intents) in
  let replaced (subscription : World.Stripe.subscription) = subscriptions := List.map (fun (other : World.Stripe.subscription) -> if other.id = subscription.id then subscription else other) !subscriptions in
  let read operation parameters =
    match operation with
    | "GetBalance" ->
        let back = List.fold_left (fun sum (refund : refund) -> sum + refund.amount) 0 !refunds in
        let money amount = `List [ (Wire.balance_amount_to_json {
            amount = amount;
            currency = world.currency;
            source_types = {
              card = amount;
            };
          } :> Yojson.Safe.t) ] in
        Ok (Wire.balance_to_json {
            object_ = "balance";
            available = Derived.Foreign.taken (money (world.available - back));
            livemode = false;
            pending = Derived.Foreign.taken (money world.pending);
          } :> Yojson.Safe.t)
    | "GetCustomers" ->
        let email = parameter parameters [ "email" ] in
        Ok
          (list "/v1/customers"
             (limited parameters
                (List.map customer_json (List.filter (fun (c : World.Stripe.customer) -> Option.fold ~none:true ~some:(fun email -> email = c.email) email) world.customers))))
    | "GetCustomersCustomer" ->
        Result.bind (path parameters [ "customer" ] "customer") (fun id ->
            Option.to_result ~none:(failure "resource_missing" id ("No such customer: '" ^ id ^ "'"))
              (Option.map customer_json (List.find_opt (fun (c : World.Stripe.customer) -> c.id = id) world.customers)))
    | "GetPaymentIntents" ->
        let customer = parameter parameters [ "customer" ] in
        Ok
          (list "/v1/payment_intents"
             (limited parameters
                (List.map intent_json (List.filter (fun (i : World.Stripe.intent) -> Option.fold ~none:true ~some:(fun c -> c = i.customer) customer) world.intents))))
    | "GetPaymentIntentsIntent" -> Result.bind (path parameters [ "intent" ] "payment intent") (fun id -> Result.map intent_json (intent_by id))
    | "GetSubscriptions" ->
        let customer = parameter parameters [ "customer" ] and price = parameter parameters [ "price" ] and status = parameter parameters [ "status" ] in
        let keeps (s : World.Stripe.subscription) =
          Option.fold ~none:true ~some:(fun c -> c = s.customer) customer
          && Option.fold ~none:true ~some:(fun p -> p = s.price) price
          &&
          match (status, s.standing) with
          | Some "all", _ -> true
          | (None | Some "active"), Active _ -> true
          | None, Past_due -> true
          | Some "past_due", Past_due -> true
          | Some "canceled", Canceled _ -> true
          | Some "ended", Canceled _ -> true
          | _ -> false
        in
        Ok (list "/v1/subscriptions" (limited parameters (List.map subscription_json (List.filter keeps !subscriptions))))
    | "GetSubscriptionsSubscriptionExposedId" ->
        Result.bind (path parameters [ "subscription_exposed_id"; "subscription" ] "subscription") (fun id -> Result.map subscription_json (subscription_by id))
    | "GetRefunds" ->
        let intent = parameter parameters [ "payment_intent" ] in
        Ok
          (list "/v1/refunds"
             (limited parameters (List.map refund_json (List.filter (fun (refund : refund) -> Option.fold ~none:true ~some:(fun wanted -> wanted = refund.intent) intent) !refunds))))
    | "GetPrices" -> Ok (list "/v1/prices" (limited parameters (List.map price_json world.prices)))
    | other -> Error (failure "unknown_operation" other ("Operation '" ^ other ^ "' is not available. Use stripe_api_search to find available operations."))
  in
  let write operation parameters =
    match operation with
    | "PostRefunds" ->
        Result.bind
          (Option.to_result ~none:(failure "parameter_missing" "payment_intent" "Missing payment_intent or charge") (parameter parameters [ "payment_intent" ]))
          (fun id ->
            Result.bind (intent_by id) (fun (intent : World.Stripe.intent) ->
                let left = intent.amount - refunded id in
                let amount = Option.value ~default:left (parameters_of parameters).amount in
                match intent.outcome with
                | World.Stripe.Succeeded when left = 0 -> Error (failure "charge_already_refunded" id ("Charge for " ^ id ^ " has already been refunded."))
                | Succeeded when amount < 1 || amount > left ->
                    Error (failure "amount_too_large" id (Printf.sprintf "Refund amount (%d) is greater than unrefunded amount on charge (%d)" amount left))
                | Succeeded ->
                    let refund =
                      { id = Printf.sprintf "re_3OdTRf%02d" (List.length !refunds + 1); intent = id; amount; reason = Option.value ~default:"" (parameter parameters [ "reason" ]); created = now () }
                    in
                    refunds := refund :: !refunds;
                    Ok (refund_json refund)
                | Processing | Failed _ | Canceled ->
                    Error (failure "charge_not_refundable" id ("PaymentIntent " ^ id ^ " has no successful charge to refund."))))
    | "PostSubscriptionsSubscriptionExposedId" ->
        Result.bind (path parameters [ "subscription_exposed_id"; "subscription" ] "subscription") (fun id ->
            Result.bind (subscription_by id) (fun (subscription : World.Stripe.subscription) ->
                let price =
                  match (parameters_of parameters).items with
                  | Some (item :: _) ->
                      Option.value ~default:subscription.price
                        (Option.bind (Result.to_option (Derived.Foreign.read Wire.Read.item_of_json item)) (fun item -> item.price))
                  | _ -> subscription.price
                in
                match (subscription.standing, price_of price, (parameters_of parameters).cancel_at_period_end) with
                | Canceled _, _, _ -> Error (failure "subscription_canceled" id "A canceled subscription can only update its cancellation_details and metadata.")
                | _, None, _ -> Error (failure "resource_missing" price ("No such price: '" ^ price ^ "'"))
                | standing, Some _, ending ->
                    let standing =
                      match (standing, ending) with
                      | Active _, Some true -> World.Stripe.Active `Ends_at_period_end
                      | Active _, Some false -> Active `Renews
                      | other, _ -> other
                    in
                    let changed = { subscription with price; standing } in
                    replaced changed;
                    Ok (subscription_json changed)))
    | "DeleteSubscriptionsSubscriptionExposedId" ->
        Result.bind (path parameters [ "subscription_exposed_id"; "subscription" ] "subscription") (fun id ->
            Result.bind (subscription_by id) (fun (subscription : World.Stripe.subscription) ->
                match subscription.standing with
                | Canceled _ -> Error (failure "resource_missing" id ("No such subscription: '" ^ id ^ "'; it is already canceled"))
                | Active _ | Past_due ->
                    let changed = { subscription with standing = World.Stripe.Canceled (now ()) } in
                    replaced changed;
                    Ok (subscription_json changed)))
    | other -> Error (failure "unknown_operation" other ("Operation '" ^ other ^ "' is not available. Use stripe_api_search to find available operations."))
  in
  let context_fields =
    [
      By_fields.required "stripe_context" `String "The account to target for this request. Use the stripe_context value returned by list_available_accounts_or_orgs.";
      By_fields.required "livemode" `Boolean "Whether to operate in livemode (true) or test mode/ sandbox (false). Must match the livemode of the stripe_context account.";
    ]
  in
  let operation_fields =
    [
      By_fields.required "stripe_api_operation_id" `String "The operation ID to execute, e.g. GetPaymentIntents or PostRefunds";
      By_fields.required "parameters" `Object "Parameters for the API call: path parameters (e.g. id for /v1/customers/{id}), query parameters and body parameters";
    ]
  in
  let call kind run arguments =
    Result.bind (account arguments) (fun () ->
        Result.bind (By_fields.given arguments "stripe_api_operation_id") (fun operation ->
            match List.find_opt (fun (known : operation) -> known.id = operation) operations with
            | Some { meth = "GET"; _ } when kind = `Write -> Error (failure "read_operation" operation "Use stripe_api_read for GET operations")
            | Some { meth = "POST" | "DELETE"; _ } when kind = `Read -> Error (failure "write_operation" operation "Use stripe_api_write for POST, PATCH, PUT and DELETE operations")
            | _ -> run operation (Option.fold ~none:Derived.no_fields ~some:Derived.Foreign.given (input arguments).parameters)))
  in
  [
    {
      By_fields.name = "list_available_accounts_or_orgs";
      about = "Lists all Stripe accounts in this session with their stripe_context and livemode values. Call this first.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (Wire.accounts_to_json {
          accounts = Derived.Foreign.taken (`List [ (Wire.account_to_json {
          stripe_context = world.account;
          livemode = false;
          name = world.name;
        } :> Yojson.Safe.t) ]);
        } :> Yojson.Safe.t));
    };
    {
      name = "stripe_api_search";
      about = "Search for Stripe API operations by intent and resource.";
      access = Tool.Reads;
      fields = [ By_fields.required "intent" `String "The intent of the operation, e.g. list, refund"; By_fields.required "resource" `String "Target resource, e.g. customer"; By_fields.optional "limit" `Integer "Maximum number of results (default 5)" ] @ context_fields;
      run =
        (fun arguments ->
          Result.bind (account arguments) (fun () ->
              let words key =
                List.map
                  (fun word -> if String.ends_with ~suffix:"s" word then String.sub word 0 (String.length word - 1) else word)
                  (List.filter (fun w -> String.length w > 2) (String.split_on_char ' ' (String.lowercase_ascii (Option.value ~default:"" (By_fields.text arguments key)))))
              in
              let about (known : operation) = known.path ^ " " ^ known.summary in
              let matching (known : operation) = List.exists (fun word -> contains (about known) word) (words "resource") in
              let intended (known : operation) = List.exists (fun word -> contains (about known) word) (words "intent") in
              let hits = List.filter (fun known -> matching known && intended known) operations @ List.filter (fun known -> matching known && not (intended known)) operations in
              Ok
                (Wire.api_search_to_json {
                    openapi_spec_version = "2026-08-26.preview";
                    data = Derived.Foreign.taken (`List
                         (List.filteri
                            (fun i _ -> i < By_fields.number arguments "limit" ~default:5)
                            (List.map (fun (known : operation) -> (Wire.endpoint_to_json {
                                id = known.id;
                                method_ = known.meth;
                                path = known.path;
                                summary = known.summary;
                              } :> Yojson.Safe.t)) hits)));
                  } :> Yojson.Safe.t)));
    };
    {
      name = "stripe_api_details";
      about = "Parameters of one Stripe API operation.";
      access = Tool.Reads;
      fields = By_fields.required "stripe_api_operation_id" `String "The operation ID, e.g. GetPaymentIntents" :: context_fields;
      run =
        (fun arguments ->
          Result.bind (account arguments) (fun () ->
              Result.bind (By_fields.given arguments "stripe_api_operation_id") (fun wanted ->
                  Option.to_result ~none:(failure "unknown_operation" wanted ("Operation '" ^ wanted ^ "' is not available."))
                    (Option.map
                       (fun { id; meth; path; summary; query; body } ->
                         let described params =
                           Derived.Keyed.to_json Wire.api_parameter_to_json
                             (Keyed (List.map (fun (name, type_) -> (name, ({ type_; required = false } : Wire.api_parameter))) params))
                         in
                         (Wire.endpoint_details_to_json {
                             id = id;
                             method_ = meth;
                             path = path;
                             summary = summary;
                             parameters = {
                               path = Derived.Foreign.taken (if String.ends_with ~suffix:"{id}" path then (Wire.path_parameters_to_json {
                                       id = {
                                         type_ = "string";
                                         required = true;
                                       };
                                     } :> Yojson.Safe.t) else Derived.no_fields);
                               query = Derived.Foreign.of_json (described query);
                               body = Derived.Foreign.of_json (described body);
                             };
                           } :> Yojson.Safe.t))
                       (List.find_opt (fun (known : operation) -> known.id = wanted) operations)))));
    };
    {
      name = "stripe_api_read";
      about = "Read data with any Stripe API GET operation, by operation ID, with path and query parameters. Monetary values are in the smallest currency unit.";
      access = Tool.Reads;
      fields = operation_fields @ context_fields;
      run = call `Read read;
    };
    {
      name = "stripe_api_write";
      about = "Write data with any Stripe API POST, PATCH, PUT or DELETE operation, by operation ID, with path and body parameters.";
      access = Tool.Changes;
      fields = operation_fields @ context_fields @ [ By_fields.optional "human_confirmation" `Object "{approval_token} when a previous call returned needs_confirmation" ];
      run = call `Write write;
    };
  ]
