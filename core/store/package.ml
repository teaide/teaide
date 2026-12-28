open Jsonkit.Primitives

module Hash = struct
  type t = string

  let prefix = "sha256:"

  let of_string text =
    match String.starts_with ~prefix text with
    | true when String.length text = String.length prefix + 64
                && String.for_all (function '0' .. '9' | 'a' .. 'f' -> true | _ -> false) (String.sub text 7 64) ->
        Some text
    | true | false -> None

  let to_string hash = hash
  let equal = String.equal
  let of_bytes bytes = prefix ^ Digestif.SHA256.(to_hex (digest_string bytes))
end

type seal = { author : string; key : Key.Public.t; signature : Key.Signature.t }

type t = { app : Apps.App.t; files : Tarball.entry list; hash : Hash.t; seal : seal option; bytes : string }

type error =
  | Unreadable of { path : string; report : string }
  | No_manifest
  | Manifest of Apps.App.error
  | Reserved
  | Not_a_file of string
  | Archive of string
  | Seal_unreadable

let sealing = "teaapp.seal"

let archive_error = function
  | Tarball.Truncated -> "it ends too soon"
  | Path_too_long path -> path ^ " is longer than 100 bytes"
  | Misplaced path -> Printf.sprintf "%S is not a path inside it" path
  | Bad_header path -> "the header of " ^ path ^ " is not a plain ustar file's"
  | Not_canonical -> "it is not written as teaide app pack writes it"

let message_of app hash =
  String.concat "\n"
    [ "teaide-app/1"; Apps.App.Name.to_string app.Apps.App.name; Apps.App.Version.to_string app.version; app.author; Hash.to_string hash ]

(** A seal as it is written and signed: field order is part of what is checked. *)
type sealed = { schema : string; author : string; key : string; signature : string } [@@deriving json]

let seal_text (seal : seal) =
  Yojson.Basic.to_string
    (sealed_to_json { schema = "teaide.seal/1"; author = seal.author; key = Key.Public.to_string seal.key; signature = Key.Signature.to_string seal.signature })

let made files seal =
  let open Result.Syntax in
  let* content = Result.map_error (fun (`Tarball error) -> `Package (Archive (archive_error error))) (Tarball.write files) in
  let* app =
    match List.find_opt (fun (entry : Tarball.entry) -> entry.path = "app.json") files with
    | None -> Error (`Package No_manifest)
    | Some entry -> Result.map_error (fun (`App error) -> `Package (Manifest error)) (Apps.App.parse entry.contents)
  in
  let* bytes =
    Result.map_error
      (fun (`Tarball error) -> `Package (Archive (archive_error error)))
      (Tarball.write (files @ Option.fold ~none:[] ~some:(fun seal -> [ { Tarball.path = sealing; mode = Plain; contents = seal_text seal } ]) seal))
  in
  Ok { app; files; hash = Hash.of_bytes content; seal; bytes }

let pack folder =
  let rec walk relative =
    let path = Filename.concat folder relative in
    match Sys.readdir path with
    | exception Sys_error report -> Error (`Package (Unreadable { path; report }))
    | names ->
        List.fold_left
          (fun found name ->
            Result.bind found (fun found ->
                let inner = match relative with "" -> name | _ -> relative ^ "/" ^ name in
                let full = Filename.concat folder inner in
                match (name.[0], Unix.lstat full) with
                | '.', _ -> Ok found
                | _, { st_kind = S_DIR; _ } -> Result.map (fun more -> found @ more) (walk inner)
                | _, { st_kind = S_REG; st_perm; _ } when inner <> sealing -> (
                    match In_channel.with_open_bin full In_channel.input_all with
                    | contents -> Ok (found @ [ { Tarball.path = inner; mode = (match st_perm land 0o111 with 0 -> Plain | _ -> Executable); contents } ])
                    | exception Sys_error report -> Error (`Package (Unreadable { path = full; report })))
                | _, { st_kind = S_REG; _ } -> Error (`Package Reserved)
                | _, _ -> Error (`Package (Not_a_file inner))
                | exception Unix.Unix_error (_, _, report) -> Error (`Package (Unreadable { path = full; report }))))
          (Ok [])
          (List.sort String.compare (Array.to_list names))
  in
  Result.bind (walk "") (fun files ->
      made (List.sort (fun (a : Tarball.entry) (b : Tarball.entry) -> String.compare a.path b.path) files) None)

let of_bytes bytes =
  let open Result.Syntax in
  let* entries = Result.map_error (fun (`Tarball error) -> `Package (Archive (archive_error error))) (Tarball.read bytes) in
  let files, sealed = List.partition (fun (entry : Tarball.entry) -> entry.path <> sealing) entries in
  let* seal =
    match (sealed, List.rev entries) with
    | [], _ -> Ok None
    | [ entry ], last :: _ when last.path = sealing -> (
        match Derived.parsed sealed_of_json entry.contents with
        | Error _ -> Error (`Package Seal_unreadable)
        | Ok sealed -> (
            match (sealed.schema, Key.Public.of_string sealed.key, Key.Signature.of_string sealed.signature) with
            | "teaide.seal/1", Some key, Some signature when String.equal (seal_text { author = sealed.author; key; signature }) entry.contents ->
                Ok (Some { author = sealed.author; key; signature })
            | _ -> Error (`Package Seal_unreadable)))
    | _ -> Error (`Package Seal_unreadable)
  in
  let sorted = List.sort (fun (a : Tarball.entry) (b : Tarball.entry) -> String.compare a.path b.path) files in
  match sorted = files with
  | true -> Result.bind (made files seal) (fun t -> if String.equal t.bytes bytes then Ok t else Error (`Package (Archive (archive_error Not_canonical))))
  | false -> Error (`Package (Archive (archive_error Not_canonical)))

let to_bytes t = t.bytes
let message t = message_of t.app t.hash

let signed secret t =
  let seal = { author = t.app.author; key = Key.Secret.public secret; signature = Key.sign secret (message t) } in
  made t.files (Some seal)

let app t = t.app
let hash t = t.hash
let seal t = t.seal
let size t = String.length t.bytes
let files t = List.map (fun (entry : Tarball.entry) -> (entry.path, entry.contents)) t.files

let unpacked t ~into =
  let rec folders path = match Sys.file_exists path with true -> () | false -> folders (Filename.dirname path); Unix.mkdir path 0o755 in
  match
    folders (Filename.dirname into);
    Unix.mkdir into 0o755;
    List.iter
      (fun (entry : Tarball.entry) ->
        let path = List.fold_left Filename.concat into (String.split_on_char '/' entry.path) in
        folders (Filename.dirname path);
        Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_excl; Open_binary ] 0o644 path (fun channel -> output_string channel entry.contents);
        Unix.chmod path (match entry.mode with Plain -> 0o644 | Executable -> 0o755))
      t.files
  with
  | () -> Ok ()
  | exception (Sys_error report | Unix.Unix_error (_, _, report)) -> Error (`Package (Unreadable { path = into; report }))

let explained = function
  | Unreadable { path; report } -> "Could not read " ^ path ^ ": " ^ report
  | No_manifest -> "There is no app.json."
  | Manifest error -> Apps.App.explained error
  | Reserved -> "The folder holds a file named teaapp.seal, which the package keeps for its signature."
  | Not_a_file path -> path ^ " is neither a file nor a folder (a link is not packed)."
  | Archive why -> "This is not an app package: " ^ why ^ "."
  | Seal_unreadable -> "The package's seal is not one TeaIDE reads."
