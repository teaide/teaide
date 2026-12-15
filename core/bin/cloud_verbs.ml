open Lwt.Syntax

module Wire = struct
  open Jsonkit.Primitives

  type devices = { devices : Derived.Foreign.t list; this : string } [@@deriving to_json]
end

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

let this_computer () =
  Option.value
    (Cloud_wire.Name.of_string
       (let host = Unix.gethostname () in
        Option.fold ~none:host ~some:(fun at -> String.sub host 0 at) (String.index_opt host '.')))
    ~default:(Option.get (Cloud_wire.Name.of_string "this computer"))

let run ~config = function
  | Node.Cli.Login { name; server; device } -> (
      let device = Option.value device ~default:(this_computer ()) in
      let+ signed = Cloud.Client.login ~config ~server ~name ~device in
      match signed with
      | Error failure -> failed failure
      | Ok { credentials; naming } ->
          print_endline
            (Printf.sprintf "Signed in to %s as %s: a pseudo sign-in for local testing (one account, by name alone).\nThis device: %s (%s)%s"
               (Cloud_wire.Origin.to_string credentials.server)
               (Cloud_wire.Name.to_string credentials.account.name)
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

let serve account ~config ~origin =
  Result.iter_error (fun (`Credentials failure) -> said ("cloud: " ^ Yojson.Safe.to_string (Cloud.Credentials.json_of_error failure))) (Cloud.Credentials.read ~config);
  match Cloud_wire.Origin.of_string origin with
  | Some core -> Cloud.Account.serve account ~core ~say:said
  | None -> said ("cloud: this core's origin " ^ origin ^ " is not plain http; the cloud link stays off")

let served account =
  let clouded = function
    | `Account Cloud.Account.No_server -> Protocol.Cloud_unconfigured
    | `Account Not_signed_in -> Cloud_signed_out
    | `Account (Unknown_device device) -> Cloud_device_unknown { device }
    | `Client (Cloud.Client.Refused Cloud_wire.Problem.One_account_only) -> Cloud_one_account_only
    | `Client (Refused (Cloud_wire.Problem.Device_unknown | Device_revoked)) -> Cloud_device_unknown { device = "" }
    | `Client (Refused refusal) -> Cloud_refused { code = Cloud_wire.Problem.code refusal }
    | `Client (Unreachable report | Garbled report) -> Cloud_unreachable { report }
    | `Credentials failure -> Cloud_unreachable { report = Yojson.Safe.to_string (Cloud.Credentials.json_of_error failure) }
  in
  {
    Listener.sign_in =
      (fun name ->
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
              signed);
    sign_out = (fun () -> Lwt.map (Result.map_error clouded) (Cloud.Account.sign_out account));
    revoke = (fun device -> Lwt.map (Result.map_error clouded) (Cloud.Account.revoke account device));
  }
