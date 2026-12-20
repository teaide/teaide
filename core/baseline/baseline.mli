(** Whether an edit is to blame for a check that failed after it: the same command on the tree without the edit is
    the baseline. *)

(** A command a shell ran: the code in [$?] and what it printed. *)
type run = { code : int; out : string }

(** How a failing check stands against its baseline. *)
type verdict =
  | Missing of { first : string }  (** The shell found no such program: no edit causes that. *)
  | Already_fails of { first : string }  (** It fails the same way without the edit. *)
  | Worse  (** The edit made it fail, or fail in a new way. *)

(** [Missing] when the shell could not find the program, so no baseline is needed. *)
val unfound : run -> verdict option

(** Compares the run with the edit to the run without it: the same code and no line the baseline lacks, once the
    numbers in them (lines, times, process ids) are left out, is the same failure. *)
val judged : edited:run -> plain:run -> verdict

(** The line a person reads first: the first one that says error, else the first one with text. *)
val first : run -> string

(** The excused check a failure repeats: its command and first line, when the failure quotes either. *)
val repeated : (string * verdict) list -> failure:string -> (string * string) option
