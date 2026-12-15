(** One Chrome of this machine driven over its DevTools pipe ([--remote-debugging-pipe]: no port is opened), headless,
    with a persistent profile so the person stays signed in to the pages they open. *)

type t

(** Whom a command is for: the browser, or one attached tab by its DevTools session. *)
type recipient = Browser_itself | Tab of string

(** Why a command got no answer. *)
type error =
  | No_browser  (** No Chrome or Chromium on this machine. *)
  | Exited of string  (** The browser stopped before it answered this command. *)
  | Said of string  (** A DevTools error, as Chrome wrote it. *)

(** Starts Chrome with its profile in [profile]; [heard] gets every event, with the tab's session when it is a tab's. *)
val start : profile:string -> heard:(session:string option -> string -> Derived.Foreign.t -> unit) -> (t, error) result

val send : t -> recipient -> string -> Yojson.Safe.t -> (Derived.Foreign.t, error) result Lwt.t
val running : t -> [ `Running | `Stopped ]
val stop : t -> unit Lwt.t
val explained : error -> string
