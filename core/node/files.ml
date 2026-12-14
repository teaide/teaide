(** How far a search went: files read, matches newest first, files too big that the glob names, why it stopped. *)
type scan = { files : int; found : Tools.found list; oversized : string list; stopped : string option }



let answered ~folder (request : Scheme.request) =
  let withheld = [ ".git"; ".teaide"; ".ssh"; ".gnupg"; ".aws"; ".netrc" ] in
  let rooted folder =
    let home = Option.value ~default:"/" (Sys.getenv_opt "HOME") in
    match (folder, Filename.is_relative folder) with
    | "~", _ -> home
    | _, _ when String.starts_with ~prefix:"~/" folder -> Filename.concat home (String.sub folder 2 (String.length folder - 2))
    | _, true -> Filename.concat home folder
    | _, false -> folder in
  let located ~folder path =
    let names = List.filter (fun name -> name <> "" && name <> ".") (String.split_on_char '/' path) in
    Option.fold
      ~none:(Ok (List.fold_left Filename.concat (rooted folder) names))
      ~some:(fun name -> Error (name ^ " is not served"))
      (List.find_opt (fun name -> name = ".." || List.mem name withheld || String.contains name '\000') names) in
  let contents file = match In_channel.with_open_bin file In_channel.input_all with text -> Some text | exception Sys_error _ -> None in
  let version text = Digest.to_hex (Digest.string text) in
  let rec made directory =
    match Sys.file_exists directory with
    | true -> ()
    | false ->
        made (Filename.dirname directory);
        (match Sys.mkdir directory 0o755 with () -> () | exception Sys_error _ -> ()) in
  let scanned ~folder ~pattern ~glob =
    let root = rooted folder in
    let skipped = [ "node_modules"; "_build"; "_opam" ] in
    let rec walk relative scan =
      match Sys.readdir (Filename.concat root relative) with
      | exception Sys_error _ -> scan
      | names ->
          List.fold_left
            (fun scan name ->
              let path = match relative with "" -> name | _ -> relative ^ "/" ^ name in
              match (scan.files >= 20_000, List.length scan.found >= 2_000, List.mem name withheld || List.mem name skipped) with
              | _, _, true -> scan
              | true, _, false -> { scan with stopped = Some "it stopped after 20,000 files; narrow the glob" }
              | false, true, false -> { scan with stopped = Some "it stopped at 2,000 matches; narrow the pattern or the glob" }
              | false, false, false -> (
                  match Unix.lstat (Filename.concat root path) with
                  | { st_kind = S_DIR; _ } -> walk path scan
                  | { st_kind = S_REG; st_size; _ } when st_size <= 1_048_576 ->
                      {
                        scan with
                        files = scan.files + 1;
                        found =
                          Option.fold ~none:scan.found
                            ~some:(fun text ->
                              match String.contains (String.sub text 0 (min 8000 (String.length text))) '\000' with
                              | true -> scan.found
                              | false -> List.rev_append (Tools.search ~pattern ~glob ~path text) scan.found)
                            (contents (Filename.concat root path));
                      }
                  | { st_kind = S_REG; _ } -> (
                      match Tools.search ~pattern:"" ~glob ~path "" with [] -> scan | _ :: _ -> { scan with oversized = path :: scan.oversized })
                  | _ -> scan
                  | exception Unix.Unix_error _ -> scan))
            scan
            (List.sort compare (Array.to_list names))
    in
    let scan = walk "" { files = 0; found = []; oversized = []; stopped = None } in
    let found = List.map (fun (found : Tools.found) -> { Scheme.path = found.path; line = found.line; text = found.text }) (List.filteri (fun at _ -> at < 2_000) (List.rev scan.found)) in
    match
      ( (match List.length scan.found > 2_000 with true -> Some "it stopped at 2,000 matches; narrow the pattern or the glob" | false -> scan.stopped),
        List.rev scan.oversized )
    with
    | None, [] -> Scheme.Found found
    | stopped, oversized ->
        Cut
          {
            found;
            why =
              String.concat "; "
                (Option.to_list stopped
                @ match oversized with [] -> [] | _ :: _ -> [ "files over 1 MiB were not searched: " ^ String.concat ", " oversized ]);
          } in
  let committed placed =
    let latest = List.fold_left (fun kept (file, text) -> List.filter (fun (other, _) -> not (String.equal other file)) kept @ [ (file, text) ]) [] placed in
    let temporary file = file ^ ".teaide-commit" and backup file = file ^ ".teaide-was" in
    let quiet undo = match undo () with () -> () | exception (Sys_error _ | Unix.Unix_error _) -> () in
    let made = ref [] and written = ref [] and swapped = ref [] in
    let rec folders directory =
      match Sys.file_exists directory with
      | true -> ()
      | false ->
          folders (Filename.dirname directory);
          Sys.mkdir directory 0o755;
          made := directory :: !made
    in
    match
      List.iter
        (fun (file, text) ->
          (match Unix.lstat file with
          | { st_kind = S_REG; _ } -> ()
          | _ -> failwith (file ^ " is not a file")
          | exception Unix.Unix_error ((ENOENT | ENOTDIR), _, _) -> ());
          Option.iter
            (fun text ->
              folders (Filename.dirname file);
              written := file :: !written;
              Out_channel.with_open_bin (temporary file) (fun channel -> Out_channel.output_string channel text))
            text)
        latest;
      List.iter
        (fun (file, text) ->
          match Sys.file_exists file with
          | true ->
              Unix.rename file (backup file);
              swapped := (file, `Kept) :: !swapped;
              Option.iter (fun _ -> Unix.rename (temporary file) file) text
          | false ->
              Option.iter
                (fun _ ->
                  Unix.rename (temporary file) file;
                  swapped := (file, `Fresh) :: !swapped)
                text)
        latest
    with
    | () ->
        List.iter (function file, `Kept -> quiet (fun () -> Sys.remove (backup file)) | _, `Fresh -> ()) !swapped;
        Scheme.Done
    | exception (Failure why | Sys_error why | Unix.Unix_error (_, _, why)) ->
        List.iter
          (function
            | file, `Kept -> quiet (fun () -> Unix.rename (backup file) file)
            | file, `Fresh -> quiet (fun () -> Sys.remove file))
          !swapped;
        List.iter (fun file -> quiet (fun () -> Sys.remove (temporary file))) !written;
        List.iter (fun directory -> quiet (fun () -> Sys.rmdir directory)) !made;
        Refused why in
  let at path served = Lwt.return (Result.fold ~ok:served ~error:(fun why -> Scheme.Refused why) (located ~folder path)) in
  match request with
  | List path ->
      at path (fun directory ->
          match Sys.readdir directory with
          | exception Sys_error _ -> Scheme.Missing path
          | names ->
              Listing
                (List.filter_map
                   (fun name ->
                     match (List.mem name withheld, Unix.lstat (Filename.concat directory name)) with
                     | true, _ -> None
                     | false, { st_kind = S_DIR; _ } -> Some { Scheme.name; kind = Folder; size = 0 }
                     | false, { st_kind = S_REG; st_size; _ } -> Some { Scheme.name; kind = File; size = st_size }
                     | false, _ -> None
                     | exception Unix.Unix_error _ -> None)
                   (List.sort compare (Array.to_list names))))
  | Read path -> at path (fun file -> Option.fold ~none:(Scheme.Missing path) ~some:(fun text -> Scheme.Contents { text; version = Some (version text) }) (contents file))
  | Stat path -> at path (fun file -> Option.fold ~none:(Scheme.Missing path) ~some:(fun text -> Scheme.Stated (version text)) (contents file))
  | Write { path; text } ->
      at path (fun file ->
          made (Filename.dirname file);
          let temporary = file ^ ".teaide-write" in
          match
            Out_channel.with_open_bin temporary (fun channel -> Out_channel.output_string channel text);
            Unix.rename temporary file
          with
          | () -> Scheme.Done
          | exception (Sys_error why | Unix.Unix_error (_, _, why)) -> Refused why)
  | Remove path -> at path (fun file -> match Sys.remove file with () -> Scheme.Done | exception Sys_error _ -> Scheme.Missing path)
  | Search { pattern; glob } -> Lwt_preemptive.detach (fun () -> scanned ~folder ~pattern ~glob) ()
  | Commit written ->
      Lwt.return
        (Result.fold ~ok:committed ~error:(fun why -> Scheme.Refused why)
           (List.fold_right
              (fun ({ path; text } : Scheme.written) placed -> Result.bind placed (fun placed -> Result.map (fun file -> (file, text) :: placed) (located ~folder path)))
              written (Ok [])))
  | Run _ -> Lwt.return Scheme.Unsupported

