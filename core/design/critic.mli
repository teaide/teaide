(** A design critic apart from the author: what it is asked of a shot (one question per finding the critique measured,
    "no defect" a fine answer, and what else it sees, each at a point of the shot), what it is asked of two versions in
    one order, and what its answers mean. The model behind it starts from nothing each time. *)

(** One question of the checklist: its number and the measured finding it asks about. *)
type item = { number : int; finding : Critique.finding }

(** What the critic said of one question. *)
type verdict = Defect | No_defect

(** A visual defect the critic saw that no question named: what is wrong, the point of the shot it is at (CSS pixels),
    and the check it falls under. *)
type claim = { summary : string; x : float; y : float; check : Critique.check }

(** The element at a claim's point: a readable selector of it, and of it and its ancestors. *)
type probed = { where : string; chain : string list }

type answer = { verdicts : (int * verdict) list; claims : claim list }

val checklist : Critique.finding list -> item list
val system : string
val asked : subject:string -> item list -> string
val read : string -> (answer, [> `Critic of string ]) result

(** The findings that stand after the critic: every must-fix one, and the others it did not call "no defect". *)
val confirmed : item list -> answer -> Critique.finding list

(** A [Verify] finding for each claim whose point holds an element that no measured finding of its check names;
    a claim with nothing at its point is dropped, and so is one a measurement already covers. *)
val verified : measured:Critique.finding list -> (claim * probed option) list -> Critique.finding list

val comparing : string
val compared : subject:string -> string
val preference : string -> Rounds.preference
