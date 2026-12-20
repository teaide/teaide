(** The opam switch TeaIDE offers once for a project whose environment lacks its OCaml language server, and the words
    that pick a switch ("use switch test54") or tell the toolchain ("which toolchain"). *)

(** Why a switch was not taken. *)
type error = Unknown_switch of string | Unwritable of { path : string; report : string }

(** At start, for a trusted project with no toolchain of its own: says on the lsp card what is missing, and asks once
    whether to use the switch {!Switch.chosen} finds; a yes is {!used}. *)
val run : Log.t -> session:Protocol.session_id -> project:string -> Integration.Hub.t -> Toolchain.t -> unit Lwt.t

(** Writes [.teaide/toolchain.json] for the switch, sets its environment in this process and starts the code
    integrations again. *)
val used : project:string -> Integration.Hub.t -> string -> (Switch.t, [> `Offer of error ]) result

(** The project's toolchain and its OCaml language server, in a sentence or two. *)
val restarted : Integration.Hub.t -> unit

val told : project:string -> string

val explained : error -> string
