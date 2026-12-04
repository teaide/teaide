let ocamllsp () =
  let on_path = List.map (fun directory -> Filename.concat directory "ocamllsp") (String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH"))) in
  let switches =
    Option.fold ~none:[]
      ~some:(fun root ->
        match Sys.readdir root with
        | exception Sys_error _ -> []
        | names -> List.map (fun name -> List.fold_left Filename.concat root [ name; "bin"; "ocamllsp" ]) (List.sort compare (Array.to_list names)))
      (Option.fold ~none:(Option.map (fun home -> Filename.concat home ".opam") (Sys.getenv_opt "HOME")) ~some:Option.some (Sys.getenv_opt "OPAMROOT"))
  in
  List.find_opt (fun path -> match Unix.access path [ Unix.X_OK ] with () -> true | exception Unix.Unix_error _ -> false) (on_path @ switches)

let files =
  [
    ("dune-project", "(lang dune 3.0)\n");
    ("src/dune", "(library (name shapes))\n");
    ("src/shapes.mli", "type shape = Circle of float | Square of float\n\nval area : shape -> float\nval describe : shape -> string\n");
    ( "src/shapes.ml",
      "type shape = Circle of float | Square of float\n\nlet area = function Circle r -> 3.14 *. r *. r | Square s -> s *. s\n\nlet describe shape = Printf.sprintf \"%g\" (area shape)\n" );
    ("src/report.ml", "let total shapes = List.fold_left (fun sum shape -> sum +. Shapes.area shape) 0. shapes\nlet line shape = Shapes.describe shape\n");
    ("ignored/hidden.ml", "let hidden_area = 1.\n");
    (".gitignore", "_build/\nignored/\n");
  ]

let written root (path, text) =
  let full = Filename.concat root path in
  let rec made directory = match Sys.file_exists directory with true -> () | false -> made (Filename.dirname directory); Sys.mkdir directory 0o755 in
  made (Filename.dirname full);
  Out_channel.with_open_bin full (fun channel -> output_string channel text)

let failed = ref 0

let check name passed detail =
  match passed with
  | true -> print_endline ("ok    " ^ name)
  | false ->
      incr failed;
      print_endline ("FAIL  " ^ name ^ " — " ^ detail)

let connected integration root =
  let here = Sys.getcwd () in
  let into_child, into = Unix.pipe ~cloexec:true () and out, out_child = Unix.pipe ~cloexec:true () in
  Sys.chdir root;
  let pid = Unix.create_process integration [| integration; "lsp" |] into_child out_child Unix.stderr in
  Sys.chdir here;
  Unix.close into_child;
  Unix.close out_child;
  let writing = Unix.out_channel_of_descr into and reading = Unix.in_channel_of_descr out in
  let next = ref 0 and calls = ref [] in
  let request meth params =
    incr next;
    output_string writing (Yojson.Safe.to_string (`Assoc [ ("jsonrpc", `String "2.0"); ("id", `Int !next); ("method", `String meth); ("params", params) ]) ^ "\n");
    flush writing;
    let rec answered () =
      let message = Yojson.Safe.from_string (input_line reading) in
      match Yojson.Safe.Util.member "id" message with `Int id when id = !next -> message | _ -> answered ()
    in
    answered ()
  in
  ignore (request "initialize" (`Assoc []));
  let ask ~tool arguments =
    calls := !calls @ [ (tool, arguments) ];
    let result = Yojson.Safe.Util.member "result" (request "tools/call" (`Assoc [ ("name", `String tool); ("arguments", arguments) ])) in
    match Yojson.Safe.Util.member "isError" result with `Bool true -> Error (Yojson.Safe.to_string result) | _ -> Ok (Yojson.Safe.Util.member "structuredContent" result)
  in
  let asked () =
    List.concat_map
      (fun (tool, arguments) ->
        match tool with "lsp_file_symbols" -> List.map Yojson.Safe.Util.to_string (Yojson.Safe.Util.to_list (Yojson.Safe.Util.member "paths" arguments)) | _ -> [])
      !calls
  in
  let closed () =
    close_out writing;
    ignore (Unix.waitpid [] pid)
  in
  (ask, asked, (fun () -> calls := []), closed)

let timed f =
  let started = Unix.gettimeofday () in
  let value = f () in
  (value, Unix.gettimeofday () -. started)

let measured integration root =
  ignore (Unix.system (Filename.quote_command "rm" [ "-rf"; List.fold_left Filename.concat root [ ".teaide"; "index" ] ]));
  let ask, asked, _, closed = connected integration root in
  let index, cold = timed (fun () -> Code.Symbols.collected (Code.Index.built root) ~ask) in
  let symbols = List.length (asked ()) in
  closed ();
  let (), writing = timed (fun () -> Result.get_ok (Code.Index.saved index)) in
  let ask, asked, _, closed = connected integration root in
  let again, warm = timed (fun () -> Code.Symbols.collected (Code.Index.loaded root) ~ask) in
  let warm_asked = List.length (asked ()) in
  closed ();
  let size = (Unix.open_process_args_in "du" [| "du"; "-sk"; List.fold_left Filename.concat root [ ".teaide"; "index" ] |] |> input_line) in
  let objects = Array.fold_left (fun sum shard -> sum + Array.length (Sys.readdir (List.fold_left Filename.concat root [ ".teaide"; "index"; "objects"; shard ]))) 0 (Sys.readdir (List.fold_left Filename.concat root [ ".teaide"; "index"; "objects" ])) in
  let map = Code.Repo_map.drawn again (Code.History.read root) ~goal:"fix the parser" ~budget:2500 in
  let whole = Code.Repo_map.drawn again Code.History.empty ~goal:"" ~budget:1_000_000 in
  Printf.printf
    "%s\n  files %d, read by a server %d (%d asked)\n  cold (lexical + symbols): %.2f s, written in %.2f s\n  warm start (load + refresh + symbols): %.3f s, %d files asked\n  on disk: %s (%d objects)\n  map: %d bytes, %d of %d files shown; whole map %d bytes\n  header: %s\n"
    root (List.length (Code.Index.entries again))
    (List.length (List.filter (fun (entry : Code.Index.entry) -> Option.is_some entry.served) (Code.Index.entries again)))
    symbols cold writing warm warm_asked size objects (String.length map.text) map.shown map.files (String.length whole.text)
    (List.hd (String.split_on_char '\n' map.text))

let () =
  let integration = Filename.concat (Sys.getcwd ()) "../../integrations/teaide_mcp.exe" in
  match (ocamllsp (), Sys.argv) with
  | None, _ -> print_endline "skipped: no ocamllsp on PATH nor in any opam switch ($OPAMROOT or ~/.opam/*/bin), so no server can give the index symbols"
  | Some server, [| _; integration; folder |] ->
      Unix.putenv "PATH" (Filename.dirname server ^ ":" ^ Option.value ~default:"" (Sys.getenv_opt "PATH"));
      measured integration folder
  | Some server, _ ->
      Unix.putenv "PATH" (Filename.dirname server ^ ":" ^ Option.value ~default:"" (Sys.getenv_opt "PATH"));
      let root = Filename.temp_dir "teaide-index" "" in
      List.iter (written root) files;
      ignore (Unix.system (Filename.quote_command "git" [ "-C"; root; "init"; "-q" ]));
      let ask, asked_files, forget, closed = connected integration root in
      let index, cold = timed (fun () -> Code.Symbols.collected (Code.Index.built root) ~ask) in
      let served path = Option.bind (List.find_opt (fun (entry : Code.Index.entry) -> entry.path = path) (Code.Index.entries index)) (fun (entry : Code.Index.entry) -> entry.served) in
      check "ocamllsp gives the symbols of every OCaml file"
        (List.for_all (fun path -> Option.fold ~none:false ~some:(fun (served : Code.Index.served) -> served.server = "ocamllsp") (served path)) [ "src/shapes.ml"; "src/shapes.mli"; "src/report.ml" ])
        (String.concat ", " (asked_files ()));
      check "a file git ignores is never asked about" (not (List.mem "ignored/hidden.ml" (asked_files ()))) (String.concat ", " (asked_files ()));
      let map = (Code.Repo_map.drawn index Code.History.empty ~goal:"fix the area of shapes" ~budget:2500).text in
      check "the map says its symbols come from ocamllsp" (String.starts_with ~prefix:"Repository map (symbols from ocamllsp)" map) map;
      (match Code.Index.definitions index "Shapes.area" with
      | first :: _ ->
          check "Shapes.area is defined in src/shapes.ml at line 3, from ocamllsp"
            (first.path = "src/shapes.ml" && first.line = 3 && first.source = Server "ocamllsp")
            (Printf.sprintf "%s:%d %s" first.path first.line first.kind)
      | [] -> check "Shapes.area is defined" false "no definition");
      check "the index is written" (Result.is_ok (Code.Index.saved index)) "unwritable";
      forget ();
      let again, warm = timed (fun () -> Code.Symbols.collected (Code.Index.loaded root) ~ask) in
      check "a restart asks the server about no file" (asked_files () = []) (String.concat ", " (asked_files ()));
      check "a restart keeps the same index" (Code.Index.entries again = Code.Index.entries index) "entries differ";
      written root ("src/report.ml", "let total shapes = List.fold_left (fun sum shape -> sum +. Shapes.area shape) 0. shapes\nlet biggest = 1.\n");
      forget ();
      let changed = Code.Symbols.collected (Code.Index.refreshed again) ~ask in
      check "a changed file and only it is asked about again" (asked_files () = [ "src/report.ml" ]) (String.concat ", " (asked_files ()));
      check "its new symbol is found" (List.exists (fun (definition : Code.Index.definition) -> definition.path = "src/report.ml") (Code.Index.definitions changed "biggest")) "no biggest";
      Printf.printf "cold %.2f s, warm %.3f s\n" cold warm;
      closed ();
      ignore (Unix.system (Filename.quote_command "rm" [ "-rf"; root ]));
      exit (match !failed with 0 -> 0 | _ -> 1)
