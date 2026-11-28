(** Versions of one piece of work across rounds of critique, and the best of them. *)

(** How many findings of each weight a version has; [Verify] findings count in none. *)
type tally = { must_fix : int; should_fix : int; consider : int }

val tally : Critique.finding list -> tally

(** What a critic said of two versions shown in one order: the first is better, the second, or neither. *)
type preference = First | Second | Neither

(** The critic's preference from both orders: the same version preferred both times, else [Neither]. *)
val agreed : shown:preference -> swapped:preference -> preference

(** The best of the rounds: fewest must-fix findings, then should-fix, then to consider; between two with the same
    tally, the critic's preference; the earlier round wins what is left. *)
val best : prefer:('a -> 'a -> preference) -> ('a * tally) * ('a * tally) list -> 'a * tally
