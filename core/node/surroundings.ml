open Jsonkit.Primitives

type claude =
  | Signed_in of { account : string option [@option] } [@name "signed_in"]
  | Signed_out [@name "signed_out"]
  | Not_installed [@name "not_installed"]
  | Unsure [@name "unsure"]
[@@deriving to_json, eq] [@@compact_variants]

type kind = Repository [@name "repository"] | Plain [@name "folder"] [@@deriving to_json, eq] [@@compact_variants]
type folder = { name : string; path : string; kind : kind } [@@deriving to_json, eq]
type t = { path : string; folders : folder list; claude : claude } [@@deriving to_json]
type error = Unreadable of string

(** What [claude auth status --json] prints, of which only this is read. *)
type status = { logged_in : bool; [@key "loggedIn"] email : string option [@option] } [@@deriving of_json] [@@allow_extra_fields]

let claude_of_status text =
  match Derived.read status_of_json (Yojson.Safe.from_string text) with
  | Ok { logged_in = true; email } -> Signed_in { account = email }
  | Ok { logged_in = false; _ } -> Signed_out
  | Error (`Derived _) | (exception Yojson.Json_error _) -> Unsure

let read ~under =
  let home = Option.value ~default:"/" (Sys.getenv_opt "HOME") in
  let path =
    match (String.starts_with ~prefix:"~" under, Filename.is_relative under) with
    | true, _ -> home ^ String.sub under 1 (String.length under - 1)
    | false, true -> Filename.concat home under
    | false, false -> under
  in
  let claude () =
    let installed = List.exists (fun folder -> Sys.file_exists (Filename.concat folder "claude")) (String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH"))) in
    match installed with
    | false -> Lwt.return Not_installed
    | true ->
        Lwt.catch
          (fun () -> Lwt.map claude_of_status (Lwt_process.pread ~timeout:(Duration.to_seconds (Duration.of_seconds 10.)) ~stdin:`Dev_null ~stderr:`Dev_null ("claude", [| "claude"; "auth"; "status"; "--json" |])))
          (fun _ -> Lwt.return Unsure)
  in
  match Sys.readdir path with
  | exception Sys_error _ -> Lwt.return_error (`Surroundings (Unreadable path))
  | names ->
      let entered name =
        let full = Filename.concat path name in
        match String.starts_with ~prefix:"." name || not (Sys.is_directory full) with
        | true | (exception Sys_error _) -> None
        | false -> Some { name; path = full; kind = (match Sys.file_exists (Filename.concat full ".git") with true -> Repository | false -> Plain) }
      in
      Lwt.map
        (fun claude -> Ok { path; folders = List.take 500 (List.filter_map entered (List.sort String.compare (Array.to_list names))); claude })
        (claude ())
