type served = { server : string; symbols : Symbol.t list }
type entry = { path : string; outline : Outline.t option; served : served option }
type file = { path : string; module_name : string option; definitions : int; server : string option }
type source = Lexical | Server of string
type definition = { name : string; path : string; line : int; kind : string; detail : string; source : source }
type place = On_disk | Temporary
type error = Unwritable of string
type t = { database : Database.t; root : string }

(** A file as it was read: its size and time then, and when it was read. *)
type kept = { size : int; mtime : float; read_at : float }

let opened place root =
  let folder = List.fold_left Filename.concat root [ ".teaide"; "index" ] in
  let rec removed path =
    match (Unix.lstat path).st_kind with
    | S_DIR ->
        Array.iter (fun name -> removed (Filename.concat path name)) (Sys.readdir path);
        Sys.rmdir path
    | _ -> Sys.remove path
    | exception Unix.Unix_error _ -> ()
  in
  let place =
    match place with
    | Temporary -> Database.Temporary
    | On_disk ->
        List.iter (fun older -> try removed (Filename.concat folder older) with Sys_error _ -> ()) [ "tree.json"; "objects" ];
        File (Filename.concat folder "code-1.db")
  in
  { database = Database.opened place; root }

let grafted t ~onto = { t with root = onto }
let root t = t.root
let written result = Result.map_error (fun (`Database (Database.Failed report)) -> `Index (Unwritable report)) result

let gathered read =
  let found = ref [] in
  read (fun row -> found := row :: !found);
  List.rev !found

let within t ~none read =
  Database.reading t.database ~none (fun connection -> Option.fold ~none ~some:(read connection) (Statements.Db.tree_of_root connection ~root:t.root))

let refreshed t =
  let known = Hashtbl.create 1024 in
  within t ~none:() (fun connection tree ->
      Statements.Db.read_files connection ~tree (fun ~path ~size ~mtime ~read_at -> Hashtbl.replace known path { size = Int64.to_int size; mtime; read_at }));
  let gone = Hashtbl.copy known in
  let changed =
    List.filter_map
      (fun path ->
        match Unix.stat (Filename.concat t.root path) with
        | exception Unix.Unix_error _ -> None
        | { st_size = size; st_mtime = mtime; _ } ->
            Hashtbl.remove gone path;
            ( match Hashtbl.find_opt known path with
            | Some kept when kept.size = size && kept.mtime = mtime && mtime < kept.read_at -. 1. -> None
            | Some _ | None -> Some path ))
      (List.filteri (fun at _ -> at < 20_000) (Files.listed t.root))
  in
  match (changed, Hashtbl.length gone) with
  | [], 0 -> Ok ()
  | _, _ ->
      written
        (Database.writing t.database (fun connection ->
             ignore (Statements.Db.add_tree connection ~root:t.root);
             let body_of path text =
               let hash = Digest.to_hex (Digest.string (String.lowercase_ascii (Filename.extension path) ^ "\000" ^ text)) in
               match Statements.Db.text_of_hash connection ~hash with
               | Some body -> Some body
               | None ->
                   let outline = Option.map (fun language -> Outline.read language text) (Language.of_path path) in
                   ignore
                     (Statements.Db.add_text connection ~hash
                        ~module_name:(Option.bind outline (fun (outline : Outline.t) -> outline.module_name))
                        ~definitions:(Option.map (fun (outline : Outline.t) -> Int64.of_int (List.length outline.definitions)) outline));
                   let body = Statements.Db.text_of_hash connection ~hash in
                   Option.iter
                     (fun body ->
                       Option.iter
                         (fun (outline : Outline.t) ->
                           List.iter
                             (fun ({ name; line; signature } : Outline.definition) -> ignore (Statements.Db.add_outlined connection ~body ~line:(Int64.of_int line) ~name ~signature))
                             outline.definitions)
                         outline)
                     body;
                   body
             in
             Option.iter
               (fun tree ->
                 Hashtbl.iter (fun path _ -> ignore (Statements.Db.drop_file connection ~tree ~path)) gone;
                 List.iter
                   (fun path ->
                     let read_at = Unix.gettimeofday () in
                     match Unix.stat (Filename.concat t.root path) with
                     | exception Unix.Unix_error _ -> ignore (Statements.Db.drop_file connection ~tree ~path)
                     | { st_size = size; st_mtime = mtime; _ } ->
                         let body = Option.bind (Files.text t.root path) (body_of path) in
                         ignore (Statements.Db.keep_file connection ~tree ~path ~body ~size:(Int64.of_int size) ~mtime ~read_at))
                   changed)
               (Statements.Db.tree_of_root connection ~root:t.root);
             List.iter
               (fun (tree, root) ->
                 match Sys.file_exists root with
                 | true -> ()
                 | false ->
                     ignore (Statements.Db.drop_files_of_tree connection ~tree);
                     ignore (Statements.Db.drop_tree connection ~tree))
               (gathered (fun row -> Statements.Db.roots connection (fun ~id ~root -> row (id, root))));
             List.iter
               (fun body ->
                 ignore (Statements.Db.drop_outlined_of connection ~body);
                 ignore (Statements.Db.drop_symbols_of connection ~body);
                 ignore (Statements.Db.drop_text connection ~body))
               (gathered (fun row -> Statements.Db.unused_texts connection (fun ~id -> row id)))))

let files t =
  within t ~none:[] (fun connection tree ->
      gathered (fun row ->
          Statements.Db.files_of_tree connection ~tree (fun ~path ~module_name ~definitions ~server ->
              row { path; module_name; definitions = Option.fold ~none:0 ~some:Int64.to_int definitions; server })))

let entry t path =
  let read connection tree =
    match Statements.Db.text_of_file connection ~tree ~path with
    | None -> Option.map (fun _ -> { path; outline = None; served = None }) (Statements.Db.file_at connection ~tree ~path)
    | Some (body, _, module_name, definitions, server) ->
        let outline =
          Option.map
            (fun _ ->
              {
                Outline.module_name;
                definitions = gathered (fun row -> Statements.Db.outlined_of connection ~body (fun ~line ~name ~signature -> row { Outline.name; line = Int64.to_int line; signature }));
              })
            definitions
        in
        let symbols () =
          gathered (fun row ->
              Statements.Db.symbols_of connection ~body (fun ~line ~depth ~name ~kind ~detail -> row { Symbol.name; kind; detail; line = Int64.to_int line; depth = Int64.to_int depth }))
        in
        Some { path; outline; served = Option.map (fun server -> { server; symbols = symbols () }) server }
  in
  within t ~none:None read

let unserved t =
  List.filter
    (fun (path, _) -> Option.is_some (Option.bind (Language.of_path path) Language.server))
    (within t ~none:[] (fun connection tree -> gathered (fun row -> Statements.Db.unserved_files connection ~tree (fun ~path ~hash -> row (path, hash)))))

let served t given =
  written
    (Database.writing t.database (fun connection ->
         Option.iter
           (fun tree ->
             List.iter
               (fun (hash, (file : Symbol.file)) ->
                 match Statements.Db.text_of_file connection ~tree ~path:file.path with
                 | Some (body, now, _, _, _) when now = hash ->
                     ignore (Statements.Db.drop_symbols_of connection ~body);
                     ignore (Statements.Db.serve_text connection ~server:(Some file.server) ~body);
                     List.iter
                       (fun ({ name; kind; detail; line; depth } : Symbol.t) ->
                         ignore (Statements.Db.add_symbol connection ~body ~line:(Int64.of_int line) ~depth:(Int64.of_int depth) ~name ~kind ~detail))
                       file.symbols
                 | Some _ | None -> ())
               given)
           (Statements.Db.tree_of_root connection ~root:t.root)))

(** A definition as found, and how deep it is nested. *)
type candidate = { depth : int; definition : definition }

let named t name =
  within t ~none:[] (fun connection tree ->
      gathered (fun row ->
          Statements.Db.symbols_named connection ~name ~tree (fun ~path ~line ~depth ~name ~kind ~detail ~server ->
              row { depth = Int64.to_int depth; definition = { name; path; line = Int64.to_int line; kind; detail; source = Option.fold ~none:Lexical ~some:(fun server -> Server server) server } });
          Statements.Db.outlined_named connection ~name ~tree (fun ~path ~line ~name ~signature ->
              let kind =
                List.fold_left
                  (fun kind word ->
                    match (kind, word) with
                    | Some _, _ -> kind
                    | None, ("let" | "val" | "external" | "const" | "var") -> Some "value"
                    | None, ("def" | "fn" | "func" | "function") -> Some "function"
                    | None, ("type" | "interface" | "struct" | "enum" | "trait") -> Some "type"
                    | None, ("module" | "package" | "mod") -> Some "module"
                    | None, ("class" | "exception") -> Some word
                    | None, _ -> None)
                  None
                  (List.filteri (fun at _ -> at < 3) (String.split_on_char ' ' signature))
              in
              row { depth = 0; definition = { name; path; line = Int64.to_int line; kind = Option.value ~default:"definition" kind; detail = signature; source = Lexical } })))

let definitions t name =
  let last, qualifier =
    match String.rindex_opt name '.' with
    | Some dot -> (String.sub name (dot + 1) (String.length name - dot - 1), Some (String.sub name 0 dot))
    | None -> (name, None)
  in
  let every = named t last in
  let found = match List.filter (fun candidate -> candidate.definition.name = last) every with [] -> every | exact -> exact in
  let outside path =
    Option.fold ~none:0
      ~some:(fun qualifier ->
        let wanted = String.capitalize_ascii (Option.fold ~none:qualifier ~some:(fun dot -> String.sub qualifier (dot + 1) (String.length qualifier - dot - 1)) (String.rindex_opt qualifier '.')) in
        match String.capitalize_ascii (Filename.remove_extension (Filename.basename path)) = wanted with true -> 0 | false -> 1)
      qualifier
  in
  let interface path = match Filename.extension path with ".mli" | ".rei" -> 1 | _ -> 0 in
  let place { depth; definition } = (outside definition.path, depth, interface definition.path, definition.path, definition.line) in
  List.map (fun candidate -> candidate.definition) (List.stable_sort (fun one other -> compare (place one) (place other)) found)

let defining t name =
  let seen = Hashtbl.create 16 in
  List.filter_map
    (fun { depth; definition } ->
      match (depth, definition.source, Hashtbl.mem seen (definition.path, definition.name)) with
      | 0, Lexical, _ -> Some definition.path
      | 0, Server _, false ->
          Hashtbl.replace seen (definition.path, definition.name) ();
          Some definition.path
      | _, _, _ -> None)
    (named t name)

let relevance t text =
  let lowered = String.lowercase_ascii text in
  let holds name =
    let name = String.lowercase_ascii name and n = String.length lowered in
    let rec at k = k + n <= String.length name && (String.sub name k n = lowered || at (k + 1)) in
    n > 0 && at 0
  in
  let score = Hashtbl.create 64 in
  let seen ~path ~name =
    let given = match (name = text, holds name) with true, _ -> 3 | false, true -> 2 | false, false -> 0 in
    match given > Option.value ~default:0 (Hashtbl.find_opt score path) with true -> Hashtbl.replace score path given | false -> ()
  in
  within t ~none:() (fun connection tree ->
      let pattern = "%" ^ text ^ "%" in
      Statements.Db.outlined_holding connection ~pattern ~tree seen;
      Statements.Db.symbols_holding connection ~pattern ~tree seen);
  List.sort compare (Hashtbl.fold (fun path best found -> (path, best) :: found) score [])
