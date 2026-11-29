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

(** What one viewport gave: its PNG, what [audit.js] measured with the axe-core and IBM Equal Access violations when
    measured, the computed styles and boxes of its visible elements ([styles.js]), and the requests that were refused. *)
type capture = { viewport : Shot.Viewport.t; png : string; measured : Yojson.Safe.t option; styles : Yojson.Safe.t; blocked : string list }

val capture : source -> Shot.Viewport.t list -> look -> (capture list, [> `Browser of error ]) result Lwt.t
val chrome : unit -> string option

(** A loaded tab, settled: its fonts ready and no change to its document for 600 ms. *)
type tab

(** A part of a page to shoot, in CSS pixels of the page, and how many device pixels each CSS pixel takes. *)
type clip = { x : float; y : float; width : float; height : float; scale : float }

(** Opens the source in a fresh tab at each viewport and device scale, one after another in one browser, and hands each
    loaded tab to [work]. *)
val visit :
  source ->
  (Shot.Viewport.t * int) list ->
  (Shot.Viewport.t -> tab -> ('a, ([> `Browser of error ] as 'e)) result Lwt.t) ->
  ('a list, 'e) result Lwt.t

(** What an expression (a promise is awaited) gives, as JSON; a thrown error is [Refused]. *)
val evaluate : tab -> string -> (Yojson.Safe.t, [> `Browser of error ]) result Lwt.t

val screenshot : tab -> clip option -> (string, [> `Browser of error ]) result Lwt.t
val blocked : tab -> string list
