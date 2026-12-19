(** The clips being captured now, chunk by chunk from the device that allowed them, kept in memory until saved on the
    widget's shelf. A step that does not fit the clip's recorder is refused: no sound is kept without the person's
    yes. *)

(** At most 15 minutes of sound a clip. *)
val most : Clip.Duration.t

(** A step of the take [take] when it is a clip a widget asked for, none when it is a dictation's. *)
val captured :
  Log.t -> session:Protocol.session_id -> config:string -> take:string -> Protocol.dictation_step -> (unit, Protocol.problem) result option

(** A recording clip whose device sent nothing for 5 seconds, or that this core never heard, ends as failed. *)
val abandoned : Log.t -> session:Protocol.session_id -> Protocol.widget_id -> Clip.Id.t -> [ `Live | `Abandoned ]

(** How much sound of the clip has come so far. *)
val heard : Clip.Id.t -> Clip.Duration.t
