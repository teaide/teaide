open QCheck2

let name = Gen.(map (fun letters -> "w" ^ String.concat "" letters) (list_size (int_range 2 6) (map (String.make 1) (char_range 'a' 'z'))))
let plant = Gen.(map (fun letters -> "zq" ^ String.concat "" letters) (list_size (pure 6) (map (String.make 1) (char_range 'a' 'z'))))

let templates = function
  | ".ml" -> [ "let NAME x = x + 1"; "type NAME = A | B"; "  let inner = 2"; "(* let hidden = 3 *)"; "module NAME = struct end"; "" ]
  | ".mli" -> [ "val NAME : int -> int"; "type NAME"; "(** About NAME. *)" ]
  | ".ts" -> [ "export function NAME(a: number): number {"; "  return a;"; "}"; "export const NAME = (x: string) => x;"; "interface NAME {" ]
  | ".py" -> [ "def NAME(x):"; "    return x"; "class NAME:"; "# NAME" ]
  | ".go" -> [ "func NAME(x int) int {"; "type NAME struct {"; "}" ]
  | ".rs" -> [ "pub fn NAME(x: u32) -> u32 {"; "struct NAME;"; "}" ]
  | ".elm" -> [ "NAME : Int -> Int"; "type alias NAME = Int"; "" ]
  | _ -> [ "# NAME"; "some text about NAME" ]

let replaced name template =
  let buffer = Buffer.create 64 and n = String.length template in
  let rec from at =
    match (at >= n, at + 4 <= n && String.sub template at 4 = "NAME") with
    | true, _ -> ()
    | false, true ->
        Buffer.add_string buffer name;
        from (at + 4)
    | false, false ->
        Buffer.add_char buffer template.[at];
        from (at + 1)
  in
  from 0;
  Buffer.contents buffer

let source extension =
  Gen.(map (fun lines -> String.concat "\n" lines ^ "\n") (list_size (int_range 0 12) (map2 replaced name (oneof_list (templates extension)))))

let file =
  Gen.(
    bind (triple (oneof_list [ ""; "src/"; "lib/"; "src/deep/"; "docs/" ]) name (oneof_list [ ".ml"; ".mli"; ".ts"; ".py"; ".go"; ".rs"; ".elm"; ".md" ])) (fun (folder, stem, extension) ->
        map (fun text -> (folder ^ stem ^ extension, text)) (source extension)))

let files = Gen.(map (fun files -> List.sort_uniq (fun (one, _) (other, _) -> compare one other) files) (list_size (int_range 1 14) file))
let print_files files = String.concat "\n" (List.map (fun (path, text) -> Printf.sprintf "%s: %S" path text) files)

let written root (path, text) =
  let full = Filename.concat root path in
  let rec made directory = match Sys.file_exists directory with true -> () | false -> made (Filename.dirname directory); Sys.mkdir directory 0o755 in
  made (Filename.dirname full);
  Out_channel.with_open_bin full (fun channel -> output_string channel text)

let fixture files =
  let root = Filename.temp_dir "teaide-code" "" in
  List.iter (written root) files;
  root

let rec removed path =
  match Sys.is_directory path with
  | true ->
      Array.iter (fun name -> removed (Filename.concat path name)) (Sys.readdir path);
      Sys.rmdir path
  | false -> Sys.remove path
  | exception Sys_error _ -> ()

let within root f = Fun.protect ~finally:(fun () -> removed root) (fun () -> f root)
let words = [ "fix"; "the"; "parser"; "so"; "that"; "every"; "query"; "lexer"; "types"; "and"; "tests"; "pass"; "in" ]

let git root arguments = ignore (Unix.system (Filename.quote_command "git" ("-C" :: root :: arguments) ^ " >/dev/null 2>&1"))

let symbols_of root path =
  let stem = String.sub (Digest.to_hex (Digest.string (In_channel.with_open_bin (Filename.concat root path) In_channel.input_all))) 0 8 in
  [
    { Code.Symbol.name = "made_" ^ stem; kind = "function"; detail = "int -> int"; line = 1; depth = 0 };
    { name = "shared"; kind = "value"; detail = ""; line = 2; depth = 0 };
    { name = "inner_" ^ stem; kind = "field"; detail = ""; line = 3; depth = 1 };
  ]

