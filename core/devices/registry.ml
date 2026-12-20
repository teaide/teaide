type refusal = Code_unknown | Code_used | Code_expired | Locked | Device_unknown of Protocol.device_id

module Offer = struct
  type t = { pairing : string; code : Pairing_code.t; expires : float }

  let make ~pairing ~code ~expires = { pairing; code; expires }
end

type standing = Paired of Device.t | Revoked of Protocol.device_id
type paired = { device : Device.t; credential : Credential.t; pairing : string }

type fate = Waiting | Redeemed | Withdrawn
type bond = { peer : string; box : string; key : string }

type state = {
  offers : (Offer.t * fate) list;
  missed : float list;
  minted : int;
  issued : int;
  ledger : (standing * Credential.fingerprint) list;
  bonds : (Protocol.device_id * bond) list;
}

type t = {
  random : int -> string;
  mutable offers : (Offer.t * fate) list;
  mutable missed : float list;
  mutable minted : int;
  mutable issued : int;
  mutable ledger : (standing * Credential.fingerprint) list;
  mutable bonds : (Protocol.device_id * bond) list;
}

let lifetime = 300.
let misses = 5
let create ~random ~issued ~ledger = { random; offers = []; missed = []; minted = 0; issued; ledger; bonds = [] }
let state (t : t) : state = { offers = t.offers; missed = t.missed; minted = t.minted; issued = t.issued; ledger = t.ledger; bonds = t.bonds }

let restore ~random (state : state) : t =
  { random; offers = state.offers; missed = state.missed; minted = state.minted; issued = state.issued; ledger = state.ledger; bonds = state.bonds }

let offer t ~now ~replaces =
  t.minted <- t.minted + 1;
  let fresh = { Offer.pairing = Printf.sprintf "k%d" t.minted; code = Pairing_code.mint t.random; expires = now +. lifetime } in
  t.offers <-
    (fresh, Waiting)
    :: List.filter_map
         (fun ((known : Offer.t), fate) ->
           match fate with
           | _ when known.expires < now -. 3600. -> None
           | Waiting when Option.equal String.equal (Some known.pairing) replaces -> Some (known, Withdrawn)
           | fate -> Some (known, fate))
         t.offers;
  fresh

let miss t ~now =
  let live = List.exists (fun ((known : Offer.t), fate) -> fate = Waiting && known.expires >= now) t.offers in
  let recent = List.filter (fun at -> at > now -. lifetime) t.missed in
  t.missed <- (if live then now :: recent else recent);
  if live && List.length t.missed >= misses then begin
    t.offers <- List.map (fun (known, fate) -> (known, match fate with Waiting -> Withdrawn | other -> other)) t.offers;
    t.missed <- [];
    Error (`Registry Locked)
  end
  else Error (`Registry Code_unknown)

let withdraw t pairing =
  t.offers <- List.map (fun ((known : Offer.t), fate) -> (known, match fate with Waiting when String.equal known.pairing pairing -> Withdrawn | other -> other)) t.offers

let waiting t ~now = List.filter_map (fun ((known : Offer.t), fate) -> match fate with Waiting when known.expires >= now -> Some known | Waiting | Redeemed | Withdrawn -> None) t.offers

let bonded t id =
  List.find_map
    (fun (standing, _) ->
      match standing with Paired device when device.Device.id = id -> Option.map (fun bond -> (device, bond)) (List.assoc_opt id t.bonds) | Paired _ | Revoked _ -> None)
    t.ledger

let redeem ?bond t ~now ~master ~code ~name =
  let found =
    Result.fold ~error:(fun (`Pairing_code Pairing_code.Malformed) -> None)
      ~ok:(fun presented ->
        List.find_map
          (fun ((known : Offer.t), fate) -> Option.map (fun _ -> (known, fate)) (Pairing_code.same known.code presented))
          t.offers)
      (Pairing_code.parse code)
  in
  let missed () = miss t ~now in
  match found with
  | None -> missed ()
  | Some (_, Redeemed) -> Error (`Registry Code_used)
  | Some (_, Withdrawn) -> Error (`Registry Code_expired)
  | Some (known, Waiting) when known.expires < now -> Error (`Registry Code_expired)
  | Some (known, Waiting) ->
      t.issued <- t.issued + 1;
      let device = Device.make ~id:(Protocol.Device_id (Printf.sprintf "d%d" t.issued)) ~name in
      let credential = Credential.mint ~random:t.random ~master in
      t.offers <- List.map (fun ((offer : Offer.t), fate) -> (offer, if offer.pairing = known.pairing then Redeemed else fate)) t.offers;
      t.missed <- [];
      t.ledger <- (Paired device, Credential.fingerprint credential) :: t.ledger;
      Option.iter (fun bond -> t.bonds <- (device.id, bond credential) :: t.bonds) bond;
      Ok { device; credential; pairing = known.pairing }

let holder t presented =
  let candidate = Credential.presented presented in
  List.find_map (fun (standing, fingerprint) -> Option.map (fun _ -> standing) (Credential.matches fingerprint candidate)) t.ledger

let revoke t id =
  match List.find_map (fun (standing, _) -> match standing with Paired device when device.Device.id = id -> Some device | _ -> None) t.ledger with
  | None -> Error (`Registry (Device_unknown id))
  | Some device ->
      t.ledger <-
        List.map
          (fun (standing, fingerprint) ->
            match standing with Paired known when known.Device.id = id -> (Revoked id, fingerprint) | other -> (other, fingerprint))
          t.ledger;
      Ok device

let devices t = List.rev (List.filter_map (fun (standing, _) -> match standing with Paired device -> Some device | Revoked _ -> None) t.ledger)
let ledger t = t.ledger
