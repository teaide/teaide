let () =
  let output program args =
    let stdout, stdin, stderr = Unix.open_process_args_full program (Array.append [| program |] args) (Unix.environment ()) in
    close_out stdin;
    let text = In_channel.input_all stdout in
    ignore (In_channel.input_all stderr);
    match Unix.close_process_full (stdout, stdin, stderr) with Unix.WEXITED 0 -> Some text | Unix.WEXITED _ | Unix.WSIGNALED _ | Unix.WSTOPPED _ -> None
  in
  let lines text = List.filter (fun line -> String.trim line <> "") (String.split_on_char '\n' text) in
  let checkout path =
    Option.bind (output "git" [| "-C"; Filename.dirname path; "rev-parse"; "--show-toplevel" |]) (fun top ->
        let root = String.trim top in
        let git args = output "git" (Array.append [| "-C"; root |] args) in
        Option.bind (git [| "rev-parse"; "HEAD" |]) (fun head ->
            let built = (Unix.stat path).st_mtime in
            let sources = Option.fold ~none:[] ~some:lines (git [| "ls-files"; "--"; "bin"; "lib" |]) in
            Some
              {
                Dartea_pin.head;
                changed =
                  List.map
                    (fun line -> String.sub line 3 (String.length line - 3))
                    (Option.fold ~none:[] ~some:lines (git [| "status"; "--porcelain"; "--untracked-files=no"; "--"; "bin"; "lib" |]));
                newer =
                  List.filter
                    (fun file ->
                      match Unix.stat (Filename.concat root file) with
                      | { st_mtime; _ } -> st_mtime > built
                      | exception Unix.Unix_error _ -> false)
                    sources;
              }))
  in
  let executable path =
    match (Unix.stat path, Unix.access path [ Unix.X_OK ]) with
    | { st_kind = Unix.S_REG; _ }, () -> Some path
    | { st_kind = _; _ }, () -> None
    | exception Unix.Unix_error _ -> None
  in
  let verified =
    match Sys.argv with
    | [| _; pin_file; _; _ |] ->
        Result.bind (Dartea_pin.of_string (In_channel.with_open_bin pin_file In_channel.input_all)) (fun pin ->
            Result.bind (Dartea_pin.compiler pin (Sys.getenv_opt "DARTEA")) (fun path ->
                match (executable path, pin) with
                | None, _ -> Error (`Pin (Dartea_pin.Missing { pin; path }))
                | Some path, Dartea_pin.Commit commit -> Dartea_pin.checked_out commit ~path (checkout path)
                | Some path, Dartea_pin.Version version -> Dartea_pin.reported version ~path (Option.value ~default:"" (output path [| "--version" |]))))
    | _ -> Error `Usage
  in
  match (verified, Sys.argv) with
  | Ok verified, [| _; _; stamp; named |] ->
      Out_channel.with_open_bin stamp (fun channel -> output_string channel (Dartea_pin.Verified.stamp verified ~digest:(Digest.to_hex (Digest.file (Dartea_pin.Verified.path verified)))));
      Out_channel.with_open_bin named (fun channel -> output_string channel (Dartea_pin.Verified.path verified))
  | Error (`Pin error), _ ->
      prerr_endline ("\n" ^ Dartea_pin.message error ^ "\n");
      exit 1
  | Error `Usage, _ | Ok _, _ ->
      prerr_endline "usage: check.exe PIN STAMP PATH";
      exit 2
