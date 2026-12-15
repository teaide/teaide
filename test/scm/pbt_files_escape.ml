open QCheck2

let fixture =
  lazy
    (let base = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "teaide-files-escape-%d" (Unix.getpid ())) in
     let root = Filename.concat base "project" and outside = Filename.concat base "outside" in
     at_exit (fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote base)));
     List.iter (fun dir -> ignore (Sys.command ("mkdir -p " ^ Filename.quote dir))) [ Filename.concat root ".git"; Filename.concat root ".teaide/team/secrets"; Filename.concat root "src"; outside ];
     List.iter
       (fun (path, text) -> Out_channel.with_open_bin path (fun channel -> output_string channel text))
       [ (Filename.concat root ".git/config", "[core]\n"); (Filename.concat root ".teaide/team/secrets/scim", "FAKE"); (Filename.concat root "src/a.ml", "a\n"); (Filename.concat outside "secret.txt", "outside\n") ];
     Unix.symlink outside (Filename.concat root "escape");
     Unix.symlink (Filename.concat outside "missing.txt") (Filename.concat root "dangling");
     Unix.symlink ".teaide/team/secrets" (Filename.concat root "vault");
     (root, outside))

let part = Gen.oneof_list [ "escape"; "dangling"; "vault"; ".git"; ".Git"; ".GIT"; ".teaide"; ".TEAIDE"; "team"; "secrets"; "scim"; "config"; "src"; "a.ml"; "new.ml"; "secret.txt"; "x" ]
let tool = Gen.oneof_list [ "read_file"; "write_file"; "create_file"; "create_directory"; "rename_path"; "delete_path"; "file_info"; "edit_file" ]

let escapes =
  Test.make ~name:"no workspace file tool reads or changes anything outside the root, in .git or in .teaide's private state, through links and case"
    ~count:(Pbt.count 1500)
    ~print:Print.(pair string string)
    Gen.(pair tool (map (String.concat "/") (list_size (int_range 1 3) part)))
    (fun (name, path) ->
      let root, outside = Lazy.force fixture in
      let before = Sys.readdir outside |> Array.to_list |> List.sort compare in
      let config = In_channel.with_open_bin (Filename.concat root ".git/config") In_channel.input_all in
      let arguments =
        match name with
        | "rename_path" -> `Assoc [ ("from", `String "src/a.ml"); ("to", `String path) ]
        | "edit_file" -> `Assoc [ ("path", `String path); ("edits", `List []) ]
        | _ -> `Assoc [ ("path", `String path); ("text", `String "INJECTED") ]
      in
      let answer = List.find_map (fun (tool : Tool.t) -> if tool.name = name then Some (tool.run arguments) else None) (Files.tools root) in
      (if not (Sys.file_exists (Filename.concat root "src/a.ml")) then
         ignore (Sys.command ("mkdir -p " ^ Filename.quote (Filename.concat root "src")));
       if not (Sys.file_exists (Filename.concat root "src/a.ml")) then
         Out_channel.with_open_bin (Filename.concat root "src/a.ml") (fun channel -> output_string channel "a\n"));
      let read_secret =
        match answer with
        | Some (Ok json) -> String.length (Yojson.Basic.to_string json) > 0 && (let text = Yojson.Basic.to_string json in List.exists (fun secret -> let n = String.length secret in let rec at i = i + n <= String.length text && (String.sub text i n = secret || at (i + 1)) in at 0) [ "FAKE"; "outside\\n"; "[core]" ])
        | Some (Error _) | None -> false
      in
      let after = Sys.readdir outside |> Array.to_list |> List.sort compare in
      before = after
      && In_channel.with_open_bin (Filename.concat outside "secret.txt") In_channel.input_all = "outside\n"
      && In_channel.with_open_bin (Filename.concat root ".git/config") In_channel.input_all = config
      && In_channel.with_open_bin (Filename.concat root ".teaide/team/secrets/scim") In_channel.input_all = "FAKE"
      && not read_secret)

let () = Pbt.run [ escapes ]