let asking root asked ~tool arguments =
  match tool with
  | "lsp_status" ->
      Ok
        (`Assoc
           [
             ( "servers",
               `List
                 (List.map
                    (fun language -> `Assoc [ ("language", `String language); ("state", `String "running"); ("path", `String ("/bin/" ^ language ^ "-server")) ])
                    [ "ocaml"; "typescript"; "python"; "elm" ]) );
           ])
  | "lsp_file_symbols" ->
      let paths = List.filter_map (function `String path -> Some path | _ -> None) (match Yojson.Safe.Util.member "paths" arguments with `List paths -> paths | _ -> []) in
      asked := !asked @ paths;
      Ok
        (`Assoc
           [
             ( "files",
               `List
                 (List.map
                    (fun path ->
                      `Assoc
                        [
                          ("path", `String path);
                          ("server", `String "fakelsp");
                          ( "symbols",
                            `List
                              (List.map
                                 (fun (symbol : Code.Symbol.t) ->
                                   `Assoc [ ("name", `String symbol.name); ("kind", `String symbol.kind); ("detail", `String symbol.detail); ("line", `Int symbol.line); ("depth", `Int symbol.depth) ])
                                 (symbols_of root path)) );
                        ])
                    paths) );
           ])
  | _ -> Error "unknown tool"

let served_in order index =
  List.fold_left
    (fun index (path, hash) -> Code.Index.served index ~hash { Code.Symbol.path; server = "fakelsp"; symbols = symbols_of (Code.Index.root index) path })
    index (order (Code.Index.unserved index))

let defined_everywhere index =
  List.concat_map
    (fun (entry : Code.Index.entry) ->
      List.concat_map (fun name -> Code.Index.definitions index name) ("shared" :: Option.fold ~none:[] ~some:(fun (served : Code.Index.served) -> List.map (fun (symbol : Code.Symbol.t) -> symbol.name) served.symbols) entry.served))
    (Code.Index.entries index)

