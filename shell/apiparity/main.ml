type mode = Check | Write

let () =
  let read path = In_channel.with_open_bin path In_channel.input_all in
  let rec modules folder =
    Sys.readdir folder |> Array.to_list |> List.sort compare
    |> List.concat_map (fun name ->
           let path = Filename.concat folder name in
           if Sys.is_directory path then modules path else if Filename.check_suffix name ".elm" && name <> "Protocol.elm" then [ path ] else [])
  in
  let columns shell widgets =
    let used = List.concat_map (fun path -> Apiparity.shell Schema.protocol (read path)) (modules shell)
    and reached = List.concat_map (fun path -> Apiparity.widget Schema.protocol (read path)) (modules widgets) in
    [
      (Apiparity.Widgets, Apiparity.unreached ~used ~reached);
      ( Mcp,
        Apiparity.unreached ~used:reached
          ~reached:(Apiparity.mcp Schema.protocol ~tools:(List.map (fun (tool : Mcp_api.Tool.t) -> tool.call.kind) Mcp_api.Tool.all)) );
    ]
  in
  let added = List.filter_map (function Apiparity.Added entry -> Some entry | Dropped _ -> None) in
  let risen column entry =
    match column with
    | Apiparity.Widgets -> "api parity: a built-in app uses " ^ Apiparity.named entry ^ ", which no widget can reach"
    | Mcp -> "api parity: a widget uses " ^ Apiparity.named entry ^ ", which no MCP tool reaches"
  in
  let lower = "`dune exec shell/apiparity/main.exe -- write shell/src core/widgets/lib shell/apiparity/baseline shell/apiparity/baseline-mcp`" in
  let read_line =
    let open Cmdliner in
    let file place docv = Arg.(required & pos place (some string) None & info [] ~docv) in
    let line mode = Term.(const (fun shell widgets baseline_file mcp_file -> (mode, shell, widgets, baseline_file, mcp_file)) $ file 0 "SHELL" $ file 1 "WIDGETS" $ file 2 "BASELINE" $ file 3 "MCP_BASELINE") in
    Cmd.eval_value (Cmd.group (Cmd.info "apiparity") [ Cmd.v (Cmd.info "check") (line Check); Cmd.v (Cmd.info "write") (line Write) ])
  in
  match read_line with
  | Ok (`Ok (mode, shell, widgets, baseline_file, mcp_file)) -> (
      let files = [ (Apiparity.Widgets, baseline_file); (Mcp, mcp_file) ] in
      let read_baselines =
        List.fold_right
          (fun (column, file) kept -> Result.bind kept (fun kept -> Result.map (fun baseline -> (column, baseline) :: kept) (Apiparity.baseline (read file))))
          files (Ok [])
      in
      match (mode, read_baselines) with
      | _, Error (`Apiparity why) ->
          prerr_endline ("api parity: " ^ why);
          exit 2
      | Check, Ok baselines ->
          let failed =
            List.fold_left
              (fun failed (column, current) ->
                let changes = Apiparity.changes ~baseline:(List.assoc column baselines) current in
                match (added changes, changes) with
                | [], [] -> failed
                | [], _ :: _ ->
                    List.iter
                      (function
                        | Apiparity.Dropped entry -> prerr_endline ("api parity: the next column reaches " ^ Apiparity.named entry ^ " now") | Added _ -> ())
                      changes;
                    prerr_endline ("api parity: a baseline is stale; lower it with " ^ lower);
                    true
                | (_ :: _ as up), _ ->
                    List.iter (fun entry -> prerr_endline (risen column entry)) up;
                    prerr_endline
                      (match column with
                      | Widgets ->
                          "api parity: no private API (docs/design/DESIGN.md): give the widget library a module that reaches it with the same rights first (docs/dev.md)"
                      | Mcp -> "api parity: every widget call is an MCP tool (docs/mcp.md): add it to core/mcp/api/call.ml");
                    true)
              false (columns shell widgets)
          in
          if failed then exit 1
      | Write, Ok baselines -> (
          let current = columns shell widgets in
          match List.concat_map (fun (column, entries) -> List.map (fun entry -> (column, entry)) (added (Apiparity.changes ~baseline:(List.assoc column baselines) entries))) current with
          | [] ->
              List.iter
                (fun (column, entries) ->
                  Out_channel.with_open_bin (List.assoc column files) (fun channel -> Out_channel.output_string channel (Apiparity.to_baseline column entries));
                  let areas =
                    List.fold_left
                      (fun counted (entry : Apiparity.entry) ->
                        let area = List.hd (String.split_on_char '.' entry.kind) in
                        (area, 1 + Option.value ~default:0 (List.assoc_opt area counted)) :: List.remove_assoc area counted)
                      [] entries
                  in
                  print_endline
                    (Printf.sprintf "api parity: %s %d (%s)"
                       (match column with Widgets -> "private to the shell" | Mcp -> "out of MCP's reach")
                       (List.length entries)
                       (String.concat ", " (List.map (fun (area, count) -> Printf.sprintf "%s %d" area count) (List.sort compare areas)))))
                current
          | up ->
              List.iter (fun (column, entry) -> prerr_endline (risen column entry)) up;
              prerr_endline "api parity: refusing to write a baseline that grows";
              exit 1))
  | Ok (`Help | `Version) -> ()
  | Error (`Parse | `Term | `Exn) -> exit 2
