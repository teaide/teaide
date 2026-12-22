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

(** Its SHA-256, as a [SHA256SUMS] text lists it. *)
val digest : t -> string -> string option
