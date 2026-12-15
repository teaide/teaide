(** [.teaide/model.json], as a person or TeaIDE writes it: the model the project runs on, and the ones set up beside it.
    A field that does not fit reads as absent. *)

type t = {
  profiles : Protocol.configured_model list option;
  provider : string option;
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

(** The same of a file's JSON, one of before converted; none when it is no object. *)
val read : Yojson.Safe.t -> t option

(** The fields a choice of the settings is written as. *)
val of_choice : Protocol.configured_model -> t

(** The names of the fields above: the rest of the file is the person's. *)
val own : string list

(** What a provider is called in the file. *)
val provider : Protocol.configured_model -> string