let () =
  Pbt.run
    [
      Test.make ~name:"code: the map never exceeds its token budget" ~count:(Pbt.count 60) ~print:(fun (files, budget, _) -> Printf.sprintf "budget %d\n%s" budget (print_files files))
        Gen.(triple files (int_range 0 3000) (list_size (int_range 0 8) (oneof_list words)))
        (fun (files, budget, goal) ->
          within (fixture files) (fun root ->
              let map = Code.Repo_map.drawn (Code.Index.built root) Code.History.empty ~goal:(String.concat " " goal) ~budget in
              Code.Repo_map.tokens map.text <= budget));
      Test.make ~name:"code: a file the goal names by its path ranks first" ~count:(Pbt.count 60) ~print:(fun (files, at, _, _) -> Printf.sprintf "named %d\n%s" at (print_files files))
        Gen.(quad files (int_range 0 13) (list_size (int_range 0 6) (oneof_list words)) (list_size (int_range 0 6) (oneof_list words)))
        (fun (files, at, before, after) ->
          let named = fst (List.nth files (at mod List.length files)) in
          within (fixture files) (fun root ->
              let ranked = Code.Repo_map.ranked (Code.Index.built root) Code.History.empty ~goal:(String.concat " " (before @ [ named ] @ after)) in
              match (ranked, Filename.extension named) with
              | first :: _, _ when first = named -> true
              | implementation :: interface :: _, ".mli" -> interface = named && implementation = Filename.remove_extension named ^ ".ml"
              | _, _ -> false));
      Test.make ~name:"code: search finds every planted name, with its definition, and nothing in ignored or deleted files" ~count:(Pbt.count 25)
        ~print:(fun (files, plant, _, _) -> Printf.sprintf "plant %s\n%s" plant (print_files files))
        Gen.(quad files plant (list_size (int_range 0 14) (int_range 0 3)) bool)
        (fun (files, plant, counts, staged) ->
          let planted =
            List.mapi
              (fun at (path, text) ->
                let count = Option.value ~default:0 (List.nth_opt counts at) in
                let lines = List.init count (fun _ -> "  use " ^ plant ^ " here") in
                let text = text ^ String.concat "" (List.map (fun line -> line ^ "\n") lines) in
                let first = List.length (String.split_on_char '\n' text) - count in
                ((path, text), List.init count (fun index -> (path, first + index))))
              files
          in
          let ignored = [ ("ignored/a.ml", "let x = " ^ plant ^ "\n"); ("trace.log", plant ^ "\n"); ("deep/ignored/b.ts", "const y = " ^ plant ^ ";\n") ] in
          let defined = ("src/defines.ml", "let " ^ plant ^ " = 1\n") in
          let root = fixture ((".gitignore", "ignored/\n*.log\n") :: defined :: ignored @ List.map fst planted) in
          within root (fun root ->
              git root [ "init"; "-q" ];
              git root [ "add"; ".gitignore"; "src" ];
              let deleted = Option.map (fun ((path, _), _) -> path) (List.find_opt (fun (_, lines) -> lines <> []) planted) in
              let changes, expected =
                match (staged, deleted) with
                | true, Some gone ->
                    ( [ Code.Search.Deleted gone; Written { path = "staged/new.py"; text = "x = 1\n" ^ plant ^ "()\n" } ],
                      ("staged/new.py", 2) :: List.filter (fun (path, _) -> path <> gone) (List.concat_map snd planted) )
                | _, _ -> ([], List.concat_map snd planted)
              in
              let expected = List.sort compare (("src/defines.ml", 1) :: expected) in
              let engines = Code.Search.Scan :: (match Code.Search.engine () with Ripgrep _ as rg -> [ rg ] | Scan -> []) in
              List.for_all
                (fun engine ->
                  let found = Code.Search.run engine ~index:(Code.Index.built root) ~staged:changes ~glob:None ~limit:200 (Code.Search.query (Option.get (Derived.Words.of_string plant))) in
                  List.sort compare (List.map (fun (hit : Code.Search.hit) -> (hit.path, hit.line)) found.hits) = expected
                  && List.for_all
                       (fun (hit : Code.Search.hit) -> hit.kind = (match hit.path with "src/defines.ml" -> Code.Search.Definition | _ -> Use))
                       found.hits)
                engines));
      Test.make ~name:"code: a refreshed index equals a fresh build after random edits" ~count:(Pbt.count 60)
        ~print:(fun (files, edits) -> Printf.sprintf "%s\nedits: %d" (print_files files) (List.length edits))
        Gen.(pair files (list_size (int_range 1 8) (pair (int_range 0 20) (oneof_weighted [ (3, map (fun text -> `Write text) (source ".ml")); (1, pure `Delete); (1, pure `Same) ]))))
        (fun (files, edits) ->
          within (fixture files) (fun root ->
              let index = Code.Index.built root in
              List.iter
                (fun (at, edit) ->
                  let path = match List.nth_opt files at with Some (path, _) -> path | None -> Printf.sprintf "src/new%d.ml" at in
                  match edit with
                  | `Write text -> written root (path, text)
                  | `Delete -> removed (Filename.concat root path)
                  | `Same -> Option.iter (fun (_, text) -> written root (path, String.map (function 'a' -> 'b' | c -> c) text)) (List.nth_opt files at))
                edits;
              Code.Index.entries (Code.Index.refreshed index) = Code.Index.entries (Code.Index.built root)));
      Test.make ~name:"code: the index on disk round-trips, symbols and all" ~count:(Pbt.count 40) ~print:(fun (files, _) -> print_files files)
        Gen.(pair files bool)
        (fun (files, half) ->
          within (fixture files) (fun root ->
              let index = served_in (fun wanted -> List.filteri (fun at _ -> half || at mod 2 = 0) wanted) (Code.Index.built root) in
              Result.is_ok (Code.Index.saved index)
              &&
              let back = Code.Index.loaded root in
              Code.Index.entries back = Code.Index.entries index
              && Code.Index.hash back = Code.Index.hash index
              && Code.Index.unserved back = Code.Index.unserved index
              && defined_everywhere back = defined_everywhere index));
      Test.make ~name:"code: after a restart, the changed file and only it is indexed again" ~count:(Pbt.count 40)
        ~print:(fun (files, at) -> Printf.sprintf "changed %d\n%s" at (print_files files))
        Gen.(pair files (int_range 0 13))
        (fun (files, at) ->
          let changed, text = List.nth files (at mod List.length files) in
          within (fixture files) (fun root ->
              let index = served_in Fun.id (Code.Index.built root) in
              Result.is_ok (Code.Index.saved index)
              &&
              (written root (changed, text ^ "\nlet zz_changed_once = 1\n");
               let asked = ref [] in
               let back = Code.Symbols.collected (Code.Index.loaded root) ~ask:(asking root asked) in
               let others (entries : Code.Index.entry list) = List.filter (fun (entry : Code.Index.entry) -> entry.path <> changed) entries in
               !asked = (match Option.bind (Code.Language.of_path changed) Code.Language.server with Some _ -> [ changed ] | None -> [])
               && others (Code.Index.entries back) = others (Code.Index.entries index))));
      Test.make ~name:"code: the same tree draws the same map, byte for byte" ~count:(Pbt.count 40)
        ~print:(fun (files, budget, _) -> Printf.sprintf "budget %d\n%s" budget (print_files files))
        Gen.(triple files (int_range 0 3000) (list_size (int_range 0 6) (oneof_list words)))
        (fun (files, budget, goal) ->
          within (fixture files) (fun root ->
              let goal = String.concat " " goal in
              let one = served_in Fun.id (Code.Index.built root) and other = served_in List.rev (Code.Index.built root) in
              let drawn index = (Code.Repo_map.drawn index Code.History.empty ~goal ~budget).text in
              Result.is_ok (Code.Index.saved one)
              && drawn one = drawn other
              && drawn one = drawn (Code.Index.loaded root)
              && drawn (Code.Index.built root) = drawn (Code.Index.built root)));
      Test.make ~name:"code: symbols never come from files git ignores or from .teaide" ~count:(Pbt.count 25) ~print:print_files files (fun files ->
          let hidden = [ ("ignored/a.ml", "let made_a = 1\n"); ("trace.log", "made_trace\n"); ("deep/ignored/b.ts", "export const made_b = 1;\n"); (".teaide/index/x.ml", "let made_x = 1\n"); (".teaide/worktrees/a1/src/y.ml", "let made_y = 1\n") ] in
          within (fixture ((".gitignore", "ignored/\n*.log\n") :: hidden @ files)) (fun root ->
              git root [ "init"; "-q" ];
              let asked = ref [] in
              let index = Code.Symbols.collected (Code.Index.built root) ~ask:(asking root asked) in
              let outside path = List.mem_assoc path hidden in
              (not (List.exists outside !asked))
              && (not (List.exists (fun (entry : Code.Index.entry) -> outside entry.path) (Code.Index.entries index)))
              && List.for_all (fun name -> Code.Index.definitions index name = []) [ "made_a"; "made_b"; "made_x"; "made_y"; "made_trace" ]
              && List.for_all (fun (path, _) -> List.mem path !asked || Option.bind (Code.Language.of_path path) Code.Language.server = None) files));
      Test.make ~name:"code: a search and a symbol are read with an option given, null or left out, and a blank one is refused" ~count:(Pbt.count 200)
        ~print:Print.(triple string (option int) string)
        Gen.(triple Pbt.utf8 (option (int_range (-5) 300)) (oneof_list [ "left out"; "null"; "" ]))
        (fun (text, limit, glob) ->
          let given key = `Assoc ((key, `String text) :: ("limit", Option.fold ~none:`Null ~some:(fun limit -> `Int limit) limit) :: (match glob with "null" -> [ ("glob", `Null) ] | "" -> [ ("glob", `String "") ] | _ -> [])) in
          let within most default = max 1 (min most (Option.value ~default limit)) in
          Option.fold (Derived.Words.of_string text)
            ~none:(Result.is_error (Code.Tool.asked (given "query")) && Result.is_error (Code.Tool.named (given "name")))
            ~some:(fun words ->
              Code.Tool.asked (given "query") = Ok { query = Code.Search.query words; glob = None; limit = within 200 40 }
              && Code.Tool.named (given "name") = Ok { name = String.trim text; most = within 100 20 }));
    ]
