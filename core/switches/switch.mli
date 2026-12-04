(** An opam switch on this machine: its name, its folder, its OCaml and which of the language servers asked for it holds. *)

type t = private {
  name : string;
  prefix : string;
  ocaml : Version.t;
  servers : string list;
  libraries : string list;  (** The folders of its [lib]. *)
}

val make : name:string -> prefix:string -> ocaml:Version.t -> servers:string list -> libraries:string list -> t

(** The switches under the opam root ([$OPAMROOT], else [~/.opam]) whose OCaml can be read. *)
val found : servers:string list -> t list

(** The switch for a project: one that holds [server] and whose OCaml every bound admits; the one that last built the
    project when it qualifies, else the one holding most of the project's libraries, then the newest OCaml. *)
val chosen : server:string -> Wanted.t -> t list -> t option
