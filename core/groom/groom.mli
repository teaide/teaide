(** Two models think a raw task through before any work: each drafts it alone, one settles the drafts, the person decides
    what is theirs, and a task is written. Models only read meanwhile. *)

(** The models of a groom, as each is told of the other. *)
type pair = { first : Protocol.groom_side; second : Protocol.groom_side }

type drafts = { one : string; two : string }

(** What the person said to the questions. *)
type reply =
  | Picked of (Protocol.groom_question * Protocol.groom_option) list
  | Left_to_models
  | In_words of string

type refusal =
  | Unfenced
  | Misread
  | Lone_option of string  (** A question with fewer than two answers. *)
  | No_steps
  | Unanswered of string  (** A question the person's reply leaves out. *)

val explained : refusal -> string

(** Who the second seat is: another model, or the first one again in a chat of its own. *)
val sides : first:Protocol.groom_side -> second:Protocol.groom_side -> pair

val drafting : pair -> Protocol.groom_seat -> recalled:string -> string -> string
val comparing : pair -> words:string -> drafts -> string
val compared : string -> (Protocol.groom_talk, [> `Groom of refusal ]) result
val replied : Protocol.groom_talk -> int list -> (reply, [> `Groom of refusal ]) result
val writing : words:string -> Protocol.groom_talk -> reply -> string
val written : string -> (Protocol.groom_task, [> `Groom of refusal ]) result

(** What a model reads to give the same answer again, well formed. *)
val again : refusal -> string

(** The task as Markdown, for the agent that does it and for the person's clipboard. *)
val told : Protocol.groom_task -> string

(** Each groom of the log as it stands, oldest first, with when it came up. *)
val of_events : Protocol.event list -> (float * Protocol.groom) list

type standing =
  | Under_way of string  (** What the models do now. *)
  | Awaits_person
  | Over

val standing : Protocol.groom -> standing