module Codec = struct
  open Jsonkit.Primitives

  type kind = Scheme.kind = File | Folder [@@deriving json] [@@compact_variants]
  type entry = Scheme.entry = { name : string; kind : kind; size : int } [@@deriving json]
  type found = Scheme.found = { path : string; line : int; text : string } [@@deriving json]
  type written = Scheme.written = { path : string; text : string option } [@@deriving json]
  type changed = Scheme.changed = { path : string; before : string option; after : string option } [@@deriving json]

  type request = Scheme.request =
    | List of string
    | Read of string
    | Write of { path : string; text : string }
    | Remove of string
    | Search of { pattern : string; glob : string }
    | Stat of string
    | Commit of written list
    | Run of { command : string; folder : string; staged : written list; hidden : string list; hosts : string list; seconds : int }
  [@@deriving json] [@@compact_variants]

  type response = Scheme.response =
    | Listing of entry list
    | Contents of { text : string; version : string option }
    | Done
    | Found of found list
    | Ran of { out : string; code : int; changed : changed list }
    | Cut of { found : found list; why : string }
    | Stated of string
    | Missing of string
    | Refused of string
    | Unsupported
    | Unavailable of string
  [@@deriving json] [@@compact_variants]
end

let request_to_json request = (Codec.request_to_json request :> Yojson.Safe.t)
let request_of_json json = Derived.read Codec.request_of_json json
let response_to_json response = (Codec.response_to_json response :> Yojson.Safe.t)
let response_of_json json = Derived.read Codec.response_of_json json
