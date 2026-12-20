module Platform = struct
  type t = { os : string; arch : string }

  let of_uname text =
    match String.split_on_char ' ' (String.lowercase_ascii (String.trim text)) with
    | [ os; arch ] when os <> "" && arch <> "" -> Some { os; arch }
    | _ -> None

  let local () =
    let channel = Unix.open_process_in "uname -sm" in
    let line = Option.value ~default:"" (In_channel.input_line channel) in
    ignore (Unix.close_process_in channel);
    Option.value ~default:{ os = "unknown"; arch = "unknown" } (of_uname line)

  let to_string t = t.os ^ "-" ^ t.arch
end

type t = { files : (string * string) list; manifest : string; build : string }
type error = Part_missing of string | Unreadable of { path : string; report : string }
type part = Shell | Packs | Skills

let folder ~executable part =
  let up = Filename.parent_dir_name in
  let installed, built = match part with Shell -> ("www", [ "shell"; "www" ]) | Packs -> ("packs", [ "packs" ]) | Skills -> ("skills", [ "skills" ]) in
  List.find_opt
    (fun dir ->
      match part with
      | Shell -> Sys.file_exists (Filename.concat dir "index.html")
      | Packs -> Sys.file_exists dir && Sys.is_directory dir
      | Skills -> (
          match Sys.readdir dir with
          | exception Sys_error _ -> false
          | names -> Array.exists (fun name -> Sys.file_exists (List.fold_left Filename.concat dir [ name; "SKILL.md" ])) names))
    (List.concat_map
       (fun program -> List.map (List.fold_left Filename.concat (Filename.dirname program)) [ [ up; "Resources"; installed ]; [ up; installed ]; up :: up :: built ])
       (executable :: (match Unix.realpath executable with real when real <> executable -> [ real ] | _ | (exception Unix.Unix_error _) -> [])))

let build_of_manifest manifest = Digestif.SHA256.(to_hex (digest_string manifest))

let local ~executable =
  let open Result.Syntax in
  let real path = try Unix.realpath path with Unix.Unix_error _ -> path in
  let program = real executable in
  let near = Integration.Hub.near program in
  let* mcp =
    Option.to_result ~none:(`Bundle (Part_missing "teaide-mcp"))
      (List.find_map
         (fun dir -> List.find_map (fun name -> let path = Filename.concat dir name in if Sys.file_exists path then Some (real path) else None) [ "teaide-mcp"; "teaide_mcp.exe" ])
         near)
  in
  let* www = Option.to_result ~none:(`Bundle (Part_missing "the shell (www)")) (folder ~executable:program Shell) in
  let rec walk relative acc =
    let dir = if relative = "" then www else Filename.concat www relative in
    Array.fold_left
      (fun acc name ->
        let path = if relative = "" then name else relative ^ "/" ^ name in
        match (Unix.stat (Filename.concat www path)).st_kind with
        | Unix.S_DIR -> walk path acc
        | Unix.S_REG -> ("www/" ^ path, real (Filename.concat www path)) :: acc
        | _ -> acc)
      acc
      (let names = Sys.readdir dir in
       Array.sort compare names;
       names)
  in
  let files = List.sort compare ([ ("bin/teaide", program); ("bin/teaide-mcp", mcp) ] @ walk "" []) in
  match
    List.map
      (fun (path, source) -> Printf.sprintf "%s  %s\n" Digestif.SHA256.(to_hex (digest_string (In_channel.with_open_bin source In_channel.input_all))) path)
      files
  with
  | lines ->
      let manifest = String.concat "" lines in
      Ok { files; manifest; build = build_of_manifest manifest }
  | exception Sys_error report -> Error (`Bundle (Unreadable { path = www; report }))

let stage t =
  let root = Filename.temp_dir "teaide-bundle-" "" in
  List.iter
    (fun (path, source) ->
      let target = Filename.concat root path in
      let rec folder dir = if not (Sys.file_exists dir) then (folder (Filename.dirname dir); Unix.mkdir dir 0o755) in
      folder (Filename.dirname target);
      Unix.symlink source target)
    t.files;
  Out_channel.with_open_bin (Filename.concat root "MANIFEST") (fun channel -> output_string channel t.manifest);
  root

let install_script ~home ~build =
  String.concat "\n"
    [
      "set -e";
      "home=" ^ home;
      "build=" ^ build;
      "mkdir -p \"$home/versions\"";
      "incoming=\"$home/versions/.incoming-$$\"";
      "rm -rf \"$incoming\"";
      "mkdir -p \"$incoming\"";
      "tar -x -f - -C \"$incoming\"";
      "(cd \"$incoming\" && if command -v sha256sum >/dev/null 2>&1; then sha256sum -c MANIFEST; else shasum -a 256 -c MANIFEST; fi) >/dev/null";
      "chmod 755 \"$incoming/bin/teaide\" \"$incoming/bin/teaide-mcp\"";
      "rm -rf \"$home/versions/$build\"";
      "mv \"$incoming\" \"$home/versions/$build\"";
      "ln -sfn \"versions/$build\" \"$home/current\"";
      "echo installed";
    ]

let probe_script ~home =
  String.concat "; " [ "uname -sm"; "echo ---"; Printf.sprintf "cat %s/current/MANIFEST 2>/dev/null || true" home ]

let json_of_error error =
  Fault.json
    (match error with
    | Part_missing part -> { (Fault.coded Build_incomplete) with missing = Some part }
    | Unreadable { path; report } -> { (Fault.coded Build_unreadable) with path = Some path; report = Some report })
