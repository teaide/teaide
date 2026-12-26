(** The models the person can choose from, as Claude Code, Codex and Anthropic's API list them themselves; kept for a while. *)

(** What was last heard, with the models of a key only for that key; none before anything answered. *)
val known : anthropic_key:string option -> Protocol.offered_models option

(** Asks whoever was not asked lately, and says whether [known] now tells something else. A source that cannot answer keeps what it said before. *)
val refreshed : anthropic_key:string option -> [ `Changed | `Same ] Lwt.t
