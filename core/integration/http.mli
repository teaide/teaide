(** HTTP over libcurl, off the main thread. *)

(** What a server answered; header names are lowercase. *)
type response = { status : int; headers : (string * string) list; body : string }

type error = Unreachable of string  (** libcurl gave up, with its reason. *)

val request :
  ?headers:string list -> ?body:string -> Api.meth -> string -> (response, [> `Http of error ]) result Lwt.t

val header : response -> string -> string option

(** A GET whose body is handed over piece by piece while it lasts. *)
type stream

val stream : headers:string list -> string -> (string -> unit) -> stream
val finished : stream -> (response, [> `Http of error ]) result Lwt.t
val stop : stream -> unit
val form : (string * string) list -> string
val json_of_error : error -> Yojson.Safe.t
