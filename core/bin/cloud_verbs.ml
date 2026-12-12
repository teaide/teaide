open Lwt.Syntax

let said text = prerr_endline ("teaide: " ^ text)

let failed = function
  | `Client (Cloud.Client.Refused Cloud_wire.Problem.One_account_only) ->
      said "this cloud server already has its one account, under another name";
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

let run ~config = function
  | Node.Cli.Login { name; server; device } -> (
      let device =
        Option.value device
          ~default:
            (Option.value
               (Cloud_wire.Name.of_string
                  (let host = Unix.gethostname () in
                   Option.fold ~none:host ~some:(fun at -> String.sub host 0 at) (String.index_opt host '.')))
               ~default:(Option.get (Cloud_wire.Name.of_string "this computer")))
      in
      let+ signed = Cloud.Client.login ~config ~server ~name ~device in
      match signed with
      | Error failure -> failed failure
      | Ok credentials ->
          print_endline
            (Printf.sprintf "Signed in to %s as %s: a pseudo sign-in for local testing (one account, by name alone).\nThis device: %s (%s)"
               (Cloud_wire.Origin.to_string credentials.server)
               (Cloud_wire.Name.to_string credentials.account.name)
               (Cloud_wire.Name.to_string credentials.device.name)
               (Cloud_wire.Device.Id.to_string credentials.device.id));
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
                    Yojson.Safe.to_string
                      (`Assoc [ ("devices", `List (List.map Cloud_wire.Device.to_json devices)); ("this", Cloud_wire.Device.Id.to_json credentials.device.id) ])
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
          match
            Result.map (List.find_opt (fun (found : Cloud_wire.Device.t) -> Cloud_wire.Name.equal found.name device)) listed
          with
          | Error failure -> Lwt.return (failed failure)
          | Ok None ->
              said ("the account has no device named " ^ Cloud_wire.Name.to_string device);
              Lwt.return Verbs.Not_found
          | Ok (Some found) -> (
              let+ revoked = Cloud.Client.revoke credentials.server credentials.session found.id in
              match revoked with
              | Error failure -> failed failure
              | Ok id ->
                  print_endline (Printf.sprintf "Revoked %s (%s)" (Cloud_wire.Name.to_string found.name) (Cloud_wire.Device.Id.to_string id));
                  Verbs.Done))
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

let serve ~config ~origin =
  match (Cloud.Credentials.read ~config, Cloud_wire.Origin.of_string origin) with
  | Ok Signed_out, _ -> ()
  | Error (`Credentials failure), _ -> said ("cloud: " ^ Yojson.Safe.to_string (Cloud.Credentials.json_of_error failure))
  | Ok (Signed_in _), None -> said ("cloud: this core's origin " ^ origin ^ " is not plain http; the cloud link stays off")
  | Ok (Signed_in credentials), Some core -> ignore (Cloud.Link.start credentials (Serving { core }) ~say:said)
