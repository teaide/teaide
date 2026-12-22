open Lwt.Syntax

module Wire = struct
  open Jsonkit.Primitives

  type devices = { devices : Derived.Foreign.t list; this : string } [@@deriving to_json]
end

let said text = prerr_endline ("teaide: " ^ text)

let failed = function
  | `Client (Cloud.Client.Refused Cloud_wire.Problem.Local_off) ->
      said "this cloud server takes no sign-in by name; sign in with --with PROVIDER or --email WORK_EMAIL";
      Verbs.Refused
  | `Client (Cloud.Client.Refused problem) ->
      said ("the cloud refused: " ^ Yojson.Safe.to_string (Cloud_wire.Problem.to_json problem));
      Verbs.Refused
  | `Client failure ->
      said (Yojson.Safe.to_string (Cloud.Client.json_of_error failure));
      Verbs.Failed
  | `Credentials failure ->
      said (Yojson.Safe.to_string (Cloud.Credentials.json_of_error failure));
      Verbs.Failed

let signed_in ~config next =
  match Cloud.Credentials.read ~config with
  | Error failure -> Lwt.return (failed failure)
  | Ok Signed_out ->
      said "this device is not signed in to a cloud; run teaide cloud login --name NAME --server URL";
      Lwt.return Verbs.Failed
  | Ok (Signed_in credentials) -> next credentials

let this_computer () =
  Option.value
    (Cloud_wire.Name.of_string
       (let host = Unix.gethostname () in
        Option.fold ~none:host ~some:(fun at -> String.sub host 0 at) (String.index_opt host '.')))
    ~default:(Option.get (Cloud_wire.Name.of_string "this computer"))

let browse url =
  let program, arguments =
    match Sys.getenv_opt "TEAIDE_BROWSER" with
    | Some program -> (program, [ url ])
    | None -> ((match Node.Platform.local () with Ok { os = Darwin; _ } -> "open" | Ok { os = Linux; _ } | Error _ -> "xdg-open"), [ url ])
  in
  Lwt.catch (fun () -> Lwt.map ignore (Lwt_process.exec ~stdout:`Dev_null ~stderr:`Dev_null (program, Array.of_list (program :: arguments)))) (fun _ -> Lwt.return_unit)

