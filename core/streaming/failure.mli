(** Why a provider gave no answer, read from its own report: a usage limit, a sign-in gone, servers too busy, or
    another error in the provider's words. The kind of error a provider names (Claude Code's [subtype], the API's
    [error.type]) is never kept as a word. *)

(** The programs that answer on the person's own plan. *)
type runtime = Claude_code | Codex

(** When a usage limit resets: a clock time, and the day before it when the report names one. *)
module Reset : sig
  type t

  (** Claude Code's words after [resets]: [1:30pm (Europe/Istanbul)], [5am], [Oct 6, 1pm]. *)
  val of_claude_code : string -> t option

  (** The time as people read it: [1:30 PM], [Oct 6, 1 PM]. *)
  val said : t -> string
end

type t =
  | Usage_limit of { runtime : runtime; resets : Reset.t option }  (** The plan's usage limit is reached. *)
  | Signed_out of runtime  (** The sign-in is missing or expired. *)
  | Outdated of { runtime : runtime; version : string; needed : string }  (** The program is older than the chosen model takes. *)
  | Overloaded  (** The provider's servers are too busy now. *)
  | Unknown of string option  (** Another error, in the provider's words when it gave any. *)

(** The words of Claude Code's result when [is_error] is true, whatever its [subtype]. *)
val of_claude_code : string -> t
