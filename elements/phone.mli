(** The phone app at the app's origin, through the cloud to its Mac (docs/cloud.md); the global [TeaidePhone]. *)

(** A browser [Response]. *)
type response

(** The browser's own socket, or one carried by a sealed stream. *)
type opened

(** Starts the app: at the app's origin it signs in, chooses a Mac and pairs; at a Mac's own origin it does nothing. *)
val start : unit -> unit

(** Does what a screen asked, by its [do]: sign-in (with a provider or an email), back, choose, ask, pair, retry, macs, reload, sign-out, other-account. *)
val act : Js.Json.t -> unit

(** [fetch] at the Mac's own origin, or the same request over a sealed stream to the chosen Mac. *)
val request : string -> Js.Json.t -> response Js.Promise.t

(** The URL a sound, a picture or a video the core signed ([media/…]) stands for, asked over a sealed stream; none at the Mac's own origin, where the address itself loads. *)
val media : string -> string Js.Nullable.t Js.Promise.t

(** [new WebSocket] at the Mac's own origin, or a socket over a sealed stream to the chosen Mac. *)
val socket : string -> opened

(** What this browser calls itself: iPhone, iPad, Android phone, Mac. *)
val device_name : unit -> string

(** The octets of a base64url text. *)
val bytes : string -> Phone_seal.octets

(** A guest's invite code through the cloud, which the shell uses as its token; none for a phone or at a Mac's own origin. *)
val token : unit -> string Js.Nullable.t
