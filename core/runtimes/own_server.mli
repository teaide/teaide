(** The MCP servers a person set up for the runtime itself, in their Claude Code or Codex, as a chat's turn uses them. *)

(** A call of a tool of such a server. *)
type t = { server : string; tool : string; arguments : Derived.Foreign.t option }

type answer = Allowed | Declined

(** Whether the person lets TeaIDE run what the folder brings: only then do the servers its files name start. *)
type folder =
  | Trusted
  | Untrusted
  | Strangers  (** A pull request's code: neither its servers nor any other setting in it counts, whatever the project's trust. *)

(** What a process may reach: TeaIDE's server alone, or theirs too, each call that may change something held until
    [asked] answers. *)
type reach = Kept_off | Theirs of { folder : folder; asked : t -> answer Lwt.t }

(** The name TeaIDE's own server goes by. *)
val ours : string

(** The name Claude Code gives the tool, [mcp__notes__send], and the call that name says. *)
val wire_name : t -> string

val of_wire_name : arguments:Derived.Foreign.t option -> string -> t option

(** The arguments as the person reads them; none when the call takes none. *)
val given : t -> string option

(** The words of a tool's result. *)
val said : Derived.Foreign.t -> string
