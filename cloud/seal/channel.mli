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

(** What binds a phone's stream to what only the phone and its Mac know: a live pairing code, or the phone's key; a guest's, its invite. *)
module Proof : sig
  type t

  (** PBKDF2-HMAC-SHA256 rounds a code is stretched by, over the stream's opening: each guess costs them. *)
  val rounds : int

  (** From a code's 8 symbols, upper case, without the dash: stretched by {!rounds} with both hellos and both box keys as salt. *)
  val pairing : string -> t

  (** A stream that only asks for a code, which proves nothing. *)
  val asking : t

  (** The key a phone's credential gives its streams: HKDF-SHA256 of it, apart from the cookie's fingerprint; 32 octets. *)
  val key : string -> string

  (** From a key as {!key} gave it, which this Mac keeps for a phone paired through the cloud. *)
  val kept : string -> t option

  (** A guest's stream through a door: the proof its invite's secret gives. *)
  val invited : Invited.t -> t
end

type pending
type t

val start : unit -> pending * Hello.t

(** A fresh key given by its secret: the test vectors the browser's channel is checked against. *)
val known : string -> (pending * Hello.t) option
val agree : Keys.t -> pending -> role -> peer:Cloud_wire.Public_key.Box.t -> Hello.t -> (t, [> `Seal of error ]) result

(** A phone's stream: {!agree} with the proof mixed in, so a side that lacks it derives other keys. *)
val vouched : Keys.t -> pending -> role -> peer:Cloud_wire.Public_key.Box.t -> proof:Proof.t -> Hello.t -> (t, [> `Seal of error ]) result

(** A stream between two people's cores keyed by a secret both hold (a room invite's), instead of devices' keys: a side
    that lacks it cannot open the first frame. *)
val shared : pending -> role -> secret:string -> Hello.t -> (t, [> `Seal of error ]) result

val seal : t -> string -> (t * string, [> `Seal of error ]) result
val unseal : t -> string -> (t * string, [> `Seal of error ]) result
