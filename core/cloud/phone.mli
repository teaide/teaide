(** A phone's browser through the cloud (docs/cloud.md, "The phone's browser through the cloud"): each stream it opens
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

(** What this Mac gives the bridge: its pairing, and its listener as a paired phone. *)
type 'device host = {
  asked : name:string -> unit;  (** A phone asks to pair: show a code under Waiting for you. *)
  codes : unit -> string list;  (** The live codes, 8 symbols each. *)
  missed : unit -> refusal;  (** A wrong code; [Locked] once too many. *)
  pair : code:string -> name:string -> (paired, refusal) result;
  proven : string -> ('device * string) option;  (** A paired device by its id, and the SHA-256 of its credential. *)
  serve : 'device -> Lwt_unix.file_descr -> unit Lwt.t;
  version : string;  (** This core's release; a phone's shell must be the same. *)
  origin : string;  (** The phone app's origin, written on every request. *)
}

type t = Host : 'device host -> t

val answer : Credentials.t -> t -> peer:Cloud_wire.Device.t -> Tunnel.carrier -> unit Lwt.t
