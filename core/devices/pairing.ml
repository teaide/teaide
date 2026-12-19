type minted = { pairing : string; code : string; link : string; qr : string; lifetime : int }
type asked = { pairing : string; name : string; code : string; expires : float }
type error = Unwritable of string

type t = {
  log : Log.t;
  session : Protocol.session_id;
  file : string;
  lock : string;
  random : int -> string;
  cuts : (string, unit Lwt.t * unit Lwt.u) Hashtbl.t;
  mutable asked : float option;  (** When a phone through the cloud last asked, through this core. *)
}

let random count = In_channel.with_open_bin "/dev/urandom" (fun channel -> Option.get (In_channel.really_input_string channel count))

module Wire = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type device = {
    device : string option; [@option]
    name : string option; [@option] [@drop_default]
    standing : string option; [@option]
    fingerprint : string option; [@option]
    peer : string option; [@option] [@drop_default]
    box : string option; [@option] [@drop_default]
    key : string option; [@option] [@drop_default]
  }
  [@@deriving json]

  type offer = {
    pairing : string option; [@option]
    code : string option; [@option]
    expires : float option; [@option]
    fate : string option; [@option]
  }
  [@@deriving json]

  type state = {
    issued : int option; [@option]
    minted : int option; [@option]
    misses : float list option; [@option]
    devices : device list option; [@option]
    offers : offer list option; [@option]
  }
  [@@deriving json]
end

let stored_device (entry : Wire.device) =
  Option.bind entry.device (fun id ->
      Option.map
        (fun fingerprint -> (Protocol.Device_id id, fingerprint))
        (Option.bind entry.fingerprint (fun print -> Result.to_option (Credential.fingerprint_of_string print))))

let state_to_json (state : Registry.state) =
  let fate : Registry.fate -> string = function Waiting -> "waiting" | Redeemed -> "redeemed" | Withdrawn -> "withdrawn" in
  let devices =
    List.map
      (fun (standing, fingerprint) : Wire.device ->
        let fingerprint = Some (Credential.fingerprint_to_string fingerprint) in
        let bonded id =
          Option.fold (List.assoc_opt (Protocol.Device_id id) state.bonds) ~none:(None, None, None) ~some:(fun (bond : Registry.bond) ->
              (Some bond.peer, Some bond.box, Some bond.key))
        in
        match standing with
        | Registry.Paired { Device.id = Protocol.Device_id id; name } ->
            let peer, box, key = bonded id in
            { device = Some id; name = Some (Collab.Person.Name.to_string name); standing = Some "paired"; fingerprint; peer; box; key }
        | Registry.Revoked (Protocol.Device_id id) ->
            { device = Some id; name = None; standing = Some "revoked"; fingerprint; peer = None; box = None; key = None })
      state.ledger
  in
  let offers =
    List.map
      (fun ((offer : Registry.Offer.t), kept) : Wire.offer ->
        { pairing = Some offer.pairing; code = Some (Pairing_code.to_string offer.code); expires = Some offer.expires; fate = Some (fate kept) })
      state.offers
  in
  Wire.state_to_json
    { issued = Some state.issued; minted = Some state.minted; misses = Some state.missed; devices = Some devices; offers = Some offers }

let read t =
  let empty : Registry.state = { offers = []; missed = []; minted = 0; issued = 0; ledger = []; bonds = [] } in
  match Yojson.Safe.from_file t.file with
  | exception (Sys_error _ | Yojson.Json_error _) -> empty
  | json -> (
      match Derived.read Wire.state_of_json json with
      | Error _ -> empty
      | Ok state ->
          let number value = Option.value ~default:0 value in
          let items value = Option.value ~default:[] value in
          {
            issued = number state.issued;
            minted = number state.minted;
            missed = Option.value ~default:[] state.misses;
            ledger =
              List.filter_map
                (fun entry ->
                  Option.bind (stored_device entry) (fun (id, fingerprint) ->
                      match entry.standing with
                      | Some "revoked" -> Some (Registry.Revoked id, fingerprint)
                      | Some _ | None ->
                          Option.map
                            (fun name -> (Registry.Paired (Device.make ~id ~name), fingerprint))
                            (Option.bind entry.name (fun name -> Result.to_option (Collab.Person.Name.of_string name)))))
                (items state.devices);
            bonds =
              List.filter_map
                (fun (entry : Wire.device) ->
                  match (entry.device, entry.peer, entry.box, entry.key) with
                  | Some id, Some peer, Some box, Some key -> Some (Protocol.Device_id id, { Registry.peer; box; key })
                  | _ -> None)
                (items state.devices);
            offers =
              List.filter_map
                (fun (entry : Wire.offer) ->
                  let code = Option.bind entry.code (fun given -> Result.to_option (Pairing_code.parse given)) in
                  let (kept : Registry.fate option) =
                    match entry.fate with
                    | Some "waiting" -> Some Registry.Waiting
                    | Some "redeemed" -> Some Registry.Redeemed
                    | Some "withdrawn" -> Some Registry.Withdrawn
                    | Some _ | None -> None
                  in
                  match (entry.pairing, code, entry.expires, kept) with
                  | Some pairing, Some code, Some expires, Some kept -> Some (Registry.Offer.make ~pairing ~code ~expires, kept)
                  | _ -> None)
                (items state.offers);
          })

