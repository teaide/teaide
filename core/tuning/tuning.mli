(** The knobs an evaluation turns, from the ["tuning"] object of [agents.json]: what the planner is told, which words
    route a goal, how hard the widget maker tries, how much of the rules and skills goes inline into a prompt, how much
    space widgets, layers and agents' programs get, and which model each kind of step runs on. A knob it cannot read keeps the value below it. *)

(** What the planner is told besides the format of its reply. *)
type guidance =
  | Stock_guidance
  | Guidance_from of { file : string; text : string }  (** An absolute path to a Markdown file, and its text. *)

(** How hard the widget maker tries: its attempts at a widget that builds and runs, at least one, and its rounds of
    fixing what its self-review found. *)
module Effort : sig
  type t = private { attempts : int; fixes : int }

  val make : attempts:int -> fixes:int -> t option
  val stock : t
end

(** The most bytes of the project's rules and of the skills that go inline into a session's prompt, and the most tokens
    of its repository map. *)
module Caps : sig
  type t = private { rules : int; skills : int; map : int }

  val make : rules:int -> skills:int -> map:int -> t option
  val stock : t
end

(** The bytes a program may make and hand out (R-T141): a widget's, the maker's trials included, the workspace
    program's, the starter pack and its layers, and an agent session's (R-T175), at least 1 MiB. A program that grows
    past it stops with [Too_large]. *)
module Space : sig
  type t = private { widget : int; layer : int; agent : int }

  val make : widget:int -> layer:int -> agent:int -> t option
  val stock : t
end

(** Who judges what the widget maker's self-review measured, when a finding needs judgement: the model the maker
    writes with, a model named apart, or nobody. *)
type critic = Maker_model | Critic_named of string | No_critic

(** The model a kind of step runs on when one is named; the goal's model otherwise. Unless the person named a model for
    the session, the planner and the maker run on Sonnet, the arranger and the maker's critic on Haiku, and the parts
    that change the project on the goal's model. *)
type steps = { planner : string option; part : string option; maker : string option; arranger : string option; critic : critic }

type t = { guidance : guidance; hints : Route.hints; effort : Effort.t; caps : Caps.t; space : Space.t; steps : steps }

val stock : t
(** What a file says of the knobs, each where it says it. *)
module Knobs : sig
  type models
  type t

  val models_of_json : Yojson.Basic.t -> models
  val models_to_json : models -> Yojson.Basic.t
  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t

  (** Only which model each kind of step runs on. *)
  val of_models : models -> t
end

val overlaid : t -> Knobs.t -> t
val knobs : t -> Knobs.t
