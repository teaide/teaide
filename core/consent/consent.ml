type question = Plain of Protocol.consent_call | Steered of { call : Protocol.consent_call; by : string * string list }

let steering ~untrusted sources call =
  let outside name = List.exists (fun named -> String.equal name named || String.starts_with ~prefix:(named ^ ".") name) ("fetch" :: untrusted) in
  match List.sort_uniq String.compare (List.filter_map (function Value.Driver name when outside name -> Some name | _ -> None) sources) with
  | [] -> Plain call
  | first :: rest -> Steered { call; by = (first, rest) }

let teagent : Device.question -> question = function
  | Plain question -> Plain (Teagent_question { question })
  | Steered { question; by = [] } -> Steered { call = Teagent_question { question }; by = ("text from outside", []) }
  | Steered { question; by = first :: rest } -> Steered { call = Teagent_question { question }; by = (first, rest) }

let ask log ~session (asker : Protocol.asker) question =
  let events = Log.since log 0 in
  let scope = function
    | Protocol.For_widget (Widget_id widget) -> Some ("widget " ^ widget)
    | For_review _ -> None
    | For_agent agent ->
        List.find_map
          (fun (event : Protocol.event) ->
            match event.body with
            | Agent_spawned { agent = known; goal = Goal_id goal; _ } when known = agent -> Some ("goal " ^ goal)
            | _ -> None)
          events
  in
  let key = function
    | Protocol.Integration_call { integration = "terminal"; tool; arguments } ->
        `Command (tool, Yojson.Safe.to_string (Yojson.Safe.Util.member "command" arguments))
    | Protocol.Integration_call { integration; tool; _ } -> `Tool (integration, tool)
    | Teagent_question { question } -> `Question question
  in
  let granted =
    List.filter_map
      (fun (event : Protocol.event) ->
        match event.body with
        | Consent_answered { consent; grant = Always } ->
            List.find_map
              (fun (asked : Protocol.event) ->
                match asked.body with
                | Consent_asked { consent = known; asker; call; steered = None } when known = consent ->
                    Option.map (fun scope -> (scope, key call)) (scope asker)
                | _ -> None)
              events
        | _ -> None)
      events
  in
  let call, steered, remembered =
    match question with
    | Plain call -> (call, None, Option.bind (scope asker) (fun scope -> List.find_opt (( = ) (scope, key call)) granted))
    | Steered { call; by = first, rest } -> (call, Some { Protocol.by = first :: rest }, None)
  in
  match remembered with
  | Some _ -> Lwt.return Device.Agrees
  | None ->
      let consent = Protocol.Consent_id (Printf.sprintf "c%d" (Log.last log + 1)) in
      let from = Log.last log in
      ignore (Log.append log ~session (Consent_asked { consent; asker; call; steered }));
      Log.awaited log ~from (function
        | Consent_answered { consent = answered; grant = Once | Always } when answered = consent -> Some Device.Agrees
        | Consent_answered { consent = answered; grant = Deny } when answered = consent -> Some Device.Declines
        | _ -> None)

let gated log ~session asker question run =
  Lwt.bind (ask log ~session asker question) (function
    | Device.Declines -> Lwt.return_error `Declined
    | Agrees ->
        let call = match question with Plain call | Steered { call; _ } -> call in
        ignore (Log.append log ~session (Integration_called { asker; call }));
        Lwt.map Result.ok (run ()))
