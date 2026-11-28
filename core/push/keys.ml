type store = Keychain of { otherwise : string } | File of string
type kept = In_keychain | In_file of string | Instead_of_keychain of { path : string; reason : string }
type error = Unreadable of string | Unwritable of string

type t = {
  store : store;
  mutable loading : (Vapid.t * kept, [ `Keys of error | `Keychain of Integration.Keychain.error ]) result Lwt.t option;
}

let lazily store = { store; loading = None }

let get t =
  let load store =
    let parsed text =
      Result.bind
        (Option.to_result ~none:(`Keys (Unreadable "the stored key is not base64url")) (Base64url.decode (String.trim text)))
        (fun octets ->
          Result.map_error (fun (`Vapid Vapid.Not_a_key) -> `Keys (Unreadable "the stored key is not a P-256 private key")) (Vapid.of_octets octets))
    in
    let written key = Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet (Vapid.to_octets key) in
    let filed path kept =
      Lwt.catch
        (fun () -> Lwt.map (fun text -> Result.map (fun key -> (key, kept)) (parsed text)) (Lwt_io.with_file ~mode:Lwt_io.Input path Lwt_io.read))
        (function
          | Unix.Unix_error (Unix.ENOENT, _, _) ->
              let key = Vapid.generate () in
              Lwt.catch
                (fun () ->
                  List.iter
                    (fun folder -> try Unix.mkdir folder 0o700 with Unix.Unix_error (Unix.EEXIST, _, _) -> ())
                    [ Filename.dirname (Filename.dirname path); Filename.dirname path ];
                  Lwt.bind
                    (Lwt_io.with_file ~flags:[ Unix.O_WRONLY; O_CREAT; O_EXCL; O_CLOEXEC ] ~perm:0o600 ~mode:Lwt_io.Output path (fun channel ->
                         Lwt_io.write channel (written key ^ "\n")))
                    (fun () -> Lwt.map (fun () -> Ok (key, kept)) (Lwt_unix.chmod path 0o600)))
                (fun exn -> Lwt.return_error (`Keys (Unwritable (Printexc.to_string exn))))
          | exn -> Lwt.return_error (`Keys (Unreadable (Printexc.to_string exn))))
    in
    match store with
    | File path -> filed path (In_file path)
    | Keychain { otherwise } ->
        let account = "push-vapid" in
        let instead reason = filed otherwise (Instead_of_keychain { path = otherwise; reason }) in
        Lwt.bind
          (Lwt.bind (Integration.Keychain.find account) (function
            | Ok (Some stored) -> Lwt.return (Result.map (fun key -> (key, In_keychain)) (parsed stored))
            | Ok None ->
                let key = Vapid.generate () in
                Lwt.map (Result.map (fun () -> (key, In_keychain))) (Integration.Keychain.store account (written key))
            | Error _ as failed -> Lwt.return failed))
          (function
            | Error (`Keychain (Integration.Keychain.Missing place)) -> instead ("this machine has no login keychain at " ^ place)
            | Error (`Keychain (Integration.Keychain.Unavailable why)) -> instead ("the security tool did not start: " ^ why)
            | Error (`Keychain Integration.Keychain.Turned_off) -> instead "TEAIDE_KEYCHAIN is off"
            | (Ok _ | Error (`Keys _ | `Keychain (Integration.Keychain.Refused _ | Unsafe_account _))) as settled -> Lwt.return settled)
  in
  match t.loading with
  | Some loading -> loading
  | None ->
      let loading = load t.store in
      t.loading <- Some loading;
      Lwt.on_success loading (function Ok _ -> () | Error _ -> t.loading <- None);
      loading
