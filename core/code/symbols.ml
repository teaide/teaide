open Jsonkit.Primitives

type paths = { paths : string list } [@@deriving to_json]

module Wire = struct
  open Derived.Lenient

  type server = { language : string option; [@option] state : string option; [@option] path : string option [@option] } [@@deriving of_json]
  type status = { servers : server list option [@option] } [@@deriving of_json]
end

let collected index ~ask =
  Result.fold ~error:ignore
    ~ok:(fun status ->
      let serving =
        match Derived.read Wire.status_of_json status with
        | Ok { servers = Some servers } ->
            List.filter_map
              (fun (server : Wire.server) ->
                match (server.language, server.state, server.path) with
                | Some language, Some "running", _ -> Some language
                | Some language, Some "idle", Some path when Filename.basename path <> "npx" -> Some language
                | _ -> None)
              servers
        | Ok _ | Error _ -> []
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
      List.iter
        (fun batch ->
          Result.iter
            (fun answer ->
              Result.iter_error
                (fun (`Index (Index.Unwritable report)) -> prerr_endline ("teaide: the symbols of the code index are not written: " ^ report))
                (Index.served index (List.filter_map (fun (file : Symbol.file) -> Option.map (fun hash -> (hash, file)) (List.assoc_opt file.path batch)) (Symbol.files answer))))
            (ask ~tool:"lsp_file_symbols" (paths_to_json { paths = List.map fst batch } :> Yojson.Safe.t)))
        (batches wanted))
    (ask ~tool:"lsp_status" Derived.no_fields)
