(** One sound a widget recorded from the microphone: its id, how long it plays and when it was saved. *)

(** A clip's id: [clip-] and lowercase letters, digits and hyphens, at most 64 in all; a dictation's take is none. *)
module Id : sig
  type t

  val of_string : string -> t option
  val to_string : t -> string
  val of_protocol : Protocol.clip_id -> t option
  val to_protocol : t -> Protocol.clip_id
  val fresh : unit -> t
  val equal : t -> t -> bool
end

type t = private { id : Id.t; duration : Duration.t  (** As long as its 16 kHz mono 16-bit sound plays. *); recorded : Instant.t }

val of_pcm : int -> Duration.t
val make : id:Id.t -> duration:Duration.t -> recorded:Instant.t -> t
