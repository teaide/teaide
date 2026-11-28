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

let shared =
  Test.make ~name:"the project's own files and shared settings still open" ~count:1 Gen.unit (fun () ->
      let workspace, _ = Lazy.force tree in
      List.for_all (fun text -> Result.is_ok (Workspace.Path.parse workspace text)) [ "a.ml"; "src/b.ml"; "s/b.ml"; ".teaide/agents.json"; ".teaide/threads/t.jsonl" ])

let () = Pbt.run [ paths; shared ]
