type mode = Check | Write

let () =
  let failed why =
    prerr_endline ("js lines: " ^ why);
    exit 1
  in
  let read_line =
    let open Cmdliner in
    let file place docv = Arg.(required & pos place (some string) None & info [] ~docv) in
    let line mode = Term.(const (fun root baseline_file -> (mode, root, baseline_file)) $ file 0 "ROOT" $ file 1 "BASELINE") in
    Cmd.eval_value (Cmd.group (Cmd.info "js_lines") [ Cmd.v (Cmd.info "check") (line Check); Cmd.v (Cmd.info "write") (line Write) ])
  in
  match read_line with
  | Ok (`Ok (mode, root, baseline_file)) -> (
      let read path = In_channel.with_open_bin path In_channel.input_all in
      let sources folder =
        Sys.readdir (Filename.concat root folder)
        |> Array.to_list |> List.sort compare
        |> List.filter (fun name ->
               (Filename.check_suffix name ".js" || Filename.check_suffix name ".mjs")
               && not (folder = "shell/www" && (String.starts_with ~prefix:"main." name || List.mem name [ "kit.js"; "host.js"; "phone.js"; "look.js" ])))
        |> List.map (fun name -> (folder ^ "/" ^ name, read (Filename.concat (Filename.concat root folder) name)))
      in
      let counts = Js_lines.counted (List.concat_map sources [ "core/browse"; "core/design"; "elements/js"; "shell/kit"; "shell/www" ]) in
      match Js_lines.baseline (read baseline_file) with
      | Error (`Js_lines why) -> failed why
      | Ok baseline -> (
          let changes = Js_lines.changes ~baseline counts in
          let rose = List.filter_map (function Js_lines.Rose _ as change -> Some change | Fell _ -> None) changes in
          let told =
            List.iter (fun (change : Js_lines.change) ->
                let (Rose { file; was; now } | Fell { file; was; now }) = change in
                prerr_endline (Printf.sprintf "js lines: %s %d, now %d" file was now))
          in
          match (mode, rose, changes) with
          | Check, [], [] -> ()
          | Check, [], _ :: _ ->
              told changes;
              failed "the baseline is stale; lower it with `dune exec shell/js_lines/main.exe -- write . shell/js_lines/baseline`"
          | (Check | Write), _ :: _, _ ->
              told rose;
              failed "JavaScript is only a thin adapter for Elm (AGENTS.md); these counts may only fall. Put the logic in Elm or Melange"
          | Write, [], _ ->
              Out_channel.with_open_bin baseline_file (fun channel -> Out_channel.output_string channel (Js_lines.to_baseline counts));
              Printf.printf "js lines: %d\n" (Js_lines.total counts)))
  | Ok (`Help | `Version) -> ()
  | Error (`Parse | `Term | `Exn) -> exit 2
