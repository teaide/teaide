(** The model that writes widgets and runs agents, as [.teaide/model.json] names it. *)

type t

(** What a turn belongs to; a replay script finds its recorded replies by it. *)
type cue =
  | Widget  (** A widget the person asked for. *)
  | Planning of { goal : string }  (** The planner of a goal. *)
  | Doing of { goal : string; part : string; round : int }  (** One part of a goal, after [round] returns. *)
  | Asking of { question : string }  (** A read-only question about the project. *)

val read : project:string -> (t, [> `Model of Protocol.model_setup ]) result
val name : t -> string
val answer : t -> system:string -> string -> (string, [> `Model of Protocol.model_fault ]) result Lwt.t
val turn : t -> cue:cue -> system:string -> Llm.message list -> (Llm.reply, [> `Model of Protocol.model_fault ]) result Lwt.t
val content : project:string -> Llm.message -> Yojson.Safe.t
