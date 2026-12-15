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
  let failure code id text = { Tool.code; id = `String id; text } in
  let list url data = `Assoc [ ("object", `String "list"); ("data", `List data); ("has_more", `Bool false); ("url", `String url) ] in
  let price_of id = List.find_opt (fun (price : World.Stripe.price) -> price.id = id) world.prices in
  let price_json (price : World.Stripe.price) =
    `Assoc
      [
        ("id", `String price.id);
        ("object", `String "price");
        ("active", `Bool true);
        ("currency", `String world.currency);
        ("nickname", `String price.nickname);
        ("product", `String price.product);
        ("recurring", `Assoc [ ("interval", `String (match price.interval with `Month -> "month" | `Year -> "year")); ("interval_count", `Int 1) ]);
        ("type", `String "recurring");
        ("unit_amount", `Int price.amount);
      ]
  in
  let customer_json (customer : World.Stripe.customer) =
    `Assoc
      [
        ("id", `String customer.id);
        ("object", `String "customer");
        ("balance", `Int 0);
        ("created", `Int customer.created);
        ("currency", `String world.currency);
        ("delinquent", `Bool (List.exists (fun (s : World.Stripe.subscription) -> s.customer = customer.id && s.standing = World.Stripe.Past_due) !subscriptions));
        ("description", `String customer.description);
        ("email", `String customer.email);
        ("livemode", `Bool false);
        ("metadata", `Assoc []);
        ("name", `String customer.name);
      ]
  in
  let subscription_json (subscription : World.Stripe.subscription) =
    let status, ending, canceled =
      match subscription.standing with
      | World.Stripe.Active `Renews -> ("active", false, `Null)
      | Active `Ends_at_period_end -> ("active", true, `Null)
      | Past_due -> ("past_due", false, `Null)
      | Canceled at -> ("canceled", false, `Int at)
    in
    `Assoc
      [
        ("id", `String subscription.id);
        ("object", `String "subscription");
        ("cancel_at_period_end", `Bool ending);
        ("cancel_at", if ending then `Int subscription.period_end else `Null);
        ("canceled_at", canceled);
        ("created", `Int subscription.created);
        ("currency", `String world.currency);
        ("customer", `String subscription.customer);
        ( "items",
          list
            ("/v1/subscription_items?subscription=" ^ subscription.id)
            [
              `Assoc
                [
                  ("id", `String subscription.item);
                  ("object", `String "subscription_item");
                  ("current_period_end", `Int subscription.period_end);
                  ( "current_period_start",
                    `Int (subscription.period_end - match Option.map (fun (p : World.Stripe.price) -> p.interval) (price_of subscription.price) with Some `Year -> 31_536_000 | Some `Month | None -> 2_592_000) );
                  ("price", Option.fold ~none:(`String subscription.price) ~some:price_json (price_of subscription.price));
                  ("quantity", `Int 1);
                ];
            ] );
        ("livemode", `Bool false);
        ("metadata", `Assoc []);
        ("start_date", `Int subscription.created);
        ("status", `String status);
      ]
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
            `Assoc
              ([ ("code", `String code); ("message", `String message); ("type", `String (if decline_code = "" then "invalid_request_error" else "card_error")) ]
              @ if decline_code = "" then [] else [ ("decline_code", `String decline_code) ]) )
    in
    `Assoc
      [
        ("id", `String intent.id);
        ("object", `String "payment_intent");
        ("amount", `Int intent.amount);
        ("amount_received", `Int (if intent.outcome = World.Stripe.Succeeded then intent.amount else 0));
        ("canceled_at", if intent.outcome = World.Stripe.Canceled then `Int (intent.created + 3_600) else `Null);
        ("created", `Int intent.created);
        ("currency", `String world.currency);
        ("customer", `String intent.customer);
        ("description", `String intent.description);
        ("last_payment_error", error);
        ("latest_charge", if intent.outcome = World.Stripe.Succeeded then `String ("ch_" ^ String.sub intent.id 3 (String.length intent.id - 3)) else `Null);
        ("livemode", `Bool false);
        ("metadata", `Assoc (if intent.subscription = "" then [] else [ ("subscription", `String intent.subscription) ]));
        ("payment_method_types", `List [ `String "card" ]);
        ("status", `String status);
      ]
  in
  let refund_json (refund : refund) =
    `Assoc
      [
        ("id", `String refund.id);
        ("object", `String "refund");
        ("amount", `Int refund.amount);
        ("charge", `String ("ch_" ^ String.sub refund.intent 3 (String.length refund.intent - 3)));
        ("created", `Int refund.created);
        ("currency", `String world.currency);
        ("payment_intent", `String refund.intent);
        ("reason", if refund.reason = "" then `Null else `String refund.reason);
        ("status", `String "succeeded");
      ]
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
  let open Yojson.Safe.Util in
  let account arguments =
    match (to_string_option (member "stripe_context" arguments), member "livemode" arguments) with
    | None, _ -> Error (failure "missing_argument" "stripe_context" "Missing argument stripe_context; call list_available_accounts_or_orgs first")
    | Some context, _ when context <> world.account -> Error (failure "unknown_account" context ("No account " ^ context ^ " in this session"))
    | Some _, `Bool false -> Ok ()
    | Some _, `Bool true -> Error (failure "livemode_mismatch" world.account "The account is a sandbox: pass livemode false")
    | Some _, _ -> Error (failure "missing_argument" "livemode" "Missing argument livemode")
  in
  let parameter parameters names = List.find_map (fun name -> to_string_option (member name parameters)) names in
  let path parameters names thing =
    Option.to_result ~none:(failure "parameter_missing" (List.hd names) ("Missing path parameter " ^ List.hd names ^ " of the " ^ thing)) (parameter parameters ("id" :: names))
  in
  let limited parameters items = List.filteri (fun i _ -> i < Option.value ~default:10 (to_int_option (member "limit" parameters))) items in
  let subscription_by id = Option.to_result ~none:(failure "resource_missing" id ("No such subscription: '" ^ id ^ "'")) (List.find_opt (fun (s : World.Stripe.subscription) -> s.id = id) !subscriptions) in
  let intent_by id = Option.to_result ~none:(failure "resource_missing" id ("No such payment_intent: '" ^ id ^ "'")) (List.find_opt (fun (i : World.Stripe.intent) -> i.id = id) world.intents) in
  let replaced (subscription : World.Stripe.subscription) = subscriptions := List.map (fun (other : World.Stripe.subscription) -> if other.id = subscription.id then subscription else other) !subscriptions in
  let read operation parameters =
    match operation with
    | "GetBalance" ->
        let back = List.fold_left (fun sum (refund : refund) -> sum + refund.amount) 0 !refunds in
        let money amount = `List [ `Assoc [ ("amount", `Int amount); ("currency", `String world.currency); ("source_types", `Assoc [ ("card", `Int amount) ]) ] ] in
        Ok (`Assoc [ ("object", `String "balance"); ("available", money (world.available - back)); ("livemode", `Bool false); ("pending", money world.pending) ])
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
                let amount = Option.value ~default:left (to_int_option (member "amount" parameters)) in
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
                  match member "items" parameters with
                  | `List (item :: _) -> Option.value ~default:subscription.price (to_string_option (member "price" item))
                  | _ -> subscription.price
                in
                match (subscription.standing, price_of price, member "cancel_at_period_end" parameters) with
                | Canceled _, _, _ -> Error (failure "subscription_canceled" id "A canceled subscription can only update its cancellation_details and metadata.")
                | _, None, _ -> Error (failure "resource_missing" price ("No such price: '" ^ price ^ "'"))
                | standing, Some _, ending ->
                    let standing =
                      match (standing, ending) with
                      | Active _, `Bool true -> World.Stripe.Active `Ends_at_period_end
                      | Active _, `Bool false -> Active `Renews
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
            | _ -> run operation (match member "parameters" arguments with `Assoc _ as given -> given | _ -> `Assoc [])))
  in
  [
    {
      By_fields.name = "list_available_accounts_or_orgs";
      about = "Lists all Stripe accounts in this session with their stripe_context and livemode values. Call this first.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("accounts", `List [ `Assoc [ ("stripe_context", `String world.account); ("livemode", `Bool false); ("name", `String world.name) ] ]) ]));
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
                (`Assoc
                   [
                     ("openapi_spec_version", `String "2026-08-26.preview");
                     ( "data",
                       `List
                         (List.filteri
                            (fun i _ -> i < By_fields.number arguments "limit" ~default:5)
                            (List.map (fun (known : operation) -> `Assoc [ ("id", `String known.id); ("method", `String known.meth); ("path", `String known.path); ("summary", `String known.summary) ]) hits)) );
                   ])));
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
                         let described params = `Assoc (List.map (fun (name, kind) -> (name, `Assoc [ ("type", `String kind); ("required", `Bool false) ])) params) in
                         `Assoc
                           [
                             ("id", `String id);
                             ("method", `String meth);
                             ("path", `String path);
                             ("summary", `String summary);
                             ( "parameters",
                               `Assoc
                                 [
                                   ("path", if String.ends_with ~suffix:"{id}" path then `Assoc [ ("id", `Assoc [ ("type", `String "string"); ("required", `Bool true) ]) ] else `Assoc []);
                                   ("query", described query);
                                   ("body", described body);
                                 ] );
                           ])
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
