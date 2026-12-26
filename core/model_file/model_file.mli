(** [.teaide/model.json], as a person or TeaIDE writes it: the model the project runs on, and the ones set up beside it.
    A field that does not fit reads as absent. *)

type t = {
  profiles : Protocol.configured_model list option;
  provider : string option;
  brand : Protocol.model_brand option;
  base_url : string option;
  model : string option;
  effort : string option;
  script : string option;
  command : string option;
  args : string list option;
  output : string option;
}

val of_json : Yojson.Basic.t -> t
val to_json : t -> Yojson.Basic.t
val empty : t

(** The model of an Anthropic key whose file names none. *)
val anthropic_model : string

(** The same of a file's JSON, one of before converted; none when it is no object. *)
val read : Yojson.Safe.t -> t option

(** The fields a choice of the settings is written as. *)
val of_choice : Protocol.configured_model -> t

(** The names of the fields above: the rest of the file is the person's. *)
val own : string list

(** A provider the file names by its word. *)
module Provider : sig
  type t = Codex | Claude | Anthropic | Openai | Command | Replay

  (** What a file's [provider] says: a provider TeaIDE knows, or another word. *)
  type said = Known of t | Unknown of string

  val said : string -> said
  val word : t -> string
end

(** The provider a choice is written under. *)
val provider : Protocol.configured_model -> Provider.t

(** What the file's [provider] says, when it says one. *)
val said : t -> Provider.said option

(** Where a choice's model comes from: the settings keep one profile of each. *)
type source = Codex | Claude | Anthropic | Brand of Protocol.model_brand | Address | Command | Replay

val equal_source : source -> source -> bool
val source : Protocol.configured_model -> source

(** The choice, when this build offers it: a release build never offers Replay. *)
val offered : Build.t -> Protocol.configured_model -> (Protocol.configured_model, string) result

(** The file as this build reads it: a release build reads one that names Replay as no model chosen. *)
val in_build : Build.t -> t -> t option
