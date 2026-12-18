(** HTTPS to a provider, over libcurl off the main thread: a GET, or a POST of a form. Each gives up after 20 seconds.
    Redirects are not followed. *)

type response = { status : int; body : string }

(** What to send: the URL, the headers ([Name: value]), and for a POST its form. *)
type request = Get of { url : string; headers : string list } | Post of { url : string; headers : string list; form : (string * string) list }

val fetch : request -> (response, [> `Fetch of string ]) result Lwt.t

val form : (string * string) list -> string
