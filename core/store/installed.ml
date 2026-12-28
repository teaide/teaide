type grant = Consented of string list | Unasked
type t = { app : Apps.App.t; hash : Package.Hash.t; verdict : Verdict.t; source : string; grant : grant; at : float }
type data = Keep_data [@name "keep"] | Delete_data [@name "delete"] [@@deriving json, jsonschema] [@@compact_variants]

type error =
  | Refused of Verdict.mismatch
  | Already of string
  | Absent of string
  | Not_newer of { installed : string; given : string }
  | Unwritable of { path : string; report : string }

(** An app's install.json: what was installed, its verdict, from where, what the person granted and when. *)
module Record = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type t = {
    version : string;
    hash : string;
    verdict : Derived.Foreign.t;
    source : string;
    grant : string list option; [@option]
    at : float;
  }
  [@@deriving json]
end

let place ~config name = List.fold_left Filename.concat config [ "apps"; Apps.App.Name.to_string name ]
let code ~config name = Filename.concat (place ~config name) "app"
let secrets ~config name = Filename.concat (place ~config name) "secrets"

let named ~config =
  match Sys.readdir (Filename.concat config "apps") with
  | exception Sys_error _ -> []
  | names -> List.filter_map Apps.App.Name.of_string (List.sort String.compare (Array.to_list names))

let replaced ~config name = Filename.concat (place ~config name) "app.old"
let record ~config name = Filename.concat (place ~config name) "install.json"

(** What an app's record and files say together. *)
type reading =
  | Unrecorded
  | Whole of t
  | Torn of t option  (** The record is of other files, or of none: an update or a removal is under way or was cut short. *)

let read ~config name =
  let app = lazy (Option.bind (Disk.read (Filename.concat (code ~config name) "app.json")) (fun text -> Result.to_option (Apps.App.parse text))) in
  Option.fold ~none:Unrecorded
    ~some:(fun (record : Record.t) ->
      Option.fold ~none:(Torn None)
        ~some:(fun (t : t) -> if String.equal record.version (Apps.App.Version.to_string t.app.version) then Whole t else Torn (Some t))
        (Option.bind (Lazy.force app) (fun app ->
             Option.bind (Package.Hash.of_string record.hash) (fun hash ->
                 Option.map
                   (fun verdict ->
                     { app; hash; verdict; source = record.source; grant = Option.fold ~none:Unasked ~some:(fun lines -> Consented lines) record.grant; at = record.at })
                   (Verdict.of_json (Derived.Foreign.given record.verdict))))))
    (Option.bind (Disk.read (record ~config name)) (fun text -> Result.to_option (Derived.parsed Record.of_json text)))

let alone ~config work = Disk.alone (List.fold_left Filename.concat config [ "apps"; ".lock" ]) work

let settled ~config name =
  let old = replaced ~config name in
  (match (Sys.file_exists old, read ~config name) with
  | false, _ -> ()
  | true, Whole _ -> Disk.removed old
  | true, (Unrecorded | Torn _) ->
      Disk.removed (code ~config name);
      Sys.rename old (code ~config name));
  match read ~config name with Whole t -> Some t | Torn found -> found | Unrecorded -> None

let find ~config name =
  match read ~config name with
  | Whole t -> Some t
  | Unrecorded -> None
  | Torn found -> ( match alone ~config (fun () -> settled ~config name) with found -> found | exception (Sys_error _ | Unix.Unix_error _) -> found)

let folders ~config =
  List.filter_map
    (fun name ->
      ignore (find ~config name);
      let folder = code ~config name in
      if Sys.file_exists (Filename.concat folder "app.json") then Some folder else None)
    (named ~config)

let all ~config = List.filter_map (find ~config) (named ~config)

let recorded ~config t =
  Disk.replaced (record ~config t.app.name)
    (Yojson.Basic.pretty_to_string
       (Record.to_json
          {
            version = Apps.App.Version.to_string t.app.version;
            hash = Package.Hash.to_string t.hash;
            verdict = Derived.Foreign.taken (Verdict.to_json t.verdict);
            source = t.source;
            grant = (match t.grant with Consented lines -> Some lines | Unasked -> None);
            at = t.at;
          })
    ^ "\n")

let changed ~config name work =
  let unwritable report = Error (`Installed (Unwritable { path = place ~config name; report })) in
  match alone ~config (fun () -> work (settled ~config name)) with
  | answer -> answer
  | exception Sys_error report -> unwritable report
  | exception Unix.Unix_error (error, _, _) -> unwritable (Unix.error_message error)

let unpacked ~config package work =
  let name = (Package.app package).name in
  let fresh = code ~config name ^ ".new" in
  Disk.removed fresh;
  Fun.protect
    ~finally:(fun () -> Disk.removed fresh)
    (fun () ->
      match Package.unpacked package ~into:fresh with
      | Error (`Package error) -> Error (`Installed (Unwritable { path = fresh; report = Package.explained error }))
      | Ok () ->
          Disk.folder (Storage.folder (Storage.of_app ~config name));
          Ok (work fresh))

let install ~config package verdict ~source grant =
  let app = Package.app package in
  let folder = code ~config app.name in
  changed ~config app.name (fun _ ->
      match (verdict, Sys.file_exists folder) with
      | Verdict.Mismatch mismatch, _ -> Error (`Installed (Refused mismatch))
      | _, true -> Error (`Installed (Already (Apps.App.Name.to_string app.name)))
      | (Verified _ | Unknown_author _ | Unsigned), false ->
          unpacked ~config package (fun fresh ->
              let t = { app; hash = Package.hash package; verdict; source; grant; at = Unix.gettimeofday () } in
              recorded ~config t;
              Sys.rename fresh folder;
              t))

let update ~config (installed : t) package verdict ~source grant =
  let app = Package.app package in
  let folder = code ~config app.name in
  let ordered (version : Apps.App.Version.t) = (version.major, version.minor, version.patch) in
  let absent = Error (`Installed (Absent (Apps.App.Name.to_string app.name))) in
  changed ~config installed.app.name (fun now ->
      match (verdict, now) with
      | Verdict.Mismatch mismatch, _ -> Error (`Installed (Refused mismatch))
      | _, None -> absent
      | _, Some now when now.app.name <> app.name -> absent
      | _, Some now when compare (ordered app.version) (ordered now.app.version) <= 0 ->
          Error (`Installed (Not_newer { installed = Apps.App.Version.to_string now.app.version; given = Apps.App.Version.to_string app.version }))
      | (Verified _ | Unknown_author _ | Unsigned), Some _ ->
          unpacked ~config package (fun fresh ->
              let t = { app; hash = Package.hash package; verdict; source; grant; at = Unix.gettimeofday () } in
              Sys.rename folder (replaced ~config app.name);
              Sys.rename fresh folder;
              recorded ~config t;
              Disk.removed (replaced ~config app.name);
              t))

let remove ~config t data =
  let name = t.app.name in
  changed ~config name (function
    | None -> Error (`Installed (Absent (Apps.App.Name.to_string name)))
    | Some _ ->
        let trash = code ~config name ^ ".gone" in
        Disk.removed trash;
        Disk.removed (secrets ~config name);
        (match data with Delete_data -> Disk.removed (Storage.folder (Storage.of_app ~config name)) | Keep_data -> ());
        Sys.rename (code ~config name) trash;
        Sys.remove (record ~config name);
        Disk.removed trash;
        (match data with Delete_data -> Disk.removed (place ~config name) | Keep_data -> ());
        Ok ())

let installed t =
  Protocol.App_installed
    {
      app = Apps.App.Name.to_string t.app.name;
      version = Apps.App.Version.to_string t.app.version;
      hash = Package.Hash.to_string t.hash;
      seal = Verdict.sealed t.verdict;
      source = t.source;
      rights = (match t.grant with Consented lines -> lines | Unasked -> Apps.App.lines t.app);
    }

let updated ~from t ~grown =
  Protocol.App_updated
    {
      app = Apps.App.Name.to_string t.app.name;
      from = Apps.App.Version.to_string from.app.version;
      version = Apps.App.Version.to_string t.app.version;
      hash = Package.Hash.to_string t.hash;
      seal = Verdict.sealed t.verdict;
      source = t.source;
      grown;
    }

let removed t data =
  Protocol.App_removed
    {
      app = Apps.App.Name.to_string t.app.name;
      version = Apps.App.Version.to_string t.app.version;
      data = (match data with Keep_data -> Data_kept | Delete_data -> Data_deleted);
    }

let explained = function
  | Refused mismatch -> "Not installed: " ^ Verdict.said (Mismatch mismatch) ^ "."
  | Already name -> name ^ " is installed already; update it with teaide app update " ^ name ^ "."
  | Absent name -> name ^ " is not installed."
  | Not_newer { installed; given } -> "Version " ^ installed ^ " is installed, and the package is " ^ given ^ "."
  | Unwritable { path; report } -> "Could not write " ^ path ^ ": " ^ report
