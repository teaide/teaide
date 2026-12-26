(** The cloud server's HTTP API, as this device uses it. *)

type error =
  | Refused of Cloud_wire.Problem.t
  | Unreachable of string
  | Garbled of string  (** The server's answer did not read as the API's. *)

val sign_in : Cloud_wire.Origin.t -> Cloud_wire.Name.t -> (Cloud_wire.Sign_in.answer, [> `Client of error ]) result Lwt.t
val offer : Cloud_wire.Origin.t -> (Cloud_wire.Pending.offer, [> `Client of error ]) result Lwt.t
val start : Cloud_wire.Origin.t -> Cloud_wire.Pending.way -> (Cloud_wire.Pending.started, [> `Client of error ]) result Lwt.t
val poll : Cloud_wire.Origin.t -> Cloud_wire.Pending.Poll.t -> (Cloud_wire.Pending.polled, [> `Client of error ]) result Lwt.t
val cancel : Cloud_wire.Origin.t -> Cloud_wire.Pending.Poll.t -> (unit, [> `Client of error ]) result Lwt.t
val devices : Cloud_wire.Origin.t -> _ Cloud_wire.Session.t -> (Cloud_wire.Device.t list, [> `Client of error ]) result Lwt.t
val revoke : Cloud_wire.Origin.t -> _ Cloud_wire.Session.t -> Cloud_wire.Device.Id.t -> (Cloud_wire.Device.Id.t, [> `Client of error ]) result Lwt.t

(** How the account stands with companies (docs/cloud.md, "Companies"). *)
val company : Cloud_wire.Origin.t -> _ Cloud_wire.Session.t -> (Cloud_wire.Company.standing, [> `Client of error ]) result Lwt.t

(** What a person does with their company: set it up, have its domain looked at now, set whom colleagues may share with, or name an admin. *)
type act = Found of Cloud_wire.Company.founding | Check | Rule of Cloud_wire.Company.rule | Admin of Cloud_wire.Email.t

val run_company : Cloud_wire.Origin.t -> _ Cloud_wire.Session.t -> act -> (Cloud_wire.Company.standing, [> `Client of error ]) result Lwt.t

(** Whom a guest's pass was given to, as the cloud says. *)
val pass : Cloud_wire.Origin.t -> _ Cloud_wire.Session.t -> Cloud_wire.Pass.t -> (Cloud_wire.Pass.held, [> `Client of error ]) result Lwt.t

val session : Credentials.t -> (Cloud_wire.Proof.answer, [> `Client of error ]) result Lwt.t

(** The name this device was enrolled under: the one asked for, or the next free one beside the live device with other keys that holds it. *)
type naming = As_asked | Beside of Cloud_wire.Device.t

(** A sign-in and its enrolment: a core enrols itself as a computer, and records that on a device of its own keys enrolled before kinds were. *)
type login = { credentials : Credentials.t; naming : naming }

val enrol :
  config:string ->
  server:Cloud_wire.Origin.t ->
  Cloud_wire.Sign_in.answer ->
  device:Cloud_wire.Name.t ->
  (login, [> `Client of error | `Credentials of Credentials.error ]) result Lwt.t

val login :
  config:string ->
  server:Cloud_wire.Origin.t ->
  name:Cloud_wire.Name.t ->
  device:Cloud_wire.Name.t ->
  (login, [> `Client of error | `Credentials of Credentials.error ]) result Lwt.t

val json_of_error : error -> Yojson.Safe.t
