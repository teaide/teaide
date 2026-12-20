(** The server's spans, metrics and logs: routes, outcomes and opaque account and device ids, never a secret or a person's data. *)

val requests : Dream.middleware
val route : string -> Dream.handler -> Dream.handler

(** How a sign-in that went wrong failed, as counted; never the provider's own words. *)
type failure =
  | Crossed  (** The provider's answer came back to another provider's address. *)
  | Provider_refused  (** The provider sent an error instead of a code. *)
  | No_code
  | Way_off  (** The way of signing in is off on this server. *)
  | Provider_unreachable  (** The browser could not be sent on: a company's discovery failed. *)
  | Unverified  (** The code did not trade for an identity that verifies. *)
  | Store_failed

(** How far a sign-in got. *)
type milestone = Started | Signed of Cloud_wire.Account.Id.t | Failed of failure

val way : Cloud_wire.Pending.way -> Telemetry.attribute
val account : Cloud_wire.Account.Id.t -> Telemetry.attribute
val device : Cloud_wire.Device.Id.t -> Telemetry.attribute
val kind : Cloud_wire.Kind.t -> Telemetry.attribute
val back : Cloud_wire.Pending.back -> Telemetry.attribute
val sign_in : Cloud_wire.Pending.way -> Cloud_wire.Pending.back -> milestone -> unit
val polled : Cloud_wire.Pending.polled -> Telemetry.attribute
val stored : string -> (Telemetry.Span.t -> 'a) -> 'a

(** Why a link closed. *)
type parting =
  | Left  (** The device closed it, or its socket ended. *)
  | Silent  (** It sent nothing within the idle limit. *)
  | Send_failed  (** A send to it failed or stuck. *)

val joined : Member.t -> links:int -> unit
val parted : Member.t -> parting -> links:int -> unit
val heard : Member.t -> Cloud_wire.Link.Up.t -> (Hub.t -> Hub.t * Hub.action list) -> Hub.t -> Hub.t * Hub.action list
