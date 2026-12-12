let () =
  let read path = In_channel.with_open_bin path In_channel.input_all in
  let rec modules folder =
    Sys.readdir folder |> Array.to_list |> List.sort compare
    |> List.concat_map (fun name ->
           let path = Filename.concat folder name in
           if Sys.is_directory path then modules path else if Filename.check_suffix name ".elm" && name <> "Protocol.elm" then [ path ] else [])
  in
  let unreached shell widgets =
    Apiparity.unreached
      ~shell:(List.concat_map (fun path -> Apiparity.shell Schema.protocol (read path)) (modules shell))
      ~widget:(List.concat_map (fun path -> Apiparity.widget Schema.protocol (read path)) (modules widgets))
  in
  let added = List.filter_map (function Apiparity.Added entry -> Some entry | Dropped _ -> None) in
  match Sys.argv with
  | [| _; mode; shell; widgets; baseline_file |] -> (
      match (mode, Apiparity.baseline (read baseline_file)) with
      | _, Error (`Apiparity why) ->
          prerr_endline ("api parity: " ^ why);
          exit 2
      | "check", Ok baseline -> (
          let changes = Apiparity.changes ~baseline (unreached shell widgets) in
          match (added changes, changes) with
          | [], [] -> ()
          | [], _ :: _ ->
              List.iter
                (function Apiparity.Dropped entry -> prerr_endline ("api parity: a widget reaches " ^ Apiparity.named entry ^ " now") | Added _ -> ())
                changes;
              prerr_endline
                "api parity: the baseline is stale; lower it with `dune exec shell/apiparity/main.exe -- write shell/src \
                 core/widgets/lib shell/apiparity/baseline`";
              exit 1
          | (_ :: _ as risen), _ ->
              List.iter (fun entry -> prerr_endline ("api parity: a built-in app uses " ^ Apiparity.named entry ^ ", which no widget can reach")) risen;
              prerr_endline
                "api parity: no private API (docs/design/DESIGN.md): give the widget library a module that reaches it with \
                 the same rights first (docs/dev.md)";
              exit 1)
      | "write", Ok baseline -> (
          let current = unreached shell widgets in
          match added (Apiparity.changes ~baseline current) with
          | [] ->
              Out_channel.with_open_bin baseline_file (fun channel -> Out_channel.output_string channel (Apiparity.to_baseline current));
              let areas =
                List.fold_left
                  (fun counted (entry : Apiparity.entry) ->
                    let area = List.hd (String.split_on_char '.' entry.kind) in
                    (area, 1 + Option.value ~default:0 (List.assoc_opt area counted)) :: List.remove_assoc area counted)
                  [] current
              in
              print_endline
                (Printf.sprintf "api parity: %d private (%s)" (List.length current)
                   (String.concat ", " (List.map (fun (area, count) -> Printf.sprintf "%s %d" area count) (List.sort compare areas))))
          | risen ->
              List.iter (fun entry -> prerr_endline ("api parity: a built-in app uses " ^ Apiparity.named entry ^ ", which no widget can reach")) risen;
              prerr_endline "api parity: refusing to write a baseline that grows";
              exit 1)
      | _, Ok _ ->
          prerr_endline "api parity: the mode is check or write";
          exit 2)
  | _ ->
      prerr_endline "usage: main.exe (check|write) <shell src> <widget library> <baseline>";
      exit 2
