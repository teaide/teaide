type store = Keychain | File of string
type error = Unreadable of string | Unwritable of string

let load store =
  let parsed text =
    Result.bind
      (Option.to_result ~none:(`Keys (Unreadable "the stored key is not base64url")) (Base64url.decode (String.trim text)))
      (fun octets ->
        Result.map_error (fun (`Vapid Vapid.Not_a_key) -> `Keys (Unreadable "the stored key is not a P-256 private key")) (Vapid.of_octets octets))
  in
  let written key = Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet (Vapid.to_octets key) in
  match store with
  | Keychain ->
      let account = "push-vapid" in
      Lwt.bind (Integration.Keychain.find account) (function
        | Ok (Some stored) -> Lwt.return (parsed stored)
        | Ok None ->
            let key = Vapid.generate () in
            Lwt.map (Result.map (fun () -> key)) (Integration.Keychain.store account (written key))
        | Error error -> Lwt.return_error error)
  | File path ->
      Lwt.catch
        (fun () -> Lwt.map parsed (Lwt_io.with_file ~mode:Lwt_io.Input path Lwt_io.read))
        (function
          | Unix.Unix_error (Unix.ENOENT, _, _) ->
              let key = Vapid.generate () in
              Lwt.catch
                (fun () ->
                  Lwt.bind
                    (Lwt_io.with_file ~flags:[ Unix.O_WRONLY; O_CREAT; O_EXCL; O_CLOEXEC ] ~perm:0o600 ~mode:Lwt_io.Output path (fun channel ->
                         Lwt_io.write channel (written key ^ "\n")))
                    (fun () -> Lwt.map (fun () -> Ok key) (Lwt_unix.chmod path 0o600)))
                (fun exn -> Lwt.return_error (`Keys (Unwritable (Printexc.to_string exn))))
          | exn -> Lwt.return_error (`Keys (Unreadable (Printexc.to_string exn))))
