(** A door: how a guest with an invite reaches one core through the cloud, without an account. The core says its live
    doors when it serves, each with a lock; a guest's link shows the door's key, and the cloud joins it to that core only
    when the key fits the lock. The key and the lock come from the invite's secret by a one-way function, apart from the
    proof that binds the guest's sealed streams, so the cloud can open neither those streams nor any other door. *)

(** An invite's id: 16 lower-case hex digits. *)
module Id : sig
  type t = private string

  val of_string : string -> t option
  val to_string : t -> string
end

(** What a guest shows the cloud for a door: 32 octets, sent as unpadded base64url. *)
module Key : sig
  type t

  val of_octets : string -> t option
  val to_octets : t -> string
end

(** What the core tells the cloud a door's key hashes to: 32 octets. *)
module Lock : sig
  type t

  val of_octets : string -> t option
  val to_octets : t -> string
end

type t = { id : Id.t; lock : Lock.t; expires : float  (** Seconds since the epoch; the cloud stops opening it then. *) }

(** A guest's link: the Mac it visits, the door, and the key it shows. *)
type visit = { host : Device.Id.t; door : Id.t; key : Key.t }

val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result

(** It, while it still opens at [now]. *)
val live : now:float -> t -> t option

(** A guest's link as its WebSocket subprotocol writes it, after ours: [door.<host>.<door>.<key>]. *)
val visit_to_string : visit -> string

val visit_of_string : string -> visit option
