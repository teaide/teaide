(** What TeaIDE makes of a package before it installs it (docs/store.md, "Signatures"). *)

(** An author by the handle app.json names and the key that signed for them. *)
type author = { handle : string; key : Key.Public.t }

(** Why a package is refused. *)
type mismatch =
  | Hash_differs of { listed : Package.Hash.t; found : Package.Hash.t }  (** The store lists another content hash. *)
  | Forged  (** The signature is not the key's over this content. *)
  | Author_differs of { app : string; sealed : string }  (** The seal names another author than app.json. *)
  | Not_the_authors_key of author  (** The author is known by other keys. *)

type t =
  | Verified of author  (** Signed by a key bound to app.json's author. *)
  | Unknown_author of author  (** Signed, by a key no store or binding vouches for. *)
  | Unsigned
  | Mismatch of mismatch

val of_package : Authors.t -> listed:Package.Hash.t option -> Package.t -> t

(** The seal's standing as the consent card and the journal show it. *)
val sealed : t -> Protocol.app_seal

val said : t -> string

(** A verdict as a caller reads it. *)
module Told : sig
  type seal = Verified | Unknown_author | Unsigned | Refused

  type t = {
    seal : seal;
    author : string option;
    key : string option;
    said : string option;  (** What TeaIDE says of it, on the app's page. *)
  }

  val to_json : t -> Yojson.Basic.t
end

val told : t -> Told.t
val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> t option
