(** Where TeaIDE lives on the internet, written once; scripts, the cloud's machine and the landing take it from here. *)

val domain : string

(** Where one version's files are: [SHA256SUMS] and the archives, under their versioned names. *)
val download : string -> string

val download_base : string
val cloud_host : string
val cloud_origin : string
val cloud_port : int
val app_host : string
val app_origin : string
val stamped : string -> string
