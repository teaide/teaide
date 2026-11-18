let start ~server =
  match Telemetry.start ~project:(Sys.getcwd ()) ~service:(Telemetry.Mcp server) with
  | Ok () -> ()
  | Error (`Telemetry Telemetry.Started) -> ()
  | Error (`Telemetry (Telemetry.Unwritable { path; problem })) ->
      prerr_endline ("teaide-mcp: telemetry off, " ^ path ^ ": " ^ Unix.error_message problem)

let call ~server ~tool params run =
  let context =
    match params with
    | `Assoc fields ->
        Option.bind
          (Option.bind (List.assoc_opt "_meta" fields) (fun meta -> Yojson.Safe.Util.(to_string_option (member "traceparent" meta))))
          Telemetry.Context.of_traceparent
    | _ -> None
  in
  Telemetry.Span.run
    ~measure:{ histogram = Telemetry.Metric.Mcp_tool; attributes = [ ("teaide.mcp.server", `String server); ("teaide.tool", `String tool) ] }
    (Option.fold ~none:Telemetry.Span.Entry ~some:(fun context -> Telemetry.Span.Remote context) context)
    ("mcp.server " ^ tool)
    [ ("teaide.mcp.server", `String server); ("teaide.tool", `String tool); ("mcp.method.name", `String "tools/call") ]
    (fun span -> Telemetry.Span.outcome span (fun (failure : Tool.failure) -> failure.code ^ ": " ^ failure.text) (run ()))
