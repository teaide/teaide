val project_file : string -> string
val local_file : project:string -> string -> string
val read : string -> Yojson.Safe.t option
val write : string -> string -> (unit, string) result
val anthropic_key : project:string -> string option

(** The key of an OpenAI-compatible endpoint: kept in TeaIDE's config, else [OPENAI_API_KEY]; a local one needs none. *)
val openai_key : project:string -> string option

(** The key of a provider with its own address: kept in TeaIDE's config, else in the provider's own variable. *)
val brand_key : project:string -> Protocol.model_brand -> string option
val settings : project:string -> Protocol.project_models
val managed : project:string -> Protocol.configured_model list option
val configure : project:string -> Protocol.configured_model -> string option -> (Protocol.project_models, string) result
val choice : project:string -> Protocol.session_ref -> Protocol.configured_model option

(** Where the model kept for a chat comes from. *)
type standing =
  | Picked of Protocol.configured_model  (** The person picked it for this chat. *)
  | Followed of Protocol.configured_model  (** A project's default the chat moved with: it changes with the project's. *)

val standing : project:string -> Protocol.session_ref -> standing option
val record : project:string -> Protocol.session_ref -> standing option -> (unit, string) result
val choose : project:string -> Protocol.session_ref -> Protocol.configured_model option -> (unit, string) result
