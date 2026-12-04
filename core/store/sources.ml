type place = Folder of string | Url of string
type t = { name : string; at : place; key : Key.Public.t }
type policy = Open of t list | Pinned of t list
type error = Unreadable of { path : string; report : string } | Misshaped of { path : string; source : string } | Unfetched of string

let key = "store.sources"

let parsed path json =
  let source = function
    | `Assoc fields -> (
        let text name = match List.assoc_opt name fields with Some (`String text) -> Some text | _ -> None in
        match (text "name", text "at", Option.bind (text "key") Key.Public.of_string) with
        | Some name, Some at, Some key ->
            let at =
              match (String.starts_with ~prefix:"https://" at, String.starts_with ~prefix:"file://" at) with
              | true, _ -> Url at
              | false, true -> Folder (String.sub at 7 (String.length at - 7))
              | false, false -> Folder at
            in
            Ok { name; at; key }
        | name, _, _ -> Error (`Sources (Misshaped { path; source = Option.value name ~default:"(no name)" })))
    | other -> Error (`Sources (Misshaped { path; source = Yojson.Safe.to_string other }))
  in
  match json with
  | `List items -> List.fold_right (fun item rest -> Result.bind rest (fun rest -> Result.map (fun source -> source :: rest) (source item))) items (Ok [])
  | `Null -> Ok []
  | other -> Error (`Sources (Misshaped { path; source = Yojson.Safe.to_string other }))

let read ~config =
  let ( let* ) = Result.bind in
  let file path =
    match Sys.file_exists path with
    | false -> Ok `Null
    | true -> ( match Yojson.Safe.from_file path with json -> Ok json | exception (Yojson.Json_error report | Sys_error report) -> Error (`Sources (Unreadable { path; report })))
  in
  let keyed path json = match json with `Assoc fields -> parsed path (Option.value ~default:`Null (List.assoc_opt key fields)) | _ -> Ok [] in
  let org = Filename.concat config "org" in
  let* policy = file (Filename.concat org "policy.json") in
  let locked = match policy with `Assoc fields -> (match List.assoc_opt "locks" fields with Some (`Assoc locks) -> List.assoc_opt key locks | _ -> None) | _ -> None in
  match locked with
  | Some pinned -> Result.map (fun pinned -> Pinned pinned) (parsed (Filename.concat org "policy.json") pinned)
  | None ->
      let* organization = Result.bind (file (Filename.concat org "settings.json")) (keyed (Filename.concat org "settings.json")) in
      let person_path = List.fold_left Filename.concat config [ "workspace"; "settings.json" ] in
      let* person = Result.bind (file person_path) (keyed person_path) in
      Ok (Open (organization @ List.filter (fun (mine : t) -> not (List.exists (fun (theirs : t) -> theirs.name = mine.name) organization)) person))

let listed = function Open sources | Pinned sources -> sources

let got address =
  match String.starts_with ~prefix:"https://" address with
  | false ->
      let path = match String.starts_with ~prefix:"file://" address with true -> String.sub address 7 (String.length address - 7) | false -> address in
      Lwt.return (Option.to_result ~none:(`Sources (Unreadable { path; report = "no such file" })) (Disk.read path))
  | true ->
      Lwt.catch
        (fun () ->
          Lwt.map
            (fun (status, body) ->
              match status with Unix.WEXITED 0 -> Ok body | _ -> Error (`Sources (Unfetched (address ^ ": curl could not fetch it"))))
            (Lwt_process.with_process_in ~timeout:60. ("curl", [| "curl"; "-fsSL"; "--proto"; "=https"; "--max-time"; "60"; address |]) (fun process ->
                 Lwt.bind (Lwt_io.read process#stdout) (fun body -> Lwt.map (fun status -> (status, body)) process#status))))
        (fun exn -> Lwt.return_error (`Sources (Unfetched (address ^ ": " ^ Printexc.to_string exn))))

let fetched t path =
  match (String.starts_with ~prefix:"https://" path, t.at) with
  | true, _ -> got path
  | false, Folder folder -> got (List.fold_left Filename.concat folder (List.filter (fun part -> part <> "" && part <> "..") (String.split_on_char '/' path)))
  | false, Url base -> got (base ^ (match String.ends_with ~suffix:"/" base with true -> "" | false -> "/") ^ path)

let index t = Lwt.map (fun fetched -> Result.bind fetched (Index.read ~trusted:t.key)) (fetched t "index.json")

let explained = function
  | Unreadable { path; report } -> "Could not read " ^ path ^ ": " ^ report
  | Misshaped { path; source } -> path ^ "'s store.sources has a source TeaIDE cannot read: " ^ source ^ " (it needs a name, at and key)"
  | Unfetched why -> "Could not fetch " ^ why
