type minted = { pairing : string; code : string; link : string; qr : string; lifetime : int }
type error = Unwritable of string

type t = {
  log : Log.t;
  session : Protocol.session_id;
  file : string;
  registry : Registry.t;
  cuts : (string, unit Lwt.t * unit Lwt.u) Hashtbl.t;
}

let create ~log ~session ~dir =
  let file = Filename.concat (Filename.concat dir ".teaide") "devices.json" in
  let events = Log.since log 0 in
  let named =
    List.filter_map (fun (event : Protocol.event) -> match event.body with Device_paired { device; name; _ } -> Some (device, name) | _ -> None) events
  in
  let gone = List.filter_map (fun (event : Protocol.event) -> match event.body with Device_revoked { device; _ } -> Some device | _ -> None) events in
  let stored =
    match Yojson.Safe.from_file file with
    | exception (Sys_error _ | Yojson.Json_error _) -> []
    | json ->
        Yojson.Safe.Util.(
          match member "devices" json with
          | `List entries ->
              List.filter_map
                (fun entry ->
                  match (member "device" entry, member "fingerprint" entry) with
                  | `String id, `String fingerprint ->
                      Option.map (fun fingerprint -> (Protocol.Device_id id, fingerprint)) (Result.to_option (Credential.fingerprint_of_string fingerprint))
                  | _ -> None)
                entries
          | _ -> [])
  in
  let ledger =
    List.filter_map
      (fun (id, fingerprint) ->
        if List.mem id gone then Some (Registry.Revoked id, fingerprint)
        else
          Option.map
            (fun name -> (Registry.Paired (Device.make ~id ~name), fingerprint))
            (Option.bind (List.assoc_opt id named) (fun name -> Result.to_option (Collab.Person.Name.of_string name))))
      stored
  in
  {
    log;
    session;
    file;
    registry =
      Registry.create
        ~random:(fun count -> In_channel.with_open_bin "/dev/urandom" (fun channel -> Option.get (In_channel.really_input_string channel count)))
        ~issued:(List.length named) ~ledger;
    cuts = Hashtbl.create 4;
  }

let offer t ~base ~replaces =
  let offered = Registry.offer t.registry ~now:(Unix.gettimeofday ()) ~replaces in
  let link = base ^ "/#pair=" ^ Pairing_code.to_string offered.code in
  {
    pairing = offered.pairing;
    code = Pairing_code.to_string offered.code;
    link;
    qr =
      Option.fold ~none:""
        ~some:(fun matrix -> "data:image/svg+xml;base64," ^ Base64.encode_string (Qrc.Matrix.to_svg ~w_mm:40 matrix))
        (Qrc.encode ~ec_level:`M link);
    lifetime = int_of_float Registry.lifetime;
  }

let redeem t ~master ~code ~name =
  Result.bind (Collab.Person.Name.of_string name) (fun name ->
      Result.bind (Registry.redeem t.registry ~now:(Unix.gettimeofday ()) ~master ~code ~name) (fun (paired : Registry.paired) ->
          let json =
            `Assoc
              [
                ( "devices",
                  `List
                    (List.map
                       (fun (standing, fingerprint) ->
                         let (Protocol.Device_id id) = match standing with Registry.Paired device -> device.Device.id | Registry.Revoked id -> id in
                         `Assoc [ ("device", `String id); ("fingerprint", `String (Credential.fingerprint_to_string fingerprint)) ])
                       (Registry.ledger t.registry)) );
              ]
          in
          let temporary = t.file ^ ".tmp" in
          match
            (try Unix.mkdir (Filename.dirname t.file) 0o700 with Unix.Unix_error (Unix.EEXIST, _, _) -> ());
            Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o600 temporary (fun channel ->
                Out_channel.output_string channel (Yojson.Safe.to_string json));
            Unix.chmod temporary 0o600;
            Unix.rename temporary t.file
          with
          | exception Sys_error reason -> Error (`Pairing (Unwritable reason))
          | exception Unix.Unix_error (problem, _, _) -> Error (`Pairing (Unwritable (Unix.error_message problem)))
          | () ->
              ignore
                (Log.append t.log ~session:t.session
                   (Device_paired { device = paired.device.id; name = Collab.Person.Name.to_string paired.device.name; pairing = paired.pairing }));
              Ok (paired.device, paired.credential)))

let holder t presented = Registry.holder t.registry presented

let cut t (Protocol.Device_id id) =
  match Hashtbl.find_opt t.cuts id with
  | Some cut -> cut
  | None ->
      let cut = Lwt.wait () in
      Hashtbl.replace t.cuts id cut;
      cut

let revoke t ~by id =
  Result.map
    (fun device ->
      ignore (Log.append t.log ~session:t.session (Device_revoked { device = id; by }));
      let _, wake = cut t id in
      (try Lwt.wakeup_later wake () with Invalid_argument _ -> ());
      device)
    (Registry.revoke t.registry id)

let revoked t id =
  match Registry.devices t.registry |> List.find_opt (fun (device : Device.t) -> device.id = id) with
  | None -> Lwt.return_unit
  | Some _ -> fst (cut t id)

let devices t = Registry.devices t.registry
