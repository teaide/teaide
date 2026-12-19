type mode = Check | Write

let read path = In_channel.with_open_bin path In_channel.input_all

let counted shell allowances =
  let rec views folder =
    Sys.readdir (Filename.concat shell folder)
    |> Array.to_list |> List.sort compare
    |> List.concat_map (fun name ->
           let file = folder ^ "/" ^ name in
           if Sys.is_directory (Filename.concat shell file) then views file
           else if Filename.check_suffix name ".elm" then
             [ Law0.view allowances ~file (read (Filename.concat shell file)) ]
           else [])
  in
  let sheets =
    Sys.readdir (Filename.concat shell "www")
    |> Array.to_list |> List.sort compare
    |> List.filter (fun name -> Filename.check_suffix name ".css" && name <> "kit.css")
    |> List.map (fun name ->
           let file = "www/" ^ name in
           Law0.css allowances ~file (read (Filename.concat shell file)))
  in
  Law0.union (views "src" @ sheets)

let describe = function
  | Law0.Rose { metric; file; was; now } ->
      Printf.sprintf "%s in %s rose from %d to %d" (Law0.metric_name metric) file was now
  | Law0.Fell { metric; file; was; now } ->
      Printf.sprintf "%s in %s fell from %d to %d" (Law0.metric_name metric) file was now

let risen changes = List.filter_map (function Law0.Rose _ as change -> Some change | Law0.Fell _ -> None) changes

let () =
  let read_line =
    let open Cmdliner in
    let file place docv = Arg.(required & pos place (some string) None & info [] ~docv) in
    let line mode = Term.(const (fun shell baseline_file allowed_file -> (mode, shell, baseline_file, allowed_file)) $ file 0 "SHELL" $ file 1 "BASELINE" $ file 2 "ALLOWED") in
    Cmd.eval_value (Cmd.group (Cmd.info "law0") [ Cmd.v (Cmd.info "check") (line Check); Cmd.v (Cmd.info "write") (line Write) ])
  in
  match read_line with
  | Ok (`Ok (mode, shell, baseline_file, allowed_file)) -> (
      let parsed =
        Result.bind (Law0.allowances (read allowed_file)) (fun allowances ->
            Result.map (fun baseline -> (allowances, baseline)) (Law0.baseline (read baseline_file)))
      in
      match (mode, parsed) with
      | _, Error (`Law0 why) ->
          prerr_endline ("law 0: " ^ why);
          exit 2
      | Check, Ok (allowances, baseline) -> (
          let counts = counted shell allowances in
          let changes = Law0.changes ~baseline counts in
          match (risen changes, changes) with
          | [], [] -> ()
          | [], _ :: _ ->
              List.iter (fun change -> prerr_endline ("law 0: " ^ describe change)) changes;
              prerr_endline
                "law 0: the baseline is stale; lower it with `dune exec shell/law0/main.exe -- write shell \
                 shell/law0/baseline shell/law0/allowed`";
              exit 1
          | (_ :: _ as rose), _ ->
              List.iter (fun change -> prerr_endline ("law 0: " ^ describe change)) rose;
              prerr_endline
                "law 0: views draw only through Ui and Carbon (docs/design/DESIGN.md §14, docs/design/carbon/); \
                 these counts may only fall";
              exit 1)
      | Write, Ok (allowances, baseline) -> (
          let counts = counted shell allowances in
          match risen (Law0.changes ~baseline counts) with
          | [] ->
              Out_channel.with_open_bin baseline_file (fun channel ->
                  Out_channel.output_string channel (Law0.to_baseline counts));
              [ Law0.Own_class; Style; Div; Span; Css; Title; Unsized ]
              |> List.map (fun metric -> Printf.sprintf "%s %d" (Law0.metric_name metric) (Law0.total metric counts))
              |> String.concat ", "
              |> ( ^ ) "law 0: "
              |> print_endline
          | rose ->
              List.iter (fun change -> prerr_endline ("law 0: " ^ describe change)) rose;
              prerr_endline "law 0: refusing to write a baseline that lets a count rise";
              exit 1))
  | Ok (`Help | `Version) -> ()
  | Error (`Parse | `Term | `Exn) -> exit 2
