type minted = { pairing : string; code : string; link : string; qr : string; lifetime : int }
type error = Unwritable of string

type t = {
  log : Log.t;
  session : Protocol.session_id;
  file : string;
  lock : string;
  random : int -> string;
  cuts : (string, unit Lwt.t * unit Lwt.u) Hashtbl.t;
}

let random count = In_channel.with_open_bin "/dev/urandom" (fun channel -> Option.get (In_channel.really_input_string channel count))

let state_to_json (state : Registry.state) =
  let fate : Registry.fate -> string = function Waiting -> "waiting" | Redeemed -> "redeemed" | Withdrawn -> "withdrawn" in
  `Assoc
    [
      ("issued", `Int state.issued);
      ("minted", `Int state.minted);
      ("missed", `Int state.missed);
      ( "devices",
        `List
          (List.map
             (fun (standing, fingerprint) ->
               let print = ("fingerprint", `String (Credential.fingerprint_to_string fingerprint)) in
               match standing with
               | Registry.Paired { Device.id = Protocol.Device_id id; name } ->
                   `Assoc [ ("device", `String id); ("name", `String (Collab.Person.Name.to_string name)); ("standing", `String "paired"); print ]
               | Registry.Revoked (Protocol.Device_id id) -> `Assoc [ ("device", `String id); ("standing", `String "revoked"); print ])
             state.ledger) );
      ( "offers",
        `List
          (List.map
             (fun ((offer : Registry.Offer.t), kept) ->
               `Assoc
                 [
                   ("pairing", `String offer.pairing);
                   ("code", `String (Pairing_code.to_string offer.code));
                   ("expires", `Float offer.expires);
                   ("fate", `String (fate kept));
                 ])
             state.offers) );
    ]

let state_of_json json : Registry.state =
  let open Yojson.Safe.Util in
  let number key = Option.value ~default:0 (to_int_option (member key json)) in
  let listed key = match member key json with `List entries -> entries | _ -> [] in
  let text key entry = to_string_option (member key entry) in
  {
    issued = number "issued";
    minted = number "minted";
    missed = number "missed";
    ledger =
      List.filter_map
        (fun entry ->
          Option.bind (text "device" entry) (fun id ->
              Option.bind (Option.bind (text "fingerprint" entry) (fun print -> Result.to_option (Credential.fingerprint_of_string print))) (fun fingerprint ->
                  match text "standing" entry with
                  | Some "revoked" -> Some (Registry.Revoked (Protocol.Device_id id), fingerprint)
                  | Some _ | None ->
                      Option.map
                        (fun name -> (Registry.Paired (Device.make ~id:(Protocol.Device_id id) ~name), fingerprint))
                        (Option.bind (text "name" entry) (fun name -> Result.to_option (Collab.Person.Name.of_string name))))))
        (listed "devices");
    offers =
      List.filter_map
        (fun entry ->
          Option.bind (text "pairing" entry) (fun pairing ->
              Option.bind (Option.bind (text "code" entry) (fun code -> Result.to_option (Pairing_code.parse code))) (fun code ->
                  Option.bind (to_number_option (member "expires" entry)) (fun expires ->
                      Option.map
                        (fun (kept : Registry.fate) -> (Registry.Offer.make ~pairing ~code ~expires, kept))
                        (match text "fate" entry with
                        | Some "waiting" -> Some Registry.Waiting
                        | Some "redeemed" -> Some Redeemed
                        | Some "withdrawn" -> Some Withdrawn
                        | Some _ | None -> None)))))
        (listed "offers");
  }

let read t =
  match Yojson.Safe.from_file t.file with
  | exception (Sys_error _ | Yojson.Json_error _) -> { Registry.offers = []; missed = 0; minted = 0; issued = 0; ledger = [] }
  | json -> state_of_json json

let save file (state : Registry.state) =
  let temporary = file ^ ".tmp" in
  match
    (try Unix.mkdir (Filename.dirname file) 0o700 with Unix.Unix_error (Unix.EEXIST, _, _) -> ());
    Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o600 temporary (fun channel ->
        Out_channel.output_string channel (Yojson.Safe.to_string (state_to_json state)));
    Unix.chmod temporary 0o600;
    Unix.rename temporary file
  with
  | exception Sys_error reason -> Error (`Pairing (Unwritable reason))
  | exception Unix.Unix_error (problem, _, _) -> Error (`Pairing (Unwritable (Unix.error_message problem)))
  | () -> Ok ()

let locked t change =
  match
    (try Unix.mkdir (Filename.dirname t.lock) 0o700 with Unix.Unix_error (Unix.EEXIST, _, _) -> ());
    Unix.openfile t.lock [ O_RDWR; O_CREAT ] 0o600
  with
  | exception Unix.Unix_error (problem, _, _) -> Error (`Pairing (Unwritable (Unix.error_message problem)))
  | fd ->
      Fun.protect
        ~finally:(fun () -> Unix.close fd)
        (fun () ->
          Unix.lockf fd F_LOCK 0;
          let registry = Registry.restore ~random:t.random (read t) in
          Result.bind (change registry) (fun answer -> Result.map (fun () -> answer) (save t.file (Registry.state registry))))

let create ~log ~session ~dir ~project =
  let t =
    {
      log;
      session;
      file = Filename.concat dir "devices.json";
      lock = Filename.concat dir "devices.lock";
      random;
      cuts = Hashtbl.create 4;
    }
  in
  let imported () =
    let events = Log.since log 0 in
    let named =
      List.filter_map (fun (event : Protocol.event) -> match event.body with Device_paired { device; name; _ } -> Some (device, name) | _ -> None) events
    in
    let gone = List.filter_map (fun (event : Protocol.event) -> match event.body with Device_revoked { device; _ } -> Some device | _ -> None) events in
    let stored =
      match Yojson.Safe.from_file (List.fold_left Filename.concat project [ ".teaide"; "devices.json" ]) with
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
    Result.iter_error
      (fun (`Pairing (Unwritable report)) -> prerr_endline ("teaide: the paired devices were not moved to " ^ t.file ^ ": " ^ report))
      (save t.file { offers = []; missed = 0; minted = 0; issued = List.length named; ledger })
  in
  (match Sys.file_exists t.file with false -> imported () | true -> ());
  t

let offer t ~base ~replaces =
  let made offered =
    let link = base ^ "/#pair=" ^ Pairing_code.to_string offered.Registry.Offer.code in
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
  in
  Result.map made (locked t (fun registry -> Ok (Registry.offer registry ~now:(Unix.gettimeofday ()) ~replaces)))

let redeem t ~master ~code ~name =
  Result.bind (Collab.Person.Name.of_string name) (fun name ->
      Result.map
        (fun (paired : Registry.paired) ->
          ignore
            (Log.append t.log ~session:t.session
               (Device_paired { device = paired.device.id; name = Collab.Person.Name.to_string paired.device.name; pairing = paired.pairing }));
          (paired.device, paired.credential))
        (locked t (fun registry -> Registry.redeem registry ~now:(Unix.gettimeofday ()) ~master ~code ~name)))

let holder t presented = Registry.holder (Registry.restore ~random:t.random (read t)) presented

let cut t (Protocol.Device_id id) =
  match Hashtbl.find_opt t.cuts id with
  | Some cut -> cut
  | None ->
      let cut = Lwt.wait () in
      Hashtbl.replace t.cuts id cut;
      cut

let wake t id =
  let _, wake = cut t id in
  try Lwt.wakeup_later wake () with Invalid_argument _ -> ()

let revoke t ~by id =
  Result.map
    (fun device ->
      ignore (Log.append t.log ~session:t.session (Device_revoked { device = id; by }));
      wake t id;
      device)
    (locked t (fun registry -> Registry.revoke registry id))

let devices t = Registry.devices (Registry.restore ~random:t.random (read t))

let revoked t id =
  match List.find_opt (fun (device : Device.t) -> device.id = id) (devices t) with None -> Lwt.return_unit | Some _ -> fst (cut t id)

let rec watch t =
  let gone =
    List.filter_map (fun (standing, _) -> match standing with Registry.Revoked (Protocol.Device_id id) -> Some id | Registry.Paired _ -> None) (read t).ledger
  in
  Hashtbl.iter (fun id _ -> match List.mem id gone with true -> wake t (Protocol.Device_id id) | false -> ()) (Hashtbl.copy t.cuts);
  Lwt.bind (Lwt_unix.sleep 1.) (fun () -> watch t)
