type t = { files : (string * string) list; manifest : string; build : string }
type error = Part_missing of string | Unreadable of { path : string; report : string }
type part = Shell | Packs | Skills

type probed = { platform : (Platform.t, [ `Platform of Platform.error ]) result; version : string option; manifest : string option }
type piece = { from : int; whole : int }
type source = Fetched | Piped of piece
type outcome = Installed [@name "installed"] | Unfetched [@name "unfetched"] | Mismatched [@name "mismatched"] [@@deriving json] [@@compact_variants]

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
  let ripgrep = List.find_opt Sys.file_exists (List.map (fun dir -> Filename.concat dir "rg") near) in
  let files = List.sort compare ([ ("bin/teaide", program); ("bin/teaide-mcp", mcp) ] @ Option.to_list (Option.map (fun path -> ("bin/rg", real path)) ripgrep) @ walk "" []) in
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

let settled =
  [
    "chmod 755 \"$incoming/bin/teaide\" \"$incoming/bin/teaide-mcp\"";
    "rm -rf \"$home/versions/$build\"";
    "mv \"$incoming\" \"$home/versions/$build\"";
    "ln -sfn \"versions/$build\" \"$home/current\"";
    "echo " ^ Derived.Word.said outcome_to_json Installed;
  ]

let checksum = "checksum() { if command -v sha256sum >/dev/null 2>&1; then sha256sum \"$@\"; else shasum -a 256 \"$@\"; fi; }"

let install_script ~home ~build =
  String.concat "\n"
    ([
       "set -e";
       "home=" ^ home;
       "build=" ^ build;
       checksum;
       "mkdir -p \"$home/versions\"";
       "incoming=\"$home/versions/.incoming-$$\"";
       "rm -rf \"$incoming\"";
       "mkdir -p \"$incoming\"";
       "tar -x -f - -C \"$incoming\"";
       "(cd \"$incoming\" && checksum -c MANIFEST) >/dev/null";
     ]
    @ settled)

let arrived_script ~home ~digest =
  String.concat "\n"
    [
      "most=0";
      "for old in " ^ home ^ "/versions/.release-*; do";
      "  [ \"$(cat \"$old/digest\" 2>/dev/null)\" = " ^ digest ^ " ] || continue";
      "  has=$(wc -c < \"$old/release.tar.gz\" 2>/dev/null || echo 0)";
      "  if [ \"$has\" -gt \"$most\" ]; then most=$has; fi";
      "done";
      "echo $((most))";
    ]

let release_script ~home ~work ~(published : Published.t) ~digest source =
  let unfetched = "{ echo " ^ Derived.Word.said outcome_to_json Unfetched ^ "; exit 0; }" in
  let given = function
    | Fetched ->
        [
          "trap \"kill \\$fetching 2>/dev/null; rm -rf $work; exit 143\" TERM";
          "idle=0";
          "patience=1";
          "until matches; do";
          "  before=$(arrived)";
          "  if command -v curl >/dev/null 2>&1; then curl -fsSL -C - --connect-timeout 15 --speed-limit 1 --speed-time 20 -o \"$archive\" \"$url\" & fetching=$!";
          "  elif command -v wget >/dev/null 2>&1; then wget -q -c -T 20 -O \"$archive\" \"$url\" & fetching=$!";
          "  else " ^ unfetched ^ "; fi";
          "  if wait $fetching; then break; fi";
          "  if [ \"$(arrived)\" -gt \"$before\" ]; then idle=0; patience=3; else idle=$((idle + 1)); fi";
          "  [ $idle -lt $patience ] || " ^ unfetched;
          "  sleep 1";
          "done";
        ]
    | Piped { from; whole } ->
        [
          Printf.sprintf "[ \"$(arrived)\" -ge %d ] || %s" from unfetched;
          (match from with 0 -> ": > \"$archive.kept\"" | _ -> Printf.sprintf "head -c %d \"$archive\" > \"$archive.kept\"" from);
          "mv \"$archive.kept\" \"$archive\"";
          "cat >> \"$archive\"";
          Printf.sprintf "[ \"$(arrived)\" -ge %d ] || %s" whole unfetched;
        ]
  in
  let adopted =
        [
          ": > \"$archive\"";
          "arrived() { wc -c < \"$archive\"; }";
          "for old in \"$home\"/versions/.release-*; do";
          "  [ \"$old\" != \"$work\" ] && [ \"$(cat \"$old/digest\" 2>/dev/null)\" = " ^ digest ^ " ] || continue";
          "  if [ \"$(wc -c < \"$old/release.tar.gz\" 2>/dev/null || echo 0)\" -gt \"$(arrived)\" ]; then cp \"$old/release.tar.gz\" \"$archive\"; fi";
          "  kill -0 \"$(cat \"$old/pid\" 2>/dev/null)\" 2>/dev/null || rm -rf \"$old\"";
          "done";
        ]
  in
  String.concat "\n"
    ([
       "set -e";
       "home=" ^ home;
       "url=\"" ^ published.url ^ "\"";
       checksum;
       "mkdir -p \"$home/versions\"";
       "work=" ^ work;
       "archive=\"$work/release.tar.gz\"";
       "if [ -d \"$work\" ]; then mv \"$work\" \"$work-$$\"; fi";
       "mkdir -p \"$work/tree\"";
       "echo $$ > \"$work/pid\"";
       "echo " ^ digest ^ " > \"$work/digest\"";
       "matches() { echo \"" ^ digest ^ "  $archive\" | checksum -c - >/dev/null 2>&1; }";
       "trap \"rm -rf $work; exit 143\" TERM";
     ]
    @ adopted @ given source
    @ [
        "matches || { rm -rf \"$work\"; echo " ^ Derived.Word.said outcome_to_json Mismatched ^ "; exit 0; }";
        "tar -x -z -f \"$archive\" -C \"$work/tree\"";
        "incoming=\"$work/tree/" ^ published.folder ^ "\"";
        "(cd \"$incoming\" && find bin www -type f | LC_ALL=C sort | while IFS= read -r path; do checksum \"$path\"; done > MANIFEST)";
        "build=$(cd \"$incoming\" && checksum MANIFEST | cut -d \" \" -f 1)";
      ]
    @ settled
    @ [ "rm -rf \"$work\"" ])

let separator = "---teaide---"

let probe_script ~home =
  String.concat "; "
    [ "uname -s"; "uname -m"; "echo " ^ separator; Printf.sprintf "cat %s/current/VERSION 2>/dev/null || true" home; "echo " ^ separator; Printf.sprintf "cat %s/current/MANIFEST 2>/dev/null || true" home ]

let probed out =
  let rec parts current done_ = function
    | [] -> List.rev (String.concat "\n" (List.rev current) :: done_)
    | line :: rest when String.equal line separator -> parts [] (String.concat "\n" (List.rev current) :: done_) rest
    | line :: rest -> parts (line :: current) done_ rest
  in
  match parts [] [] (String.split_on_char '\n' out) with
  | [ uname; version; manifest ] -> (
      match List.rev (List.filter_map Derived.Words.of_string (String.split_on_char '\n' uname)) with
      | machine :: os :: _ ->
          Some
            {
              platform = Platform.of_uname ~os:(Derived.Words.said os) ~machine:(Derived.Words.said machine);
              version = Option.map Derived.Words.said (Derived.Words.of_string version);
              manifest = Option.map (fun _ -> manifest) (Derived.Words.of_string manifest);
            }
      | [ _ ] | [] -> None)
  | _ -> None

let outcome out = List.find_map (Derived.Word.read outcome_of_json) (List.rev (String.split_on_char '\n' (String.trim out)))

let json_of_error error =
  Fault.json
    (match error with
    | Part_missing part -> { (Fault.coded Build_incomplete) with missing = Some part }
    | Unreadable { path; report } -> { (Fault.coded Build_unreadable) with path = Some path; report = Some report })
