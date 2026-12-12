(** The API parity ratchet (docs/dev.md): every protocol message a built-in app of the shell uses, a widget can use too,
    through the widget library. What the shell uses and no widget reaches yet is private; that list may only shrink. *)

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

val unreached : shell:entry list -> widget:entry list -> entry list
val baseline : string -> (entry list, [> `Apiparity of string ]) result
val to_baseline : entry list -> string
val changes : baseline:entry list -> entry list -> change list
val named : entry -> string
