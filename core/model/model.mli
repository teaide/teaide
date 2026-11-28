(** The model that writes widgets and runs agents, as [.teaide/model.json] names it. *)

type t

(** What a turn belongs to; a replay script finds its recorded replies by it. *)
type cue =
  | Widget of { wish : string }  (** A widget the person asked for, in their words. *)
  | Planning of { goal : string }  (** The planner of a goal. *)
  | Doing of { goal : string; part : string; round : int }  (** One part of a goal, after [round] returns. *)
  | Asking of { question : string }  (** A read-only question about the project. *)
  | Arranging of { words : string }  (** A change of the person's arrangement of TeaIDE, in their words. *)
  | Critiquing of { subject : string }  (** A design critic apart from the author, on what it is shown: [subject] names the work and the question. *)

val read : project:string -> (t, [> `Model of Protocol.model_setup ]) result
val name : t -> string
val named : t -> string -> t
val turn : t -> cue:cue -> system:string -> Llm.message list -> (Llm.reply, [> `Model of Protocol.model_fault ]) result Lwt.t
val content : project:string -> Llm.message -> Yojson.Safe.t
