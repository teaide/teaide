type t = { folder : string }

let of_app ~config name = { folder = List.fold_left Filename.concat config [ "apps"; Apps.App.Name.to_string name; "data" ] }
let folder t = t.folder

module Path = struct
  type t = string list

  let of_string text =
    let parts = String.split_on_char '/' text in
    let fit part = part <> "" && part <> "." && part <> ".." && not (String.exists (fun char -> char = '\000' || char = '\\') part) in
    match parts with [] -> None | _ :: _ when List.for_all fit parts -> Some parts | _ :: _ -> None

  let to_string = String.concat "/"
end

module Quota = struct
  type t = Bytes of int

  let mebibyte = 1024 * 1024
  let default = Bytes (64 * mebibyte)
  let of_bytes bytes = match bytes > 0 with true -> Some (Bytes bytes) | false -> None

  (** The quotas a person set in their settings, each read only when it has its type. *)
  module Settings = struct
    open Jsonkit.Primitives
    open Derived.Lenient

    type t = {
      quotas : Derived.Foreign.t Derived.Keyed.t option; [@key "store.quotas"] [@option] [@drop_default]
      quota : int option; [@key "store.quota"] [@option] [@drop_default]
    }
    [@@deriving of_json]
  end

  let of_settings ~config name =
    let settings =
      match Yojson.Safe.from_file (List.fold_left Filename.concat config [ "workspace"; "settings.json" ]) with
      | json -> Result.to_option (Derived.read Settings.of_json json)
      | exception _ -> None
    in
    let mebibytes count = if count > 0 then Some (Bytes (count * mebibyte)) else None in
    Option.value ~default
      (Option.bind settings (fun (settings : Settings.t) ->
           List.find_map Fun.id
             [
               Option.bind settings.quotas (fun (Derived.Keyed.Keyed quotas) ->
                   Option.bind (List.assoc_opt (Apps.App.Name.to_string name) quotas) (fun quota ->
                       Option.bind (Result.to_option (Derived.Foreign.read Jsonkit.Primitives.int_of_json quota)) mebibytes));
               Option.bind settings.quota mebibytes;
             ]))
end

type error = Over_quota of { quota : Quota.t; needed : int } | Escapes of string | Unwritable of string

let located t path =
  let rec walk at = function
    | [] -> Ok at
    | part :: rest -> (
        let next = Filename.concat at part in
        match Unix.lstat next with
        | { st_kind = S_LNK; _ } -> Error (`Storage (Escapes (Path.to_string path)))
        | _ -> walk next rest
        | exception Unix.Unix_error (Unix.ENOENT, _, _) -> Ok (List.fold_left Filename.concat next rest)
        | exception Unix.Unix_error (problem, _, _) -> Error (`Storage (Unwritable (Path.to_string path ^ ": " ^ Unix.error_message problem))))
  in
  match Unix.lstat t.folder with
  | { st_kind = S_LNK; _ } -> Error (`Storage (Escapes (Path.to_string path)))
  | _ | (exception Unix.Unix_error _) -> walk t.folder path

let used t = Disk.size t.folder

let written t (Quota.Bytes limit as quota) path text =
  Result.bind (located t path) (fun place ->
      let before = match Unix.lstat place with { st_kind = S_REG; st_size; _ } -> st_size | _ -> 0 | exception Unix.Unix_error _ -> 0 in
      let needed = used t - before + String.length text in
      match needed > limit with
      | true -> Error (`Storage (Over_quota { quota; needed }))
      | false -> (
          match Disk.replaced place text with
          | () -> Ok ()
          | exception (Sys_error report | Unix.Unix_error (_, _, report)) -> Error (`Storage (Unwritable report))))

let removed t path =
  Result.bind (located t path) (fun place ->
      match Sys.remove place with
      | () -> Ok ()
      | exception Sys_error _ when not (Sys.file_exists place) -> Ok ()
      | exception Sys_error report -> Error (`Storage (Unwritable report)))

let files t =
  let rec walk relative =
    let at = List.fold_left Filename.concat t.folder relative in
    match Sys.readdir at with
    | exception Sys_error _ -> []
    | names ->
        List.concat_map
          (fun name ->
            let inner = relative @ [ name ] in
            match Unix.lstat (Filename.concat at name) with
            | { st_kind = S_DIR; _ } -> walk inner
            | { st_kind = S_REG; _ } -> Option.fold ~none:[] ~some:(fun text -> [ (inner, text) ]) (Disk.read (Filename.concat at name))
            | _ | (exception Unix.Unix_error _) -> [])
          (List.sort String.compare (Array.to_list names))
  in
  walk []

let bound t os =
  match Disk.folder t.folder with
  | exception (Sys_error report | Unix.Unix_error (_, _, report)) -> Error (`Storage (Unwritable report))
  | () ->
      Result.map_error
        (fun report -> `Storage (Unwritable report))
        (Result.bind (Os.binding "data" t.folder os) (fun (os, path) -> Os.granting [ ("data", Kernel.Handle.granted (Under path) [ Read; Write ]) ] os))

let explained = function
  | Over_quota { quota = Bytes limit; needed } ->
      Printf.sprintf "the app's data would take %d KiB, over its quota of %d KiB (store.quota in your settings)" (needed / 1024) (limit / 1024)
  | Escapes path -> path ^ " leads out of the app's data folder"
  | Unwritable report -> "the app's data folder could not be written: " ^ report
