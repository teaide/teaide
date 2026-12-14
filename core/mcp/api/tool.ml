type t = { name : string; call : Call.t; about : string; input : Yojson.Safe.t }

let all =
  List.filter_map
    (fun (call : Call.t) ->
      Option.bind
        (List.find_opt (fun (command : Schema.command) -> command.kind = call.kind) Schema.protocol.commands)
        (fun command ->
          Option.map
            (fun payload -> { name = call.tool; call; about = command.about; input = Derived.declared payload })
            (List.assoc_opt call.kind Protocol.command_payloads)))
    Call.all

let named name = List.find_opt (fun tool -> tool.name = name) all

let listed tool =
  `Assoc
    [
      ("name", `String tool.name);
      ("description", `String tool.about);
      ("inputSchema", tool.input);
      ("annotations", `Assoc [ ("readOnlyHint", `Bool (match tool.call.reach with Reads -> true | Shows | Changes -> false)) ]);
    ]

let command tool arguments = `Assoc [ ("kind", `String tool.call.kind); ("payload", arguments) ]