let save file (state : Registry.state) =
  let temporary = file ^ ".tmp" in
  match
    (try Unix.mkdir (Filename.dirname file) 0o700 with Unix.Unix_error (Unix.EEXIST, _, _) -> ());
    Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o600 temporary (fun channel ->
        Out_channel.output_string channel (Yojson.Basic.to_string (state_to_json state)));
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
      asked = None;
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
      | json -> (
          match Derived.read Wire.state_of_json json with
          | Ok { devices = Some entries; _ } -> List.filter_map stored_device entries
          | Ok _ | Error _ -> [])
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
      (save t.file { offers = []; missed = []; minted = 0; issued = List.length named; ledger; bonds = [] })
  in
  (match Sys.file_exists t.file with false -> imported () | true -> ());
  t

let minted ~base (offered : Registry.Offer.t) =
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

let asked_names t = List.filter_map (fun (event : Protocol.event) -> match event.body with Device_asked { pairing; name; _ } -> Some (pairing, name) | _ -> None) (Log.since t.log 0)

let offer t ~base ~replaces =
  let asked = Option.bind replaces (fun replaced -> List.assoc_opt replaced (List.rev (asked_names t))) in
  Result.map
    (fun (fresh : minted) ->
      Option.iter (fun name -> ignore (Log.append t.log ~session:t.session (Device_asked { pairing = fresh.pairing; name; expires = Unix.gettimeofday () +. Registry.lifetime }))) asked;
      fresh)
    (Result.map (minted ~base) (locked t (fun registry -> Ok (Registry.offer registry ~now:(Unix.gettimeofday ()) ~replaces))))

let ask t ~base ~name =
  Result.bind (Collab.Person.Name.of_string name) (fun name ->
      let now = Unix.gettimeofday () and asking_gap = 5. in
      match t.asked with
      | Some last when now -. last < asking_gap -> Error `Too_soon
      | Some _ | None ->
          t.asked <- Some now;
          let previous = Option.map fst (List.nth_opt (List.rev (asked_names t)) 0) in
          Result.map
            (fun (fresh : minted) ->
              ignore
                (Log.append t.log ~session:t.session
                   (Device_asked { pairing = fresh.pairing; name = Collab.Person.Name.to_string name; expires = now +. Registry.lifetime }));
              fresh)
            (Result.map (minted ~base) (locked t (fun registry -> Ok (Registry.offer registry ~now ~replaces:previous)))))

let decline t pairing =
  Result.map
    (fun () -> ignore (Log.append t.log ~session:t.session (Device_declined { pairing })))
    (locked t (fun registry -> Ok (Registry.withdraw registry pairing)))

let redeem ?bond t ~master ~code ~name =
  Result.bind (Collab.Person.Name.of_string name) (fun name ->
      Result.map
        (fun (paired : Registry.paired) ->
          ignore
            (Log.append t.log ~session:t.session
               (Device_paired { device = paired.device.id; name = Collab.Person.Name.to_string paired.device.name; pairing = paired.pairing }));
          (paired.device, paired.credential))
        (Result.join (locked t (fun registry -> Ok (Registry.redeem ?bond registry ~now:(Unix.gettimeofday ()) ~master ~code ~name)))))

let asks t =
  let names = asked_names t in
  List.filter_map
    (fun (offer : Registry.Offer.t) ->
      Option.map (fun name -> { pairing = offer.pairing; name; code = Pairing_code.to_string offer.code; expires = offer.expires }) (List.assoc_opt offer.pairing names))
    (Registry.waiting (Registry.restore ~random:t.random (read t)) ~now:(Unix.gettimeofday ()))

let waiting t = Registry.waiting (Registry.restore ~random:t.random (read t)) ~now:(Unix.gettimeofday ())
let missed t = Result.join (locked t (fun registry -> Ok (Registry.miss registry ~now:(Unix.gettimeofday ()))))
let bonded t id = Registry.bonded (Registry.restore ~random:t.random (read t)) id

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
