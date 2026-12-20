(** A phone's browser through the cloud, and a guest's (docs/cloud.md, "The phone's browser through the cloud"): each stream it opens
    is bound to a proof only it and this Mac hold, then carries one opening, one answer and, for a socket, its messages.
    A phone never gets raw bytes of the core: its requests go to the listener as that phone, with the app's origin. *)

(** What pairing gave a phone, which it keeps in place of a cookie. *)
type paired = { device : string; name : string; credential : string }

(** Why a stream is refused, as the phone reads it. *)
type refusal =
  | Version  (** The phone's shell is not this core's release. *)
  | Unpaired  (** The stream proved no paired device of this Mac. *)
  | Opening  (** The opening does not read, or asks for what its proof does not allow. *)
  | Code  (** No live code opened the stream. *)
  | Used
  | Expired
  | Locked  (** Too many wrong codes: every live code was withdrawn. *)
  | Name  (** The phone's name is empty, too long or not text. *)
  | Socket  (** The core did not take the socket. *)
  | Busy  (** This Mac is checking as many codes as it takes at once, or a phone asked moments ago: try again soon. *)
  | Ended  (** A guest's invite was revoked or ran out, or its stream proved another one. *)

(** A request's target as a phone gives it: from "/", printable ASCII with no space, so it stays one request line. *)
module Target : sig
  type t

  val of_string : string -> t option
end

(** What a phone paired through the cloud is bound to: its cloud device, that device's box key, and its streams' key. *)
type bond = { phone : Cloud_wire.Device.Id.t; box : Cloud_wire.Public_key.Box.t; key : Cloud_seal.Channel.Proof.t }

(** What this Mac gives the bridge: its pairing, and its listener as a paired phone. *)
type 'device host = {
  asked : name:string -> (unit, refusal) result;  (** A phone asks to pair: show a code under Waiting for you. *)
  codes : unit -> string list;  (** The live codes, 8 symbols each. *)
  missed : unit -> refusal;  (** A wrong code; [Locked] once too many. *)
  pair : code:string -> name:string -> peer:Cloud_wire.Device.t -> (paired, refusal) result;  (** Pairs and bonds the phone to [peer]. *)
  proven : string -> ('device * bond) option;  (** A device paired through the cloud by its id, and its bond. *)
  serve : 'device -> Lwt_unix.file_descr -> unit Lwt.t;
  invited : Cloud_wire.Door.Id.t -> (Cloud_seal.Invited.t * (Lwt_unix.file_descr -> unit Lwt.t)) option;
      (** A live invite by its door: what its secret gives, and how its guest's connections are served. *)
  version : string;  (** This core's release; a phone's shell must be the same. *)
  origin : string;  (** The phone app's origin, written on every request. *)
}

type t = Host : 'device host -> t

val answer : Credentials.t -> t -> peer:Cloud_wire.Device.t -> Tunnel.carrier -> unit Lwt.t

(** A guest's stream through [door]: bound to the invite's proof and the guest's own box key, it reaches the core as
    that invite, for a fetch or a socket only. *)
val visit : Credentials.t -> t -> door:Cloud_wire.Door.Id.t -> Tunnel.carrier -> unit Lwt.t
