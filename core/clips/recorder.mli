(** A widget's recorder, one clip at a time: asked on the system sheet, allowed or denied, the microphone opening,
    capturing, then a saved clip or why it could not record. Every state names the clip it is about; a move that does
    not fit the state is refused, so no clip is captured without the person's yes and none is saved that was not
    captured. *)

type t = private
  | Idle
  | Asking of Clip.Id.t  (** The sheet asks the person. *)
  | Opening of Clip.Id.t  (** Allowed once; the device opens its microphone. *)
  | Recording of Clip.Id.t
  | Stopped of Clip.t  (** Saved on this computer. *)
  | Denied of Clip.Id.t
  | Unavailable of { clip : Clip.Id.t; report : string }

(** What happens to a recorder. *)
type move =
  | Asked of Clip.Id.t
  | Allowed of Clip.Id.t
  | Declined of Clip.Id.t
  | Opened of Clip.Id.t
  | Saved of Clip.t
  | Failed of { clip : Clip.Id.t; report : string }
  | Deleted of Clip.Id.t

val idle : t
val moved : t -> move -> (t, [> `Recorder of move ]) result

(** The recorder of [widget] as the log tells it, and the clip each of its microphone consents asked for. *)
val of_log : Protocol.widget_id -> Protocol.event list -> t

(** The widget a clip was asked for, and its recorder now. *)
val of_clip : Clip.Id.t -> Protocol.event list -> (Protocol.widget_id * t) option
