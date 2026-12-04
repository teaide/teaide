(** The model fallback's view of the self map (docs/self.md, step 4): the entries a phrase is likeliest to name, chosen
    by the kinds its words name and by how close its words come to each entry's names and what it shows, and the
    focus, at most [bound] bytes. Each line is a ref, a kind, up to three names, a short about and what words can do.
    The lines are ordered by kind and ref only, so the same entries make the same bytes and the prompt caches. The model
    never sees the screen, only this. It answers with one small JSON object, read strictly here: a ref of the slice and
    a verb, one question between two to four refs of the slice, or none; a ref outside the slice is refused. *)

type t

(** What the model's answer comes to: one thing done, one question with each candidate as an answer, or nothing the
    slice names, and why. *)
type resolution =
  | Named of Summoning.summoned
  | Asked of { question : string; choices : (string * Summoning.summoned) list }
  | Passed of string

(** Why an answer is not read. *)
type refusal =
  | Unreadable of string  (** No JSON object, or not one of the three shapes. *)
  | Outside of string  (** A ref the slice does not hold. *)
  | Unfit of { ref : string; verb : string }  (** The verb does not act on that thing. *)

val bound : int
val chosen : Catalogue.t -> string -> t
val text : t -> string
val refs : t -> Ref.t list

(** The instructions of the turn, the same for every phrase. *)
val instructions : string

val read : t -> said:string -> string -> (resolution, [> `Slice of refusal ]) result
val explained : refusal -> string
