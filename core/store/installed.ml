type grant = Consented of string list | Unasked
type t = { app : Apps.App.t; hash : Package.Hash.t; verdict : Verdict.t; source : string; grant : grant; at : float }
type data = Keep_data [@name "keep"] | Delete_data [@name "delete"] [@@deriving json, jsonschema] [@@compact_variants]

type error =
  | Refused of Verdict.mismatch
  | Already of string
  | Absent of string
  | Not_newer of { installed : string; given : string }
  | Unwritable of { path : string; report : string }

let place ~config name = List.fold_left Filename.concat config [ "apps"; Apps.App.Name.to_string name ]
let code ~config name = Filename.concat (place ~config name) "app"

let named ~config =
  match Sys.readdir (Filename.concat config "apps") with
  | exception Sys_error _ -> []
  | names -> List.filter_map Apps.App.Name.of_string (List.sort String.compare (Array.to_list names))

let folders ~config = List.filter Sys.file_exists (List.map (fun name -> Filename.concat (code ~config name) "app.json") (named ~config)) |> List.map Filename.dirname

let find ~config name =
  let record = Option.bind (Disk.read (Filename.concat (place ~config name) "install.json")) (fun text -> match Yojson.Safe.from_string text with `Assoc fields -> Some fields | _ -> None | exception Yojson.Json_error _ -> None) in
  let app = Option.bind (Disk.read (Filename.concat (code ~config name) "app.json")) (fun text -> Result.to_option (Apps.App.parse text)) in
  match (record, app) with
  | Some fields, Some app -> (
      let text name = match List.assoc_opt name fields with Some (`String text) -> Some text | _ -> None in
      match (Option.bind (text "hash") Package.Hash.of_string, Option.bind (List.assoc_opt "verdict" fields) Verdict.of_json, text "source", List.assoc_opt "grant" fields, List.assoc_opt "at" fields) with
      | Some hash, Some verdict, Some source, Some grant, Some (`Float at) ->
          let grant = match grant with `List lines -> Consented (List.filter_map (function `String line -> Some line | _ -> None) lines) | _ -> Unasked in
          Some { app; hash; verdict; source; grant; at }
      | _ -> None)
  | _ -> None

let all ~config = List.filter_map (find ~config) (named ~config)

let recorded ~config t =
  let path = Filename.concat (place ~config t.app.name) "install.json" in
  match
    Disk.replaced path
      (Yojson.Safe.pretty_to_string
         (`Assoc
            [
              ("version", `String (Apps.App.Version.to_string t.app.version));
              ("hash", `String (Package.Hash.to_string t.hash));
              ("verdict", Verdict.to_json t.verdict);
              ("source", `String t.source);
              ("grant", match t.grant with Consented lines -> `List (List.map (fun line -> `String line) lines) | Unasked -> `Null);
              ("at", `Float t.at);
            ])
      ^ "\n")
  with
  | () -> Ok t
  | exception (Sys_error report | Unix.Unix_error (_, _, report)) -> Error (`Installed (Unwritable { path; report }))

let unpacked ~config package ~into =
  Result.map_error
    (fun (`Package error) -> `Installed (Unwritable { path = into; report = Package.explained error }))
    (Result.map (fun () -> Disk.folder (Storage.folder (Storage.of_app ~config (Package.app package).name))) (Package.unpacked package ~into))

let install ~config package verdict ~source grant =
  let app = Package.app package in
  let folder = code ~config app.name in
  match (verdict, Sys.file_exists folder) with
  | Verdict.Mismatch mismatch, _ -> Error (`Installed (Refused mismatch))
  | _, true -> Error (`Installed (Already (Apps.App.Name.to_string app.name)))
  | (Verified _ | Unknown_author _ | Unsigned), false ->
      let fresh = folder ^ ".new" in
      Disk.removed fresh;
      Result.bind (unpacked ~config package ~into:fresh) (fun () ->
          match Sys.rename fresh folder with
          | () -> recorded ~config { app; hash = Package.hash package; verdict; source; grant; at = Unix.gettimeofday () }
          | exception Sys_error report -> Error (`Installed (Unwritable { path = folder; report })))

let update ~config (installed : t) package verdict ~source grant =
  let app = Package.app package in
  let folder = code ~config app.name in
  let ordered (version : Apps.App.Version.t) = (version.major, version.minor, version.patch) in
  match (verdict, compare (ordered app.version) (ordered installed.app.version) > 0, app.name = installed.app.name) with
  | Verdict.Mismatch mismatch, _, _ -> Error (`Installed (Refused mismatch))
  | _, _, false -> Error (`Installed (Absent (Apps.App.Name.to_string app.name)))
  | _, false, true ->
      Error (`Installed (Not_newer { installed = Apps.App.Version.to_string installed.app.version; given = Apps.App.Version.to_string app.version }))
  | (Verified _ | Unknown_author _ | Unsigned), true, true ->
      let fresh = folder ^ ".new" and old = folder ^ ".old" in
      Disk.removed fresh;
      Disk.removed old;
      Result.bind (unpacked ~config package ~into:fresh) (fun () ->
          match
            Sys.rename folder old;
            Sys.rename fresh folder;
            Disk.removed old
          with
          | () -> recorded ~config { app; hash = Package.hash package; verdict; source; grant; at = Unix.gettimeofday () }
          | exception (Sys_error report | Unix.Unix_error (_, _, report)) -> Error (`Installed (Unwritable { path = folder; report })))

let remove ~config t data =
  let folder = place ~config t.app.name in
  match
    match data with
    | Delete_data -> Disk.removed folder
    | Keep_data ->
        Disk.removed (code ~config t.app.name);
        Sys.remove (Filename.concat folder "install.json")
  with
  | () -> Ok ()
  | exception (Sys_error report | Unix.Unix_error (_, _, report)) -> Error (`Installed (Unwritable { path = folder; report }))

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
