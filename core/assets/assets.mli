(** The shell's own files as the listener serves them: gzip-compressed once per version for a browser that accepts it,
    and revalidated by a strong [ETag] ([Cache-Control: no-cache]) so a reload over the cloud relay costs one 304. *)

(** How a body travels, read from a request's [Accept-Encoding]: gzip when it (or [*]) is listed with a non-zero quality. *)
module Encoding : sig
  type t = Gzip | Identity

  val accepted : string option -> t
end

(** The files of one folder, with the compressed bodies kept by path, modification time and size. *)
type t

val create : root:string -> kept:string -> t

(** The answer to a [GET] of a path. *)
type answer =
  | Missing  (** Not a shell file: outside the folder, of a type not served, or absent. *)
  | Unchanged of (string * string) list  (** [304 Not Modified] with these headers and no body. *)
  | Found of { headers : (string * string) list; body : string }  (** [200 OK]. *)

val answer : t -> path:string -> accept_encoding:string option -> if_none_match:string option -> answer
