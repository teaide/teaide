(** One connection between two cores of the account, sealed end to end, over a carrier: a direct TCP connection or a
    relayed stream. Each side first sends [{device, hello}], then only sealed chunks; an empty chunk ends a direction. *)

(** Moves opaque frames, in order. *)
type carrier = { send : string -> unit Lwt.t; receive : unit -> string option Lwt.t; close : unit -> unit Lwt.t }

type error =
  | Silent  (** The carrier closed before the other side said hello. *)
  | Stranger of string  (** The hello named no live device of the account, or not the one expected. *)
  | Sealing of Cloud_seal.Channel.error

val open_ : Credentials.t -> peer:Cloud_wire.Device.t -> carrier -> (Cloud_seal.Channel.t, [> `Tunnel of error ]) result Lwt.t

val answer :
  Credentials.t ->
  known:(Cloud_wire.Device.Id.t -> Cloud_wire.Device.t option Lwt.t) ->
  carrier ->
  (Cloud_wire.Device.t * Cloud_seal.Channel.t, [> `Tunnel of error ]) result Lwt.t

val pump : Cloud_seal.Channel.t -> carrier -> Lwt_unix.file_descr -> unit Lwt.t
val direct : Lwt_unix.file_descr -> carrier
(** The clear first frame: this device and its fresh key. *)
val say : Credentials.t -> carrier -> Cloud_seal.Channel.Hello.t -> unit Lwt.t

val describe : error -> string