let run ~config = function
  | Node.Cli.Login { login; server; device } -> (
      let device = Option.value device ~default:(this_computer ()) in
      let* signed =
        match login with
        | By_name name -> Cloud.Client.login ~config ~server ~name ~device
        | In_browser way ->
            let account = Cloud.Account.create ~config ~server:(Some server) ~device ~browse ~every:2. ~changed:(fun () -> ()) in
            let rec waited () =
              match (Cloud.Account.attempt account, Cloud.Account.standing account) with
              | Idle, Signed_in credentials -> Lwt.return_ok { Cloud.Client.credentials; naming = As_asked }
              | Ended Expired, _ -> Lwt.return_error (`Client (Cloud.Client.Refused Cloud_wire.Problem.Sign_in_expired))
              | Ended (Failed report), _ -> Lwt.return_error (`Client (Cloud.Client.Refused (Cloud_wire.Problem.Sign_in_failed report)))
              | (Idle | Pending _), _ -> Lwt.bind (Lwt_unix.sleep 0.5) waited
            in
            let* begun = Cloud.Account.begin_ account way in
            match begun with
            | Ok started ->
                print_endline
                  (Printf.sprintf "Finish in your browser: %s\nCheck that the page shows %s. It works for %d minutes." started.page
                     (Cloud_wire.User_code.to_string started.code) (started.left / 60));
                waited ()
            | Error (`Client failure) -> Lwt.return_error (`Client failure)
            | Error (`Account _) -> Lwt.return_error (`Client (Cloud.Client.Unreachable "no server is set"))
      in
      Lwt.return
      @@
      match signed with
      | Error failure -> failed failure
      | Ok { credentials; naming } ->
          print_endline
            (Printf.sprintf "Signed in to %s as %s with %s.\nThis device: %s (%s)%s"
               (Cloud_wire.Origin.to_string credentials.server)
               (Cloud_wire.Name.to_string credentials.account.name)
               (Cloud_wire.Via.label credentials.via)
               (Cloud_wire.Name.to_string credentials.device.name)
               (Cloud_wire.Device.Id.to_string credentials.device.id)
               (match naming with
               | As_asked -> ""
               | Beside (held : Cloud_wire.Device.t) ->
                   Printf.sprintf "\n%s (%s) already had the name %s and stays on the account; revoke it with teaide cloud revoke %s if it is gone."
                     (Cloud_wire.Name.to_string held.name) (Cloud_wire.Device.Id.to_string held.id) (Cloud_wire.Name.to_string device) (Cloud_wire.Device.Id.to_string held.id)));
          Verbs.Done)
  | Devices output ->
      signed_in ~config (fun credentials ->
          let+ listed = Cloud.Client.devices credentials.server credentials.session in
          match listed with
          | Error failure -> failed failure
          | Ok devices ->
              let mine (device : Cloud_wire.Device.t) = Cloud_wire.Device.Id.equal device.id credentials.device.id in
              print_endline
                (match output with
                | Json ->
                    Yojson.Basic.to_string
                      (Wire.devices_to_json
                         { devices = List.map (fun device -> Derived.Foreign.taken (Cloud_wire.Device.to_json device)) devices;
                           this = Cloud_wire.Device.Id.to_string credentials.device.id })
                | Text ->
                    String.concat "\n"
                      (List.map
                         (fun (device : Cloud_wire.Device.t) ->
                           Printf.sprintf "%-24s %s%s" (Cloud_wire.Name.to_string device.name) (Cloud_wire.Device.Id.to_string device.id)
                             (match mine device with true -> "  (this device)" | false -> ""))
                         devices));
              Verbs.Done)
  | Revoke { device } ->
      signed_in ~config (fun credentials ->
          let* listed = Cloud.Client.devices credentials.server credentials.session in
          let asked = Cloud_wire.Name.to_string device in
          match
            Result.map
              (List.find_opt (fun (found : Cloud_wire.Device.t) -> Cloud_wire.Name.equal found.name device || String.equal (Cloud_wire.Device.Id.to_string found.id) asked))
              listed
          with
          | Error failure -> Lwt.return (failed failure)
          | Ok None ->
              said ("the account has no device named or numbered " ^ asked ^ "; teaide cloud devices lists them");
              Lwt.return Verbs.Not_found
          | Ok (Some found) -> (
              let+ revoked = Cloud.Client.revoke credentials.server credentials.session found.id in
              match (revoked, Cloud_wire.Device.Id.equal found.id credentials.device.id) with
              | Error failure, _ -> failed failure
              | Ok id, false ->
                  print_endline (Printf.sprintf "Revoked %s (%s)" (Cloud_wire.Name.to_string found.name) (Cloud_wire.Device.Id.to_string id));
                  Verbs.Done
              | Ok id, true -> (
                  match Cloud.Credentials.forget ~config with
                  | Error failure -> failed failure
                  | Ok () ->
                      print_endline
                        (Printf.sprintf "Revoked %s (%s), this device: it is signed out of the cloud now" (Cloud_wire.Name.to_string found.name)
                           (Cloud_wire.Device.Id.to_string id));
                      Verbs.Done)))
  | Connect { device; route } ->
      signed_in ~config (fun credentials ->
          let* forwarding = Cloud.Forward.start credentials ~peer:device ~route ~say:said in
          match forwarding with
          | Error (`Forward (Cloud.Forward.Unseen name)) ->
              said ("no core of the account named " ^ Cloud_wire.Name.to_string name ^ " is online");
              Lwt.return Verbs.Not_found
          | Ok forwarding ->
              Printf.printf "TeaIDE: %s's core at http://127.0.0.1:%d (open it with that core's token or device cookie, as with teaide remote)\n%!"
                (Cloud_wire.Name.to_string forwarding.peer.device.name) forwarding.port;
              fst (Lwt.wait ()))

let phones pairing (started : Listener.started) =
  Cloud.Phone.Host
    {
      asked =
        (fun ~name ->
          Result.map_error
            (function `Name _ -> Cloud.Phone.Name | `Too_soon -> Busy | `Pairing (Devices.Pairing.Unwritable _) -> Unpaired)
            (Result.map (fun _ -> ()) (Devices.Pairing.ask pairing ~base:Release.app_origin ~name)));
      codes = (fun () -> List.map (fun (offer : Devices.Registry.Offer.t) -> String.concat "" (String.split_on_char '-' (Devices.Pairing_code.to_string offer.code))) (Devices.Pairing.waiting pairing));
      missed =
        (fun () ->
          match Devices.Pairing.missed pairing with
          | Error (`Registry Devices.Registry.Locked) -> Cloud.Phone.Locked
          | Ok () | Error (`Registry _ | `Pairing _) -> Code);
      pair =
        (fun ~code ~name ~peer ->
          let bond credential =
            {
              Devices.Registry.peer = Cloud_wire.Device.Id.to_string peer.id;
              box = Cloud_wire.Decode.base64url (Cloud_wire.Public_key.Box.to_octets peer.box);
              key = Cloud_wire.Decode.base64url (Cloud_seal.Channel.Proof.key (Devices.Credential.to_string credential));
            }
          in
          match started.redeem ~bond ~code ~name with
          | Ok (device, credential) ->
              let (Protocol.Device_id id) = device.id in
              Ok { Cloud.Phone.device = id; name = Collab.Person.Name.to_string device.name; credential = Devices.Credential.to_string credential }
          | Error `Unpaired -> Error Cloud.Phone.Unpaired
          | Error (`Refused (`Registry Devices.Registry.Code_used)) -> Error Used
          | Error (`Refused (`Registry (Devices.Registry.Code_expired | Device_unknown _))) -> Error Expired
          | Error (`Refused (`Registry Devices.Registry.Locked)) -> Error Locked
          | Error (`Refused (`Registry Devices.Registry.Code_unknown)) -> Error Code
          | Error (`Refused (`Name _)) -> Error Name
          | Error (`Refused (`Pairing _)) -> Error Unpaired);
      proven =
        (fun id ->
          Option.bind (Devices.Pairing.bonded pairing (Protocol.Device_id id)) (fun (device, (bond : Devices.Registry.bond)) ->
              match
                ( Cloud_wire.Device.Id.of_string bond.peer,
                  Option.bind (Result.to_option (Cloud_wire.Decode.of_base64url bond.box)) Cloud_wire.Public_key.Box.of_octets,
                  Option.bind (Result.to_option (Cloud_wire.Decode.of_base64url bond.key)) Cloud_seal.Channel.Proof.kept )
              with
              | Some phone, Some box, Some key -> Some (device, { Cloud.Phone.phone; box; key })
              | _ -> None));
      serve = started.relayed;
      invited =
        (fun door ->
          let id = Cloud_wire.Door.Id.to_string door in
          Option.map (fun invite -> (invite, started.invited id)) (Option.bind (started.keyed id) Cloud_seal.Invited.of_digest));
      version = Node.Version.number;
      origin = Option.value (Sys.getenv_opt "TEAIDE_APP_ORIGIN") ~default:Release.app_origin;
    }

