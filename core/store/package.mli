(** An app package, a [.teaapp] (docs/store.md): the app's folder as a deterministic ustar archive (its files sorted by
    path, hidden ones left out, owner and time zeroed), its content hash over those bytes, and, once signed, a last
    entry [teaapp.seal] naming the author, their ed25519 key and the signature. Packing a folder twice gives the same
    bytes, and only bytes in exactly that form read back, so a changed byte anywhere is noticed. *)

(** A content hash, written [sha256:<hex>]. *)
module Hash : sig
  type t

  val of_string : string -> t option
  val to_string : t -> string
  val equal : t -> t -> bool
end

(** Who signed a package: the author app.json names, their key, and the signature over the app's name, version,
    author and content hash. *)
type seal = private { author : string; key : Key.Public.t; signature : Key.Signature.t }

type t

(** Why a folder or bytes are not a package. *)
type error =
  | Unreadable of { path : string; report : string }
  | No_manifest  (** The folder or the archive has no [app.json]. *)
  | Manifest of Apps.App.error
  | Reserved  (** The folder holds a file named [teaapp.seal]. *)
  | Not_a_file of string  (** A link or a device under the folder. *)
  | Archive of string  (** Not an archive of this form, and why. *)
  | Seal_unreadable

val pack : string -> (t, [> `Package of error ]) result
val of_bytes : string -> (t, [> `Package of error ]) result
val to_bytes : t -> string

(** The package sealed by this key as app.json's author. *)
val signed : Key.Secret.t -> t -> (t, [> `Package of error ]) result

val app : t -> Apps.App.t
val hash : t -> Hash.t
val seal : t -> seal option

(** What a seal signs. *)
val message : t -> string

val size : t -> int

(** Its files, by path under the app's folder, sorted. *)
val files : t -> (string * string) list

(** Writes its files into a folder that does not exist yet. *)
val unpacked : t -> into:string -> (unit, [> `Package of error ]) result

val explained : error -> string
