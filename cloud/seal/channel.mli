(** One stream's end-to-end encryption between two devices: fresh X25519 keys on both sides plus the devices' own,
    HKDF-SHA256, then ChaCha20-Poly1305 with a key and a counter per direction. A relay sees only sealed frames. *)

(** Why a channel cannot be made or a frame cannot be opened. *)
type error =
  | Bad_point  (** The peer's key is not a usable X25519 point. *)
  | Forged  (** The frame was changed, replayed, reordered or sealed with another key. *)
  | Exhausted  (** The counter ran out; open a new stream. *)

(** Which side of the stream this end is. *)
type role = Opener | Answerer

(** The fresh public key one side sends first. *)
module Hello : sig
  type t

  val of_octets : string -> t option
  val to_octets : t -> string
end

type pending
type t

val start : unit -> pending * Hello.t
val agree : Keys.t -> pending -> role -> peer:Cloud_wire.Public_key.Box.t -> Hello.t -> (t, [> `Seal of error ]) result

(** A stream between two people's cores keyed by a secret both hold (a room invite's), instead of devices' keys: a side
    that lacks it cannot open the first frame. *)
val shared : pending -> role -> secret:string -> Hello.t -> (t, [> `Seal of error ]) result

val seal : t -> string -> (t * string, [> `Seal of error ]) result
val unseal : t -> string -> (t * string, [> `Seal of error ]) result