let serve account ~config ~origin ~phones ~(started : Listener.started) =
  Result.iter_error (fun (`Credentials failure) -> said ("cloud: " ^ Yojson.Safe.to_string (Cloud.Credentials.json_of_error failure))) (Cloud.Credentials.read ~config);
  let doors () =
    List.filter_map
      (fun (id, digest, expires) ->
        Option.bind (Cloud_wire.Door.Id.of_string id) (fun id ->
            Option.map (fun invite -> { Cloud_wire.Door.id; lock = Cloud_seal.Invited.lock (Cloud_seal.Invited.key invite); expires }) (Cloud_seal.Invited.of_digest digest)))
      (started.doors ())
  in
  match Cloud_wire.Origin.of_string origin with
  | Some (Plain _ as core) -> Cloud.Account.serve account ~core ~phones ~doors ~say:said
  | Some (Secure _) | None -> said ("cloud: this core's origin " ^ origin ^ " is not plain http on this machine or its network; the cloud link stays off")

let served account =
  let clouded = function
    | `Account Cloud.Account.No_server -> Protocol.Cloud_unconfigured
    | `Account Not_signed_in -> Cloud_signed_out
    | `Account Not_signing_in -> Cloud_not_signing_in
    | `Account (Unknown_device device) -> Cloud_device_unknown { device }
    | `Client (Cloud.Client.Refused Cloud_wire.Problem.Local_off) -> Cloud_local_off
    | `Client (Refused (Cloud_wire.Problem.Provider_off provider)) -> Cloud_provider_off { provider = Cloud_wire.Provider.to_string provider }
    | `Client (Refused (Cloud_wire.Problem.No_sso domain)) -> Cloud_no_sso { domain }
    | `Client (Refused (Cloud_wire.Problem.Device_unknown | Device_revoked)) -> Cloud_device_unknown { device = "" }
    | `Client (Refused refusal) -> Cloud_refused { code = Cloud_wire.Problem.code refusal }
    | `Client (Unreachable report | Garbled report) -> Cloud_unreachable { report }
    | `Credentials failure -> Cloud_unreachable { report = Yojson.Safe.to_string (Cloud.Credentials.json_of_error failure) }
  in
  let begun way =
    let+ begun = Cloud.Account.begin_ account way in
    Result.fold
      ~ok:(fun (started : Cloud_wire.Pending.started) -> Ok (Protocol.Cloud_signing_in { code = Cloud_wire.User_code.to_string started.code; left = started.left }))
      ~error:(fun failure -> Error (clouded failure))
      begun
  in
  {
    Listener.sign_in =
      (function
      | Protocol.Cloud_with { provider } ->
          Option.fold ~none:(Lwt.return_error (Protocol.Cloud_provider_off { provider })) ~some:(fun provider -> begun (With provider)) (Cloud_wire.Provider.of_string provider)
      | Cloud_at_work { email } ->
          Option.fold ~none:(Lwt.return_error (Protocol.Cloud_email_invalid { email })) ~some:(fun email -> begun (At_work email)) (Cloud_wire.Email.of_string email)
      | Cloud_by_name { name } -> (
          match Cloud_wire.Name.of_string name with
          | None when String.trim name = "" -> Lwt.return_error Protocol.Name_empty
          | None when String.length (String.trim name) > 64 -> Lwt.return_error (Protocol.Name_too_long { name })
          | None -> Lwt.return_error (Protocol.Name_not_text { name })
          | Some name ->
              let+ signed = Cloud.Account.sign_in account name in
              Result.fold
                ~ok:(fun ({ credentials; naming } : Cloud.Client.login) ->
                  Ok
                    (Protocol.Cloud_signed_in
                       {
                         name = Cloud_wire.Name.to_string credentials.account.name;
                         device = Cloud_wire.Name.to_string credentials.device.name;
                         beside = (match naming with As_asked -> None | Beside held -> Some (Cloud_wire.Name.to_string held.name));
                       }))
                ~error:(fun failure -> Error (clouded failure))
                signed));
    stop = (fun () -> Result.map_error clouded (Cloud.Account.stop account));
    reopen = (fun () -> Lwt.map (Result.map_error clouded) (Cloud.Account.reopen account));
    sign_out = (fun () -> Lwt.map (Result.map_error clouded) (Cloud.Account.sign_out account));
    revoke = (fun device -> Lwt.map (Result.map_error clouded) (Cloud.Account.revoke account device));
    here =
      (fun ~by ->
        Option.map
          (fun (device : Cloud_wire.Device.t) ->
            Printf.sprintf "mac=%s&box=%s&name=%s&by=%s" (Cloud_wire.Device.Id.to_string device.id)
              (Cloud_wire.Decode.base64url (Cloud_wire.Public_key.Box.to_octets device.box))
              (Cloud_wire.Decode.base64url (Cloud_wire.Name.to_string device.name))
              (Cloud_wire.Decode.base64url by))
          (Cloud.Account.here account));
    doors_changed = (fun () -> Lwt.async (fun () -> Cloud.Account.announce account));
  }
