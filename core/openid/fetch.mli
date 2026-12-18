(** HTTPS to a provider, over libcurl off the main thread: a GET, or a POST of a form. Each gives up after 20 seconds.
    Redirects are not followed. *)

(** What a server answered; header names are lower case. *)
type response = { status : int; headers : (string * string) list; body : string }

(** What to send: the URL, the headers ([Name: value]), and for a POST its form. *)
type request = Get of { url : string; headers : string list } | Post of { url : string; headers : string list; form : (string * string) list }

val fetch : request -> (response, [> `Fetch of string ]) result Lwt.t

val form : (string * string) list -> string
