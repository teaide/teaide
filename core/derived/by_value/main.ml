type mode = Check | Write

let () =
  let failed why =
    prerr_endline ("values: " ^ why);
    exit 1
  in
  let read_line =
    let open Cmdliner in
    let file place docv = Arg.(required & pos place (some string) None & info [] ~docv) in
    let line mode = Term.(const (fun root baseline_file allowed_file -> (mode, root, baseline_file, allowed_file)) $ file 0 "ROOT" $ file 1 "BASELINE" $ file 2 "ALLOWED") in
    Cmd.eval_value (Cmd.group (Cmd.info "values") [ Cmd.v (Cmd.info "check") (line Check); Cmd.v (Cmd.info "write") (line Write) ])
  in
  match read_line with
  | Ok (`Ok (mode, root, baseline_file, allowed_file)) -> (
      let read path = In_channel.with_open_bin path In_channel.input_all in
      let rec sources folder =
        Sys.readdir (Filename.concat root folder)
        |> Array.to_list |> List.sort compare
        |> List.concat_map (fun name ->
               let file = folder ^ "/" ^ name in
               match (Sys.is_directory (Filename.concat root file), List.mem name [ "test"; "node_modules"; "_build" ]) with
               | true, true -> []
               | true, false -> sources file
               | false, _ -> if Filename.check_suffix name ".ml" && not (String.starts_with ~prefix:"test_" name) then [ (file, read (Filename.concat root file)) ] else [])
      in
      let ( let* ) = Result.bind in
      let found =
        let* allowances = By_value.allowances (read allowed_file) in
        let* baseline = By_value.baseline (read baseline_file) in
        Result.map
          (fun counts -> (counts, By_value.changes ~baseline counts))
          (By_value.counted allowances (List.concat_map sources [ "cloud"; "core"; "infra"; "integrations"; "protocol"; "release" ]))
      in
      match found with
      | Error (`By_value why) -> failed why
      | Ok (counts, changes) -> (
          let rose = List.filter_map (function By_value.Rose _ as change -> Some change | Fell _ -> None) changes in
          let told =
            List.iter (fun (change : By_value.change) ->
                let (Rose { file; was; now } | Fell { file; was; now }) = change in
                prerr_endline
                  (Printf.sprintf "values: %s strings %d, now %d; chars %d, now %d; units %d, now %d; bools %d, now %d; derivable %d, now %d" file was.strings
                     now.strings was.chars now.chars was.units now.units was.bools now.bools was.derivable now.derivable))
          in
          match (mode, rose, changes) with
          | Check, [], [] -> ()
          | Check, [], _ :: _ ->
              told changes;
              failed "the baseline is stale; lower it with `dune exec core/derived/by_value/main.exe -- write . core/derived/by_value/baseline core/derived/by_value/allowed`"
          | (Check | Write), _ :: _, _ ->
              told rose;
              failed
                "a looked-up word is a variant, a char test belongs in one smart constructor, a wait is a Duration.t, a choice is a variant, and what a deriver writes is derived (AGENTS.md); these counts may only fall. Other people's syntax goes to `allowed` with its column and the reason"
          | Write, [], _ ->
              Out_channel.with_open_bin baseline_file (fun channel -> Out_channel.output_string channel (By_value.to_baseline counts));
              let { By_value.strings; chars; units; bools; derivable } = By_value.total counts in
              Printf.printf "values: strings %d, chars %d, units %d, bools %d, derivable %d\n" strings chars units bools derivable))
  | Ok (`Help | `Version) -> ()
  | Error (`Parse | `Term | `Exn) -> exit 2
