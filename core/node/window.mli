(** A browser window on a core's page: Chrome's or Chromium's app window when one is installed, else the default
    browser. *)

(** What opened the page. *)
type t =
  | App_window of string  (** Chrome or Chromium at this path, as an app window ([--app=]). *)
  | Default_browser of string  (** The desktop's opener ([xdg-open], or macOS's [open]). *)

type error =
  | No_display  (** Not macOS, and neither [DISPLAY] nor [WAYLAND_DISPLAY]: a server or an ssh session. *)
  | No_browser  (** No Chrome, Chromium or [xdg-open] ([open] on macOS) on the PATH. *)

val open_ : string -> (t, [> `Window of error ]) result
val explained : error -> string
