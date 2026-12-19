type mode = Check | Write

let () =
  let failed why =
    prerr_endline ("strings: " ^ why);
    exit 1
  in
  let read_line =
    let open Cmdliner in
    let file place docv = Arg.(required & pos place (some string) None & info [] ~docv) in
    let line mode = Term.(const (fun root baseline_file allowed_file -> (mode, root, baseline_file, allowed_file)) $ file 0 "ROOT" $ file 1 "BASELINE" $ file 2 "ALLOWED") in
    Cmd.eval_value (Cmd.group (Cmd.info "strings") [ Cmd.v (Cmd.info "check") (line Check); Cmd.v (Cmd.info "write") (line Write) ])
  in
  match read_line with
  | Ok (`Ok (mode, root, baseline_file, allowed_file)) -> (
      let read path = In_channel.with_open_bin path In_channel.input_all in
      let rec sources folder =
        Sys.readdir (Filename.concat root folder)
        |> Array.to_list |> List.sort compare
        |> List.concat_map (fun name ->
               let file = folder ^ "/" ^ name in
               match (Sys.is_directory (Filename.concat root file), List.mem name [ "test"; "node_modules" ]) with
               | true, true -> []
               | true, false -> sources file
               | false, _ -> if Filename.check_suffix name ".ml" && not (String.starts_with ~prefix:"test_" name) then [ (file, read (Filename.concat root file)) ] else [])
      in
      let ( let* ) = Result.bind in
      let found =
        let* allowances = By_string.allowances (read allowed_file) in
        let* baseline = By_string.baseline (read baseline_file) in
        Result.map
          (fun counts -> (counts, By_string.changes ~baseline counts))
          (By_string.counted allowances (List.concat_map sources [ "cloud"; "core"; "integrations"; "protocol" ]))
      in
      match found with
      | Error (`By_string why) -> failed why
      | Ok (counts, changes) -> (
          let rose = List.filter_map (function By_string.Rose _ as change -> Some change | Fell _ -> None) changes in
          let told =
            List.iter (fun (change : By_string.change) ->
                let (Rose { file; was; now } | Fell { file; was; now }) = change in
                prerr_endline
                  (Printf.sprintf "strings: %s matched %d, now %d; compared %d, now %d; printed %d, now %d" file was.matched now.matched was.compared now.compared
                     was.printed now.printed))
          in
          match (mode, rose, changes) with
          | Check, [], [] -> ()
          | Check, [], _ :: _ ->
              told changes;
              failed "the baseline is stale; lower it with `dune exec core/derived/by_string/main.exe -- write . core/derived/by_string/baseline core/derived/by_string/allowed`"
          | (Check | Write), _ :: _, _ ->
              told rose;
              failed
                "a fixed set of values is a variant (with [@name] for its wire form), a string with rules an abstract type with a smart constructor (AGENTS.md); these counts may only fall. Other people's words or formats go to `allowed` with the reason"
          | Write, [], _ ->
              Out_channel.with_open_bin baseline_file (fun channel -> Out_channel.output_string channel (By_string.to_baseline counts));
              let { By_string.matched; compared; printed } = By_string.total counts in
              Printf.printf "strings: matched %d, compared %d, printed %d\n" matched compared printed))
  | Ok (`Help | `Version) -> ()
  | Error (`Parse | `Term | `Exn) -> exit 2
