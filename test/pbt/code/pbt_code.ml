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
                  let found = Code.Search.run engine ~root ~staged:changes ~glob:None ~limit:200 (Option.get (Code.Search.query plant)) in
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
    ]
