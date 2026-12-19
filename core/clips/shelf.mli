(** A widget's recordings on this computer: WAV files (16 kHz mono) in [recordings/] of the widget's own data folder,
    [<config>/apps/<name>/data/], under its quota. Nothing here is sent anywhere: the shell plays a clip from the
    core at an address only this core signs. *)

type t

(** The shelf of a widget, by its module name ([VoiceRecorder] keeps in [voice-recorder]); a name no app could have has none. *)
val of_widget : config:string -> Protocol.widget_id -> t option

val saved : t -> Clip.Id.t -> pcm:string -> recorded:Instant.t -> (Clip.t, [> `Shelf of string ]) result
val removed : t -> Clip.Id.t -> (unit, [> `Shelf of string ]) result

(** The widget's clips, the newest first. *)
val listed : t -> Clip.t list

(** Where the shell plays a clip: [clips/<widget>/<clip>.wav?key=<signature>]. *)
val address : Protocol.widget_id -> Clip.Id.t -> string

(** A clip's WAV at a path the core signed, [/clips/<widget>/<clip>.wav] and its [key]. *)
val served : config:string -> path:string -> key:string -> (string, [> `Forbidden | `Missing ]) result
