type listed = { source : Sources.t; index : Index.t }
type t = { policy : Sources.policy; listed : listed list; unread : (string * string) list }

let read ~config =
  match Sources.read ~config with
  | Error _ as failed -> Lwt.return failed
  | Ok policy ->
      Lwt.map
        (fun read ->
          Ok
            {
              policy;
              listed = List.filter_map (function source, Ok index -> Some { source; index } | _, Error _ -> None) read;
              unread =
                List.filter_map
                  (function
                    | (source : Sources.t), Error (`Index error) -> Some (source.name, Index.explained error)
                    | source, Error (`Sources error) -> Some (source.name, Sources.explained error)
                    | _, Ok _ -> None)
                  read;
            })
        (Lwt_list.map_p (fun source -> Lwt.map (fun index -> (source, index)) (Sources.index source)) (Sources.listed policy))

let authors ?listed ~config t =
  List.fold_left
    (fun authors store ->
      match store.source.at, listed with
      | Sources.Bundled, None -> authors
      | Sources.Bundled, Some hash when not (List.exists (fun entry -> Package.Hash.equal hash (Index.latest entry).hash) store.index.entries) -> authors
      | _ -> Authors.union authors (Index.authors store.index))
    (Result.value ~default:Authors.empty (Authors.read ~config))
    t.listed

let entry t named =
  let store, name = match String.index_opt named '/' with Some at -> (Some (String.sub named 0 at), String.sub named (at + 1) (String.length named - at - 1)) | None -> (None, named) in
  Option.bind (Apps.App.Name.of_string name) (fun name ->
      List.find_map
        (fun listed ->
          match store with
          | Some store when store <> listed.source.name -> None
          | Some _ | None -> Option.map (fun entry -> (listed.source, entry)) (Index.find listed.index name))
        t.listed)

let search t ~words ~kind =
  let wanted = List.filter (fun word -> word <> "") (String.split_on_char ' ' (String.lowercase_ascii words)) in
  let contains text word =
    let text = String.lowercase_ascii text in
    let rec from at = at + String.length word <= String.length text && (String.sub text at (String.length word) = word || from (at + 1)) in
    from 0
  in
  List.concat_map
    (fun listed ->
      List.filter_map
        (fun (entry : Index.entry) ->
          let said = String.concat " " ([ Apps.App.Name.to_string entry.name; entry.title; entry.summary ] @ entry.tags @ List.map Apps.App.Kind.to_string (fst entry.kinds :: snd entry.kinds)) in
          match (List.for_all (contains said) wanted, kind) with
          | true, None -> Some (listed.source, entry)
          | true, Some kind when List.mem kind (fst entry.kinds :: snd entry.kinds) -> Some (listed.source, entry)
          | true, Some _ | false, _ -> None)
        listed.index.entries)
    t.listed

let package source entry =
  Lwt.map
    (fun fetched -> Result.bind fetched Package.of_bytes)
    (Sources.fetched source (Index.latest entry).file)
