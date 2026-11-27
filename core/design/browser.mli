(** A headless Chrome of this machine, driven over its DevTools pipe (no port is opened): a fresh tab per viewport,
    requests only to loopback and to the caller's files (everything else is refused and listed), and the PNG of each
    viewport with, when asked, what [audit.js] measured. Chrome is found through [TEAIDE_CHROME], then the usual
    places. *)

(** Why nothing was captured. *)
type error =
  | No_browser
  | Exited of string  (** Chrome stopped before it answered; what it was asked. *)
  | Timed_out of string
  | Refused of string  (** A DevTools error, as Chrome wrote it. *)

(** Where the page comes from. *)
type source =
  | Address of string  (** A loopback address. *)
  | Served of { path : string; read : string -> string option Lwt.t }
      (** A file of the caller's tree, drawn as a page whose other files [read] answers. *)

(** What to take after the page settles. *)
type look = Picture | Measured

type capture = { viewport : Shot.Viewport.t; png : string; measured : Yojson.Safe.t option; blocked : string list }

val capture : source -> Shot.Viewport.t list -> look -> (capture list, [> `Browser of error ]) result Lwt.t
