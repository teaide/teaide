open Jsonkit.Primitives

type paths = { paths : string list } [@@deriving to_json]

let collected index ~ask =
  let listed json = match json with `List items -> items | _ -> [] in
  Result.fold ~error:(fun _ -> index)
    ~ok:(fun status ->
      let serving =
        List.filter_map
          (fun server ->
            match (Yojson.Safe.Util.to_string_option (Yojson.Safe.Util.member "language" server), Yojson.Safe.Util.to_string_option (Yojson.Safe.Util.member "state" server), Yojson.Safe.Util.to_string_option (Yojson.Safe.Util.member "path" server)) with
            | Some language, Some "running", _ -> Some language
            | Some language, Some "idle", Some path when Filename.basename path <> "npx" -> Some language
            | _ -> None)
          (listed (Yojson.Safe.Util.member "servers" status))
      in
      let wanted =
        List.filter
          (fun (path, _) -> Option.fold ~none:false ~some:(fun language -> List.mem language serving) (Option.bind (Language.of_path path) Language.server))
          (Index.unserved index)
      in
      let rec batches = function
        | [] -> []
        | files ->
            let batch = List.filteri (fun at _ -> at < 50) files in
            batch :: batches (List.filteri (fun at _ -> at >= 50) files)
      in
      List.fold_left
        (fun index batch ->
          Result.fold ~error:(fun _ -> index)
            ~ok:(fun answer ->
              List.fold_left
                (fun index (file : Symbol.file) -> Option.fold ~none:index ~some:(fun hash -> Index.served index ~hash file) (List.assoc_opt file.path batch))
                index (Symbol.files answer))
            (ask ~tool:"lsp_file_symbols" (paths_to_json { paths = List.map fst batch } :> Yojson.Safe.t)))
        index (batches wanted))
    (ask ~tool:"lsp_status" Derived.no_fields)
