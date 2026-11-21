(** One browser's push subscription: the push service endpoint and the keys the browser decrypts with. *)

type t

type refusal =
  | Not_json  (** Not an object with endpoint, keys.p256dh and keys.auth strings. *)
  | Not_https of string  (** The endpoint is not an https:// URL; carries it. *)
  | Unknown_service of string  (** The endpoint's host is not a known push service; carries the host. *)
  | Bad_key  (** p256dh is not base64url of a 65-byte uncompressed P-256 point on the curve. *)
  | Bad_secret  (** auth is not base64url of exactly 16 bytes. *)

val parse : ?also:string -> Yojson.Safe.t -> (t, [> `Subscription of refusal ]) result
val endpoint : t -> string
val audience : t -> string
val key : t -> string
val secret : t -> string
val to_json : t -> Yojson.Safe.t
