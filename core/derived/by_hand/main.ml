type mode = Check | Write

let () =
  let failed why =
    prerr_endline ("json by hand: " ^ why);
    exit 1
  in
  let read_line =
    let open Cmdliner in
    let file place docv = Arg.(required & pos place (some string) None & info [] ~docv) in
    let line mode = Term.(const (fun root baseline_file allowed_file -> (mode, root, baseline_file, allowed_file)) $ file 0 "ROOT" $ file 1 "BASELINE" $ file 2 "ALLOWED") in
    Cmd.eval_value (Cmd.group (Cmd.info "by_hand") [ Cmd.v (Cmd.info "check") (line Check); Cmd.v (Cmd.info "write") (line Write) ])
  in
  match read_line with
  | Ok (`Ok (mode, root, baseline_file, allowed_file)) -> (
      let read path = In_channel.with_open_bin path In_channel.input_all in
      let rec sources folder =
        Sys.readdir (Filename.concat root folder)
        |> Array.to_list |> List.sort compare
        |> List.concat_map (fun name ->
               let file = folder ^ "/" ^ name in
               match Sys.is_directory (Filename.concat root file) with
               | true -> if List.mem name [ "test"; "node_modules" ] then [] else sources file
               | false ->
                   if Filename.check_suffix name ".ml" && not (String.starts_with ~prefix:"test_" name) then [ (file, read (Filename.concat root file)) ] else [])
      in
      let ( let* ) = Result.bind in
      let found =
        let* allowances = By_hand.allowances (read allowed_file) in
        let* baseline = By_hand.baseline (read baseline_file) in
        Result.map (fun counts -> (counts, By_hand.changes ~baseline counts)) (By_hand.counted allowances (List.concat_map sources [ "cloud"; "core"; "integrations"; "protocol" ]))
      in
      match found with
      | Error (`By_hand why) -> failed why
      | Ok (counts, changes) -> (
          let rose = List.filter_map (function By_hand.Rose _ as change -> Some change | Fell _ -> None) changes in
          let told =
            List.iter (fun (change : By_hand.change) ->
                let (Rose { file; was; now } | Fell { file; was; now }) = change in
                prerr_endline (Printf.sprintf "json by hand: %s built %d, now %d; taken %d, now %d" file was.built now.built was.taken now.taken))
          in
          match (mode, rose, changes) with
          | Check, [], [] -> ()
          | Check, [], _ :: _ ->
              told changes;
              failed
                "the baseline is stale; lower it with `dune exec core/derived/by_hand/main.exe -- write . core/derived/by_hand/baseline core/derived/by_hand/allowed`"
          | (Check | Write), _ :: _, _ ->
              told rose;
              failed "JSON goes through [@@deriving json] (AGENTS.md); these counts may only fall. JSON with no type of ours goes to `allowed` with its reason"
          | Write, [], _ ->
              Out_channel.with_open_bin baseline_file (fun channel -> Out_channel.output_string channel (By_hand.to_baseline counts));
              let { By_hand.built; taken } = By_hand.total counts in
              Printf.printf "json by hand: built %d, taken %d\n" built taken))
  | Ok (`Help | `Version) -> ()
  | Error (`Parse | `Term | `Exn) -> exit 2
