(** What a session runs with: the model, its token budget, what runs without the person's yes, where a workspace goal's
    work lands, and the integrations its agents do not get. The defaults come from [.teaide/agents.json] with the
    person's own [agents.json] over it (its ["tuning"] object holds the knobs of {!Tuning}); a session's [session.set] changes stack on them, and [session.undone] takes the
    newest one off. *)

(** The model: the project's own ([.teaide/model.json]), or one named for this session. *)
type model = Project_model | Named of string

(** What runs without asking: terminal commands by prefix, and integration tools as [integration.tool] or
    [integration.*]. *)
type autonomy = { commands : string list; tools : string list }

(** Where an agent's edits go: straight into the chat's checkout, or staged until the person accepts them. *)
type edits = Autonomous | Ask_before_changes

type t = { model : model; budget : int; autonomy : autonomy; place : Protocol.workspace_place; skipped : string list; models : string list;  (** The models the person named, most capable first. *)
  patience : Watch.Patience.t;  (** How long an agent may stay quiet before it counts as not responding. *)
  tuning : Tuning.t;  (** The knobs an evaluation turns: the planner's guidance, routing words, the maker's effort, caps, models per step. *)
  edits : edits;  (** From ["edits"]: ["autonomous"] (the default) or ["ask_before_changes"]. *)
}

(** What a change adds to what runs without asking, if anything. *)
type widening = Same_or_narrower | Wider of autonomy

val defaults : project:string -> person:string -> t
(** [agents.json], a person's or a project's: each setting where the file has one. *)
module File : sig
  type t

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
end

val overlaid : t -> File.t -> t
val applied : t -> Protocol.session_setting -> t
val of_events : t -> Protocol.goal_id -> Protocol.event list -> t
val newest : Protocol.goal_id -> Protocol.event list -> Protocol.session_setting option
val widening : t -> Protocol.session_setting -> widening
val frees : autonomy -> command:string -> string option
val frees_tool : autonomy -> integration:string -> tool:string -> string option
val cheaper : t -> current:string -> string option
val file : t -> File.t
