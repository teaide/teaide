(** What the [Audio] module of a widget reads: its recorder ([clip.changed], folded) and its clips ([audio.clips]). *)

(** A clip as a widget holds it: its id, length, when it was saved and where the shell plays it. *)
type clip = { clip : string; milliseconds : Duration.t; recorded : Instant.t; address : string } [@@deriving json]

(** The recorder: the microphone opening reads as asking. *)
type recorder =
  | Idle [@name "idle"]
  | Asking [@name "asking"]
  | Recording of { milliseconds : Duration.t } [@name "recording"]
  | Stopped of clip [@name "stopped"]
  | Denied [@name "denied"]
  | Unavailable of { report : string } [@name "unavailable"]
[@@deriving json] [@@compact_variants]

val of_clip : Protocol.widget_id -> Clip.t -> clip
val of_recorder : Protocol.widget_id -> Recorder.t -> recorder
