(** The model that writes widgets and runs agents, as [.teaide/model.json] names it. When [TEAIDE_RECORD] names a file,
    every reply is also written into it as a replay script, the turn where a replay of the same cue finds it, with its
    usage and an estimate from the prompt's size. *)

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

val absent : t

(** The same provider on the model of this name: the API's model, or the command's [--model] (added for [claude]);
    a replay is left as it is. *)
val named : t -> string -> t

val longest : int

(** One turn, its reply cut at [limit] tokens written. [stable] is the start of the system prompt that stays the same
    from one ask to the next, before [system]: the API caches it and the conversation after it. *)
val turn :
  t -> cue:cue -> ?stable:string -> limit:int -> system:string -> Llm.message list -> (Llm.reply, [> `Model of Protocol.model_fault ]) result Lwt.t
val content : project:string -> Llm.message -> Yojson.Safe.t
