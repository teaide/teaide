(** An invite's secret as a guest through the cloud uses it: from the digest the host's invite book keeps, HKDF-SHA256
    gives the proof the guest's sealed streams mix in and, apart from it, the key that opens the host's door in the
    cloud. The cloud sees the key and the lock, which give neither the proof nor the secret. *)

type t

(** From the 64 lower-case hex digits of the secret's SHA-256, as the invite book keeps them. *)
val of_digest : string -> t option

(** The 32 octets a guest's streams mix in, as [Channel.Proof.invited] takes them. *)
val proof : t -> string

val key : t -> Cloud_wire.Door.Key.t
val lock : Cloud_wire.Door.Key.t -> Cloud_wire.Door.Lock.t

(** The door, when this key fits its lock: compared in constant time. *)
val unlocks : Cloud_wire.Door.t -> Cloud_wire.Door.Key.t -> Cloud_wire.Door.t option
