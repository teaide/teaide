(** The API parity ratchet (docs/dev.md, docs/mcp.md): shell ⊆ widgets ⊆ MCP. Every protocol message a built-in app of
    the shell uses, a widget can use too, through the widget library; and every one a widget can use, an agent can
    over MCP. What a column uses and the next does not reach yet is listed in that column's baseline, which may only
    shrink. *)

(** The union of the protocol a message belongs to. *)
type message =
  | Command  (** Sent to the core. *)
  | Event  (** Logged by the core and followed. *)
  | Reply  (** Answered to one client. *)

(** One protocol message, such as [command chat.say]. *)
type entry = { message : message; kind : string }

(** A private entry that moved from the baseline. *)
type change =
  | Added of entry  (** A built-in app uses a message no widget reaches. *)
  | Dropped of entry  (** A message the baseline holds is no longer private. *)

(** What one shell module uses: every [Protocol] constructor of [Command], [Body] or [Reply] it names as a value or
    pattern, qualified or through an [exposing (Union(..))] import, never inside a comment, a string or a type. *)
val shell : Schema.t -> string -> entry list

(** What one widget library module reaches: a command or reply kind written as a string in a definition that calls
    [Elm.Kernel.Agent.call], and an event kind a [Live.listen] follows. *)
val widget : Schema.t -> string -> entry list

(** What MCP reaches: the commands its generated tools send (by kind), every event (the listen tool follows them all)
    and every reply (a tool answers the replies its command got). *)
val mcp : Schema.t -> tools:string list -> entry list

(** What [used] names that [reached] does not. *)
val unreached : used:entry list -> reached:entry list -> entry list

(** A step of the ratchet: what the shell uses against the widgets, or what the widgets use against MCP. *)
type column = Widgets | Mcp

val baseline : string -> (entry list, [> `Apiparity of string ]) result
val to_baseline : column -> entry list -> string
val changes : baseline:entry list -> entry list -> change list
val named : entry -> string
