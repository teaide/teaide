(** Speech to text for the Chats composer, on this machine by default: NVIDIA Parakeet through sherpa-onnx, else
    whisper.cpp (whisper-server kept warm, or whisper-cli per clip); or the OpenAI-compatible cloud endpoint the person
    chose. The page streams a take as numbered chunks of 16 kHz mono PCM; partial text comes back as the take grows,
    the whole text when it finishes. *)

val settings : unit -> Protocol.dictation_setting
val configure : base_url:string -> model:string -> key:string option -> (unit, string) result
val offer : unit -> Protocol.dictation_offer
(** A WAV file of 16 kHz mono 16-bit PCM. *)
val wav : string -> string

val transcribe : string -> (string, Protocol.problem) result Lwt.t

val listen :
  take:string ->
  Protocol.dictation_step ->
  answer:((string * Protocol.dictation_stage, Protocol.problem) result -> unit Lwt.t) ->
  unit Lwt.t
