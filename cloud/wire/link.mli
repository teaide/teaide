(** The messages of [/link]. A device sends a batch at a time and waits for [Taken] before the next (Dream drops WebSocket
    messages that arrive back to back); the server sends one message per frame. Stream data is opaque to the server: the
    two cores seal it end to end. *)

(** From a device to the server. *)
(** A browser's /link: its WebSocket subprotocols, ours then its device session; the session when they are. *)
val offered : string list -> string option

(** The subprotocol the server answers with. *)
val chosen : string

module Up : sig
  type t =
    | Serve of { origin : Origin.t; candidates : Candidate.t list }  (** This link carries the device's core: list it in the presence. *)
    | Open of { stream : Stream.Id.t; peer : Device.Id.t }
    | Frame of { stream : Stream.Id.t; data : string }
    | Close of { stream : Stream.Id.t }

  val to_json : t -> Yojson.Safe.t

  (** The message's kind as the wire writes it: serve, open, frame or close. *)
  val said : t -> string

  val of_json : Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
  val batch_to_json : t list -> Yojson.Safe.t
  val batch_of_json : Yojson.Safe.t -> (t list, [> `Cloud_wire of Decode.error ]) result
end

(** From the server to a device. *)
module Down : sig
  type t =
    | Presence of Peer.t list  (** The account's other devices whose cores are online. *)
    | Opened of { stream : Stream.Id.t; peer : Device.Id.t }  (** A device of the account opened a stream to this core. *)
    | Frame of { stream : Stream.Id.t; data : string }
    | Closed of { stream : Stream.Id.t }
    | Refused of Problem.t
    | Taken  (** The server handled the device's last batch; it may send the next. *)

  val to_json : t -> Yojson.Safe.t
  val of_json : Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
end
