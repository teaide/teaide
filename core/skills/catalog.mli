(** The skills an agent may read: those shipped with TeaIDE, the person's, the organization's and the project's. A
    skill of a later place hides one of the same name from an earlier place, so the project wins, then the
    organization, then the person, then TeaIDE. *)

(** The four folders skills are found in, each holding one folder per skill. *)
type roots = { built_in : string; person : string; org : string; project : string }

(** [<config>/skills/], [<config>/org/skills/] and [PROJECT/.teaide/skills/] beside the shipped folder. *)
val roots : built_in:string -> config:string -> project:string -> roots

(** A folder that is not a skill, and why. *)
type rejected = { source : Skill.Source.t; folder : string; error : Skill.error }

type t

val discover : roots -> t
val skills : t -> Skill.t list
val hidden : t -> Skill.t list
val rejected : t -> rejected list
val find : t -> string -> Skill.t option
val applying : touching:string list -> t -> Skill.t list
val prompt : t -> string
val inlined : cap:int -> Skill.t list -> string
