type place = Bundled | Folder of string | Url of string
type t = { name : string; at : place; key : Key.Public.t }
type policy = Open of t list | Pinned of t list
type error = Unreadable of { path : string; report : string } | Misshaped of { path : string; source : string } | Unfetched of string

(** Where store sources are listed: the settings files and the organisation's policy, each read only when it has its type. *)
module File = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type source = { name : string option; [@option] [@drop_default] at : string option; [@option] [@drop_default] key : string option [@option] [@drop_default] }
  [@@deriving of_json]

  type settings = { sources : Derived.Foreign.t option [@key "store.sources"] [@option] [@drop_default] } [@@deriving json]
  type policy = { locks : settings option [@option] [@drop_default] } [@@deriving of_json]
end

let parsed path (json : Yojson.Basic.t) =
  let source (Derived.Foreign.Foreign item as given) =
    let misshaped name = Error (`Sources (Misshaped { path; source = Option.value name ~default:"(no name)" })) in
    match Derived.Foreign.read File.source_of_json given with
    | Ok { name = Some name; at = Some at; key = Some key } ->
        let at =
          match (String.starts_with ~prefix:"https://" at, String.starts_with ~prefix:"file://" at) with
          | true, _ -> Url at
          | false, true -> Folder (String.sub at 7 (String.length at - 7))
          | false, false -> Folder at
        in
        Option.fold ~none:(misshaped (Some name)) ~some:(fun key -> Ok { name; at; key }) (Key.Public.of_string key)
    | Ok { name; _ } -> misshaped name
    | Error _ -> Error (`Sources (Misshaped { path; source = Yojson.Basic.to_string item }))
  in
  match json with
  | `List items -> List.fold_right (fun item rest -> Result.bind rest (fun rest -> Result.map (fun source -> source :: rest) (source (Foreign item)))) items (Ok [])
  | `Null -> Ok []
  | other -> Error (`Sources (Misshaped { path; source = Yojson.Basic.to_string other }))

let read ~config =
  let open Result.Syntax in
  let file path =
    match Sys.file_exists path with
    | false -> Ok (File.settings_to_json { sources = None } :> Yojson.Safe.t)
    | true -> ( match Yojson.Safe.from_file path with json -> Ok json | exception (Yojson.Json_error report | Sys_error report) -> Error (`Sources (Unreadable { path; report })))
  in
  let listing (settings : File.settings) = Option.fold ~none:`Null ~some:(fun (Derived.Foreign.Foreign sources) -> sources) settings.sources in
  let keyed path json =
    match Derived.read File.settings_of_json json with
    | Ok { sources = None } -> Ok None
    | Ok settings -> Result.map Option.some (parsed path (listing settings))
    | Error _ -> Ok (Some [])
  in
  let org = Filename.concat config "org" in
  let* policy = file (Filename.concat org "policy.json") in
  let locked = Option.bind (Result.to_option (Derived.read File.policy_of_json policy)) (fun (policy : File.policy) -> Option.bind policy.locks (fun locks -> locks.sources)) in
  match locked with
  | Some (Foreign pinned) -> Result.map (fun pinned -> Pinned pinned) (parsed (Filename.concat org "policy.json") pinned)
  | None ->
      let* organization = Result.bind (file (Filename.concat org "settings.json")) (keyed (Filename.concat org "settings.json")) in
      let person_path = List.fold_left Filename.concat config [ "workspace"; "settings.json" ] in
      let* person = Result.bind (file person_path) (keyed person_path) in
      match organization, person with
      | None, None ->
          let* key = Option.to_result ~none:(`Sources (Unfetched "built-in store key"))
              (Key.Public.of_string "ed25519:JyZrqD5aPk5J3uDj_6msy-yIv0B-XYOGtxCD0PL8794") in
          Ok (Open [ { name = "bundled"; at = Bundled; key } ])
      | _ ->
          let sources = Option.value ~default:[] organization in
          Ok (Open (sources @ List.filter (fun (mine : t) -> not (List.exists (fun (theirs : t) -> theirs.name = mine.name) sources)) (Option.value ~default:[] person)))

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
            (Children.within ~limit:(Duration.of_seconds 60.) ("curl", [| "curl"; "-fsSL"; "--proto"; "=https"; "--max-time"; "60"; address |]) (fun process ->
                 Lwt.bind (Lwt_io.read process#stdout) (fun body -> Lwt.map (fun status -> (status, body)) process#status))))
        (fun exn -> Lwt.return_error (`Sources (Unfetched (address ^ ": " ^ Printexc.to_string exn))))

let fetched t path =
  match (String.starts_with ~prefix:"https://" path, t.at) with
  | _, Bundled -> Lwt.return (Option.to_result ~none:(`Sources (Unfetched path)) (Bundled.file path))
  | true, _ -> got path
  | false, Folder folder -> got (List.fold_left Filename.concat folder (List.filter (fun part -> part <> "" && part <> "..") (String.split_on_char '/' path)))
  | false, Url base -> got (base ^ (match String.ends_with ~suffix:"/" base with true -> "" | false -> "/") ^ path)

let index t = Lwt.map (fun fetched -> Result.bind fetched (Index.read ~trusted:t.key)) (fetched t "index.json")

let explained = function
  | Unreadable { path; report } -> "Could not read " ^ path ^ ": " ^ report
  | Misshaped { path; source } -> path ^ "'s store.sources has a source TeaIDE cannot read: " ^ source ^ " (it needs a name, at and key)"
  | Unfetched why -> "Could not fetch " ^ why
