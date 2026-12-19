let () =
  let failed why =
    prerr_endline ("numbers: " ^ why);
    exit 1
  in
  match Sys.argv with
  | [| _; mode; root; baseline_file |] -> (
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
      let found =
        Result.bind (By_number.baseline (read baseline_file)) (fun baseline ->
            Result.map
              (fun counts -> (counts, By_number.changes ~baseline counts))
              (By_number.counted (List.concat_map sources [ "cloud"; "core"; "integrations"; "protocol" ])))
      in
      match found with
      | Error (`By_number why) -> failed why
      | Ok (counts, changes) -> (
          let rose = List.filter_map (function By_number.Rose _ as change -> Some change | Fell _ -> None) changes in
          let told =
            List.iter (fun (change : By_number.change) ->
                let (Rose { file; was; now } | Fell { file; was; now }) = change in
                prerr_endline
                  (Printf.sprintf "numbers: %s scaled %d, now %d; statuses %d, now %d; labelled %d, now %d" file was.scaled now.scaled was.statuses now.statuses
                     was.labelled now.labelled))
          in
          match (mode, rose, changes) with
          | "check", [], [] -> ()
          | "check", [], _ :: _ ->
              told changes;
              failed "the baseline is stale; lower it with `dune exec core/derived/by_number/main.exe -- write . core/derived/by_number/baseline`"
          | ("check" | "write"), _ :: _, _ ->
              told rose;
              failed
                "a number with a unit or a rule is a type (a duration, a status, a port, a size; AGENTS.md); these counts may only fall"
          | "write", [], _ ->
              Out_channel.with_open_bin baseline_file (fun channel -> Out_channel.output_string channel (By_number.to_baseline counts));
              let { By_number.scaled; statuses; labelled } = By_number.total counts in
              Printf.printf "numbers: scaled %d, statuses %d, labelled %d\n" scaled statuses labelled
          | _ -> failed "the mode is check or write"))
  | _ -> failed "usage: main.exe (check|write) <root> <baseline>"
