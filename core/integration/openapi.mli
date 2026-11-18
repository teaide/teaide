(** An HTTP API from its OpenAPI 3 description, or a Swagger 2.0 one converted to it, as a typed
    teagent module whose calls the core answers with the configured secret. *)

type t

type error =
  | Unreadable of string  (** A description file that cannot be read. *)
  | Not_fetched of { url : string; status : int }
  | Unsupported of string  (** Neither OpenAPI 3 nor Swagger 2.0: what the version field says. *)
  | Rejected of string  (** teagent refused the description, with its reason. *)

val load :
  integration:string ->
  name:string ->
  spec:string ->
  base:string option ->
  token:Config.token option ->
  (t, [> `Openapi of error | `Http of Http.error | `Yaml of Yaml.error ]) result Lwt.t

val api : t -> Api.t
val device : t -> Device.t
val class_of : t -> name:string -> Value.class_ option
val answer : t -> name:string -> Value.t -> (Value.t, Value.t) result Lwt.t option
val json_of_error : error -> Yojson.Safe.t
