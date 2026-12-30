(** A version's Linux tarball on the download site ([Release.download], or [$TEAIDE_DOWNLOAD_BASE] in tests), which the
    site's [SHA256SUMS] vouches for. *)

type t = private {
  name : string;  (** [teaide-0.1.4-linux-amd64.tar.gz] *)
  folder : string;  (** The one folder it holds, [teaide-0.1.4-linux-amd64]. *)
  url : string;
  sums : string;  (** Where its [SHA256SUMS] is. *)
}

(** None for a platform no tarball is published for. *)
val of_platform : version:string -> Platform.t -> t option

(** What the site said of a release. *)
type heard =
  | Out of string  (** Published, with its SHA-256. *)
  | Not_out  (** The site has no such release, or lists it without this tarball. *)
  | Unclear of string  (** The site did not say, and why: it was down, or something else answered for it. *)

(** An answer for [sums], by its status and its text. *)
val heard : t -> Status.t -> string -> heard
