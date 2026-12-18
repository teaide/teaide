open Jsonkit.Primitives

type t = Keychain | Folder of string

type error =
  | Unreadable of { path : string; report : string } [@name "unreadable"]
  | Unwritable of { path : string; report : string } [@name "unwritable"]
[@@deriving to_json] [@@compact_variants]

let file folder account = Filename.concat folder (Digest.to_hex (Digest.string account))

let find t account =
  match t with
  | Keychain -> Keychain.find account
  | Folder folder -> (
      let path = file folder account in
      match In_channel.with_open_bin path In_channel.input_all with
      | text -> Lwt.return_ok (Some text)
      | exception Sys_error _ when not (Sys.file_exists path) -> Lwt.return_ok None
      | exception Sys_error report -> Lwt.return_error (`Vault (Unreadable { path; report })))

let store t account secret =
  match t with
  | Keychain -> Keychain.store account secret
  | Folder folder -> (
      let path = file folder account in
      let staged = path ^ ".new" in
      match
        if not (Sys.file_exists folder) then Unix.mkdir folder 0o700;
        Unix.chmod folder 0o700;
        let descriptor = Unix.openfile staged [ O_WRONLY; O_CREAT; O_TRUNC; O_CLOEXEC ] 0o600 in
        Fun.protect
          ~finally:(fun () -> Unix.close descriptor)
          (fun () ->
            Unix.fchmod descriptor 0o600;
            let bytes = Bytes.of_string secret in
            let rec written at = if at < Bytes.length bytes then written (at + Unix.write descriptor bytes at (Bytes.length bytes - at)) in
            written 0);
        Unix.rename staged path
      with
      | () -> Lwt.return_ok ()
      | exception (Unix.Unix_error (error, _, _)) -> Lwt.return_error (`Vault (Unwritable { path; report = Unix.error_message error }))
      | exception Sys_error report -> Lwt.return_error (`Vault (Unwritable { path; report })))
