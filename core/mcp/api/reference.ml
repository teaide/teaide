let page =
  let rec typed : Schema.ty -> string = function
    | String -> "string"
    | Int -> "int"
    | Float -> "number"
    | Id kind -> kind ^ " id"
    | Json -> "json"
    | Option inner -> typed inner ^ " or null"
    | List inner -> "list of " ^ typed inner
    | Record name | Variant name -> name
  in
  let fields (declared : Schema.field list) =
    match declared with
    | [] -> "nothing"
    | _ ->
        String.concat ", "
          (List.map
             (fun (field : Schema.field) ->
               match field.ty with Option inner -> Printf.sprintf "`%s?`: %s" field.name (typed inner) | ty -> Printf.sprintf "`%s`: %s" field.name (typed ty))
             declared)
  in
  String.concat "\n"
    ([
       "# TeaIDE's API for agents";
       "";
       "Generated from the protocol's schema, so it cannot drift. An MCP call acts as the person the agent works for, with \
        that person's rights: the same checks their own page and their widgets pass (role, one-chat scope, room rules). \
        Calls that ask a person still raise a card on their page.";
       "";
       "## Tools from the protocol";
       "";
       "Each sends one protocol command, the same one the widget library's module sends; it answers the replies the \
        command got, or the problem that refused it.";
       "";
     ]
    @ List.concat_map
        (fun (tool : Tool.t) ->
          let declared =
            Option.fold ~none:[] ~some:(fun (command : Schema.command) -> command.fields)
              (List.find_opt (fun (command : Schema.command) -> command.kind = tool.call.kind) Schema.protocol.commands)
          in
          [ Printf.sprintf "- `%s` (widget call `%s`, command `%s`): %s Arguments: %s." tool.name tool.call.call tool.call.kind tool.about (fields declared) ])
        Tool.all
    @ [
        "";
        "## listen";
        "";
        "`listen {after?, kinds?, conversation?, wait?}` answers `{events, cursor}`: the events after `after` that your \
         page would get, at most " ^ string_of_int Listen.most ^ ", waiting up to `wait` seconds for a first one. Pass \
         `cursor` back as `after`. The resource `teaide://events` is the same feed; subscribe to it to be told when it moves.";
        "";
        "## Events";
        "";
      ]
    @ List.map (fun (event : Schema.message) -> Printf.sprintf "- `%s`: %s" event.kind (fields event.fields)) Schema.protocol.events
    @ [ ""; "## Records"; "" ]
    @ List.map (fun (record : Schema.record) -> Printf.sprintf "- `%s`: %s" record.name (fields record.fields)) Schema.protocol.records
    @ [ ""; "## Variants"; ""; "A variant is written as its case's name, `\"quiet\"`; with fields, as `[\"cover\", {\"seconds\": 20}]`; with one value, as `[\"text\", \"...\"]`."; "" ]
    @ List.map
        (fun (variant : Schema.variant) ->
          Printf.sprintf "- `%s`: %s" variant.name
            (String.concat " | "
               (List.map
                  (fun (case : Schema.case) ->
                    match case.carries with
                    | Bare -> "`" ^ case.tag ^ "`"
                    | Value carried -> Printf.sprintf "`%s` (value: %s)" case.tag (typed carried)
                    | Fields (first, rest) -> Printf.sprintf "`%s` (%s)" case.tag (fields (first :: rest)))
                  variant.cases)))
        Schema.protocol.variants)
  ^ "\n"
