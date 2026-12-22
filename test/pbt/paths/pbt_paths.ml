open QCheck2

let tree =
  lazy
    (let base = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "teaide-pbt-paths-%d" (Unix.getpid ())) in
     let root = Filename.concat base "project" in
     at_exit (fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote base)));
     let file path text =
       let full = Filename.concat root path in
       ignore (Sys.command ("mkdir -p " ^ Filename.quote (Filename.dirname full)));
       Out_channel.with_open_bin full (fun channel -> output_string channel text)
     in
     List.iter (fun (path, text) -> file path text)
       [
         ("a.ml", "a"); ("src/b.ml", "b"); (".git/config", "[core]"); (".teaide/team/secrets/scim", "FAKE"); (".teaide/agents.json", "{}");
         (".teaide/threads/t.jsonl", "{}"); (".teaide/log/events.jsonl", "{}");
       ];
     Out_channel.with_open_bin (Filename.concat base "outside.txt") (fun channel -> output_string channel "outside");
     List.iter
       (fun (target, link) -> Unix.symlink target (Filename.concat root link))
       [ ("../outside.txt", "out"); (".teaide/team/secrets/scim", "secret"); (".git", "g"); ("src", "s") ];
     (Workspace.at root, Unix.realpath root))

let part = Gen.oneof_list [ "."; ".."; ""; ".git"; ".GIT"; ".teaide"; ".TeaIDE"; "team"; "secrets"; "scim"; "agents.json"; "threads"; "t.jsonl"; "log"; "events.jsonl"; "src"; "b.ml"; "a.ml"; "out"; "secret"; "g"; "config"; "s"; "x\000" ]

let paths =
  Test.make ~name:"a parsed path is a regular file under the root and never in .git or .teaide's private state, links and case included"
    ~count:(Pbt.count 3000) ~print:Fun.id
    Gen.(map (String.concat "/") (list_size (int_range 1 5) part))
    (fun text ->
      let workspace, root = Lazy.force tree in
      match Workspace.Path.parse workspace text with
      | Error _ -> true
      | Ok path ->
          let real = Unix.realpath (Filename.concat root (Workspace.Path.relative path)) in
          let inside = String.sub real (String.length root + 1) (String.length real - String.length root - 1) in
          String.starts_with ~prefix:(root ^ "/") real
          && (match String.split_on_char '/' (String.lowercase_ascii inside) with
             | ".git" :: _ -> false
             | ".teaide" :: ("agents.json" | "integrations.json" | "toolchain.json" | "model.json" | "brief.md") :: [] -> true
             | ".teaide" :: ("rules" | "threads" | "workspace") :: _ :: _ -> true
             | ".teaide" :: _ -> false
             | _ -> true))

let private_unprobed =
  Test.make ~name:"a path into .git or .teaide's private state is refused as outside whether or not it exists, in any case"
    ~count:(Pbt.count 1000) ~print:Fun.id
    Gen.(
      map3
        (fun top second rest -> String.concat "/" ((top :: second) @ rest))
        (oneof_list [ ".git"; ".GIT"; ".Git"; ".teaide"; ".TEAIDE"; ".TeaIDE" ])
        (oneof_list [ [ "team" ]; [ "log" ]; [ "secrets" ]; [ "nowhere" ]; [ "TEAM"; "secrets" ] ])
        (list_size (int_range 0 3) (oneof_list [ "scim"; "events.jsonl"; "config"; "missing"; "."; "" ])))
    (fun text ->
      let workspace, _ = Lazy.force tree in
      match Workspace.Path.parse workspace text with Error (`Path Workspace.Path.Outside) -> true | Error (`Path Missing) | Ok _ -> false)

let shared =
  Test.make ~name:"the project's own files and shared settings still open" ~count:1 Gen.unit (fun () ->
      let workspace, _ = Lazy.force tree in
      List.for_all (fun text -> Result.is_ok (Workspace.Path.parse workspace text)) [ "a.ml"; "src/b.ml"; "s/b.ml"; ".teaide/agents.json"; ".teaide/threads/t.jsonl" ])

let checkout_reads =
  Test.make ~name:"a chat's checkout answers only regular files under its folder, never absolute, through .. or out by a link"
    ~count:(Pbt.count 3000) ~print:Fun.id
    Gen.(map (String.concat "/") (list_size (int_range 1 5) (oneof [ part; return "/"; return "/etc" ])))
    (fun text ->
      let _, root = Lazy.force tree in
      match Chat_files.opened root [] with
      | Error (`Chat_files (Chat_files.Gone _)) -> false
      | Ok files -> (
          match Chat_files.read files text with
          | Error (Protocol.Path_outside _ | File_missing _ | File_binary _ | File_too_large _) -> true
          | Error _ -> false
          | Ok file ->
              let real = Unix.realpath (Filename.concat root file.path) in
              Filename.is_relative text
              && (not (List.mem ".." (String.split_on_char '/' text)))
              && String.starts_with ~prefix:(root ^ "/") real
              && (Unix.stat real).st_kind = Unix.S_REG
              && file.text = In_channel.with_open_bin real In_channel.input_all))

let checkout_tree =
  Test.make ~name:"a checkout's tree lists every added file once, each right under the folders it sits in"
    ~count:(Pbt.count 500) ~print:(String.concat ", ")
    Gen.(list_size (int_range 0 30) (map (String.concat "/") (list_size (int_range 1 4) (oneof_list [ "a"; "b"; "lib"; "x.ml"; "y.ml" ]))))
    (fun added ->
      let empty = Pbt.temp_dir "teaide-pbt-tree" in
      let files = List.sort_uniq compare added in
      let clean =
        List.filter (fun path -> not (List.exists (fun other -> String.starts_with ~prefix:(path ^ "/") other) files)) files
      in
      let changes =
        List.map
          (fun file : Protocol.chat_change ->
            { diff = Diff_id "d1"; file; status = Change_added; before = ""; after = "text"; standing = Change_undecided })
          clean
      in
      match Chat_files.opened empty changes with
      | Error _ -> false
      | Ok checkout ->
          let tree = Chat_files.tree checkout in
          let listed = List.filter_map (fun (entry : Protocol.chat_tree_entry) -> match entry.kind with Tree_file -> Some entry.path | Tree_folder -> None) tree.entries in
          let rec placed above = function
            | [] -> true
            | (entry : Protocol.chat_tree_entry) :: rest ->
                let folder = String.concat "/" (List.filteri (fun index _ -> index < entry.depth) (String.split_on_char '/' entry.path)) in
                let above = List.filteri (fun index _ -> index < entry.depth) above in
                List.length above = entry.depth
                && String.concat "/" above = folder
                && placed (match entry.kind with Tree_folder -> above @ [ entry.name ] | Tree_file -> above) rest
          in
          listed = List.sort_uniq compare clean && tree.more = 0 && placed [] tree.entries)

let () = Pbt.run [ paths; private_unprobed; shared; checkout_reads; checkout_tree ]
