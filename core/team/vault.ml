type t = Keychain | Folder of string
type error = Unavailable of string

let of_env ~project =
  match (Sys.getenv_opt "TEAIDE_TEAM_STORE", Sys.file_exists "/usr/bin/security") with
  | Some "file", _ | (None | Some _), false -> Folder (List.fold_left Filename.concat project [ ".teaide"; "team"; "secrets" ])
  | (None | Some _), true -> Keychain

let file folder account = Filename.concat folder (String.map (fun c -> if c = ':' || c = '/' then '-' else c) account)

let find t account =
  match t with
  | Keychain ->
      Lwt.map
        (Result.map_error (fun (`Keychain error) -> `Vault (Unavailable (Yojson.Basic.to_string (Integration.Keychain.error_to_json error)))))
        (Integration.Keychain.find ("team:" ^ account))
  | Folder folder -> (
      match In_channel.with_open_bin (file folder account) In_channel.input_all with
      | text -> Lwt.return_ok (Some (String.trim text))
      | exception Sys_error _ -> Lwt.return_ok None)

let store t account secret =
  match t with
  | Keychain ->
      Lwt.map
        (Result.map_error (fun (`Keychain error) -> `Vault (Unavailable (Yojson.Basic.to_string (Integration.Keychain.error_to_json error)))))
        (Integration.Keychain.store ("team:" ^ account) secret)
  | Folder folder -> (
      let rec made dir =
        if not (Sys.file_exists dir) then begin
          made (Filename.dirname dir);
          Unix.mkdir dir 0o700
        end
      in
      try
        made folder;
        let path = file folder account in
        let channel = open_out_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o600 path in
        Fun.protect ~finally:(fun () -> close_out channel) (fun () -> output_string channel secret);
        Unix.chmod path 0o600;
        Lwt.return_ok ()
      with Sys_error report | Unix.Unix_error (_, _, report) -> Lwt.return_error (`Vault (Unavailable report)))
