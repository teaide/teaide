(** The model a project's agents use, as its [.teaide/model.json] names it, and whether the key it needs is at hand. *)

type provider =
  | Anthropic of { model : string }
  | Endpoint of { base_url : string; model : string }  (** An OpenAI-compatible endpoint, such as Qwen's. *)
  | Command of { command : string }  (** A local program that reads the prompt on stdin. *)
  | Replay of { script : string }  (** Recorded turns; no tokens are spent. *)

type key =
  | Not_needed
  | In_environment of string  (** The variable the provider reads holds a key. *)
  | Kept  (** A key saved in Model Settings. *)
  | Missing of string  (** The variable the provider reads is unset or empty. *)

type t =
  | Unset  (** No [.teaide/model.json] yet. *)
  | Unreadable of string  (** The file names no model TeaIDE knows; why. *)
  | Set of { provider : provider; key : key }

val read : project:string -> t
val to_json : t -> Yojson.Safe.t

val environment : unit -> Yojson.Safe.t
(** Whether the keys the providers read are set where TeaIDE runs, whatever the project names. *)
