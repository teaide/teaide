(** A room link: one sealed stream between the room owner's core and the core on the device of a person he invited,
    over a carrier (a WebSocket to his core, direct on the LAN or through a tunnel). Each side first says a fresh
    X25519 key in the clear, the opener with the invite's id; the keys come from both and the invite secret's digest,
    so only the holder of the link opens it, and the secret itself never travels. Every later frame is sealed. *)

type t

type error =
  | Silent  (** The carrier closed before the other side said hello. *)
  | Garbled of string  (** The hello was not one. *)
  | Unknown_invite  (** No live invite has that id here. *)
  | Sealing of Cloud_seal.Channel.error

(** The holder's side: the invite's id and its secret's digest ([Team.Invite.link_key]). *)
val opened : invite:string -> key:string -> Cloud.Tunnel.carrier -> (t, [> `Link of error ]) result Lwt.t

(** The owner's side: the invite's id, once [keyed] finds the digest of a live invite by it. *)
val answered : keyed:(string -> string option) -> Cloud.Tunnel.carrier -> (string * t, [> `Link of error ]) result Lwt.t

(** Cancelling stops the wait for a frame, never the frame: half of one would end the link. *)
val send : t -> string -> unit Lwt.t

(** The next frame, opened; [None] once the carrier closed or a frame was forged. *)
val receive : t -> string option Lwt.t

val close : t -> unit Lwt.t
val describe : error -> string
