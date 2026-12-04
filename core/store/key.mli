(** Ed25519 keys (RFC 8032, through mirage-crypto-ec) that sign app packages and store indexes (docs/store.md). *)

(** A public key, written [ed25519:<base64url of its 32 bytes>]. *)
module Public : sig
  type t

  val of_string : string -> t option
  val to_string : t -> string
  val equal : t -> t -> bool
end

(** A private key. It is written only to the Keychain or a 0600 file, never printed. *)
module Secret : sig
  type t

  val generate : unit -> t
  val public : t -> Public.t
end

(** A signature, written as base64url of its 64 bytes. *)
module Signature : sig
  type t

  val of_string : string -> t option
  val to_string : t -> string
end

val sign : Secret.t -> string -> Signature.t

(** The message, when the signature over it is the key's. *)
val verified : Public.t -> Signature.t -> string -> string option

(** Where an author's private key is kept: the macOS login Keychain (account [app-signing]), or this 0600 file when
    there is no Keychain; or only this file. *)
type store = Keychain of { otherwise : string } | File of string

(** Where it was found or made. *)
type kept = In_keychain | In_file of string | Instead_of_keychain of { path : string; reason : string }

type error =
  | Exists of kept  (** [made] found a key already there. *)
  | Absent  (** [loaded] found no key: make one with [teaide app keygen]. *)
  | Unreadable of string
  | Unwritable of string

val made : store -> (Secret.t * kept, [> `Key of error ]) result Lwt.t
val loaded : store -> (Secret.t * kept, [> `Key of error ]) result Lwt.t

(** A key read from a file of its own, such as a test key ([teaide app sign --key FILE]). *)
val of_file : string -> (Secret.t, [> `Key of error ]) result

val explained : error -> string
