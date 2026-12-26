(** [teaide cloud …] (docs/cloud.md): signing in, the account's devices, and a loopback port to another of its cores;
    and the link a signed-in core keeps open. *)

(** This computer's device name: its host name up to the first dot. *)
val this_computer : unit -> Cloud_wire.Name.t

val browse : string -> unit Lwt.t

val run : config:string -> Node.Cli.cloud -> Verbs.ending Lwt.t
(** This core's paired phones through the cloud: its pairing, and its listener as a phone. *)
val phones : Cloud.Account.t -> Devices.Pairing.t -> Listener.started -> Cloud.Phone.t

val serve : Cloud.Account.t -> config:string -> origin:string -> phones:Cloud.Phone.t -> started:Listener.started -> unit

(** The account as the owner's socket drives it: its refusals as the protocol's problems. *)
val served : Cloud.Account.t -> Listener.cloud
